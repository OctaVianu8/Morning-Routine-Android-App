import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/tts_service.dart';
import '../services/voice_utils.dart';

const _channel = MethodChannel('morning_glory/tts_settings');

/// Opens the system text-to-speech settings; falls back to app settings.
Future<void> openSystemTtsSettings() async {
  var ok = false;
  try {
    ok = await _channel.invokeMethod<bool>('open') ?? false;
  } catch (_) {}
  if (!ok) {
    try {
      await openAppSettings();
    } catch (_) {}
  }
}

class VoicePickerScreen extends StatefulWidget {
  const VoicePickerScreen({super.key});

  @override
  State<VoicePickerScreen> createState() => _VoicePickerScreenState();
}

class _VoicePickerScreenState extends State<VoicePickerScreen>
    with WidgetsBindingObserver {
  bool _loading = true;
  List<String> _engines = const [];
  String? _defaultEngine;
  List<VoiceGroup> _groups = const [];
  String? _playing; // "name|locale" of the row being previewed
  double? _rate;
  double? _pitch;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(TtsService.instance.stop());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the system TTS settings: engines/voices may have changed.
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final app = context.read<AppState>();
      await TtsService.instance.apply(app.settings);
      final e = await TtsService.instance.listEngines();
      final raw = await TtsService.instance.listVoices();
      if (!mounted) return;
      setState(() {
        _engines = e.engines;
        _defaultEngine = e.defaultEngine;
        _groups = groupEnglishVoices(raw);
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(TtsVoice v) async {
    final key = '${v.name}|${v.locale}';
    final app = context.read<AppState>();
    setState(() => _playing = key);
    await TtsService.instance.preview(
      TtsService.sampleText,
      voiceName: v.name,
      voiceLocale: v.locale,
      rate: _rate ?? app.settings.ttsRate,
      pitch: _pitch ?? app.settings.ttsPitch,
    );
    if (mounted && _playing == key) setState(() => _playing = null);
  }

  Future<void> _test() async {
    final app = context.read<AppState>();
    final s = app.settings;
    await TtsService.instance.preview(
      TtsService.sampleText,
      voiceName: s.ttsVoiceName,
      voiceLocale: s.ttsVoiceLocale,
      rate: _rate ?? s.ttsRate,
      pitch: _pitch ?? s.ttsPitch,
    );
  }

  Future<void> _selectEngine(String? engine) async {
    final app = context.read<AppState>();
    // Voices belong to an engine: reset the voice choice with the engine.
    app.updateSettings(app.settings.copyWith(
      ttsEngine: engine,
      clearTtsEngine: engine == null,
      clearTtsVoice: true,
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    final theme = Theme.of(context);
    final showEngines = _engines.length > 1;
    final currentEngine = st.ttsEngine ?? _defaultEngine;

    return Scaffold(
      appBar: AppBar(title: const Text('Voice')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (showEngines) ...[
            const _SectionTitle('Speech engine'),
            for (final e in _engines)
              ListTile(
                leading: Icon(e == currentEngine
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked),
                title: Text(engineLabel(e)),
                subtitle: e == _defaultEngine ? const Text('System default') : null,
                onTap: () => _selectEngine(e == _defaultEngine ? null : e),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                "For the most natural voices pick Google's engine "
                '(Speech Services by Google).',
              ),
            ),
          ],
          const _SectionTitle('Voice'),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Tap play to find a male voice you like. Offline voices '
                'are best: the alarm rings at 7 am, possibly without network.'),
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            ListTile(
              leading: Icon(st.ttsVoiceName == null
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked),
              title: const Text('System default'),
              onTap: () =>
                  app.updateSettings(st.copyWith(clearTtsVoice: true)),
            ),
            if (_groups.isEmpty)
              _EmptyState(onRetry: _load)
            else
              for (final g in _groups) ...[
                _SectionTitle(g.title),
                for (final v in g.voices) _voiceRow(v, st.ttsVoiceName,
                    st.ttsVoiceLocale, theme, app),
              ],
          ],
          const _SectionTitle('Speed and pitch'),
          _SliderRow(
            label: 'Speed',
            value: _rate ?? st.ttsRate,
            min: 0.2,
            max: 1.0,
            onChanged: (v) => setState(() => _rate = v),
            onChangeEnd: (v) => app.updateSettings(st.copyWith(ttsRate: v)),
          ),
          _SliderRow(
            label: 'Pitch',
            value: _pitch ?? st.ttsPitch,
            min: 0.5,
            max: 2.0,
            onChanged: (v) => setState(() => _pitch = v),
            onChangeEnd: (v) => app.updateSettings(st.copyWith(ttsPitch: v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.tonalIcon(
                onPressed: _test,
                icon: const Icon(Icons.play_arrow),
                label: const Text('Test'),
              ),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Get more voices'),
            subtitle: const Text('Install voice data or change the engine in '
                'the system text-to-speech settings'),
            onTap: openSystemTtsSettings,
          ),
        ],
      ),
    );
  }

  Widget _voiceRow(TtsVoice v, String? selName, String? selLocale,
      ThemeData theme, AppState app) {
    final selected = v.name == selName && v.locale == selLocale;
    final key = '${v.name}|${v.locale}';
    return ListTile(
      leading: Icon(selected
          ? Icons.radio_button_checked
          : Icons.radio_button_unchecked),
      title: Text(v.label, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _Badge(v.offline ? 'Offline' : 'Needs internet',
              good: v.offline, theme: theme),
          if (v.notInstalled) _Badge('Not downloaded', good: false, theme: theme),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Play sample',
        icon: Icon(_playing == key ? Icons.graphic_eq : Icons.play_circle_outline),
        onPressed: () => _play(v),
      ),
      onTap: () => app.updateSettings(app.settings
          .copyWith(ttsVoiceName: v.name, ttsVoiceLocale: v.locale)),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600)),
      );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.good, required this.theme});
  final String text;
  final bool good;
  final ThemeData theme;
  @override
  Widget build(BuildContext context) {
    final c = good ? theme.colorScheme.primary : theme.colorScheme.outline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        border: Border.all(color: c),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: theme.textTheme.labelSmall?.copyWith(color: c)),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.onChangeEnd,
  });
  final String label;
  final double value, min, max;
  final ValueChanged<double> onChanged, onChangeEnd;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          SizedBox(width: 56, child: Text(label)),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: 16,
              label: value.toStringAsFixed(2),
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ]),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('No English voices found. The speech engine may be '
                'missing voice data. Use "Get more voices" below to install '
                'some, then come back.'),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      );
}
