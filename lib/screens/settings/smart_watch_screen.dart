import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../services/app_state.dart';
import '../../services/time_format.dart';
import '../../services/wear_service.dart';
import 'wake_history_screen.dart';
import 'watch_install_screen.dart';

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

/// "Today", "Yesterday" or a short date; with the clock time.
String _whenText(BuildContext context, DateTime at, {bool lower = false}) {
  final now = DateTime.now();
  final diff = DateTime(now.year, now.month, now.day)
      .difference(DateTime(at.year, at.month, at.day))
      .inDays;
  var day = diff == 0
      ? 'Today'
      : diff == 1
          ? 'Yesterday'
          : formatShortDate(at);
  if (lower && diff <= 1) day = day.toLowerCase();
  return '$day ${formatClockOf(context, at)}';
}

/// Settings -> Smart watch: connection, dry run and the last wake signal.
/// The per-night history lives on its own screen (it is data, not a setting).
class SmartWatchSettingsScreen extends StatefulWidget {
  const SmartWatchSettingsScreen({super.key});

  @override
  State<SmartWatchSettingsScreen> createState() => _SmartWatchState();
}

class _SmartWatchState extends State<SmartWatchSettingsScreen>
    with WidgetsBindingObserver {
  WearStatus? _status;
  int _nightCount = 0;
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
    setState(() => _nightCount = n.length);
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
    return '${_whenText(context, at)} \u2014 ${describeWakeResult(s.lastWakeResult)}';
  }

  String _lastWake(WearStatus s) {
    final at = s.lastEarlyWakeAt;
    if (at == null) return '';
    final why = s.lastEarlyWakeReason.isEmpty ? '' : ' (${s.lastEarlyWakeReason})';
    return 'Last early wake: ${_whenText(context, at, lower: true)}$why';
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
              Space.gutter, 0, Space.gutter, Space.s12),
          child: Text('Watch app $name \u2014 up to date',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Palette.positive)),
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
              subtitle: const Text('Tap to see how to update it'),
              onTap: _openInstall,
            ),
          ),
        );
    }
  }

  void _openInstall() => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const WatchInstallScreen()));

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
          : 'Watch app not found';
      final d = describeWatchState(s);
      if (d.isNotEmpty) lines.add(d);
      final w = _lastWake(s);
      if (w.isNotEmpty) lines.add(w);
    }
    final app = context.watch<AppState>();
    return Scaffold(
      body: CollapsingPage(
        title: 'Smart watch',
        slivers: [
          SliverToBoxAdapter(
            child: RowGroup(children: [
              Column(children: [
                ListTile(
                  leading: Icon(s?.watchReachable == true
                      ? Icons.watch_sharp
                      : Icons.watch_off_sharp),
                  title: Text(title),
                  subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
                  trailing: _loading ? const DelayedLoader() : null,
                  onTap: _refresh,
                ),
                if (s != null) _versionRow(context, s),
              ]),
              NavRow(
                icon: Icons.install_mobile_sharp,
                title: 'Install the watch app',
                onTap: _openInstall,
              ),
              ActionRow(
                icon: Icons.wifi_tethering_sharp,
                title: 'Test connection',
                subtitle: 'The watch vibrates and answers',
                trailing: _pinging ? const DelayedLoader() : null,
                onTap: _pinging ? null : _ping,
              ),
              SwitchRow(
                title: 'Dry run (record only)',
                subtitle:
                    'The watch records when it would have woken you; the alarm rings at the normal time.',
                value: app.settings.smartWakeDryRun,
                onChanged: (v) => app
                    .updateSettings(app.settings.copyWith(smartWakeDryRun: v)),
              ),
              ListTile(
                title: const Text('Last wake signal'),
                subtitle: Text(s == null ? '' : _lastSignal(s)),
              ),
              NavRow(
                icon: Icons.bedtime_sharp,
                title: 'Wake history',
                value: _nightCount == 0
                    ? null
                    : '$_nightCount${nbsp}night${_nightCount == 1 ? '' : 's'}',
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const WakeHistoryScreen()));
                  if (mounted) unawaited(_loadNights());
                },
              ),
            ]),
          ),
        ],
      ),
    );
  }
}
