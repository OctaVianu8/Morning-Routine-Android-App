import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/habit_logic.dart';

/// One habit, one month at a time.
class HabitHistoryScreen extends StatefulWidget {
  const HabitHistoryScreen({super.key});

  @override
  State<HabitHistoryScreen> createState() => _HabitHistoryScreenState();
}

class _HabitHistoryScreenState extends State<HabitHistoryScreen> {
  String? _id;
  late DateTime _month = _monthOf(DateTime.now());

  static DateTime _monthOf(DateTime d) => DateTime(d.year, d.month);

  void _move(int months) =>
      setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final habits = app.enabledHabits;
    final h = habits.where((h) => h.id == _id).firstOrNull ?? habits.firstOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Habit history')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.s8, Space.gutter, Space.s32),
        children: h == null
            ? const [Text('No habits enabled.')]
            : [
                DropdownButtonFormField<String>(
                  initialValue: h.id,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Habit'),
                  items: [
                    for (final o in habits)
                      DropdownMenuItem(
                          value: o.id,
                          child: Text(o.title, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (id) => setState(() => _id = id),
                ),
                const SizedBox(height: Space.s16),
                ..._calendar(context, app, h),
              ],
      ),
    );
  }

  List<Widget> _calendar(BuildContext context, AppState app, Habit h) {
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final first = _monthOf(app.firstRecordedDay ?? now);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final marks = {
      for (var i = 1; i <= days; i++)
        i: app.markOn(h, DateTime(_month.year, _month.month, i)),
    };
    int count(DayMark m) => marks.values.where((v) => v == m).length;
    final cells = <Widget>[
      for (var i = 1; i < _month.weekday; i++) const SizedBox(),
      for (final e in marks.entries)
        _Cell(
          day: DateTime(_month.year, _month.month, e.key),
          mark: e.value,
          today: _monthOf(now) == _month && now.day == e.key,
        ),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox());
    }
    final weeks = app.weeksInARow(h.id);
    return [
      Row(children: [
        IconButton(
          tooltip: 'Earlier month',
          onPressed: _month.isAfter(first) ? () => _move(-1) : null,
          icon: const Icon(Icons.chevron_left_sharp),
        ),
        Expanded(
            child: Text(DateFormat.yMMMM().format(_month),
                textAlign: TextAlign.center, style: TypeScale.section)),
        IconButton(
          tooltip: 'Later month',
          onPressed: _month.isBefore(_monthOf(now)) ? () => _move(1) : null,
          icon: const Icon(Icons.chevron_right_sharp),
        ),
      ]),
      const SizedBox(height: Space.s8),
      ExcludeSemantics(
        child: Row(children: [
          for (final d in const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'])
            Expanded(
                child: Text(d,
                    textAlign: TextAlign.center,
                    style: tt.labelSmall?.copyWith(color: Palette.textMuted))),
        ]),
      ),
      const SizedBox(height: Space.s4),
      for (var i = 0; i < cells.length; i += 7)
        Row(children: [
          for (final c in cells.sublist(i, i + 7)) Expanded(child: c),
        ]),
      const SizedBox(height: Space.s16),
      Text(
          [
            '${count(DayMark.done)} done',
            if (h.isDaily || h.isDont) '${count(DayMark.missed)} ${h.isDont ? 'broken' : 'missed'}',
            if (h.isDaily) '${count(DayMark.frozen)} frozen',
          ].join(' · '),
          style: tt.bodyLarge),
      if (h.perWeek != null && !h.isDont)
        Text(
            '${perWeekText(h.perWeek)} · $weeks ${weeks == 1 ? 'week' : 'weeks'} in a row',
            style: tt.bodyMedium?.copyWith(color: Palette.textSecondary)),
      const SizedBox(height: Space.s16),
      Wrap(spacing: Space.s16, runSpacing: Space.s8, children: [
        for (final m in DayMark.values)
          if (m != DayMark.frozen || h.isDaily)
            if (m != DayMark.missed || h.isDaily || h.isDont)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_iconOf(m), size: 16, color: _colorOf(m)),
                const SizedBox(width: Space.s4),
                Flexible(child: Text(_nameOf(m), style: tt.bodySmall)),
              ]),
      ]),
    ];
  }
}

IconData _iconOf(DayMark m) => switch (m) {
      DayMark.done => Icons.check_sharp,
      DayMark.missed => Icons.close_sharp,
      DayMark.frozen => Icons.ac_unit_sharp,
      DayMark.none => Icons.remove_sharp,
    };

Color _colorOf(DayMark m) => switch (m) {
      DayMark.done => Palette.positive,
      DayMark.missed => Palette.negative,
      DayMark.frozen => Palette.info,
      DayMark.none => Palette.textMuted,
    };

String _nameOf(DayMark m) => switch (m) {
      DayMark.done => 'Done',
      DayMark.missed => 'Missed',
      DayMark.frozen => 'Frozen',
      DayMark.none => 'Not counted',
    };

class _Cell extends StatelessWidget {
  const _Cell({required this.day, required this.mark, required this.today});
  final DateTime day;
  final DayMark mark;
  final bool today;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${DateFormat.MMMMd().format(day)}, '
            '${_nameOf(mark).toLowerCase()}',
        excludeSemantics: true,
        child: Container(
          height: 48,
          margin: const EdgeInsets.all(2),
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: mark == DayMark.none ? null : Palette.raised,
            border: today ? Border.all(color: Palette.text, width: 1.5) : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(children: [
              Text('${day.day}',
                  style: TextStyle(
                      fontSize: 14,
                      fontFeatures: TypeScale.tabular,
                      color: mark == DayMark.none
                          ? Palette.textMuted
                          : Palette.text)),
              if (mark == DayMark.none)
                const SizedBox(height: 18)
              else
                Icon(_iconOf(mark), size: 18, color: _colorOf(mark)),
            ]),
          ),
        ),
      );
}
