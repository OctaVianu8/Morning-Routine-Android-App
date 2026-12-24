import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../models/day_break.dart';
import '../../services/app_state.dart';
import '../../services/time_format.dart';
import '../../widgets/break_banner.dart';

/// Starts a break, or changes and ends the one that is going on.
class BreakScreen extends StatefulWidget {
  const BreakScreen({super.key});

  @override
  State<BreakScreen> createState() => _BreakScreenState();
}

class _BreakScreenState extends State<BreakScreen> {
  late final DayBreak? _now = context.read<AppState>().currentBreak;
  late DateTime _to = _now?.to ?? dayOf(DateTime.now(), 2);
  late bool _ring = _now?.ring ?? false;

  DateTime get _from => _now?.from ?? dayOf(DateTime.now());

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _to,
      firstDate: dayOf(DateTime.now()),
      lastDate: DayBreak(_from, _from, ring: _ring).latestEnd,
      helpText: 'Last day of the break',
    );
    if (picked != null && mounted) setState(() => _to = picked);
  }

  void _close(String said) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(said)));
    Navigator.of(context).pop();
  }

  void _save() {
    context.read<AppState>().setBreak(_to, ring: _ring);
    _close('On a break until ${formatNearDay(_to)}');
  }

  Future<void> _end() async {
    if (await cancelBreak(context) && mounted) _close('The break is over. Today counts again.');
  }

  @override
  Widget build(BuildContext context) {
    final allowed = context.watch<AppState>().breakAllowedFrom;
    final waits = _now == null && allowed.isAfter(DateTime.now());
    // Whole days, also over a clock change.
    final days = (_to.difference(_from).inHours / 24).round() + 1;
    return Scaffold(
      body: CollapsingPage(title: 'Take a break', slivers: [
        SliverList.list(children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Text(
                'For when you are ill or away. A missed day costs no streak and no freeze, and habit reminders are silent. '
                'You can still tick habits, and a full day counts.\n\n'
                'Limits and Shield stay on.'),
          ),
          const SizedBox(height: Space.s16),
          if (waits)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
              child: Text(
                  'You just had a break. The next one can start on ${formatShortDate(allowed)}.',
                  style: TypeScale.section),
            )
          else ...[
            RowGroup(children: [
              ValueRow(
                title: 'Last day',
                subtitle:
                    '$days ${days == 1 ? 'day' : 'days'}, $maxBreakDays at most',
                value: formatNearDay(_to),
                onTap: _pickDay,
              ),
              SwitchRow(
                title: 'Alarms still ring',
                subtitle: _ring
                    ? 'All your alarms ring as usual'
                    : 'Repeating alarms are silent and start again by themselves. One-time alarms still ring.',
                value: _ring,
                onChanged: (v) => setState(() => _ring = v),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.all(Space.gutter),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                        onPressed: _save,
                        child:
                            Text(_now == null ? 'Start the break' : 'Save')),
                    if (_now != null) ...[
                      const SizedBox(height: Space.s8),
                      OutlinedButton(
                          onPressed: _end, child: const Text('Cancel break')),
                    ] else ...[
                      const SizedBox(height: Space.s8),
                      const Text(
                          'It starts today. After it, the next break is possible $breakGapDays days later.',
                          style: TextStyle(color: Palette.textSecondary)),
                    ],
                  ]),
            ),
          ],
        ]),
      ]),
    );
  }
}
