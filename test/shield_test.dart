import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/main.dart';
import 'package:morning_glory/models/limit.dart';
import 'package:morning_glory/models/shield.dart';
import 'package:morning_glory/screens/shield_block_screen.dart';
import 'package:morning_glory/screens/shield_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/due_changes.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The fake Android side: keeps what Dart saves.
class _Native {
  Map<String, dynamic>? rules;
  List<int> attempts = [];
  int guardFrom = 0, pausedUntil = 0, sites = 317541;
  bool autoTime = true, guardTested = true;
  Map<String, dynamic>? blockedEvent;
  final calls = <String>[];

  Future<Object?> handle(MethodCall c) async {
    calls.add(c.method);
    switch (c.method) {
      case 'shield':
        return jsonEncode({
          'rules': rules,
          'attempts': attempts,
          'pausedUntil': pausedUntil,
          'guardFrom': guardFrom,
          'guardTested': guardTested,
          'sites': sites,
          'updatedAt': 0,
          'loading': false,
          'browsers': ['org.browser'],
        });
      case 'saveShield':
        rules = jsonDecode((c.arguments as Map)['json'] as String)
            as Map<String, dynamic>;
      case 'autoTime':
        return autoTime;
      case 'blockerEnabled':
        return true;
      case 'waitForGuard':
        return DateTime(2027, 1, 3, 9).millisecondsSinceEpoch;
      case 'launchableApps':
        return [
          {'package': 'org.browser', 'label': 'Other Browser'}
        ];
      case 'takeBlocked':
        final e = blockedEvent;
        blockedEvent = null;
        return e;
    }
    return null;
  }
}

void main() {
  late _Native native;
  late AppState app;

  Future<void> show(WidgetTester tester, Widget screen,
      {Map<String, dynamic>? rules,
      Size size = const Size(412, 2000),
      double textScale = 1,
      bool guardTested = true,
      Duration? paused}) async {
    native = _Native()
      ..rules = rules
      ..guardTested = guardTested
      ..pausedUntil = paused == null
          ? 0
          : DateTime.now().add(paused).millisecondsSinceEpoch;
    const channel = MethodChannel('morning_glory/habits');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, native.handle);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    app = await AppState.load();
    if (screen is MorningGloryApp) app.finishWelcome();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: screen is MorningGloryApp
          ? screen
          : MaterialApp(
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!),
              home: screen),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  const on = ShieldRules(on: true, keywords: ['zebra', 'horse']);
  final now = DateTime(2026, 12, 24, 10);
  final due = DateTime(2026, 12, 27, 10);

  test('what counts as easier', () {
    bool easier(ShieldRules r) => r.isEasierThan(on);
    expect(easier(on.copyWith(on: false)), isTrue);
    expect(easier(on.copyWith(keywords: ['zebra'])), isTrue);
    expect(easier(on.copyWith(keywords: ['zeb', 'horse', 'cow'])), isFalse);
    expect(easier(on.copyWith(allowed: ['a.com'])), isTrue);
    expect(easier(on.copyWith(blockBrowsers: false)), isTrue);
    expect(on.isEasierThan(on.copyWith(allowed: ['a.com'])), isFalse);
    expect(on.isEasierThan(const ShieldRules()), isFalse, reason: 'was off');
  });

  test('easier waits 3 days; stricter works at once and survives the wait', () {
    ShieldRules drop(ShieldRules r) => r.copyWith(
        keywords: [for (final k in r.keywords) if (k != 'horse') k]);
    var s = const Shield(on).change(drop, now: now);
    expect(s.rules.keywords, ['zebra', 'horse']);
    expect(s.from, due);
    // Asking again doesn't restart the wait.
    s = s.change(drop, now: now.add(const Duration(days: 1)));
    expect(s.from, due);
    s = s.change((r) => r.copyWith(keywords: [...r.keywords, 'cow']), now: now);
    expect(s.rules.keywords, ['zebra', 'horse', 'cow']);
    expect(s.next!.keywords, ['zebra', 'cow']);
    expect(s.due(due.subtract(const Duration(minutes: 1))), isFalse);
    expect(s.due(due), isTrue);
    // Same after a round trip to Android.
    final back = Shield.fromJson(jsonDecode(s.toJson()) as Map<String, dynamic>);
    expect(back.toJson(), s.toJson());

    final done = const Shield(on).change(drop, unlocked: true, now: now);
    expect([done.rules.keywords, done.next], [['zebra'], null]);
  });

  test('days, hours and keywords', () {
    expect(daysSince(DateTime(2026, 11, 1, 23), DateTime(2026, 12, 1)), 30);
    final at23 = [for (var d = 1; d < 5; d++) DateTime(2026, 12, d, 23, 10)];
    expect(usualHour(at23), isNull, reason: 'too few');
    expect(usualHour([...at23, DateTime(2026, 12, 6, 9)]), 23);
    expect(parseKeywords(' Zebra, big  horse\nzebra,,x'), ['zebra', 'big horse']);
    expect(ShieldState.parse('nonsense'), isNull);
  });

  testWidgets('a wait ends only while the clock sets itself', (tester) async {
    await show(tester, const SizedBox(),
        rules: jsonDecode(Shield(on, next: const ShieldRules(), from: DateTime(2020))
            .toJson()) as Map<String, dynamic>);
    native.autoTime = false;
    app.upsertLimit(AppLimit(
        id: 'l', minutes: 5, pending: PendingChange(null, DateTime(2020))));
    await applyDueChanges(app);
    expect(app.limits, hasLength(1));
    expect(native.rules!['on'], isTrue);

    native.autoTime = true;
    final result = await applyDueChanges(app);
    expect(app.limits, isEmpty);
    expect(result.shield!.shield.rules.on, isFalse);
  });

  testWidgets('on a phone the guard was never tried on, it promises nothing',
      (tester) async {
    await show(tester, const ShieldScreen(), guardTested: false);
    await tap(tester, find.text('Turn on'));
    expect(find.textContaining('never tested on a phone like yours'), findsOneWidget);
    expect(find.textContaining('are locked the same way'), findsNothing);
  });

  testWidgets('turning on explains the lock, then keywords add at once',
      (tester) async {
    await show(tester, const ShieldScreen());
    await tap(tester, find.text('Turn on'));
    expect(find.textContaining('Locked from the start'), findsOneWidget);
    await tap(tester, find.text('Not now'));
    expect(native.rules, isNull);
    await tap(tester, find.text('Turn on'));
    await tap(tester, find.text('Turn on').last);
    expect(find.text('On · Locked'), findsOneWidget);
    expect(find.text('Nothing blocked yet.'), findsOneWidget);
    expect(find.textContaining('317,541 websites'), findsOneWidget);
    expect(find.textContaining('not Other Browser'), findsOneWidget);

    final input = find.widgetWithText(TextField, 'Add keywords');
    await tester.enterText(input, 'Zebra, horse');
    await tap(tester, find.byTooltip('Add keywords'));
    expect(native.rules!['keywords'], ['zebra', 'horse']);
    await tap(tester, find.text('Undo'));
    expect(native.rules!['keywords'], isEmpty);

    await tester.enterText(input, 'cat');
    await tap(tester, find.byTooltip('Add keywords'));
    expect(find.text('Short keyword'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(native.rules!['keywords'], isEmpty);
  });

  testWidgets('removing, allowing and turning off ask first', (tester) async {
    await show(tester, const ShieldScreen(), rules: on.toJson());
    await tap(tester, find.byTooltip('Remove zebra'));
    expect(find.text('Shield is Locked'), findsOneWidget);
    await tap(tester, find.text('Keep it'));
    expect(native.rules, on.toJson());

    await tap(tester, find.text('Turn off Shield'));
    await tap(tester, find.text('Wait 3 days'));
    expect(native.rules!['on'], isTrue);
    expect((native.rules!['pending'] as Map)['on'], isFalse);
    expect(find.textContaining('Off from'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(native.rules!.containsKey('pending'), isFalse);
  });

  for (final (kind, text) in [
    ('shield', '10 pushups'),
    ('browser', 'Close'),
    ('guard', 'Wait 3 days'),
  ]) {
    testWidgets('a $kind event opens its screen', (tester) async {
      await show(tester, const MorningGloryApp());
      native.blockedEvent = {
        'limitId': '',
        'package': 'org.browser',
        'site': null,
        'kind': kind
      };
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
      if (kind == 'guard') {
        await tap(tester, find.text(text));
        expect(find.textContaining('It opens for a day on'), findsOneWidget);
      }
      if (kind == 'browser') {
        expect(find.textContaining("can't read Other Browser"), findsOneWidget);
      }
    });
  }

  testWidgets('a blocked page counts down until the browser opens',
      (tester) async {
    await show(tester, const ShieldBlockScreen(),
        paused: const Duration(minutes: 7, seconds: 30));
    expect(find.textContaining(RegExp(r'^07:[0-3]\d$')), findsOneWidget);
    expect(find.text('10 pushups'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    await show(tester, const ShieldBlockScreen(),
        paused: const Duration(milliseconds: 1500));
    expect(find.text('10 pushups'), findsOneWidget);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1600)));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Your browser is open again.'), findsOneWidget);
    expect(find.text('10 pushups'), findsNothing);
  });

  for (final (name, screen) in <(String, Widget)>[
    ('shield', const ShieldScreen()),
    ('blocked page', const ShieldBlockScreen()),
    ('blocked browser', const ShieldBlockScreen(browser: 'org.browser')),
    ('guard', const GuardScreen()),
  ]) {
    testWidgets('$name reflows at 320 dp and 200% text', (tester) async {
      await show(tester, screen,
          size: const Size(320, 640),
          textScale: 2,
          paused: const Duration(minutes: 9),
          rules: jsonDecode(Shield(on, next: const ShieldRules(), from: DateTime(2099))
              .toJson()) as Map<String, dynamic>);
      native.attempts = [for (var i = 0; i < 6; i++) now.millisecondsSinceEpoch];
      for (var i = 0; i < 10; i++) {
        await tester.drag(
            find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
