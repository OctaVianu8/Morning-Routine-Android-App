import 'dart:convert';

/// A message the user wrote to their future self. Stored natively only.
/// Morning notes are given once, after an alarm, in list order; block notes
/// ([forBlock]) take turns on the block screens and are never used up.
class Note {
  const Note(
      {required this.id,
      required this.text,
      this.forBlock = false,
      this.spoken = false,
      this.heardAt});

  static const maxLength = 200;

  final String id;
  final String text;
  final bool forBlock;

  /// Already given after an alarm.
  final bool spoken;

  /// When; null for notes heard before this was recorded.
  final DateTime? heardAt;

  Note heard(DateTime at) =>
      Note(id: id, text: text, spoken: true, heardAt: at);
  Note unheard() => Note(id: id, text: text);

  Map<String, dynamic> toJson() => {
        'id': id,
        'text': text,
        'spoken': spoken,
        'for': forBlock ? 'block' : 'alarm',
        'heardAt': ?heardAt?.millisecondsSinceEpoch,
      };

  /// Null when [raw] isn't a clean list, so it is never saved back shorter.
  /// Notes from before the two kinds existed did both jobs, so they become one
  /// of each.
  static List<Note>? parseAll(String? raw) {
    if (raw == null) return null;
    try {
      final out = <Note>[];
      for (final j in jsonDecode(raw) as List) {
        final id = (j as Map)['id'] as String, text = j['text'] as String;
        final kind = j['for'], at = j['heardAt'];
        if (kind != 'block') {
          out.add(Note(
              id: id,
              text: text,
              spoken: j['spoken'] == true,
              heardAt: at is int
                  ? DateTime.fromMillisecondsSinceEpoch(at)
                  : null));
        }
        if (kind != 'alarm') {
          out.add(Note(
              id: kind == null ? '${id}_block' : id,
              text: text,
              forBlock: true));
        }
      }
      return out;
    } catch (_) {
      return null;
    }
  }
}

/// Heard notes kept for "Use again"; Android stores 200 notes at most.
const heardNotesKept = 30;

/// Morning notes still to come, the next one first.
List<Note> waitingNotes(List<Note> all) =>
    [for (final n in all) if (!n.forBlock && !n.spoken) n];

/// Morning notes already given, the latest first.
List<Note> heardNotes(List<Note> all) {
  int at(Note n) => n.heardAt?.millisecondsSinceEpoch ?? 0;
  return [for (final n in all) if (!n.forBlock && n.spoken) n]
    ..sort((a, b) => at(b).compareTo(at(a)));
}

/// [all] after [note] was given at [at], without the oldest heard notes.
List<Note> afterGiving(List<Note> all, Note note, DateTime at) {
  final next = [for (final n in all) n.id == note.id ? n.heard(at) : n];
  final old = {for (final n in heardNotes(next).skip(heardNotesKept)) n.id};
  return [for (final n in next) if (!old.contains(n.id)) n];
}

/// [all] with [note] as the next one to be given.
List<Note> withNext(List<Note> all, Note note) =>
    [note.unheard(), for (final n in all) if (n.id != note.id) n];
