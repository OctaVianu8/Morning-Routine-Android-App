import 'package:material_ui/material_ui.dart';

import 'package:provider/provider.dart';

import '../design/components.dart';
import '../screens/settings/permissions_screen.dart';
import '../services/app_state.dart';
import '../services/permission_status.dart';

/// Compact warning at the top of Today when a permission the alarm relies on
/// is missing. Hidden when the status is unknown or everything is granted.
class PermissionBanner extends StatelessWidget {
  const PermissionBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final alarms = context.watch<AppState>().alarms;
    final onlyMath = alarms.isNotEmpty && alarms.every((a) => a.math);
    return ValueListenableBuilder<PermissionReport?>(
      valueListenable: PermissionStatusService.instance.report,
      builder: (context, report, _) {
        final missing = [
          for (final i in report?.missing ?? const <PermissionItem>[])
            if (!onlyMath || i.kind != PermissionKind.camera) i,
        ];
        if (missing.isEmpty) return const SizedBox.shrink();
        final names = 'Not allowed yet: ${missing.map((i) => i.short).join(', ')}';
        final text = report!.anyCriticalMissing
            ? 'Your alarm may not ring. $names'
            : names;
        return Padding(
          padding: const EdgeInsets.only(bottom: Space.s12),
          child: Plate(
            borderColor: Palette.negative,
            chamfer: Radii.chamferSmall,
            padding: const EdgeInsets.symmetric(
                horizontal: Space.s12, vertical: Space.s12),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const PermissionsScreen())),
            child: Row(children: [
              const Icon(Icons.warning_sharp, size: 20, color: Palette.negative),
              const SizedBox(width: Space.s12),
              Expanded(
                  child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
              const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
            ]),
          ),
        );
      },
    );
  }
}
