import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/habit_logic.dart';
import '../services/habit_runner.dart';
import '../services/reminder_service.dart';
import '../widgets/runner_parts.dart';
import 'habits_edit_screen.dart';
import 'math_challenge_screen.dart';

/// Focus block: chosen apps are blocked until the timer ends or the user gives
/// up by solving the math problems.
class FocusScreen extends StatefulWidget {
  const FocusScreen({super.key, required this.habit});
  final Habit habit;

  /// True while any FocusScreen is mounted, so main.dart doesn't stack a second.
  static bool showing = false;

  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> with WidgetsBindingObserver {
  late final AppState _app = context.read<AppState>();
  Timer? _clock;
  DateTime _now = DateTime.now();
  bool _blockerOn = true;
  bool _done = false;
  String? _message;
  Map<String, String> _labels = {};

  /// The saved habit, so apps chosen here take effect at once.
  Habit get _habit => _app.habits
      .firstWhere((h) => h.id == widget.habit.id, orElse: () => widget.habit);
  int get _minutes => _habit.target ?? 30;
  HabitAttempt? get _attempt {
    final a = _app.activeAttempt;
    return a != null && a.habitId == _habit.id ? a : null;
  }

  @override
  void initState() {
    super.initState();
    FocusScreen.showing = true;
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _refresh();
    HabitRunner.instance.launchableApps().then((apps) {
      if (mounted) setState(() => _labels = {for (final a in apps) a.package: a.label});
    });
  }

  @override
  void dispose() {
    FocusScreen.showing = false;
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _tick();
    }
  }

  Future<void> _refresh() async {
    final on = await HabitRunner.instance.blockerEnabled();
    // Widget tests have no plugin and report false; only matters on a real phone.
    if (mounted) setState(() => _blockerOn = on);
  }

  Future<void> _tick() async {
    if (!mounted) return;
    setState(() => _now = DateTime.now());
    final end = _attempt?.endsAt;
    if (end != null && !_now.isBefore(end) && !_done) {
      _done = true;
      await HabitRunner.instance.stopFocus();
      _app.reconcileAttempt(DateTime.now());
      if (mounted) setState(() {});
    }
  }

  Future<void> _start() async {
    final endsAt = DateTime.now().add(Duration(minutes: _minutes));
    final ok = _app.startAttempt(HabitAttempt(
        habitId: _habit.id,
        kind: HabitKind.focus,
        startedAt: DateTime.now(),
        endsAt: endsAt));
    if (!ok) {
      setState(() => _message = 'Another habit is already running. Finish it first.');
      return;
    }
    await HabitRunner.instance.startFocus(_habit.blockedPackages, endsAt);
    unawaited(ReminderService.instance.scheduleFocusDone(endsAt, _habit.title));
  }

  Future<void> _chooseApps() async {
    final picked = await pickBlockedApps(context, _habit.blockedPackages);
    if (picked != null) _app.upsertHabit(_habit.copyWith(blockedPackages: picked));
  }

  Future<void> _giveUp() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => MathChallengeScreen(problems: _app.settings.mathProblems),
    ));
    if (ok != true || !mounted) return;
    await HabitRunner.instance.stopFocus();
    unawaited(ReminderService.instance.cancelFocusDone());
    _app.endAttempt(success: false);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppState>();
    final a = _attempt;
    final running = a != null && !_done;
    final finished = _done;
    final names = [for (final p in _habit.blockedPackages) _labels[p] ?? p];
    final canStart = _habit.blockedPackages.isNotEmpty && _blockerOn;

    final Widget body;
    if (finished) {
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.check_sharp, size: 96, color: Palette.positive),
        const SizedBox(height: Space.s16),
        Text('Done. ${_habit.title} ticked off!',
            textAlign: TextAlign.center, style: TypeScale.title),
        const SizedBox(height: Space.s24),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close')),
      ]);
    } else if (running) {
      final left = a.endsAt!.difference(_now);
      body = Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('Blocked', style: TypeScale.section.copyWith(color: Palette.textSecondary)),
        RunnerScore.countdown(left),
        const Text('left'),
        const SizedBox(height: Space.s16),
        Text(names.join(', '),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Palette.textSecondary)),
        const SizedBox(height: Space.s32),
        TextButton(
            onPressed: _giveUp,
            child: Text(
                'Give up (solve ${_app.settings.mathProblems} math '
                '${_app.settings.mathProblems == 1 ? 'problem' : 'problems'})',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Palette.textSecondary))),
      ]);
    } else {
      body = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_habit.title, textAlign: TextAlign.center, style: TypeScale.title),
          const SizedBox(height: Space.s12),
          Text(
              'Stay off your distracting apps for $_minutes min. '
              'Leave early only by solving math.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.textSecondary)),
          const SizedBox(height: Space.s24),
          if (!_blockerOn) ...[
            const Text(
                'Blocking apps needs Accessibility access. In the next screen, '
                'find MorningGlory and turn it on.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Palette.textSecondary)),
            const SizedBox(height: Space.s12),
            OutlinedButton(
                onPressed: HabitRunner.instance.openBlockerSettings,
                child: const Text('Turn on app blocker')),
            const SizedBox(height: Space.s12),
          ],
          FilledButton(
              onPressed: canStart ? _start : null,
              child: Text('Start $_minutes min')),
          if (_habit.blockedPackages.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.s12),
              child: OutlinedButton(
                  onPressed: _chooseApps,
                  child: const Text('Choose apps to block')),
            ),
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
        body: RunnerBody(child: body),
      ),
    );
  }
}
