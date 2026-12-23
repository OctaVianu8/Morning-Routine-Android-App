import 'dart:convert';

/// A message the user wrote to their future self. Stored natively only.
class Note {
  const Note({required this.id, required this.text, this.spoken = false});

  static const maxLength = 200;

  final String id;
  final String text;

  /// Already read out after an alarm.
  final bool spoken;

  Note heard() => Note(id: id, text: text, spoken: true);

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'spoken': spoken};

  /// Null when [raw] isn't a clean list, so it is never saved back shorter.
  static List<Note>? parseAll(String? raw) {
    if (raw == null) return null;
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          Note(
              id: (j as Map)['id'] as String,
              text: j['text'] as String,
              spoken: j['spoken'] == true),
      ];
    } catch (_) {
      return null;
    }
  }
}
