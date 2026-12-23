import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../models/shield.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/future_note.dart';
import '../widgets/limit_sheets.dart' show guardMinutes;
import '../widgets/runner_parts.dart';
import 'blocked_screen.dart' show limitRoute;
import 'earn_screen.dart';
import 'habit_runner_routes.dart' show formatCountdown;

/// What opens instead of a page or browser Shield keeps closed.
class ShieldBlockScreen extends StatefulWidget {
  /// [browser] is the package of a browser Shield can't read, or null when a
  /// page was blocked.
  const ShieldBlockScreen({super.key, this.browser});
  final String? browser;

  @override
  State<ShieldBlockScreen> createState() => _ShieldBlockScreenState();
}

class _ShieldBlockScreenState extends State<ShieldBlockScreen> {
  bool _open = false;
  String? _name;
  DateTime? _until;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.browser == null) {
      HabitRunner.instance.shield().then((s) {
        if (!mounted || s?.pausedUntil == null) return;
        _until = s!.pausedUntil;
        _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
        _tick();
      });
      return;
    }
    HabitRunner.instance.launchableApps().then((apps) {
      final name =
          apps.where((a) => a.package == widget.browser).firstOrNull?.label;
      if (mounted) setState(() => _name = name);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() => setState(() {
        if (_until!.isAfter(DateTime.now())) return;
        _timer?.cancel();
        _open = true;
      });

  Future<void> _pushups() async {
    final done = await Navigator.of(context).push<bool>(limitRoute<bool>((_) =>
        const EarnScreen(pushups: shieldPushups, doneText: 'Well done')));
    if (done != true) return;
    final ok = await HabitRunner.instance.endShieldPause();
    if (mounted) setState(() => _open = _open || ok);
  }

  @override
  Widget build(BuildContext context) => widget.browser != null
      ? _BlockBody(
          title: 'Blocked by Shield',
          text:
              "Shield can't read ${_name ?? 'this browser'}, so it stays closed. Use Chrome instead.",
        )
      : _BlockBody(
          title: 'Blocked by Shield',
          text: _open
              ? 'Your browser is open again.'
              : '${_until == null ? 'Your browser stays closed for $shieldPauseMinutes minutes.' : 'Until your browser opens again.'} $shieldPushups pushups open it now, but not this page.',
          good: _open,
          left: _open ? null : _until?.difference(DateTime.now()),
          actions: [
            if (!_open)
              FilledButton(
                  onPressed: _pushups,
                  child: const Text('$shieldPushups pushups')),
          ],
        );
}

/// What opens instead of a page that can switch MorningGlory off.
class GuardScreen extends StatefulWidget {
  const GuardScreen({super.key});

  @override
  State<GuardScreen> createState() => _GuardScreenState();
}

class _GuardScreenState extends State<GuardScreen> {
  bool _open = false;
  DateTime? _from;

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.shield().then((s) {
      final from = s?.guardFrom;
      if (mounted && from != null && from.isAfter(DateTime.now())) {
        setState(() => _from = from);
      }
    });
  }

  Future<void> _pushups() async {
    final done = await Navigator.of(context)
        .push<bool>(limitRoute<bool>((_) => const EarnScreen()));
    if (done != true) return;
    final ok = await HabitRunner.instance.passGuard();
    if (mounted) setState(() => _open = ok);
  }

  Future<void> _wait() async {
    final from = await HabitRunner.instance.waitForGuard();
    if (mounted) setState(() => _from = from);
  }

  @override
  Widget build(BuildContext context) => _BlockBody(
        title: 'Something is Locked',
        text: _open
            ? 'That page is open for $guardMinutes minutes.'
            : _from != null
                ? 'That page can switch MorningGlory off. It opens for a day on ${formatShortDate(_from!)} at ${formatClockOf(context, _from!)}.'
                : 'That page can switch MorningGlory off, so it stays closed while a limit or Shield is Locked.',
        good: _open,
        actions: [
          if (!_open) ...[
            FilledButton(
                onPressed: _pushups,
                child: const Text('$unlockPushups pushups')),
            if (_from == null) ...[
              const SizedBox(height: Space.s8),
              OutlinedButton(
                  onPressed: _wait,
                  child: const Text('Wait $lockedWaitDays days')),
            ],
          ],
        ],
      );
}

class _BlockBody extends StatelessWidget {
  const _BlockBody(
      {required this.title,
      required this.text,
      this.good = false,
      this.left,
      this.actions = const []});
  final String title;
  final String text;
  final bool good;

  /// Counts down above [text].
  final Duration? left;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: RunnerBody(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Icon(good ? Icons.check_sharp : Icons.shield_sharp,
                    size: 64,
                    color: good ? Palette.positive : Palette.negative),
              ),
              const SizedBox(height: Space.s16),
              Semantics(
                header: true,
                child: Text(title,
                    textAlign: TextAlign.center,
                    style: TypeScale.title.copyWith(fontSize: 40)),
              ),
              const SizedBox(height: Space.s8),
              if (left != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(formatCountdown(left!),
                      style: TypeScale.scoreboard.copyWith(fontSize: 72)),
                ),
              Semantics(
                liveRegion: true,
                child: Text(text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color:
                            good ? Palette.positive : Palette.textSecondary)),
              ),
              const SizedBox(height: Space.s32),
              ...actions,
              const FutureNote(),
              const SizedBox(height: Space.s16),
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Close')),
            ],
          ),
        ),
      );
}
