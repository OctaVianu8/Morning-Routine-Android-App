import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/services/calendar_service.dart';

void main() {
  final nine = DateTime(2026, 11, 30, 9);
  DayEvent ev(String t, {DateTime? at, bool allDay = false}) =>
      DayEvent(title: t, start: at ?? nine, allDay: allDay);

  group('dedupeEvents', () {
    test('drops case/punctuation/whitespace variants', () {
      final out = dedupeEvents([ev('Team sync'), ev('team  sync!')]);
      expect(out, hasLength(1));
      expect(out.first.title, 'Team sync');
    });

    test('drops containment and small edit distance', () {
      expect(dedupeEvents([ev('Dentist'), ev('Dentist appointment')]), hasLength(1));
      expect(dedupeEvents([ev('Quarterly review'), ev('Quarterly reveiw')]),
          hasLength(1));
    });

    test('keeps different titles or different times', () {
      expect(dedupeEvents([ev('Gym'), ev('Lunch with Anna')]), hasLength(2));
      expect(
          dedupeEvents([ev('Gym'), ev('Gym', at: DateTime(2026, 11, 30, 18))]),
          hasLength(2));
      expect(dedupeEvents([ev('Gym'), ev('Gym', allDay: true)]), hasLength(2));
    });

    test('preserves order', () {
      final out = dedupeEvents([ev('B'), ev('A'), ev('b')]);
      expect(out.map((e) => e.title), ['B', 'A']);
    });
  });
}
