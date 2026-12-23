import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/app_icon.dart';
import '../widgets/limit_sheets.dart';

/// Whether [target] may be listed: apps without a launcher icon are system
/// screens, which can't be limited and only have code names.
bool listable(String target, Map<String, String> labels, List<AppLimit> limits,
        {required bool sites}) =>
    sites ||
    labels.isEmpty ||
    labels.containsKey(target) ||
    limits.any((l) => l.coversApp(target));

/// Day / 7 days.
class DaysButton extends StatelessWidget {
  const DaysButton({super.key, required this.days, required this.onChanged});
  final int days;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 1, label: Text('Day')),
          ButtonSegment(value: 7, label: Text('7 days')),
        ],
        selected: {days},
        onSelectionChanged: (v) => onChanged(v.first),
      );
}

/// Time per website or per app, longest first. Tapping one limits it.
class UsageScreen extends StatefulWidget {
  const UsageScreen({super.key, required this.sites, this.days = 1});
  final bool sites;
  final int days;

  @override
  State<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends State<UsageScreen> with WidgetsBindingObserver {
  late int _days = widget.days;
  Usage? _usage;
  Map<String, String> _labels = {};
  bool _history = true;
  bool _failed = false;
  bool _showShort = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final runner = HabitRunner.instance;
    final usage = await runner.usage(_days);
    final history = await runner.historyEnabled();
    final apps = await runner.launchableApps();
    if (!mounted || request != _request) return;
    setState(() {
      _usage = usage;
      _failed = usage == null;
      _history = history ?? true;
      _labels = {for (final a in apps) a.package: a.label};
    });
  }

  Widget _row(List<AppLimit> limits, String target, int seconds, int longest) {
    final sites = widget.sites;
    final label = sites ? target : _labels[target] ?? target;
    final inLimits = [
      for (final l in limits)
        if (sites ? l.coversSite(target) : l.coversApp(target)) l,
    ];
    final small = Theme.of(context).textTheme.bodySmall;
    return InkWell(
      onTap: () => inLimits.isEmpty
          ? limitTargetSheet(context,
              package: sites ? null : target,
              site: sites ? target : null,
              label: label)
          : limitSheet(context, inLimits.first),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: Space.gutter, vertical: Space.s12),
        child: Row(children: [
          sites
              ? const AppIcon.site(size: 32)
              : AppIcon(target, size: 32),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Space.s12,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.bodyLarge),
                    Text(durationText(Duration(seconds: seconds)),
                        style: TypeScale.value),
                  ],
                ),
                const SizedBox(height: Space.s8),
                ExcludeSemantics(
                  child: LinearProgressIndicator(
                      value: seconds / longest,
                      minHeight: Space.s4,
                      color: Palette.textMuted),
                ),
                if (inLimits.isNotEmpty) ...[
                  const SizedBox(height: Space.s4),
                  Text('in ${inLimits.map((l) => l.name).join(', ')}',
                      style: small),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.s16),
          // One width for both, so the bars can be compared.
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(44),
            child: Align(
              alignment: Alignment.centerRight,
              child: inLimits.isEmpty
                  ? Text('Limit',
                      style: TypeScale.button, semanticsLabel: 'Limit $label')
                  : const Icon(Icons.chevron_right_sharp,
                      color: Palette.textMuted),
            ),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final limits = context.watch<AppState>().limits;
    final usage = _usage;
    final all = [
      ...?(widget.sites ? usage?.sites : usage?.apps)?.entries.where((e) =>
          e.value > 0 &&
          listable(e.key, _labels, limits, sites: widget.sites)),
    ]..sort((a, b) => b.value.compareTo(a.value));
    final short = all.where((e) => e.value < 60).length;
    final rows = _showShort || short == all.length
        ? all
        : all.sublist(0, all.length - short);

    Widget note(String text) => Padding(
        padding: const EdgeInsets.all(Space.gutter),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Palette.textSecondary)));

    return Scaffold(
      body: CollapsingPage(
        title: widget.sites ? 'Websites' : 'Apps',
        slivers: [
          SliverList.list(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, 0, Space.gutter, Space.s8),
              child: DaysButton(
                days: _days,
                onChanged: (v) {
                  setState(() {
                    _days = v;
                    _usage = null;
                    _failed = false;
                  });
                  _load();
                },
              ),
            ),
            if (_failed) ...[
              note("Couldn't read your usage."),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ] else if (usage == null)
              const Padding(
                  padding: EdgeInsets.all(Space.gutter),
                  child: Skeleton(height: 96))
            else ...[
              if (!_history)
                note(
                    'History is off: only ${widget.sites ? 'websites' : 'apps'} in a limit are counted.')
              else if (all.isEmpty)
                note('No ${widget.sites ? 'websites' : 'apps'} counted yet.'),
              for (final e in rows)
                _row(limits, e.key, e.value, all.first.value),
              if (rows.length < all.length)
                TextButton(
                    onPressed: () => setState(() => _showShort = true),
                    child: Text('Show $short under a minute')),
              if (!widget.sites && all.isNotEmpty)
                note(
                    'System screens are left out here, but count in your total.'),
            ],
          ]),
        ],
      ),
    );
  }
}
