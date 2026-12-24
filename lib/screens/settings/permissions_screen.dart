import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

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

  Future<void> _openBattery() async {
    try {
      await openAppSettings();
    } catch (e) {
      debugPrint('openAppSettings failed: $e');
    }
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
                        subtitle: i.kind == PermissionKind.fullScreen &&
                                i.granted == false
                            ? const Text('Tap to allow it')
                            : null,
                        onTap: i.kind == PermissionKind.fullScreen &&
                                i.granted == false
                            ? HabitRunner.instance.openFullScreenSettings
                            : null,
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
                  const SectionHeader('Battery'),
                  NavRow(
                    icon: Icons.battery_alert_sharp,
                    title: 'Battery optimisation',
                    subtitle:
                        'On some phones (Xiaomi, Huawei, Samsung, OnePlus...) disable battery '
                        'optimisation for this app so alarms ring reliably.',
                    onTap: _openBattery,
                  ),
                  NavRow(
                    icon: Icons.bedtime_off_sharp,
                    title: 'Samsung: never let it sleep',
                    subtitle:
                        'Tap to open Battery, then Background usage limits, then Never auto sleeping apps, '
                        'and add MorningGlory. An app can\'t check this list, so test your alarm afterwards.',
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
