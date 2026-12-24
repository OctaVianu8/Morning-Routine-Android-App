import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:morning_glory/services/app_state.dart';
import 'package:morning_glory/services/tts_service.dart';
import 'package:morning_glory/widgets/briefing_button.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('says Stop until the phone has read it out', (t) async {
    const tts = MethodChannel('flutter_tts');
    const calendar = MethodChannel('morning_glory/calendar');
    final m = t.binding.defaultBinaryMessenger;
    final spoken = <Object?>[];
    m.setMockMethodCallHandler(tts, (c) async {
      if (c.method == 'speak') spoken.add(c.arguments);
      return 1;
    });
    // Holds the briefing back the way slow weather does.
    Completer<Object?>? loading;
    m.setMockMethodCallHandler(calendar, (c) async => loading?.future);
    addTearDown(() {
      m.setMockMethodCallHandler(tts, null);
      m.setMockMethodCallHandler(calendar, null);
    });
    // What Android reports about the speech.
    Future<void> phone(String event) async {
      await m.handlePlatformMessage('flutter_tts',
          tts.codec.encodeMethodCall(MethodCall(event, true)), (_) {});
      await t.pump();
      await t.pump();
    }

    Future<void> tap(String text) async {
      await t.tap(find.text(text).first);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 20));
      }
    }

    SharedPreferences.setMockInitialValues({});
    final app = await AppState.load();
    app.updateSettings(app.settings
        .copyWith(briefingWeather: false, briefingCalendar: true));
    await t.pumpWidget(ChangeNotifierProvider.value(
        value: app,
        child: const MaterialApp(
            home: Column(children: [
          BriefingPlayButton(label: 'Play'),
          BriefingPlayButton(label: 'Play'),
        ]))));

    await tap('Play');
    expect(spoken, hasLength(1));
    await phone('speak.onStart');
    expect(find.text('Stop'), findsNWidgets(2));
    await phone('speak.onComplete');
    expect(find.text('Play'), findsNWidgets(2));

    // Stopped and started again: the late end of the first changes nothing.
    await tap('Play');
    await phone('speak.onStart');
    await tap('Stop');
    expect(find.text('Play'), findsNWidgets(2));
    await tap('Play');
    await phone('speak.onCancel');
    expect(find.text('Stop'), findsNWidgets(2));
    await phone('speak.onStart');

    // Something else speaks instead.
    unawaited(TtsService.instance.speak('Routine complete.'));
    await t.pump();
    await t.pump();
    expect(find.text('Play'), findsNWidgets(2));

    // Stopped while loading: it must not start to talk afterwards.
    await t.pump(const Duration(seconds: 1));
    final before = spoken.length;
    loading = Completer();
    await tap('Play');
    expect(find.text('Stop'), findsNWidgets(2));
    expect(spoken, hasLength(before));
    await tap('Stop');
    loading.complete(null);
    await t.pump(const Duration(seconds: 8));
    expect(spoken, hasLength(before));
    expect(find.text('Play'), findsNWidgets(2));
  });
}
