import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/limit.dart';
import 'package:morning_glory/pushup/pose_camera_view.dart';
import 'package:morning_glory/screens/limits_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppLimit limit({
  Strictness strictness = Strictness.flexible,
  int? minutes = 30,
  int? opens,
  LimitHours? hours,
  bool asksWhy = false,
  List<String> packages = const ['a'],
  List<String> sites = const ['old.reddit.com'],
}) =>
    AppLimit(
        id: 'l',
        name: 'Scroll',
        packages: packages,
        sites: sites,
        minutes: minutes,
        opens: opens,
        hours: hours,
        asksWhy: asksWhy,
        strictness: strictness);

LimitHours hours(int from, int to, [Set<int> days = const {1, 2}]) =>
    LimitHours(days: days, from: from * 60, to: to * 60);

Future<AppState> load([List<AppLimit> limits = const []]) async {
  SharedPreferences.setMockInitialValues({});
  final app = await AppState.load();
  limits.forEach(app.upsertLimit);
  return app;
}

void main() {
  test('what counts as easier', () {
    void check(AppLimit from, AppLimit to, bool easier, String why) =>
        expect(to.isEasierThan(from), easier, reason: why);
    final base = limit(opens: 5, asksWhy: true, hours: hours(22, 7));
    AppLimit but({int? minutes = 30, int? opens = 5, bool asksWhy = true,
            LimitHours? at, bool noHours = false}) =>
        limit(minutes: minutes, opens: opens, asksWhy: asksWhy,
            hours: noHours ? null : at ?? hours(22, 7));
    check(base, but(), false, 'same');
    check(base, but(minutes: 29), false, 'fewer minutes');
    check(base, but(minutes: 31), true, 'more minutes');
    check(base, but(minutes: null), true, 'no minute limit');
    check(base, but(opens: 6), true, 'more opens');
    check(base, but(opens: null), true, 'no open limit');
    check(base, but(asksWhy: false), true, 'stops asking');
    check(base, but(noHours: true), true, 'no hours');
    check(base, but(at: hours(21, 8)), false, 'longer hours');
    check(base, but(at: hours(23, 7)), true, 'shorter hours');
    check(base, but(at: hours(22, 7, {1})), true, 'fewer days');
    check(base, but(minutes: 10, opens: 9), true, 'both ways is easier');
    check(base, limit(minutes: 0), false, 'always blocked beats every rule');
    check(limit(minutes: 0), base, true, 'no longer always blocked');
    check(limit(), limit(packages: ['a', 'b']), false, 'one more app');
    check(limit(), limit(packages: []), true, 'an app less');
    check(limit(), limit(sites: ['reddit.com']), false, 'wider site');
    check(limit(sites: ['reddit.com']), limit(), true, 'narrower site');
    check(limit(strictness: Strictness.firm), limit(), true, 'less strict');
    check(limit(), limit(strictness: Strictness.locked), false, 'stricter');
    // Sunday night runs into Monday morning.
    check(limit(hours: hours(0, 6, {1})), limit(hours: hours(22, 7, {7})),
        false, 'over the week end');
  });

  test('presets raise strictness, never lower it', () {
    LimitPreset preset(String id) =>
        defaultLimitPresets.firstWhere((p) => p.id == id);
    expect(limit().withPreset(preset('light')).strictness, Strictness.flexible);
    expect(limit().withPreset(preset('block')).strictness, Strictness.firm);
    expect(
        limit(strictness: Strictness.locked)
            .withPreset(preset('light'))
            .strictness,
        Strictness.locked);
  });

  test('a Firm limit gets easier at midnight, stricter at once', () async {
    final now = DateTime(2026, 12, 31, 23, 50);
    final firm = limit(strictness: Strictness.firm);
    final app = await load([firm]);
    final easier = limit(strictness: Strictness.firm, minutes: 60);

    expect(app.changeLimit('l', easier, now: now), DateTime(2027));
    expect(app.limits.single.minutes, 30);
    app.applyDueLimits(DateTime(2026, 12, 31, 23, 59));
    expect(app.limits.single.minutes, 30);

    // Saved, and applied by the next start.
    final again = await AppState.load();
    again.applyDueLimits(DateTime(2027));
    expect(again.limits.single.minutes, 60);
    expect(again.limits.single.pending, isNull);

    // A stricter change is immediate and drops the waiting one.
    expect(app.changeLimit('l', limit(strictness: Strictness.firm, minutes: 5)),
        isNull);
    expect(app.limits.single.minutes, 5);
    expect(app.limits.single.pending, isNull);

    app.changeLimit('l', null, now: now);
    expect(app.limits, hasLength(1));
    app.cancelPendingLimit('l');
    app.applyDueLimits(DateTime(2028));
    expect(app.limits, hasLength(1));
    app.changeLimit('l', null, now: now);
    app.applyDueLimits(DateTime(2028));
    expect(app.limits, isEmpty);
  });

  test('a Locked limit waits 3 days unless unlocked', () async {
    final app = await load([limit(strictness: Strictness.locked)]);
    final now = DateTime(2026, 12, 23, 22, 15);
    final due = DateTime(2026, 12, 26, 22, 15);
    expect(app.changeLimit('l', limit(), now: now), due);
    // Asking again keeps the first wait.
    expect(app.changeLimit('l', limit(), now: DateTime(2026, 12, 24)), due);
    expect(app.changeLimit('l', limit(), unlocked: true, now: now), isNull);
    expect(app.limits.single.strictness, Strictness.flexible);
    expect(app.limits.single.pending, isNull);
  });

  group('screens', () {
    late AppState app;
    Future<void> show(WidgetTester tester, Widget home, AppLimit l) async {
      const channel = MethodChannel('morning_glory/habits');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          channel, (c) async => c.method == 'blockerEnabled' ? false : null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      app = await load([l]);
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: app, child: MaterialApp(home: Scaffold(body: home))));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('Firm: the plate shows the label, the wait and Cancel', (
      tester,
    ) async {
      await show(tester, const LimitsScreen(),
          limit(strictness: Strictness.firm));
      expect(find.textContaining('Custom · Firm · '), findsOneWidget);
      await tap(tester, find.text('Scroll'));
      await tap(tester, find.text('Time per day'));
      await tester.enterText(find.byType(TextField).last, '60');
      await tap(tester, find.text('Set'));
      await tap(tester, find.text('Save'));
      expect(find.text('From tomorrow: 60 min a day'), findsOneWidget);
      expect(find.text('Scroll changes at midnight'), findsOneWidget);
      expect(app.limits.single.minutes, 30);
      await tap(tester, find.text('Cancel'));
      expect(app.limits.single.pending, isNull);
      expect(find.textContaining('From tomorrow'), findsNothing);
    });

    testWidgets('Locked: keep it, wait, or 50 pushups', (tester) async {
      await show(tester, const LimitsScreen(),
          limit(strictness: Strictness.locked));
      Future<void> delete(String answer) async {
        // "Keep it" leaves the editor open.
        if (find.byTooltip('Delete').evaluate().isEmpty) {
          await tap(tester, find.text('Scroll'));
        }
        await tap(tester, find.byTooltip('Delete'));
        await tester.tap(find.text(answer));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await delete('Keep it');
      expect(app.limits.single.pending, isNull);
      await delete('Wait 3 days');
      expect(app.limits.single.pending!.limit, isNull);

      await delete('50 pushups');
      final camera =
          tester.widget<PushupCameraView>(find.byType(PushupCameraView));
      camera.onRep(49);
      await tester.pump();
      expect(app.limits, hasLength(1));
      expect(find.text('49 / 50'), findsOneWidget);
      camera.onRep(50);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(app.limits, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(app.limits.single.strictness, Strictness.locked);
    });

    testWidgets('the level can be changed from the limit itself', (
      tester,
    ) async {
      await show(tester, const LimitsScreen(), limit());
      await tap(tester, find.text('Scroll'));
      await tap(tester, find.text('Flexible'));
      await tap(tester, find.text('Firm'));
      await tap(tester, find.text('Save'));
      expect(app.limits.single.strictness, Strictness.firm);
      expect(app.limits.single.minutes, 30);
    });

    testWidgets('leaving the pushups changes nothing', (tester) async {
      await show(tester, const LimitsScreen(),
          limit(strictness: Strictness.locked));
      await tap(tester, find.text('Scroll'));
      await tap(tester, find.byTooltip('Delete'));
      await tester.tap(find.text('50 pushups'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Leave without changing'));
      await tester.pump(const Duration(seconds: 1));
      expect(app.limits.single.pending, isNull);
    });

    testWidgets('the editor sets Locked at once and lowers it later', (
      tester,
    ) async {
      await show(tester, const LimitsScreen(),
          limit(strictness: Strictness.firm));
      Future<void> choose(String level) async {
        await tap(tester, find.text('Scroll'));
        await tap(tester, find.text('Firm'));
        await tap(tester, find.text(level));
        await tap(tester, find.text('Save'));
      }

      await choose('Flexible');
      expect(app.limits.single.strictness, Strictness.firm);
      expect(app.limits.single.pending!.limit!.strictness, Strictness.flexible);

      expect(find.text('From tomorrow: Flexible'), findsOneWidget);

      await choose('Locked');
      expect(app.limits.single.strictness, Strictness.locked);
    });
  });
}
