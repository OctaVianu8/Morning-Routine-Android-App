import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/habit_logic.dart';
import '../services/habit_runner.dart';
import '../widgets/runner_parts.dart';

/// Walk N steps, counted by the phone's step sensor.
class StepWalkScreen extends StatefulWidget {
  const StepWalkScreen({super.key, required this.habit});
  final Habit habit;

  @override
  State<StepWalkScreen> createState() => _StepWalkScreenState();
}

class _StepWalkScreenState extends State<StepWalkScreen> {
  late final AppState _app = context.read<AppState>();
  Timer? _poll;
  int _steps = 0;
  bool _denied = false;
  bool _success = false;
  String? _message;

  Habit get _habit => widget.habit;
  int get _target => _habit.target ?? 1000;
  HabitAttempt? get _attempt {
    final a = _app.activeAttempt;
    return a != null && a.habitId == _habit.id ? a : null;
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _update());
    if (_attempt != null) _update();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _update() async {
    final a = _attempt;
    if (a == null || a.stepBaseline == null) return;
    final cur = await HabitRunner.instance.stepCount();
    if (cur == null || !mounted || _attempt == null) return;
    final n = stepsSince(a.stepBaseline!, cur);
    if (n >= _target) {
      _app.endAttempt(success: true);
      setState(() {
        _steps = _target;
        _success = true;
      });
    } else {
      setState(() => _steps = n);
    }
  }

  Future<void> _start() async {
    final status = await Permission.activityRecognition.request();
    if (!mounted) return;
    if (!status.isGranted) {
      setState(() => _denied = true);
      return;
    }
    final base = await HabitRunner.instance.stepCount();
    if (!mounted) return;
    if (base == null) {
      setState(() => _message = 'This phone has no step sensor');
      return;
    }
    final ok = _app.startAttempt(HabitAttempt(
        habitId: _habit.id,
        kind: HabitKind.steps,
        startedAt: DateTime.now(),
        stepBaseline: base));
    setState(() {
      _denied = false;
      _steps = 0;
      _message = ok ? null : 'Another habit is already running. Finish it first.';
    });
  }

  Future<void> _cancel() async {
    if (_steps > 0) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cancel this walk?'),
          content: Text('Your ${formatCount(_steps)} steps so far will be lost.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Cancel walk')),
            FilledButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep walking')),
          ],
        ),
      );
      // The walk may have finished while the dialog was open.
      if (ok != true || !mounted || _success) return;
    }
    _app.endAttempt(success: false);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    final running = _attempt != null;

    final Widget body;
    if (_success) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.check_sharp, size: 96, color: Palette.positive),
        const SizedBox(height: Space.s16),
        Text('${formatCount(_target)} steps! ${_habit.title} ticked off!',
            textAlign: TextAlign.center, style: TypeScale.title),
        const SizedBox(height: Space.s24),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close')),
      ]);
    } else if (running) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        RunnerScore('${formatCount(_steps)} / ${formatCount(_target)}', fontSize: 72),
        const SizedBox(height: Space.s24),
        LinearProgressIndicator(value: (_steps / _target).clamp(0.0, 1.0)),
        const SizedBox(height: Space.s32),
        TextButton(
            onPressed: _cancel,
            child: const Text('Cancel walk',
                style: TextStyle(color: Palette.textSecondary))),
      ]);
    } else {
      body = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_habit.title, textAlign: TextAlign.center, style: TypeScale.title),
          const SizedBox(height: Space.s12),
          Text('Walk ${formatCount(_target)} steps with the phone on you.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.textSecondary)),
          const SizedBox(height: Space.s24),
          FilledButton(onPressed: _start, child: const Text('Start walk')),
          if (_denied) ...[
            const SizedBox(height: Space.s12),
            const Text('Step counting needs the Physical activity permission.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Palette.negative)),
            TextButton(
                onPressed: openAppSettings, child: const Text('Open settings')),
          ],
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.s12),
              child: Text(_message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Palette.negative)),
            ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: Palette.deepest,
      appBar: AppBar(),
      body: RunnerBody(child: body),
    );
  }
}
