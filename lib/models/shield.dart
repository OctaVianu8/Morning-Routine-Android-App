import 'dart:convert';

import 'limit.dart';

/// Pushups that open the browser again after a blocked page.
const shieldPushups = 10;
const shieldPauseMinutes = 10;

/// What Shield, the ready-made website blocker, does.
class ShieldRules {
  const ShieldRules({
    this.on = false,
    this.keywords = const [],
    this.allowed = const [],
    this.blockBrowsers = true,
  });

  final bool on;

  /// Blocked anywhere in an address or a search.
  final List<String> keywords;

  /// Sites that open although the list or a keyword matches.
  final List<String> allowed;

  /// Keep browsers closed whose address Android can't read.
  final bool blockBrowsers;

  ShieldRules copyWith(
          {bool? on,
          List<String>? keywords,
          List<String>? allowed,
          bool? blockBrowsers}) =>
      ShieldRules(
        on: on ?? this.on,
        keywords: keywords ?? this.keywords,
        allowed: allowed ?? this.allowed,
        blockBrowsers: blockBrowsers ?? this.blockBrowsers,
      );

  /// Whether anything opens here that [old] kept closed.
  bool isEasierThan(ShieldRules old) =>
      old.on &&
      (!on ||
          !old.keywords.every((k) => keywords.any(k.contains)) ||
          !allowed.every((s) =>
              old.allowed.any((o) => s == o || s.endsWith('.$o'))) ||
          (old.blockBrowsers && !blockBrowsers));

  Map<String, dynamic> toJson() => {
        'on': on,
        'keywords': keywords,
        'allowed': allowed,
        'blockBrowsers': blockBrowsers,
      };

  factory ShieldRules.fromJson(Map<String, dynamic> j) => ShieldRules(
        on: j['on'] == true,
        keywords: [...(j['keywords'] as List).cast<String>()],
        allowed: [...(j['allowed'] as List).cast<String>()],
        blockBrowsers: j['blockBrowsers'] != false,
      );

  bool sameAs(ShieldRules o) => jsonEncode(toJson()) == jsonEncode(o.toJson());
}

/// The rules, and easier ones that are waiting. Always Locked.
class Shield {
  const Shield(this.rules, {this.next, this.from});
  final ShieldRules rules;
  final ShieldRules? next;
  final DateTime? from;

  /// Applies [edit]. An easier result waits unless [unlocked]; a stricter one
  /// also goes into what is already waiting.
  Shield change(ShieldRules Function(ShieldRules) edit,
      {bool unlocked = false, required DateTime now}) {
    final changed = edit(rules);
    if (!unlocked && changed.isEasierThan(rules)) {
      final waiting = edit(next ?? rules);
      if (next != null && waiting.sameAs(next!)) return this;
      return Shield(rules,
          next: waiting,
          from: DateTime(now.year, now.month, now.day + lockedWaitDays,
              now.hour, now.minute));
    }
    final waiting = next == null ? null : edit(next!);
    return waiting == null || waiting.sameAs(changed)
        ? Shield(changed)
        : Shield(changed, next: waiting, from: from);
  }

  bool due(DateTime now) => next != null && !now.isBefore(from!);

  String toJson() => jsonEncode({
        ...rules.toJson(),
        if (next != null)
          'pending': {
            ...next!.toJson(),
            'from': from!.millisecondsSinceEpoch,
          },
      });

  factory Shield.fromJson(Map<String, dynamic> j) {
    final p = j['pending'];
    return Shield(ShieldRules.fromJson(j),
        next: p is Map<String, dynamic> ? ShieldRules.fromJson(p) : null,
        from: p is Map<String, dynamic>
            ? DateTime.fromMillisecondsSinceEpoch(p['from'] as int)
            : null);
  }
}

/// Everything Android knows about Shield and the guard.
class ShieldState {
  const ShieldState({
    this.shield = const Shield(ShieldRules()),
    this.attempts = const [],
    this.pausedUntil,
    this.guardFrom,
    this.guardTested = true,
    this.sites = 0,
    this.updatedAt,
    this.loading = false,
    this.browsers = const [],
  });

  final Shield shield;

  /// When a blocked page was tried, oldest first. Nothing else is kept.
  final List<DateTime> attempts;
  final DateTime? pausedUntil;

  /// When the pages the guard covers open after a wait.
  final DateTime? guardFrom;

  /// False when the guard was never tried on this make of phone.
  final bool guardTested;

  /// How many websites are on the downloaded list; 0 = no list yet.
  final int sites;
  final DateTime? updatedAt;
  final bool loading;

  /// Installed browsers whose address can't be read.
  final List<String> browsers;

  /// Null when [raw] can't be read, so nobody shows Shield as off by mistake.
  static ShieldState? parse(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      DateTime? time(Object? ms) => ms is int && ms > 0
          ? DateTime.fromMillisecondsSinceEpoch(ms)
          : null;
      return ShieldState(
        shield: j['rules'] == null
            ? const Shield(ShieldRules())
            : Shield.fromJson(j['rules'] as Map<String, dynamic>),
        attempts: [
          for (final a in j['attempts'] as List)
            DateTime.fromMillisecondsSinceEpoch(a as int),
        ],
        pausedUntil: time(j['pausedUntil']),
        guardFrom: time(j['guardFrom']),
        guardTested: j['guardTested'] != false,
        sites: j['sites'] as int,
        updatedAt: time(j['updatedAt']),
        loading: j['loading'] == true,
        browsers: [...(j['browsers'] as List).cast<String>()],
      );
    } catch (_) {
      return null;
    }
  }
}

/// Whole calendar days; UTC, so a clock change can't shorten one.
int daysSince(DateTime then, DateTime now) =>
    DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(then.year, then.month, then.day))
        .inDays;

/// The hour most attempts start in, once there are enough to mean something.
int? usualHour(List<DateTime> attempts) {
  if (attempts.length < 5) return null;
  final counts = <int, int>{};
  for (final a in attempts) {
    counts[a.hour] = (counts[a.hour] ?? 0) + 1;
  }
  final top = counts.entries.reduce((a, b) => b.value > a.value ? b : a);
  return top.value < 2 ? null : top.key;
}

/// Typed keywords: split at commas and new lines, lower case, no repeats.
List<String> parseKeywords(String text) => {
      for (final k in text.toLowerCase().split(RegExp(r'[,\n]')))
        if (k.trim().length > 1) k.trim().replaceAll(RegExp(r'\s+'), ' '),
    }.toList();
