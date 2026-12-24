import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../friends_screen.dart' show downloadPage;

const _steps = [
  (
    'Get the file',
    'On a computer, download the file that starts with MorningGlory-watch from:\n$downloadPage',
  ),
  (
    'Get adb',
    'It is a small tool from Google that installs apps. Search for "SDK Platform-Tools", download and unzip it.',
  ),
  (
    'Prepare the watch',
    'Connect it to the same Wi-Fi as the computer. In Settings, open About watch, then Software information, '
        'and tap Software version 7 times. Then open Developer options in Settings and turn on '
        'ADB debugging and Wireless debugging.',
  ),
  (
    'Pair',
    'In Wireless debugging, tap Pair new device. On the computer, run this with the address the watch shows, '
        'then type the code:\nadb pair 192.168.1.50:40123',
  ),
  (
    'Install',
    'Go back to Wireless debugging. It shows another address, use that one:\n'
        'adb connect 192.168.1.50:37215\n'
        'adb -s 192.168.1.50:37215 install -r the-file.apk',
  ),
  (
    'First start',
    'Open MorningGlory on the watch once and allow the sensors. Then turn Wireless debugging off, '
        'because it drains the battery.',
  ),
];

class WatchInstallScreen extends StatelessWidget {
  const WatchInstallScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: CollapsingPage(title: 'Install the watch app', slivers: [
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
            sliver: SliverList.list(children: [
              const Text(
                  'For Wear OS watches, such as Galaxy Watch 4 or newer. You need a computer. '
                  'An update works the same way.'),
              for (final (i, (title, text)) in _steps.indexed) ...[
                const SizedBox(height: Space.s20),
                Semantics(
                  header: true,
                  child: Text('${i + 1}. $title', style: TypeScale.section),
                ),
                const SizedBox(height: Space.s4),
                SelectableText(text),
              ],
            ]),
          ),
        ]),
      );
}
