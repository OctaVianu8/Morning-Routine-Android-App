import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/limit_sheets.dart';
import 'notes_screen.dart';
import 'review_screen.dart';

/// Limits, time left and where the time went. Android does all the counting;
/// this asks again every [refreshEvery] while it can be seen.
class LimitsScreen extends StatefulWidget {
  const LimitsScreen({super.key, this.active = true});

  /// Whether this tab is the one shown.
  final bool active;

  static const refreshEvery = Duration(seconds: 15);

  @override
  State<LimitsScreen> createState() => _LimitsScreenState();
}

class _LimitsScreenState extends State<LimitsScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _resumed = true;
  bool? _serviceOn; // null until the first answer
  bool? _history;
  bool? _scrollCheck;
  Map<String, LimitStatus>? _status;
  Usage? _usage;
  Map<String, String> _labels = {};
  int _days = 1;
  bool _usageFailed = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = WidgetsBinding.instance.lifecycleState;
    _resumed = s == null || s == AppLifecycleState.resumed;
    _poll();
  }

  @override
  void didUpdateWidget(LimitsScreen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _poll();
  }

  // Runs when AppState changes, so an edit shows its effect at once.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer != null) _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _poll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void _poll() {
    if (!widget.active || !_resumed) {
      _timer?.cancel();
      _timer = null;
    } else if (_timer == null) {
      _refresh();
      _timer = Timer.periodic(LimitsScreen.refreshEvery, (_) {
        if (ModalRoute.of(context)?.isCurrent ?? true) _refresh();
      });
    }
  }

  Future<void> _refresh() async {
    context.read<AppState>().applyDueLimits(); // left open past midnight
    final request = ++_request;
    final runner = HabitRunner.instance;
    final on = await runner.blockerEnabled();
    final history = await runner.historyEnabled();
    final scrollCheck = await runner.scrollCheck();
    final status = on ? await runner.limitStatus() : null;
    final usage = on ? await runner.usage(_days) : null;
    if (_labels.isEmpty) {
      final apps = await runner.launchableApps();
      _labels = {for (final a in apps) a.package: a.label};
    }
    if (!mounted || request != _request) return;
    setState(() {
      _serviceOn = on;
      _history = history;
      _scrollCheck = scrollCheck;
      _status = status;
      _usage = usage;
      _usageFailed = on && (usage == null || status == null);
    });
  }

  void _setDays(int days) {
    setState(() {
      _days = days;
      _usage = null;
      _usageFailed = false;
    });
    _refresh();
  }

  Future<void> _setHistory(bool on) async {
    await HabitRunner.instance.setHistoryEnabled(on);
    await _refresh();
  }

  Future<void> _setScrollCheck(bool on) async {
    await HabitRunner.instance.setScrollCheck(on);
    await _refresh();
  }

  Future<void> _deleteHistory() async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete history?'),
        content: const Text(
            "Removes app and website history. Today's limit counts stay."),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              style: TextButton.styleFrom(foregroundColor: Palette.negative),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final deleted = await HabitRunner.instance.deleteUsage();
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(
              deleted ? 'History deleted' : "Couldn't delete history")));
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final on = _serviceOn;
    final usage = _usage;
    void addLimit() => addLimitSheet(context);
    void open(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    final add = on == true
        ? FilledButton.icon(
            onPressed: addLimit,
            icon: const Icon(Icons.add_sharp),
            label: const Text('Add limit'))
        : OutlinedButton.icon(
            onPressed: addLimit,
            icon: const Icon(Icons.add_sharp),
            label: const Text('Add limit'));
    const gutter = EdgeInsets.symmetric(horizontal: Space.gutter);

    Widget note(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.s8, Space.gutter, Space.s8),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Palette.textSecondary)));

    return CollapsingPage(
      title: 'Limits',
      slivers: [
        SliverList.list(children: [
          if (on == null)
            const Padding(padding: gutter, child: Skeleton(height: 96)),
          if (on == false)
            Padding(
              padding: gutter,
              child: Plate(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Limits are off', style: TypeScale.section),
                      const SizedBox(height: Space.s8),
                      const Text(
                          "Turn on MorningGlory's accessibility service so it can count your time and block what you limit."),
                      const SizedBox(height: Space.s16),
                      FilledButton(
                          onPressed: HabitRunner.instance.openBlockerSettings,
                          child: const Text('Turn on')),
                    ]),
              ),
            ),
          if (on == true && usage != null)
            Padding(
              padding: gutter,
              child: StatBlock(
                value: durationText(Duration(
                    seconds: usage.apps.values.fold(0, (a, b) => a + b))),
                label: [
                  _history == false ? 'in your limits' : 'on your phone',
                  _days == 1 ? 'today' : 'in the last 7 days',
                ].join(' '),
              ),
            ),
          if (app.limitsDamaged)
            note(
                "Your saved limits couldn't be read. The last working ones still apply until you save a limit here."),
          if (app.limits.isEmpty && !app.limitsDamaged)
            note(
                'No limits yet. A limit gives apps and websites one shared daily budget.'),
          for (final l in app.limits)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s12, Space.gutter, 0),
              child: _LimitPlate(
                limit: l,
                label: limitLabel(l, app.limitPresets),
                onCancel: () => app.cancelPendingLimit(l.id),
                status: on == true ? (_status?[l.id]) : null,
                onTap: () => limitSheet(context, l),
              ),
            ),
          Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s16, Space.gutter, 0),
              child: add),
          const SizedBox(height: Space.s8),
          ActionRow(
            title: 'Weekly review',
            icon: Icons.insights_sharp,
            onTap: () => open(const ReviewScreen()),
          ),
          ActionRow(
            title: 'Notes when blocked',
            icon: Icons.edit_note_sharp,
            onTap: () => open(const NotesScreen(forBlock: true)),
          ),
          if (on == true) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s24, Space.gutter, 0),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Day')),
                  ButtonSegment(value: 7, label: Text('7 days')),
                ],
                selected: {_days},
                onSelectionChanged: (v) => _setDays(v.first),
              ),
            ),
            if (_usageFailed)
              note("Couldn't read your usage. Trying again shortly.")
            else if (usage == null)
              const Padding(
                  padding: EdgeInsets.all(Space.gutter),
                  child: Skeleton(height: 96))
            else ...[
              const SectionHeader('Websites'),
              if (usage.sites.values.every((s) => s <= 0))
                note(_history == false
                    ? 'History is off: only sites in a limit are counted.'
                    : 'No websites counted yet.'),
              ..._rows(app.limits, usage.sites, sites: true),
              const SectionHeader('Apps'),
              if (usage.apps.values.every((s) => s <= 0))
                note('No apps counted yet.'),
              ..._rows(app.limits, usage.apps, sites: false),
            ],
          ],
          if (on == true) ...[
            const SectionHeader('Doomscrolling'),
            SwitchRow(
              title: 'Notice doomscrolling',
              subtitle:
                  'Asks if you want to stop after 5 minutes of scrolling in social apps or YouTube.',
              value: _scrollCheck ?? true,
              enabled: _scrollCheck != null,
              onChanged: _setScrollCheck,
            ),
          ],
          const SectionHeader('History'),
          SwitchRow(
            title: 'Keep history',
            subtitle:
                'Only site names and times are kept, for 30 days, only on this phone. Private tabs may be counted too.',
            value: _history ?? true,
            enabled: _history != null,
            onChanged: _setHistory,
          ),
          ActionRow(
            title: 'Delete history',
            icon: Icons.delete_sharp,
            destructive: true,
            onTap: _deleteHistory,
          ),
        ]),
      ],
    );
  }

  List<Widget> _rows(List<AppLimit> limits, Map<String, int> seconds,
      {required bool sites}) {
    final sorted = seconds.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final e in sorted)
        () {
          final label = sites ? e.key : _labels[e.key] ?? e.key;
          final names = [
            for (final l in limits)
              if (sites ? l.coversSite(e.key) : l.coversApp(e.key)) l.name,
          ];
          // Apps without a launcher icon are system screens: never blockable.
          final canLimit =
              sites || _labels.isEmpty || _labels.containsKey(e.key);
          return Padding(
            padding: const EdgeInsets.fromLTRB(
                Space.gutter, Space.s8, Space.s8, Space.s8),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label,
                          style: Theme.of(context).textTheme.bodyLarge),
                      Text(
                          [
                            durationText(Duration(seconds: e.value)),
                            if (names.isNotEmpty) 'in ${names.join(', ')}',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall),
                    ]),
              ),
              if (names.isEmpty && canLimit)
                TextButton(
                  onPressed: () => limitTargetSheet(context,
                      package: sites ? null : e.key,
                      site: sites ? e.key : null,
                      label: label),
                  child: Text('Limit', semanticsLabel: 'Limit $label'),
                ),
            ]),
          );
        }(),
    ];
  }
}

class _LimitPlate extends StatelessWidget {
  const _LimitPlate(
      {required this.limit,
      required this.label,
      required this.status,
      required this.onTap,
      required this.onCancel});

  final AppLimit limit;
  final String label;
  final VoidCallback onCancel;

  /// Null when there are no numbers to show.
  final LimitStatus? status;
  final VoidCallback onTap;

  String _state(BuildContext context, LimitStatus s) {
    final until = s.blockedUntil;
    final left = s.secondsLeft;
    return switch (s.blocked) {
      'always' => 'always blocked',
      'hours' => until == null
          ? 'blocked now'
          : 'blocked to ${formatClockOf(context, until)}',
      'minutes' => 'no time left',
      'opens' => 'no opens left',
      _ => left == null ? 'open now' : '${(left / 60).ceil()} min left',
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = status;
    final minutes = limit.minutes ?? 0;
    final opens = limit.opens;
    final small = Theme.of(context).textTheme.bodySmall;
    final apps = limit.packages.length;
    final targets = [
      if (apps == 1) 'app',
      if (apps > 1) '$apps apps',
      ...limit.sites,
    ].join(' + ');
    final rules = rulesText(context,
        minutes: limit.minutes,
        opens: opens,
        hours: limit.hours,
        asksWhy: limit.asksWhy);

    return Plate(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Space.s12,
            children: [
              Text(limit.name, style: TypeScale.section),
              if (s != null) Text(_state(context, s), style: TypeScale.value),
            ],
          ),
          Text(label, style: small),
          Text(targets, style: small),
          if (s == null) Text(rules, style: small),
          if (s != null && minutes > 0) ...[
            const SizedBox(height: Space.s8),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                  value: (s.usedSeconds / (s.minutesToday(minutes) * 60)).clamp(0.0, 1.0),
                  minHeight: Space.s8),
            ),
            const SizedBox(height: Space.s4),
            Text('${s.usedSeconds ~/ 60} / ${s.minutesToday(minutes)} min', style: small),
          ],
          if (s != null && opens != null)
            Text('${(opens - s.opens).clamp(0, opens)} of $opens opens left',
                style: small),
          if (limit.pending != null)
            Row(children: [
              Expanded(child: Text(pendingText(context, limit), style: small)),
              TextButton(
                  onPressed: onCancel,
                  child: Text('Cancel',
                      semanticsLabel: 'Cancel the change to ${limit.name}')),
            ]),
        ],
      ),
    );
  }
}
