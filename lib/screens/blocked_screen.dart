import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/future_note.dart';
import '../widgets/runner_parts.dart';
import 'earn_screen.dart';

/// Blocked and Earn routes that may still be open, bottom first.
final _routes = <Route<Object?>>[];

Route<T> limitRoute<T>(WidgetBuilder builder) {
  final r = MaterialPageRoute<T>(builder: builder);
  _routes.add(r);
  return r;
}

/// For a ringing alarm or a newer block.
void closeLimitScreens(NavigatorState nav) {
  for (final r in _routes.reversed) {
    if (r.isActive && r.navigator == nav) nav.removeRoute(r);
  }
  _routes.clear();
}

/// What opens instead of a blocked app or site.
class BlockedScreen extends StatefulWidget {
  const BlockedScreen(
      {super.key, required this.limitId, this.package, this.site});
  final String limitId;
  final String? package;
  final String? site;

  @override
  State<BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<BlockedScreen>
    with WidgetsBindingObserver {
  LimitStatus? _status;
  bool _loading = true;
  bool _earned = false;
  String? _appName;

  /// The blocked app. For a website Android also names the browser, which is
  /// not what was blocked.
  String? get _package => widget.site == null ? widget.package : null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    final package = _package;
    if (package != null) {
      HabitRunner.instance.launchableApps().then((apps) {
        final label =
            apps.where((a) => a.package == package).firstOrNull?.label;
        if (mounted) setState(() => _appName = label);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final all = await HabitRunner.instance.limitStatus();
    if (!mounted) return;
    setState(() {
      _status = all?[widget.limitId];
      _loading = false;
    });
  }

  Future<void> _earn() async {
    final ok = await Navigator.of(context).push<bool>(
        limitRoute<bool>((_) => EarnScreen(limitId: widget.limitId)));
    if (!mounted) return;
    if (ok == true) setState(() => _earned = true);
    await _refresh();
  }

  Future<void> _openApp() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (await HabitRunner.instance.openApp(_package!)) {
      if (mounted) navigator.pop();
    } else {
      messenger.showSnackBar(
          const SnackBar(content: Text("Couldn't open the app")));
    }
  }

  String _until(LimitStatus s) => s.blockedUntil == null
      ? 'Blocked right now'
      : 'Blocked until ${formatClockOf(context, s.blockedUntil!)}';

  String _reason(LimitStatus s, AppLimit? limit) => switch (s.blocked) {
        'always' => 'Always blocked',
        'hours' => _until(s),
        'minutes' => limit?.minutes == null
            ? 'No time left today'
            : '${s.usedSeconds ~/ 60} of ${s.minutesToday(limit!.minutes!)} min used today',
        'opens' => limit?.opens == null
            ? 'No opens left today'
            : '${s.opens} of ${limit!.opens} opens used today',
        _ => 'Not blocked right now',
      };

  /// Why there is no earn button; null when nothing needs saying.
  String? _noEarn(LimitStatus s, AppLimit? limit) => switch (s.blocked) {
        null => null,
        // The reason above already says until when.
        'hours' => 'No extra time during blocked hours.',
        'always' => 'No extra time for this one.',
        _ when limit?.strictness == Strictness.locked =>
          'This limit is Locked: no extra time.',
        _ => s.earnsLeft > 0
            ? 'No extra time right now.'
            : 'No more extra time today.',
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final limit = app.limits.where((l) => l.id == widget.limitId).firstOrNull;
    final target = widget.site ?? _appName ?? _package ?? 'This';
    final name = limit == null || limit.name.isEmpty ? target : limit.name;
    final s = _status;
    final canEarn = s != null && s.canEarn && !_earned;
    final left = app.enabledHabits.where((h) => !app.isDone(h.id)).toList();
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
            Semantics(
              header: true,
              child: Text(name,
                  textAlign: TextAlign.center,
                  style: TypeScale.title.copyWith(fontSize: 40)),
            ),
            const SizedBox(height: Space.s8),
            if (_loading)
              const Center(child: Skeleton(width: 200, height: 20))
            else
              Text(
                  _earned
                      ? '$earnMinutes more minutes added'
                      : s == null
                          ? "Couldn't read this limit"
                          : _reason(s, limit),
                  textAlign: TextAlign.center,
                  style: secondary?.copyWith(
                      color: _earned
                          ? Palette.positive
                          : s?.blocked != null
                              ? Palette.negative
                              : null)),
            if (left.isNotEmpty) ...[
              const SizedBox(height: Space.s32),
              const Text('Still open today', style: TypeScale.section),
              const SizedBox(height: Space.s8),
              for (final h in left)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s4),
                  child: Row(children: [
                    const ExcludeSemantics(
                      child: Icon(Icons.check_box_outline_blank_sharp,
                          size: 20, color: Palette.textMuted),
                    ),
                    const SizedBox(width: Space.s12),
                    Expanded(child: Text(h.title)),
                  ]),
                ),
            ],
            const SizedBox(height: Space.s32),
            if (_earned && _package != null)
              FilledButton(
                  onPressed: _openApp,
                  child: Text('Open ${_appName ?? name}',
                      textAlign: TextAlign.center))
            else if (_earned)
              Text('Go back to your browser to continue.',
                  textAlign: TextAlign.center, style: secondary)
            else if (canEarn) ...[
              FilledButton(
                  onPressed: _earn,
                  child: const Text(
                      '$earnPushups pushups = $earnMinutes more min',
                      textAlign: TextAlign.center)),
              const SizedBox(height: Space.s8),
              Text('${s.earnsLeft} of $earnsPerDay left today',
                  textAlign: TextAlign.center, style: secondary),
            ] else if (s != null && _noEarn(s, limit) != null)
              Text(_noEarn(s, limit)!,
                  textAlign: TextAlign.center, style: secondary),
            // Below the main button, so a long note never pushes it away.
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
}
