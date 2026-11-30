import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../services/app_state.dart';
import '../services/permission_status.dart';
import '../services/time_format.dart';
import 'settings/alarm_dismissal_screen.dart';
import 'settings/permissions_screen.dart';
import 'settings/reminders_screen.dart';
import 'settings/smart_watch_screen.dart';
import 'settings/voice_briefing_screen.dart';

/// The Settings tab: a short list of sections, each opening its own screen.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  void _open(BuildContext context, Widget screen) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppState>().settings;
    return CollapsingPage(title: 'Settings', slivers: [
      SliverToBoxAdapter(
        child: RowGroup(children: [
          NavRow(
            icon: Icons.alarm_sharp,
            title: 'Alarm & dismissal',
            value: '${st.pushupTarget}',
            onTap: () => _open(context, const AlarmDismissalScreen()),
          ),
          NavRow(
            icon: Icons.record_voice_over_sharp,
            title: 'Voice & briefing',
            onTap: () => _open(context, const VoiceBriefingScreen()),
          ),
          NavRow(
            icon: Icons.notifications_sharp,
            title: 'Reminders',
            value: st.eveningReminderEnabled
                ? formatMinutesOfDay(context, st.eveningReminderMinutes)
                : 'Off',
            onTap: () => _open(context, const RemindersScreen()),
          ),
          NavRow(
            icon: Icons.watch_sharp,
            title: 'Smart watch',
            onTap: () => _open(context, const SmartWatchSettingsScreen()),
          ),
          ValueListenableBuilder<PermissionReport?>(
            valueListenable: PermissionStatusService.instance.report,
            builder: (context, report, _) => NavRow(
              icon: Icons.verified_user_sharp,
              title: 'Permissions & reliability',
              badge: report == null
                  ? null
                  : Tag(report.summary, danger: !report.allGranted),
              onTap: () => _open(context, const PermissionsScreen()),
            ),
          ),
        ]),
      ),
    ]);
  }
}
