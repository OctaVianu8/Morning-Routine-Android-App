import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../widgets/runner_parts.dart';
import 'habit_runner_routes.dart' show formatCountdown;

/// What opens over an app or website that would break a "don't" habit.
class DontScreen extends StatefulWidget {
  const DontScreen({super.key, required this.habitId, this.package});
  final String habitId;

  /// What to reopen: the app, or the browser for a website.
  final String? package;

  @override
  State<DontScreen> createState() => _DontScreenState();
}

class _DontScreenState extends State<DontScreen> {
  late final AppState _app = context.read<AppState>();
  late final _until = _app.dontEndsAt(widget.habitId);
  late final _streak = _app.dontStreak;
  bool _busy = false;
  bool _error = false;

  Future<void> _open() async {
    if (_busy) return;
    _busy = true;
    final route = ModalRoute.of(context)!;
    final nav = Navigator.of(context);
    // Android first: a streak must not break while the app stays closed.
    if (await HabitRunner.instance.endDont(widget.habitId)) {
      _app.breakDont(widget.habitId);
      final package = widget.package;
      if (!route.isActive) return;
      if (package != null && await HabitRunner.instance.openApp(package)) {
        if (route.isActive) nav.removeRoute(route);
        return;
      }
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title =
        _app.habits.where((h) => h.id == widget.habitId).firstOrNull?.title;
    final secondary = Theme.of(context)
        .textTheme
        .bodyLarge
        ?.copyWith(color: Palette.textSecondary);
    return Scaffold(
      body: RunnerBody(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ExcludeSemantics(
              child: Icon(Icons.local_fire_department_sharp,
                  size: 64, color: Palette.violet),
            ),
            const SizedBox(height: Space.s16),
            Semantics(
              header: true,
              child: Text(
                  _streak > 0
                      ? 'HEY! This will break your $_streak-day streak'
                      : 'HEY! Not yet',
                  textAlign: TextAlign.center,
                  style: TypeScale.title.copyWith(fontSize: 40)),
            ),
            const SizedBox(height: Space.s16),
            if (_until != null)
              Ticking(
                until: _until,
                builder: (left) => RunnerScore(
                    left == Duration.zero ? "Time's up" : formatCountdown(left),
                    fontSize: 72,
                    color: Palette.text),
              ),
            if (title != null)
              Text(title, textAlign: TextAlign.center, style: secondary),
            const SizedBox(height: Space.s32),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_streak > 0 ? 'Keep my streak' : 'Stay out')),
            const SizedBox(height: Space.s16),
            HoldButton(
                label: 'Open anyway',
                hint: "Breaks the streak. A freeze can't save it",
                onHeld: _open),
            const SizedBox(height: Space.s8),
            Text("Hold for 2 seconds. A freeze can't save this streak.",
                textAlign: TextAlign.center, style: secondary),
            if (_error)
              Padding(
                padding: const EdgeInsets.only(top: Space.s16),
                child: Semantics(
                  liveRegion: true,
                  child: const Text("Couldn't open it. Open it again yourself.",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Palette.negative)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
