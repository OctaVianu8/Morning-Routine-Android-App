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
/// Days [onBreak] are left out, and as many are planned after them.
List<PlannedReminder> planEveningReminders({
  required DateTime now,
  required bool enabled,
  required int minutes,
  required bool isTodayPerfect,
  required int remaining,
  required int streak,
  bool Function(DateTime)? onBreak,
}) {
  if (!enabled) return const [];
  const title = 'Did you do your routine today?';
  final out = <PlannedReminder>[];
  for (var i = 0, n = 0; n < eveningDays; i++) {
    final when = DateTime(now.year, now.month, now.day + i, minutes ~/ 60, minutes % 60);
    if (onBreak?.call(when) ?? false) continue;
    final id = eveningIdBase + n++;
    if (!when.isAfter(now)) continue;
    if (i == 0 && isTodayPerfect) continue;
    final String body;
    if (i == 0) {
      final left = remaining < 1 ? 1 : remaining;
      body = '$left ${left == 1 ? 'habit' : 'habits'} not ticked yet. Tap to log '
          '${left == 1 ? 'it' : 'them'}'
          '${streak > 0 ? ' and keep your $streak-day streak' : ''}.';
    } else {
      body = 'Tap to tick off today\'s routine and keep your streak going.';
    }
    out.add(PlannedReminder(id, when, title, body));
  }
  return out;
}

/// "Check tomorrow's alarm" ids: base + days ahead, 0 = today.
const alarmCheckIdBase = 50010;
const alarmCheckPayload = 'open_alarms';

/// Bedtime ids: base + the day of the alarm, 0 = today, up to [eveningDays].
const bedtimeIdBase = 50020;

/// A bedtime reminder this close to the alarm check becomes one with it.
const nightMergeMinutes = 30;

/// Pure planner for the night: the look at the next alarm, [eveningDays] ahead,
/// and when to go to bed for [sleepMinutes] of sleep (null = off), said
/// [leadMinutes] before. [clock] writes a time. Starts [startDay] days ahead: a
/// break without alarms needs none of it before its last evening.
List<PlannedReminder> planNight({
  required DateTime now,
  required bool checkEnabled,
  required int checkMinutes,
  required int? sleepMinutes,
  int leadMinutes = 30,
  required List<AlarmConfig> alarms,
  required String Function(DateTime) clock,
  int startDay = 0,
}) {
  // Starts yesterday, and past ones are only dropped at the end: a reminder
  // that already came with last night's check must not come again.
  final checks = [
    if (checkEnabled)
      for (var i = startDay == 0 ? -1 : 0; i < eveningDays; i++)
        _alarmCheck(now, startDay + i, alarmCheckIdBase + i, checkMinutes,
            alarms, clock),
  ];
  final out = <PlannedReminder>[];
  if (sleepMinutes != null) {
    for (var i = 0; i <= eveningDays; i++) {
      final ring = _morningAlarm(now, startDay + i, alarms);
      if (ring == null) continue;
      final bed = ring.subtract(Duration(minutes: sleepMinutes));
      final when = bed.subtract(Duration(minutes: leadMinutes));
      final title = 'Bed by ${clock(bed)} for ${sleepText(sleepMinutes)} of sleep';
      final check = checks
          .where((c) =>
              c.when.difference(when).inMinutes.abs() <= nightMergeMinutes)
          .firstOrNull;
      if (check == null) {
        out.add(PlannedReminder(bedtimeIdBase + i, when, title,
            'Your alarm rings at ${clock(ring)}.'));
      } else {
        checks.remove(check);
        out.add(PlannedReminder(
            check.id,
            check.when.isBefore(when) ? check.when : when,
            title,
            '${check.title}. Is that right? Tap to change it.'));
      }
    }
  }
  return [...checks, ...out].where((p) => p.when.isAfter(now)).toList()
    ..sort((a, b) => a.when.compareTo(b.when));
}

/// "8 hours" or "7 h 30 min".
String sleepText(int minutes) => minutes % 60 == 0
    ? '${minutes ~/ 60} hours'
    : '${minutes ~/ 60} h ${minutes % 60} min';

/// The first alarm of the morning [i] days ahead. Before 3:00 or after noon it
/// is for something else, like a nap.
DateTime? _morningAlarm(DateTime now, int i, List<AlarmConfig> alarms) {
  final day = DateTime(now.year, now.month, now.day + i);
  DateTime? first;
  for (final a in alarms) {
    if (!a.enabled || a.hour < 3 || a.hour >= 12) continue;
    final t = DateTime(day.year, day.month, day.day, a.hour, a.minute);
    // One that doesn't repeat only rings once, counted from now.
    final rings = a.repeats
        ? t.isAfter(now) &&
            a.nextOccurrence(t.subtract(const Duration(seconds: 1))) == t
        : a.nextOccurrence(now) == t;
    if (rings && (first == null || t.isBefore(first))) first = t;
  }
  return first;
}

/// Names what rings in the 24 hours after the check [i] days ahead.
PlannedReminder _alarmCheck(DateTime now, int i, int id, int minutes,
    List<AlarmConfig> alarms, String Function(DateTime) clock) {
  final when =
      DateTime(now.year, now.month, now.day + i, minutes ~/ 60, minutes % 60);
  final end =
      DateTime(when.year, when.month, when.day + 1, when.hour, when.minute);
  final rings = [
    for (final a in alarms)
      if (a.enabled)
        // One that doesn't repeat only rings once, counted from now.
        a.nextOccurrence(a.repeats ? when : now),
  ].where((t) => t.isAfter(when) && !t.isAfter(end)).toSet().toList()
    ..sort();
  final skipped = alarms.any((a) =>
      a.enabled && !(a.skippedAfter(when)?.isAfter(end) ?? true));
  return rings.isEmpty
      ? skipped
          ? PlannedReminder(id, when, 'No alarm in the morning',
              'You skipped it. Tap to change that.')
          : PlannedReminder(
              id, when, 'No alarm set for the morning', 'Tap to set one.')
      : PlannedReminder(
          id,
          when,
          '${rings.length == 1 ? 'Next alarm' : 'Next alarms'}: ${rings.map(clock).join(', ')}',
          'Is that right for tomorrow? Tap to change it.');
}
