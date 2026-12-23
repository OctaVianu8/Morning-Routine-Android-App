import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/note.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';

/// Messages to the future self: the morning notes, or with [forBlock] those for
/// the block screens. Read and written only through Android.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key, required this.forBlock});
  final bool forBlock;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  final _input = TextEditingController();
  List<Note>? _notes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final notes = await HabitRunner.instance.notes();
    if (mounted) {
      setState(() {
        _notes = notes;
        _loading = false;
      });
    }
  }

  /// Applies [change] to what is stored now; false if nothing was saved.
  Future<bool> _change(List<Note> Function(List<Note>) change) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = await HabitRunner.instance.notes();
    final next = now == null ? null : change(now);
    if (next == null || !await HabitRunner.instance.saveNotes(next)) {
      messenger.showSnackBar(
          const SnackBar(content: Text("Couldn't save. Try again.")));
      return false;
    }
    if (mounted) setState(() => _notes = next);
    return true;
  }

  Future<void> _add() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    final note = Note(
        id: 'note_${DateTime.now().microsecondsSinceEpoch}',
        text: text,
        forBlock: widget.forBlock);
    final ok = await _change(
        (all) => widget.forBlock ? [...all, note] : withNext(all, note));
    if (ok && mounted) _input.clear();
  }

  Future<void> _delete(Note note) async {
    final messenger = ScaffoldMessenger.of(context);
    var index = 0;
    final ok = await _change((all) {
      index = all.indexWhere((n) => n.id == note.id);
      return [...all.where((n) => n.id != note.id)];
    });
    if (!ok || !mounted) return;
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: const Text('Note deleted'),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            final now = await HabitRunner.instance.notes();
            if (now == null || now.any((n) => n.id == note.id)) return;
            now.insert(index.clamp(0, now.length), note);
            if (await HabitRunner.instance.saveNotes(now) && mounted) {
              setState(() => _notes = now);
            }
          },
        ),
      ));
  }

  Widget _row(Note n, {String? detail, bool again = false}) => Padding(
        padding: const EdgeInsets.only(left: Space.gutter, right: Space.s8),
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s8),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(n.text),
                    if (detail != null)
                      Text(detail,
                          style: Theme.of(context).textTheme.bodySmall),
                  ]),
            ),
          ),
          if (again)
            IconButton(
              tooltip: 'Use again: ${n.text}',
              icon: const Icon(Icons.replay_sharp),
              onPressed: () => _change((all) => withNext(all, n)),
            ),
          IconButton(
            tooltip: 'Delete note: ${n.text}',
            icon: const Icon(Icons.delete_sharp),
            onPressed: () => _delete(n),
          ),
        ]),
      );

  /// "Next · tomorrow 09:30"
  String _nextTitle() {
    final now = DateTime.now();
    final times = [
      for (final a in context.watch<AppState>().alarms)
        if (a.enabled) a.nextOccurrence(now),
    ]..sort();
    if (times.isEmpty) return 'Next · no alarm is on';
    return 'Next · ${formatNearDay(times.first)} ${formatClockOf(context, times.first)}';
  }

  List<Widget> _morning(List<Note> all) {
    final waiting = waitingNotes(all), heard = heardNotes(all);
    return [
      SectionHeader(_nextTitle()),
      if (waiting.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Text('No note yet.'),
        )
      else
        _row(waiting.first),
      if (waiting.length > 1) ...[
        const SectionHeader('After that'),
        for (final n in waiting.skip(1)) _row(n),
      ],
      if (heard.isNotEmpty) ...[
        const SectionHeader('Already heard'),
        for (final n in heard)
          _row(n,
              detail: n.heardAt == null ? null : formatNearDay(n.heardAt!),
              again: true),
      ],
    ];
  }

  List<Widget> _block(List<Note> all) {
    final notes = [for (final n in all) if (n.forBlock) n];
    return [
      const SizedBox(height: Space.s16),
      if (notes.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Text('No notes yet.'),
        ),
      for (final n in notes) _row(n),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final notes = _notes;
    final block = widget.forBlock;
    return Scaffold(
      appBar:
          AppBar(title: Text(block ? 'Notes when blocked' : 'Morning notes')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: Space.gutter),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(block
                    ? 'They take turns on the block and "Why am I here?" screens.'
                    : 'Each alarm shows and reads you one note, once.'),
                const SizedBox(height: Space.s16),
                TextField(
                  controller: _input,
                  maxLength: Note.maxLength,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                      labelText: block
                          ? 'A message to future you'
                          : 'A note for the next alarm'),
                ),
                FilledButton(
                    onPressed: notes == null ? null : _add,
                    child: const Text('Add')),
                if (_loading) ...[
                  const SizedBox(height: Space.s16),
                  const Skeleton(height: 96),
                ] else if (notes == null) ...[
                  const SizedBox(height: Space.s16),
                  const Text("Couldn't read your notes."),
                  TextButton(onPressed: _load, child: const Text('Try again')),
                ],
              ],
            ),
          ),
          if (notes != null) ...(block ? _block(notes) : _morning(notes)),
        ],
      ),
    );
  }
}
