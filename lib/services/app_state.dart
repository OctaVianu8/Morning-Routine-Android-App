import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alarm_config.dart';
import '../models/app_settings.dart';
import '../models/habit.dart';
import '../models/limit.dart';
import 'habit_logic.dart';

/// Single source of truth for persisted app data (alarms, habits, daily
/// completions, settings). Exposed to the widget tree with `provider`.
///
/// Side effects (re-scheduling alarms / reminders) are wired in main.dart via
/// [onAlarmsChanged] and [onHabitsChanged]; screens only call the mutators.
class AppState extends ChangeNotifier {
  AppState(this._prefs);

  final SharedPreferences _prefs;

  /// Tests move it to build up earlier days.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  static const _kAlarms = 'alarms';
  static const _kHabits = 'habits';
  static const _kSettings = 'settings';
  static const _kDone = 'completions';
  static const _kBest = 'bestStreak';
  static const _kAttempt = 'activeAttempt';
  static const _kRequired = 'requiredHabits';
  static const _kLimits = 'limits';
  static const _kPresets = 'limitPresets';
  static const _baseline = '0000-00-00';

  List<AlarmConfig> _alarms = [];
  List<Habit> _habits = [];
  AppSettings _settings = const AppSettings();
  // 'yyyy-MM-dd' -> ids of habits completed that day.
  Map<String, Set<String>> _done = {};
  // 'yyyy-MM-dd' -> ids of the habits enabled from that day on, until the next
  // entry. [_baseline] sorts before every real day and covers the time before
  // the first recorded change.
  Map<String, Set<String>> _required = {};
  List<AppLimit> _limits = [];
  List<LimitPreset> _presets = defaultLimitPresets;
  int _best = 0;
  // Keys whose saved value was damaged when loaded.
  final _damaged = <String>{};
  HabitAttempt? _attempt;

  VoidCallback? onAlarmsChanged;
  VoidCallback? onHabitsChanged;

  /// Completions or the evening-reminder setting changed (re-plan reminders).
  VoidCallback? onEveningInputsChanged;

  /// Limits changed (send them to Android).
  VoidCallback? onLimitsChanged;

  List<AlarmConfig> get alarms => List.unmodifiable(_alarms);
  List<Habit> get habits => List.unmodifiable(_habits);
  List<Habit> get enabledHabits => _habits.where((h) => h.enabled).toList();
  AppSettings get settings => _settings;
  HabitAttempt? get activeAttempt => _attempt;

  static Future<AppState> load() async {
    final s = AppState(await SharedPreferences.getInstance());
    s._read();
    return s;
  }

  /// Each section loads on its own: damaged data in one must not reset the
  /// others, least of all the alarms.
  void _read() {
    _load(_kBest, () => _best = _prefs.getInt(_kBest) ?? 0);
    _load(_kAlarms, () => _alarms = _readList(_kAlarms, AlarmConfig.fromJson) ?? []);
    _load(_kLimits, () => _limits = _readList(_kLimits, AppLimit.fromJson) ?? []);
    _load(_kPresets, () {
      final saved = _readList(_kPresets, LimitPreset.fromJson);
      if (saved != null && saved.isNotEmpty) _presets = saved;
    });
    _habits = List.of(Habit.recommended);
    _load(_kHabits, () {
      final saved = _readList(_kHabits, Habit.fromJson);
      if (saved != null) _habits = saved;
    });
    _load(_kSettings, () {
      final raw = _prefs.getString(_kSettings);
      if (raw != null) {
        _settings = AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    });
    _load(_kAttempt, () {
      final raw = _prefs.getString(_kAttempt);
      if (raw == null) return;
      final a = HabitAttempt.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      // Screen pinning ends with the process, so a saved phone-down attempt
      // was abandoned; restoring it would let it tick after its end time.
      if (a.kind == HabitKind.phoneDown) {
        _prefs.remove(_kAttempt);
      } else {
        _attempt = a;
      }
    });
    _load(_kDone, () => _done = _readDays(_kDone));
    _load(_kRequired, () => _required = _readDays(_kRequired));
    // First run, or an update from a version that didn't record this.
    if (_required.isEmpty) _recordRequired(_baseline);
  }

  void _load(String key, void Function() read) {
    try {
      read();
    } catch (e) {
      debugPrint('AppState: "$key" is damaged, using defaults ($e)');
      _backUp(key);
    }
  }

  /// Keeps the damaged value, since the next save overwrites the original.
  void _backUp(String key) {
    _damaged.add(key);
    _prefs.setString('$key.corrupt', '${_prefs.get(key)}');
  }

  /// Null when nothing is saved. Skips damaged entries and keeps the rest.
  List<T>? _readList<T>(String key, T Function(Map<String, dynamic>) fromJson) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    final items = <T>[];
    var damaged = 0;
    for (final e in jsonDecode(raw) as List) {
      try {
        items.add(fromJson(e as Map<String, dynamic>));
      } catch (err) {
        damaged++;
        debugPrint('AppState: skipped a damaged entry in "$key" ($err)');
      }
    }
    if (damaged > 0) {
      _backUp(key);
      if (items.isEmpty) return null;
    }
    return items;
  }

  Map<String, Set<String>> _readDays(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>)
        .map((k, v) => MapEntry(k, (v as List).cast<String>().toSet()));
  }

  void _saveDays(String key, Map<String, Set<String>> days) => _prefs.setString(
      key, jsonEncode(days.map((k, v) => MapEntry(k, v.toList()))));

  // ---- alarms ----

  int newAlarmId() {
    var id = DateTime.now().millisecondsSinceEpoch % 1000000000 + 1;
    while (_alarms.any((a) => a.id == id)) {
      id++;
    }
    return id;
  }

  AlarmConfig? alarmById(int id) {
    for (final a in _alarms) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Insert or replace (matched by id).
  void upsertAlarm(AlarmConfig alarm) {
    final i = _alarms.indexWhere((a) => a.id == alarm.id);
    if (i < 0) {
      _alarms.add(alarm);
    } else {
      _alarms[i] = alarm;
    }
    _alarms.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    _saveAlarms();
  }

  void deleteAlarm(int id) {
    _alarms.removeWhere((a) => a.id == id);
    _saveAlarms();
  }

  void _saveAlarms() {
    _prefs.setString(_kAlarms, jsonEncode(_alarms.map((a) => a.toJson()).toList()));
    notifyListeners();
    onAlarmsChanged?.call();
  }

  /// Pushups required for the given alarm (falls back to the global target).
  int pushupTargetFor(int alarmId) =>
      alarmById(alarmId)?.pushupsOverride ?? _settings.pushupTarget;

  // ---- limits ----

  List<AppLimit> get limits => List.unmodifiable(_limits);
  List<LimitPreset> get limitPresets => List.unmodifiable(_presets);
  bool get limitsDamaged => _damaged.contains(_kLimits);

  /// What Android should apply. Null after a damaged load, so a list that
  /// failed to read never replaces Android's good copy.
  String? get limitsJson => limitsDamaged
      ? null
      : jsonEncode(_limits.map((l) => l.toJson()).toList());

  /// Every change to an existing limit; a null [next] deletes it. An easier
  /// change to a Firm or Locked limit waits: returns when it will apply, or
  /// null when it already did. [unlocked] = the pushups were done.
  DateTime? changeLimit(String id, AppLimit? next,
      {bool unlocked = false, DateTime? now}) {
    final old = _limits.where((l) => l.id == id).firstOrNull;
    if (old == null || old.sameAs(next)) return null;
    final waits = !unlocked &&
        old.strictness != Strictness.flexible &&
        (next == null || next.isEasierThan(old));
    if (!waits) {
      // Whatever was waiting was made from the old rules, so it is dropped.
      next == null ? deleteLimit(id) : upsertLimit(next.withPending(null));
      return null;
    }
    final p = old.pending;
    if (p != null && (next == null ? p.limit == null : next.sameAs(p.limit))) {
      return p.from; // asking again doesn't restart the wait
    }
    final t = now ?? DateTime.now();
    final from = old.strictness == Strictness.locked
        ? DateTime(t.year, t.month, t.day + lockedWaitDays, t.hour, t.minute)
        : DateTime(t.year, t.month, t.day + 1);
    upsertLimit(old.withPending(PendingChange(next?.withPending(null), from)));
    return from;
  }

  void cancelPendingLimit(String id) {
    final l = _limits.where((l) => l.id == id).firstOrNull;
    if (l?.pending != null) upsertLimit(l!.withPending(null));
  }

  /// Makes the waiting changes whose time has come.
  void applyDueLimits([DateTime? now]) {
    final t = now ?? DateTime.now();
    bool due(AppLimit l) => l.pending != null && !t.isBefore(l.pending!.from);
    if (!_limits.any(due)) return;
    _limits = [
      for (final l in _limits)
        if (!due(l)) l else ?l.pending!.limit,
    ];
    _saveLimits();
  }

  /// Insert or replace (matched by id), at once: for new limits and Undo.
  void upsertLimit(AppLimit limit) {
    final i = _limits.indexWhere((l) => l.id == limit.id);
    if (i < 0) {
      _limits.add(limit);
    } else {
      _limits[i] = limit;
    }
    _saveLimits();
  }

  void deleteLimit(String id) {
    _limits.removeWhere((l) => l.id == id);
    _saveLimits();
  }

  /// Undo for [deleteLimit].
  void restoreLimit(AppLimit limit, int index) {
    if (_limits.any((l) => l.id == limit.id)) return;
    _limits.insert(index.clamp(0, _limits.length), limit);
    _saveLimits();
  }

  void _saveLimits() {
    // The user changed the list, so it is now the one that counts.
    _damaged.remove(_kLimits);
    _prefs.setString(_kLimits, jsonEncode(_limits.map((l) => l.toJson()).toList()));
    notifyListeners();
    onLimitsChanged?.call();
  }

  // ---- habits ----

  void upsertHabit(Habit habit) {
    final i = _habits.indexWhere((h) => h.id == habit.id);
    if (i < 0) {
      _habits.add(habit);
    } else {
      _habits[i] = habit;
    }
    _saveHabits();
  }

  void deleteHabit(String id) {
    _habits.removeWhere((h) => h.id == id);
    _saveHabits();
  }

  /// Undo for [deleteHabit].
  void restoreHabit(Habit habit, int index) {
    if (_habits.any((h) => h.id == habit.id)) return;
    _habits.insert(index.clamp(0, _habits.length), habit);
    _saveHabits();
  }

  void reorderHabits(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex--;
    _habits.insert(newIndex, _habits.removeAt(oldIndex));
    _saveHabits();
  }

  /// From [fromDay] on, the streak needs the habits that are enabled now.
  void _recordRequired(String fromDay) {
    _required[fromDay] = {for (final h in enabledHabits) h.id};
    _saveDays(_kRequired, _required);
  }

  Set<String> _requiredOn(DateTime day) {
    final key = dayKey(day);
    final starts = _required.keys.toList()..sort();
    final start = starts.lastWhere((k) => k.compareTo(key) <= 0,
        orElse: () => starts.first);
    return _required[start]!;
  }

  /// Ids of the habits that counted on [day], deleted ones included.
  Set<String> requiredIds(DateTime day) => Set.unmodifiable(_requiredOn(day));

  /// The first day with anything recorded; earlier days are unknown, not empty.
  DateTime? get firstRecordedDay {
    final keys = [
      for (final k in [..._done.keys, ..._required.keys])
        if (k != _baseline) k,
    ]..sort();
    return keys.isEmpty ? null : DateTime.tryParse(keys.first);
  }

  void _saveHabits() {
    _recordRequired(dayKey(clock()));
    _prefs.setString(_kHabits, jsonEncode(_habits.map((h) => h.toJson()).toList()));
    notifyListeners();
    onHabitsChanged?.call();
    onEveningInputsChanged?.call();
  }

  // ---- interactive habit attempt ----

  /// Returns false (and changes nothing) if another attempt is running.
  bool startAttempt(HabitAttempt a) {
    if (_attempt != null) return false;
    _attempt = a;
    _prefs.setString(_kAttempt, jsonEncode(a.toJson()));
    notifyListeners();
    return true;
  }

  void endAttempt({required bool success}) {
    final a = _attempt;
    if (a == null) return;
    _attempt = null;
    _prefs.remove(_kAttempt);
    // One that ended before midnight belongs to that day.
    if (success) _setDone(a.habitId, true, a.endsAt ?? clock());
    notifyListeners();
  }

  /// Ticks a focus block that finished while the app was closed.
  void reconcileFocus(DateTime now) {
    final a = _attempt;
    final end = a?.endsAt;
    if (a == null || a.kind != HabitKind.focus || end == null) return;
    if (focusOutcome(endsAt: end, gaveUp: false, now: now) == FocusOutcome.done) {
      endAttempt(success: true);
    }
  }

  // ---- completions ----

  static String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool isDone(String habitId, [DateTime? day]) =>
      _done[dayKey(day ?? clock())]?.contains(habitId) ?? false;

  /// Only today can be ticked.
  void setDone(String habitId, bool done) => _setDone(habitId, done, clock());

  void _setDone(String habitId, bool done, DateTime day) {
    final set = _done.putIfAbsent(dayKey(day), () => <String>{});
    if (done ? !set.add(habitId) : !set.remove(habitId)) return;
    _saveDays(_kDone, _done);
    final current = streak;
    if (current > _best) {
      _best = current;
      _prefs.setInt(_kBest, _best);
    }
    notifyListeners();
    onEveningInputsChanged?.call();
  }

  /// Number of enabled habits done on [day] (default today).
  int doneCount([DateTime? day]) => enabledHabits.where((h) => isDone(h.id, day)).length;

  /// A day counts when every habit enabled on that day was completed, so
  /// changing the habit list never rewrites past days.
  bool isPerfectDay(DateTime day) {
    final ids = _requiredOn(day);
    return ids.isNotEmpty && ids.every((id) => isDone(id, day));
  }

  /// Consecutive perfect days ending today (today not yet perfect doesn't break it).
  int get streak {
    final now = clock();
    var day = DateTime(now.year, now.month, now.day);
    var n = 0;
    if (isPerfectDay(day)) n++;
    while (true) {
      day = DateTime(day.year, day.month, day.day - 1);
      if (!isPerfectDay(day)) return n;
      n++;
    }
  }

  /// Longest streak ever reached.
  int get bestStreak => _best > streak ? _best : streak;

  /// Whether each of the last [n] days (oldest first, today last) was perfect.
  List<bool> lastDaysPerfect(int n) {
    final now = clock();
    return [
      for (var i = n - 1; i >= 0; i--)
        isPerfectDay(DateTime(now.year, now.month, now.day - i)),
    ];
  }

  // ---- settings ----

  void updateSettings(AppSettings s) {
    _settings = s;
    _prefs.setString(_kSettings, jsonEncode(s.toJson()));
    notifyListeners();
    onEveningInputsChanged?.call();
    onAlarmsChanged?.call(); // volume / vibrate are baked into scheduled alarms
  }
}
