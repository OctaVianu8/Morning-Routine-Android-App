import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../services/app_state.dart';
import '../services/backup_service.dart';
import '../services/permission_status.dart';
import '../services/time_format.dart';
import '../services/social/social_service.dart';
import 'settings/account_screen.dart';
import 'settings/alarm_dismissal_screen.dart';
import 'settings/backup_screen.dart';
import 'settings/break_screen.dart';
import 'settings/features_screen.dart';
import 'settings/help_screen.dart';
import 'settings/permissions_screen.dart';
import 'settings/reminders_screen.dart';
import 'settings/smart_watch_screen.dart';
import 'settings/voice_briefing_screen.dart';
import 'settings/whats_new_screen.dart';
import 'settings/privacy_screen.dart';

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
          ValueListenableBuilder<SocialProfile?>(
            valueListenable: SocialService.instance.profile,
            builder: (context, p, _) => NavRow(
              icon: Icons.person_sharp,
              tint: Topic.you,
              title: 'Account',
              value: p?.displayName ?? 'Not signed in',
              onTap: () => _open(context, const AccountScreen()),
            ),
          ),
          ListenableBuilder(
            listenable: BackupService.instance,
            builder: (context, _) => NavRow(
              icon: Icons.backup_sharp,
              tint: Topic.you,
              title: 'Backup',
              value: backupSummary(context, BackupService.instance),
              onTap: () => _open(context, const BackupScreen()),
            ),
          ),
          NavRow(
            icon: Icons.alarm_sharp,
            tint: Topic.wake,
            title: 'Alarm & dismissal',
            value:
                '${st.pushupTarget} ${st.pushupTarget == 1 ? 'pushup' : 'pushups'}',
            onTap: () => _open(context, const AlarmDismissalScreen()),
          ),
          NavRow(
            icon: Icons.record_voice_over_sharp,
            tint: Topic.words,
            title: 'Voice & briefing',
            onTap: () => _open(context, const VoiceBriefingScreen()),
          ),
          NavRow(
            icon: Icons.notifications_sharp,
            tint: Topic.wake,
            title: 'Reminders',
            value: st.eveningReminderEnabled
                ? formatMinutesOfDay(context, st.eveningReminderMinutes)
                : 'Off',
            onTap: () => _open(context, const RemindersScreen()),
          ),
          NavRow(
            icon: Icons.pause_sharp,
            tint: Topic.you,
            title: 'Take a break',
            value: switch (context.watch<AppState>().currentBreak) {
              final b? => 'Until ${formatNearDay(b.to)}',
              null => null,
            },
            onTap: () => _open(context, const BreakScreen()),
          ),
          NavRow(
            icon: Icons.watch_sharp,
            tint: Topic.wake,
            title: 'Smart watch',
            onTap: () => _open(context, const SmartWatchSettingsScreen()),
          ),
          ValueListenableBuilder<PermissionReport?>(
            valueListenable: PermissionStatusService.instance.report,
            builder: (context, report, _) => NavRow(
              icon: Icons.verified_user_sharp,
              tint: Topic.guard,
              title: 'Permissions & reliability',
              badge: report == null
                  ? null
                  : Tag(report.summary, danger: !report.allGranted, good: report.allGranted),
              onTap: () => _open(context, const PermissionsScreen()),
            ),
          ),
          NavRow(
            icon: Icons.privacy_tip_sharp,
            tint: Topic.guard,
            title: 'Privacy',
            onTap: () => _open(context, const PrivacyScreen()),
          ),
          NavRow(
            icon: Icons.explore_sharp,
            tint: Topic.app,
            title: 'What this app can do',
            onTap: () => _open(context, const FeaturesScreen()),
          ),
          NavRow(
            icon: Icons.help_sharp,
            tint: Topic.app,
            title: 'Help & feedback',
            onTap: () => _open(context, const HelpScreen()),
          ),
          NavRow(
            icon: Icons.new_releases_sharp,
            tint: Topic.app,
            title: "What's new",
            onTap: () => _open(context, const WhatsNewScreen()),
          ),
        ]),
      ),
    ]);
  }
}
