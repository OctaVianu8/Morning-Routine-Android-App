import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/gym.dart';
import '../services/app_state.dart';
import '../services/gym_log.dart';
import '../services/reminder_service.dart';
import '../widgets/gym_parts.dart';
import '../widgets/runner_parts.dart';
import 'exercise_screens.dart';

/// "What do you want to train today?"
class StartWorkoutScreen extends StatefulWidget {
  const StartWorkoutScreen({super.key});

  @override
  State<StartWorkoutScreen> createState() => _StartWorkoutScreenState();
}

class _StartWorkoutScreenState extends State<StartWorkoutScreen> {
  GymChoice? _choice;

  void _toggle(Muscle m) {
    final muscles = {...?_choice?.muscles};
    if (!muscles.remove(m)) muscles.add(m);
    setState(() => _choice = muscles.isEmpty ? null : choiceOf(muscles));
  }

  void _start() {
    final app = context.read<AppState>();
    app.changeGym((g) => g.startWorkout(_choice!, app.today));
    Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const WorkoutScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final gym = app.gym;
    final choice = _choice;
    final count =
        choice == null ? 0 : gym.pickParts(choice.parts, app.today).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Start workout')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(Space.gutter),
          child: FilledButton(
            onPressed: count == 0 ? null : _start,
            child: Text(choice == null
                ? 'Start'
                : count == 0
                    ? 'Every exercise is turned off'
                    : 'Start: $count ${count == 1 ? 'exercise' : 'exercises'}'),
          ),
        ),
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: Space.s16), children: [
        const SectionHeader('What do you want to train today?',
            padding: EdgeInsets.fromLTRB(
                Space.gutter, Space.s8, Space.gutter, Space.s8)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Wrap(spacing: Space.s8, runSpacing: Space.s4, children: [
            for (final c in gym.choices)
              ChoiceChip(
                label: Text(c.name),
                selected: c.name == choice?.name,
                onSelected: (_) => setState(() => _choice = c),
              ),
          ]),
        ),
        const SectionHeader('Or pick the muscles'),
        for (final m in Muscle.values)
          CheckboxListTile(
            dense: true,
            title: Text(m.label, style: Theme.of(context).textTheme.bodyLarge),
            subtitle: Text(switch (gym.lastTrained(m)) {
              null => 'Not trained yet',
              final day => 'Last trained ${agoText(day, app.today)}',
            }),
            value: choice?.muscles.contains(m) ?? false,
            onChanged: (_) => _toggle(m),
          ),
        const SizedBox(height: Space.s8),
        StepperRow(
          title: 'At most',
          subtitle: 'Exercises',
          value: gym.max,
          min: minExercises,
          max: maxExercises,
          onChanged: (n) => app.changeGym((g) => g.max = n),
        ),
      ]),
    );
  }
}

/// Today's list.
class WorkoutScreen extends StatefulWidget {
  const WorkoutScreen({super.key});

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen> {
  late final AppState _app = context.read<AppState>();

  /// The day it was opened, so a workout that goes past midnight stays one.
  late final String _day = _app.today;

  /// Just saved here, so its mark slides in.
  String? _saved;

  void _save(String id, double? weight, int reps) {
    _app.logExercise(id, _day, weight, reps);
    setState(() => _saved = id);
  }

  Future<void> _write(Exercise e) async {
    final r = await askResult(context, e,
        from: _app.gym.lastBefore(e.id, _day),
        entry: _app.gym.entryOn(e.id, _day));
    if (r == null || !mounted) return;
    if (r.delete) {
      removeEntry(context, _app.gym.entryOn(e.id, _day)!);
    } else {
      _save(e.id, r.weight, r.reps);
    }
  }

  void _tick(Exercise e) {
    if (_app.gym.entryOn(e.id, _day) case final done?) {
      removeEntry(context, done);
    } else if (_app.gym.lastBefore(e.id, _day) case final last?) {
      _save(e.id, last.weight, last.reps);
    } else {
      _write(e);
    }
  }

  Future<void> _swap(Exercise e) async {
    final to = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListView(shrinkWrap: true, children: [
        SectionHeader('Instead of ${e.name}'),
        for (final o in _app.gym.othersFor(e.id))
          ListTile(
            title: Text(o.name),
            subtitle: Text(_lastText(o.id)),
            onTap: () => Navigator.pop(context, o.id),
          ),
        if (_app.gym.othersFor(e.id).isEmpty)
          const Padding(
              padding: EdgeInsets.all(Space.gutter),
              child: Text('Nothing else for this part. Use Add exercise.')),
      ]),
    );
    if (to != null) _app.changeGym((g) => g.swap(e.id, to, _day));
  }

  void _hide(Exercise e) {
    final items = _app.gym.workoutOn(_day)?.items;
    final at = items?.indexOf(e.id) ?? -1;
    _app.changeGym((g) {
      g.setHidden(e.id, true);
      items?.remove(e.id);
    });
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text("${e.name} won't be suggested again"),
        persist: false,
        action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _app.changeGym((g) {
                  g.setHidden(e.id, false);
                  if (at >= 0) items!.insert(at.clamp(0, items.length), e.id);
                })),
      ));
  }

  Future<void> _add() async {
    final id = await Navigator.of(context).push(MaterialPageRoute<String>(
        builder: (_) => const ExercisesScreen(pick: true)));
    if (id != null) _app.changeGym((g) => g.addToWorkout(id, _day));
  }

  String _lastText(String id) {
    final last = _app.gym.lastBefore(id, _day);
    return last == null
        ? 'New'
        : '${resultText(last, pounds: _app.gym.pounds)} · ${gymDayText(last.day, _day)}';
  }

  Widget _row(Exercise e) {
    final now = _app.gym.entryOn(e.id, _day);
    final before = _app.gym.lastBefore(e.id, _day);
    const secondary = TextStyle(
        color: Palette.textSecondary, fontFeatures: TypeScale.tabular);
    return InkWell(
      key: ValueKey(e.id),
      onTap: () => _write(e),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.s12, 0, Space.s12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.name, style: Theme.of(context).textTheme.bodyLarge),
              Text(e.part.label,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: Palette.textMuted)),
              const SizedBox(height: Space.s4),
              if (now == null)
                Text(_lastText(e.id), style: secondary)
              else
                Wrap(
                    spacing: Space.s12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(resultText(now, pounds: _app.gym.pounds),
                          style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontFeatures: TypeScale.tabular)),
                      if (before != null) ...[
                        ChangeMark(now, before,
                            key: ValueKey('${now.weight} ${now.reps}'),
                            animate: _saved == e.id),
                        Text('was ${resultText(before, pounds: _app.gym.pounds)}', style: secondary),
                      ],
                    ]),
            ]),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'More for ${e.name}',
            onSelected: (act) => act(),
            itemBuilder: (_) => [
              if (now == null) ...[
                PopupMenuItem(value: () => _swap(e), child: const Text('Swap')),
                PopupMenuItem(
                    value: () => _hide(e),
                    child: const Text("Don't suggest again")),
              ],
              PopupMenuItem(
                  value: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => ExerciseScreen(e.id))),
                  child: const Text('See progress')),
            ],
          ),
          Checkbox(
            value: now != null,
            semanticLabel: e.name,
            activeColor: Palette.positive,
            onChanged: (_) => _tick(e),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final workout = app.gym.workoutOn(_day);
    final items = app.gym.itemsOn(_day);
    return Scaffold(
      appBar: AppBar(
        title: Text(workout == null
            ? 'Workout'
            : workout.name ?? choiceOf(workout.muscles).name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(
                    builder: (_) => const StartWorkoutScreen())),
            child: const Text('Change'),
          ),
        ],
      ),
      bottomNavigationBar: const RestBar(),
      body: ListView(children: [
        RowGroup(children: [
          for (final e in items) _row(e),
          ActionRow(
              icon: Icons.add_sharp, title: 'Add exercise', onTap: _add),
        ]),
      ]),
    );
  }
}

/// The rest timer: one small button. It buzzes through a notification, so it
/// works with the screen off.
class RestBar extends StatelessWidget {
  const RestBar({super.key});

  /// When the rest is over; outlives the screen.
  static final ends = ValueNotifier<DateTime?>(null);

  static const choices = [30, 45, 60, 90, 120, 150, 180, 240, 300];

  static String _text(int seconds) =>
      '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';

  void _tap(int seconds) {
    if (ends.value != null) {
      ends.value = null;
      unawaited(ReminderService.instance.cancelRestDone());
      return;
    }
    final at = DateTime.now().add(Duration(seconds: seconds));
    ends.value = at;
    unawaited(ReminderService.instance
        .requestPermissions()
        // Stopped while Android was asking.
        .then((_) => ends.value == at
            ? ReminderService.instance.scheduleRestDone(at)
            : null));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final seconds = app.gym.restSeconds;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: Space.s8, vertical: Space.s4),
        child: ValueListenableBuilder(
          valueListenable: ends,
          builder: (context, end, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: TextButton.icon(
                  onPressed: () => _tap(seconds),
                  icon: Icon(end == null ? Icons.timer_sharp : Icons.stop_sharp),
                  label: end == null
                      ? Text('Rest ${_text(seconds)}')
                      : Ticking(
                          key: ValueKey(end),
                          until: end,
                          onEnd: () => ends.value = null,
                          builder: (left) => Text(
                              'Resting ${_text((left.inMilliseconds / 1000).ceil())}',
                              style: const TextStyle(
                                  fontFeatures: TypeScale.tabular)),
                        ),
                ),
                ),
                if (end == null)
                  PopupMenuButton<int>(
                    tooltip: 'Change the rest time',
                    icon: const Icon(Icons.tune_sharp),
                    initialValue: seconds,
                    onSelected: (s) => app.changeGym((g) => g.restSeconds = s),
                    itemBuilder: (_) => [
                      for (final s in choices)
                        PopupMenuItem(value: s, child: Text(_text(s))),
                    ],
                  ),
              ]),
        ),
      ),
    );
  }
}
