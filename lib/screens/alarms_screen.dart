import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/alarm_config.dart';
import '../services/app_state.dart';
import '../design/components.dart';
import 'alarm_edit_screen.dart';

String formatTime(BuildContext context, int hour, int minute) =>
    MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay(hour: hour, minute: minute));

String repeatSummary(Set<int> days) {
  if (days.isEmpty) return 'Once';
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && days.every((d) => d <= 5)) return 'Weekdays';
  if (days.length == 2 && days.containsAll({6, 7})) return 'Weekends';
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return (days.toList()..sort()).map((d) => names[d - 1]).join(', ');
}

String relativeTime(Duration d) {
  final mins = (d.inSeconds / 60).ceil();
  final days = mins ~/ (24 * 60);
  final h = (mins % (24 * 60)) ~/ 60;
  final m = mins % 60;
  if (days > 0) return '$days d $h h';
  if (h > 0) return '$h h $m min';
  return '${m < 1 ? 1 : m} min';
}

class AlarmsScreen extends StatelessWidget {
  const AlarmsScreen({super.key});

  static Future<void> openEditor(BuildContext context, {AlarmConfig? existing}) =>
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AlarmEditScreen(existing: existing),
      ));

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final alarms = app.alarms;

    if (alarms.isEmpty) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.all(Space.gutter),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('No alarms yet',
                    style: TypeScale.scoreboard.copyWith(fontSize: 64)),
                const SizedBox(height: Space.s12),
                const Text(
                    'Tap + to set your first alarm.\nIt only stops after you do your pushups.',
                    style: TextStyle(
                        fontSize: 16,
                        height: 1.4,
                        color: Palette.textSecondary)),
              ]),
        ),
      );
    }

    final now = DateTime.now();
    DateTime? next;
    int? nextId;
    for (final a in alarms.where((a) => a.enabled)) {
      final t = a.nextOccurrence(now);
      if (next == null || t.isBefore(next)) {
        next = t;
        nextId = a.id;
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          Space.gutter, Space.s8, Space.gutter, 96),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s8),
          child: Text(
            next == null
                ? 'All alarms are off'
                : 'Rings in ${relativeTime(next.difference(now))}',
            style: TypeScale.section.copyWith(
                color: next == null ? Palette.textSecondary : Palette.accent),
          ),
        ),
        for (final a in alarms)
          Dismissible(
            key: ValueKey(a.id),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: Space.s24),
              margin: const EdgeInsets.symmetric(vertical: Space.s4),
              decoration: ShapeDecoration(
                  color: Palette.negative, shape: plateShape()),
              child: const Icon(Icons.delete_sharp, color: Palette.text),
            ),
            onDismissed: (_) {
              app.deleteAlarm(a.id);
              ScaffoldMessenger.of(context)
                ..clearSnackBars()
                ..showSnackBar(SnackBar(
                  content: const Text('Alarm deleted'),
                  action: SnackBarAction(label: 'Undo', onPressed: () => app.upsertAlarm(a)),
                ));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s4),
              child: _AlarmPlate(
                alarm: a,
                isNext: a.id == nextId,
                pushups: app.pushupTargetFor(a.id),
                onTap: () => openEditor(context, existing: a),
                onToggle: (v) => app.upsertAlarm(a.copyWith(enabled: v)),
              ),
            ),
          ),
      ],
    );
  }
}

/// One alarm row: a plate with the time as a scoreboard number.
class _AlarmPlate extends StatelessWidget {
  const _AlarmPlate({
    required this.alarm,
    required this.isNext,
    required this.pushups,
    required this.onTap,
    required this.onToggle,
  });

  final AlarmConfig alarm;
  final bool isNext;
  final int pushups;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    const secondary = TextStyle(
        fontSize: 14, height: 1.3, color: Palette.textSecondary);
    final content = Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(formatTime(context, a.hour, a.minute),
              style: TypeScale.number.copyWith(
                  color: a.enabled ? Palette.text : Palette.textMuted)),
          const SizedBox(height: Space.s8),
          Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: [
                if (a.label.isNotEmpty) a.label,
                repeatSummary(a.weekdays),
                '$pushups pushups',
              ].join(' \u00b7 ')),
              if (a.smartWakeMinutes > 0) ...[
                const TextSpan(text: ' \u00b7 '),
                const WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(Icons.watch_sharp,
                        size: 16, color: Palette.textSecondary)),
                TextSpan(text: ' \u2264 ${a.smartWakeMinutes} min early'),
              ],
            ]),
            style: secondary,
          ),
          if (a.weekdays.isNotEmpty) ...[
            const SizedBox(height: Space.s8),
            Wrap(spacing: Space.s4, runSpacing: Space.s4, children: [
              for (var d = DateTime.monday; d <= DateTime.sunday; d++)
                _DayCell(_dayNames[d - 1], a.weekdays.contains(d)),
            ]),
          ],
          if (a.hasCustomSound && (a.customSoundName ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.s8),
              child: Row(children: [
                const Icon(Icons.music_note_sharp,
                    size: 16, color: Palette.textSecondary),
                const SizedBox(width: Space.s4),
                Expanded(
                  child: Text(a.customSoundName!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: secondary),
                ),
              ]),
            ),
        ]),
      ),
      Switch(value: a.enabled, onChanged: onToggle),
    ]);
    const padding = EdgeInsets.fromLTRB(
        Space.s16, Space.s16, Space.s12, Space.s16);
    return isNext && a.enabled
        ? Plate.accent(padding: padding, onTap: onTap, child: content)
        : Plate(padding: padding, onTap: onTap, child: content);
  }
}

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Small square weekday indicator (read-only).
class _DayCell extends StatelessWidget {
  const _DayCell(this.label, this.on);
  final String label;
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s4, vertical: 2),
      decoration: BoxDecoration(
        color: on ? Palette.raised : const Color(0x00000000),
        border: Border.all(color: on ? Palette.raised : Palette.hairline),
        borderRadius: const BorderRadius.all(Radius.circular(Radii.tag)),
      ),
      child: Text(label,
          style: TextStyle(
              fontFamily: TypeScale.display,
              fontWeight: FontWeight.w700,
              fontSize: 13,
              height: 1.2,
              color: on ? Palette.text : Palette.textMuted)),
    );
  }
}
