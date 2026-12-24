import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/alarm_config.dart';
import '../screens/settings/break_screen.dart';
import '../services/app_state.dart';
import '../services/time_format.dart';

/// The last line of an alarm's card: skips the next ring of [alarm], or says
/// what is silent and takes it back.
class SkipRow extends StatelessWidget {
  const SkipRow(this.alarm, {super.key});
  final AlarmConfig alarm;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: Space.s12),
      const Divider(height: 1),
      _line(context),
    ],
  );

  Widget _line(BuildContext context) {
    final app = context.watch<AppState>();
    final now = DateTime.now();
    final skipped = alarm.skippedAfter(now);
    final pause = app.currentBreak;
    if (pause != null && !pause.ring && skipped != null) {
      return const BreakRow();
    }
    if (skipped != null) {
      return StatusRow(
        text:
            'Skipped ${formatNearDay(skipped)}, rings ${formatNearDay(alarm.nextOccurrence(now))}',
        action: 'Undo',
        onTap: () => app.undoSkip(alarm),
      );
    }
    return TextButton(
      // In line with the text above it.
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: () {
        app.skipNext(alarm);
        if (alarm.repeats) return; // the row itself says so, with Undo
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: const Text('Alarm turned off'),
              persist: false,
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => app.upsertAlarm(alarm),
              ),
            ),
          );
      },
      child: Text('Skip ${formatNearDay(alarm.nextOccurrence(now))}'),
    );
  }
}

/// Says that a break is going on, and leads to it.
class BreakRow extends StatelessWidget {
  const BreakRow({super.key});

  @override
  Widget build(BuildContext context) {
    final pause = context.watch<AppState>().currentBreak;
    if (pause == null) return const SizedBox.shrink();
    return StatusRow(
      text:
          'On a break until ${formatNearDay(pause.to)}'
          '${pause.ring ? '' : '. Repeating alarms are silent.'}',
      action: 'Change',
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const BreakScreen())),
    );
  }
}

class StatusRow extends StatelessWidget {
  const StatusRow({
    super.key,
    required this.text,
    required this.action,
    required this.onTap,
  });
  final String text;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.pause_sharp, size: 20, color: Palette.info),
      const SizedBox(width: Space.s8),
      Expanded(
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ),
      TextButton(onPressed: onTap, child: Text(action)),
    ],
  );
}
