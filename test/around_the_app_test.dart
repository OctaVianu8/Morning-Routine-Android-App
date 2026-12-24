import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/gym.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/screens/settings/help_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/gym_log.dart';
import 'package:morning_glory/services/home_widget.dart';
import 'package:morning_glory/widgets/gym_parts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

GymEntry _entry(double? kg, int reps) => GymEntry(
    exerciseId: 'squat', day: '2026-12-24', weight: kg, reps: reps, at: 0);

void main() {
  group('pounds', () {
    test('what was typed comes back, for every plate', () {
      for (var lb = 0.25; lb <= 999; lb += 0.25) {
        expect(inUnit(toKg(lb, pounds: true), pounds: true), lb);
      }
    });
    test('results and differences', () {
      final a = _entry(toKg(135, pounds: true), 8);
      final b = _entry(toKg(140, pounds: true), 8);
      expect(resultText(a, pounds: true), '135 lb × 8');
      expect(compareEntries(b, a, pounds: true).text, '+5 lb');
      expect(resultText(_entry(60, 8), pounds: true), '132.3 lb × 8');
    });
    test('is saved with the gym; older data is in kg', () {
      final g = GymLog()..pounds = true;
      expect(GymLog.decode(g.encode()).pounds, isTrue);
      final old = jsonDecode(g.encode()) as Map..remove('pounds');
      expect(GymLog.decode(jsonEncode(old)).pounds, isFalse);
    });
    testWidgets('saving a weight you did not touch leaves it as it is',
        (t) async {
      SharedPreferences.setMockInitialValues({});
      final app = await AppState.load();
      app.changeGym((g) => g.pounds = true);
      GymResult? got;
      await t.pumpWidget(ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
              home: Scaffold(
                  body: Builder(
                      builder: (context) => TextButton(
                          onPressed: () async => got = await askResult(
                              context, app.gym.exercise('squat')!,
                              from: _entry(60, 8)),
                          child: const Text('open')))))));
      Future<void> open() async {
        await t.tap(find.text('open'));
        await t.pumpAndSettle();
      }

      await open();
      expect(find.text('Weight in lb'), findsOneWidget);
      expect(find.text('132.3'), findsOneWidget);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(got!.weight, 60);
      await open();
      await t.enterText(find.byType(TextField).first, '135');
      await t.tap(find.byTooltip('More weight in lb'));
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(got!.weight, toKg(140, pounds: true));
    });
  });

  group('widget', () {
    final now = DateTime(2026, 12, 24, 12); // Thursday
    DateTime dec(int d, [int h = 0, int m = 0]) => DateTime(2026, 12, d, h, m);
    Future<AppState> state() async {
      SharedPreferences.setMockInitialValues({
        'habits': jsonEncode([
          const Habit(id: 'a', title: 'Secret').toJson(),
          const Habit(id: 'b', title: 'B').toJson(),
        ]),
        'requiredHabits': jsonEncode({
          '0000-00-00': ['a', 'b'],
        }),
        'completions': jsonEncode({
          for (final d in [22, 23]) AppState.dayKey(dec(d)): ['a', 'b'],
          AppState.dayKey(dec(24)): ['a'],
        }),
      });
      return (await AppState.load())..clock = () => now;
    }

    test('knows today and the days after it, and names no habit', () async {
      final s = await state();
      final raw = widgetPlan(s, now);
      expect(raw, isNot(contains('Secret')));
      final days = (jsonDecode(raw) as Map)['days'] as List;
      Map day(int i) => days[i] as Map;
      expect(day(0)['left'], 1);
      expect(day(0)['streak'], 2);
      expect(day(1)['left'], 2);
      expect(day(1)['from'], dec(25).millisecondsSinceEpoch);
      // Thursday was not finished and there is no freeze.
      expect(day(1)['streak'], 0);
    });
    test('during a break the streak waits', () async {
      final s = await state();
      s.setBreak(dec(26), ring: true);
      final days = (jsonDecode(widgetPlan(s, now)) as Map)['days'] as List;
      expect([for (final d in days.take(4)) (d as Map)['pause']],
          [true, true, true, false]);
      expect([for (final d in days.take(5)) (d as Map)['streak']],
          [2, 2, 2, 2, 0]);
    });
    test('has every ring, without the skipped one', () async {
      final s = await state();
      s.upsertAlarm(AlarmConfig(id: 1, hour: 7, minute: 30, weekdays: {1, 5}));
      s.upsertAlarm(AlarmConfig(id: 2, hour: 9, minute: 0));
      s.upsertAlarm(AlarmConfig(id: 3, hour: 8, minute: 0, enabled: false));
      List<Object?> rings() =>
          ((jsonDecode(widgetPlan(s, now)) as Map)['rings'] as List)
              .take(3)
              .toList();
      expect(rings(), [
        for (final d in [dec(25, 7, 30), dec(25, 9), dec(28, 7, 30)])
          d.millisecondsSinceEpoch,
      ]);
      s.skipNext(s.alarms.firstWhere((a) => a.id == 1));
      expect(rings().first, dec(25, 9).millisecondsSinceEpoch);
    });
  });

  for (final big in [false, true]) {
    testWidgets('help answers and opens an email${big ? ', large text' : ''}',
        (t) async {
      if (big) {
        t.view.physicalSize = const Size(320, 640);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      }
      const ch = MethodChannel('morning_glory/habits');
      final calls = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
        calls.add(c);
        return false; // no email app
      });
      addTearDown(() => t.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(ch, null));
      await t.pumpWidget(const MaterialApp(home: HelpScreen()));
      await t.tap(find.text("My alarm didn't ring"));
      await t.pumpAndSettle();
      expect(find.textContaining('rings for real'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Report a problem'), 100,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Report a problem'));
      await t.pumpAndSettle();
      expect(calls.single.arguments, {'to': supportEmail});
      expect(find.textContaining('No email app found'), findsOneWidget);
    });
  }
}
