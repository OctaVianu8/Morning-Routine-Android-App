import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:morning_glory/services/changelog.dart';

void main() {
  test('reads versions, dates and notes', () {
    final r = parseChangelog(
        "# Title\n\n## 1.2.0 · 3 May\n- **Bold:** text.\n- Plain.\n## 1.1.0\n");
    expect([for (final x in r) x.version], ['1.2.0', '1.1.0']);
    expect(r.first.date, '3 May');
    expect(r.first.notes, [(bold: 'Bold:', text: ' text.'), (bold: '', text: 'Plain.')]);
  });

  // The release job takes its text from here, so a new version needs its part.
  test('the version being built comes first and says what is new', () {
    final version = RegExp(r'^version: *([^+\s]+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())![1];
    final all = parseChangelog(File('CHANGELOG.md').readAsStringSync());
    expect(all.first.version, version);
    for (final r in all) {
      expect(r.notes, isNotEmpty, reason: r.version);
      expect(r.date, isNotEmpty, reason: r.version);
    }
  });
}
