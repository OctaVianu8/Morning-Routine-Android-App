import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/day_break.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/screens/settings/break_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/evening_plan.dart';
import 'package:morning_glory/services/wear_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _everyDay = {1, 2, 3, 4, 5, 6, 7};
AlarmConfig _daily([int id = 1, int h = 7]) => AlarmConfig(
    id: id, hour: h, minute: 30, weekdays: _everyDay, smartWakeMinutes: 30);

// Thursday 24 December 2026, noon.
final _now = DateTime(2026, 12, 24, 12);
DateTime _dec(int d, [int h = 0, int m = 0]) => DateTime(2026, 12, d, h, m);

Future<AppState> _state(
    {List<AlarmConfig> alarms = const [],
    List<int> full = const [],
    Habit habit = const Habit(id: 'a', title: 'A'),
    DateTime? now}) async {
  SharedPreferences.setMockInitialValues({
    'habits': jsonEncode([habit.toJson()]),
    'requiredHabits': jsonEncode({'0000-00-00': ['a']}),
    'weeklyGoals': jsonEncode({
      '0000-00-00': [if (habit.perWeek != null) 'a*${habit.perWeek}'],
    }),
    'completions': jsonEncode({
      for (final d in full) AppState.dayKey(_dec(d)): ['a'],
    }),
  });
  final s = await AppState.load();
  s.clock = () => now ?? _now;
  for (final a in alarms) {
    s.upsertAlarm(a);
  }
  return s;
}

void main() {
  group('skip', () {
    test('leaves out one ring, survives saving, and can be undone', () async {
      final s = await _state(alarms: [_daily()]);
      s.skipNext(s.alarms.single);
      final a = AlarmConfig.fromJson(
          jsonDecode(jsonEncode(s.alarms.single.toJson())) as Map<String, dynamic>);
      expect(a.nextOccurrence(_now), _dec(26, 7, 30));
      expect(a.skippedAfter(_now), _dec(25, 7, 30));
      // Over once that time has passed.
      expect(a.skippedAfter(_dec(25, 8)), isNull);
      expect(a.nextOccurrence(_dec(26, 8)), _dec(27, 7, 30));
      s.undoSkip(s.alarms.single);
      expect(s.alarms.single.nextOccurrence(_now), _dec(25, 7, 30));
    });
    test('one that rings once is turned off', () async {
      final s = await _state(alarms: [AlarmConfig(id: 1, hour: 7, minute: 30)]);
      s.skipNext(s.alarms.single);
      expect(s.alarms.single.enabled, isFalse);
    });
    test('the watch, the check and the bedtime follow it', () async {
      final s = await _state(alarms: [_daily()]);
      s.skipNext(s.alarms.single);
      expect(selectWearPlan(s.alarms, _now).alarmTimeMillis,
          _dec(26, 7, 30).millisecondsSinceEpoch);
      final p = planNight(
          now: _now,
          checkEnabled: true,
          checkMinutes: 21 * 60,
          sleepMinutes: 8 * 60,
          alarms: s.alarms,
          clock: (t) => '${t.hour}:${t.minute}');
      expect(p.first.title, 'No alarm in the morning');
      expect(p.where((r) => r.title.startsWith('Bed')).first.when, _dec(25, 23));
    });
  });

  group('break', () {
    test('is 14 days at most, and the next one 7 days later', () async {
      final s = await _state();
      s.setBreak(_dec(24 + 60), ring: true);
      expect(s.currentBreak!.to, _dec(24 + maxBreakDays - 1));
      s.setBreak(_dec(25), ring: true);
      expect(s.currentBreak!.to, _dec(25));
      s.clock = () => _dec(26, 9);
      expect(s.currentBreak, isNull);
      expect(s.breakAllowedFrom, _dec(33));
      s.setBreak(_dec(27), ring: true);
      expect(s.currentBreak, isNull);
      s.clock = () => _dec(33, 9);
      s.setBreak(_dec(33), ring: true);
      expect(s.currentBreak, isNotNull);
      expect(s.onBreak(_dec(24)), isTrue);
    });
    test('changing it cannot make it longer than 14 days from its start', () async {
      final s = await _state();
      s.setBreak(_dec(26), ring: true);
      s.clock = () => _dec(26, 9);
      s.setBreak(_dec(60), ring: true);
      expect(s.currentBreak!.to, _dec(37));
    });
    test('a missed day costs nothing, a full one counts', () async {
      // Five full days, then a break on the 24th.
      final s = await _state(full: [19, 20, 21, 22, 23]);
      final before = s.freezes;
      s.setBreak(_dec(27), ring: true);
      s.clock = () => _dec(26, 9);
      expect([s.streak, s.freezes], [5, before]);
      s.setDone('a', true);
      expect(s.streak, 6);
      // Normal days count again: the 28th is missed.
      s.clock = () => _dec(29, 9);
      expect(s.isFrozen(_dec(27)), isFalse);
      expect(s.streak == 6 && s.freezes == before, isFalse);
    });
    test('ended early, today counts and the days before stay covered', () async {
      final s = await _state(alarms: [_daily()]);
      s.setBreak(_dec(30), ring: false);
      s.clock = () => _dec(26, 9);
      s.endBreak();
      expect([24, 25, 26].map((d) => s.onBreak(_dec(d))), [true, true, false]);
      expect(s.alarms.single.nextOccurrence(_dec(26, 9)), _dec(27, 7, 30));
      expect(s.breakAllowedFrom, _dec(33));
    });
    test('silent alarms start again by themselves; a one-time one rings', () async {
      final s = await _state(
          alarms: [_daily(), AlarmConfig(id: 2, hour: 9, minute: 0)]);
      s.setBreak(_dec(27), ring: false);
      expect(s.alarms[0].nextOccurrence(_now), _dec(28, 7, 30));
      expect(s.alarms[1].nextOccurrence(_now), _dec(25, 9));
      s.setBreak(_dec(26), ring: false);
      expect(s.alarms[0].nextOccurrence(_now), _dec(27, 7, 30));
      s.setBreak(_dec(26), ring: true);
      expect(s.alarms[0].nextOccurrence(_now), _dec(25, 7, 30));
    });
    test('is saved, and part of the backup', () async {
      final s = await _state();
      s.setBreak(_dec(27), ring: false);
      expect(s.backupValues.keys, contains('breaks'));
      final again = await AppState.load();
      expect(again.onBreak(_dec(27)), isTrue);
      expect(again.onBreak(_dec(28)), isFalse);
    });
    test('a week with one cannot end the weekly streak', () async {
      final s = await _state(
          habit: const Habit(id: 'a', title: 'A', perWeek: 1), full: [9, 16]);
      s.setBreak(_dec(25), ring: true);
      s.clock = () => _dec(29, 9);
      expect(s.weeksInARow('a'), 2);
    });
    test('"don\'t" habits do not start', () async {
      final s = await _state(
          habit: const Habit(
              id: 'a', title: 'A', kind: HabitKind.dont, target: 30));
      expect(s.dontsToStart(), hasLength(1));
      s.setBreak(_dec(25), ring: true);
      expect(s.dontsToStart(), isEmpty);
    });
    test('evening reminders wait and are planned for after it', () {
      final p = planEveningReminders(
          now: _now,
          enabled: true,
          minutes: 21 * 60,
          isTodayPerfect: false,
          remaining: 1,
          streak: 0,
          onBreak: (d) => d.isBefore(_dec(27)));
      expect(p.first.when, _dec(27, 21));
      expect(p, hasLength(7));
      expect(p.map((r) => r.id).toSet(), hasLength(7));
    });
  });

  // Real time from here: the screens ask the phone's clock.
  for (final size in [const Size(384, 1400), const Size(320, 1800)]) {
    testWidgets('Today and the break screen at ${size.width}', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      if (size.width == 320) t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final s = await _state(alarms: [_daily()]);
      s.clock = DateTime.now;
      Future<void> show(Widget w) async {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(ChangeNotifierProvider.value(
            value: s, child: MaterialApp(home: w)));
        await t.pump(const Duration(seconds: 1));
      }

      await show(const HomeShell());
      await t.tap(find.textContaining('Skip t'));
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('Skipped t'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await t.pump(const Duration(seconds: 1));
      expect(s.alarms.single.quietUntil, isNull);

      await show(Builder(
          builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const BreakScreen())),
              child: const Text('open'))));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Start the break'), 100,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Start the break'));
      await t.pumpAndSettle();
      expect(s.currentBreak!.ring, isFalse);
      await show(const HomeShell());
      expect(find.textContaining('On a break until'), findsOneWidget);
      expect(find.text('3 days left, today included. Repeating alarms are silent.'),
          findsOneWidget);
      // Looking at the app changes nothing; cancelling asks first.
      await t.tap(find.text('Cancel break'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keep it'));
      await t.pumpAndSettle();
      expect(s.currentBreak, isNotNull);
      await t.tap(find.text('Cancel break'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel break').last);
      await t.pumpAndSettle();
      expect(s.currentBreak, isNull);
      expect(find.textContaining('On a break until'), findsNothing);
    });
  }
}
