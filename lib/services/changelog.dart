/// One version of CHANGELOG.md. Its notes are pairs of a bold start, which may
/// be empty, and the rest of the line.
typedef Release = ({
  String version,
  String date,
  List<({String bold, String text})> notes
});

/// Reads `## version · date` headings and `- **bold** text` lines; anything
/// else is ignored.
List<Release> parseChangelog(String markdown) {
  final out = <Release>[];
  for (final line in markdown.split('\n')) {
    if (line.startsWith('## ')) {
      final [version, ...date] = line.substring(3).trim().split(' · ');
      out.add((version: version, date: date.join(' · '), notes: []));
    } else if (line.startsWith('- ') && out.isNotEmpty) {
      final m = RegExp(r'^- (?:\*\*(.+?)\*\*)?(.*)$').firstMatch(line)!;
      out.last.notes.add((bold: m[1] ?? '', text: m[2]!));
    }
  }
  return out;
}
