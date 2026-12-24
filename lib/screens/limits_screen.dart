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
import 'history_settings_screen.dart';
import 'notes_screen.dart';
import 'review_screen.dart';
import 'shield_screen.dart';
import 'usage_screen.dart';
import 'blocker_consent_screen.dart';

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

  Future<void> _setScrollCheck(bool on) async {
    await HabitRunner.instance.setScrollCheck(on);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final on = _serviceOn;
    final usage = _usage;
    void open(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    void addLimit() => addLimitSheet(context);
    // Beside the day's total once there are limits; a labelled button before.
    final plus = app.limits.isEmpty
        ? null
        : Tooltip(
            message: 'Add limit',
            child: on == true
                ? FilledButton(
                    style: _plusStyle,
                    onPressed: addLimit,
                    child: const Icon(Icons.add_sharp,
                        size: 24, semanticLabel: 'Add limit'))
                : OutlinedButton(
                    style: _plusStyle,
                    onPressed: addLimit,
                    child: const Icon(Icons.add_sharp,
                        size: 24, semanticLabel: 'Add limit')),
          );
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
                          "Turn on PushBack's accessibility service so it can count your time and block what you limit."),
                      const SizedBox(height: Space.s16),
                      FilledButton(
                          onPressed: () => turnOnBlocker(context),
                          child: const Text('Turn on')),
                    ]),
              ),
            ),
          if (on != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                  Space.gutter, on ? 0 : Space.s16, Space.gutter, 0),
              child: Row(children: [
                Expanded(
                  child: !on
                      ? const SizedBox.shrink()
                      : usage != null
                          ? StatBlock(
                              value: durationText(Duration(
                                  seconds: usage.apps.values
                                      .fold(0, (a, b) => a + b))),
                              label: _history == false
                                  ? 'in your limits today'
                                  : 'on your phone today',
                            )
                          : _usageFailed
                              ? const SizedBox.shrink()
                              : const Skeleton(height: 64),
                ),
                if (plus != null) ...[const SizedBox(width: Space.s16), plus],
              ]),
            ),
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
                onTap: () => editLimit(context, l),
              ),
            ),
          if (app.limits.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s16, Space.gutter, 0),
              child: on == true
                  ? FilledButton.icon(
                      onPressed: addLimit,
                      icon: const Icon(Icons.add_sharp),
                      label: const Text('Add limit'))
                  : OutlinedButton.icon(
                      onPressed: addLimit,
                      icon: const Icon(Icons.add_sharp),
                      label: const Text('Add limit')),
            ),
          const SectionHeader('Usage'),
          if (on == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, 0, Space.gutter, Space.s8),
              child: SideBySide(
                _UsageTile(
                  title: 'Websites',
                  icon: Icons.language_sharp,
                  top: _top(app.limits, sites: true),
                  onTap: () => open(const UsageScreen(sites: true)),
                ),
                _UsageTile(
                  title: 'Apps',
                  icon: Icons.apps_sharp,
                  top: _top(app.limits, sites: false),
                  onTap: () => open(const UsageScreen(sites: false)),
                ),
              ),
            ),
          RowGroup(children: [
            NavRow(
              title: 'Weekly review',
              icon: Icons.insights_sharp,
              tint: Topic.time,
              onTap: () => open(const ReviewScreen()),
            ),
            NavRow(
              title: 'History',
              value: switch (_history) {
                null => null,
                true => '30 days',
                false => 'Off',
              },
              icon: Icons.history_sharp,
              tint: Topic.time,
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const HistorySettingsScreen()));
                if (mounted) await _refresh();
              },
            ),
          ]),
          const SectionHeader('When you get stuck'),
          RowGroup(children: [
            NavRow(
              title: 'Shield',
              subtitle: 'Ready-made website blocker',
              badge: switch (_shield?.shield.rules.on) {
                null => null,
                true => const Tag('On', good: true),
                false => const Tag('Off'),
              },
              icon: Icons.shield_sharp,
              tint: Topic.guard,
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const ShieldScreen()));
                if (mounted) await _refresh();
              },
            ),
            if (on == true)
              SwitchRow(
                leading:
                    const IconTile(Icons.swipe_vertical_sharp, Topic.guard),
                title: 'Notice doomscrolling',
                subtitle: 'After 5 minutes of scrolling in social apps or YouTube',
                value: _scrollCheck ?? true,
                enabled: _scrollCheck != null,
                onChanged: _setScrollCheck,
              ),
            NavRow(
              title: 'Notes when blocked',
              icon: Icons.edit_note_sharp,
              tint: Topic.words,
              onTap: () => open(const NotesScreen(forBlock: true)),
            ),
          ]),
        ]),
      ],
    );
  }

  /// What was used most today, or null.
  ({String? package, String name, int seconds})? _top(List<AppLimit> limits,
      {required bool sites}) {
    final all = sites ? _usage?.sites : _usage?.apps;
    final top = all?.entries
        .where((e) =>
            e.value > 0 && listable(e.key, _labels, limits, sites: sites))
        .fold<MapEntry<String, int>?>(
            null, (a, b) => a == null || b.value > a.value ? b : a);
    if (top == null) return null;
    return (
      package: sites ? null : top.key,
      name: _labels[top.key] ?? top.key,
      seconds: top.value
    );
  }
}

const _plusStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(56, 56)),
    padding: WidgetStatePropertyAll(EdgeInsets.zero));

/// Half a row: what was used most today, and the way to the whole list.
class _UsageTile extends StatelessWidget {
  const _UsageTile(
      {required this.title,
      required this.icon,
      required this.top,
      required this.onTap});

  final String title;
  final IconData icon;
  final ({String? package, String name, int seconds})? top;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final top = this.top;
    return Plate(
      onTap: onTap,
      padding: const EdgeInsets.all(Space.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconTile(icon, Topic.time),
          const SizedBox(width: Space.s8),
          Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge)),
          const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
        ]),
        const SizedBox(height: Space.s8),
        if (top == null)
          Text('Nothing yet today', style: small)
        else ...[
          Row(children: [
            if (top.package != null) ...[
              AppIcon(top.package!, size: 16),
              const SizedBox(width: Space.s4),
            ],
            Expanded(
                child: Text(top.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small?.copyWith(color: Palette.text))),
          ]),
          Text('Most used · ${durationText(Duration(seconds: top.seconds))}',
              style: small),
        ],
      ]),
    );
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
    // Short enough to stand beside the bar.
    final beside = !isLargeText(context) &&
        s != null &&
        minutes > 0 &&
        opens == null &&
        s.minutesToday(minutes) == minutes;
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
                    Text('$label · $rules', style: small),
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
              Row(children: [
                Expanded(
                  child: ExcludeSemantics(
                    child: LinearProgressIndicator(
                        value: (s.usedSeconds / (s.minutesToday(minutes) * 60))
                            .clamp(0.0, 1.0),
                        minHeight: Space.s8,
                        color: color),
                  ),
                ),
                if (beside) ...[
                  const SizedBox(width: Space.s12),
                  Text(used, style: small),
                ],
              ]),
            ],
            if (used.isNotEmpty && !beside) ...[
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
