import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../models/note.dart';
import '../widgets/runner_parts.dart';

/// One of the user's notes, after an alarm; stays until they close it.
class AlarmNoteScreen extends StatelessWidget {
  const AlarmNoteScreen({super.key, required this.note});
  final Note note;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: RunnerBody(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('A note from you',
                  textAlign: TextAlign.center,
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: Palette.textSecondary)),
              const SizedBox(height: Space.s16),
              Text(note.text,
                  textAlign: TextAlign.center,
                  style: TypeScale.title.copyWith(fontSize: 40)),
              const SizedBox(height: Space.s32),
              FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Got it')),
            ],
          ),
        ),
      );
}
