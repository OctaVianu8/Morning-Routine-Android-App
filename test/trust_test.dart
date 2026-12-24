import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/design/theme.dart';
import 'package:morning_glory/screens/blocker_consent_screen.dart';
import 'package:morning_glory/screens/settings/help_screen.dart';
import 'package:morning_glory/screens/settings/privacy_screen.dart';
import 'package:morning_glory/services/crash_reports.dart';

void main() {
  List<MethodCall> mock(WidgetTester t) {
    final calls = <MethodCall>[];
    const channel = MethodChannel('morning_glory/habits');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    return calls;
  }

  testWidgets('the accessibility settings open only after Agree', (t) async {
    final calls = mock(t);
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () => turnOnBlocker(c), child: const Text('go')))));
    Future<void> answer(String text) async {
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      await t.tap(find.text(text));
      await t.pumpAndSettle();
    }

    await answer('No thanks');
    expect(calls, isEmpty);
    await answer('Agree');
    expect(calls.single.method, 'openBlockerSettings');
  });

  test('no screen goes around the consent', () {
    final direct = [
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('openBlockerSettings('))
          f.uri.pathSegments.last,
    ];
    expect(direct,
        unorderedEquals(['habit_runner.dart', 'blocker_consent_screen.dart']));
  });

  test('a crash report never holds the message', () {
    expect(CrashReports.describe(const FormatException('Secret habit')),
        'FormatException');
  });

  testWidgets('privacy: the policy opens, crash reports are off', (t) async {
    final calls = mock(t);
    await t.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const PrivacyScreen()));
    expect(t.widget<Switch>(find.byType(Switch)).value, isFalse);
    await t.tap(find.text('Privacy policy'));
    await t.pump();
    expect(calls.single.arguments, {'url': privacyPolicy});
  });

  test('the page in the repo is the one the app opens, with the same contact',
      () {
    final page = File('site/${Uri.parse(privacyPolicy).pathSegments.last}');
    expect(page.readAsStringSync(), contains(supportEmail));
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('"firebase_crashlytics_collection_enabled" android:value="false"'));
  });
}
