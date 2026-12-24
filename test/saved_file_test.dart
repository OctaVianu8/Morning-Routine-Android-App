import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/design/theme.dart';
import 'package:morning_glory/models/alarm_config.dart';
import 'package:morning_glory/models/limit.dart';
import 'package:morning_glory/models/shield.dart';
import 'package:morning_glory/screens/settings/backup_screen.dart';
import 'package:morning_glory/screens/welcome_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/backup_service.dart';
import 'package:morning_glory/services/saved_file.dart';
import 'package:morning_glory/widgets/old_app_banner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'seed.dart';

String _notes = '[]';
late Map<String, dynamic> _shield;
late Map<String, dynamic> _phone;
List<int> _attempts = [];
Map<String, dynamic>? _added;
String? _fail;
bool _oldApp = false;

Map<String, dynamic> _rules(
        {bool on = false,
        List<String> keywords = const [],
        List<String> allowed = const [],
        bool browsers = true}) =>
    {'on': on, 'keywords': keywords, 'allowed': allowed, 'blockBrowsers': browsers};

String _note(String id, String kind) =>
    '{"id":"$id","text":"$id","spoken":false,"for":"$kind"}';

void _wipe() {
  SharedPreferences.setMockInitialValues({});
  _notes = '[]';
  _shield = _rules();
  _phone = {'days': <String, dynamic>{}, 'history': true, 'scrollCheck': true, 'nights': <dynamic>[]};
  _attempts = [];
  _added = null;
  _fail = null;
}

AppLimit _limit(String id, {int minutes = 30, Strictness s = Strictness.flexible}) =>
    AppLimit(id: id, name: id, packages: const ['com.x'], minutes: minutes, strictness: s);

/// Fills a phone, saves it, and returns the file and what the app held.
Future<(Uint8List, Map<String, Object>)> _saved() async {
  final app = await AppState.load();
  final now = DateTime.now();
  for (var i = 1; i <= 3; i++) {
    for (final h in app.dailyHabits) {
      app.setDoneOn(h.id, true, DateTime(now.year, now.month, now.day - i));
    }
  }
  app.upsertAlarm(AlarmConfig(id: 7, hour: 7, minute: 30, weekdays: {1, 2, 3}));
  app.upsertLimit(_limit('a'));
  app.updateSettings(app.settings.copyWith(pushupTarget: 33));
  _notes = '[${_note('morning', 'alarm')},${_note('block', 'block')}]';
  _shield = _rules(on: true, keywords: ['secret'], allowed: ['ok.com']);
  _phone['days'] = {'2026-12-23': {'apps': {'x': 5}, 'sites': <String, int>{}, 'limits': <String, int>{}}};
  _phone['nights'] = [{'alarmTimeMillis': 1}];
  _attempts = [111, 222];
  Uint8List? file;
  final said = await SavedFile(write: (name, bytes) async {
    expect(name, matches(r'^pushback-\d{4}-\d\d-\d\d\.backup$'));
    file = bytes;
    return true;
  }).save(app, 'password');
  expect(said, startsWith('Saved.'));
  return (file!, app.backupValues);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _wipe();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('morning_glory/habits'),
            (c) async {
      if (c.method == _fail) throw PlatformException(code: 'gone');
      final a = c.arguments;
      switch (c.method) {
        case 'notes':
          return _notes;
        case 'saveNotes':
          _notes = (a as Map)['json'] as String;
        case 'shield':
          return jsonEncode({
            'rules': _shield, 'attempts': _attempts, 'sites': 0, 'browsers': <String>[],
          });
        case 'saveShield':
          _shield = jsonDecode((a as Map)['json'] as String) as Map<String, dynamic>;
        case 'oldApp':
          return _oldApp;
        case 'phoneData':
          return jsonEncode(_phone);
        case 'addPhoneData':
          _added = jsonDecode((a as Map)['json'] as String) as Map<String, dynamic>;
        // The real lock is tested in SealedFileTest.kt.
        case 'seal':
          return utf8.encode('${(a as Map)['password']}|${a['text']}');
        case 'unseal':
          final s = utf8.decode((a as Map)['file'] as Uint8List);
          if (!s.contains('|')) throw PlatformException(code: 'not_ours');
          if (!s.startsWith('${a['password']}|')) {
            throw PlatformException(code: 'wrong_password');
          }
          return s.substring(s.indexOf('|') + 1);
      }
      return null;
    });
  });

  const file = SavedFile();

  test('save, wipe, load: everything is the same', () async {
    final (bytes, before) = await _saved();
    final phone = {..._phone, 'attempts': _attempts};
    _wipe();
    final app = await AppState.load();
    final r = await file.open(bytes, 'password');
    expect(r.error, isNull);
    expect(app.alarms, isEmpty, reason: 'opening changes nothing');
    expect((await file.load(app, r.data!)).text, 'Everything is loaded.');
    expect(app.backupValues, before);
    expect(app.streak, 3);
    expect(app.settings.pushupTarget, 33);
    expect(app.alarms.single.id, 7);
    expect([for (final n in jsonDecode(_notes) as List) (n as Map)['id']],
        ['morning', 'block']);
    expect(_shield, _rules(on: true, keywords: ['secret'], allowed: ['ok.com']));
    expect(_added, phone);
    expect((await AppState.load()).backupValues, before);
  });

  test('loading never makes anything easier or loses a note', () async {
    final (bytes, _) = await _saved(); // limit a: 30 flexible
    _wipe();
    final app = await AppState.load();
    app.upsertLimit(_limit('a', minutes: 5, s: Strictness.locked));
    _notes = '[${_note('here', 'alarm')},${_note('block', 'block')}]';
    _shield = _rules(on: true, keywords: ['mine']);
    final r = await file.open(bytes, 'password');
    await file.load(app, r.data!);
    expect(app.limits.single.minutes, 5);
    expect(app.limits.single.strictness, Strictness.locked);
    expect(_shield, _rules(on: true, keywords: ['mine', 'secret']));
    expect([for (final n in jsonDecode(_notes) as List) (n as Map)['id']],
        ['morning', 'block', 'here']);
  });

  test('no mix of Shield rules is easier than the ones here', () {
    final all = [
      for (final on in [true, false])
        for (final k in [<String>[], ['a'], ['b', 'c']])
          for (final s in [<String>[], ['x.com']])
            for (final b in [true, false])
              ShieldRules(on: on, keywords: k, allowed: s, blockBrowsers: b),
    ];
    for (final here in all) {
      for (final other in all) {
        expect(mergeShield(here, other).isEasierThan(here), isFalse);
      }
    }
  });

  test('a wrong password, another file or a damaged one changes nothing', () async {
    final (bytes, _) = await _saved();
    final whole = jsonDecode(utf8.decode(bytes).substring(9)) as Map<String, dynamic>;
    expect((await file.open(bytes, 'nope')).wrongPassword, isTrue);
    expect((await file.open(utf8.encode('photo'), 'x')).error, contains('not a file'));
    Uint8List of(Object? j) => utf8.encode('password|${jsonEncode(j)}');
    for (final k in whole.keys) {
      final r = await file.open(of({...whole}..remove(k)), 'password');
      expect(r.data, isNull, reason: k);
      expect(r.error, contains('damaged'), reason: k);
    }
    expect((await file.open(of({...whole, 'version': 2}), 'password')).error,
        contains('newer version'));
  });

  test('says so when Android gives no answer', () async {
    final app = await AppState.load();
    var written = false;
    final f = SavedFile(write: (_, _) async => written = true);
    for (final m in ['notes', 'shield', 'phoneData', 'seal']) {
      _fail = m;
      expect(await f.save(app, 'password'), contains('Nothing was saved'), reason: m);
    }
    expect(written, isFalse);
    _fail = null;
    final (bytes, _) = await _saved();
    _wipe();
    final fresh = await AppState.load();
    final d = (await file.open(bytes, 'password')).data!;
    _fail = 'addPhoneData';
    expect((await file.load(fresh, d)).text, contains('Nothing was changed'));
    expect(fresh.alarms, isEmpty);
    _fail = 'saveNotes';
    expect((await file.load(fresh, d)).text, contains('not your notes'));
    _fail = null;
    expect((await file.load(fresh, d)).text, 'Everything is loaded.');
  });

  test('closing the file window saves nothing and says nothing', () async {
    final app = await AppState.load();
    expect(await SavedFile(write: (_, _) async => false).save(app, 'password'), isNull);
    expect((await SavedFile(pick: () async => null).choose()).error, isNull);
  });

  testWidgets('the screen saves and loads, small screen and large text', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final app = await AppState.load();
    app.updateSettings(app.settings.copyWith(pushupTarget: 33));
    Uint8List? disk;
    final b = BackupService();
    addTearDown(b.dispose);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: BackupScreen(
          service: b,
          file: SavedFile(
              write: (_, bytes) async {
                disk = bytes;
                return true;
              },
              pick: () async => disk),
        ),
      ),
    ));
    Future<void> tap(String text) async {
      if (find.text(text).evaluate().isEmpty) {
        await t.scrollUntilVisible(find.text(text), 100,
            scrollable: find.byType(Scrollable).first);
      }
      await t.ensureVisible(find.text(text));
      await t.pumpAndSettle();
      await t.tap(find.text(text));
      await t.pumpAndSettle();
    }

    await tap('Save everything to a file');
    await t.enterText(find.byType(TextField).first, 'short');
    await t.enterText(find.byType(TextField).last, 'other');
    await tap('Save');
    expect(find.text('At least 8 characters'), findsOneWidget);
    expect(find.text('Not the same password'), findsOneWidget);
    expect(disk, isNull);
    await t.enterText(find.byType(TextField).first, 'long enough');
    await t.enterText(find.byType(TextField).last, 'long enough');
    await tap('Save');
    expect(disk, isNotNull);
    expect(find.textContaining('Keep the password'), findsOneWidget);

    app.updateSettings(app.settings.copyWith(pushupTarget: 5));
    await tap('Load a file');
    await t.enterText(find.byType(TextField), 'wrong one');
    await tap('Open');
    expect(find.textContaining('Wrong password'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'long enough');
    await tap('Open');
    expect(find.text('Load this file?'), findsOneWidget);
    expect(app.settings.pushupTarget, 5);
    await tap('Load');
    expect(app.settings.pushupTarget, 33);
    expect(find.text('Everything is loaded.'), findsOneWidget);
  });

  testWidgets('a new install loads the file on its first screen', (t) async {
    final (bytes, before) = (await t.runAsync(_saved))!;
    _wipe();
    final app = (await t.runAsync(AppState.load))!;
    expect(app.welcoming, isTrue);
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
          theme: buildAppTheme(),
          home: WelcomeScreen(file: SavedFile(pick: () async => bytes))),
    ));
    await t.tap(find.text('Load a saved file'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'password');
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Load'));
    await t.pumpAndSettle();
    expect(app.backupValues, before);
    // Nothing to set up any more, only what Android has to allow.
    expect(find.text('Let it do its job'), findsOneWidget);
  });

  testWidgets('Today says so while the old app is still installed', (t) async {
    _oldApp = true;
    addTearDown(() => _oldApp = false);
    await t.pumpWidget(MaterialApp(
        theme: buildAppTheme(), home: const Scaffold(body: OldAppBanner())));
    await t.pumpAndSettle();
    expect(find.textContaining('both apps will ring'), findsOneWidget);
    // Uninstalled in Android's settings, then back here.
    _oldApp = false;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pumpAndSettle();
    expect(find.textContaining('both apps will ring'), findsNothing);
  });
}
