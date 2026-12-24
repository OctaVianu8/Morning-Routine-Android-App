import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/app_settings.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/screens/settings/alarm_dismissal_screen.dart';
import 'package:morning_glory/screens/today_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/evening_plan.dart';
import 'package:morning_glory/services/reminder_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<PlannedReminder> plan(DateTime now,
        {bool enabled = true, bool perfect = false, int remaining = 3, int streak = 7}) =>
    planEveningReminders(
        now: now,
        enabled: enabled,
        minutes: 21 * 60,
        isTodayPerfect: perfect,
        remaining: remaining,
        streak: streak);

void main() {
  group('planEveningReminders', () {
    final morning = DateTime(2026, 3, 10, 8, 0);
    test('before the time: today + 6 more days, distinct ids', () {
      final p = plan(morning);
      expect(p, hasLength(7));
      expect(p.first.when, DateTime(2026, 3, 10, 21));
      expect(p.last.when, DateTime(2026, 3, 16, 21));
      expect(p.map((e) => e.id).toSet(), hasLength(7));
      expect(p.first.body, contains('3 habits not ticked yet'));
      expect(p.first.body, contains('7-day streak'));
      expect(p[1].body, isNot(contains('3 habits')));
    });
    test('streak omitted when 0, singular wording', () {
      final p = plan(morning, remaining: 1, streak: 0);
      expect(p.first.body, contains('1 habit not ticked'));
      expect(p.first.body, isNot(contains('streak')));
    });
    test('perfect today skips today', () {
      final p = plan(morning, perfect: true);
      expect(p.first.when, DateTime(2026, 3, 11, 21));
      expect(p, hasLength(6));
    });
    test('after the time starts tomorrow', () {
      final p = plan(DateTime(2026, 3, 10, 22, 0));
      expect(p.first.when, DateTime(2026, 3, 11, 21));
    });
    test('disabled yields nothing', () {
      expect(plan(morning, enabled: false), isEmpty);
    });
  });

  group('planNight: alarm check', () {
    // Thursday 24 December 2026.
    List<PlannedReminder> checks(List<AlarmConfig> alarms,
            {DateTime? now, bool enabled = true, int minutes = 23 * 60}) =>
        planNight(
            now: now ?? DateTime(2026, 12, 24, 12),
            checkEnabled: enabled,
            checkMinutes: minutes,
            sleepMinutes: null,
            alarms: alarms,
            clock: (t) => '${t.hour}:${t.minute}');
    final weekdays = AlarmConfig(id: 1, hour: 7, minute: 30, weekdays: {1, 2, 3, 4, 5});

    test('names what rings the next morning, night by night', () {
      final p = checks([weekdays]);
      expect(p, hasLength(7));
      expect(p.first.when, DateTime(2026, 12, 24, 23));
      expect(p[0].title, 'Next alarm: 7:30'); // Friday
      expect(p[1].title, 'No alarm set for the morning'); // Saturday
      expect(p[3].title, 'Next alarm: 7:30'); // Monday
    });
    test('several alarms in order; off ones are left out', () {
      final p = checks([
        AlarmConfig(id: 2, hour: 9, minute: 15, weekdays: {5}),
        weekdays,
        AlarmConfig(id: 3, hour: 6, minute: 0, weekdays: {5}, enabled: false),
      ]);
      expect(p.first.title, 'Next alarms: 7:30, 9:15');
    });
    test('a one-time alarm is only named on the night before it', () {
      final p = checks([AlarmConfig(id: 4, hour: 9, minute: 45)]);
      expect(p[0].title, 'Next alarm: 9:45');
      expect(p[1].title, 'No alarm set for the morning');
      // Rings this afternoon, so not the morning after.
      expect(checks([AlarmConfig(id: 4, hour: 15, minute: 0)]).first.title,
          'No alarm set for the morning');
    });
    test('after midnight, passed and off', () {
      expect(checks([weekdays], minutes: 30).first.title, 'Next alarm: 7:30');
      expect(checks([], now: DateTime(2026, 12, 24, 23, 30)), hasLength(6));
      expect(checks([weekdays], enabled: false), isEmpty);
    });
    test('ids do not meet the evening ones', () {
      expect(checks([]).map((p) => p.id).toSet(), {for (var i = 0; i < 7; i++) 50010 + i});
    });
  });

  group('planNight: bedtime', () {
    // Thursday 24 December 2026.
    List<PlannedReminder> night(List<AlarmConfig> alarms,
            {DateTime? now, bool check = false, int at = 23 * 60, int lead = 30}) =>
        planNight(
            now: now ?? DateTime(2026, 12, 24, 12),
            checkEnabled: check,
            checkMinutes: at,
            sleepMinutes: 8 * 60,
            leadMinutes: lead,
            alarms: alarms,
            clock: (t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}');
    AlarmConfig daily(int h, int m) =>
        AlarmConfig(id: h * 60 + m, hour: h, minute: m, weekdays: {1, 2, 3, 4, 5, 6, 7});

    test('counts back from the first morning alarm, every night', () {
      final p = night([daily(8, 0), daily(7, 30)]);
      expect(p, hasLength(7));
      expect(p.first.when, DateTime(2026, 12, 24, 23));
      expect(p.first.title, 'Bed by 23:30 for 8 hours of sleep');
      expect(p.first.body, 'Your alarm rings at 7:30.');
      expect(p.map((r) => r.id).toSet(), {for (var i = 1; i <= 7; i++) 50020 + i});
    });
    test('no morning alarm, no reminder', () {
      expect(night([]), isEmpty);
      expect(night([daily(15, 0), daily(1, 0)]), isEmpty);
      final off = AlarmConfig(id: 1, hour: 7, minute: 0, enabled: false);
      expect(night([off]), isEmpty);
    });
    test('a one-time alarm counts once', () {
      final p = night([AlarmConfig(id: 1, hour: 7, minute: 0)]);
      expect(p.single.when, DateTime(2026, 12, 24, 22, 30));
    });
    test('after midnight it still counts for this morning', () {
      final p = night([daily(9, 30)], now: DateTime(2026, 12, 25, 0, 30));
      expect(p.first.when, DateTime(2026, 12, 25, 1));
    });
    test('close to the alarm check they are one, at the earlier time', () {
      final later = night([daily(8, 0)], check: true); // 23:30
      expect(later, hasLength(7));
      expect(later.first.when, DateTime(2026, 12, 24, 23));
      expect(later.first.title, 'Bed by 0:00 for 8 hours of sleep');
      expect(later.first.body, 'Next alarm: 8:00. Is that right? Tap to change it.');
      expect(night([daily(7, 0)], check: true).first.when,
          DateTime(2026, 12, 24, 22, 30));
    });
    test('further apart they stay two', () {
      final p = night([daily(8, 1)], check: true);
      expect(p.take(2).map((r) => r.when),
          [DateTime(2026, 12, 24, 23), DateTime(2026, 12, 24, 23, 31)]);
    });
    test('once shown together, neither comes again that night', () {
      final tomorrow = DateTime(2026, 12, 25, 12);
      bool tonight(PlannedReminder r) => r.when.isBefore(tomorrow);
      // Shown at 23:00, bedtime alone would be 23:30.
      expect(night([daily(8, 0)], check: true, now: DateTime(2026, 12, 24, 23, 5))
          .where(tonight), isEmpty);
      // Shown at 22:30, the check alone would be 23:00.
      expect(night([daily(7, 0)], check: true, now: DateTime(2026, 12, 24, 22, 40))
          .where(tonight), isEmpty);
      // Shown before midnight, bedtime alone would be 0:10.
      expect(night([daily(8, 40)], check: true, at: 23 * 60 + 45,
          now: DateTime(2026, 12, 25, 0, 5)).where(tonight), isEmpty);
    });
  });

  testWidgets('Today: alarm, briefing, checklist, streak, done or not',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: Scaffold(body: TodayScreen()))));
    await tester.pump();
    void expectOrder() {
      final tops = [
        for (final k in ['alarm', 'briefing', 'checklist', 'streak'])
          tester.getTopLeft(find.byKey(ValueKey(k), skipOffstage: false)).dy,
      ];
      expect(tops, [...tops]..sort());
    }

    expectOrder();
    expect(find.text('Practice pushups', skipOffstage: false), findsNothing);
    for (final h in state.enabledHabits) {
      state.setDone(h.id, true);
    }
    await tester.pump();
    expectOrder();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Practice pushups is in the alarm settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: AlarmDismissalScreen())));
    await tester.pump();
    expect(find.text('Practice pushups'), findsOneWidget);
  });

  testWidgets('tapping the alarm check opens the Alarms tab', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: HomeShell())));
    await tester.pump();
    ReminderService.instance.handlePayload(alarmCheckPayload);
    await tester.pump();
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);
    expect(ReminderService.instance.openAlarmsRequest.value, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  test('AppSettings evening round trip and legacy', () {
    const s = AppSettings(
        eveningReminderEnabled: false,
        eveningReminderMinutes: 1234,
        alarmCheckEnabled: false,
        alarmCheckMinutes: 1300);
    final r = AppSettings.fromJson(s.toJson());
    expect([r.alarmCheckEnabled, r.alarmCheckMinutes], [false, 1300]);
    expect(r.eveningReminderEnabled, false);
    expect(r.eveningReminderMinutes, 1234);
    final legacy = AppSettings.fromJson({'pushupTarget': 10});
    expect(legacy.eveningReminderEnabled, true);
    expect(legacy.eveningReminderMinutes, 21 * 60);
    expect([legacy.alarmCheckEnabled, legacy.alarmCheckMinutes], [true, 23 * 60]);
    expect(s.copyWith(eveningReminderMinutes: 60).eveningReminderMinutes, 60);
  });

  testWidgets('Today has no way back to yesterday', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: Scaffold(body: TodayScreen()))));
    await tester.pump();
    expect(find.textContaining('esterday', skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
