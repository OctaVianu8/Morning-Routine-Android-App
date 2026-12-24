/// The longest break, and the normal days between two of them.
const maxBreakDays = 14;
const breakGapDays = 7;

DateTime dayOf(DateTime t, [int plus = 0]) =>
    DateTime(t.year, t.month, t.day + plus);

/// Days that can't break a streak, for illness or a holiday.
class DayBreak {
  DayBreak(DateTime from, DateTime to, {required this.ring})
      : from = dayOf(from),
        to = dayOf(to);

  final DateTime from;

  /// The last day of it.
  final DateTime to;

  /// Whether repeating alarms go on ringing.
  final bool ring;

  bool covers(DateTime t) => !dayOf(t).isBefore(from) && !dayOf(t).isAfter(to);

  DateTime get latestEnd => dayOf(from, maxBreakDays - 1);

  /// The first day the next one can start on.
  DateTime get nextFrom => dayOf(to, breakGapDays + 1);

  /// Silent alarms ring again strictly after this; null when they never stopped.
  DateTime? get quietUntil =>
      ring ? null : dayOf(to, 1).subtract(const Duration(seconds: 1));

  Map<String, dynamic> toJson() => {
        'from': from.toIso8601String(),
        'to': to.toIso8601String(),
        'ring': ring,
      };

  factory DayBreak.fromJson(Map<String, dynamic> j) => DayBreak(
      DateTime.parse(j['from'] as String), DateTime.parse(j['to'] as String),
      ring: j['ring'] as bool);
}
