import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../models/note.dart';
import '../services/habit_runner.dart';

/// Messages to the future self. Read and written only through Android.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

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
        id: 'note_${DateTime.now().microsecondsSinceEpoch}', text: text);
    if (await _change((all) => [...all, note]) && mounted) _input.clear();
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

  @override
  Widget build(BuildContext context) {
    final notes = _notes;
    return Scaffold(
      appBar: AppBar(title: const Text('Notes to yourself')),
      body: ListView(
        padding: const EdgeInsets.all(Space.gutter),
        children: [
          const Text(
              'Shown when something is blocked, and shown and read out once after an alarm.'),
          const SizedBox(height: Space.s16),
          TextField(
            controller: _input,
            maxLength: Note.maxLength,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration:
                const InputDecoration(labelText: 'A message to future you'),
          ),
          FilledButton(
              onPressed: notes == null ? null : _add, child: const Text('Add')),
          const SizedBox(height: Space.s16),
          if (_loading)
            const Skeleton(height: 96)
          else if (notes == null) ...[
            const Text("Couldn't read your notes."),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ] else if (notes.isEmpty)
            const Text('No notes yet.')
          else
            for (final n in notes)
              Row(children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.s8),
                    child: Text(n.text),
                  ),
                ),
                IconButton(
                  tooltip: 'Delete note: ${n.text}',
                  icon: const Icon(Icons.delete_sharp),
                  onPressed: () => _delete(n),
                ),
              ]),
        ],
      ),
    );
  }
}
