import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../services/habit_runner.dart';

/// On Today while MorningGlory is still installed next to PushBack.
class OldAppBanner extends StatefulWidget {
  const OldAppBanner({super.key});

  @override
  State<OldAppBanner> createState() => _OldAppBannerState();
}

class _OldAppBannerState extends State<OldAppBanner> {
  late final AppLifecycleListener _life;
  bool _there = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _look);
    unawaited(_look());
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final there = await HabitRunner.instance.oldApp();
    if (mounted && there != _there) setState(() => _there = there);
  }

  @override
  Widget build(BuildContext context) {
    if (!_there) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s12),
      child: Plate(
        borderColor: Palette.negative,
        chamfer: Radii.chamferSmall,
        padding: const EdgeInsets.all(Space.s12),
        onTap: HabitRunner.instance.openOldAppInfo,
        child: Row(children: [
          const Icon(Icons.warning_sharp, size: 20, color: Palette.negative),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Text(
                'MorningGlory is still installed, so both apps will ring. '
                'Once your data is here, tap to uninstall it.',
                style: Theme.of(context).textTheme.bodyMedium),
          ),
          const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
        ]),
      ),
    );
  }
}
