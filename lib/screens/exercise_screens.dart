import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/gym.dart';
import '../services/app_state.dart';
import '../services/gym_log.dart';
import '../services/time_format.dart';
import '../widgets/gym_parts.dart';

/// A muscle's name above its exercises.
class MuscleTitle extends StatelessWidget {
  const MuscleTitle(this.muscle, {super.key});
  final Muscle muscle;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.s16, Space.gutter, 0),
        child: Semantics(
          header: true,
          child: Text(muscle.label,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(color: Palette.textSecondary)),
        ),
      );
}

/// Every exercise, with a search that can also add a new one. With [pick] a tap
/// returns the exercise's id instead of opening its page.
class ExercisesScreen extends StatefulWidget {
  const ExercisesScreen({super.key, this.pick = false});
  final bool pick;

  @override
  State<ExercisesScreen> createState() => _ExercisesScreenState();
}

class _ExercisesScreenState extends State<ExercisesScreen> {
  String _search = '';

  void _choose(Exercise e) => widget.pick
      ? Navigator.pop(context, e.id)
      : Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => ExerciseScreen(e.id)));

  Future<void> _add(String name) async {
    final app = context.read<AppState>();
    final part = await showModalBottomSheet<MusclePart>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListView(shrinkWrap: true, children: [
        SectionHeader('What does "$name" train?'),
        for (final m in Muscle.values)
          for (final p in MusclePart.of([m]))
            ListTile(
              title: Text(p.label),
              onTap: () => Navigator.pop(context, p),
            ),
      ]),
    );
    if (part == null || !mounted) return;
    late Exercise added;
    app.changeGym((g) => added = g.addExercise(name, part, DateTime.now()));
    _choose(added);
  }

  @override
  Widget build(BuildContext context) {
    final gym = context.watch<AppState>().gym;
    final search = _search.toLowerCase();
    final found = [
      for (final e in gym.exercises)
        if (e.name.toLowerCase().contains(search) ||
            e.part.label.toLowerCase().contains(search))
          e,
    ];
    final known = gym.exercises.any((e) => e.name.toLowerCase() == search);
    return Scaffold(
      appBar: AppBar(title: Text(widget.pick ? 'Add exercise' : 'All exercises')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, Space.s8, Space.gutter, Space.s8),
          child: TextField(
            onChanged: (s) => setState(() => _search = s.trim()),
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
                labelText: 'Search, or name a new one',
                prefixIcon: Icon(Icons.search_sharp)),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: Space.s32),
            children: [
              if (_search.isNotEmpty && !known)
                ActionRow(
                  icon: Icons.add_sharp,
                  title: 'Add "$_search"',
                  onTap: () => _add(_search),
                ),
              for (final m in Muscle.values)
                if (found.any((e) => e.part.muscle == m)) ...[
                  MuscleTitle(m),
                  for (final e in found)
                    if (e.part.muscle == m)
                      ListTile(
                        title: Text(e.name),
                        subtitle: Text([
                          e.part.label,
                          if (gym.isHidden(e.id)) 'Not suggested',
                        ].join(' · ')),
                        trailing: widget.pick
                            ? const Icon(Icons.add_sharp)
                            : const Icon(Icons.chevron_right_sharp,
                                color: Palette.textMuted),
                        onTap: () => _choose(e),
                      ),
                ],
            ],
          ),
        ),
      ]),
    );
  }
}

/// One exercise's progress and every entry.
class ExerciseScreen extends StatelessWidget {
  const ExerciseScreen(this.id, {super.key});
  final String id;

  Future<void> _edit(BuildContext context, Exercise e, GymEntry entry) async {
    final app = context.read<AppState>();
    final r = await askResult(context, e, entry: entry);
    if (r == null || !context.mounted) return;
    if (r.delete) return removeEntry(context, entry);
    app.changeGym(
        (g) => g.log(id, entry.day, r.weight, r.reps, DateTime.now()));
  }

  Future<void> _rename(BuildContext context, Exercise e) async {
    final app = context.read<AppState>();
    final name = await showDialog<String>(
        context: context, builder: (_) => _RenameDialog(e, app.gym));
    if (name != null) app.changeGym((g) => g.renameExercise(id, name));
  }

  Future<void> _delete(BuildContext context, Exercise e, int results) async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${e.name}?'),
        content: results == 0
            ? null
            : Text('Its $results ${results == 1 ? 'result' : 'results'} '
                'will be deleted too.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep it')),
          TextButton(
              style: TextButton.styleFrom(foregroundColor: Palette.negative),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true || !context.mounted) return;
    nav.pop();
    late (Exercise, List<GymEntry>) gone;
    app.changeGym((g) => gone = g.deleteExercise(id));
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text('${e.name} deleted'),
        persist: false,
        action: SnackBarAction(
            label: 'Undo',
            onPressed: () => app.changeGym((g) => g.restoreExercise(gone))),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final gym = app.gym;
    final e = gym.exercise(id);
    if (e == null) return const Scaffold(); // deleted, and on its way out
    final entries = gym.entriesOf(id);
    final best = gym.best(id);
    return Scaffold(
      body: CollapsingPage(title: e.name, slivers: [
        SliverList.list(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(e.part.label,
                      style: const TextStyle(color: Palette.textSecondary)),
                  const SizedBox(height: Space.s16),
                  if (best == null)
                    const Text('Nothing written down yet.')
                  else
                    Text('Best: ${resultText(best, pounds: gym.pounds)}', style: TypeScale.section),
                  if (entries.length > 1) ...[
                    const SizedBox(height: Space.s16),
                    GymChart(entries),
                  ],
                ]),
          ),
          const SizedBox(height: Space.s16),
          SwitchRow(
            title: 'Suggest this exercise',
            value: !gym.isHidden(id),
            onChanged: (on) => app.changeGym((g) => g.setHidden(id, !on)),
          ),
          if (gym.isOwn(id)) ...[
            ActionRow(
              icon: Icons.edit_sharp,
              title: 'Rename',
              onTap: () => _rename(context, e),
            ),
            ActionRow(
              icon: Icons.delete_sharp,
              title: 'Delete exercise',
              destructive: true,
              onTap: () => _delete(context, e, entries.length),
            ),
          ],
          if (entries.isNotEmpty) const SectionHeader('Every entry'),
          for (var i = entries.length - 1; i >= 0; i--)
            ListTile(
              title: Text(resultText(entries[i], pounds: gym.pounds),
                  style: const TextStyle(fontFeatures: TypeScale.tabular)),
              subtitle: Text(formatShortDate(DateTime.parse(entries[i].day))),
              trailing:
                  i == 0 ? null : ChangeMark(entries[i], entries[i - 1]),
              onTap: () => _edit(context, e, entries[i]),
            ),
        ]),
      ]),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.exercise, this.gym);
  final Exercise exercise;
  final GymLog gym;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.exercise.name);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final taken = widget.gym.exercises.any((e) =>
        e.id != widget.exercise.id &&
        e.name.toLowerCase() == name.toLowerCase());
    if (name.isNotEmpty && !taken) return Navigator.pop(context, name);
    setState(() => _error =
        taken ? 'You already have one with this name' : 'Enter a name');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(labelText: 'Name', errorText: _error),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
