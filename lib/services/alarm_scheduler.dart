import 'dart:async';
import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alarm_config.dart';
import '../models/app_settings.dart';
import 'alarm_sound_store.dart';
import 'test_alarm.dart';
import 'wear_service.dart';

/// Audio path to schedule: the custom file only if it still exists, else the
/// built-in asset, so an alarm is never silent.
String resolveAlarmAudioPath(AlarmConfig a, {required bool customExists}) =>
    (!a.hasCustomSound || customExists) ? a.audioPath : a.assetPath;

/// Thin wrapper over the `alarm` package. Screens never schedule directly;
/// AppState changes trigger [sync] (wired in main.dart).
class AlarmScheduler {
  AlarmScheduler._();
  static final AlarmScheduler instance = AlarmScheduler._();

  bool _inited = false;
  Future<void> _queue = Future.value();

  /// The package's own storage key prefix (alarm-5.x `AlarmStorage.prefix`);
  /// it uses the legacy `SharedPreferences.getInstance()` API, whose values
  /// live under `flutter.__alarm_id__<id>` as a JSON string.
  static const _alarmKeyPrefix = '__alarm_id__';

  /// If the watch rang [alarm] early moments ago, make the package's Dart-side
  /// copy agree (dateTime = the early ring time) BEFORE `Alarm.init()`; its
  /// `_checkAlarm` would otherwise see a future time, `set()` it again and
  /// silence the ringing alarm.
  Future<void> alignStoredAlarmWithEarlyWake() async {
    try {
      final w = await WearService.instance.lastEarlyWake();
      final at = w?.at;
      final ringAt = w?.ringAt;
      if (w == null || at == null || ringAt == null) return;
      if (DateTime.now().difference(at).abs() > const Duration(minutes: 5)) {
        return;
      }
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final key = '$_alarmKeyPrefix${w.alarmId}';
      final raw = p.getString(key);
      if (raw == null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final stored = DateTime.tryParse(map['dateTime'] as String? ?? '');
      if (stored == null || !stored.isAfter(ringAt)) return;
      map['dateTime'] = ringAt.toIso8601String();
      await p.setString(key, jsonEncode(map));
    } catch (e) {
      debugPrint('alignStoredAlarmWithEarlyWake failed: $e');
    }
  }

  Future<void> init() async {
    await alignStoredAlarmWithEarlyWake();
    try {
      await Alarm.init();
      _inited = true;
    } catch (e, s) {
      debugPrint('AlarmScheduler.init failed: $e\n$s');
    }
  }

  Future<void> requestPermissions() async {
    try {
      if (!await Permission.notification.isGranted) {
        await Permission.notification.request();
      }
    } catch (e) {
      debugPrint('notification permission failed: $e');
    }
    try {
      if (!await Permission.scheduleExactAlarm.isGranted) {
        await Permission.scheduleExactAlarm.request();
      }
    } catch (e) {
      debugPrint('exact alarm permission failed: $e');
    }
    // The alarm package exposes no full-screen-intent check; on Android 14+
    // USE_FULL_SCREEN_INTENT is granted by default to alarm apps.
  }

  /// Serialised so rapid successive changes never interleave.
  Future<void> sync(List<AlarmConfig> alarms, AppSettings settings) {
    _queue = _queue.then((_) => _sync(alarms, settings)).catchError((Object e) {
      debugPrint('AlarmScheduler.sync failed: $e');
    });
    return _queue;
  }

  Future<void> _sync(List<AlarmConfig> alarms, AppSettings settings) async {
    if (!_inited) await init();
    final now = DateTime.now();
    final wanted = {for (final a in alarms.where((a) => a.enabled)) a.id: a};

    List<AlarmSettings> existing;
    try {
      existing = await Alarm.getAlarms();
    } catch (e) {
      debugPrint('Alarm.getAlarms failed: $e');
      existing = const [];
    }
    // Ask the platform, not just the Dart stream: when the app was launched
    // *by* a ringing alarm the stream may not have emitted yet, and calling
    // Alarm.set / Alarm.stop for that id would silence it.
    final ringing = {...currentRingingIds};
    for (final e in existing) {
      if (!e.dateTime.isAfter(now) && await _isRinging(e.id)) ringing.add(e.id);
    }
    final keepTest = TestAlarm.instance.keep(alarms, now);
    for (final e in existing) {
      if (ringing.contains(e.id) || wanted.containsKey(e.id)) continue;
      if (e.id == testAlarmId && keepTest) continue;
      try {
        await Alarm.stop(e.id);
      } catch (err) {
        debugPrint('cancel ${e.id} failed: $err');
      }
    }

    // Cheap (one prefs read); null when there is no watch or no early wake.
    final earlyWake = await WearService.instance.lastEarlyWake();
    final dismissal = await WearService.instance.lastDismissal();
    for (final a in wanted.values) {
      if (ringing.contains(a.id)) continue;
      try {
        final next = await _settingsFor(a,
            nextOccurrenceAfterEarlyWake(a, now, earlyWake, dismissal), settings);
        // A watch may have pulled this alarm forward natively (stored time is
        // now+6 s, earlier than the next regular occurrence) while the app was
        // dead. Re-setting it to the regular time would silence that early
        // ring as the app opens, so leave it alone; see keepPulledForwardAlarm.
        final stored = existing.where((e) => e.id == a.id).firstOrNull;
        // Went off while another one rings, so it waits for its turn. Setting
        // it to its next day would drop it.
        if (stored != null &&
            ringing.isNotEmpty &&
            !stored.dateTime.isAfter(now)) {
          continue;
        }
        if (stored != null && stored.dateTime.isBefore(next.dateTime)) {
          if (keepPulledForwardAlarm(
            alarmId: a.id,
            existingDateTime: stored.dateTime,
            nextOccurrence: next.dateTime,
            now: now,
            lastEarlyWake: earlyWake,
          )) {
            continue;
          }
        }
        final same = existing.any((e) =>
            e.id == next.id &&
            e.dateTime.isAtSameMomentAs(next.dateTime) &&
            e.assetAudioPath == next.assetAudioPath &&
            e.vibrate == next.vibrate &&
            e.allowSameSecondScheduling == next.allowSameSecondScheduling &&
            e.volumeSettings == next.volumeSettings &&
            e.notificationSettings == next.notificationSettings);
        if (same) continue;
        await Alarm.set(alarmSettings: next);
      } catch (e, s) {
        debugPrint('Alarm.set ${a.id} failed: $e\n$s');
      }
    }
  }

  Future<AlarmSettings> _settingsFor(
      AlarmConfig a, DateTime at, AppSettings settings) async {
    final n = a.pushupsOverride ?? settings.pushupTarget;
    var customExists = true;
    if (a.hasCustomSound) {
      customExists = await AlarmSoundStore.instance.exists(a.customSoundPath!);
      if (!customExists) {
        debugPrint('Custom sound missing for alarm ${a.id} '
            '(${a.customSoundPath}); using built-in sound');
      }
    }
    return AlarmSettings(
      id: a.id,
      dateTime: at,
      assetAudioPath: resolveAlarmAudioPath(a, customExists: customExists),
      loopAudio: true,
      // One that goes off while another rings waits for its turn; without this
      // the plugin drops it.
      allowSameSecondScheduling: true,
      vibrate: settings.vibrate,
      volumeSettings: VolumeSettings.fixed(
        volume: settings.alarmVolume,
        volumeEnforced: true,
      ),
      androidFullScreenIntent: true,
      androidStopAlarmOnTermination: false,
      warningNotificationOnKill: true,
      // Only discards alarms found at boot; keep it generous.
      androidStaleAfter: const Duration(hours: 12),
      notificationSettings: NotificationSettings(
        title: a.label.isEmpty ? 'PushBack' : a.label,
        body: a.math
            ? 'Solve math problems to stop the alarm'
            : 'Do $n pushups to stop the alarm',
        icon: 'ic_notification',
        // A swipe must not silence the alarm.
        androidStopAlarmOnDismiss: false,
      ),
    );
  }

  /// Sets the test alarm exactly like a real one; see [TestAlarm].
  Future<bool> setTest(AlarmConfig a, DateTime at, AppSettings settings) async {
    var ok = false;
    _queue = _queue.then((_) async {
      if (!_inited) await init();
      ok = await Alarm.set(alarmSettings: await _settingsFor(a, at, settings));
    }).catchError((Object e) {
      debugPrint('AlarmScheduler.setTest failed: $e');
    });
    await _queue;
    return ok;
  }

  Future<bool> _isRinging(int id) async {
    try {
      return await Alarm.isRinging(id);
    } catch (_) {
      return false;
    }
  }

  /// Ids ringing right now according to the platform (slower than
  /// [currentRingingIds] but correct right after a cold start).
  Future<Set<int>> queryRinging() async {
    final ids = {...currentRingingIds};
    try {
      for (final e in await Alarm.getAlarms()) {
        if (!e.dateTime.isAfter(DateTime.now()) && await _isRinging(e.id)) {
          ids.add(e.id);
        }
      }
    } catch (e) {
      debugPrint('queryRinging failed: $e');
    }
    return ids;
  }

  Future<void> stop(int id) async {
    // The wake-up was completed: only now may today's regular ring be skipped
    // after an early wake.
    if (id != testAlarmId) await WearService.instance.recordDismissal(id);
    try {
      await Alarm.stop(id);
    } catch (e) {
      debugPrint('Alarm.stop($id) failed: $e');
    }
  }

  Stream<Set<int>> get ringingIds async* {
    yield currentRingingIds;
    yield* Alarm.ringing.map((s) => s.alarms.map((a) => a.id).toSet());
  }

  Set<int> get currentRingingIds {
    try {
      return Alarm.ringing.value.alarms.map((a) => a.id).toSet();
    } catch (_) {
      return <int>{};
    }
  }
}
