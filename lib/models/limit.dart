import 'dart:convert';
import 'dart:math' as math;

/// Earning extra time. Android enforces the minutes and the daily maximum;
/// these are what the app asks for and says.
const earnPushups = 20;
const earnMinutes = 5;
const earnsPerDay = 2;

/// What making a Locked limit easier costs: the pushups, or else the wait.
const unlockPushups = 50;
const lockedWaitDays = 3;

/// How hard a limit is to back out of. Declared from easy to hard.
enum Strictness {
  flexible('Flexible', 'Change it any time.'),
  firm('Firm', 'Making it easier waits until midnight.'),
  locked('Locked',
      'No extra minutes. Making it easier takes $unlockPushups pushups, or $lockedWaitDays days.');

  const Strictness(this.label, this.about);
  final String label;
  final String about;

  static Strictness of(Object? name) =>
      values.where((s) => s.name == name).firstOrNull ?? flexible;
}

/// An easier change that waits. A null [limit] means deleting it.
class PendingChange {
  const PendingChange(this.limit, this.from);
  final AppLimit? limit;
  final DateTime from;

  Map<String, dynamic> toJson() =>
      {'limit': limit?.toJson(), 'from': from.millisecondsSinceEpoch};

  factory PendingChange.fromJson(Map<String, dynamic> j) => PendingChange(
        j['limit'] == null
            ? null
            : AppLimit.fromJson(j['limit'] as Map<String, dynamic>),
        DateTime.fromMillisecondsSinceEpoch(j['from'] as int),
      );
}

/// Blocked hours. [to] at or before [from] runs past midnight; [days]
/// (Monday = 1) are the days it starts on.
class LimitHours {
  const LimitHours({required this.days, required this.from, required this.to});

  final Set<int> days;
  final int from; // minutes after midnight
  final int to;

  /// Every blocked minute of the week.
  Set<int> get _week => {
        for (final d in days)
          for (var m = from; m < (to <= from ? to + 1440 : to); m++)
            ((d - 1) * 1440 + m) % (7 * 1440),
      };

  bool covers(LimitHours other) => _week.containsAll(other._week);

  Map<String, dynamic> toJson() =>
      {'days': days.toList()..sort(), 'from': from, 'to': to};

  factory LimitHours.fromJson(Map<String, dynamic> j) => LimitHours(
        days: (j['days'] as List).cast<int>().toSet(),
        from: j['from'] as int,
        to: j['to'] as int,
      );
}

/// Apps and websites sharing one budget.
class AppLimit {
  const AppLimit({
    required this.id,
    this.name = '',
    this.packages = const [],
    this.sites = const [],
    this.minutes,
    this.opens,
    this.hours,
    this.asksWhy = false,
    this.preset,
    this.strictness = Strictness.flexible,
    this.pending,
  });

  final String id;
  final String name;
  final List<String> packages;
  final List<String> sites;

  /// Minutes a day; 0 = always blocked, null = no minute budget.
  final int? minutes;
  final int? opens;
  final LimitHours? hours;

  /// Ask "Why am I here?" before letting it open.
  final bool asksWhy;

  /// Id of the preset the rules came from; null = custom.
  final String? preset;

  final Strictness strictness;
  final PendingChange? pending;

  AppLimit withPending(PendingChange? p) => _with(strictness, p);
  AppLimit withStrictness(Strictness s) => _with(s, null);

  AppLimit _with(Strictness strictness, PendingChange? pending) => AppLimit(
        id: id,
        name: name,
        packages: packages,
        sites: sites,
        minutes: minutes,
        opens: opens,
        hours: hours,
        asksWhy: asksWhy,
        preset: preset,
        strictness: strictness,
        pending: pending,
      );

  /// Same limit, whatever is waiting.
  bool sameAs(AppLimit? other) =>
      other != null &&
      jsonEncode(withPending(null).toJson()) ==
          jsonEncode(other.withPending(null).toJson());

  /// Whether anything is allowed here that [old] did not allow.
  bool isEasierThan(AppLimit old) {
    bool more(int? now, int? before) =>
        before != null && (now == null || now > before);
    if (strictness.index < old.strictness.index ||
        !old.packages.every(coversApp) ||
        !old.sites.every(coversSite)) {
      return true;
    }
    if (minutes == 0) return false; // always blocked: no other rule matters
    return more(minutes, old.minutes) ||
        more(opens, old.opens) ||
        (old.asksWhy && !asksWhy) ||
        (old.hours != null && !(hours?.covers(old.hours!) ?? false));
  }

  /// Takes the preset's rules. Its strictness only ever raises this one's.
  AppLimit withPreset(LimitPreset p) => AppLimit(
        id: id,
        name: name,
        packages: packages,
        sites: sites,
        minutes: p.minutes,
        opens: p.opens,
        hours: p.hours,
        asksWhy: p.asksWhy,
        preset: p.id,
        strictness: p.strictness.index > strictness.index
            ? p.strictness
            : strictness,
      );

  /// Whether the rules are still exactly those of [p].
  bool follows(LimitPreset p) =>
      minutes == p.minutes &&
      opens == p.opens &&
      asksWhy == p.asksWhy &&
      '${hours?.toJson()}' == '${p.hours?.toJson()}';

  bool coversApp(String package) => packages.contains(package);

  /// A limit on reddit.com also covers old.reddit.com.
  bool coversSite(String site) =>
      sites.any((s) => site == s || site.endsWith('.$s'));

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'packages': packages,
        'sites': sites,
        'minutes': minutes,
        'opens': opens,
        'hours': hours?.toJson(),
        'asksWhy': asksWhy,
        'preset': ?preset,
        'strictness': strictness.name,
        'pending': ?pending?.toJson(),
      };

  factory AppLimit.fromJson(Map<String, dynamic> j) => AppLimit(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        packages: [...?(j['packages'] as List?)?.cast<String>()],
        sites: [...?(j['sites'] as List?)?.cast<String>()],
        minutes: j['minutes'] as int?,
        opens: j['opens'] as int?,
        hours: j['hours'] == null
            ? null
            : LimitHours.fromJson(j['hours'] as Map<String, dynamic>),
        asksWhy: j['asksWhy'] == true,
        preset: j['preset'] as String?,
        strictness: Strictness.of(j['strictness']),
        pending: j['pending'] == null
            ? null
            : PendingChange.fromJson(j['pending'] as Map<String, dynamic>),
      );
}

String newLimitId() => 'limit_${DateTime.now().millisecondsSinceEpoch}';

/// Rules that can be applied to a limit with one tap.
class LimitPreset {
  const LimitPreset({
    required this.id,
    required this.name,
    this.minutes,
    this.opens,
    this.hours,
    this.asksWhy = false,
    this.suggested = false,
    this.strictness = Strictness.flexible,
  });

  final String id;
  final String name;
  final int? minutes;
  final int? opens;
  final LimitHours? hours;
  final bool asksWhy;
  final bool suggested;
  final Strictness strictness;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'minutes': minutes,
        'opens': opens,
        'hours': hours?.toJson(),
        'asksWhy': asksWhy,
        'suggested': suggested,
        'strictness': strictness.name,
      };

  factory LimitPreset.fromJson(Map<String, dynamic> j) => LimitPreset(
        id: j['id'] as String,
        name: j['name'] as String,
        minutes: j['minutes'] as int?,
        opens: j['opens'] as int?,
        hours: j['hours'] == null
            ? null
            : LimitHours.fromJson(j['hours'] as Map<String, dynamic>),
        asksWhy: j['asksWhy'] == true,
        suggested: j['suggested'] == true,
        strictness: Strictness.of(j['strictness']),
      );
}

/// Used until a list is saved; nothing else may name a preset.
const defaultLimitPresets = [
  LimitPreset(id: 'light', name: 'Light', minutes: 60),
  LimitPreset(
      id: 'balanced',
      name: 'Balanced',
      minutes: 30,
      asksWhy: true,
      suggested: true),
  LimitPreset(
      id: 'strict',
      name: 'Strict',
      minutes: 15,
      opens: 5,
      hours: LimitHours(days: {1, 2, 3, 4, 5, 6, 7}, from: 22 * 60, to: 7 * 60),
      asksWhy: true,
      strictness: Strictness.firm),
  LimitPreset(
      id: 'block', name: 'Block', minutes: 0, strictness: Strictness.firm),
];

/// The answers to "Why am I here?", by the key Android stores.
const whyReasons = {
  'reply': 'Reply to someone',
  'post': 'Post something',
  'lookup': 'Look something up',
  'bored': 'Just bored',
};

/// Another limit that blocks some targets of this one right now, or [all].
typedef OtherBlock = ({
  AppLimit by,
  LimitStatus status,
  List<String> targets,
  bool all
});

/// Empty when [limit] is blocked by itself: then its own state says enough.
List<OtherBlock> blockedByOthers(AppLimit limit, List<AppLimit> limits,
    Map<String, LimitStatus>? status) {
  if (status?[limit.id]?.blocked != null) return const [];
  final out = <OtherBlock>[];
  for (final l in limits) {
    final s = status?[l.id];
    if (l.id == limit.id || s?.blocked == null) continue;
    final targets = [
      ...limit.packages.where(l.coversApp),
      ...limit.sites.where(l.coversSite),
    ];
    if (targets.isEmpty) continue;
    out.add((
      by: l,
      status: s!,
      targets: targets,
      all: targets.length == limit.packages.length + limit.sites.length,
    ));
  }
  return out;
}

/// Blocked limits first, then the ones with the least time left.
List<AppLimit> byUrgency(
    List<AppLimit> limits, Map<String, LimitStatus>? status) {
  int rank(AppLimit l) => switch (status?[l.id]) {
        null => 1 << 30,
        LimitStatus(blocked: _?) => -1,
        _ when blockedByOthers(l, limits, status).any((b) => b.all) => -1,
        final s => s.secondsLeft ?? 1 << 29,
      };
  final order = {for (final (i, l) in limits.indexed) l.id: i};
  return [...limits]..sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : order[a.id]!.compareTo(order[b.id]!);
    });
}

/// What Android says about one limit right now.
class LimitStatus {
  const LimitStatus({
    this.usedSeconds = 0,
    this.opens = 0,
    this.earnsLeft = 0,
    this.secondsLeft,
    this.blocked,
    this.blockedUntil,
    this.canEarn = false,
  });

  final int usedSeconds;
  final int opens;
  final int earnsLeft;
  final int? secondsLeft;

  /// 'always', 'hours', 'minutes', 'opens' or null.
  final String? blocked;
  final DateTime? blockedUntil;
  final bool canEarn;

  /// Nearly out: a fifth of the time or less, or the last open.
  bool runningLow(AppLimit l) {
    final minutes = l.minutes;
    final left = secondsLeft;
    return blocked == null &&
        ((minutes != null &&
                left != null &&
                left <= minutesToday(minutes) * 60 / 5) ||
            (l.opens != null && opens >= l.opens! - 1));
  }

  /// Today's minutes including earned time, for a limit of [minutes] a day.
  int minutesToday(int minutes) =>
      math.max(minutes, ((usedSeconds + (secondsLeft ?? 0)) / 60).round());

  factory LimitStatus.fromJson(Map<String, dynamic> j) {
    int? n(String k) => j[k] is num ? (j[k] as num).toInt() : null;
    final until = n('blockedUntil');
    return LimitStatus(
      usedSeconds: n('usedSeconds') ?? 0,
      opens: n('opens') ?? 0,
      earnsLeft: n('earnsLeft') ?? 0,
      secondsLeft: n('secondsLeft'),
      blocked: j['blocked'] is String ? j['blocked'] as String : null,
      blockedUntil:
          until == null ? null : DateTime.fromMillisecondsSinceEpoch(until),
      canEarn: j['canEarn'] == true,
    );
  }

  /// `{limitId: status}`; null when [raw] isn't that, so nobody shows zeros.
  static Map<String, LimitStatus>? parseAll(String? raw) {
    if (raw == null) return null;
    try {
      return {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
          if (e.value is Map<String, dynamic>)
            e.key: LimitStatus.fromJson(e.value as Map<String, dynamic>),
      };
    } catch (_) {
      return null;
    }
  }
}

final _host = RegExp(r'^[\p{L}\p{M}\p{N}_-]+(\.[\p{L}\p{M}\p{N}_-]+)+$',
    unicode: true);
final _ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

/// The site name in typed text ("https://www.Reddit.com/r/x" → "reddit.com"),
/// or null if there isn't one. Mirrors `siteOf` in BrowserAddress.kt: a site
/// named differently here would never match what Android reads.
String? normalizeSite(String input) {
  var s = input.trim().toLowerCase();
  if (s.isEmpty || s.contains(RegExp(r'\s'))) return null;
  final scheme = RegExp(r'^([a-z][a-z0-9+.-]*)://').firstMatch(s);
  if (scheme != null) {
    if (scheme[1] != 'http' && scheme[1] != 'https') return null;
    s = s.substring(scheme.end);
  }
  s = s.split(RegExp('[/?#]')).first.split('@').last;
  final colon = s.indexOf(':');
  if (colon >= 0) {
    if (!RegExp(r'^\d*$').hasMatch(s.substring(colon + 1))) return null;
    s = s.substring(0, colon);
  }
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  if (!_host.hasMatch(s)) return null;
  // "3.14" is a number, not a site.
  if (!_ipv4.hasMatch(s) &&
      !s.split('.').last.contains(RegExp(r'\p{L}', unicode: true))) {
    return null;
  }
  // Keep "m.me": only strip a prefix if a domain is left.
  for (final p in const ['www.', 'm.']) {
    if (s.startsWith(p) && s.substring(p.length).contains('.')) {
      s = s.substring(p.length);
    }
  }
  return s;
}
