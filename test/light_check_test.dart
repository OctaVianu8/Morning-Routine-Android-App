import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/pushup/light_check.dart';
import 'package:morning_glory/pushup/pose_camera_view.dart';
import 'package:morning_glory/pushup/pushup_counter.dart';
import 'package:morning_glory/screens/earn_screen.dart';

void main() {
  final t = DateTime(2026, 12, 24, 7);
  DateTime at(int ms) => t.add(Duration(milliseconds: ms));

  test('dark only after two seconds, bright again at once', () {
    final c = LightCheck();
    expect(c.update(10, now: at(0)), isFalse);
    expect(c.update(10, now: at(1900)), isFalse);
    expect(c.update(10, now: at(2000)), isTrue);
    expect(c.update(55, now: at(2100)), isTrue, reason: 'no flicker');
    expect(c.update(120, now: at(2200)), isFalse);
  });

  test('a passing shadow does not count', () {
    final c = LightCheck();
    c.update(10, now: at(0));
    c.update(120, now: at(1500));
    expect(c.update(10, now: at(2500)), isFalse);
  });

  test('brightness ignores the colour bytes after the picture', () {
    final bytes = Uint8List(1500)..fillRange(1000, 1500, 128);
    expect(averageBrightness(bytes, 1000), 0);
    expect(averageBrightness(Uint8List(0), 0), 255);
  });

  test('says so only while it cannot see pushups', () {
    expect(pushupHint(PushupPhase.noBody, dark: true), darkHint);
    expect(pushupHint(PushupPhase.notInPosition, dark: true), darkHint);
    expect(pushupHint(PushupPhase.up, dark: true), 'Go down');
    expect(pushupHint(PushupPhase.noBody, dark: false), isNot(darkHint));
  });

  testWidgets('the screen asks for light, until it is there', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: EarnScreen()));
    final camera =
        tester.widget<PushupCameraView>(find.byType(PushupCameraView));
    camera.onProblem!(false);
    camera.onDark!(true);
    await tester.pump();
    expect(find.text(darkHint), findsOneWidget);
    camera.onPhase!(PushupPhase.up);
    await tester.pump();
    expect(find.text('Go down'), findsOneWidget);
    camera.onPhase!(PushupPhase.noBody);
    camera.onDark!(false);
    await tester.pump();
    expect(find.text(darkHint), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
