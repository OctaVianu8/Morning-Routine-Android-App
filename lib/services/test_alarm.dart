import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alarm_config.dart';
import 'alarm_scheduler.dart';
import 'app_state.dart';

/// The test's own platform alarm id: outside every notification id range, and
/// real ones ([AppState.newAlarmId]) come from the clock.
const testAlarmId = 49999;

/// How long a test may ring. A real alarm would wait until it stops, so a test
/// must be over before any real alarm.
const testRingsAtMost = Duration(minutes: 5);
const _delay = Duration(minutes: 1);
const _clear = Duration(minutes: 9);

/// Ringing or opening this late still counts as on time.
const _onTime = Duration(seconds: 10);

/// An alarm that hasn't rung by now won't.
const _missedAfter = Duration(minutes: 2);

/// Names are saved, so never rename one.
enum TestStep {
  rang('Rang on time'),
  opened('Opened by itself on the lock screen'),
  camera('Camera saw you'),
  pushups('Pushups stopped it'),
  math('Math stopped it');

  const TestStep(this.label);
  final String label;

  /// The steps of an alarm that is stopped with [math], or with pushups.
  static List<TestStep> of({required bool math}) =>
      math ? const [rang, opened, TestStep.math] : const [rang, opened, camera, pushups];
}

/// [ok] is null when the test didn't get that far.
typedef TestCheck = ({bool? ok, String note});

class TestResult {
  const TestResult(this.at, this.checks);

  /// When it was due.
  final DateTime at;
  final Map<TestStep, TestCheck> checks;

  int get problems => checks.values.where((c) => c.ok == false).length;

  bool get complete => checks.values.every((c) => c.ok == true);

  /// "Worked", "2 problems"
  String get summary => switch (problems) {
        0 => complete ? 'Worked' : 'No problems, but not all tested',
        1 => '1 problem',
        final n => '$n problems',
      };

  Map<String, dynamic> toJson() => {
        'at': at.millisecondsSinceEpoch,
        'checks': {
          for (final MapEntry(:key, :value) in checks.entries)
            key.name: [value.ok, value.note],
        },
      };

  factory TestResult.fromJson(Map<String, dynamic> j) => TestResult(
        DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
        {
          for (final MapEntry(:key, :value)
              in (j['checks'] as Map<String, dynamic>).entries)
            TestStep.values.byName(key): (
              ok: (value as List)[0] as bool?,
              note: value[1] as String,
            ),
        },
      );
}

const _notTested = (ok: null, note: '');

/// It never made a sound.
TestResult missedTest(DateTime planned, {bool math = false}) =>
    TestResult(planned, {
      for (final s in TestStep.of(math: math)) s: _notTested,
      TestStep.rang: (ok: false, note: 'It never rang'),
    });

/// What a test that rang has shown. [rangAt] is Android's own time, if known;
/// [openedAt] is when the ring screen was made and [shownAt] when it was first
/// in front; [locked] says whether the phone was locked at [openedAt].
TestResult judgeTest({
  required DateTime planned,
  DateTime? rangAt,
  required DateTime openedAt,
  DateTime? shownAt,
  bool? locked,
  required bool cameraProblem,
  required bool sawBody,
  required bool pushupsDone,
  bool math = false,
  bool mathDone = false,
}) {
  final rang = rangAt ?? openedAt;
  final late = rang.difference(planned);
  final wait = shownAt?.difference(rang);
  return TestResult(planned, {
    TestStep.rang: late <= _onTime
        ? (ok: true, note: '')
        : rangAt == null
            ? _notTested
            : (ok: false, note: '${late.inSeconds} s late'),
    TestStep.opened: locked == false && openedAt.difference(rang) <= _onTime
        ? (ok: null, note: 'The phone was unlocked')
        : wait == null || locked == null
            ? _notTested
            : wait <= _onTime
                ? (ok: true, note: '')
                : (ok: false, note: 'Only after ${wait.inSeconds} s'),
    if (math)
      TestStep.math: (ok: mathDone ? true : null, note: '')
    else ...{
      TestStep.camera: cameraProblem
          ? (ok: false, note: 'The camera did not start')
          : (ok: sawBody ? true : null, note: ''),
      TestStep.pushups: (ok: pushupsDone ? true : null, note: ''),
    },
  });
}

/// The first alarm that could go off by [until], early wake-ups included.
AlarmConfig? alarmBefore(
        List<AlarmConfig> alarms, DateTime now, DateTime until) =>
    alarms
        .where((a) =>
            a.enabled &&
            !a
                .nextOccurrence(now)
                .subtract(Duration(minutes: a.smartWakeMinutes))
                .isAfter(until))
        .firstOrNull;

/// The alarm to try: like the next real one, or the defaults without any.
AlarmConfig testAlarmLike(List<AlarmConfig> alarms, DateTime now) {
  final next = (alarms.where((a) => a.enabled).toList()
        ..sort((a, b) => a.nextOccurrence(now).compareTo(b.nextOccurrence(now))))
      .firstOrNull;
  return AlarmConfig(
    id: testAlarmId,
    hour: 0,
    minute: 0,
    label: 'Test alarm',
    pushupsOverride: next?.pushupsOverride,
    math: next?.math ?? false,
    sound: next?.sound ?? 'classic',
    customSoundPath: next?.customSoundPath,
    customSoundName: next?.customSoundName,
  );
}

/// One alarm that rings in a minute to try the whole wake-up. It lives outside
/// [AppState.alarms], so nothing about real alarms, habits or the watch knows it.
class TestAlarm extends ChangeNotifier {
  TestAlarm._();
  static final TestAlarm instance = TestAlarm._();

  static const _kPending = 'testAlarmPending', _kResult = 'testAlarmResult';

  /// When the test is due, from Start until it has a result.
  DateTime? get pending => _pending;
  DateTime? _pending;

  int? get pushups => _pushups;
  int? _pushups;

  bool get math => _math;
  bool _math = false;

  TestResult? get result => _result;
  TestResult? _result;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final waiting = p.getStringList(_kPending);
      _pending = waiting == null ? null : DateTime.parse(waiting[0]);
      _pushups = waiting == null ? null : int.parse(waiting[1]);
      _math = waiting?.elementAtOrNull(2) == 'math';
      final raw = p.getString(_kResult);
      _result = raw == null
          ? null
          : TestResult.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('TestAlarm.load failed: $e');
    }
  }

  /// Sets the test; the answer says why it couldn't.
  Future<String?> start(AppState app) async {
    final now = DateTime.now();
    if (alarmBefore(app.alarms, now, now.add(_delay + _clear)) != null) {
      return 'A real alarm can ring in the next 10 minutes. Try again after it.';
    }
    final alarm = testAlarmLike(app.alarms, now);
    final at = now.add(_delay);
    // First, or a sync in between would take it for a leftover.
    await _setPending(at, alarm.pushupsOverride ?? app.settings.pushupTarget, alarm.math);
    if (await AlarmScheduler.instance.setTest(alarm, at, app.settings)) {
      return null;
    }
    await _setPending(null);
    return 'Android did not accept the alarm. Check the permissions.';
  }

  Future<void> cancel() async {
    await _setPending(null);
    await AlarmScheduler.instance.stop(testAlarmId);
  }

  /// Whether the scheduler should leave the test alone. A real alarm that was
  /// set close to it since then goes first.
  bool keep(List<AlarmConfig> alarms, DateTime now) {
    final at = _pending;
    if (at == null) return false;
    if (!now.isBefore(at) || alarmBefore(alarms, now, at.add(_clear)) == null) {
      return true;
    }
    _setPending(null);
    return false;
  }

  Future<void> finish(TestResult r) async {
    _result = r;
    await _setPending(null);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kResult, jsonEncode(r.toJson()));
    } catch (e) {
      debugPrint('TestAlarm.finish failed: $e');
    }
  }

  /// Notes a test that should have rung by now but isn't in [ringing].
  Future<bool> checkMissed(Set<int> ringing) async {
    final at = _pending;
    if (at == null ||
        ringing.contains(testAlarmId) ||
        DateTime.now().difference(at) < _missedAfter) {
      return false;
    }
    await finish(missedTest(at, math: _math));
    await AlarmScheduler.instance.stop(testAlarmId);
    return true;
  }

  Future<void> _setPending(DateTime? at,
      [int? pushups, bool math = false]) async {
    _pending = at;
    _pushups = pushups;
    _math = math;
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      at == null
          ? await p.remove(_kPending)
          : await p.setStringList(
              _kPending, [at.toIso8601String(), '$pushups', if (math) 'math']);
    } catch (e) {
      debugPrint('TestAlarm: saving failed: $e');
    }
  }
}
