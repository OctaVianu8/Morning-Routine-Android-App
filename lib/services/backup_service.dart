import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/note.dart';
import 'app_state.dart';
import 'habit_runner.dart';
import 'social/social_models.dart';

/// What the account holds. [rev] changes with every save.
typedef RemoteBackup = ({String rev, String data, DateTime savedAt});

/// The backup document of an account; tests replace it. Every call throws when
/// there is no connection.
class BackupStore {
  const BackupStore();

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      FirebaseFirestore.instance.collection('backups').doc(uid);

  Future<RemoteBackup?> read(String uid) async {
    final d = (await _doc(uid).get(const GetOptions(source: Source.server))).data();
    return d == null
        ? null
        : (
            rev: d['rev'] as String,
            data: d['data'] as String,
            savedAt: (d['savedAt'] as Timestamp).toDate(),
          );
  }

  /// Saves only if [mayReplace] accepts the revision there now (null = none).
  Future<bool> write(String uid, String rev, String data,
          bool Function(String? rev) mayReplace) =>
      FirebaseFirestore.instance.runTransaction((tx) async {
        final now = (await tx.get(_doc(uid))).data()?['rev'] as String?;
        if (!mayReplace(now)) return false;
        tx.set(_doc(uid),
            {'rev': rev, 'data': data, 'savedAt': FieldValue.serverTimestamp()});
        return true;
      });

  /// A transaction, because a plain delete would wait for a connection and
  /// happen long after the user was told it failed.
  Future<void> delete(String uid) =>
      FirebaseFirestore.instance.runTransaction((tx) async {
        await tx.get(_doc(uid));
        tx.delete(_doc(uid));
      });
}

/// Something only the user can decide. Without a [remote] it is whether to back
/// up at all; with one, whether to restore it or, when this phone [hasOwnData],
/// which of the two to keep.
class BackupQuestion {
  const BackupQuestion(this.uid, this.remote, {this.hasOwnData = false});
  final String uid;
  final RemoteBackup? remote;
  final bool hasOwnData;
}

/// What this phone knows about the backup of account [uid].
class _Record {
  _Record(this.uid);
  final String uid;
  bool on = false;

  /// The revision this phone last saved or restored.
  String? rev;

  /// Saves whose answer never came: they may have arrived all the same.
  List<String> tried = [];

  /// Of the data at [rev], to see whether anything changed since.
  String? hash;
  DateTime? savedAt;

  bool mayReplace(String? remote) => remote == rev || tried.contains(remote);

  String toJson() => jsonEncode({
        'uid': uid,
        'on': on,
        'rev': rev,
        'tried': tried,
        'hash': hash,
        'savedAt': savedAt?.millisecondsSinceEpoch,
      });

  static _Record? parse(String? raw) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final at = j['savedAt'] as int?;
      return _Record(j['uid'] as String)
        ..on = j['on'] as bool
        ..rev = j['rev'] as String?
        ..tried = (j['tried'] as List).cast<String>().toList()
        ..hash = j['hash'] as String?
        ..savedAt = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
    } catch (_) {
      return null; // asks again
    }
  }
}

/// Keeps a copy of the app's data in the signed-in account. Never throws.
///
/// One rule keeps data safe: a backup is only replaced by the phone that last
/// saved or restored it. Anything else becomes a [question].
class BackupService extends ChangeNotifier {
  BackupService({this.store = const BackupStore()});
  static final BackupService instance = BackupService();

  static const _key = 'backup';
  static const _timeout = Duration(seconds: 15);

  final BackupStore store;
  late AppState _app;
  late ValueListenable<SocialProfile?> _profile;
  late SharedPreferences _prefs;
  bool _attached = false;
  _Record? _record;
  Timer? _timer;
  Future<void> _queue = Future.value();

  BackupQuestion? question;

  /// Put off until the next start.
  bool later = false;
  bool busy = false;

  /// Why the last save didn't work; null when it did.
  String? error;

  String? get _uid => _attached ? _profile.value?.uid : null;
  _Record? get _mine => _record?.uid == _uid ? _record : null;

  bool get signedIn => _uid != null;
  bool get on => _mine?.on ?? false;
  DateTime? get savedAt => _mine?.savedAt;

  Future<void> attach(
      AppState app, ValueListenable<SocialProfile?> profile) async {
    _app = app;
    _profile = profile;
    _prefs = await SharedPreferences.getInstance();
    _record = _Record.parse(_prefs.getString(_key));
    _attached = true;
    final r = _record;
    if (app.damaged && r != null && r.on) {
      // Forgetting the revision makes the next save ask first.
      r
        ..rev = null
        ..tried = [];
      _store();
    }
    app.addListener(_changed);
    HabitRunner.instance.notesVersion.addListener(_changed);
    HabitRunner.instance.shieldVersion.addListener(_changed);
    profile.addListener(_signedInOrOut);
    _signedInOrOut();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (_attached) {
      _app.removeListener(_changed);
      HabitRunner.instance.notesVersion.removeListener(_changed);
      HabitRunner.instance.shieldVersion.removeListener(_changed);
      _profile.removeListener(_signedInOrOut);
    }
    super.dispose();
  }

  void _signedInOrOut() {
    final uid = _uid;
    if (question?.uid != uid) question = null;
    if (uid == null) {
      _timer?.cancel();
      error = null;
      later = false;
      notifyListeners();
    } else {
      unawaited(catchUp());
    }
  }

  /// Once the question a sign-in raises is answered or put off.
  Future<void> settled() async {
    await _queue;
    if (question == null) return;
    final done = Completer<void>();
    void check() {
      if (question == null && !done.isCompleted) done.complete();
    }

    addListener(check);
    await done.future;
    removeListener(check);
  }

  void _changed() => _saveIn(const Duration(seconds: 5));

  void _saveIn(Duration d) {
    if (!on) return;
    _timer?.cancel();
    _timer = Timer(d, () => unawaited(catchUp()));
  }

  /// Saves what changed, or finds out what to ask. For when the app starts,
  /// returns, or is left.
  Future<void> catchUp() async {
    if (_uid == null || question != null || later) return;
    if (_mine == null) {
      await _run(_look);
    } else if (on) {
      await save();
    }
  }

  /// Null when everything here is in the account, else why not. [force] saves
  /// even when nothing changed.
  Future<String?> save({bool force = false}) => _run(() => _save(force));

  /// One at a time.
  Future<String?> _run(Future<String?> Function() work) {
    final result = _queue.then((_) async {
      busy = true;
      notifyListeners();
      try {
        error = await work();
      } catch (e) {
        debugPrint('BackupService failed: $e');
        error = e is FirebaseException && e.code == 'permission-denied'
            ? 'The server refused the backup.'
            : "Couldn't reach your account. Check your connection.";
        _saveIn(const Duration(minutes: 2));
      }
      busy = false;
      notifyListeners();
      return error;
    });
    _queue = result;
    return result;
  }

  Future<String?> _look() async {
    final uid = _uid;
    if (uid == null) return null;
    final remote = await store.read(uid).timeout(_timeout);
    if (_uid != uid) return null;
    final notes = await HabitRunner.instance.notes();
    question = BackupQuestion(uid, remote,
        hasOwnData:
            _app.hasOwnData || (notes?.any((n) => n.forBlock) ?? false));
    return null;
  }

  Future<String?> _save(bool force) async {
    final r = _mine;
    if (r == null || !r.on) return 'The backup is off.';
    final data = await _payload();
    if (data == null) return "Couldn't read your notes or Shield.";
    // shortcut: one Firestore document holds 1 MB, about ten years of ticks;
    // split it before that.
    if (utf8.encode(data).length > 1000000) return 'Your data is too big to back up.';
    final hash = _hash(data);
    if (!force && r.tried.isEmpty && r.rev != null && r.hash == hash) return null;
    final rev =
        '${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
    r.tried.add(rev);
    _store();
    // Only what was there before may be replaced, not what this try writes.
    if (!await store.write(r.uid, rev, data, r.mayReplace).timeout(_timeout)) {
      r.tried.remove(rev);
      _store();
      await _look();
      later = false;
      return 'Choose which data to keep first.';
    }
    r
      ..rev = rev
      ..tried = []
      ..hash = hash
      ..savedAt = DateTime.now();
    _store();
    return null;
  }

  void _store() {
    final r = _record;
    r == null ? _prefs.remove(_key) : _prefs.setString(_key, r.toJson());
  }

  /// Null when Android gave no answer: a backup without the notes would lose
  /// them.
  Future<String?> _payload() async {
    final notes = await HabitRunner.instance.notes();
    final shield = await HabitRunner.instance.shield();
    if (notes == null || shield == null) return null;
    return jsonEncode({
      'version': 1,
      'values': _app.backupValues,
      'notes': [for (final n in notes) if (n.forBlock) n.toJson()],
      // On or off and nothing else: keywords never leave the phone.
      'shield': shield.shield.rules.on,
    });
  }

  /// FNV-1a.
  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return '${s.length}-$h';
  }

  // ---- answers ----

  void askLater() {
    later = true;
    question = null;
    notifyListeners();
  }

  /// Back this phone up, over the backup in the question if there is one.
  Future<String?> keepPhone(BackupQuestion q) {
    if (q.uid != _uid) return Future.value('You are signed out.');
    _record = _Record(q.uid)
      ..on = true
      ..rev = q.remote?.rev;
    _store();
    question = null;
    return save(force: true);
  }

  void decline(BackupQuestion q) {
    question = null;
    if (q.uid == _uid) {
      _record = _Record(q.uid);
      _store();
    }
    notifyListeners();
  }

  /// Replaces what is on this phone. Returns what to tell the user.
  Future<String> restore(BackupQuestion q) async {
    final remote = q.remote;
    if (remote == null || q.uid != _uid) return 'You are signed out.';
    final Map<String, Object?> values;
    final List<Note> notes;
    final bool shieldOn;
    try {
      final j = jsonDecode(remote.data) as Map<String, dynamic>;
      if ((j['version'] as int) > 1) {
        return 'This backup is from a newer version. Update the app first.';
      }
      values = (j['values'] as Map<String, dynamic>).cast<String, Object?>();
      notes = Note.parseAll(jsonEncode(j['notes']))!;
      shieldOn = j['shield'] as bool;
      await _app.restore(values, remote.savedAt);
    } catch (e) {
      debugPrint('BackupService.restore failed: $e');
      return 'This backup is damaged. Nothing was changed.';
    }
    // From here on this phone and the backup are the same again; whatever
    // still differs, like a limit that stayed, is saved by the next change.
    question = null;
    _record = _Record(q.uid)
      ..on = true
      ..rev = remote.rev
      ..savedAt = remote.savedAt;

    final runner = HabitRunner.instance;
    final here = await runner.notes();
    final notesOk = here != null &&
        await runner.saveNotes([
          for (final n in here) if (!n.forBlock) n,
          ...notes,
        ]);
    final shield = (await runner.shield())?.shield;
    final isOn = shield?.rules.on ?? false;
    var shieldOk = shield != null;
    if (shield != null && shieldOn && !isOn) {
      shieldOk = await runner.saveShield(
          shield.change((r) => r.copyWith(on: true), now: DateTime.now()));
    }
    // Saving now would lose what didn't come back.
    if (!notesOk || !shieldOk) _record!.on = false;
    _store();
    notifyListeners();
    if (!notesOk || !shieldOk) {
      return "Restored, but not your ${!notesOk ? 'notes' : 'Shield switch'}. The backup is now off.";
    }
    _changed();
    return isOn && !shieldOn
        ? 'Restored. Shield is off in the backup, but it stays on here.'
        : 'Restored.';
  }

  // ---- settings ----

  Future<void> setOn(bool value) async {
    final r = _mine;
    if (value && r?.rev == null) {
      // Never agreed to on this phone, so ask.
      _record = null;
      _store();
      later = false;
      await _run(_look);
      return;
    }
    r?.on = value;
    _store();
    notifyListeners();
    if (value) await save();
  }

  /// Asks again what was put off.
  Future<void> askNow() {
    later = false;
    return on ? save() : _run(_look);
  }

  /// Also turns it off, or the next change would save it again.
  Future<String?> delete() => _run(() async {
        final uid = _uid;
        if (uid == null) return 'You are signed out.';
        await store.delete(uid).timeout(_timeout);
        _record = _Record(uid);
        _store();
        return null;
      });
}
