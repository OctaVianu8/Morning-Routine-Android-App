import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../services/app_state.dart';
import '../../services/wear_service.dart';

// Moved verbatim from settings_screen.dart; to be redesigned into the
// Smart watch sub-screen + Wake history screen.

/// Describes the latest watch state as one line, e.g.
/// "Monitoring, 42 min of data, battery 63%". Pure for testing.
String describeWatchState(WearStatus s) {
  final parts = <String>[];
  switch (s.state) {
    case 'idle':
      parts.add('Idle');
    case 'scheduled':
      parts.add('Waiting for the wake window');
    case 'monitoring':
      parts.add('Monitoring');
      if (s.epochs > 0) parts.add('${s.epochs} min of data');
    case 'woke':
      parts.add('Woke you early');
    case 'finished':
      parts.add('Finished');
    case 'no_permission':
      parts.add('Needs body sensor permission on the watch');
    default:
      return '';
  }
  if (s.battery > 0) parts.add('battery ${s.battery}%');
  return parts.join(', ');
}

class WatchSettingsSection extends StatefulWidget {
  const WatchSettingsSection({super.key});

  @override
  State<WatchSettingsSection> createState() => _WatchSettingsState();
}

class _WatchSettingsState extends State<WatchSettingsSection> with WidgetsBindingObserver {
  WearStatus? _status;
  List<WearNight> _nights = const [];
  bool _loading = true;
  bool _pinging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_loadNights());
  }

  Future<void> _loadNights() async {
    final n = await WearService.instance.history();
    if (!mounted) return;
    setState(() => _nights = n.take(7).toList());
  }

  Future<void> _clear() async {
    await WearService.instance.clearHistory();
    await _loadNights();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    unawaited(_loadNights());
    final st = await WearService.instance.status();
    if (!mounted) return;
    setState(() {
      _status = st;
      _loading = false;
    });
  }

  Future<void> _ping() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _pinging = true);
    final ok = await WearService.instance.ping();
    if (!mounted) return;
    setState(() => _pinging = false);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
          content: Text(ok ? 'Watch answered' : 'No answer from the watch')));
    unawaited(_refresh());
  }

  String _lastSignal(WearStatus s) {
    final at = s.lastWakeMsgAt;
    if (at == null) return 'No wake signal received yet';
    final now = DateTime.now();
    final diff = DateTime(now.year, now.month, now.day)
        .difference(DateTime(at.year, at.month, at.day))
        .inDays;
    final when = diff == 0
        ? 'Today'
        : diff == 1
            ? 'Yesterday'
            : DateFormat('EEE d MMM', 'en_US').format(at);
    final time = TimeOfDay.fromDateTime(at).format(context);
    return 'Last wake signal: $when $time \u2014 ${describeWakeResult(s.lastWakeResult)}';
  }

  String _lastWake(WearStatus s) {
    final at = s.lastEarlyWakeAt;
    if (at == null) return '';
    final now = DateTime.now();
    final day = DateTime(at.year, at.month, at.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    final when = diff == 0
        ? 'today'
        : diff == 1
            ? 'yesterday'
            : DateFormat('EEE d MMM', 'en_US').format(at);
    final time = TimeOfDay.fromDateTime(at).format(context);
    final why = s.lastEarlyWakeReason.isEmpty ? '' : ' (${s.lastEarlyWakeReason})';
    return 'Last early wake: $when $time$why';
  }

  Widget _versionRow(BuildContext context, WearStatus s) {
    final state = watchVersionState(
      watchReachable: s.watchReachable,
      everConnected: s.hasWatchStatus,
      versionCode: s.watchVersionCode,
    );
    switch (state) {
      case WatchVersionState.unknownNoWatch:
        return const SizedBox.shrink();
      case WatchVersionState.upToDate:
        final name = s.watchVersionName.isEmpty
            ? kLatestWatchVersionName
            : s.watchVersionName;
        return Padding(
          padding: const EdgeInsets.fromLTRB(
              Space.s64 + Space.s8, 0, Space.gutter, Space.s12),
          child: Text('Watch app $name \u2014 up to date',
              style: const TextStyle(
                  fontSize: 12,
                  color: Palette.textSecondary,
                  fontFeatures: TypeScale.tabular)),
        );
      case WatchVersionState.outdated:
        final installed = s.watchVersionName.isNotEmpty
            ? s.watchVersionName
            : '1.2.0 or older';
        return Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: Space.gutter, vertical: Space.s8),
          child: Plate(
            padding: EdgeInsets.zero,
            borderColor: Palette.negative,
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.system_update_alt_sharp,
                  color: Palette.negative),
              title: Text(
                  'Watch app outdated (installed: $installed, latest: $kLatestWatchVersionName)'),
              subtitle: const Text(
                  'Install the new MorningGlory-wear.apk \u2014 see wear/README.md'),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    final String title;
    final lines = <String>[];
    if (s == null) {
      title = 'Checking watch\u2026';
    } else {
      title = s.watchReachable
          ? (s.watchName.isEmpty ? 'Watch connected' : '${s.watchName} connected')
          : 'Watch app not found \u2014 see wear/README.md';
      final d = describeWatchState(s);
      if (d.isNotEmpty) lines.add(d);
      final w = _lastWake(s);
      if (w.isNotEmpty) lines.add(w);
      lines.add(_lastSignal(s));
    }
    final app = context.watch<AppState>();
    return Column(children: [
      ..._divided([
        SwitchListTile(
          secondary: const Icon(Icons.science_sharp),
          title: const Text('Dry run (record only)'),
          subtitle: const Text(
              'The watch records when it would have woken you; the alarm rings at the normal time.'),
          value: app.settings.smartWakeDryRun,
          onChanged: (v) =>
              app.updateSettings(app.settings.copyWith(smartWakeDryRun: v)),
        ),
        Column(children: [
          ListTile(
            leading: Icon(s?.watchReachable == true
                ? Icons.watch_sharp
                : Icons.watch_off_sharp),
            title: Text(title),
            subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
            isThreeLine: lines.length > 1,
            trailing: _loading ? const DelayedLoader() : null,
            onTap: _refresh,
          ),
          if (s != null) _versionRow(context, s),
        ]),
        ListTile(
          leading: const Icon(Icons.wifi_tethering_sharp),
          title: const Text('Test connection'),
          subtitle: const Text('The watch vibrates and answers'),
          trailing: _pinging ? const DelayedLoader() : null,
          onTap: _pinging ? null : _ping,
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
                Space.gutter, Space.s16, Space.gutter, Space.s8),
            child: Text('Recent nights',
                style: TextStyle(
                    fontFamily: TypeScale.display,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: Palette.textSecondary)),
          ),
          if (_nights.isEmpty)
            const ListTile(title: Text('No nights recorded yet'))
          else
            ..._divided([for (final n in _nights) _NightTile(night: n)]),
        ]),
      ]),
      if (_nights.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s8),
          child: Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _clear,
              icon: const Icon(Icons.delete_sharp),
              label: const Text('Clear history'),
            ),
          ),
        ),
    ]);
  }
}

class _NightTile extends StatelessWidget {
  const _NightTile({required this.night});
  final WearNight night;

  static const _barWidth = 4.0;
  static const _barHeight = 12.0;

  static Color _color(String c) => switch (c) {
        'm' => Palette.accent,
        'h' => Palette.textSecondary,
        'M' => Palette.text,
        _ => Palette.hairline,
      };

  @override
  Widget build(BuildContext context) {
    final t = night.alarmTime;
    final date = DateFormat('EEE d MMM', 'en_US').format(t);
    final time = TimeOfDay.fromDateTime(t).format(context);
    final summary = summarizeTrace(night.trace);
    const body = TextStyle(
        fontSize: 14,
        color: Palette.textSecondary,
        fontFeatures: TypeScale.tabular);
    const small = TextStyle(
        fontSize: 12,
        color: Palette.textMuted,
        fontFeatures: TypeScale.tabular);
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: Space.gutter, vertical: Space.s12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            '$date \u00b7 alarm $time, ${night.windowMinutes} min window'
            '${night.dryRun ? ' (dry run)' : ''}',
            style: body.copyWith(
                color: Palette.text, fontWeight: FontWeight.w600)),
        Text(describeNight(night), style: body),
        if (summary.isNotEmpty) Text(summary, style: small),
        if (night.trace.isNotEmpty) ...[
          const SizedBox(height: Space.s8),
          Wrap(spacing: 2, runSpacing: 2, children: [
            for (final c in night.trace.split(''))
              Container(width: _barWidth, height: _barHeight, color: _color(c)),
          ]),
          const SizedBox(height: Space.s8),
          Wrap(spacing: Space.s12, runSpacing: Space.s4, children: [
            for (final e in const [
              ('.', 'still'),
              ('m', 'movement'),
              ('h', 'raised heart rate'),
              ('M', 'both'),
            ])
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: _barWidth, height: _barHeight, color: _color(e.$1)),
                const SizedBox(width: Space.s4),
                Text(e.$2, style: small),
              ]),
          ]),
        ],
      ]),
    );
  }
}


List<Widget> _divided(List<Widget> rows) => [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0) const Divider(indent: Space.gutter, endIndent: Space.gutter),
        rows[i],
      ],
    ];

/// Settings → Smart watch sub-screen. (Stub: filled in by the watch redesign.)
class SmartWatchSettingsScreen extends StatelessWidget {
  const SmartWatchSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: CollapsingPage(
          title: 'Smart watch',
          slivers: [SliverToBoxAdapter(child: WatchSettingsSection())],
        ),
      );
}
