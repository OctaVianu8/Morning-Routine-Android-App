import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/habit.dart';
import '../models/limit.dart';
import '../models/note.dart';
import '../models/shield.dart';
import 'app_state.dart';
import 'weekly_review.dart';

/// Seconds used per app (package) and per site.
typedef Usage = ({Map<String, int> apps, Map<String, int> sites});

/// What Android just interrupted. [kind] is 'block', 'why', 'checkin', or one
/// that belongs to no limit: 'scroll', 'shield', 'browser' or 'guard'. For
/// 'dont', [limitId] is the habit.
typedef BlockedEvent = ({
  String limitId,
  String? package,
  String? site,
  String kind
});

/// Dart side of the `morning_glory/habits` channel (habits and limits).
/// Never throws.
class HabitRunner {
  HabitRunner._();
  static final HabitRunner instance = HabitRunner._();

  static const _ch = MethodChannel('morning_glory/habits');

  Future<T?> _call<T>(String m, [Object? args]) async {
    try {
      return await _ch.invokeMethod<T>(m, args);
    } catch (e) {
      debugPrint('HabitRunner.$m failed: $e');
      return null;
    }
  }

  /// For methods that return nothing: whether the call got through.
  Future<bool> _do(String m, [Object? args]) async {
    try {
      await _ch.invokeMethod<void>(m, args);
      return true;
    } catch (e) {
      debugPrint('HabitRunner.$m failed: $e');
      return false;
    }
  }

  // ---- limits; null means "no answer", never "nothing" ----

  Future<bool> setLimits(String json) => _do('setLimits', {'json': json});

  Future<Map<String, LimitStatus>?> limitStatus() async =>
      LimitStatus.parseAll(await _call<String>('limitStatus'));

  Future<Usage?> usage(int days) async {
    final raw = await _call<String>('usage', {'days': days});
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      Map<String, int> seconds(Object? m) => {
            if (m is Map)
              for (final e in m.entries)
                if (e.value is num) '${e.key}': (e.value as num).toInt(),
          };
      return (apps: seconds(j['apps']), sites: seconds(j['sites']));
    } catch (e) {
      debugPrint('HabitRunner.usage parse failed: $e');
      return null;
    }
  }

  Future<bool> earn(String id) async =>
      await _call<bool>('earn', {'id': id}) ?? false;

  /// Reading clears it.
  Future<BlockedEvent?> takeBlocked() async {
    final m = await _call<Object>('takeBlocked');
    if (m is! Map) return null;
    final id = m['limitId'], package = m['package'], site = m['site'];
    if (id is! String) return null;
    return (
      limitId: id,
      package: package is String ? package : null,
      site: site is String ? site : null,
      kind: switch (m['kind']) {
        final String k
            when const {'why', 'checkin', 'scroll', 'shield', 'browser', 'guard', 'dont'}
                .contains(k) =>
          k,
        _ => 'block',
      },
    );
  }

  Future<bool?> answerWhy(String id, String reason) =>
      _call<bool>('answerWhy', {'id': id, 'reason': reason});
  Future<bool?> extendVisit(String id) => _call<bool>('extendVisit', {'id': id});
  Future<bool?> endVisit(String id) => _call<bool>('endVisit', {'id': id});

  /// Starts the time of the "don't" habits, for an alarm that was just turned
  /// off. Without Accessibility nothing could be noticed, so the day isn't
  /// counted then.
  Future<void> startDonts(AppState app) async {
    final habits = app.dontsToStart();
    if (habits.isEmpty || !await blockerEnabled()) return;
    final now = DateTime.now();
    final ok = await _do('startDonts', {
      'json': jsonEncode([
        for (final Habit h in habits)
          {
            'id': h.id,
            'packages': h.blockedPackages,
            'sites': h.blockedSites,
            'endsAt': AppState.dontEnd(h, now).millisecondsSinceEpoch,
          },
      ]),
    });
    if (ok) app.recordDonts(habits, now);
  }

  Future<bool> endDont(String id) => _do('endDont', {'id': id});

  /// [weeksAgo] 0 ends today; 3 is the last one kept.
  Future<WeekStats?> weekly(int weeksAgo) async =>
      WeekStats.parse(await _call<String>('weekly', {'weeksAgo': weeksAgo}));

  Future<List<Note>?> notes() async => Note.parseAll(await _call<String>('notes'));

  /// Goes up with every save, so lists on screen can reload.
  final notesVersion = ValueNotifier<int>(0);

  Future<bool> saveNotes(List<Note> notes) async {
    final ok = await _do(
        'saveNotes', {'json': jsonEncode([for (final n in notes) n.toJson()])});
    if (ok) notesVersion.value++;
    return ok;
  }

  Future<bool?> historyEnabled() => _call<bool>('historyEnabled');
  Future<bool> setHistoryEnabled(bool enabled) =>
      _do('setHistoryEnabled', {'enabled': enabled});
  Future<bool?> scrollCheck() => _call<bool>('scrollCheck');
  Future<bool> setScrollCheck(bool enabled) =>
      _do('setScrollCheck', {'enabled': enabled});
  Future<bool> deleteUsage() => _do('deleteUsage');
  // ---- alarm checks ----

  /// When Android put up the ringing alarm [id], and whether the phone is locked.
  Future<({DateTime? rangAt, bool? locked})> ringInfo(int id) async {
    final m = await _call<Map<Object?, Object?>>('ringInfo', {'id': id});
    final at = m?['rangAt'] as int?;
    return (
      rangAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
      locked: m?['locked'] as bool?,
    );
  }

  /// Whether an alarm may open over the lock screen; null = no answer.
  Future<bool?> canFullScreen() => _call<bool>('canFullScreen');
  Future<bool> openFullScreenSettings() async =>
      await _call<bool>('openFullScreenSettings') ?? false;
  Future<bool> openBatterySettings() async =>
      await _call<bool>('openBatterySettings') ?? false;

  /// Whether MorningGlory, this app under its old name, is still installed.
  Future<bool> oldApp() async => await _call<bool>('oldApp') ?? false;
  Future<bool> openOldAppInfo() async =>
      await _call<bool>('openOldAppInfo') ?? false;

  // ---- home screen widget ----

  Future<bool> setWidget(String plan) => _do('setWidget', {'plan': plan});

  /// Shows Android's "add widget" window; false when the launcher has none.
  Future<bool> offerWidget({required bool clear}) async =>
      await _call<bool>('offerWidget', {'clear': clear}) ?? false;

  /// Opens a draft in the email app; false when there is none.
  Future<bool> reportProblem(String to) async =>
      await _call<bool>('reportProblem', {'to': to}) ?? false;

  /// Opens Android's share sheet; false when it couldn't.
  Future<bool> share(String text) async =>
      await _call<bool>('share', {'text': text}) ?? false;
  Future<bool> openApp(String package) async =>
      await _call<bool>('openApp', {'package': package}) ?? false;

  // ---- the file with everything in it ----

  /// Usage, nights and switches that only Android has, as JSON.
  Future<String?> phoneData() => _call<String>('phoneData');
  Future<bool> addPhoneData(String json) => _do('addPhoneData', {'json': json});

  Future<Uint8List?> seal(String text, String password) =>
      _call<Uint8List>('seal', {'text': text, 'password': password});

  /// The text in [file], or what is wrong: 'wrong_password', 'not_ours' or
  /// anything else.
  Future<({String? text, String? error})> unseal(
      Uint8List file, String password) async {
    try {
      final text = await _ch
          .invokeMethod<String>('unseal', {'file': file, 'password': password});
      return (text: text, error: text == null ? 'no answer' : null);
    } on PlatformException catch (e) {
      return (text: null, error: e.code);
    } catch (e) {
      debugPrint('HabitRunner.unseal failed: $e');
      return (text: null, error: 'no answer');
    }
  }

  // ---- Shield and the guard ----

  Future<ShieldState?> shield() async =>
      ShieldState.parse(await _call<String>('shield'));

  /// Goes up with every save.
  final shieldVersion = ValueNotifier<int>(0);

  Future<bool> saveShield(Shield shield) async {
    final ok = await _do('saveShield', {'json': shield.toJson()});
    if (ok) shieldVersion.value++;
    return ok;
  }

  Future<bool> refreshShieldList() => _do('refreshShieldList');
  Future<bool> endShieldPause() => _do('endShieldPause');
  Future<bool> openWeb(String url) async =>
      await _call<bool>('openWeb', {'url': url}) ?? false;

  Future<bool> passGuard() => _do('passGuard');

  /// When the covered pages open.
  Future<DateTime?> waitForGuard() async {
    final ms = await _call<int>('waitForGuard');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// Whether the phone sets its own clock.
  Future<bool> autoTime() async => await _call<bool>('autoTime') ?? true;

  /// PNG, or null.
  Future<Uint8List?> appIcon(String package) =>
      _call<Uint8List>('appIcon', {'package': package});

  // ---- habits ----

  Future<bool> blockerEnabled() async => await _call<bool>('blockerEnabled') ?? false;
  /// Only through `turnOnBlocker`, which asks first.
  Future<bool> openBlockerSettings() async =>
      await _call<bool>('openBlockerSettings') ?? false;
  Future<bool> pin() async => await _call<bool>('pin') ?? false;
  Future<bool> unpin() async => await _call<bool>('unpin') ?? false;
  Future<bool> isPinned() async => await _call<bool>('isPinned') ?? false;
  Future<int?> stepCount() => _call<int>('stepCount');
  Future<void> stopFocus() => _call<void>('stopFocus');

  Future<void> startFocus(List<String> packages, DateTime endsAt) => _call<void>(
      'startFocus',
      {'packages': packages, 'endsAt': endsAt.millisecondsSinceEpoch});

  Future<List<({String package, String label})>> launchableApps() async {
    final raw = await _call<List<dynamic>>('launchableApps');
    if (raw == null) return [];
    try {
      return [
        for (final m in raw)
          (
            package: (m as Map)['package'] as String,
            label: m['label'] as String
          ),
      ];
    } catch (e) {
      debugPrint('HabitRunner.launchableApps parse failed: $e');
      return [];
    }
  }
}
