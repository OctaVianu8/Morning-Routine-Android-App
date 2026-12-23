import 'package:flutter/widgets.dart';

/// The ONE place clock times and dates are turned into text.
///
/// Times follow the phone's 12/24-hour setting
/// (`MediaQuery.alwaysUse24HourFormat`); dates are English (the app's only
/// language) but use day-month order everywhere except the US.
/// Pure helpers take the setting as an argument so they can be unit-tested.

/// Non-breaking space: keeps a number with its unit ("15 min").
const nbsp = ' ';

const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December'
];

String _two(int n) => n.toString().padLeft(2, '0');

/// "07:05" (24 h) or "7:05 AM" (12 h). AM/PM joined with a non-breaking space.
String clockText(int hour, int minute, {required bool use24h}) {
  if (use24h) return '${_two(hour)}:${_two(minute)}';
  final h12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$h12:${_two(minute)}$nbsp${hour < 12 ? 'AM' : 'PM'}';
}

/// "Monday 30 November" (or "Monday, November 30" in the US).
String longDateText(DateTime d, {String? countryCode}) {
  final wd = _weekdays[d.weekday - 1];
  final m = _months[d.month - 1];
  return countryCode == 'US' ? '$wd, $m ${d.day}' : '$wd ${d.day} $m';
}

/// "Mon 30 Nov" (or "Mon, Nov 30" in the US).
String shortDateText(DateTime d, {String? countryCode}) {
  final wd = _weekdays[d.weekday - 1].substring(0, 3);
  final m = _months[d.month - 1].substring(0, 3);
  return countryCode == 'US' ? '$wd, $m ${d.day}' : '$wd ${d.day} $m';
}

/// "today", "tomorrow", "yesterday" or "Mon 30 Nov".
String nearDayText(DateTime d, DateTime now, {String? countryCode}) {
  // UTC, so a clock change can't make a day shorter than 24 hours.
  final days = DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc(now.year, now.month, now.day))
      .inDays;
  return switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => 'yesterday',
    _ => shortDateText(d, countryCode: countryCode),
  };
}

/// "11 h 45 min", "45 min", "under a minute" — with non-breaking spaces.
String durationText(Duration d) {
  final mins = d.inMinutes;
  if (mins < 1) return 'under a minute';
  final h = mins ~/ 60, m = mins % 60;
  if (h == 0) return '$m${nbsp}min';
  if (m == 0) return '$h${nbsp}h';
  return '$h${nbsp}h $m${nbsp}min';
}

bool use24hOf(BuildContext context) =>
    MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false;

String? _country() =>
    WidgetsBinding.instance.platformDispatcher.locale.countryCode;

/// A clock time for display, following the phone's 12/24-hour setting.
String formatClock(BuildContext context, int hour, int minute) =>
    clockText(hour, minute, use24h: use24hOf(context));

String formatClockOf(BuildContext context, DateTime t) =>
    formatClock(context, t.hour, t.minute);

/// Minutes after midnight (reminder times) as a clock time.
String formatMinutesOfDay(BuildContext context, int minutes) =>
    formatClock(context, minutes ~/ 60, minutes % 60);

String formatLongDate(DateTime d) => longDateText(d, countryCode: _country());

String formatNearDay(DateTime d) =>
    nearDayText(d, DateTime.now(), countryCode: _country());

String formatShortDate(DateTime d) => shortDateText(d, countryCode: _country());
