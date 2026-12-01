import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Dart side of the `morning_glory/habits` channel. Never throws.
class HabitRunner {
  HabitRunner._();
  static final HabitRunner instance = HabitRunner._();

  static const _ch = MethodChannel('morning_glory/habits');

  Future<T?> _call<T>(String m, [Object? args]) async {
    try {
      return await _ch.invokeMethod<T>(m, args);
    } catch (e) {
      debugPrint('HabitRunner.$m failed: $e');
      return null;
    }
  }

  Future<bool> blockerEnabled() async => await _call<bool>('blockerEnabled') ?? false;
  Future<bool> openBlockerSettings() async =>
      await _call<bool>('openBlockerSettings') ?? false;
  Future<bool> pin() async => await _call<bool>('pin') ?? false;
  Future<bool> unpin() async => await _call<bool>('unpin') ?? false;
  Future<bool> isPinned() async => await _call<bool>('isPinned') ?? false;
  Future<int?> stepCount() => _call<int>('stepCount');
  Future<void> stopFocus() => _call<void>('stopFocus');

  Future<void> startFocus(List<String> packages, DateTime endsAt) => _call<void>(
      'startFocus',
      {'packages': packages, 'endsAt': endsAt.millisecondsSinceEpoch});

  Future<List<({String package, String label})>> launchableApps() async {
    final raw = await _call<List<dynamic>>('launchableApps');
    if (raw == null) return [];
    try {
      return [
        for (final m in raw)
          (
            package: (m as Map)['package'] as String,
            label: m['label'] as String
          ),
      ];
    } catch (e) {
      debugPrint('HabitRunner.launchableApps parse failed: $e');
      return [];
    }
  }
}
