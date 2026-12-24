import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/alarm_config.dart';
import '../models/note.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../design/components.dart';
import '../services/time_format.dart';
import '../widgets/skip_row.dart';
import 'alarm_edit_screen.dart';
import 'notes_screen.dart';

String formatTime(BuildContext context, int hour, int minute) =>
    formatClock(context, hour, minute);

/// A sound file name without its audio extension ("wake.mp3" -> "wake").
String displaySoundName(String name) => name.replaceFirst(
    RegExp(r'\.(mp3|m4a|wav|ogg|oga|aac|flac|opus|wma|amr|3gp|mp4)$',
        caseSensitive: false),
    '');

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
    const notes = SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.only(top: Space.s16),
        child: _MorningNotesRow(),
      ),
    );

    if (alarms.isEmpty) {
      return CollapsingPage(
        title: 'Alarms',
        bottomPadding: 96,
        slivers: [
          SliverToBoxAdapter(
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
          ),
          notes,
        ],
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

    return CollapsingPage(
      title: 'Alarms',
      bottomPadding: 96,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(Space.gutter, 0, Space.gutter, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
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
              child: const Icon(Icons.delete_sharp, color: Palette.onAccent),
            ),
            onDismissed: (_) {
              app.deleteAlarm(a.id);
              ScaffoldMessenger.of(context)
                ..clearSnackBars()
                ..showSnackBar(SnackBar(
                  content: const Text('Alarm deleted'),
                  persist: false,
                  action: SnackBarAction(label: 'Undo', onPressed: () => app.upsertAlarm(a)),
                ));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s4),
              child: _AlarmPlate(
                alarm: a,
                isNext: a.id == nextId,
                nextIn: a.id == nextId && next != null
                    ? next.difference(now)
                    : null,
                onTap: () => openEditor(context, existing: a),
                onToggle: (v) => app.upsertAlarm(
                    // Turned on by hand means it should ring.
                    a.copyWith(enabled: v, clearQuiet: v)),
              ),
            ),
          ),
            ]),
          ),
        ),
        notes,
      ],
    );
  }
}

/// Shows the note the next alarm will bring, and opens the list.
class _MorningNotesRow extends StatefulWidget {
  const _MorningNotesRow();

  @override
  State<_MorningNotesRow> createState() => _MorningNotesRowState();
}

class _MorningNotesRowState extends State<_MorningNotesRow> {
  String? _subtitle;

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.notesVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    HabitRunner.instance.notesVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await HabitRunner.instance.notes();
    if (!mounted) return;
    final next = all == null ? null : waitingNotes(all).firstOrNull;
    setState(() => _subtitle = all == null
        ? null
        : next == null
            ? 'Write a note for tomorrow'
            : 'Next: "${next.text}"');
  }

  @override
  Widget build(BuildContext context) => ActionRow(
        title: 'Morning notes',
        subtitle: _subtitle,
        icon: Icons.edit_note_sharp,
        tint: Topic.words,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const NotesScreen(forBlock: false))),
      );
}

/// One alarm row: a plate with the time as a scoreboard number.
class _AlarmPlate extends StatelessWidget {
  const _AlarmPlate({
    required this.alarm,
    required this.isNext,
    required this.nextIn,
    required this.onTap,
    required this.onToggle,
  });

  final AlarmConfig alarm;
  final bool isNext;
  final Duration? nextIn;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final a = alarm;
    const secondary = TextStyle(
        fontSize: 14, height: 1.3, color: Palette.textSecondary);
    final skip =
        a.enabled && (isNext || a.skippedAfter(DateTime.now()) != null);
    final row = Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (nextIn != null && a.enabled) ...[
            Text('Next \u00b7 in ${durationText(nextIn!)}',
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Palette.accent)),
            const SizedBox(height: Space.s4),
          ],
          Text(formatClock(context, a.hour, a.minute),
              style: TypeScale.number.copyWith(
                  color: a.enabled ? Palette.text : Palette.textMuted)),
          const SizedBox(height: Space.s8),
          if (a.label.isNotEmpty) Text(a.label, style: secondary),
          _DaysLine(a.weekdays),
          if (a.smartWakeMinutes > 0 || a.math || a.pushupsOverride != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.s4),
              child: Text(
                  [
                    if (a.smartWakeMinutes > 0)
                      'Smart wake ${a.smartWakeMinutes}${nbsp}min',
                    if (a.math)
                      'Math'
                    else if (a.pushupsOverride != null)
                      '${a.pushupsOverride}${nbsp}pushups',
                  ].join(' \u00b7 '),
                  style: secondary),
            ),
        ]),
      ),
      Switch(value: a.enabled, onChanged: onToggle),
    ]);
    final content = skip ? Column(children: [row, SkipRow(a)]) : row;
    final padding = EdgeInsets.fromLTRB(
        Space.s16, Space.s16, Space.s12, skip ? Space.s4 : Space.s16);
    return isNext && a.enabled
        ? Plate.accent(padding: padding, onTap: onTap, child: content)
        : Plate(padding: padding, onTap: onTap, child: content);
  }
}

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// The one day display on a card: plain text, active days bold and bright,
/// inactive days muted. Not boxed, so nothing looks tappable.
class _DaysLine extends StatelessWidget {
  const _DaysLine(this.days);
  final Set<int> days;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return const Text('Once',
          style: TextStyle(
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: Palette.text));
    }
    return Text.rich(TextSpan(children: [
      for (var d = DateTime.monday; d <= DateTime.sunday; d++) ...[
        if (d > DateTime.monday) const TextSpan(text: ' '),
        TextSpan(
          text: _dayNames[d - 1],
          style: TextStyle(
              fontWeight: days.contains(d) ? FontWeight.w700 : FontWeight.w400,
              color: days.contains(d) ? Palette.text : Palette.textMuted),
        ),
      ],
    ]), style: const TextStyle(fontSize: 14, height: 1.3));
  }
}
