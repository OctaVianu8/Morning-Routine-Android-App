import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../services/alarm_scheduler.dart';
import '../../services/habit_runner.dart';
import '../../services/permission_status.dart';
import '../../services/reminder_service.dart';
import 'test_alarm_screen.dart';

/// Settings → Permissions & reliability. Pushed from the Today warning
/// banner too.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  final _service = PermissionStatusService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_service.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_service.refresh());
  }

  Future<void> _check() async {
    await AlarmScheduler.instance.requestPermissions();
    await ReminderService.instance.requestPermissions();
    await _service.refresh();
  }

  Future<void> _ask(PermissionKind kind) async {
    await _service.ask(kind);
    await _service.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CollapsingPage(title: 'Permissions & reliability', slivers: [
        SliverToBoxAdapter(
          child: ValueListenableBuilder<PermissionReport?>(
            valueListenable: _service.report,
            builder: (context, report, _) {
              final items = report?.items ?? const <PermissionItem>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RowGroup(children: [
                    for (final i in items)
                      ListTile(
                        title: Text(i.title),
                        subtitle: i.granted == false
                            ? const Text('Tap to allow it')
                            : null,
                        onTap: i.granted == false ? () => _ask(i.kind) : null,
                        trailing: Text(
                          _status(i),
                          style: TypeScale.value.copyWith(
                              color: switch (i.granted) {
                            true => Palette.positive,
                            false => Palette.negative,
                            null => Palette.textSecondary,
                          }),
                        ),
                      ),
                    ActionRow(
                      icon: Icons.verified_user_sharp,
                      title: 'Check alarm permissions',
                      subtitle:
                          'Notifications, exact alarms and full-screen alerts',
                      onTap: _check,
                    ),
                  ]),
                  const SectionHeader('More'),
                  NavRow(
                    icon: Icons.bedtime_off_sharp,
                    title: 'Samsung: never let it sleep',
                    subtitle:
                        'Tap to open Battery, then Background usage limits, then Never auto sleeping apps, '
                        'and add PushBack. An app can\'t check this list, so test your alarm afterwards.',
                    onTap: HabitRunner.instance.openBatterySettings,
                  ),
                  NavRow(
                    icon: Icons.alarm_on_sharp,
                    title: 'Test my alarm',
                    subtitle: 'Rings for real in one minute',
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const TestAlarmScreen())),
                  ),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }

  String _status(PermissionItem i) => switch (i.granted) {
        true => 'Granted',
        false => 'Missing',
        null => 'Unknown',
      };
}
