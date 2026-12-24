import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/gym.dart';
import '../services/app_state.dart';
import '../services/gym_log.dart';
import '../widgets/gym_parts.dart';
import 'exercise_screens.dart';
import 'workout_screen.dart';

/// Start a workout, or look at your progress. Opening it changes nothing.
class GymScreen extends StatefulWidget {
  const GymScreen({super.key});

  @override
  State<GymScreen> createState() => _GymScreenState();
}

class _GymScreenState extends State<GymScreen> {
  String _search = '';

  /// From this many exercises on, a search is faster than scrolling.
  static const _searchFrom = 12;

  void _open(Widget screen) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final gym = app.gym;
    final today = app.today;
    final going = gym.workoutOn(today) != null;
    final monday = DateTime.parse(today).weekday - 1;
    final logged = [
      for (final e in gym.exercises) if (gym.logged.contains(e.id)) e,
    ];
    final found = [
      for (final e in logged)
        if (e.name.toLowerCase().contains(_search.toLowerCase())) e,
    ];
    return Scaffold(
      body: CollapsingPage(title: 'Gym', slivers: [
        SliverList.list(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Space.gutter, Space.s8, Space.gutter, 0),
            child: FilledButton(
              onPressed: () =>
                  _open(going ? const WorkoutScreen() : const StartWorkoutScreen()),
              child: Text(going ? 'Continue' : 'Start workout'),
            ),
          ),
          if (logged.isEmpty)
            const Padding(
              padding: EdgeInsets.all(Space.gutter),
              child: Text(
                  'Write down your best set of each exercise, and see here whether you get stronger.',
                  style: TextStyle(color: Palette.textSecondary)),
            )
          else ...[
            const SectionHeader('This week'),
            for (final m in Muscle.values)
              _MuscleLine(m,
                  last: gym.lastTrained(m), today: today, weekday: monday),
            const SectionHeader('Progress'),
            if (logged.length >= _searchFrom)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: TextField(
                  onChanged: (s) => setState(() => _search = s.trim()),
                  decoration: const InputDecoration(
                      labelText: 'Search', prefixIcon: Icon(Icons.search_sharp)),
                ),
              ),
            if (found.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(Space.gutter),
                  child: Text('No exercise with that name.')),
            for (final m in Muscle.values)
              if (found.any((e) => e.part.muscle == m)) ...[
                MuscleTitle(m),
                for (final e in found)
                  if (e.part.muscle == m)
                    _ProgressRow(e, gym, today,
                        onTap: () => _open(ExerciseScreen(e.id))),
              ],
          ],
          const SizedBox(height: Space.s16),
          SwitchRow(
            title: 'Weights in pounds',
            value: gym.pounds,
            onChanged: (on) => app.changeGym((g) => g.pounds = on),
          ),
          NavRow(
            icon: Icons.list_sharp,
            title: 'All exercises',
            onTap: () => _open(const ExercisesScreen()),
          ),
        ]),
      ]),
    );
  }
}

class _MuscleLine extends StatelessWidget {
  const _MuscleLine(this.muscle,
      {required this.last, required this.today, required this.weekday});
  final Muscle muscle;
  final String? last;
  final String today;

  /// Days since Monday.
  final int weekday;

  @override
  Widget build(BuildContext context) {
    final done = last != null && daysBetween(last!, today) <= weekday;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: Space.gutter, vertical: Space.s4),
        child: Row(children: [
          Icon(done ? Icons.check_sharp : Icons.remove_sharp,
              size: 20,
              color: done ? Palette.positive : Palette.textMuted,
              semanticLabel: done ? 'Trained this week' : null),
          const SizedBox(width: Space.s12),
          Expanded(child: Text(muscle.label)),
          Text(agoText(last, today),
              style: const TextStyle(
                  color: Palette.textSecondary,
                  fontFeatures: TypeScale.tabular)),
        ]),
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow(this.exercise, this.gym, this.today, {required this.onTap});
  final Exercise exercise;
  final GymLog gym;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final entries = gym.entriesOf(exercise.id);
    final last = entries.last;
    return ListTile(
      title: Text(exercise.name),
      subtitle: Wrap(
          spacing: Space.s12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${resultText(last, pounds: gym.pounds)} · ${gymDayText(last.day, today)}',
                style: const TextStyle(fontFeatures: TypeScale.tabular)),
            if (entries.length > 1)
              ChangeMark(last, entries[entries.length - 2]),
          ]),
      trailing: entries.length > 1 ? ProgressLine(entries) : null,
      onTap: onTap,
    );
  }
}
