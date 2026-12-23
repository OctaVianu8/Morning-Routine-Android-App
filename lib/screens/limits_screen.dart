import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../models/shield.dart';
import '../services/app_state.dart';
import '../services/due_changes.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/app_icon.dart';
import '../widgets/limit_sheets.dart';
import 'notes_screen.dart';
import 'review_screen.dart';
import 'shield_screen.dart';
import 'usage_screen.dart';

/// Limits, time left and the way to where the time went. Android does all the counting;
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
  ShieldState? _shield;
  bool _autoTime = true;
  Map<String, LimitStatus>? _status;
  Usage? _usage;
  Map<String, String> _labels = {};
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
    final request = ++_request;
    // Also here: the app may be left open past midnight.
    final due = await applyDueChanges(context.read<AppState>());
    final runner = HabitRunner.instance;
    final on = await runner.blockerEnabled();
    final history = await runner.historyEnabled();
    final scrollCheck = await runner.scrollCheck();
    final status = on ? await runner.limitStatus() : null;
    final usage = on ? await runner.usage(1) : null;
    if (_labels.isEmpty) {
      final apps = await runner.launchableApps();
      _labels = {for (final a in apps) a.package: a.label};
    }
    if (!mounted || request != _request) return;
    setState(() {
      _serviceOn = on;
      _history = history;
      _scrollCheck = scrollCheck;
      _shield = due.shield;
      _autoTime = due.autoTime;
      _status = status;
      _usage = usage;
      _usageFailed = on && (usage == null || status == null);
    });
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
                label: _history == false
                    ? 'in your limits today'
                    : 'on your phone today',
              ),
            )
          else if (on == true && !_usageFailed)
            const Padding(padding: gutter, child: Skeleton(height: 64)),
          if (_usageFailed)
            note("Couldn't read your usage. Trying again shortly."),
          if (app.limitsDamaged)
            note(
                "Your saved limits couldn't be read. The last working ones still apply until you save a limit here."),
          if (app.limits.isEmpty && !app.limitsDamaged)
            note(
                'No limits yet. A limit gives apps and websites one shared daily budget.'),
          if (!_autoTime &&
              (app.limits.any((l) => l.pending != null) ||
                  _shield?.shield.next != null))
            note(
                'Waiting changes only apply while your phone sets the date and time automatically.'),
          for (final l in byUrgency(app.limits, on == true ? _status : null))
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s12, Space.gutter, 0),
              child: _LimitPlate(
                key: ValueKey(l.id),
                targets: targetsText(l.packages, l.sites, _labels),
                limit: l,
                label: limitLabel(l, app.limitPresets),
                onCancel: () => app.cancelPendingLimit(l.id),
                status: on == true ? (_status?[l.id]) : null,
                others: on == true
                    ? blockedByOthers(l, app.limits, _status)
                    : const [],
                labels: _labels,
                onTap: () => limitSheet(context, l),
              ),
            ),
          Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s16, Space.gutter, 0),
              child: add),
          const SectionHeader('Usage'),
          RowGroup(children: [
            if (on == true) ...[
              NavRow(
                title: 'Websites',
                subtitle: _top(app.limits, sites: true),
                icon: Icons.language_sharp,
                onTap: () => open(const UsageScreen(sites: true)),
              ),
              NavRow(
                title: 'Apps',
                subtitle: _top(app.limits, sites: false),
                icon: Icons.apps_sharp,
                onTap: () => open(const UsageScreen(sites: false)),
              ),
            ],
            NavRow(
              title: 'Weekly review',
              icon: Icons.insights_sharp,
              onTap: () => open(const ReviewScreen()),
            ),
          ]),
          const SectionHeader('When you get stuck'),
          NavRow(
            title: 'Shield',
            subtitle: 'Ready-made website blocker',
            value: switch (_shield?.shield.rules.on) {
              null => null,
              true => 'On',
              false => 'Off',
            },
            icon: Icons.shield_sharp,
            onTap: () async {
              await Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const ShieldScreen()));
              if (mounted) await _refresh();
            },
          ),
          if (on == true)
            SwitchRow(
              title: 'Notice doomscrolling',
              subtitle:
                  'Asks if you want to stop after 5 minutes of scrolling in social apps or YouTube.',
              value: _scrollCheck ?? true,
              enabled: _scrollCheck != null,
              onChanged: _setScrollCheck,
            ),
          NavRow(
            title: 'Notes when blocked',
            icon: Icons.edit_note_sharp,
            onTap: () => open(const NotesScreen(forBlock: true)),
          ),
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

  /// "Most: YouTube, 59 min"
  String? _top(List<AppLimit> limits, {required bool sites}) {
    final all = sites ? _usage?.sites : _usage?.apps;
    final top = all?.entries
        .where((e) =>
            e.value > 0 && listable(e.key, _labels, limits, sites: sites))
        .fold<MapEntry<String, int>?>(
            null, (a, b) => a == null || b.value > a.value ? b : a);
    if (top == null) return null;
    return 'Most: ${_labels[top.key] ?? top.key}, '
        '${durationText(Duration(seconds: top.value))}';
  }
}

class _LimitPlate extends StatelessWidget {
  const _LimitPlate(
      {super.key,
      required this.limit,
      required this.targets,
      required this.label,
      required this.status,
      required this.others,
      required this.labels,
      required this.onTap,
      required this.onCancel});

  final AppLimit limit;
  final String label;
  final String targets;
  final VoidCallback onCancel;

  /// Null when there are no numbers to show.
  final LimitStatus? status;
  final List<OtherBlock> others;
  final Map<String, String> labels;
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

  String _other(BuildContext context, OtherBlock b) => b.all
      ? 'Because of ${b.by.name}'
      : '${targetsText(b.targets, const [], labels)}: ${_state(context, b.status)}'
          ' ${b.status.blocked == 'minutes' || b.status.blocked == 'opens' ? 'in' : 'by'} ${b.by.name}';

  @override
  Widget build(BuildContext context) {
    final s = status;
    final whole = others.where((b) => b.all).firstOrNull;
    final minutes = limit.minutes ?? 0;
    final opens = limit.opens;
    final small = Theme.of(context).textTheme.bodySmall;
    final rules = rulesText(context,
        minutes: limit.minutes,
        opens: opens,
        hours: limit.hours,
        asksWhy: limit.asksWhy);

    final (color, icon) = s == null
        ? (Palette.textSecondary, null)
        : s.blocked != null || whole != null
            ? (Palette.negative, Icons.lock_sharp)
            : s.runningLow(limit)
                ? (Palette.caution, Icons.hourglass_bottom_sharp)
                : (Palette.positive, Icons.check_sharp);
    final used = [
      if (s != null && minutes > 0)
        [
          '${s.usedSeconds ~/ 60} of ${s.minutesToday(minutes)} min used',
          if (s.minutesToday(minutes) > minutes)
            '${s.minutesToday(minutes) - minutes} earned',
        ].join(', '),
      if (s != null && opens != null)
        '${(opens - s.opens).clamp(0, opens)} of $opens opens left',
    ].join(' · ');

    return Semantics(
      hint: 'Opens this limit',
      child: Plate(
        onTap: onTap,
        padding: EdgeInsets.fromLTRB(Space.s16, Space.s16, Space.s16,
            limit.pending == null ? Space.s16 : Space.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.s12,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  // A few are enough to recognise it.
                  for (final p in limit.packages.take(3)) ...[
                    AppIcon(p),
                    const SizedBox(width: Space.s4),
                  ],
                  if (limit.packages.isEmpty) ...[
                    const AppIcon.site(),
                    const SizedBox(width: Space.s4),
                  ],
                  const SizedBox(width: Space.s4),
                  Flexible(child: Text(limit.name, style: TypeScale.section)),
                ]),
                if (s != null)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 18, color: color),
                    const SizedBox(width: Space.s4),
                    Flexible(
                      child: Text(_state(context, whole?.status ?? s),
                          style: TypeScale.value.copyWith(color: color)),
                    ),
                  ]),
              ],
            ),
            Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: small),
                    Text(rules, style: small),
                    // A limit named after its only target says it already.
                    if (targets != limit.name)
                      Text(targets,
                          style: small,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
            ]),
            if (s != null && minutes > 0) ...[
              const SizedBox(height: Space.s8),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                    value: (s.usedSeconds / (s.minutesToday(minutes) * 60))
                        .clamp(0.0, 1.0),
                    minHeight: Space.s8,
                    color: color),
              ),
            ],
            if (used.isNotEmpty) ...[
              const SizedBox(height: Space.s4),
              Text(used, style: small),
            ],
            for (final b in whole == null ? others : [whole])
              Padding(
                padding: const EdgeInsets.only(top: Space.s8),
                child: Row(children: [
                  const Icon(Icons.lock_sharp,
                      size: 18, color: Palette.negative),
                  const SizedBox(width: Space.s8),
                  Expanded(
                      child: Text(_other(context, b),
                          style: small?.copyWith(color: Palette.negative))),
                ]),
              ),
            if (limit.pending != null)
              Row(children: [
                const Icon(Icons.schedule_sharp, size: 18, color: Palette.info),
                const SizedBox(width: Space.s8),
                Expanded(
                    child: Text(pendingText(context, limit),
                        style: small?.copyWith(color: Palette.info))),
                TextButton(
                    onPressed: onCancel,
                    child: Text('Cancel',
                        semanticsLabel: 'Cancel the change to ${limit.name}')),
              ]),
          ],
        ),
      ),
    );
  }
}
