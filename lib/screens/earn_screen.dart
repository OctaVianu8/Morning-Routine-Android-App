import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../pushup/pose_camera_view.dart';
import '../pushup/pushup_counter.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';

/// Pushups for extra minutes, or without a [limitId] for unlocking something. Camera only: no math here, and leaving is free. Pops true when done.
class EarnScreen extends StatefulWidget {
  const EarnScreen(
      {super.key,
      this.limitId,
      this.pushups = unlockPushups,
      this.doneText = 'Unlocked'});
  final String? limitId;

  /// Without a [limitId]: how many, and what to say at the end.
  final int pushups;
  final String doneText;

  /// Set when an alarm closes this screen: its own screen has already taken
  /// the orientation and system UI, so leave them alone.
  static bool alarmTakingOver = false;

  @override
  State<EarnScreen> createState() => _EarnScreenState();
}

class _EarnScreenState extends State<EarnScreen> {
  late final _goal = widget.limitId == null ? widget.pushups : earnPushups;
  int _count = 0;
  PushupPhase _phase = PushupPhase.noBody;
  bool _cameraProblem = false;
  bool _finished = false;
  bool? _earned;

  @override
  void initState() {
    super.initState();
    EarnScreen.alarmTakingOver = false;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // As on the ring screen: the phone is often propped up sideways.
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  @override
  void dispose() {
    if (!EarnScreen.alarmTakingOver) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
    super.dispose();
  }

  Future<void> _onRep(int count) async {
    if (_finished || !mounted) return;
    setState(() => _count = count);
    SoundService.instance.chime();
    if (count < _goal) {
      if (context.read<AppState>().settings.countAloud) {
        TtsService.instance.speak('$count');
      }
      return;
    }
    _finished = true;
    final id = widget.limitId;
    final ok = id == null || await HabitRunner.instance.earn(id);
    if (!mounted) return;
    setState(() => _earned = ok);
    if (!ok) return;
    SoundService.instance.success();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(true);
    }
  }

  String get _hint => switch (_phase) {
        PushupPhase.noBody => 'Place the phone on the floor and get into frame',
        PushupPhase.notInPosition => 'Get into pushup position',
        PushupPhase.up => 'Go down',
        PushupPhase.down => 'Push up!',
      };

  Widget _result(bool ok) => ColoredBox(
        color: Palette.deepest,
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.s24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(ok ? Icons.check_sharp : Icons.error_outline_sharp,
                  size: 96, color: ok ? Palette.positive : Palette.negative),
              const SizedBox(height: Space.s16),
              Text(
                  ok
                      ? widget.limitId == null
                          ? widget.doneText
                          : '$earnMinutes more minutes'
                      : "Couldn't add extra time",
                  textAlign: TextAlign.center,
                  style: TypeScale.title),
              if (!ok) ...[
                const SizedBox(height: Space.s16),
                FilledButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Back')),
              ],
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 520; // landscape
    return Scaffold(
      backgroundColor: Palette.deepest,
      body: Stack(fit: StackFit.expand, children: [
        PushupCameraView(
          onRep: _onRep,
          onPhase: (p) {
            if (mounted) setState(() => _phase = p);
          },
          onProblem: (v) {
            if (mounted) setState(() => _cameraProblem = v);
          },
        ),
        if (_earned != null)
          _result(_earned!)
        else ...[
          // The camera view shows its own error and button instead.
          if (!_cameraProblem)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.all(Space.s16),
                  child: Plate(
                    color: Palette.deepest.withValues(alpha: 0.78),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          liveRegion: true,
                          label: '$_count of $_goal pushups',
                          excludeSemantics: true,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('$_count / $_goal',
                                style: TypeScale.scoreboard.copyWith(
                                    fontSize: compact ? 64 : 112,
                                    color: Palette.accent)),
                          ),
                        ),
                        const SizedBox(height: Space.s8),
                        ExcludeSemantics(
                          child: LinearProgressIndicator(
                              value: (_count / _goal).clamp(0.0, 1.0),
                              minHeight: Space.s8,
                              color: Palette.accent),
                        ),
                        const SizedBox(height: Space.s8),
                        Text(_hint,
                            textAlign: TextAlign.center,
                            style: TypeScale.section
                                .copyWith(fontSize: compact ? 18 : 22)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Align(
              alignment: Alignment.topRight,
              child: IconButton(
                tooltip: widget.limitId == null
                    ? 'Leave without changing'
                    : 'Leave without extra time',
                icon: const Icon(Icons.close_sharp),
                color: Palette.text,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
