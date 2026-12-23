import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../services/habit_runner.dart';

// Random start so a restarted app doesn't always open on the first note.
int _turn = Random().nextInt(1 << 20);

/// One of the user's block notes, a different one each time. Empty without any.
class FutureNote extends StatefulWidget {
  const FutureNote({super.key});

  @override
  State<FutureNote> createState() => _FutureNoteState();
}

class _FutureNoteState extends State<FutureNote> {
  String? _text;

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.notes().then((all) {
      final notes = [...?all?.where((n) => n.forBlock)];
      if (!mounted || notes.isEmpty) return;
      setState(() => _text = notes[_turn++ % notes.length].text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s16),
      child: Plate(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('From you', style: Theme.of(context).textTheme.bodySmall),
          Text(text),
        ]),
      ),
    );
  }
}
