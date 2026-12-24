import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../models/note.dart';
import '../models/shield.dart';
import 'app_state.dart';
import 'habit_runner.dart';

/// What a file holds, read and checked but not loaded yet.
class SavedData {
  SavedData._(this.savedAt, this._values, this._notes, this._shield, this._phone);
  final DateTime savedAt;
  final Map<String, Object?> _values;
  final List<Note> _notes;
  final ShieldRules _shield;
  final String _phone;

  /// Throws when anything in [text] can't be used.
  factory SavedData.parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if ((j['version'] as int) > SavedFile.version) throw const NewerFile();
    final values = (j['values'] as Map<String, dynamic>).cast<String, Object?>();
    AppState.checkBackup(values);
    return SavedData._(
      DateTime.fromMillisecondsSinceEpoch(j['savedAt'] as int),
      values,
      Note.parseAll(jsonEncode(j['notes']))!,
      ShieldRules.fromJson(j['shield'] as Map<String, dynamic>),
      jsonEncode(j['phone'] as Map<String, dynamic>),
    );
  }
}

class NewerFile implements Exception {
  const NewerFile();
}

/// [here] with what [file] has. Never opens anything that is closed here.
ShieldRules mergeShield(ShieldRules here, ShieldRules file) => ShieldRules(
      on: here.on || file.on,
      keywords: {...here.keywords, ...file.keywords}.toList(),
      allowed: here.on
          ? here.allowed
          : {...here.allowed, ...file.allowed}.toList(),
      blockBrowsers: here.on
          ? here.blockBrowsers || (file.on && file.blockBrowsers)
          : file.blockBrowsers,
    );

/// Everything on this phone in one file, locked with a password: also what the
/// account backup leaves out, like Shield keywords and usage. Never throws.
class SavedFile {
  const SavedFile({this.write = _write, this.pick = _pick});
  static const version = 1;
  static const _maxBytes = 20 << 20;

  /// Lets the user choose where; false when they changed their mind.
  final Future<bool> Function(String name, Uint8List bytes) write;
  final Future<Uint8List?> Function() pick;

  static Future<bool> _write(String name, Uint8List bytes) async =>
      await FilePicker.saveFile(
          fileName: name, bytes: bytes, dialogTitle: 'Save your data') !=
      null;

  static Future<Uint8List?> _pick() async {
    final f = await FilePicker.pickFile(
        type: FileType.any, dialogTitle: 'Choose the saved file');
    if (f == null) return null;
    final out = BytesBuilder(copy: false);
    await for (final chunk in f.readAsByteStream()) {
      out.add(chunk);
      if (out.length > _maxBytes) break; // not one of ours
    }
    return out.takeBytes();
  }

  /// What to tell the user; null when they changed their mind.
  Future<String?> save(AppState app, String password) async {
    try {
      final runner = HabitRunner.instance;
      final notes = await runner.notes();
      final shield = await runner.shield();
      final phone = await runner.phoneData();
      if (notes == null || shield == null || phone == null) {
        return "Couldn't read everything on this phone. Nothing was saved.";
      }
      final now = DateTime.now();
      final text = jsonEncode({
        'version': version,
        'savedAt': now.millisecondsSinceEpoch,
        'values': app.backupValues,
        'notes': [for (final n in notes) n.toJson()],
        'shield': shield.shield.rules.toJson(),
        'phone': {
          ...jsonDecode(phone) as Map<String, dynamic>,
          'attempts': [
            for (final a in shield.attempts) a.millisecondsSinceEpoch,
          ],
        },
      });
      SavedData.parse(text); // a file that can't be loaded is worth nothing
      final bytes = await runner.seal(text, password);
      if (bytes == null) return "Couldn't lock the file. Nothing was saved.";
      final day = now.toIso8601String().substring(0, 10);
      if (!await write('pushback-$day.backup', bytes)) return null;
      return app.damaged
          ? 'Saved, but some data here was damaged and is not in the file.'
          : 'Saved. Keep the password: without it nobody can open the file.';
    } catch (e) {
      // The message could quote the data.
      debugPrint('SavedFile.save failed: ${e.runtimeType}');
      return "Couldn't save the file.";
    }
  }

  /// The bytes the user chose; null when they changed their mind.
  Future<({Uint8List? bytes, String? error})> choose() async {
    try {
      return (bytes: await pick(), error: null);
    } catch (e) {
      debugPrint('SavedFile.choose failed: ${e.runtimeType}');
      return (bytes: null, error: "Couldn't read that file.");
    }
  }

  /// Reads a file without changing anything. [wrongPassword] means try again.
  Future<({SavedData? data, String? error, bool wrongPassword})> open(
      Uint8List bytes, String password) async {
    final r = await HabitRunner.instance.unseal(bytes, password);
    if (r.text == null) {
      return (
        data: null,
        error: switch (r.error) {
          'wrong_password' => 'Wrong password, or the file is damaged.',
          'not_ours' => 'This is not a file saved by this app.',
          _ => "Couldn't open the file.",
        },
        wrongPassword: r.error == 'wrong_password',
      );
    }
    try {
      return (data: SavedData.parse(r.text!), error: null, wrongPassword: false);
    } catch (e) {
      debugPrint('SavedFile.open failed: ${e.runtimeType}');
      return (
        data: null,
        error: e is NewerFile
            ? 'This file is from a newer version. Update the app first.'
            : 'This file is damaged.',
        wrongPassword: false,
      );
    }
  }

  /// Replaces habits, alarms, streaks and settings; the rest is added to what
  /// is here, so no limit, keyword or used minute is lost. Returns what to say.
  Future<({bool loaded, String text})> load(AppState app, SavedData d) async {
    try {
      final runner = HabitRunner.instance;
      final notes = await runner.notes();
      final shield = (await runner.shield())?.shield;
      if (notes == null || shield == null) {
        return (
          loaded: false,
          text: "Couldn't read what is on this phone. Nothing was changed."
        );
      }
      if (!await runner.addPhoneData(d._phone)) {
        return (
          loaded: false,
          text: "Couldn't load your usage. Nothing was changed."
        );
      }
      await app.restore(d._values, d.savedAt);
      final ids = {for (final n in d._notes) n.id};
      final notesOk = await runner.saveNotes([
        ...d._notes,
        for (final n in notes) if (!ids.contains(n.id)) n,
      ]);
      final shieldOk = await runner.saveShield(shield.change(
          (r) => mergeShield(r, d._shield), now: DateTime.now()));
      final text = switch ((notesOk, shieldOk)) {
        (true, true) => 'Everything is loaded.',
        (false, true) => 'Loaded, but not your notes. Load the file again.',
        (true, false) => 'Loaded, but not Shield. Load the file again.',
        _ => 'Loaded, but not your notes and Shield. Load the file again.',
      };
      return (loaded: true, text: text);
    } catch (e) {
      debugPrint('SavedFile.load failed: ${e.runtimeType}');
      return (loaded: false, text: "Couldn't load the file.");
    }
  }
}
