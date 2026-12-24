import '../models/habit.dart';

const habitKindNames = {
  HabitKind.check: 'Checkbox',
  HabitKind.focus: 'Focus block',
  HabitKind.phoneDown: 'Phone-down timer',
  HabitKind.steps: 'Step walk',
  HabitKind.timer: 'Timer',
  HabitKind.dont: "Don't",
};

/// What each type does, for someone who has never used it.
const habitKindHelp = {
  HabitKind.check: 'You tick it yourself.',
  HabitKind.focus:
      'Blocks the apps you choose for some minutes. Giving up early costs math problems.',
  HabitKind.phoneDown:
      'Leave the phone alone for some minutes. Using it before the time is up fails.',
  HabitKind.steps: 'Press Start and walk. It is done when you reach your steps.',
  HabitKind.timer:
      'A countdown that ticks the habit at the end. You can use your phone meanwhile.',
  HabitKind.dont:
      'Stay off the apps and websites you choose after your alarm. Starts by itself.',
};

int defaultTarget(HabitKind k) =>
    switch (k) { HabitKind.focus => 30, HabitKind.phoneDown || HabitKind.timer => 5,
      HabitKind.dont => 30, _ => 1000 };

/// "1,000" (the app is English only).
String formatCount(int n) => n
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// "Focus block · 30 min"; null for plain checkboxes.
String? habitKindSummary(Habit h) {
  if (!h.kind.isInteractive) return null;
  final target = h.target ?? defaultTarget(h.kind);
  final amount =
      h.kind == HabitKind.steps ? '${formatCount(target)} steps' : '$target min';
  if (h.isDont) return '$amount after your alarm';
  return '${habitKindNames[h.kind]} · $amount';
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
          (p, habits.where((h) => h.partOfDay == p).toList()),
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
