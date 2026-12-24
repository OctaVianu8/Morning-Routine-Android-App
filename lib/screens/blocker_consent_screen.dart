import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../services/habit_runner.dart';

/// The only way to Android's accessibility settings: says what the blocker
/// sees, and opens them only after "Agree". Google Play requires it too.
Future<void> turnOnBlocker(BuildContext context) async {
  final agreed = await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => const BlockerConsentScreen()));
  if (agreed ?? false) await HabitRunner.instance.openBlockerSettings();
}

class BlockerConsentScreen extends StatelessWidget {
  const BlockerConsentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget part(IconData icon, String title, String text) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(text),
        );
    return Scaffold(
      body: SafeArea(
        top: false,
        child: Column(children: [
          Expanded(
            child: CollapsingPage(title: 'Before you turn it on', slivers: [
              SliverList.list(children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                      Space.gutter, 0, Space.gutter, Space.s16),
                  child: Text(
                      "To count your time and block what you choose, PushBack uses Android's accessibility service. With it, PushBack sees:"),
                ),
                part(Icons.apps_sharp, 'The app you have open',
                    'To count its time and to block it.'),
                part(Icons.public_sharp, 'The address in your browser',
                    'To count and block websites. Only the name of the site is kept, never the page. A site that Shield blocks is not kept at all.'),
                part(Icons.swipe_vertical_sharp, 'That you scroll',
                    'To ask if you want to stop after a long time in a social app. Not what you scroll past.'),
                part(Icons.lock_sharp, "PushBack's own settings pages",
                    'To cover the ones that could switch it off, only while something is Locked.'),
                const SectionHeader('Where it goes'),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Text(
                      "Nowhere. What it sees stays on this phone and is not shared with anyone. It doesn't read your messages or passwords."),
                ),
                const SectionHeader('Next'),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Text(
                      'Android\'s settings open. Find PushBack and turn it on. If Android says the setting is restricted, open PushBack\'s App info, tap ⋮ and choose "Allow restricted settings".'),
                ),
              ]),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                Space.gutter, Space.s12, Space.gutter, Space.s12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Agree')),
                  const SizedBox(height: Space.s8),
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('No thanks')),
                ]),
          ),
        ]),
      ),
    );
  }
}
