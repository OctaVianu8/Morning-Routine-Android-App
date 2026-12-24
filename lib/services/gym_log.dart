import 'dart:convert';
import 'dart:math';

import '../models/gym.dart';

// The gym's data and every rule about it: no widgets, no clock of its own.

const minExercises = 3, maxExercises = 12;

/// A part follows the user's own order after this many workouts with it.
const learnedAfter = 3;

/// An exercise left undone this often makes room for another one.
const skipsAllowed = 2;

enum Change { up, same, down }

/// How [now] compares to [before]: more weight, or as much with more reps, is up.
({Change change, String text}) compareEntries(GymEntry now, GymEntry before,
    {bool pounds = false}) {
  // As shown, so the difference is the one between the two numbers you see.
  final more = inUnit(now.weight ?? 0, pounds: pounds) -
      inUnit(before.weight ?? 0, pounds: pounds);
  final reps = now.reps - before.reps;
  String signed(num n, String text) => '${n > 0 ? '+' : '−'}$text';
  if (more != 0) {
    return (
      change: more > 0 ? Change.up : Change.down,
      text: signed(more, '${numberText(more.abs())} ${unitText(pounds: pounds)}')
    );
  }
  if (reps != 0) {
    return (
      change: reps > 0 ? Change.up : Change.down,
      text: signed(reps, '${reps.abs()} ${reps.abs() == 1 ? 'rep' : 'reps'}')
    );
  }
  return (change: Change.same, text: 'same');
}

const _poundsInKg = 2.2046226;

String unitText({required bool pounds}) => pounds ? 'lb' : 'kg';

/// A saved weight, always kg, as it is shown. Pounds go to the nearest 0.05,
/// which gives back what was typed although only two decimals of kg are saved.
double inUnit(double kg, {required bool pounds}) =>
    pounds ? (kg * _poundsInKg * 20).round() / 20 : kg;

/// What was typed, as the kg to save.
double toKg(double shown, {required bool pounds}) =>
    double.parse((pounds ? shown / _poundsInKg : shown).toStringAsFixed(2));

/// "60", "22.5"
String numberText(double n) => n
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'\.?0+$'), '');

/// "60 kg × 8", or "8 reps" without a weight.
String resultText(GymEntry e, {bool pounds = false}) => e.weight == null
    ? '${e.reps} ${e.reps == 1 ? 'rep' : 'reps'}'
    : '${numberText(inUnit(e.weight!, pounds: pounds))} ${unitText(pounds: pounds)} × ${e.reps}';

int daysBetween(String from, String to) {
  DateTime utc(String day) => DateTime.parse('${day}T00:00:00Z');
  return utc(to).difference(utc(from)).inDays;
}

class GymLog {
  GymLog();

  List<GymEntry> _entries = []; // oldest first
  List<Exercise> _custom = [];
  Set<String> _hidden = {};
  List<Workout> _workouts = []; // oldest first, one a day
  int _max = 7;
  int restSeconds = 90;

  /// Only how weights are shown and typed; they are saved in kg.
  bool pounds = false;

  // ---- saving ----

  String encode() => jsonEncode({
        'entries': [for (final e in _entries) e.toJson()],
        'custom': [for (final e in _custom) e.toJson()],
        'hidden': _hidden.toList(),
        'workouts': [for (final w in _workouts) w.toJson()],
        'max': _max,
        'rest': restSeconds,
        'pounds': pounds,
      });

  /// Throws when damaged.
  factory GymLog.decode(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    return GymLog()
      .._entries = [
        for (final e in j['entries'] as List) GymEntry.fromJson(e as List),
      ]
      .._custom = [
        for (final e in j['custom'] as List)
          Exercise.fromJson(e as Map<String, dynamic>),
      ]
      .._hidden = {...(j['hidden'] as List).cast<String>()}
      .._workouts = [
        for (final w in j['workouts'] as List)
          Workout.fromJson(w as Map<String, dynamic>),
      ]
      .._max = j['max'] as int
      ..restSeconds = j['rest'] as int
      ..pounds = j['pounds'] as bool? ?? false;
  }

  // ---- exercises ----

  List<Exercise> get exercises => [...commonExercises, ..._custom];

  Exercise? exercise(String id) =>
      exercises.where((e) => e.id == id).firstOrNull;

  bool isHidden(String id) => _hidden.contains(id);

  void setHidden(String id, bool hidden) =>
      hidden ? _hidden.add(id) : _hidden.remove(id);

  Exercise addExercise(String name, MusclePart part, DateTime now) {
    final e = Exercise('custom_${now.microsecondsSinceEpoch}', name, part);
    _custom.add(e);
    return e;
  }

  /// Added by the user: only these can be renamed or deleted.
  bool isOwn(String id) => _custom.any((e) => e.id == id);

  void renameExercise(String id, String name) => _custom = [
        for (final e in _custom) e.id == id ? Exercise(id, name, e.part) : e,
      ];

  /// Deletes one of the user's own with its results; the answer is for
  /// [restoreExercise]. Workouts keep its id, which nothing shows any more.
  (Exercise, List<GymEntry>) deleteExercise(String id) {
    final gone = (exercise(id)!, entriesOf(id));
    _custom.removeWhere((e) => e.id == id);
    _entries.removeWhere((e) => e.exerciseId == id);
    return gone;
  }

  void restoreExercise((Exercise, List<GymEntry>) gone) {
    _custom.add(gone.$1);
    gone.$2.forEach(put);
  }

  int get max => _max;
  set max(int n) => _max = n.clamp(minExercises, maxExercises);

  // ---- entries ----

  /// Oldest first.
  List<GymEntry> entriesOf(String id) =>
      [for (final e in _entries) if (e.exerciseId == id) e];

  GymEntry? entryOn(String id, String day) =>
      _entries.where((e) => e.exerciseId == id && e.day == day).firstOrNull;

  GymEntry? lastBefore(String id, String day) => _entries
      .where((e) => e.exerciseId == id && e.day.compareTo(day) < 0)
      .lastOrNull;

  bool trainedOn(String day) => _entries.any((e) => e.day == day);

  /// Ids with at least one entry.
  Set<String> get logged => {for (final e in _entries) e.exerciseId};

  /// Saves the best set of [id] on [day], in place of an earlier one.
  void log(String id, String day, double? weight, int reps, DateTime now) {
    put(GymEntry(
        exerciseId: id,
        day: day,
        weight: weight == 0 ? null : weight,
        reps: reps,
        at: entryOn(id, day)?.at ?? now.millisecondsSinceEpoch));
  }

  void put(GymEntry entry) {
    remove(entry);
    _entries
      ..add(entry)
      ..sort((a, b) {
        final byDay = a.day.compareTo(b.day);
        return byDay != 0 ? byDay : a.at.compareTo(b.at);
      });
  }

  void remove(GymEntry entry) => _entries.removeWhere(
      (e) => e.exerciseId == entry.exerciseId && e.day == entry.day);

  GymEntry? best(String id) {
    GymEntry? best;
    for (final e in entriesOf(id)) {
      if (best == null || compareEntries(e, best).change == Change.up) best = e;
    }
    return best;
  }

  /// Exercises whose last result since [monday] beats the last one before it.
  int upSince(String monday) => logged.where((id) {
        final last = entriesOf(id).last;
        final before = lastBefore(id, monday);
        return last.day.compareTo(monday) >= 0 &&
            before != null &&
            compareEntries(last, before).change == Change.up;
      }).length;

  // ---- suggestions ----

  /// The last day each part was trained.
  Map<MusclePart, String> get _lastByPart {
    final byId = {for (final e in exercises) e.id: e};
    return {
      for (final e in _entries)
        if (byId[e.exerciseId] case final x?) x.part: e.day,
    };
  }

  /// The last day any part of [muscle] was trained.
  String? lastTrained(Muscle muscle) => _lastByPart.entries
      .where((e) => e.key.muscle == muscle)
      .map((e) => e.value)
      .fold(null, (a, b) => a == null || b.compareTo(a) > 0 ? b : a);

  /// Times [id] was suggested and left undone since it was last logged. A day
  /// without any entry was no workout, and [today] isn't over.
  int _skips(String id, String today) {
    final last = entriesOf(id).lastOrNull?.day ?? '';
    return _workouts
        .where((w) =>
            w.suggested.contains(id) &&
            w.day.compareTo(last) > 0 &&
            w.day != today &&
            trainedOn(w.day))
        .length;
  }

  /// The exercise logged last, unless it keeps being left undone; null when
  /// every one is turned off.
  Exercise? suggestFor(MusclePart part, String today) {
    final all = [
      for (final e in exercises)
        if (e.part == part && !isHidden(e.id)) e,
    ];
    if (all.isEmpty) return null;
    final passes = {
      for (final e in all) e.id: _skips(e.id, today) ~/ skipsAllowed,
    };
    final lastAt = {for (final e in all) e.id: entriesOf(e.id).lastOrNull?.at ?? 0};
    return all.reduce((a, b) {
      final byPasses = passes[a.id]!.compareTo(passes[b.id]!);
      if (byPasses != 0) return byPasses < 0 ? a : b;
      return lastAt[b.id]! > lastAt[a.id]! ? b : a;
    });
  }

  /// The parts that get a place: one for each muscle first, then the ones not
  /// trained for longest.
  List<MusclePart> pickParts(List<MusclePart> wanted, String today) {
    final parts = [
      for (final p in wanted)
        if (suggestFor(p, today) != null) p,
    ];
    if (parts.length <= _max) return parts;
    final last = _lastByPart;
    // Never trained comes first; equal ones stay in the usual order.
    int older(MusclePart a, MusclePart b) {
      final byDay = (last[a] ?? '').compareTo(last[b] ?? '');
      return byDay != 0 ? byDay : a.index.compareTo(b.index);
    }

    final byAge = [...parts]..sort(older);
    final muscles = {for (final p in byAge) p.muscle}.toList()
      ..sort((a, b) {
        final byDay = (lastTrained(a) ?? '').compareTo(lastTrained(b) ?? '');
        return byDay != 0 ? byDay : a.index.compareTo(b.index);
      });
    final first = [
      for (final m in muscles) byAge.firstWhere((p) => p.muscle == m),
    ];
    return [...first, ...byAge.where((p) => !first.contains(p))]
        .take(_max)
        .toList();
  }

  /// Heavy to light, but a part the user has done in [learnedAfter] workouts
  /// goes where they usually do it.
  List<MusclePart> order(List<MusclePart> parts) {
    final usual = _usualPlaces();
    final standard = [...parts]..sort((a, b) => a.index.compareTo(b.index));
    final place = {
      for (final (i, p) in standard.indexed)
        p: usual[p] ?? i / (standard.length < 2 ? 1 : standard.length - 1),
    };
    return [...standard]..sort((a, b) {
        final byPlace = place[a]!.compareTo(place[b]!);
        if (byPlace != 0) return byPlace;
        // At the same place, the one the user showed us wins.
        final byShown =
            (usual.containsKey(a) ? 0 : 1) - (usual.containsKey(b) ? 0 : 1);
        return byShown != 0 ? byShown : a.index.compareTo(b.index);
      });
  }

  /// Where in a workout each learned part comes, from 0 (first) to 1 (last).
  Map<MusclePart, double> _usualPlaces() {
    final byId = {for (final e in exercises) e.id: e};
    final days = <String, List<MusclePart>>{};
    for (final e in _entries) {
      final part = byId[e.exerciseId]?.part;
      final day = days[e.day] ??= [];
      if (part != null && !day.contains(part)) day.add(part);
    }
    final places = <MusclePart, List<double>>{};
    for (final day in days.values) {
      if (day.length < 2) continue; // no order in a single exercise
      for (final (i, p) in day.indexed) {
        (places[p] ??= []).add(i / (day.length - 1));
      }
    }
    return {
      for (final MapEntry(key: p, value: all) in places.entries)
        // The last few only, so a new habit shows soon.
        if (all.length >= learnedAfter)
          p: all.sublist(all.length < 5 ? 0 : all.length - 5).reduce((a, b) => a + b) /
              min(all.length, 5),
    };
  }

  // ---- workouts ----

  Workout? workoutOn(String day) =>
      _workouts.where((w) => w.day == day).firstOrNull;

  /// What the list shows: the suggestions, then whatever else was done that day.
  List<Exercise> itemsOn(String day) => [
        for (final id in {
          ...?workoutOn(day)?.items,
          for (final e in _entries) if (e.day == day) e.exerciseId,
        })
          ?exercise(id),
      ];

  void startWorkout(GymChoice choice, String day) {
    final items = [
      for (final p in order(pickParts(choice.parts, day))) suggestFor(p, day)!.id,
    ];
    final own = !gymChoices.any((c) => c.name == choice.name);
    _workouts
      ..removeWhere((w) => w.day == day)
      ..add(Workout(
          day: day,
          name: own ? null : choice.name,
          muscles: choice.muscles,
          items: items,
          suggested: {...items}))
      ..sort((a, b) => a.day.compareTo(b.day));
    // Suggestions and the order of the choices need no more than these.
    if (_workouts.length > 60) _workouts.removeRange(0, _workouts.length - 60);
  }

  void addToWorkout(String id, String day) {
    final items = workoutOn(day)?.items;
    if (items != null && !items.contains(id)) items.add(id);
  }

  void swap(String from, String to, String day) {
    final items = workoutOn(day)?.items;
    final i = items?.indexOf(from) ?? -1;
    if (i < 0) return;
    items!.remove(to);
    items[items.indexOf(from)] = to;
  }

  /// Other exercises for the same part, for swapping.
  List<Exercise> othersFor(String id) {
    final part = exercise(id)?.part;
    return [
      for (final e in exercises)
        if (e.part == part && e.id != id && !isHidden(e.id)) e,
    ];
  }

  /// The ready-made choices and the user's own combinations, the most used first.
  List<GymChoice> get choices {
    final used = <String, int>{};
    final own = <String, GymChoice>{};
    for (final w in _workouts) {
      final choice = w.name == null ? choiceOf(w.muscles) : null;
      final name = w.name ?? choice!.name;
      used[name] = (used[name] ?? 0) + 1;
      if (choice != null) own[name] = choice;
    }
    final all = [
      ...gymChoices,
      for (final c in own.values)
        // Once is a try; twice is a habit.
        if (used[c.name]! >= 2 && !gymChoices.any((g) => g.name == c.name)) c,
    ];
    final at = {for (final (i, c) in all.indexed) c.name: i};
    return all
      ..sort((a, b) {
        final byUse = (used[b.name] ?? 0).compareTo(used[a.name] ?? 0);
        return byUse != 0 ? byUse : at[a.name]!.compareTo(at[b.name]!);
      });
  }
}

/// [muscles] with a name: the ready-made one, or "Back + triceps".
GymChoice choiceOf(Set<Muscle> muscles) {
  for (final c in gymChoices) {
    if (c.extra.isEmpty &&
        c.muscles.length == muscles.length &&
        c.muscles.containsAll(muscles)) {
      return c;
    }
  }
  final labels = [
    for (final m in Muscle.values) if (muscles.contains(m)) m.label,
  ];
  return GymChoice(
      [
        for (final (i, l) in labels.indexed) i == 0 ? l : l.toLowerCase(),
      ].join(' + '),
      muscles);
}
