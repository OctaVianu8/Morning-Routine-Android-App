import '../models/alarm_config.dart';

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

/// "Check tomorrow's alarm" ids: base + days ahead, 0 = today.
const alarmCheckIdBase = 50010;
const alarmCheckPayload = 'open_alarms';

/// Pure planner for the nightly look at the next alarm, [eveningDays] ahead.
/// Each one names what rings in the 24 hours after it; [clock] writes a time.
List<PlannedReminder> planAlarmChecks({
  required DateTime now,
  required bool enabled,
  required int minutes,
  required List<AlarmConfig> alarms,
  required String Function(DateTime) clock,
}) {
  if (!enabled) return const [];
  final out = <PlannedReminder>[];
  for (var i = 0; i < eveningDays; i++) {
    final when = DateTime(
        now.year, now.month, now.day + i, minutes ~/ 60, minutes % 60);
    if (!when.isAfter(now)) continue;
    final end = DateTime(when.year, when.month, when.day + 1, when.hour, when.minute);
    final rings = [
      for (final a in alarms)
        if (a.enabled)
          // One that doesn't repeat only rings once, counted from now.
          a.nextOccurrence(a.repeats ? when : now),
    ].where((t) => t.isAfter(when) && !t.isAfter(end)).toSet().toList()
      ..sort();
    out.add(rings.isEmpty
        ? PlannedReminder(alarmCheckIdBase + i, when,
            'No alarm set for the morning', 'Tap to set one.')
        : PlannedReminder(
            alarmCheckIdBase + i,
            when,
            '${rings.length == 1 ? 'Next alarm' : 'Next alarms'}: ${rings.map(clock).join(', ')}',
            'Is that right for tomorrow? Tap to change it.'));
  }
  return out;
}
