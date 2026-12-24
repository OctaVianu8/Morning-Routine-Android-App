import 'app_pairs.dart';

enum HabitKind { check, focus, phoneDown, steps, timer, dont }

extension HabitKindX on HabitKind {
  bool get isInteractive => this != HabitKind.check;
}

enum PartOfDay {
  morning('Morning'),
  afternoon('Afternoon'),
  evening('Evening'),
  anytime('Anytime');

  const PartOfDay(this.label);
  final String label;
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// A morning habit shown on the Today checklist.
class Habit {
  const Habit({
    required this.id,
    required this.title,
    this.icon = 'check',
    this.enabled = true,
    this.reminderMinutes,
    this.isPublic = false,
    this.kind = HabitKind.check,
    this.target,
    this.blockedPackages = const [],
    this.blockedSites = const [],
    this.perWeek,
    this.partOfDay = PartOfDay.morning,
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

  /// How the habit is completed; interactive kinds only tick when finished.
  final HabitKind kind;

  /// Minutes, or steps (steps); null for check.
  final int? target;

  /// Android package names blocked during a focus block, or that break a
  /// "don't" habit.
  final List<String> blockedPackages;

  /// Websites that break a "don't" habit.
  final List<String> blockedSites;

  /// Goal of 1 to 6 days a week, Monday to Sunday; null = every day.
  final int? perWeek;

  bool get isDont => kind == HabitKind.dont;

  /// Whether the day streak needs it.
  bool get isDaily => !isDont && perWeek == null;

  final PartOfDay partOfDay;

  /// The habit that is auto-completed when an alarm is dismissed with pushups.
  static const String pushupsId = 'pushups';

  /// Opens the Gym screen, and is completed by the day's first exercise.
  static const String gymId = 'gym';

  /// Belongs to a part of the app, which ticks it: its type is fixed and it can
  /// be turned off, but not deleted.
  bool get isBuiltIn => id == pushupsId || id == gymId;

  static const gym = Habit(id: gymId, title: 'Gym', icon: 'fitness',
      enabled: false, perWeek: 3, partOfDay: PartOfDay.afternoon);

  /// The ones a new install starts with.
  static const starters = {'water', 'bed'};

  static final List<Habit> recommended = [
    const Habit(id: pushupsId, title: 'Do pushups', icon: 'fitness'),
    const Habit(id: 'water', title: 'Drink a glass of water', icon: 'water'),
    const Habit(id: 'bed', title: 'Make the bed', icon: 'bed'),
    const Habit(id: 'yogurt', title: 'Drink yogurt', icon: 'drink'),
    const Habit(id: 'outside', title: 'Go outside for 5 minutes', icon: 'sun',
        kind: HabitKind.timer, target: 5),
    const Habit(id: 'stretch', title: 'Stretch for 2 minutes', icon: 'yoga', enabled: false),
    Habit(id: 'nophone', title: 'No social media for 30 minutes', icon: 'nophone',
        enabled: false, kind: HabitKind.dont, target: 30, partOfDay: PartOfDay.anytime,
        blockedPackages: socialPackages, blockedSites: socialSites),
    const Habit(id: 'walk', title: 'Walk 1,000 steps', icon: 'walk', enabled: false,
        kind: HabitKind.steps, target: 1000, partOfDay: PartOfDay.afternoon),
    gym,
  ];

  Habit copyWith({
    String? title,
    String? icon,
    bool? enabled,
    int? reminderMinutes,
    bool clearReminder = false,
    bool? isPublic,
    HabitKind? kind,
    int? target,
    List<String>? blockedPackages,
    List<String>? blockedSites,
    int? perWeek,
    bool everyDay = false,
    PartOfDay? partOfDay,
  }) =>
      Habit(
        id: id,
        title: title ?? this.title,
        icon: icon ?? this.icon,
        enabled: enabled ?? this.enabled,
        reminderMinutes:
            clearReminder ? null : (reminderMinutes ?? this.reminderMinutes),
        isPublic: isPublic ?? this.isPublic,
        kind: kind ?? this.kind,
        target: target ?? this.target,
        blockedPackages: blockedPackages ?? this.blockedPackages,
        blockedSites: blockedSites ?? this.blockedSites,
        perWeek: everyDay ? null : (perWeek ?? this.perWeek),
        partOfDay: partOfDay ?? this.partOfDay,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'icon': icon,
        'enabled': enabled,
        'reminderMinutes': reminderMinutes,
        'public': isPublic,
        'kind': kind.name,
        'target': target,
        'blocked': blockedPackages,
        'blockedSites': blockedSites,
        'perWeek': perWeek,
        'partOfDay': partOfDay.name,
      };

  factory Habit.fromJson(Map<String, dynamic> j) => Habit(
        id: j['id'] as String,
        title: j['title'] as String,
        // Older versions stored an emoji; map it to the closest icon.
        icon: j['icon'] as String? ?? habitIconKeyForEmoji(j['emoji'] as String?),
        enabled: j['enabled'] as bool? ?? true,
        reminderMinutes: j['reminderMinutes'] as int?,
        isPublic: j['public'] as bool? ?? false,
        kind: _enumByName(HabitKind.values, j['kind'], HabitKind.check),
        target: j['target'] as int?,
        blockedPackages:
            (j['blocked'] as List?)?.cast<String>() ?? const [],
        blockedSites:
            (j['blockedSites'] as List?)?.cast<String>() ?? const [],
        perWeek: j['perWeek'] as int?,
        partOfDay:
            _enumByName(PartOfDay.values, j['partOfDay'], PartOfDay.morning),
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
