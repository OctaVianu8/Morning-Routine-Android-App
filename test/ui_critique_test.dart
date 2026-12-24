import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/screens/alarm_edit_screen.dart';
import 'package:morning_glory/screens/focus_screen.dart';
import 'package:morning_glory/screens/habits_edit_screen.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/screens/math_challenge_screen.dart';
import 'package:morning_glory/screens/ring_screen.dart';
import 'package:morning_glory/screens/timer_habit_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/habit_logic.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _focus = Habit(id: 'f', title: 'Deep work', kind: HabitKind.focus, target: 90);
const _timer = Habit(id: 't', title: 'Phone down', kind: HabitKind.phoneDown, target: 5);

Future<AppState> _pump(WidgetTester tester, Widget home,
    {double textScale = 1, void Function(AppState)? setUp}) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final state = await AppState.load();
  setUp?.call(state);
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: state,
    child: MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!),
      home: home,
    ),
  ));
  await tester.pump();
  return state;
}

HabitAttempt _attempt(Habit h, int minutes) => HabitAttempt(
    habitId: h.id,
    kind: h.kind,
    startedAt: DateTime.now(),
    endsAt: DateTime.now().add(Duration(minutes: minutes)));

void main() {
  test('kind summaries', () {
    expect(habitKindSummary(_focus), 'Timer · 90 min · some apps blocked');
    expect(
        habitKindSummary(const Habit(
            id: 's', title: 's', kind: HabitKind.steps, target: 12000)),
        '12,000 steps');
    expect(habitKindSummary(const Habit(id: 'c', title: 'c')), isNull);
    expect([formatCount(999), formatCount(1000), formatCount(1234567)],
        ['999', '1,000', '1,234,567']);
  });

  testWidgets('camera denied while ringing: button works, math is offered at once',
      (tester) async {
    const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
    var requests = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method != 'requestPermissions') return 0;
      requests++;
      return {for (final p in c.arguments as List) p: 0};
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    await _pump(tester, const RingScreen(alarmId: 1),
        setUp: (s) => s.updateSettings(s.settings.copyWith(fallbackEnabled: false)));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Grant camera access').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Grant camera access'));
    await tester.pump(const Duration(seconds: 1));
    expect(requests, 2);

    await tester.tap(find.text('Solve math instead'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(MathChallengeScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('habit form: name and blocked apps are required', (tester) async {
    final state = await _pump(tester, const HabitsEditScreen());
    final before = state.habits.length;
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Give the habit a name'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Deep work');
    await tester.tap(find.text('Checkbox'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timer').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Free to use'));
    await tester.tap(find.text('Free to use'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Without some apps').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Choose at least one app to block'), findsOneWidget);
    expect(state.habits, hasLength(before));
  });

  testWidgets('a deleted habit can be restored in place', (tester) async {
    final state = await _pump(tester, const HabitsEditScreen());
    final ids = [for (final h in state.habits) h.id];
    await tester.tap(find.text(state.habits[1].title));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Delete'));
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(state.habits, hasLength(ids.length - 1));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect([for (final h in state.habits) h.id], ids);
  });

  testWidgets('an alarm deleted in the editor can be restored', (tester) async {
    final alarm = AlarmConfig(id: 1, hour: 7, minute: 0, label: 'Work');
    final state = await _pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => AlarmEditScreen(existing: alarm))),
                child: const Text('open')),
          ),
        ),
        setUp: (s) => s.upsertAlarm(alarm));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(state.alarms, isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(state.alarms.single.id, 1);
  });

  testWidgets('phone-down timer: only a full hold quits', (tester) async {
    const channel = MethodChannel('morning_glory/habits');
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c.method);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final state = await _pump(tester, const TimerHabitScreen(habit: _timer),
        setUp: (s) => s.startAttempt(_attempt(_timer, 5)));

    await tester.tap(find.text('Hold to quit'));
    await tester.pump(const Duration(seconds: 3));
    expect(state.activeAttempt, isNotNull);

    final hold = await tester.startGesture(tester.getCenter(find.text('Hold to quit')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pump();
    await hold.up();
    expect(state.activeAttempt, isNull);
    expect(state.isDone('t'), isFalse);
    expect(calls, contains('unpin'));
    expect(find.textContaining('You left early'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('focus countdown is centred on one line at ${scale}x', (tester) async {
      await _pump(tester, const FocusScreen(habit: _focus),
          textScale: scale, setUp: (s) => s.startAttempt(_attempt(_focus, 89)));
      final time = find.textContaining(RegExp(r'^\d\d:\d\d$'));
      final rect = tester.getRect(time);
      expect(rect.center.dx, closeTo(206, 1));
      expect(rect.width, lessThanOrEqualTo(412 - 2 * 24));
      expect(find.textContaining('Give up (solve'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Today shows Start instead of a dead checkbox', (tester) async {
    final state = await _pump(tester, const HomeShell(), setUp: (s) {
      for (final h in s.habits) {
        s.upsertHabit(h.copyWith(enabled: false));
      }
      s.upsertHabit(_timer);
    });
    expect(find.text('Timer · 5 min · phone off limits'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    state.setDone('t', true);
    await tester.pump();
    expect(find.byType(Checkbox), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
