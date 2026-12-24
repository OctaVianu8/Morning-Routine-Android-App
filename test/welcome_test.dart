import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/main.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/screens/alarm_edit_screen.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/screens/settings/features_screen.dart';
import 'package:morning_glory/screens/welcome_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppState> _load([Map<String, Object> saved = const {}]) {
  SharedPreferences.setMockInitialValues(saved);
  return AppState.load();
}

Future<void> _show(WidgetTester tester, AppState state, Widget app,
    {Size size = const Size(412, 915), double textScale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: app is MorningGloryApp ? app : MaterialApp(home: app)));
  await tester.pumpAndSettle();
}

const _app = MorningGloryApp(ringing: Stream.empty());

/// Taps [text], scrolling to it first when it is in the list. A target that is
/// off the screen or covered fails the test.
Future<void> _tap(WidgetTester tester, String text) async {
  final f = find.text(text);
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, 100,
        scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  expect(f.hitTestable(), findsOneWidget, reason: '"$text" can\'t be tapped');
  await tester.tap(f);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: text);
}

/// Scrolls through the step, so a row that doesn't fit is noticed.
Future<void> _scrollThrough(WidgetTester tester) async {
  for (final dy in [-300.0, -300.0, -300.0, 900.0]) {
    await tester.drag(find.byType(ListView).first, Offset(0, dy));
    await tester.pumpAndSettle();
  }
  expect(tester.takeException(), isNull);
}

void main() {
  setUp(() {
    // Android with Instagram installed, and Accessibility off.
    const channel = MethodChannel('morning_glory/habits');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
              'launchableApps' => [
                  {'package': 'com.instagram.android', 'label': 'Instagram'},
                ],
              'blockerEnabled' => false,
              _ => null,
            });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  test('only a new install gets the welcome, until it is over', () async {
    var app = await _load();
    expect(app.welcoming, isTrue);
    expect(app.hasOwnData, isFalse, reason: 'signing in restores cleanly');
    expect({for (final h in app.enabledHabits) h.id}, {'water', 'bed'});
    // Closed halfway: still there.
    expect((await AppState.load()).welcoming, isTrue);
    app.finishWelcome();
    app = await AppState.load();
    expect(app.welcoming, isFalse);
    expect({for (final h in app.enabledHabits) h.id}, {'water', 'bed'});
  });

  test('a phone that already had the app keeps its habits', () async {
    final app = await _load({
      'requiredHabits': '{"0000-00-00":["water"]}',
      'freezesFrom': '2026-12-20',
    });
    expect(app.welcoming, isFalse);
    expect(app.enabledHabits, hasLength(5));
  });

  for (final (size, scale) in const [
    (Size(412, 915), 1.0),
    (Size(360, 640), 1.0),
    (Size(320, 568), 2.0),
  ]) {
    testWidgets('sets everything up at $size, text x$scale', (tester) async {
      final state = await _load();
      await _show(tester, state, _app, size: size, textScale: scale);
      expect(find.byType(HomeShell), findsNothing);
      await _scrollThrough(tester);
      await _tap(tester, 'Get started');
      await _scrollThrough(tester);
      await _tap(tester, 'Getting up');
      await _tap(tester, 'Building habits');
      await _tap(tester, 'Less phone time');
      await _tap(tester, 'Continue');

      await _scrollThrough(tester);
      await _tap(tester, 'Sat');
      expect(state.alarms, isEmpty);
      await _tap(tester, 'Set alarm');
      expect(state.alarms.single.weekdays, {1, 2, 3, 4, 5, 6});

      await _scrollThrough(tester);
      await _tap(tester, 'Drink yogurt');
      await _tap(tester, 'Use these habits');
      expect({for (final h in state.enabledHabits) h.id},
          {'water', 'bed', 'yogurt'});

      await _scrollThrough(tester);
      await _tap(tester, 'Choose apps');
      // The row in the sheet; the button is behind it.
      await tester.tap(find.text('Choose apps').last);
      await tester.pumpAndSettle();
      await _tap(tester, 'Instagram');
      await _tap(tester, 'Done (1)');
      await _tap(tester, state.limitPresets.first.name);
      expect(state.limits.single.sites, ['instagram.com']);
      await tester.pump(const Duration(seconds: 5)); // "Undo" goes away
      await tester.pumpAndSettle();
      await _tap(tester, 'Continue');

      await _scrollThrough(tester);
      for (final p in ['Notifications', 'Camera', 'Accessibility']) {
        await tester.scrollUntilVisible(find.text(p), 100,
            scrollable: find.byType(Scrollable).first);
      }
      await _tap(tester, 'Continue');

      await _scrollThrough(tester);
      await _tap(tester, 'Continue without an account');
      expect(find.byType(HomeShell), findsOneWidget);
      expect(state.welcoming, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('skipping everything saves nothing', (tester) async {
    final state = await _load();
    await _show(tester, state, _app);
    await _tap(tester, 'Get started');
    await _tap(tester, 'Getting up');
    await _tap(tester, 'Continue');
    await _tap(tester, 'Skip'); // the alarm
    await _tap(tester, 'Skip'); // permissions
    await _tap(tester, 'Continue without an account');
    expect(state.hasOwnData, isFalse);
    expect(find.byType(HomeShell), findsOneWidget);
  });

  testWidgets('going back and confirming again changes the same alarm',
      (tester) async {
    final state = await _load();
    await _show(tester, state, _app);
    await _tap(tester, 'Get started');
    await _tap(tester, 'Getting up');
    await _tap(tester, 'Continue');
    await _tap(tester, 'Set alarm');
    await tester.binding.handlePopRoute(); // Android's Back
    await tester.pumpAndSettle();
    await _tap(tester, 'Sun');
    await _tap(tester, 'Set alarm');
    expect(state.alarms.single.weekdays, contains(7));
  });

  testWidgets('the suggested pushups become the default', (tester) async {
    final state = await _load();
    await _show(tester, state, _app, size: const Size(412, 1400));
    await _tap(tester, 'Get started');
    await _tap(tester, 'Getting up');
    await _tap(tester, 'Continue');
    await _tap(tester, 'Set alarm');
    expect(state.settings.pushupTarget, 10);
    expect(state.pushupTargetFor(state.alarms.single.id), 10);
    await _tap(tester, 'Continue'); // permissions
    await _tap(tester, 'Test my alarm');
    expect(find.text('Ring in one minute'), findsOneWidget);
  });

  testWidgets('with math there is nothing about pushups or the camera',
      (tester) async {
    final state = await _load();
    await _show(tester, state, _app, size: const Size(412, 1400));
    await _tap(tester, 'Get started');
    await _tap(tester, 'Getting up');
    await _tap(tester, 'Continue');
    await _tap(tester, 'Math');
    expect(find.text('Try 3 pushups'), findsNothing);
    await _tap(tester, 'Set alarm');
    expect(state.alarms.single.math, isTrue);
    expect(state.settings.pushupTarget, 20);
    expect(find.text('Open over the lock screen'), findsOneWidget);
    expect(find.text('Camera'), findsNothing);
  });

  testWidgets('the last pushup alarm offers to turn the habit off',
      (tester) async {
    for (final (answer, on) in [('Keep it', true), ('Turn off', false)]) {
      final state = await _load();
      state
        ..finishWelcome()
        ..setEnabledHabits({'bed', 'pushups'})
        ..upsertAlarm(AlarmConfig(id: 1, hour: 7, minute: 0))
        ..upsertAlarm(AlarmConfig(id: 2, hour: 8, minute: 0));
      Future<void> toMath(int id) async {
        await tester.pumpWidget(const SizedBox());
        await _show(
            tester,
            state,
            Builder(
                builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => AlarmEditScreen(
                                existing: state.alarmById(id)))),
                    child: const Text('Edit'))),
            size: const Size(412, 1600));
        await _tap(tester, 'Edit');
        await _tap(tester, 'Math');
        await _tap(tester, 'Save');
      }

      await toMath(1);
      expect(find.text(answer), findsNothing, reason: 'the other has pushups');
      await toMath(2);
      await _tap(tester, answer);
      expect(state.enabledHabits.any((h) => h.id == 'pushups'), on);
      expect(state.enabledHabits.any((h) => h.id == 'bed'), isTrue);
    }
  });

  testWidgets('a restored backup skips the setup, not the permissions',
      (tester) async {
    final state = await _load();
    await _show(
        tester,
        state,
        WelcomeScreen(signIn: (_) async {
          state.upsertAlarm(AlarmConfig(
              id: 1, hour: 9, minute: 30, weekdays: {1}, enabled: true));
          return true;
        }));
    await _tap(tester, 'I already have an account');
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('Accessibility'), findsNothing);
    await _tap(tester, 'Continue');
    expect(find.textContaining('9:30'), findsOneWidget);
  });

  testWidgets('a replay changes nothing and returns to the list',
      (tester) async {
    final state = await _load();
    state
      ..finishWelcome()
      ..setEnabledHabits({'bed'})
      ..upsertAlarm(AlarmConfig(
          id: 1, hour: 9, minute: 30, weekdays: {1}, enabled: true));
    final before = state.backupValues;
    await _show(tester, state, const FeaturesScreen());
    await _tap(tester, 'Show the welcome again');
    await _tap(tester, 'Get started');
    for (final g in ['Getting up', 'Building habits', 'Less phone time']) {
      await _tap(tester, g);
    }
    await _tap(tester, 'Continue');
    for (var i = 0; i < 4; i++) {
      await _tap(tester, 'Skip');
    }
    await _tap(tester, 'Continue without an account');
    expect(find.byType(FeaturesScreen), findsOneWidget);
    expect(state.backupValues, before);
  });

  testWidgets('the last step leads to the features, and those to a tab',
      (tester) async {
    final state = await _load();
    await _show(tester, state, _app);
    await _tap(tester, 'Get started');
    await _tap(tester, 'Skip');
    await _tap(tester, "There's more to explore");
    expect(find.byType(FeaturesScreen), findsOneWidget);
    await _tap(tester, 'Pushup alarm');
    expect(find.text('No alarms yet'), findsOneWidget);
  });
}
