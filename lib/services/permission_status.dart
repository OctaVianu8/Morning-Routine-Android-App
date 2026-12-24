import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'habit_runner.dart';

/// Live status of the permissions an alarm needs to ring reliably.
/// Shown in Settings → Permissions & reliability and as a banner on Today.

enum PermissionKind { notifications, exactAlarms, camera, battery, fullScreen }

class PermissionItem {
  const PermissionItem(this.kind, {required this.granted});

  final PermissionKind kind;

  /// null = unknown (plugin missing, e.g. in widget tests).
  final bool? granted;

  String get title => switch (kind) {
        PermissionKind.notifications => 'Notifications',
        PermissionKind.exactAlarms => 'Exact alarms',
        PermissionKind.camera => 'Camera',
        PermissionKind.battery => 'Battery optimisation off',
        PermissionKind.fullScreen => 'Open over the lock screen',
      };

  /// Inside a sentence: "Not allowed yet: camera".
  String get short => switch (kind) {
        PermissionKind.notifications => 'notifications',
        PermissionKind.exactAlarms => 'exact alarms',
        PermissionKind.camera => 'camera',
        PermissionKind.battery => 'running in the background',
        PermissionKind.fullScreen => 'opening over the lock screen',
      };

  /// Required for the alarm itself; camera is needed for pushups but has a
  /// fallback (math problems), battery is strongly recommended.
  bool get critical =>
      kind == PermissionKind.notifications || kind == PermissionKind.exactAlarms;
}

class PermissionReport {
  const PermissionReport(this.items);

  final List<PermissionItem> items;

  List<PermissionItem> get missing =>
      items.where((i) => i.granted == false).toList();

  bool get allGranted => missing.isEmpty;

  bool get anyCriticalMissing => missing.any((i) => i.critical);

  /// "All granted", "1 missing", "2 missing". Pure for testing.
  String get summary {
    final n = missing.length;
    return n == 0 ? 'All granted' : '$n missing';
  }
}

class PermissionStatusService {
  PermissionStatusService._();
  static final PermissionStatusService instance = PermissionStatusService._();

  /// Last known report; screens listen to it. Refreshed on app resume and
  /// after returning from a permission prompt or system settings.
  final ValueNotifier<PermissionReport?> report = ValueNotifier(null);

  Future<bool?> _granted(Permission p) async {
    try {
      return await p.isGranted;
    } on MissingPluginException {
      return null;
    } catch (e) {
      debugPrint('PermissionStatusService: $p failed: $e');
      return null;
    }
  }

  /// Shows Android's own window, or App info once Android no longer shows one.
  Future<void> ask(PermissionKind kind) async {
    final p = switch (kind) {
      PermissionKind.notifications => Permission.notification,
      PermissionKind.exactAlarms => Permission.scheduleExactAlarm,
      PermissionKind.camera => Permission.camera,
      PermissionKind.battery => Permission.ignoreBatteryOptimizations,
      PermissionKind.fullScreen => null,
    };
    try {
      if (p == null) {
        await HabitRunner.instance.openFullScreenSettings();
      } else if ((await p.request()).isPermanentlyDenied) {
        await openAppSettings();
      }
    } catch (e) {
      debugPrint('PermissionStatusService: asking for $kind failed: $e');
    }
  }

  Future<PermissionReport> refresh() async {
    final r = PermissionReport([
      PermissionItem(PermissionKind.notifications,
          granted: await _granted(Permission.notification)),
      PermissionItem(PermissionKind.exactAlarms,
          granted: await _granted(Permission.scheduleExactAlarm)),
      PermissionItem(PermissionKind.camera,
          granted: await _granted(Permission.camera)),
      PermissionItem(PermissionKind.battery,
          granted: await _granted(Permission.ignoreBatteryOptimizations)),
      PermissionItem(PermissionKind.fullScreen,
          granted: await HabitRunner.instance.canFullScreen()),
    ]);
    report.value = r;
    return r;
  }
}
