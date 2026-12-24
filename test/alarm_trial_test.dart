import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/main.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/pushup/pose_camera_view.dart';
import 'package:morning_glory/screens/ring_screen.dart';
import 'package:morning_glory/screens/settings/permissions_screen.dart';
import 'package:morning_glory/screens/settings/test_alarm_screen.dart';
import 'package:morning_glory/screens/settings/watch_install_screen.dart';
import 'package:morning_glory/services/alarm_scheduler.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/test_alarm.dart';
import 'package:morning_glory/services/wear_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _planned = DateTime(2026, 12, 24, 17, 42);
DateTime _at(int seconds) => _planned.add(Duration(seconds: seconds));

TestResult _judge({
  int? rang = 1,
  int opened = 2,
  int? shown = 2,
  bool? locked = true,
  bool cameraProblem = false,
  bool sawBody = true,
  bool pushups = true,
}) =>
    judgeTest(
      planned: _planned,
      rangAt: rang == null ? null : _at(rang),
      openedAt: _at(opened),
      shownAt: shown == null ? null : _at(shown),
      locked: locked,
      cameraProblem: cameraProblem,
      sawBody: sawBody,
      pushupsDone: pushups,
    );

List<bool?> _oks(TestResult r) =>
    [for (final s in TestStep.of(math: false)) r.checks[s]!.ok];

/// The app with a test due [due] from now, and what Android was asked.
Future<(AppState, List<String>)> _load({Duration? due, bool math = false}) async {
  final calls = <String>[];
  const channel = MethodChannel('morning_glory/habits');
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(channel, (c) async {
    calls.add(c.method);
    return switch (c.method) {
      'ringInfo' => {
          'rangAt': DateTime.now().millisecondsSinceEpoch,
          'locked': true,
        },
      'canFullScreen' => false,
      'notes' => jsonEncode([
          {'id': 'n', 'text': 'Hello', 'forBlock': false},
        ]),
      _ => null,
    };
  });
  addTearDown(() => m.setMockMethodCallHandler(channel, null));
  SharedPreferences.setMockInitialValues({
    if (due != null)
      'testAlarmPending': [
        DateTime.now().add(due).toIso8601String(),
        '3',
        if (math) 'math',
      ],
  });
  await TestAlarm.instance.load();
  final app = await AppState.load();
  app.upsertHabit(const Habit(
      id: 'd', title: 'No phone', kind: HabitKind.dont, target: 30,
      blockedSites: ['x.com']));
  app.upsertAlarm(AlarmConfig(id: 1, hour: 7, minute: 0, label: 'Real'));
  return (app, calls);
}

Future<void> _show(WidgetTester tester, AppState app, Widget child,
    {bool small = false}) async {
  if (small) {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: child is MorningGloryApp ? child : MaterialApp(home: child)));
  await _step(tester);
}

Future<void> _step(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Pumps until [f] shows up. The alarm plugin's start-up belongs to the real
/// clock, so real time has to pass too.
Future<void> _until(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)));
    await tester.pump(const Duration(milliseconds: 500));
  }
  expect(f, findsOneWidget);
  await _step(tester);
}

void main() {
  // Once, before any widget test's fake clock.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    for (final name in [
      'com.ajinasokan.flutter_fgbg/events',
      'xyz.luan/audioplayers.global/events',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(EventChannel(name),
              MockStreamHandler.inline(onListen: (_, _) {}));
    }
    await AlarmScheduler.instance.init();
  });

  group('the result', () {
    test('everything worked', () {
      final r = _judge();
      expect(_oks(r), [true, true, true, true]);
      expect(r.summary, 'Worked');
    });

    test('late, behind the lock screen, no camera', () {
      final r = _judge(
          rang: 30, opened: 30, shown: 55, cameraProblem: true,
          sawBody: false, pushups: false);
      expect(_oks(r), [false, false, false, null]);
      expect(r.checks[TestStep.rang]!.note, '30 s late');
      expect(r.checks[TestStep.opened]!.note, 'Only after 25 s');
      expect(r.summary, '3 problems');
    });

    test('what was not reached is not a failure', () {
      expect(_oks(_judge(sawBody: false, pushups: false)),
          [true, true, null, null]);
      final unlocked = _judge(locked: false);
      expect(_oks(unlocked), [true, null, true, true]);
      expect(unlocked.checks[TestStep.opened]!.note, 'The phone was unlocked');
      expect(unlocked.summary, 'No problems, but not all tested');
    });

    test('opened by hand much later: the ring was on time', () {
      expect(_oks(_judge(opened: 60, shown: 60, locked: false)),
          [true, false, true, true]);
      expect(_oks(_judge(rang: null, opened: 60, shown: null))[0], isNull);
    });

    test('is saved', () {
      final r = _judge(rang: 30, locked: false);
      final back = TestResult.fromJson(
          jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
      expect(back.at, r.at);
      expect(back.checks, r.checks);
    });
  });

  test('a real alarm within 10 minutes, early wake-up included', () {
    final now = DateTime(2026, 12, 24, 6, 45);
    final until = now.add(const Duration(minutes: 10));
    AlarmConfig alarm({int smart = 0, bool on = true, int minute = 0}) =>
        AlarmConfig(id: 1, hour: 7, minute: minute, enabled: on,
            smartWakeMinutes: smart);
    expect(alarmBefore([alarm()], now, until), isNull);
    expect(alarmBefore([alarm(smart: 10)], now, until), isNotNull);
    expect(alarmBefore([alarm(smart: 10, on: false)], now, until), isNull);
    // Its window has already begun.
    expect(alarmBefore([alarm(smart: 30)], now, until), isNotNull);
  });

  test('rings like the next real alarm', () {
    final now = DateTime(2026, 12, 24, 17);
    final t = testAlarmLike([
      AlarmConfig(id: 1, hour: 16, minute: 0, sound: 'classic'),
      AlarmConfig(id: 2, hour: 7, minute: 0, sound: 'siren', pushupsOverride: 4),
      AlarmConfig(id: 3, hour: 18, minute: 0, enabled: false),
    ], now);
    expect([t.id, t.sound, t.pushupsOverride], [testAlarmId, 'siren', 4]);
    expect(testAlarmLike([], now).pushupsOverride, isNull);
  });

  test('a test of a math alarm checks math, not the camera', () {
    final t = testAlarmLike(
        [AlarmConfig(id: 1, hour: 7, minute: 0, math: true)], _planned);
    expect(t.math, isTrue);
    expect(missedTest(_planned, math: true).checks.keys,
        [TestStep.rang, TestStep.opened, TestStep.math]);
  });

  testWidgets('a math alarm never opens the camera', (tester) async {
    final (app, _) = await _load(due: Duration.zero, math: true);
    app.updateSettings(app.settings.copyWith(mathProblems: 1));
    await _show(tester, app, const RingScreen(alarmId: testAlarmId), small: true);
    expect(find.byType(PushupCameraView), findsNothing);
    await tester.tap(find.text('Solve 1 math problem'));
    await _step(tester);
    final sum = tester
        .widgetList<Text>(find.textContaining('×'))
        .map((t) => RegExp(r'(\d+) × (\d+) \+ (\d+)').firstMatch(t.data!)!)
        .single;
    int n(int i) => int.parse(sum[i]!);
    await tester.enterText(find.byType(TextField), '${n(1) * n(2) + n(3)}');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _until(tester, find.byType(TestAlarmScreen));
    final r = TestAlarm.instance.result!;
    expect(r.checks[TestStep.math]!.ok, isTrue);
    expect(r.checks, isNot(contains(TestStep.camera)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a real alarm uses what it was set to', (tester) async {
    final (app, _) = await _load();
    app.upsertAlarm(app.alarms.single.copyWith(math: true));
    await _show(tester, app, const RingScreen(alarmId: 1));
    expect(find.byType(PushupCameraView), findsNothing);
    expect(find.text('Solve 5 math problems'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('a cleanup leaves the test alone, unless a real alarm comes close',
      () async {
    await _load(due: const Duration(minutes: 1));
    final now = DateTime.now();
    AlarmConfig inMinutes(int m) {
      final t = now.add(Duration(minutes: m));
      return AlarmConfig(id: 1, hour: t.hour, minute: t.minute);
    }

    final trial = TestAlarm.instance;
    expect(trial.keep([], now), isTrue);
    expect(trial.keep([inMinutes(30)], now), isTrue);
    expect(trial.keep([inMinutes(5)], now), isFalse);
    expect(trial.pending, isNull);
    expect(trial.keep([], now), isFalse, reason: 'a leftover');
  });

  test('a refused test leaves nothing behind', () async {
    final (app, _) = await _load();
    final soon = DateTime.now().add(const Duration(minutes: 4));
    app.upsertAlarm(AlarmConfig(id: 2, hour: soon.hour, minute: soon.minute));
    expect(await TestAlarm.instance.start(app), contains('10 minutes'));
    expect(TestAlarm.instance.pending, isNull);
    expect(app.alarms.map((a) => a.id), [1, 2]);
  });

  testWidgets('pushups end the test and change nothing else', (tester) async {
    final (app, calls) = await _load(due: Duration.zero);
    final before = app.alarms.map((a) => a.toJson()).toString();
    await _show(tester, app, const RingScreen(alarmId: testAlarmId));
    final camera =
        tester.widget<PushupCameraView>(find.byType(PushupCameraView));
    camera.onRep(2);
    await _step(tester);
    expect(TestAlarm.instance.pending, isNotNull, reason: '3 were asked');
    camera.onRep(3);
    await _until(tester, find.byType(TestAlarmScreen));

    final r = TestAlarm.instance.result!;
    expect([r.checks[TestStep.rang]!.ok, r.checks[TestStep.pushups]!.ok],
        [true, true]);
    expect(TestAlarm.instance.pending, isNull);
    expect(app.isDone(Habit.pushupsId), isFalse);
    expect(app.alarms.map((a) => a.toJson()).toString(), before);
    expect(app.dontsToStart(), hasLength(1), reason: 'not started');
    expect(calls, isNot(contains('startDonts')));
    expect(calls, isNot(contains('saveNotes')));
    expect(await WearService.instance.lastDismissal(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Stop test is there at once, and only in a test', (tester) async {
    final (app, _) = await _load(due: Duration.zero);
    await _show(tester, app, const RingScreen(alarmId: 1));
    expect(find.text('Stop test'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await _show(tester, app, const RingScreen(alarmId: testAlarmId));
    await tester.tap(find.text('Stop test'));
    await _until(tester, find.byType(TestAlarmScreen));
    expect(TestAlarm.instance.result!.checks[TestStep.pushups]!.ok, isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
    await tester.pump();
    expect(find.textContaining('Not tested'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a real alarm goes first, and shows after a test', (tester) async {
    final ringing = StreamController<Set<int>>();
    addTearDown(ringing.close);
    final (app, _) = await _load(due: Duration.zero);
    app.finishWelcome();
    await _show(tester, app, MorningGloryApp(ringing: ringing.stream));
    int showing() =>
        tester.widget<RingScreen>(find.byType(RingScreen)).alarmId;

    ringing.add({testAlarmId});
    await _step(tester);
    expect(showing(), testAlarmId);
    await tester.tap(find.text('Stop test'));
    await _until(tester, find.byType(TestAlarmScreen));
    ringing.add({1});
    await _step(tester);
    expect(showing(), 1);
    await tester.pumpWidget(const SizedBox());

    await _show(tester, app,
        MorningGloryApp(key: UniqueKey(), ringing: Stream.value({testAlarmId, 1})));
    expect(showing(), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a test that never rang is reported when the app opens',
      (tester) async {
    final (app, _) = await _load(due: const Duration(minutes: -3));
    app.finishWelcome();
    await _show(tester, app, const MorningGloryApp(ringing: Stream.empty()));
    await _until(tester, find.byType(TestAlarmScreen));
    expect(find.text('It never rang'), findsOneWidget);
    await tester.tap(find.text('Fix'));
    await _step(tester);
    expect(find.byType(PermissionsScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('waiting for it, then cancelling', (tester) async {
    final (app, _) = await _load(due: const Duration(minutes: 1));
    await _show(tester, app, const TestAlarmScreen());
    expect(find.textContaining('Rings at'), findsOneWidget);
    await tester.tap(find.text('Cancel the test'));
    await _until(tester, find.text('Ring in one minute'));
    expect(TestAlarm.instance.pending, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, screen) in <(String, Widget)>[
    ('result', const TestAlarmScreen()),
    ('permissions', const PermissionsScreen()),
    ('watch install', const WatchInstallScreen()),
  ]) {
    testWidgets('$name at 320 dp and 200% text', (tester) async {
      final (app, _) = await _load();
      await TestAlarm.instance.finish(_judge(rang: 30, shown: 55, cameraProblem: true));
      await _show(tester, app, screen, small: true);
      for (var i = 0; i < 4; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
