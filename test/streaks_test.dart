import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/habit_logic.dart';
import 'package:morning_glory/services/streaks.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 'x' = full day, '.' = missed; the last one is today.
Streak run(String days, {int freezesFrom = 0}) {
  final today = DateTime(2026, 12, 24);
  DateTime day(int i) =>
      DateTime(today.year, today.month, today.day - (days.length - 1 - i));
  final full = {
    for (var i = 0; i < days.length; i++)
      if (days[i] == 'x') AppState.dayKey(day(i)),
  };
  return countStreak(
      first: day(0),
      today: today,
      freezesFrom: AppState.dayKey(day(freezesFrom)),
      dayKey: AppState.dayKey,
      isFull: (d) => full.contains(AppState.dayKey(d)));
}

void main() {
  group('countStreak', () {
    test('today unfinished does not break it', () {
      expect(run('xxx.').streak, 3);
      expect(run('xxxx').streak, 4);
      expect(run('.').streak, 0);
      expect(run('xx.x').streak, 1);
    });
    test('five full days in a row earn a freeze, today included', () {
      expect(run('xxxx.').freezes, 0);
      expect(run('xxxxx').freezes, 1);
      expect(run('xxxx.').toNext, 1);
    });
    test('a missed day uses one: the streak stays but does not grow', () {
      final s = run('xxxxx.x');
      expect(s.streak, 6);
      expect(s.freezes, 0);
      expect(s.frozen, {'2026-12-23'});
    });
    test('without one left it breaks', () {
      expect(run('xxxxx..x').streak, 1);
      expect(run('xxxx.x').streak, 1);
    });
    test('a frozen day starts the five over', () {
      expect(run('xxxxx.xxxx').freezes, 0);
      expect(run('xxxxx.xxxxx').freezes, 1);
    });
    test('three at most', () {
      expect(run('x' * 30).freezes, 3);
      expect(run('${'x' * 30}....').streak, 30);
      expect(run('${'x' * 30}.....').streak, 0);
    });
    test('a streak of 0 uses none', () {
      expect(run('${'x' * 15}....x').streak, 1);
      expect(run('${'x' * 15}....x').freezes, 0);
    });
    test('days before the update earn and use none', () {
      final old = run('xxxxxxxxxx', freezesFrom: 9);
      expect([old.streak, old.freezes], [10, 0]);
      expect(run('xxxxx.x', freezesFrom: 6).streak, 1);
      expect(run('xxxxx.x', freezesFrom: 6).frozen, isEmpty);
    });
  });

  group('AppState', () {
    DateTime ago(int d) {
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day - d);
    }

    Map<String, Object> saved(Iterable<int> full, {Map<String, Object> more = const {}}) => {
          'habits': jsonEncode([const Habit(id: 'a', title: 'A').toJson()]),
          'requiredHabits': jsonEncode({'0000-00-00': ['a']}),
          'completions': jsonEncode({
            for (final d in full) AppState.dayKey(ago(d)): ['a'],
          }),
          'bestStreak': 25,
          ...more,
        };

    test('an update keeps the streak and the best, and starts with 0 freezes', () async {
      SharedPreferences.setMockInitialValues(saved([for (var d = 1; d <= 12; d++) d]));
      final s = await AppState.load();
      expect([s.streak, s.bestStreak, s.freezes], [12, 25, 0]);
      expect((await AppState.load()).freezes, 0);
    });

    test('a missed day is frozen, and ticking today goes on', () async {
      SharedPreferences.setMockInitialValues(saved(
          [2, 3, 4, 5, 6],
          more: {'freezesFrom': AppState.dayKey(ago(10))}));
      final s = await AppState.load();
      expect([s.streak, s.freezes], [5, 0]);
      expect(s.isFrozen(ago(1)), isTrue);
      s.setDone('a', true);
      expect(s.streak, 6);
      s.setDone('a', false);
      expect(s.streak, 5);
    });

    test('an attempt that ended last night ticks last night', () async {
      SharedPreferences.setMockInitialValues(saved([]));
      final s = await AppState.load();
      final end = ago(1).add(const Duration(hours: 22));
      s.startAttempt(HabitAttempt(
          habitId: 'a', kind: HabitKind.focus, startedAt: end, endsAt: end));
      s.reconcileAttempt(DateTime.now());
      expect([s.isDone('a'), s.isDone('a', ago(1))], [false, true]);
    });
  });
}
