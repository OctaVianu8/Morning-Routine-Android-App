import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/briefing_service.dart';
import '../services/tts_service.dart';

/// The one Play/Stop briefing control, used on Today and in Settings so both
/// look and behave the same (review: a separate, always-visible grey Stop
/// circle looked disabled and had a small target).
class BriefingPlayButton extends StatefulWidget {
  const BriefingPlayButton({super.key, this.label = 'Play briefing', this.expand = false});

  final String label;

  /// Fill the available width (Today) or size to content (Settings).
  final bool expand;

  @override
  State<BriefingPlayButton> createState() => _BriefingPlayButtonState();
}

class _BriefingPlayButtonState extends State<BriefingPlayButton> {
  bool _playing = false;

  Future<void> _toggle() async {
    if (_playing) {
      await TtsService.instance.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }
    setState(() => _playing = true);
    try {
      await BriefingService.instance.speak(context.read<AppState>());
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final button = FilledButton.icon(
      onPressed: _toggle,
      icon: Icon(_playing ? Icons.stop_sharp : Icons.play_arrow_sharp),
      label: Text(_playing ? 'Stop' : widget.label),
    );
    return widget.expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
