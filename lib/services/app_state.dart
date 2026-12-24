import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/alarm_config.dart';
import '../models/app_pairs.dart';
import '../models/app_settings.dart';
import '../models/day_break.dart';
import '../models/habit.dart';
import '../models/limit.dart';
import 'gym_log.dart';
import 'habit_logic.dart';
import 'streaks.dart';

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
  static const _kWeekly = 'weeklyGoals';
  static const _kDonts = 'dontRuns';
  static const _kFreezesFrom = 'freezesFrom';
  static const _kHabitsVersion = 'habitsVersion';
  static const _kRestoring = 'restoring';
  static const _kWelcome = 'welcome';
  static const _kGym = 'gym';
  static const _kBreaks = 'breaks';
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
  // The same for habits with a weekly goal, as 'id*goal'.
  Map<String, Set<String>> _weekly = {};
  // 'yyyy-MM-dd' -> "don't" habit -> when its time ends (ms), 0 once broken.
  Map<String, Map<String, int>> _dontRuns = {};
  GymLog _gym = GymLog();
  // Oldest first; past ones stay, because the streaks are counted again.
  List<DayBreak> _breaks = [];
  String _freezesFrom = _baseline;
  // The streak goes through the whole history, so it is kept until that changes.
  (String, Streak)? _streak;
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

  /// The ones the day streak needs.
  List<Habit> get dailyHabits =>
      _habits.where((h) => h.enabled && h.isDaily).toList();
  AppSettings get settings => _settings;
  HabitAttempt? get activeAttempt => _attempt;

  static Future<AppState> load() async {
    final s = AppState(await SharedPreferences.getInstance());
    await s._finishRestore();
    if (!s.hasOwnData &&
        !const [_kRequired, _kFreezesFrom, _kWelcome].any(s._prefs.containsKey)) {
      await s._prefs.setBool(_kWelcome, true);
    }
    s._read();
    return s;
  }

  /// A new install whose welcome isn't over yet. Phones that had the app before
  /// the welcome existed never saved this.
  bool get welcoming => _prefs.getBool(_kWelcome) ?? false;

  void finishWelcome() {
    _prefs.setBool(_kWelcome, false);
    notifyListeners();
  }

  // ---- backup ----

  /// Everything a backup holds from here, with a check of each saved value.
  static final Map<String, void Function(Object)> _backupKeys = {
    _kAlarms: (v) => _checkList(v, AlarmConfig.fromJson),
    _kHabits: (v) => _checkList(v, Habit.fromJson),
    _kLimits: (v) => _checkList(v, AppLimit.fromJson),
    _kPresets: (v) => _checkList(v, LimitPreset.fromJson),
    _kSettings: (v) =>
        AppSettings.fromJson(jsonDecode(v as String) as Map<String, dynamic>),
    _kDone: _parseDays,
    _kRequired: _parseDays,
    _kWeekly: _parseDays,
    _kDonts: _parseDonts,
    _kFreezesFrom: (v) => DateTime.parse(v as String),
    _kBest: (v) => v as int,
    _kHabitsVersion: (v) => v as int,
    _kGym: (v) => GymLog.decode(v as String),
    _kBreaks: (v) => _checkList(v, DayBreak.fromJson),
  };

  static void _checkList(
      Object v, Object Function(Map<String, dynamic>) fromJson) {
    for (final e in jsonDecode(v as String) as List) {
      fromJson(e as Map<String, dynamic>);
    }
  }

  /// The saved values as they are. What was never saved, or is damaged, is left
  /// out.
  Map<String, Object> get backupValues {
    final out = <String, Object>{};
    for (final MapEntry(key: k, value: check) in _backupKeys.entries) {
      final v = _prefs.get(k);
      if (v == null) continue;
      try {
        check(v);
        out[k] = v;
      } catch (e) {
        debugPrint('AppState: "$k" is not backed up ($e)');
      }
    }
    // Never changed, so never saved; another version may start with others.
    if (!_prefs.containsKey(_kHabits)) out[_kHabits] = _habitsJson;
    return out;
  }

  /// Something in [backupValues] couldn't be read, so it must not replace a
  /// good backup.
  bool get damaged => _damaged.any(_backupKeys.containsKey);

  /// Whether the user set anything up here; a new install has nothing.
  bool get hasOwnData => const [_kAlarms, _kHabits, _kLimits, _kSettings, _kDone, _kDonts, _kGym]
      .any(_prefs.containsKey);

  /// Throws when any of [values] can't be used.
  static void checkBackup(Map<String, Object?> values) {
    for (final e in values.entries) {
      final check = _backupKeys[e.key];
      if (check == null) throw FormatException('unknown value ${e.key}');
      check(e.value!);
    }
    // Always saved, so without them this isn't a whole backup.
    for (final k in const [_kRequired, _kFreezesFrom]) {
      if (!values.containsKey(k)) throw FormatException('$k is missing');
    }
  }

  /// Replaces everything here with [values], saved at [savedAt]. Throws, and
  /// changes nothing, when they can't be used. Firm and Locked limits stay.
  Future<void> restore(Map<String, Object?> values, DateTime savedAt) async {
    checkBackup(values);
    final strict = [
      for (final l in _limits)
        if (l.strictness != Strictness.flexible) l,
    ];
    final saved = [
      for (final j in jsonDecode(values[_kLimits] as String? ?? '[]') as List)
        AppLimit.fromJson(j as Map<String, dynamic>),
    ];
    final now = clock();
    final alarms = [
      for (final j in jsonDecode(values[_kAlarms] as String? ?? '[]') as List)
        AlarmConfig.fromJson(j as Map<String, dynamic>),
    ];
    final next = {
      ...values,
      _kLimits: jsonEncode([
        ...strict,
        for (final l in saved)
          if (!strict.any((s) => s.id == l.id)) l,
      ]),
      _kAlarms: jsonEncode([
        for (final a in alarms)
          a.copyWith(
            // A one-time alarm whose time passed since then is over.
            enabled: a.enabled &&
                (a.repeats || a.nextOccurrence(savedAt).isAfter(now)),
            // Sound files aren't in the backup.
            clearCustomSound:
                a.hasCustomSound && !File(a.customSoundPath!).existsSync(),
          ),
      ]),
    };
    // First in one piece, so a crash can't leave half of it.
    await _prefs.setString(_kRestoring, jsonEncode(next));
    await _finishRestore();
    _read();
    notifyListeners();
    onHabitsChanged?.call();
    onLimitsChanged?.call();
    onEveningInputsChanged?.call();
    onAlarmsChanged?.call();
  }

  Future<void> _finishRestore() async {
    final raw = _prefs.getString(_kRestoring);
    if (raw == null) return;
    try {
      final values = jsonDecode(raw) as Map<String, dynamic>;
      for (final k in _backupKeys.keys) {
        await switch (values[k]) {
          final String v => _prefs.setString(k, v),
          final int v => _prefs.setInt(k, v),
          _ => _prefs.remove(k),
        };
      }
    } catch (e) {
      debugPrint('AppState: restore failed ($e)');
    }
    await _prefs.remove(_kRestoring);
  }

  /// Each section loads on its own: damaged data in one must not reset the
  /// others, least of all the alarms.
  void _read() {
    _damaged.clear();
    _streak = null;
    _attempt = null;
    _settings = const AppSettings();
    _presets = defaultLimitPresets;
    _done = {};
    _required = {};
    _weekly = {};
    _dontRuns = {};
    _gym = GymLog();
    _breaks = [];
    _load(_kBreaks, () => _breaks = _readList(_kBreaks, DayBreak.fromJson) ?? []);
    _load(_kBest, () => _best = _prefs.getInt(_kBest) ?? 0);
    _load(_kAlarms, () => _alarms = _readList(_kAlarms, AlarmConfig.fromJson) ?? []);
    _load(_kLimits, () => _limits = _readList(_kLimits, AppLimit.fromJson) ?? []);
    _load(_kPresets, () {
      final saved = _readList(_kPresets, LimitPreset.fromJson);
      if (saved != null && saved.isNotEmpty) _presets = saved;
    });
    _habits = [
      for (final h in Habit.recommended)
        _prefs.containsKey(_kWelcome)
            ? h.copyWith(enabled: Habit.starters.contains(h.id))
            : h,
    ];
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
    _load(_kWeekly, () => _weekly = _readDays(_kWeekly));
    _load(_kDonts, () {
      final raw = _prefs.getString(_kDonts);
      if (raw != null) _dontRuns = _parseDonts(raw);
    });
    _load(_kGym, () {
      final raw = _prefs.getString(_kGym);
      if (raw != null) _gym = GymLog.decode(raw);
    });
    // First run, or an update from a version that didn't record this.
    if (_required.isEmpty) _recordRequired(_baseline);
    final today = dayKey(clock());
    _freezesFrom = _prefs.getString(_kFreezesFrom) ?? today;
    if (!_prefs.containsKey(_kFreezesFrom)) {
      _prefs.setString(_kFreezesFrom, today);
    }
    _upgradeHabits();
  }

  /// 1.7 turned two ready-made habits into kinds of their own; 2.0 added Gym,
  /// which kept the dumbbell that pushups had.
  void _upgradeHabits() {
    final version = _prefs.getInt(_kHabitsVersion) ?? 1;
    if (version >= 4) return;
    _prefs.setInt(_kHabitsVersion, 4);
    if (!_prefs.containsKey(_kHabits) || _damaged.contains(_kHabits)) return;
    _habits = [
      for (final h in _habits)
        if (h.id == Habit.pushupsId && h.icon == 'fitness')
          h.copyWith(icon: 'pushups')
        else if (version >= 2)
          h
        else if (h.id == 'nophone' &&
            (h.kind == HabitKind.check || h.kind == HabitKind.focus))
          h.copyWith(
              kind: HabitKind.dont,
              target: h.target ?? 30,
              blockedPackages:
                  h.blockedPackages.isEmpty ? socialPackages : null,
              blockedSites: h.blockedPackages.isEmpty
                  ? socialSites
                  : missingSites(h.blockedPackages, const []))
        else if (h.id == 'outside' &&
            (h.kind == HabitKind.check || h.kind == HabitKind.phoneDown))
          h.copyWith(kind: HabitKind.timer, target: h.target ?? 5)
        else
          h,
      if (version < 3 && !_habits.any((h) => h.id == Habit.gymId)) Habit.gym,
    ];
    _prefs.setString(_kHabits, jsonEncode(_habits.map((h) => h.toJson()).toList()));
    _recordRequired(dayKey(clock()));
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
    return raw == null ? {} : _parseDays(raw);
  }

  static Map<String, Set<String>> _parseDays(Object raw) =>
      (jsonDecode(raw as String) as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, (v as List).cast<String>().toSet()));

  static Map<String, Map<String, int>> _parseDonts(Object raw) =>
      (jsonDecode(raw as String) as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, Map<String, int>.from(v as Map)));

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

  /// Leaves out the next ring of [a]. One that doesn't repeat is turned off.
  void skipNext(AlarmConfig a) => upsertAlarm(a.repeats
      ? a.copyWith(quietUntil: a.nextOccurrence(clock()))
      : a.copyWith(enabled: false));

  void undoSkip(AlarmConfig a) =>
      upsertAlarm(a.copyWith(clearQuiet: true));

  void _saveAlarms() {
    _prefs.setString(_kAlarms, jsonEncode(_alarms.map((a) => a.toJson()).toList()));
    notifyListeners();
    onAlarmsChanged?.call();
  }

  /// Pushups required for the given alarm (falls back to the global target).
  int pushupTargetFor(int alarmId) =>
      alarmById(alarmId)?.pushupsOverride ?? _settings.pushupTarget;

  // ---- breaks ----

  bool onBreak(DateTime day) => _breaks.any((b) => b.covers(day));

  DayBreak? get currentBreak =>
      _breaks.where((b) => b.covers(clock())).firstOrNull;

  /// The first day a new break can start on: today, or some days after the
  /// last one.
  DateTime get breakAllowedFrom {
    final today = dayOf(clock());
    final next = _breaks.lastOrNull?.nextFrom;
    return next != null && next.isAfter(today) ? next : today;
  }

  /// Starts a break today, or changes the one that is going on.
  void setBreak(DateTime lastDay, {required bool ring}) {
    final now = clock();
    final old = currentBreak;
    if (old == null && breakAllowedFrom.isAfter(now)) return;
    final from = old?.from ?? now;
    final latest = DayBreak(from, from, ring: ring).latestEnd;
    final to = lastDay.isAfter(latest) ? latest : lastDay;
    if (dayOf(to).isBefore(dayOf(now))) return;
    final next = DayBreak(from, to, ring: ring);
    _breaks = [
      for (final b in _breaks)
        if (b != old) b,
      next,
    ];
    _saveBreaks(old, next);
  }

  /// Today is a normal day again. The days before stay covered.
  void endBreak() {
    final old = currentBreak;
    if (old == null) return;
    final yesterday = dayOf(clock(), -1);
    _breaks = [
      for (final b in _breaks)
        if (b != old)
          b
        else if (!yesterday.isBefore(old.from))
          DayBreak(old.from, yesterday, ring: old.ring),
    ];
    _saveBreaks(old, null);
  }

  void _saveBreaks(DayBreak? old, DayBreak? next) {
    final before = old?.quietUntil, after = next?.quietUntil;
    _alarms = [
      for (final a in _alarms)
        if (!a.repeats)
          a
        else if (after != null &&
            (a.quietUntil == before || !(a.quietUntil?.isAfter(after) ?? false)))
          a.copyWith(quietUntil: after)
        else if (before != null && a.quietUntil == before)
          a.copyWith(clearQuiet: true)
        else
          a,
    ];
    _streak = null;
    _prefs.setString(
        _kBreaks, jsonEncode([for (final b in _breaks) b.toJson()]));
    _saveAlarms();
    onHabitsChanged?.call();
    onEveningInputsChanged?.call();
  }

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

  /// Moves one of the user's own habits; the built-in ones stay on top.
  void reorderHabits(int from, int to) {
    final own = _habits.where((h) => !h.isBuiltIn).toList();
    own.insert(to, own.removeAt(from));
    _habits = [..._habits.where((h) => h.isBuiltIn), ...own];
    _saveHabits();
  }

  /// From [fromDay] on, the streak needs the habits that are enabled now.
  void _recordRequired(String fromDay) {
    _streak = null;
    _required[fromDay] = {for (final h in dailyHabits) h.id};
    _saveDays(_kRequired, _required);
    _weekly[fromDay] = {
      for (final h in enabledHabits)
        if (!h.isDont && h.perWeek != null) '${h.id}*${h.perWeek}',
    };
    _saveDays(_kWeekly, _weekly);
  }

  /// The entry of [days] that holds on [day]: the last one not after it.
  static Set<String>? _entryOn(Map<String, Set<String>> days, DateTime day) {
    final key = dayKey(day);
    String? start;
    for (final k in days.keys) {
      if (k.compareTo(key) <= 0 && (start == null || k.compareTo(start) > 0)) {
        start = k;
      }
    }
    return days[start];
  }

  Set<String> _requiredOn(DateTime day) =>
      _entryOn(_required, day) ?? (_required.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key)))
          .first
          .value;

  /// Ids of the habits that counted on [day], deleted ones included.
  Set<String> requiredIds(DateTime day) => Set.unmodifiable(_requiredOn(day));

  /// The first day with anything recorded; earlier days are unknown, not empty.
  DateTime? get firstRecordedDay {
    final keys = [
      for (final k in [..._done.keys, ..._required.keys, ..._dontRuns.keys])
        if (k != _baseline) k,
    ]..sort();
    return keys.isEmpty ? null : DateTime.tryParse(keys.first);
  }

  /// Turns on exactly these.
  void setEnabledHabits(Set<String> ids) {
    _habits = [
      for (final h in _habits) h.copyWith(enabled: ids.contains(h.id)),
    ];
    _saveHabits();
  }

  String get _habitsJson =>
      jsonEncode(_habits.map((h) => h.toJson()).toList());

  void _saveHabits() {
    _recordRequired(dayKey(clock()));
    _prefs.setString(_kHabits, _habitsJson);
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

  /// Ticks a focus block or timer that finished while the app was closed.
  void reconcileAttempt(DateTime now) {
    final a = _attempt;
    final end = a?.endsAt;
    if (a == null || end == null) return;
    if (a.kind != HabitKind.focus && a.kind != HabitKind.timer) return;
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
    _streak = null;
    _saveDays(_kDone, _done);
    final current = streak;
    if (current > _best) {
      _best = current;
      _prefs.setInt(_kBest, _best);
    }
    notifyListeners();
    onEveningInputsChanged?.call();
  }

  /// Number of daily habits done on [day] (default today).
  int doneCount([DateTime? day]) => dailyHabits.where((h) => isDone(h.id, day)).length;

  /// A day counts when every daily habit enabled on that day was completed, so
  /// changing the habit list never rewrites past days.
  bool isPerfectDay(DateTime day) {
    final ids = _requiredOn(day);
    return ids.isNotEmpty && ids.every((id) => isDone(id, day));
  }

  Streak get _currentStreak {
    final now = clock();
    final key = dayKey(now);
    final known = _streak;
    if (known != null && known.$1 == key) return known.$2;
    final s = _count(now);
    _streak = (key, s);
    return s;
  }

  Streak _count(DateTime today) => countStreak(
      first: firstRecordedDay ?? today,
      today: today,
      freezesFrom: _freezesFrom,
      dayKey: dayKey,
      isFull: isPerfectDay,
      onBreak: onBreak);

  /// What [streak] will be on [day] if nothing is ticked until then.
  int streakOn(DateTime day) => _count(day).streak;

  /// Full days in a row ending today, over days a freeze covered (today not yet
  /// full doesn't break it).
  int get streak => _currentStreak.streak;

  int get freezes => _currentStreak.freezes;

  /// Full days still to go for the next freeze.
  int get daysToFreeze => _currentStreak.toNext;

  bool isFrozen(DateTime day) => _currentStreak.frozen.contains(dayKey(day));

  /// Longest streak ever reached.
  int get bestStreak => _best > streak ? _best : streak;

  // ---- weekly goals ----

  static DateTime _monday(DateTime d) =>
      DateTime(d.year, d.month, d.day - (d.weekday - 1));

  int _doneInWeek(String id, DateTime monday) => [
        for (var i = 0; i < 7; i++)
          if (isDone(id, DateTime(monday.year, monday.month, monday.day + i))) i,
      ].length;

  /// Days this week, Monday to Sunday, on which [id] was done.
  int doneThisWeek(String id) => _doneInWeek(id, _monday(clock()));

  /// Weeks in a row that met their goal, each judged by the goal it ended with.
  /// This week counts once it does. A week with a break in it can't end them.
  int weeksInARow(String id) {
    bool met(DateTime monday) {
      final sunday = DateTime(monday.year, monday.month, monday.day + 6);
      final goal = _entryOn(_weekly, sunday)
          ?.where((e) => e.startsWith('$id*'))
          .firstOrNull;
      return goal != null &&
          _doneInWeek(id, monday) >= int.parse(goal.substring(id.length + 1));
    }

    var monday = _monday(clock());
    var n = met(monday) ? 1 : 0;
    while (true) {
      monday = DateTime(monday.year, monday.month, monday.day - 7);
      if (met(monday)) {
        n++;
      } else if (![for (var i = 0; i < 7; i++) dayOf(monday, i)].any(onBreak)) {
        return n;
      }
    }
  }

  // ---- gym ----

  /// Only for reading; change it through [changeGym].
  GymLog get gym => _gym;

  String get today => dayKey(clock());

  void changeGym(void Function(GymLog gym) change) {
    change(_gym);
    _prefs.setString(_kGym, _gym.encode());
    notifyListeners();
  }

  /// Saves the best set of [id] for the workout of [day], which is yesterday's
  /// once it goes past midnight. The first one ticks Gym on that day.
  void logExercise(String id, String day, double? weight, int reps) {
    final first = !_gym.trainedOn(day);
    changeGym((g) => g.log(id, day, weight, reps, clock()));
    if (first) _setDone(Habit.gymId, true, DateTime.parse(day));
  }

  /// "Gym 3 of 3 · 4 exercises up", for the week since Monday.
  String get gymWeekText {
    final up = _gym.upSince(dayKey(_monday(clock())));
    final goal = _habits.where((h) => h.id == Habit.gymId).firstOrNull?.perWeek;
    final done = doneThisWeek(Habit.gymId);
    return [
      goal == null ? 'Gym $done ${done == 1 ? 'time' : 'times'}' : 'Gym $done of $goal',
      if (up > 0) '$up ${up == 1 ? 'exercise' : 'exercises'} up',
    ].join(' · ');
  }

  // ---- "don't" habits ----

  /// The ones an alarm turned off now should start: once a day each, and none
  /// on a break.
  List<Habit> dontsToStart() {
    if (currentBreak != null) return const [];
    final runs = _dontRuns[dayKey(clock())] ?? const {};
    return [
      for (final h in enabledHabits)
        if (h.isDont && !runs.containsKey(h.id)) h,
    ];
  }

  static DateTime dontEnd(Habit h, DateTime from) =>
      from.add(Duration(minutes: h.target ?? defaultTarget(HabitKind.dont)));

  void recordDonts(List<Habit> started, DateTime at) {
    (_dontRuns[dayKey(at)] ??= {}).addAll({
      for (final h in started) h.id: dontEnd(h, at).millisecondsSinceEpoch,
    });
    _saveDonts();
  }

  /// The day whose run of [id] is still going, today or, past midnight, yesterday.
  String? _runningDay(String id) {
    final now = clock();
    for (final d in [now, DateTime(now.year, now.month, now.day - 1)]) {
      final end = _dontRuns[dayKey(d)]?[id];
      if (end != null && end > now.millisecondsSinceEpoch) return dayKey(d);
    }
    return null;
  }

  /// When the running time of [id] ends; null when it isn't running.
  DateTime? dontEndsAt(String id) {
    final day = _runningDay(id);
    return day == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(_dontRuns[day]![id]!);
  }

  void breakDont(String id) {
    final day = _runningDay(id);
    if (day == null) return;
    _dontRuns[day]![id] = 0;
    _saveDonts();
  }

  void _saveDonts() {
    _prefs.setString(_kDonts, jsonEncode(_dontRuns));
    notifyListeners();
  }

  /// A running time ended: what is on screen may read differently now.
  void timeUp() {
    reconcileAttempt(clock());
    notifyListeners();
  }

  DontStatus dontStatus(String id, [DateTime? on]) {
    final now = clock();
    final day = on ?? now;
    final end = _dontRuns[dayKey(day)]?[id];
    if (end == 0) return DontStatus.broken;
    if (end != null) {
      return end > now.millisecondsSinceEpoch
          ? DontStatus.running
          : DontStatus.kept;
    }
    // Before 1.7 it was ticked by hand, and required like any other habit.
    if (isDone(id, day)) return DontStatus.kept;
    return dayKey(day) != dayKey(now) && _requiredOn(day).contains(id)
        ? DontStatus.broken
        : DontStatus.none;
  }

  /// Days in a row on which every "don't" was kept. Days without an alarm are
  /// skipped, and so is one that is still running.
  int get dontStreak {
    final first = firstRecordedDay;
    if (first == null) return 0;
    final now = clock();
    final current = [for (final h in _habits) if (h.isDont) h.id];
    var n = 0;
    for (var d = DateTime(now.year, now.month, now.day);
        !d.isBefore(first);
        d = DateTime(d.year, d.month, d.day - 1)) {
      final all = {
        for (final id in {...current, ...?_dontRuns[dayKey(d)]?.keys})
          dontStatus(id, d),
      };
      if (all.contains(DontStatus.broken)) return n;
      if (all.contains(DontStatus.kept) && !all.contains(DontStatus.running)) n++;
    }
    return n;
  }

  // ---- history ----

  /// How [h] went on [day]. Only a day it was needed on can be missed.
  DayMark markOn(Habit h, DateTime day) {
    if (h.isDont) {
      return switch (dontStatus(h.id, day)) {
        _ when _isUnknown(day) => DayMark.none,
        DontStatus.kept => DayMark.done,
        DontStatus.broken => DayMark.missed,
        _ => DayMark.none,
      };
    }
    if (isDone(h.id, day)) return DayMark.done;
    if (_isUnknown(day) ||
        dayKey(day).compareTo(dayKey(clock())) >= 0 ||
        !_requiredOn(day).contains(h.id) ||
        onBreak(day)) {
      return DayMark.none;
    }
    return isFrozen(day) ? DayMark.frozen : DayMark.missed;
  }

  bool _isUnknown(DateTime day) {
    final first = firstRecordedDay;
    return first == null || day.isBefore(first);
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
