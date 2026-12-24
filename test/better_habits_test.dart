import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/design/theme.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/screens/dont_screen.dart';
import 'package:morning_glory/screens/habit_history_screen.dart';
import 'package:morning_glory/screens/habits_edit_screen.dart';
import 'package:morning_glory/screens/review_screen.dart';
import 'package:morning_glory/screens/today_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/habit_logic.dart';
import 'package:morning_glory/services/habit_runner.dart';
import 'package:morning_glory/services/weekly_review.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'seed.dart';

const _dont = Habit(
    id: 'd', title: 'No social media', kind: HabitKind.dont, target: 30,
    blockedPackages: ['insta'], blockedSites: ['x.com']);
const _daily = Habit(id: 'a', title: 'Make the bed');
const _gym = Habit(id: 'g', title: 'Gym', perWeek: 3);

DateTime _ago(int d, [int hour = 8]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - d, hour);
}

Future<AppState> _state(List<Habit> habits,
    {Map<String, Object> more = const {}}) async {
  SharedPreferences.setMockInitialValues({
    'habits': jsonEncode([for (final h in habits) h.toJson()]),
    'habitsVersion': 3,
    ...more,
  });
  return AppState.load();
}

/// What Android was asked, with canned answers.
List<MethodCall> _android(Map<String, Object?> answers) {
  final calls = <MethodCall>[];
  const channel = MethodChannel('morning_glory/habits');
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(channel, (c) async {
    calls.add(c);
    final a = answers[c.method];
    return a is Function ? a(c.arguments) : a;
  });
  addTearDown(() => m.setMockMethodCallHandler(channel, null));
  return calls;
}

Widget _app(AppState s, Widget home) => ChangeNotifierProvider.value(
    value: s, child: MaterialApp(home: home));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('update from 1.6', () {
    test('two ready-made habits change kind; ticks and streak stay', () async {
      final ids = ['a', 'nophone', 'outside'];
      SharedPreferences.setMockInitialValues({
        'habits': jsonEncode([
          {'id': 'a', 'title': 'A'},
          {'id': 'nophone', 'title': 'No social media for 30 minutes'},
          {'id': 'outside', 'title': 'Go outside for 5 minutes'},
        ]),
        'requiredHabits': jsonEncode({'0000-00-00': ids}),
        'completions': jsonEncode(
            {for (final d in [1, 2, 3]) AppState.dayKey(_ago(d)): ids}),
        'bestStreak': 25,
      });
      for (var i = 0; i < 2; i++) {
        final s = await AppState.load();
        final dont = s.habits[1], outside = s.habits[2];
        expect([dont.kind, dont.target], [HabitKind.dont, 30]);
        expect(dont.blockedPackages, contains('com.instagram.android'));
        expect(dont.blockedSites, contains('reddit.com'));
        expect([outside.kind, outside.target], [HabitKind.timer, 5]);
        expect([s.streak, s.bestStreak, s.dontStreak], [3, 25, 3]);
        expect(s.dailyHabits.map((h) => h.id), ['a', 'outside']);
      }
    });

    test('an unticked old day ends the violet streak', () async {
      SharedPreferences.setMockInitialValues({
        'habits': jsonEncode([
          {'id': 'nophone', 'title': 'N'},
        ]),
        'requiredHabits': jsonEncode({'0000-00-00': ['nophone']}),
        'completions': jsonEncode({
          for (final d in [1, 2, 4]) AppState.dayKey(_ago(d)): ['nophone'],
        }),
      });
      expect((await AppState.load()).dontStreak, 2);
    });

    test('a later change of kind is not undone', () async {
      final s = await _state([
        const Habit(id: 'nophone', title: 'N'),
      ]);
      expect(s.habits.single.kind, HabitKind.check);
    });
  });

  group("don't habits", () {
    test('running, then kept; other days are not counted', () async {
      final s = await _state([_dont, _daily]);
      expect(s.dontStatus('d'), DontStatus.none);
      expect(s.dontsToStart(), hasLength(1));
      final start = _ago(0);
      s.clock = () => start;
      s.recordDonts([_dont], start);
      expect(s.dontStatus('d'), DontStatus.running);
      expect(s.dontEndsAt('d'), start.add(const Duration(minutes: 30)));
      expect(s.dontsToStart(), isEmpty); // a second alarm starts nothing
      expect(s.dontStreak, 0);
      s.clock = () => start.add(const Duration(minutes: 30));
      expect(s.dontStatus('d'), DontStatus.kept);
      expect(s.dontStreak, 1);
      expect(s.streak, 0); // the other streak is untouched
    });

    test('days without an alarm are skipped; opening it ends the streak', () async {
      final s = await _state([_dont]);
      for (final d in [6, 5, 3, 1]) {
        s.clock = () => _ago(d);
        s.recordDonts([_dont], _ago(d));
      }
      s.clock = () => _ago(0);
      expect(s.dontStreak, 4);
      s.recordDonts([_dont], _ago(0));
      expect(s.dontStreak, 4); // still running
      s.breakDont('d');
      expect([s.dontStatus('d'), s.dontStreak], [DontStatus.broken, 0]);
      final again = await AppState.load();
      expect(again.dontStatus('d', _ago(0)), DontStatus.broken);
      expect(again.dontStatus('d', _ago(1)), DontStatus.kept);
    });

    test('past midnight it still belongs to its day', () async {
      final s = await _state([_dont]);
      final start = _ago(1, 23).add(const Duration(minutes: 50));
      s.recordDonts([_dont], start);
      s.clock = () => start.add(const Duration(minutes: 20));
      expect(s.dontEndsAt('d'), isNotNull);
      s.breakDont('d');
      expect(s.dontStatus('d', start), DontStatus.broken);
    });

    test('the day streak does not need it', () async {
      final s = await _state([_dont, _daily, _gym]);
      s.setDone('a', true);
      expect(s.streak, 1);
    });

    test('an alarm starts it on Android first', () async {
      final s = await _state([_dont]);
      final calls = _android({'blockerEnabled': true});
      await HabitRunner.instance.startDonts(s);
      final sent = jsonDecode((calls.last.arguments as Map)['json'] as String);
      expect(calls.last.method, 'startDonts');
      expect(sent.single['packages'], ['insta']);
      expect(sent.single['endsAt'], s.dontEndsAt('d')!.millisecondsSinceEpoch);
    });

    test('without Accessibility the day is not counted', () async {
      final s = await _state([_dont]);
      final calls = _android({'blockerEnabled': false});
      await HabitRunner.instance.startDonts(s);
      expect(calls.map((c) => c.method), ['blockerEnabled']);
      expect(s.dontStatus('d'), DontStatus.none);
    });
  });

  test('weekly goals: this week, weeks in a row, each by its own goal', () async {
    final s = await _state([_daily, _gym],
        more: {
          'requiredHabits': jsonEncode({'0000-00-00': ['a']}),
          'weeklyGoals': jsonEncode({'0000-00-00': ['g*2']}),
        });
    // Wednesday; the goal of 3 holds from this week on.
    final wed = DateTime(2026, 12, 23, 9);
    for (final d in [
      DateTime(2026, 12, 7), DateTime(2026, 12, 13), // two: met
      DateTime(2026, 12, 14), DateTime(2026, 12, 16),
      DateTime(2026, 12, 21),
    ]) {
      s.setDoneOn('g', true, d);
    }
    s.clock = () => wed;
    s.upsertHabit(_gym);
    expect(s.doneThisWeek('g'), 1);
    expect(s.weeksInARow('g'), 2);
    s.setDone('g', true);
    s.clock = () => DateTime(2026, 12, 27, 9);
    s.setDone('g', true);
    expect([s.doneThisWeek('g'), s.weeksInARow('g')], [3, 3]);
    expect(s.requiredIds(wed), {'a'});
    expect(s.markOn(_gym, DateTime(2026, 12, 22)), DayMark.none);
  });

  test('history: done, missed, frozen, not counted', () async {
    final full = [for (var d = 3; d <= 7; d++) d];
    final s = await _state([_daily], more: {
      'requiredHabits': jsonEncode({'0000-00-00': ['a']}),
      'completions': jsonEncode({
        for (final d in full) AppState.dayKey(_ago(d)): ['a'],
      }),
      'freezesFrom': AppState.dayKey(_ago(30)),
    });
    expect(s.markOn(_daily, _ago(3)), DayMark.done);
    expect(s.markOn(_daily, _ago(2)), DayMark.frozen);
    expect(s.markOn(_daily, _ago(1)), DayMark.missed);
    expect(s.markOn(_daily, _ago(0)), DayMark.none); // not over yet
    expect(s.markOn(_daily, _ago(8)), DayMark.none); // before the first day
    expect(s.streak, 0);
  });

  test('daily average leaves out today and days without data', () {
    WeekStats w(List<int?> d) => WeekStats(days: d.nonNulls.length, perDay: d);
    expect(dailyAverage(w([null, 100, 200, null, null, null, 9]), endsToday: true), 150);
    expect(dailyAverage(w([null, 100, 200, null, null, null, 9]), endsToday: false), 103);
    expect(dailyAverage(w([null, null, null, null, null, null, 9]), endsToday: true), 9);
    expect(dailyAverage(w(List.filled(7, null)), endsToday: true), isNull);
    expect(WeekStats.parse('{"days":1,"perDay":[null,5]}')!.perDay, [null, 5]);
    expect(WeekStats.parse('{"days":1}')!.perDay, isEmpty);
  });

  testWidgets('Open anyway needs a hold; it breaks only the violet streak',
      (tester) async {
    final s = await _state([_dont, _daily]);
    s.setDone('a', true);
    for (final d in [2, 1]) {
      s.recordDonts([_dont], _ago(d));
    }
    s.recordDonts([_dont], DateTime.now());
    final calls = _android({'openApp': true});
    await tester.pumpWidget(_app(s, const Scaffold()));
    tester.state<NavigatorState>(find.byType(Navigator)).push(
        MaterialPageRoute<void>(
            builder: (_) => const DontScreen(habitId: 'd', package: 'insta')));
    await tester.pumpAndSettle();
    expect(find.text('HEY! This will break your 2-day streak'), findsOneWidget);
    await tester.tap(find.text('Open anyway'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(s.dontStreak, 2);
    final g = await tester.startGesture(tester.getCenter(find.text('Open anyway')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2100));
    await g.up();
    await tester.pumpAndSettle();
    expect(calls.map((c) => c.method), containsAllInOrder(['endDont', 'openApp']));
    expect([s.dontStreak, s.streak], [0, 1]);
    expect(find.byType(DontScreen), findsNothing);
  });

  testWidgets('Keep my streak just closes', (tester) async {
    final s = await _state([_dont]);
    s.recordDonts([_dont], _ago(1));
    s.recordDonts([_dont], DateTime.now());
    final calls = _android({});
    await tester.pumpWidget(_app(s, const Scaffold()));
    tester.state<NavigatorState>(find.byType(Navigator)).push(
        MaterialPageRoute<void>(builder: (_) => const DontScreen(habitId: 'd')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep my streak'));
    await tester.pumpAndSettle();
    expect(find.byType(DontScreen), findsNothing);
    expect(calls, isEmpty);
    expect(s.dontStatus('d'), DontStatus.running);
  });

  testWidgets('the timer runs on Today; stopping does not tick', (tester) async {
    const out = Habit(id: 'o', title: 'Go outside', kind: HabitKind.timer, target: 5);
    final s = await _state([out, _dont, _gym]);
    s.recordDonts([_dont], DateTime.now());
    await tester.pumpWidget(_app(s, const Scaffold(body: TodayScreen())));
    await tester.pump();
    Future<void> tap(String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      await tester.tap(find.text(text));
      await tester.pump();
    }

    expect(find.text('30 min left'), findsOneWidget);
    expect(find.text('0 of 3 this week'), findsOneWidget);
    await tap('Start');
    expect(s.activeAttempt!.habitId, 'o');
    await tap('Stop');
    expect([s.activeAttempt, s.isDone('o')], [null, false]);
    await tap('Start');
    s.reconcileAttempt(DateTime.now().add(const Duration(minutes: 6)));
    expect(s.isDone('o'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('review: the arrows move the chart and what is below it',
      (tester) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    _android({
      'weekly': (Object? a) => switch ((a as Map)['weeksAgo']) {
            0 => '{"days":6,"apps":{"now":18060},'
                '"perDay":[null,3600,3600,3600,3600,3600,60]}',
            1 => '{"days":7,"apps":{"then":50400},'
                '"perDay":[7200,7200,7200,7200,7200,7200,7200]}',
            _ => '{"days":0,"perDay":[null,null,null,null,null,null,null]}',
          },
    });
    final s = await _state([_daily]);
    await tester.pumpWidget(_app(s, const ReviewScreen()));
    await tester.pumpAndSettle();
    IconButton arrow(String tip) => tester.widget(find.ancestor(
        of: find.byTooltip(tip), matching: find.byType(IconButton)));
    expect(arrow('Later week').onPressed, isNull);
    expect(find.textContaining('less than the week before'), findsOneWidget);
    expect(find.text('now'), findsOneWidget);
    expect(find.text('Suggestion'), findsOneWidget);
    await tester.tap(find.text('–'));
    await tester.pump();
    expect(find.textContaining('no data'), findsOneWidget);
    await tester.tap(find.byTooltip('Earlier week'));
    await tester.pump();
    expect(find.text('–'), findsNothing);
    expect(find.text('then'), findsOneWidget);
    expect(find.text('now'), findsNothing);
    expect(find.text('Suggestion'), findsNothing);
    await tester.tap(find.byTooltip('Earlier week'));
    await tester.pump();
    expect(find.text('No usage recorded this week.'), findsOneWidget);
    expect(find.text('then'), findsNothing);
    await tester.tap(find.byTooltip('Earlier week'));
    await tester.pump();
    expect(arrow('Earlier week').onPressed, isNull);
    await tester.tap(find.byTooltip('Later week'));
    await tester.pump();
    await tester.tap(find.byTooltip('Later week'));
    await tester.pump();
    expect(find.text('then'), findsOneWidget);
  });

  test('a disabled icon button looks different', () {
    final c = buildAppTheme().iconButtonTheme.style!.foregroundColor!;
    expect(c.resolve({WidgetState.disabled}), isNot(c.resolve({})));
  });

  testWidgets('editor: a weekly goal is saved', (tester) async {
    final s = await _state([_daily]);
    await tester.pumpWidget(_app(s, const HabitsEditScreen()));
    await tester.pump();
    await tester.tap(find.text('Make the bed'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Every day'));
    await tester.tap(find.text('Every day'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 times a week').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(s.habits.single.perWeek, 3);
    expect(find.text('3 times a week'), findsOneWidget);
  });

  testWidgets('editor: every type says what it does', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final s = await _state([_daily]);
    await tester.pumpWidget(_app(s, const HabitsEditScreen()));
    await tester.tap(find.text('Make the bed'));
    await tester.pumpAndSettle();
    expect(find.text(habitTypes[HabitKind.check]!.help), findsOneWidget);
    // Tall enough for the whole menu.
    tester.view.physicalSize = const Size(320, 3000);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Checkbox'));
    await tester.pumpAndSettle();
    for (final t in habitTypes.values) {
      expect(find.text(t.help), findsWidgets, reason: t.name);
    }
    await tester.tap(find.text('Timer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free to use'));
    await tester.pumpAndSettle();
    for (final t in timerPhone.values) {
      expect(find.text(t.help), findsWidgets, reason: t.name);
    }
    await tester.tap(find.text('Off limits').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Target'), '12');
    // Another timer keeps the minutes, and picking Timer again changes nothing.
    await tester.tap(find.text('Off limits'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free to use').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free to use'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off limits').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timer').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = s.habits.firstWhere((h) => h.id == 'a');
    expect((saved.kind, saved.target), (HabitKind.phoneDown, 12));
    expect(tester.takeException(), isNull);
  });

  testWidgets('built-in habits: on top, fixed type, no delete', (tester) async {
    final s = await _state([
      _daily,
      const Habit(id: 'b', title: 'Read'),
      Habit.gym,
      const Habit(id: Habit.pushupsId, title: 'Do pushups'),
    ]);
    await tester.pumpWidget(_app(s, const HabitsEditScreen()));
    double top(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(top('Gym'), lessThan(top('Your habits')));
    expect(top('Do pushups'), lessThan(top('Your habits')));
    expect(top('Make the bed'), greaterThan(top('Your habits')));
    expect(find.byIcon(Icons.drag_handle_sharp), findsNWidgets(2));
    await tester.tap(find.text('Do pushups'));
    await tester.pumpAndSettle();
    expect(find.text('Type'), findsNothing);
    expect(find.text('Delete'), findsNothing);

    s.reorderHabits(0, 1);
    expect(s.habits.map((h) => h.id), ['gym', 'pushups', 'b', 'a']);
    expect(groupByPartOfDay([_daily, s.habits[1]]).single.$2.first.id, 'pushups');
  });

  testWidgets('app picker: chosen apps come first', (tester) async {
    _android({
      'launchableApps': [
        for (final l in ['Alpha', 'Beta', 'Gamma'])
          {'package': l.toLowerCase(), 'label': l},
      ],
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => pickBlockedApps(context, ['gamma']),
                    child: const Text('open'))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    List<String> shown() => [
          for (final t in tester
              .widgetList<CheckboxListTile>(find.byType(CheckboxListTile)))
            (t.title! as Text).data!,
        ];
    expect(shown(), ['Gamma', 'Alpha', 'Beta']);
    // Ticking moves nothing until the search changes.
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(shown(), ['Gamma', 'Alpha', 'Beta']);
    await tester.enterText(find.byType(TextField), 'a');
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(shown(), ['Beta', 'Gamma', 'Alpha']);
  });

  for (final (name, screen) in <(String, Widget)>[
    ('today', const Scaffold(body: TodayScreen())),
    ('history', const HabitHistoryScreen()),
    ("don't", const DontScreen(habitId: 'd', package: 'insta')),
    ('review', const ReviewScreen()),
  ]) {
    testWidgets('320 dp and 200% text $name', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final s = await _state([
        _dont, _daily, _gym,
        const Habit(id: 'o', title: 'Go outside for 5 minutes', kind: HabitKind.timer),
      ]);
      s.upsertAlarm(AlarmConfig(id: 1, hour: 7, minute: 0));
      s.recordDonts([_dont], _ago(1));
      s.recordDonts([_dont], DateTime.now());
      s.startAttempt(HabitAttempt(
          habitId: 'o', kind: HabitKind.timer, startedAt: DateTime.now(),
          endsAt: DateTime.now().add(const Duration(minutes: 5))));
      _android({
        'weekly': (_) => '{"days":7,"perDay":[1,2,3,4,5,null,60000]}',
      });
      await tester.pumpWidget(_app(s, screen));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
