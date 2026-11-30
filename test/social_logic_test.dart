import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/services/social/social_logic.dart';
import 'package:morning_glory/services/social/social_models.dart';

FriendStatus f(String name, int streak) => FriendStatus(
    uid: name,
    displayName: name,
    streak: streak,
    best: streak,
    todayDone: false,
    publicHabits: const []);

void main() {
  test('pairId sorts uids', () {
    expect(pairId('b', 'a'), 'a_b');
    expect(pairId('a', 'b'), 'a_b');
    expect(otherMember(['a', 'b'], 'a'), 'b');
  });

  test('friend codes', () {
    final rng = Random(1);
    for (var i = 0; i < 200; i++) {
      final c = generateFriendCode(rng);
      expect(isValidFriendCode(c), isTrue, reason: c);
      expect(RegExp(r'[01OI]').hasMatch(c.substring(3)), isFalse);
    }
    expect(isValidFriendCode('MG-0K2P'), isFalse);
    expect(isValidFriendCode('MG-7K2'), isFalse);
    expect(isValidFriendCode('XX-7K2P'), isFalse);
  });

  test('normalise', () {
    expect(normalizeFriendCode(' mg-7k2p '), 'MG-7K2P');
    expect(normalizeFriendCode('7k2p'), 'MG-7K2P');
    expect(normalizeFriendCode('mg7k2p'), 'MG-7K2P');
    expect(normalizeFriendCode(''), isNull);
    expect(normalizeFriendCode('MG-1111'), isNull);
    expect(normalizeFriendCode('toolongcode'), isNull);
  });

  test('status payload excludes private and disabled habits', () {
    final p = buildStatusPayload(
      displayName: 'Ana',
      streak: 3,
      best: 5,
      todayDone: false,
      today: DateTime(2026, 3, 7),
      habits: [
        (id: 'a', title: 'Water', icon: 'water', enabled: true, isPublic: true, done: true),
        (id: 'b', title: 'Secret', icon: 'check', enabled: true, isPublic: false, done: true),
        (id: 'c', title: 'Off', icon: 'check', enabled: false, isPublic: true, done: false),
      ],
    );
    expect(p['day'], '2026-03-07');
    final habits = p['publicHabits'] as List;
    expect(habits, hasLength(1));
    expect(habits.single, {'id': 'a', 'title': 'Water', 'icon': 'water', 'done': true});
    expect(p.toString().contains('Secret'), isFalse);
    expect(payloadsEqual(p, Map<String, dynamic>.from(p)), isTrue);
    final q = {...p, 'streak': 4};
    expect(payloadsEqual(p, q), isFalse);
    expect(payloadsEqual(p, null), isFalse);
  });

  test('friend todayDone staleness', () {
    final now = DateTime(2026, 3, 7, 9);
    expect(friendTodayDone(claimedDone: true, day: '2026-03-07', viewerNow: now), isTrue);
    expect(friendTodayDone(claimedDone: true, day: '2026-03-06', viewerNow: now), isTrue);
    expect(friendTodayDone(claimedDone: true, day: '2026-03-05', viewerNow: now), isFalse);
    expect(friendTodayDone(claimedDone: true, day: null, viewerNow: now), isFalse);
    expect(friendTodayDone(claimedDone: false, day: '2026-03-07', viewerNow: now), isFalse);
    // month boundary
    expect(friendTodayDone(claimedDone: true, day: '2026-02-28', viewerNow: DateTime(2026, 3, 1)),
        isTrue);
  });

  test('sorting', () {
    final s = sortFriends([f('zed', 2), f('amy', 2), f('bob', 9)]);
    expect(s.map((e) => e.displayName), ['bob', 'amy', 'zed']);
    final r = sortRequests([
      const FriendRequest(pairId: '1', otherUid: 'x', otherName: 'A', incoming: false),
      const FriendRequest(pairId: '2', otherUid: 'y', otherName: 'B', incoming: true),
    ]);
    expect(r.first.incoming, isTrue);
  });

  test('nudge availability', () {
    final now = DateTime(2026, 1, 1, 12);
    expect(nudgeAvailableFrom(null, now), isNull);
    expect(nudgeAvailableFrom(now.subtract(const Duration(hours: 5)), now), isNull);
    expect(nudgeAvailableFrom(now.subtract(const Duration(hours: 1)), now),
        now.add(const Duration(hours: 3)));
    expect(nudgeResultFromString('friendDone'), NudgeResult.friendDone);
    expect(nudgeResultFromString('??'), NudgeResult.error);
  });
}
