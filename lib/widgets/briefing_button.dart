import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../services/briefing_service.dart';

/// The one Play/Stop briefing control, used on Today and in Settings so both
/// look and behave the same (review: a separate, always-visible grey Stop
/// circle looked disabled and had a small target).
class BriefingPlayButton extends StatelessWidget {
  const BriefingPlayButton({super.key, this.label = 'Play briefing'});

  final String label;

  @override
  Widget build(BuildContext context) {
    final briefing = BriefingService.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: briefing.playing,
      builder: (context, playing, _) => FilledButton.icon(
        onPressed: playing
            ? briefing.stop
            : () => briefing.speak(context.read<AppState>()),
        icon: Icon(playing ? Icons.stop_sharp : Icons.play_arrow_sharp),
        label: Text(playing ? 'Stop' : label),
      ),
    );
  }
}
