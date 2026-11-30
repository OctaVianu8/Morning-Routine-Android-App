import 'dart:math';

import 'social_models.dart';

/// Pure helpers for the friends feature (no Firebase). Contract: SOCIAL.md.

const String kFriendCodeAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const String kFriendCodePrefix = 'MG-';
const int kFriendCodeLength = 4;

/// The two uids sorted ascending and joined with '_'.
String pairId(String a, String b) =>
    a.compareTo(b) <= 0 ? '${a}_$b' : '${b}_$a';

/// The member of [members] that is not [me]; null if absent.
String? otherMember(List<String> members, String me) {
  for (final m in members) {
    if (m != me) return m;
  }
  return null;
}

String generateFriendCode([Random? rng]) {
  final r = rng ?? Random.secure();
  final body = List.generate(
      kFriendCodeLength, (_) => kFriendCodeAlphabet[r.nextInt(kFriendCodeAlphabet.length)]).join();
  return '$kFriendCodePrefix$body';
}

bool isValidFriendCode(String code) {
  if (!code.startsWith(kFriendCodePrefix)) return false;
  final body = code.substring(kFriendCodePrefix.length);
  return body.length == kFriendCodeLength &&
      body.split('').every(kFriendCodeAlphabet.contains);
}

/// Upper-cases, trims, adds "MG-" if missing. Returns null if the result is
/// not a valid code.
String? normalizeFriendCode(String input) {
  var s = input.trim().toUpperCase().replaceAll(RegExp(r'\s'), '');
  if (s.isEmpty) return null;
  if (!s.startsWith(kFriendCodePrefix)) {
    // Accept "MG7K2P" as well as "7K2P".
    if (s.startsWith('MG') && s.length == 2 + kFriendCodeLength) {
      s = s.substring(2);
    }
    s = '$kFriendCodePrefix$s';
  }
  return isValidFriendCode(s) ? s : null;
}

String dayString(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String trimName(String name, {int max = 40}) {
  final t = name.trim();
  if (t.isEmpty) return 'Friend';
  return t.length > max ? t.substring(0, max).trim() : t;
}

/// Firestore status payload (without updatedAt). Only habits the user marked
/// public are included; private ones never leave the phone.
/// [habits] items: id, title, icon, enabled, isPublic, done.
Map<String, dynamic> buildStatusPayload({
  required String displayName,
  required int streak,
  required int best,
  required bool todayDone,
  required DateTime today,
  required List<({String id, String title, String icon, bool enabled, bool isPublic, bool done})>
      habits,
}) {
  final pub = habits
      .where((h) => h.enabled && h.isPublic)
      .take(30)
      .map((h) => {'id': h.id, 'title': h.title, 'icon': h.icon, 'done': h.done})
      .toList();
  return {
    'displayName': displayName,
    'streak': streak < 0 ? 0 : streak,
    'best': best < 0 ? 0 : best,
    'todayDone': todayDone,
    'day': dayString(today),
    'publicHabits': pub,
  };
}

bool _deepEq(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_deepEq(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEq(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

bool payloadsEqual(Map<String, dynamic>? a, Map<String, dynamic>? b) =>
    a != null && b != null && _deepEq(a, b);

/// Whether a friend's "done today" claim still counts. We cannot know the
/// friend's timezone, so a `day` equal to the viewer's today or yesterday is
/// accepted (the friend may be a day ahead or behind); anything older, or
/// missing/unparseable, counts as not done.
bool friendTodayDone({
  required bool claimedDone,
  required String? day,
  required DateTime viewerNow,
}) {
  if (!claimedDone || day == null) return false;
  final yesterday = DateTime(viewerNow.year, viewerNow.month, viewerNow.day - 1);
  return day.compareTo(dayString(yesterday)) >= 0;
}

/// Streak descending, then name (case-insensitive).
List<FriendStatus> sortFriends(Iterable<FriendStatus> friends) {
  final l = friends.toList();
  l.sort((a, b) {
    final c = b.streak.compareTo(a.streak);
    if (c != 0) return c;
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  });
  return l;
}

/// Incoming requests first, then by name.
List<FriendRequest> sortRequests(Iterable<FriendRequest> reqs) {
  final l = reqs.toList();
  l.sort((a, b) {
    if (a.incoming != b.incoming) return a.incoming ? -1 : 1;
    return a.otherName.toLowerCase().compareTo(b.otherName.toLowerCase());
  });
  return l;
}

/// When the next nudge is allowed; null if lastSentAt is absent or the
/// cooldown has passed.
DateTime? nudgeAvailableFrom(DateTime? lastSentAt, DateTime now,
    {Duration cooldown = kNudgeCooldown}) {
  if (lastSentAt == null) return null;
  final at = lastSentAt.add(cooldown);
  return at.isAfter(now) ? at : null;
}

NudgeResult nudgeResultFromString(String? s) => switch (s) {
      'sent' => NudgeResult.sent,
      'cooldown' => NudgeResult.cooldown,
      'friendDone' => NudgeResult.friendDone,
      'notFriends' => NudgeResult.notFriends,
      'noDevices' => NudgeResult.noDevices,
      _ => NudgeResult.error,
    };
