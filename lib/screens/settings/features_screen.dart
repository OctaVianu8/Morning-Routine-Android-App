import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/habit_runner.dart';
import '../gym_screen.dart';
import '../habit_history_screen.dart';
import '../habits_edit_screen.dart';
import '../home_shell.dart';
import '../notes_screen.dart';
import '../review_screen.dart';
import '../shield_screen.dart';
import '../usage_screen.dart';
import '../welcome_screen.dart';
import 'backup_screen.dart';
import 'reminders_screen.dart';
import 'break_screen.dart';
import 'smart_watch_screen.dart';
import 'voice_briefing_screen.dart';
import 'test_alarm_screen.dart';

/// Settings → What this app can do: every feature in a line, and the way to it.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final nav = Navigator.of(context);
    VoidCallback open(Widget screen) =>
        () => nav.push(MaterialPageRoute<void>(builder: (_) => screen));
    VoidCallback tab(int i) => () {
          nav.popUntil((r) => r.isFirst);
          HomeShell.openTab.value = i;
        };
    VoidCallback addWidget({required bool clear}) => () async {
          final messenger = ScaffoldMessenger.of(context);
          if (await HabitRunner.instance.offerWidget(clear: clear)) return;
          messenger
            ..clearSnackBars()
            ..showSnackBar(const SnackBar(
                content: Text(
                    'Hold an empty place on your home screen, then choose Widgets and PushBack.')));
        };
    NavRow row(IconData icon, Color tint, String title, String text,
            VoidCallback onTap) =>
        NavRow(
            icon: icon, tint: tint, title: title, subtitle: text, onTap: onTap);

    return Scaffold(
      body: CollapsingPage(title: 'What this app can do', slivers: [
        SliverList.list(children: [
          const SectionHeader('Getting up', first: true),
          RowGroup(children: [
            row(Icons.alarm_sharp, Topic.wake, 'Pushup alarm',
                'Stops after your pushups, or after math problems if you choose that', tab(1)),
            row(Icons.alarm_on_sharp, Topic.wake, 'Test my alarm',
                'Rings for real in one minute and shows what worked',
                open(const TestAlarmScreen())),
            row(Icons.watch_sharp, Topic.wake, 'Smart wake-up',
                'A Wear OS watch wakes you when you sleep lightly',
                open(const SmartWatchSettingsScreen())),
            row(Icons.record_voice_over_sharp, Topic.words, 'Briefing',
                'Reads you the weather, your calendar and your habits',
                open(const VoiceBriefingScreen())),
            row(Icons.sticky_note_2_sharp, Topic.words, 'Morning notes',
                'Write tonight what you want to hear tomorrow',
                open(const NotesScreen(forBlock: false))),
            row(Icons.bedtime_sharp, Topic.wake, 'Reminders',
                'Bedtime, unfinished habits, and which alarms are set',
                open(const RemindersScreen())),
          ]),
          const SectionHeader('Habits'),
          RowGroup(children: [
            row(Icons.checklist_sharp, Topic.you, 'Habits',
                'Tick them, or let a timer or your steps do it',
                open(const HabitsEditScreen())),
            row(Icons.do_not_disturb_on_sharp, Topic.you, 'Block apps after alarm',
                'A habit for no social media after waking up, with its own streak',
                open(const HabitsEditScreen())),
            row(Icons.local_fire_department_sharp, Topic.you, 'Streaks and freezes',
                '5 full days in a row earn a freeze, which saves a missed day',
                open(const HabitHistoryScreen())),
            row(Icons.pause_sharp, Topic.you, 'Take a break',
                'Ill or away: up to 14 days that cost no streak',
                open(const BreakScreen())),
            row(Icons.fitness_center_sharp, Topic.you, 'Gym',
                'Suggests your exercises and shows whether you get stronger',
                open(const GymScreen())),
          ]),
          const SectionHeader('On your home screen'),
          RowGroup(children: [
            row(Icons.widgets_sharp, Topic.app, 'Widget',
                'Next alarm, streak and habits left. Tap to add it',
                addWidget(clear: false)),
            row(Icons.wallpaper_sharp, Topic.app, 'Transparent widget',
                'The same, straight on your wallpaper', addWidget(clear: true)),
          ]),
          const SectionHeader('Less phone time'),
          RowGroup(children: [
            row(Icons.hourglass_bottom_sharp, Topic.guard, 'Limits',
                'A daily budget for apps and websites, with pushups for more',
                tab(2)),
            row(Icons.swipe_vertical_sharp, Topic.guard, 'Doomscrolling check',
                'Asks whether to stop after 5 minutes of scrolling', tab(2)),
            row(Icons.shield_sharp, Topic.guard, 'Shield', 'A ready-made website blocker',
                open(const ShieldScreen())),
            row(Icons.edit_note_sharp, Topic.words, 'Block notes',
                'What you want to read when something is blocked',
                open(const NotesScreen(forBlock: true))),
            row(Icons.apps_sharp, Topic.time, 'Where your time goes',
                'How long you used each app today',
                open(const UsageScreen(sites: false))),
            row(Icons.insights_sharp, Topic.time, 'Weekly review',
                'Your week, and what changed since the last one',
                open(const ReviewScreen())),
          ]),
          const SectionHeader('Your account'),
          RowGroup(children: [
            row(Icons.group_sharp, Topic.you, 'Friends',
                "See each other's streaks and send a nudge", tab(3)),
            row(Icons.backup_sharp, Topic.you, 'Backup',
                'In your account, or everything in a file',
                open(const BackupScreen())),
          ]),
          const SizedBox(height: Space.s24),
          ActionRow(
            icon: Icons.replay_sharp,
            tint: Topic.app,
            title: 'Show the welcome again',
            subtitle: 'What you already set up stays',
            onTap: open(const WelcomeScreen()),
          ),
        ]),
      ]),
    );
  }
}
