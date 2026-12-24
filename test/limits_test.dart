import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/main.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/models/limit.dart';
import 'package:morning_glory/pushup/pose_camera_view.dart';
import 'package:morning_glory/screens/blocked_screen.dart';
import 'package:morning_glory/screens/earn_screen.dart';
import 'package:morning_glory/screens/focus_screen.dart';
import 'package:morning_glory/screens/home_shell.dart';
import 'package:morning_glory/screens/limit_edit_screen.dart';
import 'package:morning_glory/screens/limits_screen.dart';
import 'package:morning_glory/screens/ring_screen.dart';
import 'package:morning_glory/screens/usage_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/habit_logic.dart';
import 'package:morning_glory/services/habit_runner.dart';
import 'package:morning_glory/widgets/limit_sheets.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _news = AppLimit(
    id: 'n',
    name: 'News',
    packages: ['com.news'],
    sites: ['reddit.com'],
    minutes: 30,
    opens: 5,
    hours: LimitHours(days: {1, 7}, from: 1320, to: 420));

/// The fake Android side.
class _Native {
  bool serviceOn = true;
  bool earnOk = true;
  Map<String, dynamic>? blockedEvent;
  Map<String, dynamic> status = {};
  Map<String, dynamic> usage = {
    'apps': {'com.chat': 2100, 'com.news': 720},
    'sites': {'reddit.com': 660, 'youtube.com': 1320},
  };
  final calls = <MethodCall>[];

  int count(String method) => calls.where((c) => c.method == method).length;

  Future<Object?> handle(MethodCall c) async {
    calls.add(c);
    return switch (c.method) {
      'blockerEnabled' => serviceOn,
      'historyEnabled' => true,
      'limitStatus' => jsonEncode(status),
      'usage' => jsonEncode(usage),
      'launchableApps' => [
          {'package': 'com.chat', 'label': 'Chat'},
          {'package': 'com.news', 'label': 'News app'},
        ],
      'earn' => earnOk,
      'takeBlocked' => () {
          final e = blockedEvent;
          blockedEvent = null;
          return e;
        }(),
      'openApp' => true,
      _ => null,
    };
  }
}

_Native _mock(WidgetTester tester) {
  final native = _Native();
  const channel = MethodChannel('morning_glory/habits');
  tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, native.handle);
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, null));
  return native;
}

Map<String, dynamic> _status(String? blocked,
        {bool canEarn = false, int earnsLeft = 0, int? secondsLeft}) =>
    {
      'usedSeconds': 1800,
      'opens': 5,
      'earnsLeft': earnsLeft,
      'secondsLeft': secondsLeft,
      'blocked': blocked,
      'blockedUntil': DateTime(2026, 1, 1, 17).millisecondsSinceEpoch,
      'canEarn': canEarn,
    };

Future<AppState> _pump(WidgetTester tester, Widget app,
    {Size size = const Size(412, 915),
    double textScale = 1,
    void Function(AppState)? setUp}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final state = await AppState.load();
  if (app is MorningGloryApp) state.finishWelcome();
  setUp?.call(state);
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: state,
    child: app is MorningGloryApp
        ? app
        : MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!),
            home: app,
          ),
  ));
  await tester.pump();
  return state;
}

/// The camera spinner never settles, so step instead of pumpAndSettle.
Future<void> _step(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _openLimits(WidgetTester tester) async {
  await tester.tap(find.text('Limits').last);
  await tester.pumpAndSettle();
}

/// Scrolls a lazily built page until [f] exists.
Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 200,
      scrollable: find
          .descendant(
              of: find.byType(LimitsScreen), matching: find.byType(Scrollable))
          .first);
  await tester.pumpAndSettle();
}

Future<void> _tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void _awayAndBack(WidgetTester tester) {
  for (final s in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

void main() {
  test('shown minutes include earned time', () {
    LimitStatus s(int used, int? left) =>
        LimitStatus(usedSeconds: used, secondsLeft: left);
    expect(s(600, 1200).minutesToday(30), 30); // nothing earned
    expect(s(180, 180).minutesToday(1), 6); // 1 min + 5 earned, in use
    expect(s(360, 0).minutesToday(1), 6); // earned time used up
    expect(s(60, null).minutesToday(1), 1);
  });

  test('limit JSON follows the contract and survives missing fields', () {
    final json = jsonDecode(jsonEncode(_news.toJson())) as Map<String, dynamic>;
    expect(json, {
      'id': 'n',
      'name': 'News',
      'packages': ['com.news'],
      'sites': ['reddit.com'],
      'minutes': 30,
      'opens': 5,
      'hours': {'days': [1, 7], 'from': 1320, 'to': 420},
      'asksWhy': false,
      'strictness': 'flexible',
    });
    expect(AppLimit.fromJson(json).toJson(), _news.toJson());
    final bare = AppLimit.fromJson({'id': 'x'});
    expect([bare.name, bare.packages, bare.sites, bare.minutes, bare.hours],
        ['', <String>[], <String>[], null, null]);
    expect(_news.coversSite('old.reddit.com'), isTrue);
    expect(_news.coversSite('notreddit.com'), isFalse);
  });

  test('normalizeSite', () {
    for (final (input, site) in [
      ('https://www.Reddit.com/r/x', 'reddit.com'),
      (' reddit.com ', 'reddit.com'),
      ('m.youtube.com/watch?v=1', 'youtube.com'),
      ('m.me', 'm.me'),
      ('old.reddit.com:443', 'old.reddit.com'),
      ('reddit', null),
      ('', null),
      ('two words.com', null),
      ('3.14', null),
      ('ftp://files.com', null),
      ('about:blank', null),
    ]) {
      expect(normalizeSite(input), site, reason: input);
    }
  });

  test('status parsing tolerates garbage', () {
    expect(LimitStatus.parseAll(null), isNull);
    expect(LimitStatus.parseAll('[1]'), isNull);
    final s = LimitStatus.parseAll('{"a":{"blocked":3},"b":7}')!;
    expect(s.keys, ['a']);
    expect(s['a']!.blocked, isNull);
  });

  testWidgets('channel wrapper returns safe values for garbage', (tester) async {
    const channel = MethodChannel('morning_glory/habits');
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => 'nonsense{');
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final r = HabitRunner.instance;
    expect(await r.limitStatus(), isNull);
    expect(await r.usage(1), isNull);
    expect(await r.takeBlocked(), isNull);
    expect(await r.earn('a'), isFalse);
    expect(await r.historyEnabled(), isNull);
  });

  test('limits are saved, restored and announced', () async {
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    var changes = 0;
    state.onLimitsChanged = () => changes++;
    state.upsertLimit(_news);
    state.upsertLimit(const AppLimit(id: 'b', name: 'B', sites: ['b.com']));
    state.deleteLimit('n');
    state.restoreLimit(_news, 0);
    expect(changes, 4);
    final reloaded = await AppState.load();
    expect([for (final l in reloaded.limits) l.id], ['n', 'b']);
    expect(reloaded.limitsJson, state.limitsJson);
  });

  test('a damaged limit list is never sent to Android', () async {
    for (final raw in [
      'not json',
      '[{"name":"no id"}]',
      '[{"id":"ok"},{"id":5}]',
    ]) {
      SharedPreferences.setMockInitialValues({'limits': raw});
      final state = await AppState.load();
      expect(state.limitsJson, isNull, reason: raw);
      state.upsertLimit(_news);
      expect(state.limitsJson, isNotNull, reason: raw);
    }
    SharedPreferences.setMockInitialValues({});
    expect((await AppState.load()).limitsJson, '[]');
  });

  testWidgets('service off: one step to turn it on, no numbers', (tester) async {
    final native = _mock(tester)..serviceOn = false;
    await _pump(tester, const HomeShell(),
        setUp: (s) => s.upsertLimit(_news));
    await _openLimits(tester);
    expect(find.text('Turn on'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text('News'), findsOneWidget);
    expect(find.textContaining('min left'), findsNothing);
    expect(find.text('Websites'), findsNothing);
    expect(native.count('usage'), 0);
    await tester.tap(find.text('Turn on'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(native.count('openBlockerSettings'), 0);
    await tester.tap(find.text('Agree'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(native.count('openBlockerSettings'), 1);
  });

  testWidgets('limits tab shows time left and usage, polls only when visible',
      (tester) async {
    final native = _mock(tester)
      ..status = {'n': _status(null, secondsLeft: 720)};
    await _pump(tester, const HomeShell(), setUp: (s) => s.upsertLimit(_news));
    await tester.pump(const Duration(seconds: 40));
    expect(native.count('usage'), 0, reason: 'hidden tab');
    await _openLimits(tester);
    expect(find.text('12 min left'), findsOneWidget);
    // 12 of the 42 were earned.
    expect(find.text('30 of 42 min used, 12 earned · 0 of 5 opens left'),
        findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget); // Add limit

    final before = native.count('usage');
    await tester.pump(const Duration(seconds: 16));
    expect(native.count('usage'), greaterThan(before));

    // Sorted by time, labelled, and no second limit for a limited target.
    await _scrollTo(tester, find.text('Websites'));
    expect(find.text('youtube.com'), findsOneWidget);
    expect(find.text('Most used · 22\u00a0min'), findsOneWidget);
    await _tapVisible(tester, find.text('Websites'));
    expect(tester.getTopLeft(find.text('youtube.com')).dy,
        lessThan(tester.getTopLeft(find.text('reddit.com')).dy));
    expect(find.text('in News'), findsOneWidget);
    expect(find.text('Limit'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await _tapVisible(tester, find.text('Apps'));
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('in News'), findsOneWidget);
    await _tapVisible(tester, find.text('7 days'));
    expect(native.calls.lastWhere((c) => c.method == 'usage').arguments,
        {'days': 7});
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('7 days'), findsNothing); // only on the usage lists
    await tester.tap(find.text('Today').last);
    await tester.pumpAndSettle();
    final hidden = native.count('usage');
    await tester.pump(const Duration(seconds: 40));
    expect(native.count('usage'), hidden);

    _awayAndBack(tester);
    await tester.pump();
    expect(native.count('usage'), hidden);
  });

  test('another limit blocks some or all of a limit', () {
    const night = AppLimit(id: 'night', name: 'Night', packages: ['insta', 'tv']);
    const insta =
        AppLimit(id: 'insta', packages: ['insta'], sites: ['instagram.com']);
    const tv = AppLimit(id: 'tv', packages: ['tv']);
    const limits = [insta, night, tv];
    const open = LimitStatus(secondsLeft: 60);
    const status = {
      'night': LimitStatus(blocked: 'hours'),
      'insta': open,
      'tv': LimitStatus(secondsLeft: 6000),
    };
    final some = blockedByOthers(insta, limits, status).single;
    expect([some.by.id, some.targets, some.all], ['night', ['insta'], false]);
    expect(blockedByOthers(tv, limits, status).single.all, isTrue);
    expect(blockedByOthers(night, limits, status), isEmpty);
    expect(blockedByOthers(tv, limits, {'night': open, 'tv': open}), isEmpty);
    // Blocked completely counts as blocked, whatever time it has left.
    expect([for (final l in byUrgency(limits, status)) l.id],
        ['night', 'tv', 'insta']);
  });

  testWidgets('a card says which other limit blocks it', (tester) async {
    final native = _mock(tester);
    native.status = {
      'night': _status('always'),
      'insta': _status(null, secondsLeft: 1740),
      'tv': _status(null, secondsLeft: 1740),
    };
    await _pump(tester, const Scaffold(body: LimitsScreen()), setUp: (state) {
      state.upsertLimit(const AppLimit(
          id: 'night', name: 'Night', packages: ['com.insta', 'com.tv'], minutes: 0));
      state.upsertLimit(const AppLimit(
          id: 'insta',
          name: 'Insta',
          packages: ['com.insta'],
          sites: ['instagram.com'],
          minutes: 60));
      state.upsertLimit(const AppLimit(
          id: 'tv', name: 'TV', packages: ['com.tv'], minutes: 60));
    });
    await tester.pumpAndSettle();
    expect(find.text('29 min left', skipOffstage: false), findsOneWidget);
    expect(find.text('com.insta: always blocked by Night', skipOffstage: false),
        findsOneWidget);
    expect(find.text('always blocked', skipOffstage: false), findsNWidgets(2));
    expect(find.text('Because of Night', skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the editor offers the websites of blocked apps', (tester) async {
    _mock(tester);
    final state = await _pump(
        tester,
        const LimitEditScreen(
            draft: AppLimit(
                id: 'x',
                name: 'Night',
                minutes: 0,
                packages: ['com.instagram.android', 'app.morphe.android.youtube'],
                sites: ['youtube.com'])));
    await tester.pumpAndSettle();
    expect(find.text('Also block the website'), findsOneWidget);
    await _tapVisible(tester, find.text('Also block the website'));
    expect(find.textContaining('Also block'), findsNothing);
    await _tapVisible(tester, find.text('Save'));
    expect(state.limits.single.sites, ['youtube.com', 'instagram.com']);
  });

  test('blocked limits first, then the least time left', () {
    AppLimit l(String id, {int? minutes = 30, int? opens}) =>
        AppLimit(id: id, minutes: minutes, opens: opens);
    final limits = [l('plenty'), l('none'), l('low'), l('blocked')];
    const status = {
      'plenty': LimitStatus(usedSeconds: 600, secondsLeft: 1200),
      'low': LimitStatus(usedSeconds: 1500, secondsLeft: 300),
      'blocked': LimitStatus(usedSeconds: 1800, blocked: 'minutes'),
    };
    expect([for (final x in byUrgency(limits, status)) x.id],
        ['blocked', 'low', 'plenty', 'none']);
    expect(byUrgency(limits, null), limits);
    expect([for (final x in limits) status[x.id]?.runningLow(x)],
        [false, null, true, false]);
    const open = LimitStatus(opens: 4);
    expect(open.runningLow(l('o', minutes: null, opens: 5)), isTrue);
    expect(open.runningLow(l('o', minutes: null, opens: 6)), isFalse);
  });

  testWidgets('apps: no code names, and short ones on request', (tester) async {
    _mock(tester).usage = {
      'apps': {'com.chat': 2100, 'com.news': 20, 'com.android.system': 900},
      'sites': <String, int>{},
    };
    await _pump(tester, const UsageScreen(sites: false));
    await tester.pumpAndSettle();
    expect(find.text('Chat'), findsOneWidget);
    expect(find.textContaining('com.android'), findsNothing);
    expect(find.text('News app'), findsNothing);
    await _tapVisible(tester, find.text('Show 1 under a minute'));
    expect(find.text('News app'), findsOneWidget);
  });

  testWidgets('delete history asks first', (tester) async {
    final native = _mock(tester);
    await _pump(tester, const HomeShell());
    await _openLimits(tester);
    await _scrollTo(tester, find.text('History'));
    await _tapVisible(tester, find.text('History'));
    await _tapVisible(tester, find.text('Delete history'));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(native.count('deleteUsage'), 0);
    await _tapVisible(tester, find.text('Delete history'));
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(native.count('deleteUsage'), 1);
    expect(find.text('History deleted'), findsOneWidget);
  });

  testWidgets('with limits, + stands beside the day and adds one',
      (tester) async {
    _mock(tester);
    await _pump(tester, const HomeShell(), setUp: (s) => s.upsertLimit(_news));
    await _openLimits(tester);
    expect(find.text('Add limit'), findsNothing);
    await tester.tap(find.byTooltip('Add limit'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('Limit offers a new limit or an existing one', (tester) async {
    _mock(tester);
    final state = await _pump(tester, const HomeShell(),
        setUp: (s) => s.upsertLimit(_news));
    await _openLimits(tester);
    await _scrollTo(tester, find.text('Websites'));
    await _tapVisible(tester, find.text('Websites'));
    await _tapVisible(tester, find.text('youtube.com'));
    expect(find.text('Customize...'), findsOneWidget);
    await tester.tap(find.text('Add to News'));
    await tester.pumpAndSettle();
    expect(find.text('Edit limit'), findsOneWidget);
    await _tapVisible(tester, find.text('Save'));
    expect(state.limits.single.sites, ['reddit.com', 'youtube.com']);
  });

  testWidgets('editor explains what is missing, then saves', (tester) async {
    _mock(tester);
    final state = await _pump(tester, const LimitEditScreen());
    await _tapVisible(tester, find.text('Save'));
    expect(find.text('Add at least one app or website.'), findsOneWidget);

    await _tapVisible(tester, find.text('Website'));
    final input = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(input, 'nonsense');
    await _tapVisible(tester, find.text('Add'));
    expect(find.text('Enter a site like reddit.com'), findsOneWidget);
    await tester.enterText(input, 'https://www.Reddit.com/r/x');
    await _tapVisible(tester, find.text('Add'));
    expect(find.widgetWithText(InputChip, 'reddit.com'), findsOneWidget);
    // The name is filled from the first target.
    expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'reddit.com');

    await _tapVisible(tester, find.text('Save'));
    expect(find.text('Turn on at least one rule.'), findsOneWidget);
    expect(state.limits, isEmpty);

    await _tapVisible(tester, find.text('Time per day'));
    await tester.enterText(input, '0');
    await _tapVisible(tester, find.text('Set'));
    expect(find.text('Enter 1 to 1440'), findsOneWidget);
    await tester.enterText(input, '30');
    await _tapVisible(tester, find.text('Set'));
    expect(find.text('Allows reddit.com for 30\u00a0min a day.'), findsOneWidget);
    await _tapVisible(tester, find.text('Time per day'));
    await _tapVisible(tester, find.text('Turn off'));

    await _tapVisible(tester, find.text('Blocked hours'));
    expect(find.textContaining('Runs past midnight'), findsOneWidget);
    await _tapVisible(tester, find.text('Set'));
    expect(find.textContaining('Blocks reddit.com from'), findsOneWidget);
    await _tapVisible(tester, find.text('Save'));
    final l = state.limits.single;
    expect([l.name, l.sites, l.minutes, l.opens, l.hours!.from, l.hours!.to], [
      'reddit.com', ['reddit.com'], null, null, 1320, 420
    ]);
  });

  testWidgets('Always drops the rules, and a typed name stays', (tester) async {
    _mock(tester);
    final state =
        await _pump(tester, const LimitEditScreen(existing: _news));
    await tester.pumpAndSettle();
    state.upsertLimit(_news);
    await _tapVisible(tester, find.text('Always'));
    expect(find.text('Time per day'), findsNothing);
    expect(find.text('Blocks News app and reddit.com all the time.'),
        findsOneWidget);
    await _tapVisible(tester, find.byTooltip('Remove reddit.com'));
    await _tapVisible(tester, find.text('Save'));
    final l = state.limits.single;
    expect([l.name, l.sites, l.minutes, l.opens, l.hours], ['News', [], 0, null, null]);
  });
  test('the summary says what the limit does', () {
    String clock(int m) => '${m ~/ 60}:00';
    expect(
        limitSummary(['Netflix', 'HBO'],
            clock: clock,
            minutes: 30,
            opens: 1,
            asksWhy: true,
            hours: const LimitHours(days: {1, 2, 3, 4, 5, 6, 7}, from: 0, to: 660)),
        'Blocks Netflix and HBO from 0:00 to 11:00, every day. '
        'Allows them for 30\u00a0min a day in total. '
        'Lets you open them 1 time a day. Asks why before opening them.');
    expect(
        limitSummary(['A', 'B', 'C', 'D'],
            clock: clock,
            hours: const LimitHours(days: {7, 1}, from: 1320, to: 420)),
        'Blocks A, B and 2 more from 22:00 to 7:00 the next day, Mon, Sun.');
  });
  testWidgets('a deleted limit can be restored', (tester) async {
    _mock(tester);
    final state = await _pump(tester, const HomeShell(),
        setUp: (s) => s.upsertLimit(_news));
    await _openLimits(tester);
    await tester.tap(find.text('News'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(state.limits, isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(state.limits.single.id, 'n');
  });

  for (final (blocked, canEarn, earnsLeft, reason, note) in [
    ('minutes', true, 2, '30 of 30 min used today', '2 of 2 left today'),
    ('opens', true, 1, '5 of 5 opens used today', '1 of 2 left today'),
    ('minutes', false, 0, '30 of 30 min used today', 'No more extra time today.'),
    ('hours', false, 2, 'Blocked until 5:00', 'No extra time during blocked hours.'),
    ('always', false, 2, 'Always blocked', 'No extra time for this one.'),
  ]) {
    testWidgets('blocked screen: $blocked, canEarn $canEarn', (tester) async {
      _mock(tester).status = {
        'n': _status(blocked, canEarn: canEarn, earnsLeft: earnsLeft)
      };
      await _pump(tester, const BlockedScreen(limitId: 'n'), setUp: (s) {
        s.upsertLimit(_news);
        s.upsertHabit(const Habit(id: 'r', title: 'Read 10 pages'));
      });
      await tester.pump();
      expect(find.text('News'), findsOneWidget);
      expect(find.textContaining(reason), findsOneWidget);
      expect(find.text(note), findsOneWidget);
      expect(find.text('Read 10 pages'), findsOneWidget);
      expect(find.text('20 pushups = 5 more min'),
          canEarn ? findsOneWidget : findsNothing);
      expect(find.text('Close'), findsOneWidget);
    });
  }

  Future<_Native> earn(WidgetTester tester,
      {required bool ok, String? site}) async {
    final native = _mock(tester)
      ..earnOk = ok
      ..status = {'n': _status('minutes', canEarn: true, earnsLeft: 2)};
    await _pump(tester,
        BlockedScreen(limitId: 'n', package: 'com.news', site: site),
        setUp: (s) => s.upsertLimit(_news));
    await tester.pump();
    await tester.tap(find.text('20 pushups = 5 more min'));
    await _step(tester);
    final camera =
        tester.widget<PushupCameraView>(find.byType(PushupCameraView));
    camera.onRep(19);
    expect(native.count('earn'), 0);
    camera.onRep(20);
    camera.onRep(21);
    await _step(tester);
    expect(native.count('earn'), 1);
    return native;
  }

  testWidgets('20 pushups earn once, then the app can be opened',
      (tester) async {
    final native = await earn(tester, ok: true);
    await tester.pump(const Duration(seconds: 2));
    await _step(tester);
    expect(find.byType(EarnScreen), findsNothing);
    await tester.tap(find.text('Open News app'));
    await _step(tester);
    expect(native.calls.last.arguments, {'package': 'com.news'});
  });

  testWidgets('earned on a website: go back to the browser', (tester) async {
    await earn(tester, ok: true, site: 'reddit.com');
    await tester.pump(const Duration(seconds: 2));
    await _step(tester);
    expect(find.textContaining('Go back to your browser'), findsOneWidget);
    expect(find.textContaining('Open '), findsNothing);
  });

  testWidgets('a refused earn says so', (tester) async {
    await earn(tester, ok: false);
    expect(find.text("Couldn't add extra time"), findsOneWidget);
    await tester.tap(find.text('Back'));
    await _step(tester);
    expect(find.text('20 pushups = 5 more min'), findsOneWidget);
  });

  testWidgets('no camera: no earning and no math', (tester) async {
    final native = _mock(tester);
    const permissions =
        MethodChannel('flutter.baseflow.com/permissions/methods');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        permissions,
        (c) async => c.method == 'requestPermissions'
            ? {for (final p in c.arguments as List) p: 0}
            : 0);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(permissions, null));
    await _pump(tester, const EarnScreen(limitId: 'n'));
    await _step(tester);
    expect(find.text('Grant camera access'), findsOneWidget);
    expect(find.textContaining('math'), findsNothing);
    expect(find.text('0 / 20'), findsNothing);
    expect(find.byTooltip('Leave without extra time'), findsOneWidget);
    expect(native.count('earn'), 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new block replaces the old one; an alarm closes both',
      (tester) async {
    final ringing = StreamController<Set<int>>();
    addTearDown(ringing.close);
    final native = _mock(tester)
      ..status = {'n': _status('minutes', canEarn: true, earnsLeft: 2)}
      ..blockedEvent = {'limitId': 'n', 'package': 'com.news', 'site': null};
    await _pump(tester, MorningGloryApp(ringing: ringing.stream),
        setUp: (s) => s.upsertLimit(_news));
    await _step(tester);
    expect(find.byType(BlockedScreen), findsOneWidget);

    Future<void> resume() async {
      _awayAndBack(tester);
      await _step(tester);
    }

    native.blockedEvent = {'limitId': 'n', 'package': 'b', 'site': 'reddit.com'};
    await resume();
    expect(find.byType(BlockedScreen, skipOffstage: false), findsOneWidget);
    expect(
        tester.widget<BlockedScreen>(find.byType(BlockedScreen)).site,
        'reddit.com');

    await tester.tap(find.text('20 pushups = 5 more min'));
    await _step(tester);
    expect(find.byType(EarnScreen), findsOneWidget);

    ringing.add({1});
    await _step(tester);
    expect(find.byType(RingScreen), findsOneWidget);
    expect(find.byType(EarnScreen, skipOffstage: false), findsNothing);
    expect(find.byType(BlockedScreen, skipOffstage: false), findsNothing);

    final reads = native.count('takeBlocked');
    native.blockedEvent = {'limitId': 'n', 'package': 'com.news'};
    await resume();
    expect(find.byType(BlockedScreen, skipOffstage: false), findsNothing);
    expect(native.count('takeBlocked'), reads);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a running focus block wins over a block', (tester) async {
    _mock(tester).blockedEvent = {'limitId': 'n', 'package': 'com.news'};
    const habit =
        Habit(id: 'f', title: 'Deep work', kind: HabitKind.focus, target: 30);
    await _pump(tester, const MorningGloryApp(ringing: Stream.empty()),
        setUp: (s) {
      s.upsertHabit(habit);
      s.startAttempt(HabitAttempt(
          habitId: 'f',
          kind: HabitKind.focus,
          startedAt: DateTime.now(),
          endsAt: DateTime.now().add(const Duration(minutes: 30))));
    });
    await _step(tester);
    expect(find.byType(FocusScreen), findsOneWidget);
    expect(find.byType(BlockedScreen, skipOffstage: false), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, screen) in <(String, Widget)>[
    ('limits tab', const Scaffold(body: LimitsScreen())),
    ('websites', const UsageScreen(sites: true)),
    ('apps', const UsageScreen(sites: false)),
    ('editor', const LimitEditScreen(existing: _news)),
    ('blocked', const BlockedScreen(limitId: 'n')),
    ('earn', const EarnScreen(limitId: 'n')),
  ]) {
    testWidgets('$name reflows at 320 dp and 200% text', (tester) async {
      _mock(tester).status = {
        'n': _status('minutes', canEarn: true, earnsLeft: 2)
      };
      await _pump(tester, screen,
          size: const Size(320, 640),
          textScale: 2,
          setUp: (s) => s.upsertLimit(_news));
      await _step(tester);
      if (screen is! EarnScreen) {
        for (var i = 0; i < 8; i++) {
          await tester.drag(
              find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
          await _step(tester);
        }
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
