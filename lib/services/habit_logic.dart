import '../models/habit.dart';

/// The types to choose from. [HabitKind.focus] and [HabitKind.phoneDown] are
/// timers too, see [timerPhone].
const habitTypes = {
  HabitKind.check: (name: 'Checkbox', help: 'You tick it yourself.'),
  HabitKind.timer: (
    name: 'Timer',
    help: 'Press Start. The habit is ticked when the time is up.'
  ),
  HabitKind.steps: (
    name: 'Steps',
    help: 'Press Start and walk. The habit is ticked when you reach your steps.'
  ),
  HabitKind.dont: (
    name: 'Block apps after alarm',
    help: 'Starts by itself when you turn your alarm off. Opening one of the apps '
        'or websites you choose warns you first; going on breaks the violet streak.'
  ),
};

/// "Your phone is", while a timer runs: what tells the three timers apart.
const timerPhone = {
  HabitKind.timer: (name: 'Free to use', help: 'Only a countdown.'),
  HabitKind.focus: (
    name: 'Partly blocked',
    help: 'The apps you choose are blocked. Giving up early costs math problems.'
  ),
  HabitKind.phoneDown: (
    name: 'Off limits',
    help: 'Using the phone before the time is up fails the habit.'
  ),
};

HabitKind habitTypeOf(HabitKind k) =>
    timerPhone.containsKey(k) ? HabitKind.timer : k;

int defaultTarget(HabitKind k) =>
    switch (k) { HabitKind.focus => 30, HabitKind.phoneDown || HabitKind.timer => 5,
      HabitKind.dont => 30, _ => 1000 };

/// "1,000" (the app is English only).
String formatCount(int n) => n
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// "Timer · 30 min · some apps blocked"; null for plain checkboxes.
String? habitKindSummary(Habit h) {
  if (!h.kind.isInteractive) return null;
  final target = h.target ?? defaultTarget(h.kind);
  final amount =
      h.kind == HabitKind.steps ? '${formatCount(target)} steps' : '$target min';
  if (h.isDont) return '$amount after your alarm';
  return switch (h.kind) {
    HabitKind.focus => 'Timer · $amount · some apps blocked',
    HabitKind.phoneDown => 'Timer · $amount · phone off limits',
    HabitKind.timer => 'Timer · $amount',
    _ => amount,
  };
}

/// "3 times a week"; null for every day.
String? perWeekText(int? n) => switch (n) {
      null => null,
      1 => 'Once a week',
      2 => 'Twice a week',
      _ => '$n times a week',
    };

/// How a "don't" habit went on one day. [none]: no alarm, so not counted.
enum DontStatus { none, running, kept, broken }

/// One day of a habit in its history.
enum DayMark { done, missed, frozen, none }

enum FocusOutcome { running, done, failed }

FocusOutcome focusOutcome(
    {required DateTime endsAt, required bool gaveUp, required DateTime now}) {
  if (gaveUp) return FocusOutcome.failed;
  return now.isBefore(endsAt) ? FocusOutcome.running : FocusOutcome.done;
}

/// Steps since [baseline]; a counter below the baseline means a reboot reset it.
// shortcut: steps walked before a reboot are lost, upgrade by persisting last seen value
int stepsSince(int baseline, int current) =>
    current >= baseline ? current - baseline : current;

List<(PartOfDay, List<Habit>)> groupByPartOfDay(List<Habit> habits) => [
      for (final p in PartOfDay.values)
        if (habits.any((h) => h.partOfDay == p))
          (
            p,
            [
              // Built-in ones first, as in Edit habits.
              ...habits.where((h) => h.partOfDay == p && h.isBuiltIn),
              ...habits.where((h) => h.partOfDay == p && !h.isBuiltIn),
            ]
          ),
    ];

/// The one running interactive-habit attempt, persisted in AppState.
class HabitAttempt {
  const HabitAttempt({
    required this.habitId,
    required this.kind,
    required this.startedAt,
    this.endsAt,
    this.stepBaseline,
  });

  final String habitId;
  final HabitKind kind;
  final DateTime startedAt;
  final DateTime? endsAt;
  final int? stepBaseline;

  Map<String, dynamic> toJson() => {
        'habitId': habitId,
        'kind': kind.name,
        'startedAt': startedAt.millisecondsSinceEpoch,
        'endsAt': endsAt?.millisecondsSinceEpoch,
        'stepBaseline': stepBaseline,
      };

  factory HabitAttempt.fromJson(Map<String, dynamic> j) => HabitAttempt(
        habitId: j['habitId'] as String,
        kind: HabitKind.values.firstWhere((k) => k.name == j['kind']),
        startedAt: DateTime.fromMillisecondsSinceEpoch(j['startedAt'] as int),
        endsAt: j['endsAt'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(j['endsAt'] as int),
        stepBaseline: j['stepBaseline'] as int?,
      );
}
