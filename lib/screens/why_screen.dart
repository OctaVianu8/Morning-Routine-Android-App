import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../widgets/future_note.dart';
import '../widgets/runner_parts.dart';

const _failed = "Couldn't open it. Go back and open it again.";

String _nameOf(BuildContext context, String limitId) {
  final name = context
      .watch<AppState>()
      .limits
      .where((l) => l.id == limitId)
      .firstOrNull
      ?.name;
  return name == null || name.isEmpty ? 'This' : name;
}

Widget _heading(String text) => Semantics(
      header: true,
      child: Text(text,
          textAlign: TextAlign.center,
          style: TypeScale.title.copyWith(fontSize: 40)),
    );

/// Runs [allow] with Android, then reopens the app or site and closes. False if
/// either step failed. Does nothing further if an alarm or a newer event took
/// this screen away meanwhile.
Future<bool> _allowAndOpen(BuildContext context,
    Future<bool?> Function() allow, String? package) async {
  final route = ModalRoute.of(context)!;
  final nav = Navigator.of(context);
  if (await allow() != true) return false;
  if (!route.isActive) return true;
  if (package == null || !await HabitRunner.instance.openApp(package)) {
    return false;
  }
  if (route.isActive) nav.removeRoute(route);
  return true;
}

/// "Why am I here?" before a limit that asks lets something open.
class WhyScreen extends StatefulWidget {
  const WhyScreen({super.key, required this.limitId, this.package});
  final String limitId;

  /// What to reopen: the app, or the browser for a website.
  final String? package;

  @override
  State<WhyScreen> createState() => _WhyScreenState();
}

class _WhyScreenState extends State<WhyScreen> {
  int? _opens;
  String? _habit;
  bool _answered = false;
  bool _busy = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.limitStatus().then((all) {
      if (mounted) setState(() => _opens = all?[widget.limitId]?.opens);
    });
  }

  void _pick(String reason) {
    final app = context.read<AppState>();
    final open = app.enabledHabits.where((h) => !app.isDone(h.id)).firstOrNull;
    if (reason == 'bored' && open != null) {
      setState(() => _habit = open.title);
    } else {
      _answer(reason);
    }
  }

  Future<void> _answer(String reason) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    final ok = await _allowAndOpen(context, () async {
      // A second try after the app failed to open must not count again.
      if (_answered) return true;
      final ok =
          await HabitRunner.instance.answerWhy(widget.limitId, reason);
      _answered = ok == true;
      return ok;
    }, widget.package);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = !ok;
      });
    }
  }

  Widget _reasons(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final single = box.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(10) > 13;
          final width =
              single ? box.maxWidth : (box.maxWidth - Space.s8) / 2;
          return Wrap(spacing: Space.s8, runSpacing: Space.s8, children: [
            for (final r in whyReasons.entries)
              SizedBox(
                width: width,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(Space.s48 * 2)),
                  onPressed: () => _pick(r.key),
                  child: Text(r.value, textAlign: TextAlign.center),
                ),
              ),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) {
    final name = _nameOf(context, widget.limitId);
    final opens = _opens;
    final habit = _habit;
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
            _heading(name),
            if (opens != null)
              Text('Opened $opens ${opens == 1 ? 'time' : 'times'} today',
                  textAlign: TextAlign.center, style: secondary),
            const SizedBox(height: Space.s32),
            Text(habit == null ? 'Why am I here?' : 'Still open today',
                textAlign: TextAlign.center, style: TypeScale.section),
            const SizedBox(height: Space.s16),
            if (habit == null)
              _reasons(context)
            else ...[
              Text(habit,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: Space.s16),
              OutlinedButton(
                  onPressed: () => _answer('bored'),
                  child: const Text('Open anyway')),
            ],
            if (_error)
              Padding(
                padding: const EdgeInsets.only(top: Space.s16),
                child: Semantics(
                  liveRegion: true,
                  child: const Text(_failed,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Palette.negative)),
                ),
              ),
            const FutureNote(),
            const SizedBox(height: Space.s16),
            TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Never mind')),
          ],
        ),
      ),
    );
  }
}

/// The five-minute "Done?" of a limit, or without one, the doomscrolling check.
class CheckInScreen extends StatefulWidget {
  const CheckInScreen({super.key, this.limitId, this.package});
  final String? limitId;
  final String? package;

  @override
  State<CheckInScreen> createState() => _CheckInScreenState();
}

class _CheckInScreenState extends State<CheckInScreen> {
  bool _busy = false;
  bool _error = false;

  Future<void> _leave() async {
    if (_busy) return;
    _busy = true;
    final route = ModalRoute.of(context)!;
    final nav = Navigator.of(context);
    final id = widget.limitId;
    if (id != null) await HabitRunner.instance.endVisit(id);
    if (route.isActive) nav.removeRoute(route);
  }

  Future<void> _more() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    final id = widget.limitId;
    final ok = await _allowAndOpen(
        context,
        () async => id == null || await HabitRunner.instance.extendVisit(id) == true,
        widget.package);
    if (mounted) {
      setState(() {
        _busy = false;
        _error = !ok;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.limitId;
    return Scaffold(
      body: RunnerBody(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(id == null ? 'Still scrolling?' : 'Done?'),
            const SizedBox(height: Space.s8),
            Text(
                id == null
                    ? "You've been scrolling for over 5 minutes."
                    : _nameOf(context, id),
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(color: Palette.textSecondary)),
            const SizedBox(height: Space.s32),
            FilledButton(onPressed: _leave, child: const Text('Leave')),
            const SizedBox(height: Space.s8),
            OutlinedButton(
                onPressed: _more, child: Text(id == null ? '3 more minutes' : '5 more minutes')),
            if (_error)
              Padding(
                padding: const EdgeInsets.only(top: Space.s16),
                child: Semantics(
                  liveRegion: true,
                  child: const Text(_failed,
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
