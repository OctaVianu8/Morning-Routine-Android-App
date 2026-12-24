import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'seed.dart';

DateTime _ago(int days) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - days);
}

void _complete(AppState s, Iterable<int> daysAgo) {
  for (final d in daysAgo) {
    for (final h in s.enabledHabits) {
      s.setDoneOn(h.id, true, _ago(d));
    }
  }
}

const _new = Habit(id: 'new', title: 'New habit');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a new habit counts from today and keeps the past streak', () async {
    final s = await AppState.load();
    _complete(s, [0, 1, 2, 3, 4]);
    s.upsertHabit(_new);
    expect(s.streak, 4); // today now also needs the new habit
    expect(s.requiredIds(_ago(1)), isNot(contains('new')));
    s.setDone('new', true);
    expect(s.streak, 5);
    expect((await AppState.load()).streak, 5);
  });

  test('disabling or deleting a habit does not repair a missed day', () async {
    final s = await AppState.load();
    _complete(s, [1, 2]);
    final missed = s.enabledHabits.first;
    s.setDoneOn(missed.id, false, _ago(1));
    s.upsertHabit(missed.copyWith(enabled: false));
    expect(s.isPerfectDay(_ago(1)), isFalse);
    s.deleteHabit(missed.id);
    expect(s.isPerfectDay(_ago(1)), isFalse);
    expect(s.isPerfectDay(_ago(2)), isTrue);
  });

  test('data from an older version keeps its streak', () async {
    final ids = [for (final h in Habit.recommended) if (h.enabled) h.id];
    SharedPreferences.setMockInitialValues({
      'completions': jsonEncode({
        for (final d in [1, 2, 3]) AppState.dayKey(_ago(d)): ids,
      }),
    });
    final s = await AppState.load();
    expect(s.streak, 3);
    s.upsertHabit(_new);
    expect(s.streak, 3);
  });

  test('one damaged section leaves the others alone and is backed up', () async {
    var s = await AppState.load();
    s.upsertAlarm(AlarmConfig(id: 1, hour: 7, minute: 0));
    s.updateSettings(s.settings.copyWith(pushupTarget: 33));
    _complete(s, [1, 2]);
    final p = await SharedPreferences.getInstance();

    await p.setString('habits', '{bad');
    s = await AppState.load();
    expect(s.alarms, hasLength(1));
    expect(s.settings.pushupTarget, 33);
    expect(s.streak, 2);
    expect(p.getString('habits.corrupt'), '{bad');

    await p.setString('alarms', '{bad');
    s = await AppState.load();
    expect(s.alarms, isEmpty);
    expect(s.settings.pushupTarget, 33);
    expect(s.streak, 2);
  });

  test('one damaged alarm does not drop the others', () async {
    var s = await AppState.load();
    s.upsertAlarm(AlarmConfig(id: 1, hour: 7, minute: 0));
    final p = await SharedPreferences.getInstance();
    final list = jsonDecode(p.getString('alarms')!) as List;
    await p.setString('alarms', jsonEncode([{'id': 'oops'}, ...list]));
    s = await AppState.load();
    expect(s.alarms.single.id, 1);
    expect(p.getString('alarms.corrupt'), contains('oops'));
  });
}
