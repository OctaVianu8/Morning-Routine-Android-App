import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/design/theme.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/habit.dart';
import 'package:morning_glory/models/limit.dart';
import 'package:morning_glory/screens/settings/backup_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/backup_service.dart';
import 'package:morning_glory/services/social/social_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'seed.dart';

/// The server: one backup per account, shared by every "phone" in a test.
class _Server extends BackupStore {
  final docs = <String, RemoteBackup>{};
  bool offline = false;

  /// The save arrives but its answer doesn't.
  bool loseAnswer = false;
  int writes = 0;

  @override
  Future<RemoteBackup?> read(String uid) async {
    if (offline) throw TimeoutException('offline');
    return docs[uid];
  }

  @override
  Future<bool> write(String uid, String rev, String data,
      bool Function(String?) mayReplace) async {
    if (offline) throw TimeoutException('offline');
    if (!mayReplace(docs[uid]?.rev)) return false;
    writes++;
    docs[uid] = (rev: rev, data: data, savedAt: DateTime.now());
    if (loseAnswer) throw TimeoutException('no answer');
    return true;
  }

  @override
  Future<void> delete(String uid) async {
    if (offline) throw TimeoutException('offline');
    docs.remove(uid);
  }
}

String _notes = '[]';
Map<String, dynamic>? _shield;
bool _android = true;

const _me = SocialProfile(uid: 'me', displayName: 'Me', friendCode: 'MG-AAAA');
const _other = SocialProfile(uid: 'other', displayName: 'O', friendCode: 'MG-BBBB');

Map<String, dynamic> _rules({bool on = false, List<String> keywords = const []}) =>
    {'on': on, 'keywords': keywords, 'allowed': <String>[], 'blockBrowsers': true};

String _note(String id, String kind) =>
    '{"id":"$id","text":"$id","spoken":false,"for":"$kind"}';

/// A phone with nothing on it.
void _wipe() {
  SharedPreferences.setMockInitialValues({});
  _notes = '[]';
  _shield = _rules();
}

Future<(AppState, BackupService, ValueNotifier<SocialProfile?>)> _phone(
    _Server server, {SocialProfile? user = _me, WidgetTester? tester}) async {
  final app = await AppState.load();
  final b = BackupService(store: server);
  addTearDown(b.dispose);
  final profile = ValueNotifier<SocialProfile?>(user);
  await b.attach(app, profile);
  await (tester == null ? pumpEventQueue() : tester.pump());
  return (app, b, profile);
}

AppLimit _limit(String id, {int minutes = 30, Strictness s = Strictness.flexible}) =>
    AppLimit(id: id, name: id, packages: const ['com.x'], minutes: minutes, strictness: s);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _wipe();
    _android = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('morning_glory/habits'),
            (c) async {
      if (!_android) throw PlatformException(code: 'gone');
      switch (c.method) {
        case 'notes':
          return _notes;
        case 'saveNotes':
          _notes = (c.arguments as Map)['json'] as String;
        case 'shield':
          return jsonEncode({
            'rules': _shield, 'attempts': <int>[], 'sites': 0, 'browsers': <String>[],
          });
        case 'saveShield':
          _shield = jsonDecode((c.arguments as Map)['json'] as String)
              as Map<String, dynamic>;
      }
      return null;
    });
  });

  /// Sets up a phone, backs it up and returns what was saved.
  Future<Map<String, Object>> backedUp(_Server server) async {
    final (app, b, _) = await _phone(server);
    final now = DateTime.now();
    for (var i = 1; i <= 3; i++) {
      for (final h in app.dailyHabits) {
        app.setDoneOn(h.id, true, DateTime(now.year, now.month, now.day - i));
      }
    }
    app.upsertAlarm(AlarmConfig(id: 7, hour: 7, minute: 30, weekdays: {1, 2, 3}));
    app.upsertLimit(_limit('a'));
    app.upsertLimit(_limit('f', s: Strictness.firm));
    app.updateSettings(app.settings.copyWith(pushupTarget: 33, sleepMinutes: 450));
    _notes = '[${_note('morning', 'alarm')},${_note('block', 'block')}]';
    _shield = _rules(on: true, keywords: ['secret']);
    expect(await b.keepPhone(b.question!), isNull);
    return app.backupValues;
  }

  test('asks before the first backup, and saves nothing until then', () async {
    final server = _Server();
    final (app, b, _) = await _phone(server);
    expect(b.question!.remote, isNull);
    app.updateSettings(app.settings.copyWith(pushupTarget: 5));
    await b.catchUp();
    expect(server.docs, isEmpty);
    b.decline(b.question!);
    await b.catchUp();
    expect(server.docs, isEmpty);
    // Not asked again after a restart.
    final (_, b2, _) = await _phone(server);
    expect(b2.question, isNull);
    expect(b2.on, isFalse);
  });

  test('save, wipe, restore: everything is the same', () async {
    final server = _Server();
    final before = await backedUp(server);
    _wipe();
    final (app, b, _) = await _phone(server);
    expect(b.question!.remote, isNotNull);
    expect(b.question!.hasOwnData, isFalse);
    expect(await b.restore(b.question!), 'Restored.');
    expect(app.backupValues, before);
    expect(app.streak, 3);
    expect(app.bestStreak, 3);
    expect(app.settings.pushupTarget, 33);
    expect(app.settings.sleepMinutes, 450);
    expect(app.alarms.single.id, 7);
    expect(app.limits.map((l) => l.strictness),
        [Strictness.flexible, Strictness.firm]);
    expect(_notes, contains('"block"'));
    expect(_notes, isNot(contains('morning')));
    expect(_shield!['on'], isTrue);
    expect(_shield!['keywords'], isEmpty);
    // Also after a restart, and nothing is left to save or ask.
    final (again, b2, _) = await _phone(server);
    expect(again.backupValues, before);
    expect(b2.question, isNull);
    expect(b2.on, isTrue);
  });

  test('signing in is settled only once the data is back', () async {
    final server = _Server();
    await backedUp(server);
    _wipe();
    final (app, b, profile) = await _phone(server, user: null);
    profile.value = _me;
    var settled = false;
    final wait = b.settled().then((_) => settled = true);
    await pumpEventQueue();
    expect(settled, isFalse, reason: 'the question is still open');
    expect(b.question!.hasOwnData, isFalse, reason: 'a clean restore');
    await b.restore(b.question!);
    await wait;
    expect(app.hasOwnData, isTrue);

    // Without a question there is nothing to wait for.
    await b.settled();
  });

  test('keywords and morning notes never leave the phone', () async {
    final server = _Server();
    await backedUp(server);
    final data = server.docs['me']!.data;
    expect(data, isNot(contains('secret')));
    expect(data, isNot(contains('morning"')));
    expect((jsonDecode(data) as Map)['shield'], isTrue);
  });

  test('a damaged or half backup changes nothing', () async {
    final server = _Server();
    await backedUp(server);
    final good = server.docs['me']!;
    final whole = jsonDecode(good.data) as Map<String, dynamic>;
    Map<String, dynamic> without(String k) =>
        {...whole, 'values': {...whole['values'] as Map}..remove(k)};
    Map<String, dynamic> with_(String k, Object v) =>
        {...whole, 'values': {...whole['values'] as Map, k: v}};
    for (final data in [
      good.data.substring(0, good.data.length ~/ 2),
      '{}',
      '[]',
      jsonEncode({...whole}..remove('notes')),
      jsonEncode({...whole}..remove('shield')),
      jsonEncode(without('requiredHabits')),
      jsonEncode(with_('alarms', '[{"id":"x"}]')),
      jsonEncode(with_('completions', '{"2026-01-01":5}')),
      jsonEncode(with_('dontRuns', '{"2026-01-01":{"a":"x"}}')),
      jsonEncode(with_('bestStreak', 'many')),
      jsonEncode(with_('backup', '{}')),
      jsonEncode({...whole, 'version': 2}),
    ]) {
      _wipe();
      final (app, b, _) = await _phone(server);
      app.upsertLimit(_limit('mine'));
      final before = app.backupValues;
      final q = BackupQuestion('me', (rev: 'r', data: data, savedAt: DateTime.now()));
      final said = await b.restore(q);
      expect(said, anyOf(contains('Nothing was changed'), contains('newer version')),
          reason: data);
      expect(app.backupValues, before, reason: data);
      expect(b.on, isFalse);
      b.decline(b.question!);
    }
  });

  test('a restore cut off by a crash is finished at the next start', () async {
    final server = _Server();
    final before = await backedUp(server);
    SharedPreferences.setMockInitialValues({
      'restoring': jsonEncode(before),
      'bestStreak': 1,
      'dontRuns': '{}',
    });
    final app = await AppState.load();
    expect(app.backupValues, before);
    expect((await SharedPreferences.getInstance()).containsKey('restoring'), isFalse);
  });

  test('own data here and in the account: asks, never picks', () async {
    final server = _Server();
    await backedUp(server);
    final saved = server.docs['me'];
    _wipe();
    final (app, _, _) = await _phone(server, user: null);
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    final (app2, b, _) = await _phone(server);
    expect(b.question!.hasOwnData, isTrue);
    app2.updateSettings(app2.settings.copyWith(pushupTarget: 10));
    await b.catchUp();
    expect(server.docs['me'], saved);
    b.askLater();
    await b.catchUp();
    expect(server.docs['me'], saved);
    expect(b.question, isNull);
    await b.askNow();
    expect(await b.keepPhone(b.question!), isNull);
    expect(server.docs['me']!.data, contains('pushupTarget\\":10'));
  });

  test('another phone that saved meanwhile is not overwritten', () async {
    final server = _Server();
    final (app, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    final theirs = (rev: 'theirs', data: '{}', savedAt: DateTime.now());
    server.docs['me'] = theirs;
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    expect(await b.save(), isNotNull);
    expect(server.docs['me'], theirs);
    expect(b.question!.remote, theirs);
  });

  test('deleted from another phone: asks instead of putting it back', () async {
    final server = _Server();
    final (app, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    server.docs.clear();
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    expect(await b.save(), isNotNull);
    expect(server.docs, isEmpty);
    expect(b.question!.remote, isNull);
  });

  test('offline changes are saved later, also after a restart', () async {
    final server = _Server();
    final (app, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    server.offline = true;
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    expect(await b.save(), contains('connection'));
    server.offline = false;
    final (_, b2, _) = await _phone(server);
    expect(b2.question, isNull);
    expect(b2.error, isNull);
    expect(server.docs['me']!.data, contains('pushupTarget\\":9'));
  });

  test('a save whose answer was lost is not taken for another phone', () async {
    final server = _Server();
    final (app, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    server.loseAnswer = true;
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    expect(await b.save(), isNotNull);
    server.loseAnswer = false;
    final (_, b2, _) = await _phone(server);
    expect(b2.question, isNull);
    expect(b2.error, isNull);
  });

  test('nothing changed, nothing sent; the button sends anyway', () async {
    final server = _Server();
    final (_, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    expect(server.writes, 1);
    expect(await b.save(), isNull);
    expect(server.writes, 1);
    expect(await b.save(force: true), isNull);
    expect(server.writes, 2);
  });

  test('without the notes from Android there is no backup', () async {
    final server = _Server();
    await backedUp(server);
    final saved = server.docs['me'];
    _android = false;
    final (app, b, _) = await _phone(server);
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    expect(await b.save(), contains('notes'));
    expect(server.docs['me'], saved);
  });

  test('Firm and Locked limits here stay; flexible ones are replaced', () async {
    final server = _Server();
    await backedUp(server); // a: 30 flexible, f: 30 firm
    _wipe();
    final (app, b, _) = await _phone(server);
    app.upsertLimit(_limit('a', minutes: 5, s: Strictness.locked));
    app.upsertLimit(_limit('mine', s: Strictness.firm));
    app.upsertLimit(_limit('easy'));
    await b.restore(b.question!);
    expect({for (final l in app.limits) l.id: l.minutes},
        {'a': 5, 'mine': 30, 'f': 30});
    expect(app.limits.first.strictness, Strictness.locked);
  });

  test('Shield on here, off in the backup: stays on and says so', () async {
    final server = _Server();
    final (_, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    _wipe();
    _shield = _rules(on: true, keywords: ['mine']);
    final (_, b2, _) = await _phone(server);
    expect(await b2.restore(b2.question!), contains('stays on'));
    expect(_shield, _rules(on: true, keywords: ['mine']));
  });

  test('morning notes here survive a restore', () async {
    final server = _Server();
    await backedUp(server);
    _wipe();
    _notes = '[${_note('here', 'alarm')},${_note('old', 'block')}]';
    final (_, b, _) = await _phone(server);
    expect(b.question!.hasOwnData, isTrue);
    await b.restore(b.question!);
    expect([for (final n in jsonDecode(_notes) as List) (n as Map)['id']],
        ['here', 'block']);
  });

  test('restored alarms: a passed one-time one is off, a lost sound is gone', () async {
    final app = await AppState.load();
    final now = DateTime.now();
    final soon = now.add(const Duration(hours: 2));
    app.upsertAlarm(AlarmConfig(
        id: 1, hour: soon.hour, minute: soon.minute, customSoundPath: '/no/such.mp3',
        customSoundName: 'x'));
    app.upsertAlarm(AlarmConfig(id: 2, hour: 7, minute: 0, weekdays: {1}));
    final values = app.backupValues;
    await app.restore(values, now);
    expect(app.alarmById(1)!.enabled, isTrue);
    expect(app.alarmById(1)!.hasCustomSound, isFalse);
    await app.restore(values, now.subtract(const Duration(days: 3)));
    expect(app.alarmById(1)!.enabled, isFalse);
    expect(app.alarmById(2)!.enabled, isTrue);
  });

  test('damaged data here does not replace the good backup', () async {
    final server = _Server();
    await backedUp(server);
    final saved = server.docs['me'];
    final p = await SharedPreferences.getInstance();
    await p.setString('completions', '{broken');
    final (_, b, _) = await _phone(server);
    expect(server.docs['me'], saved);
    expect(b.question!.remote, saved);
    expect(await b.restore(b.question!), startsWith('Restored'));
    expect((await AppState.load()).streak, 3);
  });

  test('signing out and in again needs no question; another account does', () async {
    final server = _Server();
    final (_, b, profile) = await _phone(server);
    await b.keepPhone(b.question!);
    profile.value = null;
    expect(b.on, isFalse);
    profile.value = _me;
    await pumpEventQueue();
    expect(b.question, isNull);
    expect(b.on, isTrue);
    profile.value = _other;
    await pumpEventQueue();
    expect(b.question!.uid, 'other');
    expect(server.docs.keys, ['me']);
  });

  test('delete removes it and turns the backup off', () async {
    final server = _Server();
    final (app, b, _) = await _phone(server);
    await b.keepPhone(b.question!);
    server.offline = true;
    expect(await b.delete(), isNotNull);
    expect(b.on, isTrue);
    server.offline = false;
    expect(await b.delete(), isNull);
    app.updateSettings(app.settings.copyWith(pushupTarget: 9));
    await b.catchUp();
    expect(server.docs, isEmpty);
    expect(b.on, isFalse);
    // Turning it on again asks first.
    await b.setOn(true);
    expect(b.question, isNotNull);
    expect(server.docs, isEmpty);
  });

  test('a new install has no data of its own; any use gives it some', () async {
    final app = await AppState.load();
    expect(app.hasOwnData, isFalse);
    app.setDone(Habit.recommended.first.id, true);
    expect(app.hasOwnData, isTrue);
  });

  group('screens', () {
    Future<void> show(WidgetTester tester, BackupService b, {double scale = 1}) async {
      tester.view.physicalSize = const Size(320, 1200);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(MaterialApp(
          theme: buildAppTheme(), home: BackupScreen(service: b)));
      await tester.pump();
    }

    testWidgets('signed out, on, and an answer from each dialog', (tester) async {
      final server = _Server();
      final (app, b, profile) =
          await _phone(server, user: null, tester: tester);
      await show(tester, b, scale: 2);
      expect(find.text('Sign in with Google'), findsOneWidget);

      Future<void> ask(String button) async {
        final done = askBackupQuestion(
            tester.element(find.byType(BackupScreen)), b, b.question!);
        await tester.pumpAndSettle();
        await tester.tap(find.text(button));
        await tester.pumpAndSettle();
        await done;
      }

      profile.value = _me;
      await tester.pumpAndSettle();
      await ask('Back up');
      expect(server.docs, hasLength(1));
      expect(b.on, isTrue);
      expect(find.text('Back up now'), findsOneWidget);
      expect(find.textContaining('today'), findsOneWidget);

      // A second phone's save: choose, first later, then the backup.
      server.docs['me'] = (
        rev: 'x',
        data: server.docs['me']!.data,
        savedAt: DateTime.now(),
      );
      app.updateSettings(app.settings.copyWith(pushupTarget: 9));
      await b.save();
      await ask('Not now');
      expect(find.text('Choose what to keep'), findsOneWidget);
      await b.askNow();
      await ask('Use the backup');
      expect(app.settings.pushupTarget, 20);
      expect(find.text('Restored.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });
  });
}
