import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/design/theme.dart';
import 'package:morning_glory/screens/settings/permissions_screen.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  testWidgets('tapping a missing permission asks Android for that one', (t) async {
    t.view.physicalSize = const Size(400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
    const habits = MethodChannel('morning_glory/habits');
    final granted = <int>{Permission.notification.value};
    final asked = <int>[];
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(permissions, (c) async {
      switch (c.method) {
        case 'checkPermissionStatus':
          return granted.contains(c.arguments) ? 1 : 0;
        case 'requestPermissions':
          final ids = (c.arguments as List).cast<int>();
          asked.addAll(ids);
          granted.addAll(ids);
          return {for (final id in ids) id: 1};
      }
      return fail('${c.method}: App info may be covered by the guard');
    });
    m.setMockMethodCallHandler(
        habits, (c) async => c.method == 'canFullScreen' ? true : null);
    addTearDown(() {
      m.setMockMethodCallHandler(permissions, null);
      m.setMockMethodCallHandler(habits, null);
    });
    await t.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const PermissionsScreen()));
    await t.pumpAndSettle();
    expect(find.text('Tap to allow it'), findsNWidgets(3));
    for (final (title, p) in [
      ('Camera', Permission.camera),
      ('Battery optimisation off', Permission.ignoreBatteryOptimizations),
      ('Exact alarms', Permission.scheduleExactAlarm),
    ]) {
      await t.tap(find.text(title));
      await t.pumpAndSettle();
      expect(asked.last, p.value, reason: title);
    }
    expect(find.text('Tap to allow it'), findsNothing);
    expect(asked, hasLength(3));
  });
}
