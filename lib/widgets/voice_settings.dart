import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../screens/voice_picker_screen.dart';
import '../services/app_state.dart';
import '../services/voice_utils.dart';

/// "Voice: <current>" tile that opens the voice picker.
class VoiceSettingsTile extends StatelessWidget {
  const VoiceSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>().settings;
    final name = st.ttsVoiceName;
    final current = name == null
        ? 'System default'
        : voiceLabel(name, st.ttsVoiceLocale ?? 'en-US');
    return ListTile(
      leading: const Icon(Icons.record_voice_over_outlined),
      title: Text('Voice: $current', maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: const Text('Pick a more natural voice, speed and pitch'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const VoicePickerScreen())),
    );
  }
}
