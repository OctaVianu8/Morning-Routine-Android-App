import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../services/weekly_review.dart';

/// Time in apps, one bar per day, a week at a time.
class UsageChart extends StatefulWidget {
  const UsageChart({super.key});

  /// Full weeks Android keeps.
  static const weeks = 4;

  @override
  State<UsageChart> createState() => _UsageChartState();
}

class _UsageChartState extends State<UsageChart> {
  final _weeks = <int, WeekStats?>{};
  int _ago = 0;
  int? _picked;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < UsageChart.weeks; i++) {
      HabitRunner.instance.weekly(i).then((w) {
        if (mounted) setState(() => _weeks[i] = w);
      });
    }
  }

  void _move(int weeks) => setState(() {
        _ago += weeks;
        _picked = null;
      });

  static String _time(int seconds) => durationText(Duration(seconds: seconds));

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    DateTime day(int i) =>
        DateTime(now.year, now.month, now.day - 7 * _ago - 6 + i);
    final week = _weeks[_ago];
    final before = _weeks[_ago + 1];
    final perDay = week != null && week.perDay.length == 7
        ? week.perDay
        : List<int?>.filled(7, null);
    final average =
        week == null ? null : dailyAverage(week, endsToday: _ago == 0);
    final averageBefore = week != null && comparable(week, before)
        ? dailyAverage(before!, endsToday: false)
        : null;
    final most = perDay.nonNulls.fold(1, max);
    final last = perDay.lastIndexWhere((s) => s != null);
    final picked = _picked ?? (last < 0 ? null : last);

    String change(int now, int before) {
      final minutes = (now - before).abs() ~/ 60;
      if (minutes == 0) return 'Same as the week before';
      return '${_time(minutes * 60)} a day ${now < before ? 'less' : 'more'} than the week before';
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(
          tooltip: 'Earlier week',
          onPressed: _ago < UsageChart.weeks - 1 ? () => _move(1) : null,
          icon: const Icon(Icons.chevron_left_sharp),
        ),
        Expanded(
            child: Text(
                '${formatShortDate(day(0))} – ${formatShortDate(day(6))}',
                textAlign: TextAlign.center,
                style: tt.bodyMedium)),
        IconButton(
          tooltip: 'Later week',
          onPressed: _ago > 0 ? () => _move(-1) : null,
          icon: const Icon(Icons.chevron_right_sharp),
        ),
      ]),
      const SizedBox(height: Space.s8),
      if (average == null)
        const Text('No usage recorded this week.')
      else ...[
        Text('${_time(average)} a day', style: TypeScale.section),
        if (averageBefore != null)
          Text(change(average, averageBefore),
              style: tt.bodySmall?.copyWith(color: Palette.textSecondary)),
      ],
      const SizedBox(height: Space.s16),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Semantics(
              button: true,
              selected: picked == i,
              label: _caption(day(i), perDay[i]),
              excludeSemantics: true,
              onTap: () => setState(() => _picked = i),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _picked = i),
                child: Column(children: [
                  SizedBox(
                    height: 120,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: perDay[i] == null
                          ? Text('–',
                              style: tt.bodySmall
                                  ?.copyWith(color: Palette.textMuted))
                          : Container(
                              width: 24,
                              // A sliver stays visible: a little is not nothing.
                              height: max(2, 120 * perDay[i]! / most),
                              color: picked == i
                                  ? Palette.text
                                  : Palette.textMuted),
                    ),
                  ),
                  Container(height: 1, color: Palette.hairline),
                  const SizedBox(height: Space.s4),
                  Text(
                      const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][day(i).weekday - 1],
                      style: tt.labelSmall?.copyWith(
                          color: picked == i
                              ? Palette.text
                              : Palette.textMuted)),
                ]),
              ),
            ),
          ),
      ]),
      const SizedBox(height: Space.s8),
      if (picked != null)
        Text(_caption(day(picked), perDay[picked]),
            textAlign: TextAlign.center,
            style: tt.bodyMedium?.copyWith(fontFeatures: TypeScale.tabular)),
    ]);
  }

  static String _caption(DateTime day, int? seconds) =>
      '${formatShortDate(day)}: ${seconds == null ? 'no data' : _time(seconds)}';
}
