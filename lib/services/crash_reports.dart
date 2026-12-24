import 'dart:async';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'social/social_service.dart';

/// Crash reports to Firebase, off until the user turns them on. Crashlytics
/// remembers the switch itself, on this phone only, so it is in no backup.
abstract final class CrashReports {
  /// Null while Firebase is not ready.
  static bool? get on {
    if (!SocialService.instance.available) return null;
    try {
      return FirebaseCrashlytics.instance.isCrashlyticsCollectionEnabled;
    } catch (e) {
      debugPrint('CrashReports.on failed: $e');
      return null;
    }
  }

  static Future<void> set(bool value) async {
    try {
      final c = FirebaseCrashlytics.instance;
      // Crashes from while it was off are kept on the phone, and turning it on
      // would send them.
      await c.deleteUnsentReports();
      await c.setCrashlyticsCollectionEnabled(value);
    } catch (e) {
      debugPrint('CrashReports.set failed: $e');
    }
  }

  /// All that is said about an error. Its message can quote a habit, an app or
  /// a website. Kotlin does the same in App.kt.
  static String describe(Object error) => '${error.runtimeType}';

  static void install() {
    final shown = FlutterError.onError;
    FlutterError.onError = (d) {
      shown?.call(d);
      _record(d.exception, d.stack);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      _record(e, s);
      return false; // still written to the phone's own log
    };
  }

  static void _record(Object e, StackTrace? s) {
    if (on != true) return;
    unawaited(FirebaseCrashlytics.instance
        .recordError(describe(e), s, printDetails: false)
        .catchError((Object x) => debugPrint('CrashReports failed: $x')));
  }
}
