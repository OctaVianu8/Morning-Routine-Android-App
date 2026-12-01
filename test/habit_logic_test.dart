import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/habit_logic.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('old JSON without new fields loads with defaults', () {
    final h = Habit.fromJson({'id': 'x', 'title': 'X'});
    expect(h.kind, HabitKind.check);
    expect(h.partOfDay, PartOfDay.morning);
    expect(h.target, isNull);
    expect(h.blockedPackages, isEmpty);
  });

  test('round trip keeps interactive fields', () {
    const h = Habit(
        id: 'f',
        title: 'F',
        kind: HabitKind.focus,
        target: 30,
        blockedPackages: ['com.instagram.android'],
        partOfDay: PartOfDay.evening);
    final r = Habit.fromJson(h.toJson());
    expect(r.kind, HabitKind.focus);
    expect(r.target, 30);
    expect(r.blockedPackages, ['com.instagram.android']);
    expect(r.partOfDay, PartOfDay.evening);
  });

  test('focusOutcome', () {
    final end = DateTime(2026, 1, 1, 10);
    expect(focusOutcome(endsAt: end, gaveUp: false, now: end.subtract(const Duration(seconds: 1))),
        FocusOutcome.running);
    expect(focusOutcome(endsAt: end, gaveUp: false, now: end), FocusOutcome.done);
    expect(focusOutcome(endsAt: end, gaveUp: true, now: end.add(const Duration(hours: 1))),
        FocusOutcome.failed);
  });

  test('stepsSince', () {
    expect(stepsSince(1000, 1500), 500);
    expect(stepsSince(1000, 1000), 0);
    expect(stepsSince(5000, 120), 120);
  });

  test('groupByPartOfDay', () {
    const a = Habit(id: 'a', title: 'A', partOfDay: PartOfDay.evening);
    const b = Habit(id: 'b', title: 'B');
    const c = Habit(id: 'c', title: 'C', partOfDay: PartOfDay.evening);
    final g = groupByPartOfDay([a, b, c]);
    expect(g.length, 2);
    expect(g[0].$1, PartOfDay.morning);
    expect(g[0].$2, [b]);
    expect(g[1].$1, PartOfDay.evening);
    expect(g[1].$2, [a, c]);
  });

  group('AppState attempts', () {
    final start = DateTime.now(); // setDone stamps the real today
    HabitAttempt focus(String id) => HabitAttempt(
        habitId: id,
        kind: HabitKind.focus,
        startedAt: start,
        endsAt: start.add(const Duration(minutes: 30)));


    test('startAttempt refuses a second attempt', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await AppState.load();
      expect(s.startAttempt(focus('a')), isTrue);
      expect(s.startAttempt(focus('b')), isFalse);
      expect(s.activeAttempt!.habitId, 'a');
    });

    test('reconcileFocus ticks once after endsAt and clears', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await AppState.load();
      s.startAttempt(focus('water'));
      final s2 = await AppState.load();
      expect(s2.activeAttempt, isNotNull);
      final late = start.add(const Duration(minutes: 31));
      s2.reconcileFocus(late);
      expect(s2.isDone('water', late), isTrue);
      expect(s2.activeAttempt, isNull);
      s2.reconcileFocus(late);
      expect(s2.isDone('water', late), isTrue);
    });

    test('a phone-down attempt does not survive an app restart', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await AppState.load();
      s.startAttempt(HabitAttempt(
          habitId: 'outside',
          kind: HabitKind.phoneDown,
          startedAt: start,
          endsAt: start.add(const Duration(minutes: 5))));
      final s2 = await AppState.load();
      expect(s2.activeAttempt, isNull);
      expect(s2.isDone('outside'), isFalse);
    });

    test('reconcileFocus before endsAt does nothing', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await AppState.load();
      s.startAttempt(focus('water'));
      s.reconcileFocus(start.add(const Duration(minutes: 29)));
      expect(s.activeAttempt, isNotNull);
      expect(s.isDone('water', start), isFalse);
    });
  });
}
