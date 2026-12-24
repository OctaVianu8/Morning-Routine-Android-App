import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../services/time_format.dart';
import '../models/alarm_config.dart';
import '../models/habit.dart';
import '../models/note.dart';
import '../pushup/light_check.dart';
import '../pushup/pose_camera_view.dart';
import '../pushup/pushup_counter.dart';
import '../services/alarm_scheduler.dart';
import '../services/app_state.dart';
import '../services/briefing_service.dart';
import '../services/habit_runner.dart';
import '../services/sound_service.dart';
import '../services/test_alarm.dart';
import '../services/tts_service.dart';
import 'alarm_note_screen.dart';
import 'math_challenge_screen.dart';
import 'settings/test_alarm_screen.dart';

/// Full-screen screen shown while an alarm rings. Stops the alarm only after
/// the pushup target is reached (or the math escape hatch is solved).
class RingScreen extends StatefulWidget {
  const RingScreen({super.key, required this.alarmId, this.practice = false});
  final int alarmId;
  final bool practice;

  @override
  State<RingScreen> createState() => _RingScreenState();
}

class _RingScreenState extends State<RingScreen> {
  late final AppState _app;
  late final int _target;
  late final DateTime _opened;
  AlarmConfig? _alarm;
  Timer? _clock;
  DateTime _now = DateTime.now();
  int _count = 0;
  PushupPhase _phase = PushupPhase.noBody;
  bool _finished = false;
  bool _success = false;
  bool _cameraProblem = false;
  bool _dark = false;
  bool _saidDark = false;

  /// A test alarm: rings for real, but leaves no trace in the app.
  bool get _test => widget.alarmId == testAlarmId;
  DateTime? _rangAt, _shownAt;
  bool? _locked;
  bool _sawBody = false;

  /// Stopped with math from the start: no camera.
  late final bool _math;

  @override
  void initState() {
    super.initState();
    _app = context.read<AppState>();
    _opened = DateTime.now();
    _alarm = _app.alarmById(widget.alarmId);
    _target = widget.practice
        ? _app.settings.pushupTarget
        : (_test ? TestAlarm.instance.pushups : null) ??
            _app.pushupTargetFor(widget.alarmId);
    _math = !widget.practice &&
        (_test ? TestAlarm.instance.math : _alarm?.math ?? false);
    if (_test) {
      unawaited(HabitRunner.instance.ringInfo(testAlarmId).then((r) {
        _rangAt = r.rangAt;
        _locked = r.locked;
      }));
      _noteShown();
    }
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // The phone is usually propped up on the floor, often sideways. Letting the
    // UI rotate keeps the camera image upright, which the posture check needs.
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _sayDark();
      if (_test) {
        _noteShown();
        if (_now.difference(_opened) >= testRingsAtMost) _finishTest();
      }
    });
    if (!widget.practice) {
      BriefingService.instance.prefetch(_app);
      final t = DateFormat.jm().format(_opened);
      TtsService.instance
          .speak("Good morning! It's $t. ${_math ? 'Solve $_problems' : 'Do $_target pushups'} to stop the alarm.");
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  String get _problems {
    final n = _app.settings.mathProblems;
    return n == 1 ? '1 math problem' : '$n math problems';
  }

  /// Without permission to cover the lock screen, this screen exists but stays
  /// behind it.
  void _noteShown() {
    if (switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      _ => false,
    }) {
      _shownAt ??= DateTime.now();
    }
  }

  Future<void> _finishTest({bool pushupsDone = false, bool done = false}) async {
    if (_finished) return;
    _finished = true;
    if (mounted && done) setState(() => _success = true);
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    await TestAlarm.instance.finish(judgeTest(
      planned: TestAlarm.instance.pending ?? _rangAt ?? _opened,
      rangAt: _rangAt,
      openedAt: _opened,
      shownAt: _shownAt,
      locked: _locked,
      cameraProblem: _cameraProblem,
      sawBody: _sawBody,
      pushupsDone: pushupsDone,
      math: _math,
      mathDone: done && !pushupsDone,
    ));
    await AlarmScheduler.instance.stop(testAlarmId);
    if (done) {
      SoundService.instance.success();
      _speakAfter(null);
      await Future<void>.delayed(const Duration(seconds: 2));
    } else {
      unawaited(TtsService.instance.stop());
    }
    if (!mounted) return;
    // The math problems may be on top.
    nav.popUntil((r) => r == route);
    if (TestAlarmScreen.showing) return nav.pop();
    unawaited(nav.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const TestAlarmScreen())));
  }

  /// The briefing or a short message, after [note] if there is one.
  void _speakAfter(Note? note) {
    if (_app.settings.briefingEnabled) {
      unawaited(
          BriefingService.instance.speak(_app, afterAlarm: true, note: note));
      return;
    }
    final msg = StringBuffer();
    if (_app.settings.speakHabitsAfterAlarm) {
      final remaining = _app.dailyHabits
          .where((h) => !_app.isDone(h.id))
          .map((h) => h.title)
          .toList();
      msg.write('Great job! Alarm off.');
      if (remaining.isNotEmpty) {
        msg.write(' Next up: ${remaining.join(', ')}.');
      }
    }
    unawaited(TtsService.instance.speak(withNote(msg.toString(), note)));
  }

  /// Once, and after the greeting: speaking cuts off what is being said.
  void _sayDark() {
    if (widget.practice || _saidDark || _finished || !tooDark(_phase, _dark)) {
      return;
    }
    if (_now.difference(_opened) < const Duration(seconds: 8)) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return; // doing math
    _saidDark = true;
    TtsService.instance.speak(darkHint);
  }

  void _onRep(int count) {
    if (_finished || !mounted) return;
    setState(() => _count = count);
    SoundService.instance.chime();
    if (_app.settings.countAloud && count < _target) {
      TtsService.instance.speak('$count');
    }
    if (count >= _target) _finish(pushupsDone: true);
  }

  Future<void> _finish({required bool pushupsDone}) async {
    if (_test) return _finishTest(pushupsDone: pushupsDone, done: true);
    if (_finished) return;
    _finished = true;
    if (mounted) setState(() => _success = true);
    SoundService.instance.success();
    Note? note;
    if (!widget.practice) {
      await AlarmScheduler.instance.stop(widget.alarmId);
      unawaited(HabitRunner.instance.startDonts(_app));
      if (pushupsDone) _app.setDone(Habit.pushupsId, true);
      final alarm = _app.alarmById(widget.alarmId) ?? _alarm;
      if (alarm != null) {
        _app.upsertAlarm(alarm.repeats ? alarm : alarm.copyWith(enabled: false));
      }
      note = await BriefingService.instance.nextNote();
      _speakAfter(note);
    } else {
      TtsService.instance.speak('Great job!');
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (note == null) return nav.pop();
    unawaited(BriefingService.instance.noteGiven(note));
    // Replaces this screen, so another alarm can still open over the note.
    unawaited(nav.pushReplacement(MaterialPageRoute<void>(
        builder: (_) => AlarmNoteScreen(note: note!))));
  }

  Future<void> _openMath() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => MathChallengeScreen(problems: _app.settings.mathProblems),
    ));
    if (ok == true && mounted) _finish(pushupsDone: false);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _app.settings;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final remainingSec = settings.fallbackDelaySec - _now.difference(_opened).inSeconds;
    final label = _test ? 'Test alarm' : _alarm?.label ?? '';
    final size = MediaQuery.sizeOf(context);
    final compact = size.height < 520; // landscape phone
    final gap = compact ? Space.s8 : Space.s16;
    // Scoreboard digits: as large as the screen allows, readable from the floor.
    final digits = compact ? size.height * 0.42 : 176.0;
    final progress = (_count / _target).clamp(0.0, 1.0);

    final overlay = _success
        ? ColoredBox(
            color: Palette.deepest,
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.check_sharp, size: 96, color: Palette.positive),
                const SizedBox(height: Space.s16),
                Text(
                    widget.practice
                        ? 'Practice complete!'
                        : 'Alarm off. Great job!',
                    textAlign: TextAlign.center,
                    style: TypeScale.title),
              ]),
            ),
          )
        : SafeArea(
            child: Padding(
              padding: EdgeInsets.all(compact ? Space.s8 : Space.s20),
              child: Column(
                children: [
                  if (widget.practice)
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        icon: const Icon(Icons.close_sharp, size: 24),
                        color: Palette.text,
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                  if (_test)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                          onPressed: _finishTest,
                          child: const Text('Stop test')),
                    ),
                  Text(formatClockOf(context, _now),
                      style: TypeScale.number
                          .copyWith(fontSize: compact ? 28 : 44)),
                  if (label.isNotEmpty)
                    Text(label,
                        style: const TextStyle(
                            fontSize: 16, color: Palette.textSecondary)),
                  const Spacer(),
                  // The camera view behind shows its error and button instead.
                  if (!_cameraProblem && !_math) ...[
                    Plate(
                      color: Palette.deepest.withValues(alpha: 0.78),
                      padding: EdgeInsets.symmetric(
                          horizontal: Space.s24,
                          vertical: compact ? Space.s8 : Space.s16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Reps done, hit by a short scale-up whenever a rep counts.
                          TweenAnimationBuilder<double>(
                            key: ValueKey(_count),
                            tween: Tween(
                                begin: (_count == 0 || reduce)
                                    ? 1.0
                                    : Motion.enterScale,
                                end: 1.0),
                            duration: reduce ? Duration.zero : Motion.base,
                            curve: Motion.curve,
                            builder: (context, scale, child) =>
                                Transform.scale(scale: scale, child: child),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$_count',
                                style: TypeScale.scoreboard.copyWith(
                                  fontSize: digits,
                                  color: _count > 0
                                      ? Palette.accent
                                      : Palette.text,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: gap),
                          // Progress toward the target.
                          SizedBox(
                            height: Space.s8,
                            child: ColoredBox(
                              color: Palette.raised,
                              child: AnimatedFractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: progress,
                                duration: reduce ? Duration.zero : Motion.base,
                                curve: Motion.curve,
                                child: const ColoredBox(color: Palette.accent),
                              ),
                            ),
                          ),
                          SizedBox(height: gap),
                          Text('/ $_target',
                              textAlign: TextAlign.center,
                              style: TypeScale.number.copyWith(
                                  fontSize: compact ? 28 : 44,
                                  color: Palette.textSecondary)),
                        ],
                      ),
                    ),
                    SizedBox(height: gap),
                    Plate(
                      color: Palette.deepest.withValues(alpha: 0.78),
                      padding: EdgeInsets.symmetric(
                          horizontal: Space.s16,
                          vertical: compact ? Space.s4 : Space.s12),
                      child: Text(pushupHint(_phase, dark: _dark),
                          textAlign: TextAlign.center,
                          style: TypeScale.section
                              .copyWith(fontSize: compact ? 18 : 22)),
                    ),
                  ],
                  const Spacer(),
                  // No camera means no pushups: never leave the alarm unstoppable.
                  if (_math)
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                          onPressed: _openMath,
                          child: Text('Solve $_problems')),
                    )
                  else if (!widget.practice && _cameraProblem)
                    OutlinedButton(
                        onPressed: _openMath,
                        child: const Text('Solve math instead'))
                  else if (!widget.practice && settings.fallbackEnabled)
                    TextButton(
                      onPressed: remainingSec > 0 ? null : _openMath,
                      child: Text(
                        remainingSec > 0
                            ? "Can't do pushups? (available in ${remainingSec}s)"
                            : "Can't do pushups?",
                        style: const TextStyle(color: Palette.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          );

    return PopScope(
      canPop: widget.practice,
      child: Scaffold(
        backgroundColor: Palette.deepest,
        body: Stack(fit: StackFit.expand, children: [
          if (!_math) PushupCameraView(
            onRep: _onRep,
            onPhase: (p) {
              if (p != PushupPhase.noBody) _sawBody = true;
              if (mounted) setState(() => _phase = p);
            },
            onProblem: (v) {
              if (mounted) setState(() => _cameraProblem = v);
            },
            onDark: (v) {
              if (mounted) setState(() => _dark = v);
            },
          ),
          overlay,
        ]),
      ),
    );
  }
}
