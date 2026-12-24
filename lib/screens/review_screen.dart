import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/habit.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../services/weekly_review.dart';
import '../widgets/limit_sheets.dart';
import '../widgets/usage_chart.dart';
import 'gym_screen.dart';

/// A week, the last seven days at first, and one thing worth changing.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key});

  /// Whether one is on the navigator, so a notification tap adds no second one.
  static bool showing = false;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  /// This week first.
  List<WeekStats?> _weeks = const [];
  int _ago = 0;
  Map<String, String> _labels = {};
  bool _history = true;
  bool _loading = true;
  bool _applied = false;

  @override
  void initState() {
    super.initState();
    ReviewScreen.showing = true;
    _load();
  }

  @override
  void dispose() {
    ReviewScreen.showing = false;
    super.dispose();
  }

  Future<void> _load() async {
    final runner = HabitRunner.instance;
    final weeks = await Future.wait(
        [for (var i = 0; i < keptWeeks; i++) runner.weekly(i)]);
    final apps = await runner.launchableApps();
    final history = await runner.historyEnabled();
    if (!mounted) return;
    setState(() {
      _weeks = weeks;
      _labels = {for (final a in apps) a.package: a.label};
      _history = history ?? true;
      _loading = false;
    });
  }

  Future<void> _apply(Suggestion s) async {
    final app = context.read<AppState>();
    final text = '${s.limit.name}: ${s.preset.name}';
    if (s.before != null) {
      if (await requestLimitChange(context, s.limit.id, s.limit, text) &&
          mounted) {
        setState(() => _applied = true);
      }
      return;
    }
    app.upsertLimit(s.limit);
    setState(() => _applied = true);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text),
        persist: false,
        action: SnackBarAction(
            label: 'Undo',
            onPressed: () => app.deleteLimit(s.limit.id)),
      ));
  }

  static String _times(int n) => n == 1 ? 'once' : '$n times';

  String _dayName(DateTime d) => formatShortDate(d);

  List<Widget> _habits(AppState app) {
    final now = DateTime.now();
    final days = habitDays(
        now: now,
        since: app.firstRecordedDay,
        requiredOn: app.requiredIds,
        isDone: app.isDone);
    if (days.isEmpty) return const [Text('No habit history yet.')];
    final done = days.fold(0, (a, d) => a + d.done);
    final total = days.fold(0, (a, d) => a + d.total);
    final extremes = bestAndWorst(days, now);
    String line(HabitDay d) => '${_dayName(d.day)}, ${d.done} of ${d.total}';
    return [
      Text('$done of $total done'),
      if (days.length < 7)
        Text('Only ${days.length} ${days.length == 1 ? 'day' : 'days'} of history so far.'),
      if (extremes != null) ...[
        Text('Best day: ${line(extremes.best)}'),
        Text('Worst day: ${line(extremes.worst)}'),
      ],
    ];
  }

  List<Widget> _time(Map<String, int> now, Map<String, int>? before,
      int days, int beforeDays, String Function(String) label) {
    final sorted = now.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    String perDay(int seconds, int days) =>
        durationText(Duration(seconds: seconds ~/ days));
    return [
      if (sorted.isEmpty) const Text('Nothing counted.'),
      for (final e in sorted.take(5))
        Padding(
          padding: const EdgeInsets.only(bottom: Space.s8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label(e.key)),
            Text(
                [
                  durationText(Duration(seconds: e.value)),
                  if (before != null)
                    before[e.key] == null
                        ? 'not counted the week before'
                        : '${perDay(e.value, days)} a day, was ${perDay(before[e.key]!, beforeDays)}',
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
    ];
  }

  Widget _suggestion(AppState app, WeekStats week) {
    final s = _applied
        ? null
        : suggest(
            week: week,
            limits: app.limits,
            presets: app.limitPresets,
            installed: _labels);
    if (s == null) {
      return _applied ? const Text('Done.') : const Text('Nothing to change.');
    }
    final name = s.limit.name;
    final why = s.before != null
        ? 'You opened $name bored ${_times(week.reasons[s.limit.id]!['bored']!)}.'
        : '$name took ${durationText(Duration(seconds: week.apps[s.limit.packages.first]!))} this week.';
    return Plate(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(why),
        const SizedBox(height: Space.s12),
        FilledButton(
          onPressed: () => _apply(s),
          child: Text(
              s.before == null
                  ? 'Limit $name: ${s.preset.name}'
                  : 'Switch $name to ${s.preset.name}',
              textAlign: TextAlign.center),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final week = _weeks.elementAtOrNull(_ago);
    final before = _weeks.elementAtOrNull(_ago + 1);
    final compare = week != null && comparable(week, before);
    const header = EdgeInsets.only(top: Space.s24, bottom: Space.s8);
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly review')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, 0, Space.gutter, Space.s32),
        children: [
          const SectionHeader('Habits', padding: header),
          ..._habits(app),
          if (app.enabledHabits.any((h) => h.id == Habit.gymId))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(app.gymWeekText),
              trailing: const Icon(Icons.chevron_right_sharp,
                  color: Palette.textMuted),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const GymScreen())),
            ),
          if (_loading)
            const Padding(
                padding: EdgeInsets.only(top: Space.s24),
                child: Skeleton(height: 96))
          else if (_weeks.first == null) ...[
            const SizedBox(height: Space.s24),
            const Text("Couldn't read your usage."),
          ] else ...[
            const SectionHeader('Time', padding: header),
            UsageChart(
                weeks: _weeks,
                ago: _ago,
                onWeek: (ago) => setState(() => _ago = ago)),
          ],
          if (week != null && week.days > 0) ...[
            const SizedBox(height: Space.s16),
            if (week.days < 7)
              Text('Only ${week.days} ${week.days == 1 ? 'day' : 'days'} of usage data${_ago == 0 ? ' so far' : ''}.'),
            if (!compare) const Text('No comparable week before yet.'),
            if (!_history)
              const Text('History is off: only limited apps and sites count.'),
            const SectionHeader('Apps', padding: header),
            ..._time(week.apps, compare ? before!.apps : null, week.days,
                before?.days ?? 0, (p) => _labels[p] ?? p),
            const SectionHeader('Websites', padding: header),
            ..._time(week.sites, compare ? before!.sites : null, week.days,
                before?.days ?? 0, (s) => s),
            const SectionHeader('Extra time', padding: header),
            Text(week.earns == 0
                ? 'No pushups for extra time.'
                : '${week.earns * earnPushups} pushups for extra time'),
            const SectionHeader('Why you opened', padding: header),
            Text(switch (topReason(week)) {
              null => 'No reasons recorded yet.',
              final r => 'Most often: ${whyReasons[r]}',
            }),
            // Advice is about now, not about an old week.
            if (_ago == 0) ...[
              const SectionHeader('Suggestion', padding: header),
              _suggestion(app, week),
            ],
          ],
        ],
      ),
    );
  }
}
