import 'package:flutter/foundation.dart';

import '../app_state.dart';
import 'social_models.dart';

export 'social_models.dart';

/// The friends feature: optional Google sign-in, status sync, friends,
/// requests and nudges. Contract: SOCIAL.md.
///
/// CONTRACT FOR THE UI: these public signatures are fixed. Every method
/// tolerates a missing Firebase (widget tests, no network, signed out):
/// it never throws, returns an empty/neutral value, and [available] is false.
///
/// (Skeleton: the bodies below are placeholders to be implemented.)
class SocialService {
  SocialService._();
  static final SocialService instance = SocialService._();

  /// False when Firebase could not be initialised (tests, no Play services).
  bool get available => false;

  /// The signed-in user, or null when signed out.
  final ValueNotifier<SocialProfile?> profile = ValueNotifier(null);

  /// Initialise Firebase, listen to auth state, register the FCM token and
  /// foreground nudge notifications. Called once from main(); never throws.
  Future<void> init() async {}

  Future<SignInResult> signInWithGoogle() async => SignInResult.unavailable;

  Future<void> signOut() async {}

  /// Deletes the account and all server data (Cloud Function). Local data
  /// on the phone is kept. Returns false on failure.
  Future<bool> deleteAccount() async => false;

  Future<void> setDisplayName(String name) async {}

  /// Accepted friends, highest streak first; empty when signed out.
  Stream<List<FriendStatus>> friends() => const Stream.empty();

  /// Pending requests, incoming first.
  Stream<List<FriendRequest>> requests() => const Stream.empty();

  Future<AddFriendResult> addFriendByCode(String code) async =>
      AddFriendResult.error;

  Future<void> respond(FriendRequest request, {required bool accept}) async {}

  Future<void> removeFriend(String friendUid) async {}

  Future<NudgeOutcome> nudge(String friendUid) async =>
      const NudgeOutcome(NudgeResult.offline);

  /// When I may nudge this friend again (null = now).
  Future<DateTime?> nudgeAvailableAt(String friendUid) async => null;

  /// Push my streak / done-today / public habits soon (debounced). Called on
  /// every AppState change; does nothing when signed out or unchanged.
  void scheduleStatusPush(AppState app) {}
}
