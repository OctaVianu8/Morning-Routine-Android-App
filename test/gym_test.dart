import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/gym.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/screens/exercise_screens.dart';
import 'package:morning_glory/screens/gym_screen.dart';
import 'package:morning_glory/screens/today_screen.dart';
import 'package:morning_glory/screens/workout_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/gym_log.dart';
import 'package:morning_glory/widgets/gym_parts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

GymEntry entry(double? kg, int reps, {String day = '2026-12-01'}) =>
    GymEntry(exerciseId: 'x', day: day, weight: kg, reps: reps, at: 0);

GymChoice choice(String name) => gymChoices.firstWhere((c) => c.name == name);

String day(int d) => '2026-12-${'$d'.padLeft(2, '0')}';

/// Logs [ids] on [d], in that order.
void train(GymLog g, int d, List<String> ids) {
  for (final (i, id) in ids.indexed) {
    g.log(id, day(d), 20, 10, DateTime(2026, 12, d, 18, i));
  }
}

List<String> suggested(GymLog g, String name, int d) {
  g.startWorkout(choice(name), day(d));
  return g.workoutOn(day(d))!.items;
}

void main() {
  group('comparison', () {
    void check(GymEntry now, GymEntry before, Change change, String text) =>
        expect(compareEntries(now, before), (change: change, text: text));

    test('weight decides, then reps', () {
      check(entry(62.5, 6), entry(60, 10), Change.up, '+2.5 kg');
      check(entry(57.5, 12), entry(60, 8), Change.down, '−2.5 kg');
      check(entry(60, 9), entry(60, 8), Change.up, '+1 rep');
      check(entry(60, 6), entry(60, 8), Change.down, '−2 reps');
      check(entry(60, 8), entry(60, 8), Change.same, 'same');
      check(entry(5, 5), entry(null, 10), Change.up, '+5 kg');
      check(entry(null, 11), entry(null, 10), Change.up, '+1 rep');
    });

    test('results as text', () {
      expect(resultText(entry(60, 8)), '60 kg × 8');
      expect(resultText(entry(22.5, 8)), '22.5 kg × 8');
      expect(resultText(entry(100, 1)), '100 kg × 1');
      expect(resultText(entry(null, 1)), '1 rep');
    });

    test('one entry a day; correcting it keeps its place', () {
      final g = GymLog();
      train(g, 1, ['squat', 'leg_curl']);
      g.log('squat', day(1), 100, 5, DateTime(2026, 12, 1, 20));
      expect(g.entriesOf('squat').single.weight, 100);
      expect(g.itemsOn(day(1)).map((e) => e.id), ['squat', 'leg_curl']);
      expect(g.best('squat')!.weight, 100);
    });

    test('counts the exercises that went up this week', () {
      final g = GymLog();
      train(g, 18, ['squat', 'leg_curl', 'bench_press']);
      g.log('squat', day(22), 25, 10, DateTime(2026, 12, 22));
      g.log('leg_curl', day(22), 20, 9, DateTime(2026, 12, 22));
      g.log('dips', day(22), null, 9, DateTime(2026, 12, 22));
      expect(g.upSince(day(21)), 1);
    });
  });

  group('suggestions', () {
    test('sizes of the ready-made choices', () {
      final g = GymLog()..max = 12;
      final sizes = {
        for (final c in gymChoices) c.name: g.pickParts(c.parts, day(1)).length,
      };
      expect(sizes, {
        'Push': 7, 'Pull': 6, 'Legs': 4, 'Upper body': 12, 'Full body': 12,
        'Chest + triceps': 4, 'Back + biceps': 5, 'Chest + shoulders': 5,
      });
    });

    test('every part has a common exercise and ids are unique', () {
      for (final p in MusclePart.values) {
        expect(commonExercises.any((e) => e.part == p), isTrue, reason: p.name);
      }
      expect({for (final e in commonExercises) e.id}.length,
          commonExercises.length);
    });

    test('a first push day goes from heavy to light', () {
      expect(suggested(GymLog(), 'Push', 1), [
        'incline_db_press', 'bench_press', 'overhead_press', 'lateral_raise',
        'reverse_fly', 'overhead_extension', 'rope_pushdown',
      ]);
    });

    test('suggests what was logged last, so a swap sticks', () {
      final g = GymLog();
      suggested(g, 'Legs', 1);
      g.swap('squat', 'leg_press', day(1));
      expect(g.workoutOn(day(1))!.items, contains('leg_press'));
      train(g, 1, ['leg_press', 'leg_curl']);
      expect(suggested(g, 'Legs', 8), contains('leg_press'));
      expect(suggested(g, 'Legs', 8), isNot(contains('squat')));
    });

    test('left undone twice makes room for another', () {
      final g = GymLog();
      for (final d in [1, 3]) {
        expect(suggested(g, 'Legs', d), contains('standing_calf_raise'));
        train(g, d, ['squat']);
      }
      expect(suggested(g, 'Legs', 5), contains('seated_calf_raise'));
    });

    test('a list that was only looked at counts for nothing', () {
      final g = GymLog();
      for (final d in [1, 2, 3, 4]) {
        expect(suggested(g, 'Legs', d), contains('squat'));
      }
    });

    test('turned off for good, and a part with nothing left is gone', () {
      final g = GymLog()
        ..setHidden('leg_curl', true)
        ..setHidden('standing_calf_raise', true)
        ..setHidden('seated_calf_raise', true);
      expect(suggested(g, 'Legs', 1),
          ['squat', 'romanian_deadlift', 'leg_extension']);
      g.addToWorkout('leg_curl', day(1));
      expect(g.workoutOn(day(1))!.items.last, 'leg_curl');
    });

    test('too many parts: each muscle first, then the longest ago', () {
      final g = GymLog();
      final upper = choice('Upper body').parts;
      train(g, 1, ['bench_press']); // middle chest
      train(g, 5, ['incline_db_press']); // upper chest
      train(g, 6, ['lat_pulldown', 'cable_row']);
      final parts = g.pickParts(upper, day(8));
      expect(parts, hasLength(7));
      expect({for (final p in parts) p.muscle}, hasLength(5));
      expect(parts, contains(MusclePart.middleChest));
      expect(parts, isNot(contains(MusclePart.upperChest)));

      // Fewer places than muscles: the ones never trained win.
      g.max = 3;
      expect({for (final p in g.pickParts(upper, day(8))) p.muscle},
          {Muscle.shoulders, Muscle.biceps, Muscle.triceps});
    });

    test('learns the order from the third workout on', () {
      final g = GymLog();
      const mine = ['lateral_raise', 'overhead_press', 'bench_press', 'incline_db_press'];
      train(g, 1, mine);
      train(g, 3, mine);
      expect(suggested(g, 'Chest + shoulders', 4).first, 'incline_db_press');
      train(g, 5, mine);
      expect(suggested(g, 'Chest + shoulders', 7)..remove('reverse_fly'), mine);
    });

    test('used combinations move to the front; own ones after two times', () {
      final g = GymLog();
      final own = choiceOf({Muscle.triceps, Muscle.back});
      expect(own.name, 'Back + triceps');
      expect(choiceOf({Muscle.legs}).name, 'Legs');
      g
        ..startWorkout(own, day(1))
        ..startWorkout(choice('Legs'), day(2));
      expect(g.choices.first.name, 'Legs');
      expect(g.choices.any((c) => c.name == own.name), isFalse);
      g.startWorkout(own, day(3));
      expect(g.choices.first.name, 'Back + triceps');
    });

    test('everything survives saving', () {
      final g = GymLog()
        ..max = 5
        ..restSeconds = 60
        ..setHidden('squat', true);
      final e = g.addExercise('Zercher squat', MusclePart.quads, DateTime(2026));
      suggested(g, 'Legs', 1);
      g.log(e.id, day(1), 0, 8, DateTime(2026, 12, 1));
      final back = GymLog.decode(g.encode());
      expect(back.encode(), g.encode());
      expect(back.exercise(e.id)!.name, 'Zercher squat');
      expect(back.entriesOf(e.id).single.weight, isNull);
      expect(back.max, 5);
    });
  });

  group('in the app', () {
    Future<AppState> load([Map<String, Object> saved = const {}]) async {
      SharedPreferences.setMockInitialValues(saved);
      final app = await AppState.load();
      app.upsertHabit(Habit.gym.copyWith(enabled: true));
      return app;
    }

    Future<void> pump(WidgetTester tester, AppState app, Widget screen) async {
      RestBar.ends.value = null;
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: app, child: MaterialApp(home: screen)));
      await tester.pumpAndSettle();
    }

    test('an update adds Gym once, turned off, and leaves the rest', () async {
      final mine = [const Habit(id: 'a', title: 'Mine').toJson()];
      SharedPreferences.setMockInitialValues(
          {'habits': jsonEncode(mine), 'habitsVersion': 2});
      final app = await AppState.load();
      expect(app.habits.map((h) => h.id), ['a', 'gym']);
      expect(app.enabledHabits.map((h) => h.id), ['a']);
      expect((await AppState.load()).habits, hasLength(2));
    });

    test('pushups get their own icon, unless another one was picked', () async {
      Future<String> icon(String saved) async {
        SharedPreferences.setMockInitialValues({
          'habits': jsonEncode([
            Habit(id: Habit.pushupsId, title: 'Do pushups', icon: saved).toJson(),
          ]),
          'habitsVersion': 3,
        });
        final app = await AppState.load();
        return app.habits.firstWhere((h) => h.id == Habit.pushupsId).icon;
      }

      expect([await icon('fitness'), await icon('sun')], ['pushups', 'sun']);
    });

    testWidgets('own exercises: rename, delete and Undo keep the results',
        (tester) async {
      final app = await load();
      late String id;
      app.changeGym((g) =>
          id = g.addExercise('My press', MusclePart.upperChest, DateTime.now()).id);
      app.logExercise(id, '2026-12-01', 40, 8);
      app.logExercise(id, '2026-12-08', 42.5, 8);
      app.logExercise('squat', '2026-12-08', 60, 8);
      final all = app.gym.entriesOf(id);

      await pump(tester, app, const ExerciseScreen('squat'));
      expect(find.text('Rename'), findsNothing, reason: 'ready-made');

      await pump(tester, app, const ExercisesScreen());
      await tester.enterText(find.byType(TextField), 'my press');
      await tester.pumpAndSettle();
      await tester.tap(find.text('My press'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'squat');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('You already have one with this name'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'My old press');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(app.gym.exercise(id)!.name, 'My old press');
      expect(app.gym.entriesOf(id), hasLength(2));

      await tester.tap(find.text('Delete exercise'));
      await tester.pumpAndSettle();
      expect(find.text('Its 2 results will be deleted too.'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(app.gym.exercise(id), isNull);
      expect(app.gym.logged, {'squat'});
      expect((await AppState.load()).gym.logged, {'squat'});

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(app.gym.exercise(id)!.name, 'My old press');
      expect(app.gym.entriesOf(id), all);
    });

    test('the first exercise ticks Gym, and a hand untick stays', () async {
      final app = await load();
      app.logExercise('squat', app.today, 60, 8);
      expect(app.isDone(Habit.gymId), isTrue);
      app.setDone(Habit.gymId, false);
      app.logExercise('leg_curl', app.today, 30, 8);
      expect(app.isDone(Habit.gymId), isFalse);
      app.changeGym((g) => g.remove(g.entryOn('squat', app.today)!));
      expect((await AppState.load()).gym.logged, {'leg_curl'});
    });

    test('a workout past midnight belongs to the day it began', () async {
      final app = await load();
      app.clock = () => DateTime(2026, 12, 2, 0, 20);
      app.logExercise('squat', day(1), 60, 8);
      expect(app.isDone(Habit.gymId, DateTime(2026, 12, 1)), isTrue);
      expect(app.isDone(Habit.gymId), isFalse);
    });

    test('a backup brings the entries back', () async {
      final app = await load();
      app.logExercise('squat', app.today, 62.5, 8);
      final values = app.backupValues;
      SharedPreferences.setMockInitialValues({});
      final other = await AppState.load();
      await other.restore(values, DateTime.now());
      expect(other.gym.entriesOf('squat').single.weight, 62.5);
      expect(() => AppState.checkBackup({...values, 'gym': '{"entries":[[1]]}'}),
          throwsA(anything));
    });

    testWidgets('Today opens Gym without ticking it', (tester) async {
      final app = await load();
      app.setEnabledHabits({Habit.gymId});
      await pump(tester, app, const Scaffold(body: TodayScreen()));
      await tester.scrollUntilVisible(find.text('Gym'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Gym'));
      await tester.pumpAndSettle();
      expect(find.text('Start workout'), findsOneWidget);
      expect(app.isDone(Habit.gymId), isFalse);
    });

    testWidgets('a whole workout', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.6;
      addTearDown(tester.view.reset);
      final app = await load();
      app.clock = () => DateTime(2026, 12, 1, 18);
      app.logExercise('leg_curl', day(1), 30, 10);
      app.clock = () => DateTime(2026, 12, 8, 18);
      await pump(tester, app, const GymScreen());
      expect(find.text('7 days ago'), findsOneWidget);

      await tester.tap(find.text('Start workout'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Legs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start: 4 exercises'));
      await tester.pumpAndSettle();
      expect(find.text('New'), findsNWidgets(3));

      // A known exercise: one tap repeats it.
      await tester.tap(find.bySemanticsLabel('Leg curl').last);
      await tester.pumpAndSettle();
      expect(app.gym.entryOn('leg_curl', day(8))!.weight, 30);
      expect(find.text('same'), findsOneWidget);
      expect(app.isDone(Habit.gymId), isTrue);

      // Then more weight.
      await tester.tap(find.text('Leg curl'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More weight in kg'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('+2.5 kg'), findsOneWidget);
      expect(find.text('was 30 kg × 10'), findsOneWidget);

      // A new one asks first; a comma is a decimal point.
      await tester.tap(find.text('Squat'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '82,5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(app.gym.entryOn('squat', day(8))!.weight, 82.5);

      // Unticking can be undone.
      app.changeGym((g) {});
      await tester.tap(find.bySemanticsLabel('Squat').last);
      await tester.pumpAndSettle();
      expect(app.gym.entryOn('squat', day(8)), isNull);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(app.gym.entryOn('squat', day(8))!.weight, 82.5);

      await tester.tap(find.byTooltip('More for Standing calf raise'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Don't suggest again"));
      await tester.pumpAndSettle();
      expect(find.text('Standing calf raise'), findsNothing);
      expect(app.gym.isHidden('standing_calf_raise'), isTrue);
    });

    testWidgets('rest timer starts, stops, and remembers its time',
        (tester) async {
      final app = await load();
      app.changeGym((g) => g.startWorkout(gymChoices.first, app.today));
      await pump(tester, app, const WorkoutScreen());
      await tester.tap(find.text('Rest 1:30'));
      await tester.pump();
      expect(find.textContaining('Resting 1:'), findsOneWidget);
      await tester.tap(find.textContaining('Resting'));
      await tester.pumpAndSettle();
      expect(RestBar.ends.value, isNull);
      await tester.tap(find.byTooltip('Change the rest time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2:00'));
      await tester.pumpAndSettle();
      expect(find.text('Rest 2:00'), findsOneWidget);
    });

    testWidgets('fits a small screen with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final app = await load();
      for (final (i, d) in [1, 3, 5].indexed) {
        app.changeGym((g) => g.log('overhead_extension', day(d), 20.0 + i, 12,
            DateTime(2026, 12, d)));
      }
      app.changeGym((g) => g.startWorkout(gymChoices.first, app.today));
      app.logExercise('overhead_extension', app.today, 22.5, 12);
      for (final screen in const [
        GymScreen(),
        StartWorkoutScreen(),
        WorkoutScreen(),
        ExerciseScreen('overhead_extension'),
        ExercisesScreen(),
      ]) {
        await pump(tester, app, screen);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -900));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$screen');
      }
      tester.view.physicalSize = const Size(320, 2400);
      await pump(tester, app, const ExerciseScreen('overhead_extension'));
      await tester.tap(find.byType(ChangeMark).first);
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsOneWidget);
    });
  });
}
