// Plain data types for the friends feature. No Firebase imports here: the UI
// depends only on these and on SocialService's method signatures.
// Contract: SOCIAL.md.

/// Minimum time between two nudges from the same sender to the same friend.
/// Enforced by the `sendNudge` Cloud Function; the app only displays it.
const kNudgeCooldown = Duration(hours: 4);

class SocialProfile {
  const SocialProfile({
    required this.uid,
    required this.displayName,
    required this.friendCode,
    this.email,
  });

  final String uid;
  final String displayName;

  /// e.g. "MG-7K2P"; shared with friends to connect.
  final String friendCode;
  final String? email;
}

class PublicHabit {
  const PublicHabit({
    required this.id,
    required this.title,
    required this.icon,
    required this.done,
  });

  final String id;
  final String title;

  /// Key into `habitIcons` (lib/design/habit_icons.dart).
  final String icon;
  final bool done;
}

class FriendStatus {
  const FriendStatus({
    required this.uid,
    required this.displayName,
    required this.streak,
    required this.best,
    required this.todayDone,
    required this.publicHabits,
    this.day,
    this.updatedAt,
  });

  final String uid;
  final String displayName;
  final int streak;
  final int best;

  /// Already false if the friend's last update is from an earlier day.
  final bool todayDone;
  final List<PublicHabit> publicHabits;

  /// The friend's local date of the last update, "YYYY-MM-DD".
  final String? day;
  final DateTime? updatedAt;
}

class FriendRequest {
  const FriendRequest({
    required this.pairId,
    required this.otherUid,
    required this.otherName,
    required this.incoming,
  });

  final String pairId;
  final String otherUid;
  final String otherName;

  /// true = they asked me (I can accept/decline); false = I asked them
  /// (I can cancel).
  final bool incoming;
}

enum SignInResult { signedIn, cancelled, unavailable, error }

enum AddFriendResult { sent, accepted, alreadyFriends, alreadyPending, notFound, self, error }

enum NudgeResult { sent, cooldown, friendDone, notFriends, noDevices, offline, error }

class NudgeOutcome {
  const NudgeOutcome(this.result, {this.retryAt});

  final NudgeResult result;

  /// When the next nudge to this friend is allowed (set for sent/cooldown).
  final DateTime? retryAt;
}
