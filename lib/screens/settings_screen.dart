import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/app_settings.dart';
import '../services/alarm_scheduler.dart';
import '../widgets/voice_settings.dart';
import '../services/app_state.dart';
import '../services/briefing_service.dart';
import '../services/calendar_service.dart';
import '../services/weather_service.dart';
import '../services/reminder_service.dart';
import '../services/tts_service.dart';
import '../services/wear_service.dart';
import '../widgets/evening_reminder_settings.dart';
import 'ring_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final st = state.settings;
    void update(AppSettings s) => state.updateSettings(s);

    return ListView(
      padding: const EdgeInsets.only(bottom: Space.s32),
      children: [
        ..._group('Alarm', [
          _SliderTile(
            title: 'Pushups to stop the alarm',
            value: st.pushupTarget.toDouble(),
            min: 1,
            max: 100,
            divisions: 99,
            label: (v) => '${v.round()}',
            onChanged: (v) => update(st.copyWith(pushupTarget: v.round())),
          ),
          _SliderTile(
            title: 'Alarm volume',
            value: st.alarmVolume.clamp(0.1, 1.0),
            min: 0.1,
            max: 1.0,
            divisions: 9,
            label: (v) => '${(v * 100).round()}%',
            onChanged: (v) => update(st.copyWith(alarmVolume: v)),
          ),
          SwitchListTile(
            title: const Text('Vibrate'),
            value: st.vibrate,
            onChanged: (v) => update(st.copyWith(vibrate: v)),
          ),
        ]),
        ..._group('Escape hatch', [
          SwitchListTile(
            title: const Text('Enable escape hatch'),
            subtitle: const Text(
                "Solve math problems to stop the alarm if the camera can't see you."),
            value: st.fallbackEnabled,
            onChanged: (v) => update(st.copyWith(fallbackEnabled: v)),
          ),
          _SliderTile(
            title: 'Unlocks after',
            value: st.fallbackDelaySec.clamp(30, 300).toDouble(),
            min: 30,
            max: 300,
            divisions: 27,
            enabled: st.fallbackEnabled,
            label: (v) => '${v.round()} s',
            onChanged: (v) => update(st.copyWith(fallbackDelaySec: v.round())),
          ),
          _SliderTile(
            title: 'Math problems',
            value: st.mathProblems.clamp(1, 10).toDouble(),
            min: 1,
            max: 10,
            divisions: 9,
            enabled: st.fallbackEnabled,
            label: (v) => '${v.round()}',
            onChanged: (v) => update(st.copyWith(mathProblems: v.round())),
          ),
        ]),
        ..._group('Voice', [
          SwitchListTile(
            title: const Text('Voice enabled'),
            value: st.voiceEnabled,
            onChanged: (v) => update(st.copyWith(voiceEnabled: v)),
          ),
          SwitchListTile(
            title: const Text('Count reps aloud'),
            value: st.countAloud,
            onChanged: st.voiceEnabled
                ? (v) => update(st.copyWith(countAloud: v))
                : null,
          ),
          SwitchListTile(
            title: const Text('Read remaining habits after alarm'),
            subtitle: st.briefingEnabled
                ? const Text('The morning briefing replaces this while it is on.')
                : null,
            value: st.speakHabitsAfterAlarm,
            onChanged: st.voiceEnabled && !st.briefingEnabled
                ? (v) => update(st.copyWith(speakHabitsAfterAlarm: v))
                : null,
          ),
          const VoiceSettingsTile(),
          ListTile(
            title: const Text('Test voice'),
            onTap: () => TtsService.instance
                .speak('Good morning! Time to do ${st.pushupTarget} pushups.'),
          ),
        ]),
        const EveningReminderSettings(),
        ..._group('Morning briefing', [const _BriefingSettings()]),
        ..._group('Smart watch', [const _WatchSettings()]),
        ..._group('Permissions', [
          ListTile(
            leading: const Icon(Icons.verified_user_sharp),
            title: const Text('Check alarm permissions'),
            subtitle:
                const Text('Notifications, exact alarms and full-screen alerts'),
            onTap: () async {
              await AlarmScheduler.instance.requestPermissions();
              await ReminderService.instance.requestPermissions();
            },
          ),
          ListTile(
            leading: const Icon(Icons.battery_alert_sharp),
            title: const Text('Battery optimisation'),
            subtitle: const Text(
                'On some phones (Xiaomi, Huawei, Samsung, OnePlus...) disable battery '
                'optimisation for this app so alarms ring reliably.'),
            isThreeLine: true,
            trailing: TextButton(
              onPressed: openAppSettings,
              child: const Text('Open'),
            ),
          ),
        ]),
        ..._group('Practice', [
          ListTile(
            leading: const Icon(Icons.fitness_center_sharp),
            title: const Text('Practice pushups'),
            subtitle: const Text('Try the camera counter without an alarm'),
            trailing: const Icon(Icons.chevron_right_sharp),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const RingScreen(alarmId: -1, practice: true))),
          ),
        ]),
      ],
    );
  }
}

/// Rows with a hairline between each pair (inside one group only).
List<Widget> _divided(List<Widget> rows) => [
      for (var i = 0; i < rows.length; i++) ...[
        if (i > 0)
          const Divider(indent: Space.gutter, endIndent: Space.gutter),
        rows[i],
      ],
    ];

/// A section header followed by its divided rows.
List<Widget> _group(String title, List<Widget> rows) =>
    [SectionHeader(title), ..._divided(rows)];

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

class _WatchSettings extends StatefulWidget {
  const _WatchSettings();

  @override
  State<_WatchSettings> createState() => _WatchSettingsState();
}

class _WatchSettingsState extends State<_WatchSettings> with WidgetsBindingObserver {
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

/// Slider that keeps a local value while dragging and commits on release.
class _SliderTile extends StatefulWidget {
  const _SliderTile({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.onChanged,
    this.enabled = true,
  });

  final String title;
  final double value, min, max;
  final int divisions;
  final bool enabled;
  final String Function(double) label;
  final ValueChanged<double> onChanged;

  @override
  State<_SliderTile> createState() => _SliderTileState();
}

class _SliderTileState extends State<_SliderTile> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final v = _drag ?? widget.value;
    final fg = widget.enabled ? Palette.text : Palette.textMuted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          Space.gutter, Space.s12, Space.gutter, Space.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(widget.title,
                      style: TextStyle(fontSize: 16, color: fg))),
              Text(widget.label(v),
                  style: TypeScale.section.copyWith(
                      fontSize: 20,
                      color: fg,
                      fontFeatures: TypeScale.tabular)),
            ],
          ),
          Slider(
            value: v.clamp(widget.min, widget.max),
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            onChanged: widget.enabled ? (x) => setState(() => _drag = x) : null,
            onChangeEnd: (x) {
              widget.onChanged(x);
              setState(() => _drag = null);
            },
          ),
        ],
      ),
    );
  }
}

class _BriefingSettings extends StatefulWidget {
  const _BriefingSettings();

  @override
  State<_BriefingSettings> createState() => _BriefingSettingsState();
}

class _BriefingSettingsState extends State<_BriefingSettings> {
  late final TextEditingController _name;
  late final TextEditingController _city;
  final _nameFocus = FocusNode();
  bool _looking = false;

  @override
  void initState() {
    super.initState();
    final st = context.read<AppState>().settings;
    _name = TextEditingController(text: st.userName);
    _city = TextEditingController(text: st.city);
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus) _saveName();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _city.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _saveName() {
    final app = context.read<AppState>();
    final v = _name.text.trim();
    if (v != app.settings.userName) app.updateSettings(app.settings.copyWith(userName: v));
  }

  Future<void> _lookUp() async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final text = _city.text.trim();
    if (text.isEmpty) {
      app.updateSettings(app.settings.copyWith(clearCity: true));
      return;
    }
    setState(() => _looking = true);
    final r = await WeatherService.instance.geocode(text);
    if (!mounted) return;
    setState(() => _looking = false);
    if (r == null) {
      messenger.showSnackBar(
          const SnackBar(content: Text("City not found (or you're offline)")));
      return;
    }
    app.updateSettings(app.settings
        .copyWith(city: text, cityLat: r.lat, cityLon: r.lon, cityLabel: r.label));
  }

  Future<void> _setCalendar(bool on) async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    if (on && !await CalendarService.instance.connect(messenger)) return;
    app.updateSettings(app.settings.copyWith(briefingCalendar: on));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    return Column(
      children: _divided([
        SwitchListTile(
          title: const Text('Speak a briefing after the alarm'),
          subtitle: const Text('Date, weather, calendar, habits and streak.'),
          value: st.briefingEnabled,
          onChanged: (v) => app.updateSettings(st.copyWith(briefingEnabled: v)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: Space.gutter, vertical: Space.s12),
          child: TextField(
            controller: _name,
            focusNode: _nameFocus,
            enabled: st.briefingEnabled,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Your name'),
            onSubmitted: (_) => _saveName(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: Space.gutter, vertical: Space.s12),
          child: TextField(
            controller: _city,
            enabled: st.briefingEnabled,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              labelText: 'City for weather',
              helperText: st.cityLabel.isEmpty ? null : st.cityLabel,
              suffixIcon: _looking
                  ? const Padding(
                      padding: EdgeInsets.all(Space.s12),
                      child: DelayedLoader())
                  : TextButton(onPressed: _lookUp, child: const Text('Look up')),
            ),
            onSubmitted: (_) => _lookUp(),
          ),
        ),
        SwitchListTile(
          title: const Text('Include weather'),
          subtitle: const Text('Sends only your city name and its coordinates to Open-Meteo.'),
          value: st.briefingWeather,
          onChanged: st.briefingEnabled
              ? (v) => app.updateSettings(st.copyWith(briefingWeather: v))
              : null,
        ),
        SwitchListTile(
          title: const Text('Include calendar events'),
          subtitle: const Text('Read on the phone only; never uploaded.'),
          value: st.briefingCalendar,
          onChanged: st.briefingEnabled ? _setCalendar : null,
        ),
        ListTile(
          title: const Text('Play briefing now'),
          onTap: () => unawaited(BriefingService.instance.speak(app)),
        ),
      ]),
    );
  }
}
