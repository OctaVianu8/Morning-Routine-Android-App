import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/rows.dart';
import '../screens/voice_picker_screen.dart';
import '../services/app_state.dart';
import '../services/tts_service.dart';
import '../services/voice_utils.dart';

/// "Voice" row (current voice on the right) that opens the voice picker.
class VoiceSettingsTile extends StatefulWidget {
  const VoiceSettingsTile({super.key});

  @override
  State<VoiceSettingsTile> createState() => _VoiceSettingsTileState();
}

class _VoiceSettingsTileState extends State<VoiceSettingsTile> {
  List<Object?> _raw = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final raw = await TtsService.instance.listVoices();
      if (mounted) setState(() => _raw = raw);
    } catch (e) {
      debugPrint('VoiceSettingsTile: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>().settings;
    final name = st.ttsVoiceName;
    final current = name == null
        ? 'System default'
        : friendlyVoiceLabel(name, st.ttsVoiceLocale ?? 'en-US', _raw);
    return NavRow(
      title: 'Voice',
      subtitle: current,
      onTap: () async {
        await Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const VoicePickerScreen()));
        unawaited(_load());
      },
    );
  }
}
