import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/habit_logic.dart';
import '../services/reminder_service.dart';
import 'focus_screen.dart';
import 'step_walk_screen.dart';
import 'timer_habit_screen.dart';

/// Opens the running screen for an interactive habit, or starts its timer.
/// Plain checkboxes and "don't" habits do nothing.
Future<void> openHabitRunner(BuildContext context, Habit habit) {
  if (habit.kind == HabitKind.timer) return _startTimer(context, habit);
  final screen = switch (habit.kind) {
    HabitKind.focus => FocusScreen(habit: habit),
    HabitKind.phoneDown => TimerHabitScreen(habit: habit),
    HabitKind.steps => StepWalkScreen(habit: habit),
    HabitKind.check || HabitKind.timer || HabitKind.dont => null,
  };
  if (screen == null) return Future.value();
  return Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => screen));
}

Future<void> _startTimer(BuildContext context, Habit habit) async {
  final now = DateTime.now();
  final end = now.add(
      Duration(minutes: habit.target ?? defaultTarget(HabitKind.timer)));
  final started = context.read<AppState>().startAttempt(HabitAttempt(
      habitId: habit.id, kind: HabitKind.timer, startedAt: now, endsAt: end));
  if (!started) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(
          content: Text('Another habit is already running. Finish it first.')));
    return;
  }
  await ReminderService.instance.requestPermissions();
  await ReminderService.instance
      .scheduleFocusDone(end, habit.title, title: "Time's up");
}

/// `mm:ss`, never negative.
String formatCountdown(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}
