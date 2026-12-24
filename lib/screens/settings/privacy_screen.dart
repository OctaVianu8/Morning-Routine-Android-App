import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/crash_reports.dart';
import '../../services/habit_runner.dart';

/// site/privacy.html, published by .github/workflows/pages.yml.
const privacyPolicy =
    'https://octavianu8.github.io/Morning-Routine-Android-App/privacy.html';

Future<void> openPrivacyPolicy(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await HabitRunner.instance.openWeb(privacyPolicy)) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
        const SnackBar(content: Text('No browser found. See $privacyPolicy')));
}

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  bool? _on = CrashReports.on;

  Future<void> _set(bool value) async {
    await CrashReports.set(value);
    if (mounted) setState(() => _on = CrashReports.on);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: CollapsingPage(title: 'Privacy', slivers: [
          SliverToBoxAdapter(
            child: RowGroup(children: [
              ActionRow(
                title: 'Privacy policy',
                subtitle: 'What leaves your phone, and how to delete it',
                icon: Icons.open_in_new_sharp,
                onTap: () => openPrivacyPolicy(context),
              ),
              SwitchRow(
                title: 'Send crash reports',
                subtitle: _on == null
                    ? 'Not available right now.'
                    : 'When the app crashes, sends the kind of error, where in the code it happened, and your phone model. Never the names of your habits, apps or websites.',
                value: _on ?? false,
                enabled: _on != null,
                onChanged: _set,
              ),
            ]),
          ),
        ]),
      );
}
