import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../services/app_state.dart';
import '../../services/calendar_service.dart';
import '../../services/tts_service.dart';
import '../../services/weather_service.dart';
import '../../widgets/briefing_button.dart';
import '../../widgets/voice_settings.dart';

/// Settings → Voice & briefing.
class VoiceBriefingScreen extends StatelessWidget {
  const VoiceBriefingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    return Scaffold(
      body: CollapsingPage(title: 'Voice & briefing', slivers: [
        SliverList(
          delegate: SliverChildListDelegate([
            RowGroup(children: [
              SwitchRow(
                title: 'Voice enabled',
                value: st.voiceEnabled,
                onChanged: (v) => app.updateSettings(st.copyWith(voiceEnabled: v)),
              ),
              SwitchRow(
                title: 'Count reps aloud',
                value: st.countAloud,
                enabled: st.voiceEnabled,
                onChanged: (v) => app.updateSettings(st.copyWith(countAloud: v)),
              ),
              const VoiceSettingsTile(),
              ActionRow(
                title: 'Test voice',
                onTap: () => TtsService.instance
                    .speak('Good morning! Time to do ${st.pushupTarget} pushups.'),
              ),
            ]),
            const SectionHeader('Morning briefing'),
            const _BriefingSettings(),
          ]),
        ),
      ]),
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RowGroup(children: [
          SwitchRow(
            title: 'Speak a briefing after the alarm',
            subtitle: 'Date, weather, calendar, habits and streak.',
            value: st.briefingEnabled,
            onChanged: (v) => app.updateSettings(st.copyWith(briefingEnabled: v)),
          ),
          SwitchRow(
            indent: Space.s16,
            title: 'Read remaining habits after alarm',
            subtitle: st.briefingEnabled
                ? 'The morning briefing replaces this while it is on.'
                : null,
            value: st.speakHabitsAfterAlarm,
            enabled: st.voiceEnabled && !st.briefingEnabled,
            onChanged: (v) =>
                app.updateSettings(st.copyWith(speakHabitsAfterAlarm: v)),
          ),
          SwitchRow(
            title: 'Include weather',
            subtitle: 'Sends only your city name and its coordinates to Open-Meteo.',
            value: st.briefingWeather,
            enabled: st.briefingEnabled,
            onChanged: (v) => app.updateSettings(st.copyWith(briefingWeather: v)),
          ),
          SwitchRow(
            title: 'Include calendar events',
            subtitle: 'Read on the phone only; never uploaded.',
            value: st.briefingCalendar,
            enabled: st.briefingEnabled,
            onChanged: _setCalendar,
          ),
        ]),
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
        const Padding(
          padding: EdgeInsets.symmetric(
              horizontal: Space.gutter, vertical: Space.s8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: BriefingPlayButton(label: 'Play briefing now'),
          ),
        ),
      ],
    );
  }
}
