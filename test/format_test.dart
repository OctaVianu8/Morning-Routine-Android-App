import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/services/permission_status.dart';
import 'package:morning_glory/services/time_format.dart';

void main() {
  group('clockText follows the 12/24-hour setting', () {
    test('24 h pads hours', () {
      expect(clockText(7, 5, use24h: true), '07:05');
      expect(clockText(21, 0, use24h: true), '21:00');
    });
    test('12 h uses AM/PM with a non-breaking space', () {
      expect(clockText(0, 5, use24h: false), '12:05${nbsp}AM');
      expect(clockText(12, 0, use24h: false), '12:00${nbsp}PM');
      expect(clockText(22, 30, use24h: false), '10:30${nbsp}PM');
    });
  });

  test('dates use day-month order outside the US', () {
    final d = DateTime(2026, 11, 30);
    expect(longDateText(d, countryCode: 'RO'), 'Monday 30 November');
    expect(longDateText(d, countryCode: 'US'), 'Monday, November 30');
    expect(shortDateText(d, countryCode: 'GB'), 'Mon 30 Nov');
  });

  test('durationText keeps numbers with their units', () {
    expect(durationText(const Duration(hours: 11, minutes: 45)),
        '11${nbsp}h 45${nbsp}min');
    expect(durationText(const Duration(minutes: 5)), '5${nbsp}min');
    expect(durationText(const Duration(seconds: 20)), 'under a minute');
  });

  test('old emoji habits migrate to icons', () {
    expect(Habit.fromJson({'id': 'a', 'title': 'Water', 'emoji': '💧'}).icon, 'water');
    expect(Habit.fromJson({'id': 'b', 'title': 'Bed', 'emoji': '🛏️'}).icon, 'bed');
    expect(Habit.fromJson({'id': 'c', 'title': '?', 'emoji': '🦄'}).icon, 'check');
    expect(Habit.fromJson({'id': 'd', 'title': 'x', 'icon': 'run'}).icon, 'run');
  });

  test('permission summary counts only known-missing items', () {
    const r = PermissionReport([
      PermissionItem(PermissionKind.notifications, granted: true),
      PermissionItem(PermissionKind.exactAlarms, granted: false),
      PermissionItem(PermissionKind.camera, granted: null),
    ]);
    expect(r.summary, '1 missing');
    expect(r.anyCriticalMissing, isTrue);
    expect(const PermissionReport([]).summary, 'All granted');
  });
}
