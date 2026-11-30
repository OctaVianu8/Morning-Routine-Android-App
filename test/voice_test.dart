import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/models/app_settings.dart';
import 'package:morning_glory/screens/voice_picker_screen.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/tts_service.dart';
import 'package:morning_glory/services/voice_utils.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, String> _v(String name, String locale,
        {String q = 'high', String net = '0', String features = ''}) =>
    {
      'name': name,
      'locale': locale,
      'quality': q,
      'latency': 'normal',
      'network_required': net,
      'features': features,
    };

void main() {
  group('AppSettings tts', () {
    test('defaults and legacy json', () {
      final s = AppSettings.fromJson({'pushupTarget': 12});
      expect(s.ttsEngine, isNull);
      expect(s.ttsVoiceName, isNull);
      expect(s.ttsVoiceLocale, isNull);
      expect(s.ttsRate, 0.5);
      expect(s.ttsPitch, 1.0);
    });

    test('round trip and clear', () {
      final s = const AppSettings().copyWith(
        ttsEngine: 'com.google.android.tts',
        ttsVoiceName: 'en-us-x-iom-local',
        ttsVoiceLocale: 'en-US',
        ttsRate: 0.42,
        ttsPitch: 0.8,
      );
      final r = AppSettings.fromJson(s.toJson());
      expect(r.ttsEngine, 'com.google.android.tts');
      expect(r.ttsVoiceName, 'en-us-x-iom-local');
      expect(r.ttsVoiceLocale, 'en-US');
      expect(r.ttsRate, 0.42);
      expect(r.ttsPitch, 0.8);
      final c = r.copyWith(clearTtsVoice: true, clearTtsEngine: true);
      expect(c.ttsVoiceName, isNull);
      expect(c.ttsVoiceLocale, isNull);
      expect(c.ttsEngine, isNull);
      expect(c.ttsRate, 0.42);
    });
  });

  test('configKey ignores unrelated settings, tracks tts ones', () {
    const a = AppSettings();
    expect(TtsService.configKey(a),
        TtsService.configKey(a.copyWith(pushupTarget: 30, voiceEnabled: false)));
    expect(TtsService.configKey(a),
        isNot(TtsService.configKey(a.copyWith(ttsRate: 0.6))));
    expect(TtsService.configKey(a),
        isNot(TtsService.configKey(a.copyWith(ttsVoiceName: 'x', ttsVoiceLocale: 'en-US'))));
  });

  group('voice utils', () {
    test('labels', () {
      expect(voiceLabel('en-us-x-iom-local', 'en-US'), 'English (US) · iom');
      expect(voiceLabel('en-gb-x-rjs-network', 'en-GB'), 'English (UK) · rjs');
      expect(voiceLabel('en-US-SMTf00', 'en-US'), 'English (US) · SMTf00');
      expect(voiceLabel('en-AU-language', 'en-AU'), 'English (AU) · language');
      expect(voiceLabel('en-US', 'en-US'), 'English (US)');
      expect(engineLabel('com.samsung.SMT'), 'Samsung text-to-speech');
      expect(engineLabel('com.google.android.tts'), 'Speech Services by Google');
      expect(engineLabel('x.y'), 'x.y');
    });

    test('friendly label numbers voices per locale by sorted name', () {
      final raw = [
        _v('en-us-x-iom-local', 'en-US'),
        _v('en-us-x-iol-local', 'en-US'),
        _v('en-us-x-tpd-network', 'en-US'),
        _v('en-gb-x-rjs-local', 'en-GB'),
      ];
      expect(friendlyVoiceLabel('en-us-x-iol-local', 'en-US', raw),
          'English (US) · Voice 1');
      expect(friendlyVoiceLabel('en-us-x-iom-local', 'en_US', raw),
          'English (US) · Voice 2');
      expect(friendlyVoiceLabel('en-us-x-tpd-network', 'en-US', raw),
          'English (US) · Voice 3');
      expect(friendlyVoiceLabel('en-gb-x-rjs-local', 'en-GB', raw),
          'English (UK) · Voice 1');
      expect(friendlyVoiceLabel('missing', 'en-US', raw), 'English (US)');
    });

    test('filters english, groups, sorts', () {
      final groups = groupEnglishVoices([
        _v('en-gb-x-rjs-local', 'en-GB'),
        _v('de-de-x-nfh-local', 'de-DE'),
        _v('en-us-x-tpd-network', 'en-US', net: '1', q: 'very high'),
        _v('en-us-x-iom-local', 'en-US'),
        _v('en-us-x-iol-local', 'en-US', q: 'normal'),
        _v('en-AU-x-aub-local', 'en_AU'),
        _v('en-us-x-iom-local', 'en-US'), // duplicate
        {'name': '', 'locale': 'en-US'},
      ]);
      expect(groups.map((g) => g.locale), ['en-US', 'en-GB', 'en-AU']);
      expect(groups.first.voices.map((v) => v.name),
          ['en-us-x-iom-local', 'en-us-x-iol-local', 'en-us-x-tpd-network']);
      expect(groups.first.voices.last.offline, isFalse);
      expect(groups.first.voices.first.offline, isTrue);
      expect(groups.first.title, 'English (US)');
    });

    test('not installed sorts after installed; empty input', () {
      final g = groupEnglishVoices([
        _v('en-us-x-aaa-local', 'en-US', features: 'notInstalled'),
        _v('en-us-x-bbb-local', 'en-US', features: 'networkTimeoutMs\tretryCount'),
      ]);
      expect(g.single.voices.first.name, 'en-us-x-bbb-local');
      expect(g.single.voices.last.notInstalled, isTrue);
      expect(groupEnglishVoices(const []), isEmpty);
    });
  });

  testWidgets('picker shows empty state without plugin, no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = await AppState.load();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: VoicePickerScreen()),
    ));
    // Missing-plugin channel calls only complete in real async.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('No English voices found'), findsOneWidget);
    expect(find.text('Get more voices', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
