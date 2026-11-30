import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/app_settings.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/evening_plan.dart';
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

  test('AppSettings evening round trip and legacy', () {
    const s = AppSettings(eveningReminderEnabled: false, eveningReminderMinutes: 1234);
    final r = AppSettings.fromJson(s.toJson());
    expect(r.eveningReminderEnabled, false);
    expect(r.eveningReminderMinutes, 1234);
    final legacy = AppSettings.fromJson({'pushupTarget': 10});
    expect(legacy.eveningReminderEnabled, true);
    expect(legacy.eveningReminderMinutes, 21 * 60);
    expect(s.copyWith(eveningReminderMinutes: 60).eveningReminderMinutes, 60);
  });

  test('editing yesterday restores the streak and best streak', () async {
    SharedPreferences.setMockInitialValues({});
    final app = await AppState.load();
    final now = DateTime.now();
    final y = DateTime(now.year, now.month, now.day - 1);
    for (var i = 2; i <= 4; i++) {
      for (final h in app.enabledHabits) {
        app.setDone(h.id, true, DateTime(now.year, now.month, now.day - i));
      }
    }
    expect(app.streak, 0);
    for (final h in app.enabledHabits) {
      app.setDone(h.id, true, y);
    }
    expect(app.streak, 4);
    expect(app.bestStreak, 4);
  });

  testWidgets('Today/Yesterday control: tick yesterday, no celebration', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    final now = DateTime.now();
    final y = DateTime(now.year, now.month, now.day - 1);
    final hs = state.enabledHabits;
    for (final h in hs.skip(1)) {
      state.setDone(h.id, true, y);
    }
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: state, child: const MaterialApp(home: HomeShell())));
    await tester.pump();

    // Today lays its sections out eagerly (a Column in a sliver), so the
    // segment exists off-screen; bring it into view before tapping.
    await tester.ensureVisible(find.text('Yesterday'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yesterday'));
    await tester.pumpAndSettle();
    expect(find.textContaining('repairs yesterday'), findsOneWidget);

    await tester.tap(find.text(hs.first.title));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(state.isPerfectDay(y), true);
    expect(state.isDone(hs.first.id), false);
    expect(find.textContaining('streak restored: 1 day'), findsOneWidget);
    expect(find.text('Streak started!'), findsNothing);
    expect(find.text('Keep it going'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
