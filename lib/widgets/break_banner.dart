import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/day_break.dart';
import '../screens/settings/break_screen.dart';
import '../services/app_state.dart';
import '../services/time_format.dart';

/// Asks first, because the next break is only possible days later. True when
/// the break was cancelled.
Future<bool> cancelBreak(BuildContext context) async {
  final app = context.read<AppState>();
  final pause = app.currentBreak;
  if (pause == null) return false;
  final today = dayOf(DateTime.now());
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Cancel the break?'),
      content: Text([
        'Today counts for your streaks again.',
        if (!pause.ring) 'Your repeating alarms ring again.',
        // One that started today leaves nothing behind.
        if (pause.from.isBefore(today))
          'The next break can start on ${formatShortDate(dayOf(today, breakGapDays))}.',
      ].join(' ')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep it')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel break')),
      ],
    ),
  );
  if (yes != true) return false;
  app.endBreak();
  return true;
}

/// At the top of Today while a break is going on. Tapping it changes the break.
class BreakBanner extends StatelessWidget {
  const BreakBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final pause = context.watch<AppState>().currentBreak;
    if (pause == null) return const SizedBox.shrink();
    final tt = Theme.of(context).textTheme;
    // Whole days, also over a clock change; today is one of them.
    final left =
        (pause.to.difference(dayOf(DateTime.now())).inHours / 24).round() + 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: Plate(
        borderColor: Palette.info,
        onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const BreakScreen())),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.pause_sharp, size: 24, color: Palette.info),
            const SizedBox(width: Space.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      left == 1
                          ? 'Last day of your break'
                          : 'On a break until ${formatNearDay(pause.to)}',
                      style: tt.titleMedium?.copyWith(color: Palette.text)),
                  const SizedBox(height: Space.s4),
                  Text(
                      [
                        if (left > 1) '$left days left, today included.',
                        pause.ring
                            ? 'Alarms still ring.'
                            : 'Repeating alarms are silent.',
                      ].join(' '),
                      style: tt.bodyMedium
                          ?.copyWith(color: Palette.textSecondary)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
          ]),
          const SizedBox(height: Space.s12),
          OutlinedButton(
              onPressed: () => cancelBreak(context),
              child: const Text('Cancel break')),
        ]),
      ),
    );
  }
}
