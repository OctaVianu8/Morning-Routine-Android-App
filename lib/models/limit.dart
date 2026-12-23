import 'dart:convert';
import 'dart:math' as math;

/// Earning extra time. Android enforces the minutes and the daily maximum;
/// these are what the app asks for and says.
const earnPushups = 20;
const earnMinutes = 5;
const earnsPerDay = 2;

/// Blocked hours. [to] at or before [from] runs past midnight; [days]
/// (Monday = 1) are the days it starts on.
class LimitHours {
  const LimitHours({required this.days, required this.from, required this.to});

  final Set<int> days;
  final int from; // minutes after midnight
  final int to;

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
  });

  final String id;
  final String name;
  final int? minutes;
  final int? opens;
  final LimitHours? hours;
  final bool asksWhy;
  final bool suggested;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'minutes': minutes,
        'opens': opens,
        'hours': hours?.toJson(),
        'asksWhy': asksWhy,
        'suggested': suggested,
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
      asksWhy: true),
  LimitPreset(id: 'block', name: 'Block', minutes: 0),
];

/// The answers to "Why am I here?", by the key Android stores.
const whyReasons = {
  'reply': 'Reply to someone',
  'post': 'Post something',
  'lookup': 'Look something up',
  'bored': 'Just bored',
};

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
