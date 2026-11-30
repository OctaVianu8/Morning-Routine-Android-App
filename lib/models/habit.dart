/// A morning habit shown on the Today checklist.
class Habit {
  const Habit({
    required this.id,
    required this.title,
    this.icon = 'check',
    this.enabled = true,
    this.reminderMinutes,
    this.isPublic = false,
  });

  final String id;
  final String title;
  /// Key into `habitIcons` (lib/design/habit_icons.dart).
  final String icon;
  final bool enabled;

  /// Daily reminder time as minutes after midnight; null = no reminder.
  final int? reminderMinutes;

  /// Shown to friends (title, icon, done today). Private by default; private
  /// habits never leave the phone.
  final bool isPublic;

  /// The habit that is auto-completed when an alarm is dismissed with pushups.
  static const String pushupsId = 'pushups';

  static const List<Habit> recommended = [
    Habit(id: pushupsId, title: 'Do pushups', icon: 'fitness'),
    Habit(id: 'water', title: 'Drink a glass of water', icon: 'water'),
    Habit(id: 'bed', title: 'Make the bed', icon: 'bed'),
    Habit(id: 'yogurt', title: 'Drink yogurt', icon: 'drink'),
    Habit(id: 'outside', title: 'Go outside for 5 minutes', icon: 'sun'),
    Habit(id: 'stretch', title: 'Stretch for 2 minutes', icon: 'yoga', enabled: false),
    Habit(id: 'nophone', title: 'No social media for 30 minutes', icon: 'nophone', enabled: false),
  ];

  Habit copyWith({
    String? title,
    String? icon,
    bool? enabled,
    int? reminderMinutes,
    bool clearReminder = false,
    bool? isPublic,
  }) =>
      Habit(
        id: id,
        title: title ?? this.title,
        icon: icon ?? this.icon,
        enabled: enabled ?? this.enabled,
        reminderMinutes:
            clearReminder ? null : (reminderMinutes ?? this.reminderMinutes),
        isPublic: isPublic ?? this.isPublic,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'icon': icon,
        'enabled': enabled,
        'reminderMinutes': reminderMinutes,
        'public': isPublic,
      };

  factory Habit.fromJson(Map<String, dynamic> j) => Habit(
        id: j['id'] as String,
        title: j['title'] as String,
        // Older versions stored an emoji; map it to the closest icon.
        icon: j['icon'] as String? ?? habitIconKeyForEmoji(j['emoji'] as String?),
        enabled: j['enabled'] as bool? ?? true,
        reminderMinutes: j['reminderMinutes'] as int?,
        isPublic: j['public'] as bool? ?? false,
      );
}

/// Best-effort mapping from the emoji older versions stored, so existing
/// habits keep a sensible icon after the update.
String habitIconKeyForEmoji(String? emoji) {
  final e = (emoji ?? '').replaceAll('\uFE0F', '');
  const map = {
    '💪': 'fitness', '🏋': 'fitness', '🏃': 'run', '🚶': 'walk', '🚴': 'bike',
    '🧘': 'yoga', '💧': 'water', '🚰': 'water', '🥛': 'drink', '🥤': 'drink',
    '☕': 'coffee', '🍵': 'coffee', '🍎': 'fruit', '🍏': 'fruit', '🥗': 'food',
    '🍳': 'food', '💊': 'pill', '🛏': 'bed', '🛌': 'bed', '🌤': 'sun',
    '☀': 'sun', '🌞': 'sun', '🌳': 'outside', '🌲': 'outside', '🚿': 'shower',
    '🦷': 'teeth', '🪥': 'teeth', '📖': 'book', '📚': 'book', '✍': 'write',
    '📝': 'write', '🎓': 'study', '💼': 'work', '📋': 'plan', '🎵': 'music',
    '🎶': 'music', '🧠': 'meditate', '📵': 'nophone', '🚫': 'nophone',
    '📱': 'nophone', '🧹': 'clean', '🪴': 'plant', '🌱': 'plant', '🐶': 'pet',
    '🐱': 'pet', '📞': 'call', '💰': 'money', '❤': 'heart', '⏰': 'alarm',
    '✅': 'check', '✔': 'check',
  };
  return map[e] ?? 'check';
}
