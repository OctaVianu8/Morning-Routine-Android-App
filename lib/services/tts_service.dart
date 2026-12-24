import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../models/app_settings.dart';

/// Thin, never-throwing wrapper around flutter_tts.
///
/// flutter_tts on Android: `setEngine` creates a brand-new TextToSpeech
/// instance and its future completes once that instance is initialised (it
/// errors if init fails). Language, voice, rate and pitch belong to the
/// instance, so they are (re)applied after every engine change.
class TtsService {
  TtsService._() {
    // The end of a sentence that was cut off can arrive late, so only one that
    // has started can end.
    void ended() => _started ? _end() : null;
    _tts.setStartHandler(() => _started = true);
    _tts.setCompletionHandler(ended);
    _tts.setCancelHandler(ended);
    _tts.setErrorHandler((_) => _end());
  }
  static final TtsService instance = TtsService._();

  static const sampleText = "Good morning. Twenty pushups. Let's go.";

  final FlutterTts _tts = FlutterTts();
  bool enabled = true;
  bool _inited = false;

  /// Open while the last text is being read out.
  Completer<void>? _speech;
  bool _started = false;

  void _end() {
    _speech?.complete();
    _speech = null;
  }

  AppSettings _settings = const AppSettings();
  Future<void> _queue = Future.value();

  /// Engine currently running in the plugin (null = the plugin's startup one).
  String? _activeEngine;
  String? _defaultEngine;

  static bool get _android => !kIsWeb && Platform.isAndroid;

  Future<void> init() async {
    if (_inited) return;
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(AppSettings.defaultTtsRate);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      if (!kIsWeb && Platform.isIOS) {
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
            IosTextToSpeechAudioCategoryOptions.duckOthers,
          ],
        );
      }
      _inited = true;
    } catch (e) {
      debugPrint('TtsService.init failed: $e');
    }
  }

  /// Applies engine, voice, rate and pitch. Calls are serialised; safe to call
  /// on every settings change. Never throws.
  Future<void> apply(AppSettings s) {
    _settings = s;
    return _queue = _queue.then((_) async {
      // No-op when nothing TTS-relevant changed: must not re-send
      // language/voice/rate while speech is in progress.
      if (_appliedKey == configKey(_settings)) return;
      await _applyNow();
    }).catchError((Object e) {
      debugPrint('TtsService.apply failed: $e');
    });
  }

  Future<T?> _guard<T>(Future<T> Function() f, String what) async {
    try {
      return await f();
    } catch (e) {
      // MissingPluginException (tests, no engine) lands here too.
      debugPrint('TtsService.$what failed: $e');
      return null;
    }
  }

  String? _appliedKey;

  /// The settings values that affect the engine; equal keys need no re-apply.
  @visibleForTesting
  static String configKey(AppSettings s) =>
      '${s.ttsEngine}|${s.ttsVoiceName}|${s.ttsVoiceLocale}|${s.ttsRate}|${s.ttsPitch}';

  Future<void> _applyNow() async {
    final s = _settings;
    _appliedKey = null;
    if (!_inited) await init();
    if (_android) await _applyEngine(s.ttsEngine);
    await _guard(() => _tts.setLanguage('en-US'), 'setLanguage');
    await _applyVoice(s.ttsVoiceName, s.ttsVoiceLocale);
    await _guard(() => _tts.setSpeechRate(s.ttsRate), 'setSpeechRate');
    await _guard(() => _tts.setPitch(s.ttsPitch), 'setPitch');
    if (_inited) _appliedKey = configKey(s);
  }

  Future<void> _applyEngine(String? wanted) async {
    _defaultEngine ??= await _guard<String?>(() async {
      final d = await _tts.getDefaultEngine;
      return d is String ? d : null;
    }, 'getDefaultEngine');
    final target = wanted ?? _defaultEngine;
    if (target == null || target == (_activeEngine ?? _defaultEngine)) return;
    final ok = await _setEngine(target);
    _end(); // the old engine says nothing more
    if (ok) {
      _activeEngine = target;
      return;
    }
    // Broken engine: go back to the system default so the alarm still talks.
    final d = _defaultEngine;
    if (d != null && d != target && await _setEngine(d)) _activeEngine = d;
  }

  Future<bool> _setEngine(String engine) async {
    try {
      // Completes when the new TextToSpeech instance finished initialising.
      await _tts.setEngine(engine).timeout(const Duration(seconds: 10));
      return true;
    } catch (e) {
      debugPrint('TtsService.setEngine($engine) failed: $e');
      return false;
    }
  }

  Future<void> _applyVoice(String? name, String? locale) async {
    if (name == null || locale == null) {
      await _guard(() => _tts.clearVoice(), 'clearVoice');
      return;
    }
    // The plugin's setVoice returns 0 when the voice is not (or no longer)
    // available; keep the saved choice and fall back to the default voice.
    final r = await _guard(
        () => _tts.setVoice({'name': name, 'locale': locale}), 'setVoice');
    if (r != 1) await _guard(() => _tts.clearVoice(), 'clearVoice');
  }

  /// Installed engine packages (Android) and the system default.
  Future<({List<String> engines, String? defaultEngine})> listEngines() async {
    if (!_android) return (engines: <String>[], defaultEngine: null);
    final raw = await _guard(() async => await _tts.getEngines, 'getEngines');
    final d = await _guard(() async => await _tts.getDefaultEngine, 'getDefaultEngine');
    return (
      engines: raw is List ? raw.map((e) => e.toString()).toList() : <String>[],
      defaultEngine: d is String ? d : null,
    );
  }

  /// Raw voice maps of the running engine (empty on any failure). Waits for
  /// pending [apply] calls so an engine switch has finished initialising.
  Future<List<Object?>> listVoices() async {
    await _queue;
    final raw = await _guard(() async => await _tts.getVoices, 'getVoices');
    return raw is List ? raw.cast<Object?>() : <Object?>[];
  }

  /// Speaks [text] with an arbitrary voice/rate/pitch without touching the
  /// saved settings; the saved configuration is restored afterwards.
  Future<void> preview(
    String text, {
    String? voiceName,
    String? voiceLocale,
    double? rate,
    double? pitch,
  }) {
    return _queue = _queue.then((_) async {
      try {
        if (!_inited) await init();
        await stop();
        await _applyVoice(voiceName, voiceLocale);
        await _guard(
            () => _tts.setSpeechRate(rate ?? _settings.ttsRate), 'setSpeechRate');
        await _guard(() => _tts.setPitch(pitch ?? _settings.ttsPitch), 'setPitch');
        // Wait for the sample to finish before restoring the saved voice.
        await _guard(() => _tts.awaitSpeakCompletion(true), 'awaitSpeakCompletion');
        await _tts.speak(text).timeout(const Duration(seconds: 20));
      } catch (e) {
        debugPrint('TtsService.preview failed: $e');
      } finally {
        await _guard(() => _tts.awaitSpeakCompletion(false), 'awaitSpeakCompletion');
        await _applyNow();
      }
    }).catchError((Object e) {
      debugPrint('TtsService.preview failed: $e');
    });
  }

  Future<void> speak(String text) async => _say(text);

  /// Like [speak], but waits until it was read out, stopped or replaced.
  Future<void> speakToEnd(String text) async => (await _say(text))?.future;

  Future<Completer<void>?> _say(String text) async {
    if (!enabled || text.trim().isEmpty) return null;
    if (!_inited) await init();
    await stop();
    _end();
    _started = false;
    final speech = _speech = Completer<void>();
    try {
      await _tts.speak(text);
    } catch (e) {
      debugPrint('TtsService.speak failed: $e');
      if (_speech == speech) _end();
    }
    return speech;
  }

  Future<void> stop() async {
    _end();
    try {
      await _tts.stop();
    } catch (e) {
      debugPrint('TtsService.stop failed: $e');
    }
  }
}
