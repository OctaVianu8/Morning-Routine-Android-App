import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/habit_logic.dart';
import '../services/habit_runner.dart';
import 'habit_runner_routes.dart';

/// Phone-down timer: the screen is pinned and must stay pinned until the end.
/// Fails on "no longer pinned", never on screen-off or lifecycle changes.
class TimerHabitScreen extends StatefulWidget {
  const TimerHabitScreen({super.key, required this.habit});
  final Habit habit;

  @override
  State<TimerHabitScreen> createState() => _TimerHabitScreenState();
}

class _TimerHabitScreenState extends State<TimerHabitScreen> {
  late final AppState _app = context.read<AppState>();
  Timer? _clock;
  DateTime _now = DateTime.now();
  bool _checking = false;
  bool _success = false;
  String? _message;

  Habit get _habit => widget.habit;
  int get _minutes => _habit.target ?? 5;
  HabitAttempt? get _attempt {
    final a = _app.activeAttempt;
    return a != null && a.habitId == _habit.id ? a : null;
  }

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _tick() async {
    final a = _attempt;
    if (!mounted || a == null || _checking) return;
    _checking = true;
    try {
      _now = DateTime.now(); // wall clock, so a sleeping screen doesn't matter
      final remaining = a.endsAt!.difference(_now);
      if (remaining <= Duration.zero) {
        await HabitRunner.instance.unpin();
        _app.endAttempt(success: true);
        if (mounted) setState(() => _success = true);
      } else if (!await HabitRunner.instance.isPinned()) {
        _app.endAttempt(success: false);
        if (mounted) setState(() => _message = 'You left early — try again');
      } else if (mounted) {
        setState(() {});
      }
    } finally {
      _checking = false;
    }
  }

  Future<void> _start() async {
    if (!await HabitRunner.instance.pin()) {
      if (mounted) setState(() => _message = "Couldn't pin the screen");
      return;
    }
    final ok = _app.startAttempt(HabitAttempt(
        habitId: _habit.id,
        kind: HabitKind.phoneDown,
        startedAt: DateTime.now(),
        endsAt: DateTime.now().add(Duration(minutes: _minutes))));
    if (!ok) {
      await HabitRunner.instance.unpin();
      if (mounted) {
        setState(() => _message = 'Another habit is already running. Finish it first.');
      }
      return;
    }
    if (mounted) setState(() => _message = null);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    final a = _attempt;
    final running = a != null;

    final Widget body;
    if (_success) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.check_sharp, size: 96, color: Palette.accent),
        const SizedBox(height: Space.s16),
        Text('Done. ${_habit.title} ticked off!',
            textAlign: TextAlign.center, style: TypeScale.title),
        const SizedBox(height: Space.s24),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close')),
      ]);
    } else if (running) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(formatCountdown(a.endsAt!.difference(_now)),
            style: TypeScale.scoreboard.copyWith(fontSize: 112, color: Palette.accent)),
        const SizedBox(height: Space.s16),
        const Text('Phone down. Breathe.',
            style: TextStyle(color: Palette.textSecondary)),
      ]);
    } else {
      body = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_habit.title, textAlign: TextAlign.center, style: TypeScale.title),
          const SizedBox(height: Space.s12),
          Text(
              'Your screen gets pinned for $_minutes min. '
              'Leaving the pin early fails the habit.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.textSecondary)),
          const SizedBox(height: Space.s24),
          FilledButton(onPressed: _start, child: Text('Start $_minutes min')),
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

    return PopScope(
      canPop: !running,
      child: Scaffold(
        backgroundColor: Palette.deepest,
        appBar: running ? null : AppBar(),
        body: SafeArea(
          child: Padding(padding: const EdgeInsets.all(Space.s24), child: body),
        ),
      ),
    );
  }
}
