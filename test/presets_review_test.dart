import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/main.dart';
import 'package:morning_glory/models/app_pairs.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/models/limit.dart';
import 'package:morning_glory/models/note.dart';
import 'package:morning_glory/pushup/pose_camera_view.dart';
import 'package:morning_glory/screens/blocked_screen.dart';
import 'package:morning_glory/screens/limit_edit_screen.dart';
import 'package:morning_glory/screens/limits_screen.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/screens/alarm_note_screen.dart';
import 'package:morning_glory/screens/alarms_screen.dart';
import 'package:morning_glory/screens/notes_screen.dart';
import 'package:morning_glory/screens/review_screen.dart';
import 'package:morning_glory/screens/ring_screen.dart';
import 'package:morning_glory/screens/settings/reminders_screen.dart';
import 'package:morning_glory/screens/why_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/briefing_service.dart';
import 'package:morning_glory/services/reminder_service.dart';
import 'package:morning_glory/services/time_format.dart';
import 'package:morning_glory/services/weekly_review.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _insta = 'com.instagram.android';
const _tube = 'com.google.android.youtube';
const _reddit = 'com.reddit.frontpage';

const _social = AppLimit(
  id: 's',
  name: 'Scroll',
  packages: [_insta],
  sites: ['instagram.com'],
);

/// The fake Android side, plus the speech engine.
class _Native {
  Map<String, String> installed = {
    _insta: 'Instagram',
    _tube: 'YouTube',
    _reddit: 'Reddit',
  };
  bool? answer = true;
  bool openOk = true;
  bool notesHang = false;
  bool scrollCheck = true;
  List<Map<String, dynamic>> notes = [];
  Map<String, dynamic>? blockedEvent;
  Map<int, Map<String, dynamic>> weeks = {};
  final calls = <MethodCall>[];
  final spoken = <String>[];

  List<String> get methods => [for (final c in calls) c.method];
  Object? argsOf(String method) =>
      calls.lastWhere((c) => c.method == method).arguments;

  Future<Object?> handle(MethodCall c) async {
    calls.add(c);
    switch (c.method) {
      case 'blockerEnabled' || 'historyEnabled':
        return true;
      case 'limitStatus':
        return jsonEncode({
          'n': {'opens': 3},
          's': {'opens': 1},
        });
      case 'scrollCheck':
        return scrollCheck;
      case 'setScrollCheck':
        scrollCheck = (c.arguments as Map)['enabled'] as bool;
        return null;
      case 'usage':
        return jsonEncode({
          'apps': {_insta: 600},
          'sites': {'youtube.com': 1200},
        });
      case 'launchableApps':
        return [
          for (final e in installed.entries)
            {'package': e.key, 'label': e.value},
        ];
      case 'answerWhy' || 'extendVisit' || 'endVisit':
        return answer;
      case 'openApp':
        return openOk;
      case 'takeBlocked':
        final e = blockedEvent;
        blockedEvent = null;
        return e;
      case 'notes':
        if (notesHang) return Completer<Object?>().future;
        return jsonEncode(notes);
      case 'saveNotes':
        notes = (jsonDecode((c.arguments as Map)['json'] as String) as List)
            .cast<Map<String, dynamic>>();
        return null;
      case 'weekly':
        final w = weeks[(c.arguments as Map)['weeksAgo']];
        return w == null ? null : jsonEncode(w);
    }
    return null;
  }
}

_Native _mock(WidgetTester tester) {
  final native = _Native();
  final messenger = tester.binding.defaultBinaryMessenger;
  const habits = MethodChannel('morning_glory/habits');
  const tts = MethodChannel('flutter_tts');
  messenger.setMockMethodCallHandler(habits, native.handle);
  messenger.setMockMethodCallHandler(tts, (c) async {
    if (c.method == 'speak') {
      final a = c.arguments;
      native.spoken.add(a is Map ? a['text'] as String : a as String);
    }
    return 1;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(habits, null);
    messenger.setMockMethodCallHandler(tts, null);
  });
  return native;
}

Future<AppState> _pump(
  WidgetTester tester,
  Widget app, {
  Size size = const Size(412, 915),
  double textScale = 1,
  Map<String, Object> saved = const {},
  void Function(AppState)? setUp,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(saved);
  final state = await AppState.load();
  if (app is MorningGloryApp) state.finishWelcome();
  setUp?.call(state);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: state,
      child: app is MorningGloryApp
          ? app
          : MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
              home: app,
            ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

/// Pushes [screen] over a blank page, so closing it can be observed.
Future<AppState> _push(
  WidgetTester tester,
  Widget screen, {
  void Function(AppState)? setUp,
}) async {
  final state = await _pump(tester, const Scaffold(), setUp: setUp);
  unawaited(
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => screen)),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Widget get _limitsTab => const Scaffold(body: LimitsScreen());

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  final list = find
      .descendant(
        of: find.byType(LimitsScreen),
        matching: find.byType(Scrollable),
      )
      .first;
  // Not scrollUntilVisible: it throws on a finder that matches several rows.
  for (var i = 0; i < 60 && f.evaluate().isEmpty; i++) {
    await tester.drag(list, const Offset(0, -150));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
}

void main() {
  // Must run first: an earlier test would leave the alarm plugin's storage
  // half started in its own fake clock, and stopping would never finish.
  testWidgets('stopping an alarm with the briefing off speaks and shows a note', (
    tester,
  ) async {
    final native = _mock(tester)
      ..notes = [
        {'id': 'a', 'text': 'Note a', 'spoken': false},
      ];
    // The success sound has no plugin here and reports that on its own.
    final report = FlutterError.onError!;
    FlutterError.onError = (d) {
      if (d.exception is! MissingPluginException) report(d);
    };
    await _pump(
      tester,
      const Scaffold(),
      setUp: (s) {
        s.updateSettings(
          s.settings.copyWith(
            briefingEnabled: false,
            speakHabitsAfterAlarm: false,
            pushupTarget: 1,
            countAloud: false,
          ),
        );
      },
    );
    var ringClosed = false;
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => const RingScreen(alarmId: 1),
            ),
          )
          .whenComplete(() => ringClosed = true),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    tester.widget<PushupCameraView>(find.byType(PushupCameraView)).onRep(1);
    // Stopping the alarm calls plugins with no handler; their "missing"
    // replies only arrive in real time.
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
    FlutterError.onError = report;
    expect(
      native.spoken.last,
      'A note from you: Note a.',
      reason: '${native.methods} ${native.spoken}',
    );
    expect(native.notes.first['spoken'], isTrue);
    expect(native.notes.first['heardAt'], isNotNull);
    expect(find.byType(RingScreen), findsNothing);
    expect(find.text('Note a'), findsOneWidget);
    expect(ringClosed, isTrue, reason: 'main.dart waits for it to show alarms');
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.byType(AlarmNoteScreen), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  group('presets', () {
    test('a 1.2.0 limit loads unchanged and custom', () async {
      SharedPreferences.setMockInitialValues({
        'limits':
            '[{"id":"o","name":"Old","packages":["a"],"sites":[],'
            '"minutes":20,"opens":null,"hours":null}]',
      });
      final state = await AppState.load();
      final l = state.limits.single;
      expect(
        [l.id, l.name, l.minutes, l.asksWhy, l.preset],
        ['o', 'Old', 20, false, null],
      );
      expect(state.limitPresets, defaultLimitPresets);
    });

    test('presets survive JSON', () {
      for (final p in defaultLimitPresets) {
        final back = LimitPreset.fromJson(
          jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>,
        );
        expect(back.toJson(), p.toJson());
      }
    });

    testWidgets('the sheets show the saved list, not the defaults', (
      tester,
    ) async {
      _mock(tester);
      final saved = {
        'limitPresets': jsonEncode([
          const LimitPreset(
            id: 'z',
            name: 'Zen',
            minutes: 7,
            suggested: true,
          ).toJson(),
          const LimitPreset(
            id: 'y',
            name: 'Yonder',
            opens: 2,
            asksWhy: true,
          ).toJson(),
        ]),
      };
      final state = await _pump(tester, _limitsTab, saved: saved);
      await _scrollTo(tester, find.text('Websites'));
      await _tap(tester, find.text('Websites'));
      await _tap(tester, find.text('Limit').first);
      expect(find.text('Zen · suggested'), findsOneWidget);
      expect(find.text('7 min a day'), findsOneWidget);
      expect(find.text('2 opens a day, asks why'), findsOneWidget);
      expect(find.textContaining('Balanced'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Zen · suggested'),
        findsNothing, // a filled one looks already selected
      );
      await _tap(tester, find.text('Yonder'));
      expect(state.limits.single.preset, 'y');
      expect(state.limits.single.opens, 2);
    });

    test(
      'pairs add the other half, unless it is missing or already limited',
      () {
        var t = withPairs([_insta], [], installed: {_insta}, limits: []);
        expect(t.sites, ['instagram.com']);
        t = withPairs([], ['youtube.com'], installed: {_tube}, limits: []);
        expect(t.packages, [_tube]);
        t = withPairs([], ['youtube.com'], installed: {}, limits: []);
        expect(t.packages, isEmpty);
        t = withPairs(
          [_insta],
          [],
          installed: {_insta},
          limits: [
            const AppLimit(id: 'x', sites: ['instagram.com']),
          ],
        );
        expect(t.sites, isEmpty);
        expect(unlimitedSocial({_insta, _tube, _reddit}, []), [
          _insta,
          _reddit,
        ]);
        expect(unlimitedSocial({_insta, _reddit}, [_social]), [_reddit]);
      },
    );

    testWidgets('two taps add a paired limit, and Undo removes it', (
      tester,
    ) async {
      _mock(tester);
      final state = await _pump(tester, _limitsTab);
      await _scrollTo(tester, find.text('Websites'));
      await _tap(tester, find.text('Websites'));
      await _tap(tester, find.text('Limit').first);
      expect(find.text('YouTube, youtube.com'), findsOneWidget);
      expect(find.text('30 min a day, asks why'), findsOneWidget);
      expect(
        find.text('15 min a day, 5 opens a day, blocked 22:00–07:00, asks why'),
        findsNothing,
        reason: '12-hour clock',
      );
      await _tap(tester, find.text('Balanced · suggested'));
      final l = state.limits.single;
      expect(
        [l.name, l.packages, l.sites, l.minutes, l.asksWhy, l.preset],
        [
          'youtube.com',
          [_tube],
          ['youtube.com'],
          30,
          true,
          'balanced',
        ],
      );
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(state.limits, isEmpty);
    });

    testWidgets('the Undo message closes by itself', (tester) async {
      _mock(tester);
      final state = await _pump(tester, _limitsTab);
      await _scrollTo(tester, find.text('Websites'));
      await _tap(tester, find.text('Websites'));
      await _tap(tester, find.text('Limit').first);
      await _tap(tester, find.text('Balanced · suggested'));
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
      expect(state.limits, hasLength(1));
    });

    testWidgets('Social media needs two apps and skips limited ones', (
      tester,
    ) async {
      _mock(tester);
      final state = await _pump(tester, _limitsTab);
      await _tap(tester, find.text('Add limit'));
      expect(find.text('Instagram, Reddit'), findsOneWidget);
      await _tap(tester, find.text('Social media'));
      await _tap(tester, find.text('Light'));
      final l = state.limits.single;
      expect(l.name, 'Social media');
      expect(l.packages, [_insta, _reddit]);
      expect(l.sites, ['instagram.com', 'reddit.com']);

      await _tap(tester, find.byTooltip('Add limit'));
      expect(find.text('Social media'), findsOneWidget, reason: 'plate only');
      expect(find.text('Choose apps'), findsOneWidget);
    });

    testWidgets(
      'switching keeps id, name and targets; editing makes it custom',
      (tester) async {
        _mock(tester);
        final state = await _pump(
          tester,
          _limitsTab,
          setUp: (s) => s.upsertLimit(_social),
        );
        await _tap(tester, find.text('Scroll'));
        await _tap(tester, find.text('Strict · Firm'));
        var l = state.limits.single;
        expect(
          [l.id, l.name, l.packages, l.sites, l.minutes, l.opens, l.preset],
          [
            's',
            'Scroll',
            [_insta],
            ['instagram.com'],
            15,
            5,
            'strict',
          ],
        );

        await _tap(tester, find.text('Scroll'));
        expect(find.text('Strict · Firm · current'), findsOneWidget);
        await _tap(tester, find.text('Customize...'));
        await _tap(tester, find.text('Save'));
        expect(state.limits.single.preset, 'strict', reason: 'unchanged');

        await _tap(tester, find.text('Scroll'));
        await _tap(tester, find.text('Customize...'));
        await _tap(
          tester,
          find.widgetWithText(SwitchListTile, 'Ask me why'),
        );
        await _tap(tester, find.text('Save'));
        // The preset made it Firm, so asking less waits.
        l = state.limits.single.pending!.limit!;
        expect([l.asksWhy, l.preset], [false, null]);
      },
    );

    testWidgets('Customize starts from the suggested preset', (tester) async {
      _mock(tester);
      final state = await _pump(tester, _limitsTab);
      await _scrollTo(tester, find.text('Websites'));
      await _tap(tester, find.text('Websites'));
      await _tap(tester, find.text('Limit').first);
      await _tap(tester, find.text('Customize...'));
      expect(find.byType(LimitEditScreen), findsOneWidget);
      await _tap(tester, find.text('Save'));
      expect(state.limits.single.preset, 'balanced');
    });
  });

  group('why and check-in', () {
    const why = WhyScreen(limitId: 'n', package: 'com.browser');

    testWidgets('one tap on a reason opens the app', (tester) async {
      final native = _mock(tester);
      await _push(tester, why);
      expect(find.text('Opened 3 times today'), findsOneWidget);
      await _tap(tester, find.text('Post something'));
      expect(native.argsOf('answerWhy'), {'id': 'n', 'reason': 'post'});
      expect(native.argsOf('openApp'), {'package': 'com.browser'});
      expect(find.byType(WhyScreen), findsNothing);
    });

    testWidgets('a refused or unanswered reason stays and says so', (
      tester,
    ) async {
      final native = _mock(tester);
      await _push(tester, why);
      for (final answer in [false, null]) {
        native.answer = answer;
        await _tap(tester, find.text('Reply to someone'));
        expect(find.textContaining("Couldn't open it"), findsOneWidget);
        expect(native.methods, isNot(contains('openApp')));
      }
      native
        ..answer = true
        ..openOk = false;
      await _tap(tester, find.text('Reply to someone'));
      await _tap(tester, find.text('Reply to someone'));
      expect(find.byType(WhyScreen), findsOneWidget);
      expect(
        native.methods.where((m) => m == 'answerWhy').length,
        3,
        reason: 'an accepted answer is not sent twice',
      );
    });

    testWidgets('bored shows an open habit first', (tester) async {
      final native = _mock(tester);
      await _push(
        tester,
        why,
        setUp: (s) =>
            s.upsertHabit(const Habit(id: 'r', title: 'Read 10 pages')),
      );
      await _tap(tester, find.text('Just bored'));
      expect(native.methods, isNot(contains('answerWhy')));
      expect(
        find.text('Read 10 pages'),
        findsNothing,
        reason: 'only one habit: the first open one',
      );
      await _tap(tester, find.text('Open anyway'));
      expect(native.argsOf('answerWhy'), {'id': 'n', 'reason': 'bored'});
      expect(find.byType(WhyScreen), findsNothing);
    });

    testWidgets('bored with nothing open opens directly', (tester) async {
      final native = _mock(tester);
      await _push(
        tester,
        why,
        setUp: (s) {
          for (final h in s.enabledHabits) {
            s.setDone(h.id, true);
          }
        },
      );
      await _tap(tester, find.text('Just bored'));
      expect(native.argsOf('answerWhy'), {'id': 'n', 'reason': 'bored'});
    });

    testWidgets('Never mind records nothing', (tester) async {
      final native = _mock(tester);
      await _push(tester, why);
      await _tap(tester, find.text('Never mind'));
      expect(find.byType(WhyScreen), findsNothing);
      expect(native.methods, isNot(contains('answerWhy')));
    });

    testWidgets('check-in: leave, or five more minutes', (tester) async {
      final native = _mock(tester);
      const screen = CheckInScreen(limitId: 'n', package: _insta);
      await _push(tester, screen);
      await _tap(tester, find.text('Leave'));
      expect(native.argsOf('endVisit'), {'id': 'n'});
      expect(native.methods, isNot(contains('openApp')));
      expect(find.byType(CheckInScreen), findsNothing);

      await _push(tester, screen);
      native.answer = false;
      await _tap(tester, find.text('5 more minutes'));
      expect(find.textContaining("Couldn't open it"), findsOneWidget);
      native.answer = true;
      await _tap(tester, find.text('5 more minutes'));
      expect(native.argsOf('openApp'), {'package': _insta});
      expect(find.byType(CheckInScreen), findsNothing);
    });

    testWidgets('doomscrolling: its own words, no limit involved', (
      tester,
    ) async {
      final native = _mock(tester)
        ..blockedEvent = {'limitId': '', 'package': _insta, 'kind': 'scroll'};
      await _pump(tester, const MorningGloryApp());
      expect(find.text('Still scrolling?'), findsOneWidget);
      await _tap(tester, find.text('3 more minutes'));
      expect(native.argsOf('openApp'), {'package': _insta});
      expect(find.byType(CheckInScreen), findsNothing);

      await _push(tester, const CheckInScreen(package: _insta));
      await _tap(tester, find.text('Leave'));
      expect(find.byType(CheckInScreen), findsNothing);
      expect(native.methods, isNot(contains('extendVisit')));
      expect(native.methods, isNot(contains('endVisit')));
    });

    testWidgets('the doomscrolling check can be turned off', (tester) async {
      final native = _mock(tester);
      await _pump(tester, _limitsTab);
      final row = find.widgetWithText(SwitchListTile, 'Notice doomscrolling');
      await _scrollTo(tester, row);
      await _tap(tester, row);
      expect(native.scrollCheck, isFalse);
      expect(tester.widget<SwitchListTile>(row).value, isFalse);
    });

    testWidgets('events open by kind, replace each other, and an alarm wins', (
      tester,
    ) async {
      final ringing = StreamController<Set<int>>();
      addTearDown(ringing.close);
      final native = _mock(tester)
        ..blockedEvent = {'limitId': 'n', 'package': 'a', 'kind': 'why'};
      await _pump(tester, MorningGloryApp(ringing: ringing.stream));
      expect(find.byType(WhyScreen), findsOneWidget);

      Future<void> resume() async {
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
        await tester.pumpAndSettle();
      }

      native.blockedEvent = {'limitId': 'n', 'package': 'a', 'kind': 'checkin'};
      await resume();
      expect(find.byType(CheckInScreen), findsOneWidget);
      expect(find.byType(WhyScreen, skipOffstage: false), findsNothing);

      native.blockedEvent = {'limitId': 'n', 'package': 'a', 'kind': 'new?'};
      await resume();
      expect(find.byType(BlockedScreen), findsOneWidget);
      expect(find.byType(CheckInScreen, skipOffstage: false), findsNothing);

      native.blockedEvent = {'limitId': 'n', 'package': 'a', 'kind': 'why'};
      await resume();
      ringing.add({1});
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(RingScreen), findsOneWidget);
      expect(find.byType(WhyScreen, skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('notes', () {
    Map<String, dynamic> note(String id, {bool spoken = false, String? kind}) =>
        {
          'id': id,
          'text': 'Note $id',
          'spoken': spoken,
          'for': ?kind,
        };

    test('a damaged list is not read as empty', () {
      expect(Note.parseAll(null), isNull);
      expect(Note.parseAll('[{"id":"a"}]'), isNull);
      expect(Note.parseAll('[]'), isEmpty);
    });

    testWidgets('open from the Alarms tab, with and without alarms', (
      tester,
    ) async {
      for (final alarms in [
        <AlarmConfig>[],
        [AlarmConfig(id: 1, hour: 7, minute: 0)],
      ]) {
        final native = _mock(tester);
        await _pump(
          tester,
          const Scaffold(body: AlarmsScreen()),
          setUp: (s) => alarms.forEach(s.upsertAlarm),
        );
        expect(find.text('Write a note for tomorrow'), findsOneWidget);
        await _tap(tester, find.text('Morning notes'));
        expect(
          find.textContaining(
            alarms.isEmpty ? 'Next · no alarm is on' : RegExp(r'^Next · to.* 7:00'),
          ),
          findsOneWidget,
        );
        await tester.enterText(find.byType(TextField), 'Dentist');
        await _tap(tester, find.text('Add'));
        expect(native.notes.single['for'], 'alarm');
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Next: "Dentist"'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a new morning note goes first; heard ones can be reused', (
      tester,
    ) async {
      final native = _mock(tester)
        ..notes = [
          note('a', kind: 'alarm'),
          {
            ...note('h', kind: 'alarm', spoken: true),
            'heardAt': DateTime.now().millisecondsSinceEpoch,
          },
          note('b', kind: 'block'),
        ];
      List<Object?> waiting() => [
        for (final n in native.notes)
          if (n['for'] == 'alarm' && n['spoken'] == false) n['text'],
      ];
      await _pump(tester, const NotesScreen(forBlock: false));
      expect(find.text('Note b'), findsNothing);
      expect(find.text('After that'), findsNothing);
      expect(find.text('today'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  Go outside  ');
      await _tap(tester, find.text('Add'));
      expect(waiting(), ['Go outside', 'Note a']);
      expect(find.text('After that'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).maxLength, 200);
      await _tap(tester, find.byTooltip('Use again: Note h'));
      expect(waiting(), ['Note h', 'Go outside', 'Note a']);
      expect(find.text('Already heard'), findsNothing);
      await _tap(tester, find.byTooltip('Delete note: Go outside'));
      expect(waiting(), ['Note h', 'Note a']);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(waiting(), ['Note h', 'Go outside', 'Note a']);
      expect(native.notes.where((n) => n['for'] == 'block'), hasLength(1));
      expect(
        (await SharedPreferences.getInstance()).getKeys().join(),
        isNot(contains('note')),
      );
    });

    testWidgets('block notes have their own list on the Limits tab', (
      tester,
    ) async {
      final native = _mock(tester)..notes = [note('a', kind: 'alarm')];
      await _pump(tester, _limitsTab);
      await _scrollTo(tester, find.text('Notes when blocked'));
      await _tap(tester, find.text('Notes when blocked'));
      expect(find.text('Note a'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Read instead');
      await _tap(tester, find.text('Add'));
      expect([for (final n in native.notes) n['for']], ['alarm', 'block']);
      expect(find.byTooltip('Delete note: Read instead'), findsOneWidget);
    });

    test('an old note becomes one of each kind, once', () {
      final all = Note.parseAll(
        '[{"id":"a","text":"A","spoken":true},{"id":"b","text":"B","spoken":false}]',
      )!;
      expect([for (final n in heardNotes(all)) n.id], ['a']);
      expect([for (final n in waitingNotes(all)) n.id], ['b']);
      expect([for (final n in all) if (n.forBlock) n.text], ['A', 'B']);
      expect({for (final n in all) n.id}, hasLength(4));
      final again = Note.parseAll(jsonEncode([for (final n in all) n.toJson()]))!;
      expect([for (final n in again) n.id], [for (final n in all) n.id]);
    });

    test('only the latest heard notes are kept', () {
      var all = [
        for (var i = 0; i < 35; i++) Note(id: '$i', text: '$i'),
        const Note(id: 'x', text: 'x', forBlock: true),
      ];
      for (var i = 0; i < 34; i++) {
        all = afterGiving(all, waitingNotes(all).first, DateTime(2026, 1, 1 + i));
      }
      expect(heardNotes(all), hasLength(heardNotesKept));
      expect(heardNotes(all).first.id, '33');
      expect(waitingNotes(all).single.id, '34');
      expect(all.last.id, 'x');
    });

    testWidgets('one note on the block and why screens, rotating', (
      tester,
    ) async {
      _mock(tester).notes = [
        note('m', kind: 'alarm'),
        note('a', kind: 'block'),
        note('b', kind: 'block'),
      ];
      final seen = <String>{};
      for (final screen in const <Widget>[
        BlockedScreen(limitId: 'n'),
        WhyScreen(limitId: 'n'),
      ]) {
        await _push(tester, screen);
        final found = find.textContaining('Note ');
        expect(found, findsOneWidget);
        seen.add(tester.widget<Text>(found).data!);
        await tester.pumpWidget(const SizedBox());
      }
      expect(seen, {'Note a', 'Note b'});
    });

    testWidgets('each note is given once, one per alarm, before the briefing', (tester) async {
      final native = _mock(tester)..notes = [
        note('a', kind: 'alarm'),
        note('b', kind: 'alarm'),
        note('x', kind: 'block'),
      ];
      final said = <String>[];
      for (var i = 0; i < 3; i++) {
        final n = await BriefingService.instance.nextNote();
        said.add(withNote('Morning.', n));
        if (n != null) await BriefingService.instance.noteGiven(n);
      }
      expect(said, [
        'A note from you: Note a. Morning.',
        'A note from you: Note b. Morning.',
        'Morning.',
      ]);
      expect(withNote('Hi.', const Note(id: 'c', text: 'Go!')),
          'A note from you: Go! Hi.');
      expect(native.notes.where((n) => n['spoken'] == true), hasLength(2));
    });

    testWidgets('a silent notes channel does not hold up the briefing', (
      tester,
    ) async {
      _mock(tester).notesHang = true;
      var done = false;
      unawaited(
        BriefingService.instance
            .nextNote()
            .then((n) => done = n == null),
      );
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pump();
      expect(done, isTrue);
    });
  });

  group('weekly review', () {
    final wed = DateTime(2026, 12, 23, 12);

    test('next review is the coming Sunday', () {
      expect(nextReview(wed, 19 * 60), DateTime(2026, 12, 27, 19));
      final sunday = DateTime(2026, 12, 27, 18, 59);
      expect(nextReview(sunday, 19 * 60), DateTime(2026, 12, 27, 19));
      expect(
        nextReview(DateTime(2026, 12, 27, 19), 19 * 60),
        DateTime(2027, 1, 3, 19),
      );
    });

    test('habit days use what was required then, from the first record', () {
      final days = habitDays(
        now: wed,
        since: DateTime(2026, 12, 21),
        requiredOn: (d) => d.day < 23 ? {'a', 'gone'} : {'a'},
        isDone: (id, d) => d.day == 22 || (id == 'a' && d.day == 23),
      );
      expect(
        [for (final d in days) '${d.day.day}:${d.done}/${d.total}'],
        ['21:0/2', '22:2/2', '23:1/1'],
      );
      final b = bestAndWorst(days, wed)!;
      expect([b.best.day.day, b.worst.day.day], [22, 21]);
      expect(
        habitDays(
          now: wed,
          since: null,
          requiredOn: (_) => {'a'},
          isDone: (_, _) => false,
        ),
        isEmpty,
      );
    });

    test('weeks are compared only with enough days on both sides', () {
      const full = WeekStats(days: 7), thin = WeekStats(days: 3);
      expect(comparable(full, full), isTrue);
      expect(comparable(full, thin), isFalse);
      expect(comparable(full, null), isFalse);
      expect(WeekStats.parse('nonsense'), isNull);
      expect(WeekStats.parse(null), isNull);
    });

    test('suggestion: stricter preset, else the heavy app, else nothing', () {
      final balanced = _social.withPreset(defaultLimitPresets[1]);
      const installed = {_insta: 'Instagram', _tube: 'YouTube', 'maps': 'Maps'};
      Suggestion? of(WeekStats w, List<AppLimit> limits) => suggest(
        week: w,
        limits: limits,
        presets: defaultLimitPresets,
        installed: installed,
      );

      const bored = WeekStats(
        days: 7,
        reasons: {
          's': {'bored': 4},
        },
      );
      expect(of(bored, [balanced])!.preset.id, 'strict');
      final strict = _social.withPreset(defaultLimitPresets[2]);
      expect(of(bored, [strict])!.preset.id, 'block');
      expect(of(bored, [_social.withPreset(defaultLimitPresets[3])]), isNull);

      const heavy = WeekStats(
        days: 7,
        apps: {'maps': 90000, _insta: 50000, _tube: 40000},
      );
      final s = of(heavy, [balanced])!;
      expect(
        [s.before, s.limit.name, s.limit.packages, s.preset.id],
        [
          null,
          'YouTube',
          [_tube],
          'balanced',
        ],
      );
      expect(of(const WeekStats(days: 7, apps: {_tube: 600}), []), isNull);
    });

    testWidgets('thin data is said plainly', (tester) async {
      _mock(tester).weeks = {
        0: {
          'days': 2,
          'apps': {_tube: 600},
        },
        1: {'days': 0},
      };
      await _pump(tester, const ReviewScreen());
      expect(find.text('No habit history yet.'), findsOneWidget);
      expect(find.text('Only 2 days of usage data so far.'), findsOneWidget);
      expect(find.text('No comparable week before yet.'), findsOneWidget);
      expect(find.textContaining('was '), findsNothing);
      expect(
        find.text(durationText(const Duration(minutes: 10))),
        findsOneWidget,
      );
    });

    testWidgets('no answer from Android is not an empty week', (tester) async {
      _mock(tester);
      await _pump(tester, const ReviewScreen());
      expect(find.text("Couldn't read your usage."), findsOneWidget);
    });

    testWidgets('full week, comparison, and the suggestion button', (
      tester,
    ) async {
      _mock(tester).weeks = {
        0: {
          'days': 7,
          'apps': {_tube: 25200},
          'sites': {},
          'earns': 2,
          'reasons': {
            's': {'bored': 4, 'reply': 1},
          },
        },
        1: {
          'days': 7,
          'apps': {_tube: 12600},
        },
      };
      final state = await _pump(
        tester,
        const ReviewScreen(),
        setUp: (s) {
          s.upsertLimit(_social.withPreset(s.limitPresets[1]));
          s.setDone(s.enabledHabits.first.id, true);
        },
      );
      expect(find.textContaining('done'), findsOneWidget);
      String t(int minutes) => durationText(Duration(minutes: minutes));
      expect(
        find.text('${t(420)} · ${t(60)} a day, was ${t(30)}'),
        findsOneWidget,
      );
      await tester.scrollUntilVisible(
        find.text('Switch Scroll to Strict'),
        200,
      );
      expect(find.text('40 pushups for extra time'), findsOneWidget);
      expect(find.text('Most often: Just bored'), findsOneWidget);
      await _tap(tester, find.text('Switch Scroll to Strict'));
      expect(state.limits.single.preset, 'strict');
      expect(find.text('Done.'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(state.limits.single.preset, 'balanced');
    });

    testWidgets('a notification tap opens the review, after any alarm', (
      tester,
    ) async {
      final ringing = StreamController<Set<int>>();
      addTearDown(ringing.close);
      _mock(tester);
      addTearDown(
        () => ReminderService.instance.openReviewRequest.value = false,
      );
      // Recorded before the app exists, as on a cold start.
      ReminderService.instance.handlePayload(reviewPayload);
      await _pump(tester, MorningGloryApp(ringing: ringing.stream));
      expect(find.byType(ReviewScreen), findsOneWidget);

      ringing.add({1});
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      ReminderService.instance.handlePayload(reviewPayload);
      await tester.pump();
      expect(find.byType(ReviewScreen), findsNothing);
      expect(ReminderService.instance.openReviewRequest.value, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Settings has the switch and time', (tester) async {
      _mock(tester);
      final state = await _pump(tester, const RemindersScreen());
      expect(state.settings.weeklyReviewMinutes, 19 * 60);
      await _tap(tester, find.widgetWithText(SwitchListTile, 'Weekly review'));
      expect(state.settings.weeklyReviewEnabled, isFalse);
      final again = await AppState.load();
      expect(again.settings.weeklyReviewEnabled, isFalse);
    });
  });

  group('320 dp and 200% text', () {
    Future<void> small(WidgetTester tester, Widget screen) async {
      _mock(tester)
        ..notes = [
          {'id': 'a', 'text': 'x' * 200, 'spoken': false},
        ]
        ..weeks = {
          0: {
            'days': 7,
            'apps': {_tube: 25200},
            'earns': 2,
            'reasons': {
              's': {'bored': 4},
            },
          },
          1: {
            'days': 7,
            'apps': {_tube: 12600},
          },
        };
      await _pump(
        tester,
        screen,
        size: const Size(320, 640),
        textScale: 2,
        setUp: (s) => s.upsertLimit(_social.withPreset(s.limitPresets[1])),
      );
    }

    Future<void> scrollThrough(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.drag(
          find.byType(Scrollable).hitTestable().first,
          const Offset(0, -300),
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }

    for (final (name, screen) in <(String, Widget)>[
      ('why', const WhyScreen(limitId: 's')),
      ('check-in', const CheckInScreen(limitId: 's')),
      ('doomscrolling', const CheckInScreen()),
      ('morning notes', const NotesScreen(forBlock: false)),
      ('block notes', const NotesScreen(forBlock: true)),
      ('review', const ReviewScreen()),
      ('reminders', const RemindersScreen()),
      (
        'a long note after an alarm',
        AlarmNoteScreen(note: Note(id: 'x', text: 'Get out of bed now. ' * 10)),
      ),
      ('blocked with a long note', const BlockedScreen(limitId: 's')),
    ]) {
      testWidgets(name, (tester) async {
        await small(tester, screen);
        await scrollThrough(tester);
      });
    }

    testWidgets('a Locked limit with a waiting change', (tester) async {
      await small(tester, _limitsTab);
      final app = tester.element(find.byType(LimitsScreen)).read<AppState>();
      final l = app.limits.single.withPreset(const LimitPreset(
          id: 'x', name: 'X', minutes: 5, strictness: Strictness.locked));
      app.upsertLimit(l);
      app.changeLimit('s', null);
      await tester.pumpAndSettle();
      await _scrollTo(tester, find.text('Scroll'));
      expect(find.textContaining(': deleted'), findsOneWidget);
      await _tap(tester, find.text('Scroll'));
      await _scrollTo(tester, find.text('Delete'));
      await _tap(tester, find.text('Delete'));
      expect(find.text('50 pushups'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('bored step', (tester) async {
      await small(tester, const WhyScreen(limitId: 's'));
      await _tap(tester, find.text('Just bored'));
      expect(find.text('Open anyway'), findsOneWidget);
      await scrollThrough(tester);
    });

    for (final open in ['Add limit', 'Scroll', 'Limit']) {
      testWidgets('$open sheet', (tester) async {
        await small(tester, _limitsTab);
        if (open == 'Limit') {
          await _scrollTo(tester, find.text('Websites'));
          await _tap(tester, find.text('Websites'));
        } else if (open == 'Scroll') {
          await _scrollTo(tester, find.text(open));
        }
        await _tap(
            tester,
            open == 'Add limit'
                ? find.byTooltip(open)
                : find.text(open).first);
        expect(find.byType(BottomSheet), findsOneWidget);
        await scrollThrough(tester);
      });
    }
  });
}
