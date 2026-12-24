import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../../design/components.dart';
import '../../services/alarm_scheduler.dart';
import '../../services/app_state.dart';
import '../../services/habit_runner.dart';
import '../../services/test_alarm.dart';
import '../../services/time_format.dart';
import 'permissions_screen.dart';

/// Rings a real alarm in a minute and shows what worked.
class TestAlarmScreen extends StatefulWidget {
  const TestAlarmScreen({super.key});

  /// Whether one is on the navigator, so the end of a test adds no second one.
  static bool showing = false;

  @override
  State<TestAlarmScreen> createState() => _TestAlarmScreenState();
}

class _TestAlarmScreenState extends State<TestAlarmScreen> {
  Timer? _timer;
  String? _problem;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    TestAlarmScreen.showing = true;
    // Notices a test that never rang while this stays open.
    _timer = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (TestAlarm.instance.pending == null) return;
      await TestAlarm.instance
          .checkMissed(await AlarmScheduler.instance.queryRinging());
    });
  }

  @override
  void dispose() {
    TestAlarmScreen.showing = false;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    final app = context.read<AppState>();
    await AlarmScheduler.instance.requestPermissions();
    final problem = await TestAlarm.instance.start(app);
    if (!mounted) return;
    setState(() {
      _starting = false;
      _problem = problem;
    });
  }

  Future<void> _fix(TestStep step) async {
    switch (step) {
      case TestStep.opened
          when await HabitRunner.instance.canFullScreen() == false:
        await HabitRunner.instance.openFullScreenSettings();
      case TestStep.camera:
        try {
          if (await Permission.camera.request().isPermanentlyDenied) {
            await openAppSettings();
          }
        } catch (e) {
          debugPrint('camera permission failed: $e');
        }
      default:
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const PermissionsScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListenableBuilder(
        listenable: TestAlarm.instance,
        builder: (context, _) {
          final pending = TestAlarm.instance.pending;
          final result = TestAlarm.instance.result;
          return CollapsingPage(title: 'Test my alarm', slivers: [
            SliverList.list(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: pending == null ? _intro() : _waiting(pending)),
              ),
              if (pending == null && result != null) ...[
                SectionHeader('Last test: ${result.summary.toLowerCase()}'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                  child: Text(
                      '${formatShortDate(result.at)}, ${formatClockOf(context, result.at)}',
                      style: const TextStyle(color: Palette.textSecondary)),
                ),
                for (final MapEntry(:key, :value) in result.checks.entries)
                  _check(key, value),
              ],
            ]),
          ]);
        },
      ),
    );
  }

  List<Widget> _intro() => [
        const Text(
            'Rings a real alarm in one minute, with the sound and pushups of your next alarm. '
            'It is loud. Nothing gets ticked, and your real alarms stay as they are.'),
        const SizedBox(height: Space.s16),
        FilledButton(
          onPressed: _starting ? null : _start,
          child: const Text('Ring in one minute'),
        ),
        if (_problem case final p?) ...[
          const SizedBox(height: Space.s12),
          Semantics(
            liveRegion: true,
            child: Text(p, style: const TextStyle(color: Palette.negative)),
          ),
        ],
      ];

  List<Widget> _waiting(DateTime at) => [
        Text('Rings at ${formatClockOf(context, at)}', style: TypeScale.title),
        const SizedBox(height: Space.s8),
        const Text('Lock your phone and put it down.'),
        const SizedBox(height: Space.s16),
        OutlinedButton(
          onPressed: TestAlarm.instance.cancel,
          child: const Text('Cancel the test'),
        ),
      ];

  Widget _check(TestStep step, TestCheck check) {
    final (icon, color, word) = switch (check.ok) {
      true => (Icons.check_sharp, Palette.positive, 'Worked'),
      false => (Icons.close_sharp, Palette.negative, 'Failed'),
      null => (Icons.remove_sharp, Palette.textMuted, 'Not tested'),
    };
    final note = [
      if (check.ok == null) word,
      if (check.note.isNotEmpty) check.note,
    ].join('. ');
    return ListTile(
      leading: Icon(icon, color: color, semanticLabel: word),
      title: Text(step.label),
      subtitle: note.isEmpty ? null : Text(note),
      trailing: check.ok == false
          ? TextButton(onPressed: () => _fix(step), child: const Text('Fix'))
          : null,
    );
  }
}
