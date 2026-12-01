import 'package:material_ui/material_ui.dart';

import '../models/habit.dart';
import 'focus_screen.dart';
import 'step_walk_screen.dart';
import 'timer_habit_screen.dart';

/// Opens the running screen for an interactive habit. Plain checkboxes do nothing.
Future<void> openHabitRunner(BuildContext context, Habit habit) {
  final screen = switch (habit.kind) {
    HabitKind.focus => FocusScreen(habit: habit),
    HabitKind.phoneDown => TimerHabitScreen(habit: habit),
    HabitKind.steps => StepWalkScreen(habit: habit),
    HabitKind.check => null,
  };
  if (screen == null) return Future.value();
  return Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => screen));
}

/// `mm:ss`, never negative.
String formatCountdown(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}
