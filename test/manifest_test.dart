import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/services/permission_status.dart';

void main() {
  // permission_handler reports an undeclared permission as denied, even when
  // the user has granted it in the system settings.
  test('every permission the app checks is declared in the manifest', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final kind in PermissionKind.values) {
      final name = switch (kind) {
        PermissionKind.notifications => 'POST_NOTIFICATIONS',
        PermissionKind.exactAlarms => 'SCHEDULE_EXACT_ALARM',
        PermissionKind.camera => 'CAMERA',
        PermissionKind.battery => 'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
        PermissionKind.fullScreen => 'USE_FULL_SCREEN_INTENT',
      };
      expect(manifest, contains('"android.permission.$name"'), reason: '$kind');
    }
  });
}
