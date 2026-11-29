/// One planned evening notification.
class PlannedReminder {
  const PlannedReminder(this.id, this.when, this.title, this.body);
  final int id;
  final DateTime when;
  final String title;
  final String body;

  @override
  String toString() => 'PlannedReminder($id, $when, $body)';
}

/// Base of the evening id range (base + days ahead, 0 = today). Habit
/// reminders use ids >= 100000, so the ranges never collide.
const eveningIdBase = 50000;
const eveningDays = 7;
const eveningPayload = 'open_today';

/// Pure planner for the next [eveningDays] evenings (today included).
///
/// Today is planned only if it is not perfect yet and [minutes] is still ahead
/// of [now]. Future days get a generic body since nothing is known about them.
List<PlannedReminder> planEveningReminders({
  required DateTime now,
  required bool enabled,
  required int minutes,
  required bool isTodayPerfect,
  required int remaining,
  required int streak,
}) {
  if (!enabled) return const [];
  const title = 'Did you do your routine today?';
  final out = <PlannedReminder>[];
  for (var i = 0; i < eveningDays; i++) {
    final when = DateTime(now.year, now.month, now.day + i, minutes ~/ 60, minutes % 60);
    if (!when.isAfter(now)) continue;
    if (i == 0 && isTodayPerfect) continue;
    final String body;
    if (i == 0) {
      final n = remaining < 1 ? 1 : remaining;
      body = '$n ${n == 1 ? 'habit' : 'habits'} not ticked yet. Tap to log '
          '${n == 1 ? 'it' : 'them'}'
          '${streak > 0 ? ' and keep your $streak-day streak' : ''}.';
    } else {
      body = 'Tap to tick off today\'s routine and keep your streak going.';
    }
    out.add(PlannedReminder(eveningIdBase + i, when, title, body));
  }
  return out;
}
