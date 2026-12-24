// The streak rules: no widgets, no storage, no clock of their own.

/// Full days in a row that earn a freeze, and how many are kept.
const freezeEvery = 5;
const maxFreezes = 3;

/// [frozen] holds the keys of the missed days a freeze covered; [toNext] is how
/// many more full days in a row earn the next freeze.
typedef Streak = ({int streak, int freezes, Set<String> frozen, int toNext});

/// Goes through every day from [first] to [today]. A full day grows the streak;
/// a missed one uses a freeze, or ends it. Today counts only once it is full.
/// A missed day [onBreak] changes nothing.
/// Days before [freezesFrom] neither earn nor use freezes.
Streak countStreak({
  required DateTime first,
  required DateTime today,
  required String freezesFrom,
  required String Function(DateTime) dayKey,
  required bool Function(DateTime) isFull,
  bool Function(DateTime)? onBreak,
}) {
  var streak = 0, freezes = 0, inARow = 0;
  final frozen = <String>{};
  final end = DateTime(today.year, today.month, today.day);
  for (var d = DateTime(first.year, first.month, first.day);
      !d.isAfter(end);
      d = DateTime(d.year, d.month, d.day + 1)) {
    final key = dayKey(d);
    final counts = key.compareTo(freezesFrom) >= 0;
    if (isFull(d)) {
      streak++;
      if (counts && ++inARow == freezeEvery) {
        inARow = 0;
        if (freezes < maxFreezes) freezes++;
      }
    } else if (d != end && !(onBreak?.call(d) ?? false)) {
      inARow = 0;
      if (counts && streak > 0 && freezes > 0) {
        freezes--;
        frozen.add(key);
      } else {
        streak = 0;
      }
    }
  }
  return (
    streak: streak,
    freezes: freezes,
    frozen: frozen,
    toNext: freezeEvery - inARow
  );
}
