import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/screens/focus_screen.dart';
import 'package:morning_glory/screens/friends_screen.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/screens/math_challenge_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _settingsPages = [
  'Account',
  'Alarm & dismissal',
  'Voice & briefing',
  'Reminders',
  'Smart watch',
  'Permissions & reliability',
  'What this app can do',
  "What's new",
];

/// Opens every Settings sub-screen, scrolls through it, and comes back.
Future<void> _visitSettings(WidgetTester tester) async {
  for (final page in _settingsPages) {
    await tester.ensureVisible(find.text(page));
    await tester.pumpAndSettle();
    await tester.tap(find.text(page));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull, reason: page);
    await tester.pageBack();
    await tester.pumpAndSettle();
  }
}

Future<AppState> _pump(WidgetTester tester, Size size,
    {Widget? home, double textScale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final state = await AppState.load();
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: state,
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home ?? const HomeShell(),
    ),
  ));
  await tester.pump();
  return state;
}

void main() {
  streakTests();
  testWidgets('FocusScreen with no blocked apps disables Start', (tester) async {
    await _pump(tester, const Size(412, 915),
        home: FocusScreen(
            habit: Habit(
                id: 'f', title: 'Focus', kind: HabitKind.focus, target: 30)));
    final btn = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(btn.onPressed, isNull);
    expect(find.text('Choose apps to block'), findsOneWidget);
  });

  testWidgets('Today groups habits by part of day', (tester) async {
    final state = await _pump(tester, const Size(412, 915));
    state.upsertHabit(Habit(
        id: 'w', title: 'Walk', kind: HabitKind.steps, target: 1000,
        partOfDay: PartOfDay.afternoon));
    await tester.pump();
    expect(find.text('Morning checklist'), findsOneWidget);
    expect(find.text('Checklist'), findsNothing);
    expect(find.text('Afternoon'), findsOneWidget);
  });

  for (final size in const [Size(360, 640), Size(412, 915)]) {
    testWidgets('tabs render without layout errors at $size', (tester) async {
      final state = await _pump(tester, size);
      expect(find.text('day streak'), findsOneWidget);

      state.upsertAlarm(AlarmConfig(
          id: 1, hour: 7, minute: 0, weekdays: {1, 2, 3, 4, 5}, label: 'Work'));
      await tester.pump();

      await tester.tap(find.text('Alarms').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Work'), findsOneWidget);

      await tester.tap(find.text('Limits').last);
      await tester.pumpAndSettle();
      expect(find.text('Add limit'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Friends').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Settings').last);
      await tester.pumpAndSettle();
      await _visitSettings(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no friends yet: says why, and invites through the share sheet',
      (tester) async {
    const ch = MethodChannel('morning_glory/habits');
    final m = tester.binding.defaultBinaryMessenger;
    Object? shared;
    m.setMockMethodCallHandler(ch, (c) async {
      if (c.method == 'share') shared = (c.arguments as Map)['text'];
      return true;
    });
    addTearDown(() => m.setMockMethodCallHandler(ch, null));
    await _pump(tester, const Size(320, 640), textScale: 2,
        home: const Scaffold(
            body: SingleChildScrollView(child: FriendsBody(code: 'MG-7K2P'))));
    await tester.pumpAndSettle();
    expect(find.text("See each other's streaks"), findsOneWidget);
    await tester.ensureVisible(find.text('Invite a friend'));
    await tester.tap(find.text('Invite a friend'));
    await tester.pumpAndSettle();
    expect(shared, contains('MG-7K2P'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('every tab and settings page reflows at 200% text size',
      (tester) async {
    final state = await _pump(tester, const Size(412, 915), textScale: 2);
    state.upsertAlarm(AlarmConfig(
        id: 1, hour: 7, minute: 0, weekdays: {1, 2, 3, 4, 5}, label: 'Work'));
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -400));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Alarms').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Limits').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await _visitSettings(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('alarm editor opens and saves', (tester) async {
    final state = await _pump(tester, const Size(360, 640));
    await tester.tap(find.text('Alarms').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Save'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(state.alarms, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('math challenge renders', (tester) async {
    await _pump(tester, const Size(360, 640),
        home: const MathChallengeScreen(problems: 3));
    expect(find.textContaining('1 of 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

// Appended: streak behaviour.
void streakTests() {
  testWidgets('completing the routine lights the streak and celebrates', (tester) async {
    final state = await _pump(tester, const Size(412, 915));
    expect(find.text('day streak'), findsOneWidget);
    expect(state.streak, 0);

    for (final h in state.enabledHabits) {
      state.setDone(h.id, true);
    }
    await tester.pump(); // card sees the transition
    await tester.pump(const Duration(milliseconds: 500)); // deferred dialog
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Streak started!'), findsOneWidget);
    expect(state.streak, 1);
    expect(state.bestStreak, 1);

    await tester.pump(const Duration(seconds: 4)); // confetti finishes
    await tester.tap(find.text('Keep it going'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Streak started!'), findsNothing);
    expect(find.textContaining('See you tomorrow'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Un-ticking breaks today but the record stays.
    state.setDone(state.enabledHabits.first.id, false);
    await tester.pump(const Duration(seconds: 1));
    expect(state.streak, 0);
    expect(state.bestStreak, 1);
  });
}
