import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/habit_runner.dart';
import 'backup_screen.dart';
import 'permissions_screen.dart';
import 'test_alarm_screen.dart';

const supportEmail = 'pushback.support.contact@gmail.com';

/// Settings → Help & feedback: short answers, and an email to write.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget answer(String question, String text, [String? go, Widget? screen]) =>
        ExpansionTile(
          title: Text(question),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          childrenPadding: const EdgeInsets.fromLTRB(
              Space.gutter, 0, Space.gutter, Space.s12),
          children: [
            Text(text, style: const TextStyle(color: Palette.textSecondary)),
            if (go != null) ...[
              const SizedBox(height: Space.s8),
              OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => screen!)),
                  child: Text(go)),
            ],
          ],
        );

    return Scaffold(
      body: CollapsingPage(title: 'Help & feedback', slivers: [
        SliverList.list(children: [
          answer(
              "My alarm didn't ring",
              'Usually the phone stopped the app in the background. Allow everything on the permissions page, battery included, then run the test: it rings for real in one minute.',
              'Test my alarm',
              const TestAlarmScreen()),
          answer(
              "My pushups aren't counted",
              'Lean the phone against something on the floor in front of you, so the camera sees your head, shoulders and arms. It needs light. Knee pushups count. If it still fails, you can solve math problems after a minute of ringing, unless you turned that off.'),
          answer(
              "An app or website isn't blocked",
              'Blocking needs PushBack turned on in Android\'s accessibility settings, and some phones turn that off after an update. The Limits tab tells you when it is off.'),
          answer(
              'It says "Something is Locked"',
              'A Locked limit or Shield also covers the settings pages that could turn it off. 50 pushups open them for 10 minutes, or you wait 3 days. This was only tested on Samsung phones; on others the pages may stay open.'),
          answer(
              'I missed a day',
              'A freeze is used by itself if you have one: 5 full days in a row earn one, 3 at most. Without one the streak starts again. When you are ill or away, take a break in Settings before you miss a day.'),
          answer(
              'I have a new phone',
              'Turn on the backup and sign in on the new phone, or save everything to a file and load it there. The file also has your morning notes and Shield keywords.',
              'Backup',
              const BackupScreen()),
          answer(
              'Something is missing or never shows up',
              'Reminders and alarms need their permissions. This page shows what is off; tap it to allow it.',
              'Permissions',
              const PermissionsScreen()),
          const SectionHeader('Something else?'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                      'This opens an email with your app version, phone model and Android version filled in. Read it and change what you want before you send it.',
                      style: TextStyle(color: Palette.textSecondary)),
                  const SizedBox(height: Space.s12),
                  FilledButton(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      if (await HabitRunner.instance
                          .reportProblem(supportEmail)) {
                        return;
                      }
                      messenger
                        ..clearSnackBars()
                        ..showSnackBar(const SnackBar(
                            content: Text(
                                'No email app found. Write to $supportEmail')));
                    },
                    child: const Text('Report a problem'),
                  ),
                  const SizedBox(height: Space.s8),
                  const SelectableText(supportEmail,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Palette.textSecondary)),
                ]),
          ),
        ]),
      ]),
    );
  }
}
