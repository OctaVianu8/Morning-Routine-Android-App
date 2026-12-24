import 'dart:convert';

import '../models/app_pairs.dart';
import '../models/limit.dart';

// The weekly review's logic: no widgets, no channel, no clock of its own.

const reviewId = 61010;
const reviewPayload = 'open_review';

/// The next Sunday at [minutes] after midnight, strictly after [now].
DateTime nextReview(DateTime now, int minutes) {
  DateTime at(int days) => DateTime(
      now.year, now.month, now.day + days, minutes ~/ 60, minutes % 60);
  final days = (DateTime.sunday - now.weekday) % 7;
  return at(days).isAfter(now) ? at(days) : at(days + 7);
}

/// Seven days of what Android counted.
class WeekStats {
  const WeekStats({
    required this.days,
    this.apps = const {},
    this.sites = const {},
    this.earns = 0,
    this.reasons = const {},
    this.perDay = const [],
  });

  /// Days that have data.
  final int days;
  final Map<String, int> apps; // package -> seconds
  final Map<String, int> sites;
  final int earns;
  final Map<String, Map<String, int>> reasons; // limit id -> reason -> times

  /// Seconds in apps on each day, oldest first; null = no data.
  final List<int?> perDay;

  static WeekStats? parse(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      Map<String, int> counts(Object? m) => {
            if (m is Map)
              for (final e in m.entries)
                if (e.value is num) '${e.key}': (e.value as num).toInt(),
          };
      final reasons = j['reasons'];
      return WeekStats(
        days: (j['days'] as num).toInt(),
        apps: counts(j['apps']),
        sites: counts(j['sites']),
        earns: (j['earns'] as num?)?.toInt() ?? 0,
        reasons: {
          if (reasons is Map)
            for (final e in reasons.entries) '${e.key}': counts(e.value),
        },
        perDay: [
          if (j['perDay'] case final List<dynamic> all)
            for (final s in all) (s as num?)?.toInt(),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

/// Full weeks Android keeps.
const keptWeeks = 4;

/// Fewer days than this in either week and they are not compared.
const comparableDays = 4;

bool comparable(WeekStats now, WeekStats? before) =>
    before != null &&
    now.days >= comparableDays &&
    before.days >= comparableDays;

/// Seconds a day over the days with data. A week that [endsToday] leaves today
/// out, since it isn't over, unless there is nothing else.
int? dailyAverage(WeekStats week, {required bool endsToday}) {
  final all = week.perDay;
  final over = endsToday && all.isNotEmpty ? all.sublist(0, all.length - 1) : all;
  final days = over.nonNulls.isEmpty ? all.nonNulls : over.nonNulls;
  return days.isEmpty ? null : days.fold(0, (a, b) => a + b) ~/ days.length;
}

/// The reason given most often, or null if none was.
String? topReason(WeekStats week) {
  final total = <String, int>{};
  for (final byReason in week.reasons.values) {
    byReason.forEach((r, n) => total[r] = (total[r] ?? 0) + n);
  }
  total.removeWhere((r, n) => n <= 0 || !whyReasons.containsKey(r));
  if (total.isEmpty) return null;
  return total.entries.reduce((a, b) => b.value > a.value ? b : a).key;
}

typedef HabitDay = ({DateTime day, int done, int total});

/// The last seven days that have habit history, oldest first. Each is judged by
/// what was required on that day.
List<HabitDay> habitDays({
  required DateTime now,
  required DateTime? since,
  required Set<String> Function(DateTime) requiredOn,
  required bool Function(String, DateTime) isDone,
}) {
  if (since == null) return const [];
  final out = <HabitDay>[];
  for (var i = 6; i >= 0; i--) {
    final day = DateTime(now.year, now.month, now.day - i);
    if (day.isBefore(since)) continue;
    final ids = requiredOn(day);
    if (ids.isEmpty) continue;
    out.add((
      day: day,
      done: ids.where((id) => isDone(id, day)).length,
      total: ids.length,
    ));
  }
  return out;
}

/// Null unless two days differ. Today is unfinished, so it can't be the worst.
({HabitDay best, HabitDay worst})? bestAndWorst(
    List<HabitDay> days, DateTime now) {
  final over = [
    for (final d in days)
      if (d.day.isBefore(DateTime(now.year, now.month, now.day))) d,
  ];
  if (over.isEmpty) return null;
  double share(HabitDay d) => d.done / d.total;
  final best = days.reduce((a, b) => share(b) > share(a) ? b : a);
  final worst = over.reduce((a, b) => share(b) < share(a) ? b : a);
  return share(best) > share(worst) ? (best: best, worst: worst) : null;
}

/// [limit] is what the button saves; [before] is null for a new limit.
typedef Suggestion = ({AppLimit limit, AppLimit? before, LimitPreset preset});

const boredThreshold = 3;

/// A week's use above this is worth a limit (about 25 minutes a day).
const heavySeconds = 3 * 60 * 60;

/// The loosest preset that is nowhere looser than [limit] and not the same.
LimitPreset? stricterPreset(AppLimit limit, List<LimitPreset> presets) {
  const none = 1 << 30;
  if (limit.minutes == 0) return null;
  bool stricter(LimitPreset p) =>
      p.minutes == 0 ||
      (!limit.follows(p) &&
          (p.minutes ?? none) <= (limit.minutes ?? none) &&
          (p.opens ?? none) <= (limit.opens ?? none) &&
          (limit.hours == null || p.hours != null) &&
          ((p.minutes ?? none) < (limit.minutes ?? none) ||
              (p.opens ?? none) < (limit.opens ?? none) ||
              (p.hours != null && limit.hours == null)));
  final found = presets.where(stricter).toList()
    ..sort((a, b) => (b.minutes ?? none).compareTo(a.minutes ?? none));
  return found.firstOrNull;
}

/// One thing worth changing, or null. [installed] maps package to label.
Suggestion? suggest({
  required WeekStats week,
  required List<AppLimit> limits,
  required List<LimitPreset> presets,
  required Map<String, String> installed,
}) {
  int bored(AppLimit l) => week.reasons[l.id]?['bored'] ?? 0;
  final restless = limits.where((l) => bored(l) >= boredThreshold).toList()
    ..sort((a, b) => bored(b).compareTo(bored(a)));
  for (final l in restless) {
    final p = stricterPreset(l, presets);
    if (p != null) return (limit: l.withPreset(p), before: l, preset: p);
  }

  final preset =
      presets.where((p) => p.suggested).firstOrNull ?? presets.firstOrNull;
  if (preset == null) return null;
  // Only known time sinks: nobody wants to be told to limit their maps.
  final heavy = week.apps.entries
      .where((e) =>
          e.value >= heavySeconds &&
          installed.containsKey(e.key) &&
          appPairs.any((p) => p.package == e.key) &&
          !limits.any((l) => l.coversApp(e.key)))
      .toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (heavy.isEmpty) return null;
  final package = heavy.first.key;
  final t = withPairs([package], const [],
      installed: installed.keys.toSet(), limits: limits);
  return (
    limit: AppLimit(
            id: newLimitId(),
            name: installed[package]!,
            packages: t.packages,
            sites: t.sites)
        .withPreset(preset),
    before: null,
    preset: preset,
  );
}
