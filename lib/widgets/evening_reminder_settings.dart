import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/rows.dart';
import '../services/app_state.dart';
import '../services/reminder_service.dart';
import '../services/time_format.dart';

/// Settings rows for the evening "did you tick your routine?" reminder.
class EveningReminderSettings extends StatelessWidget {
  const EveningReminderSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    return _ReminderRows(
      title: 'Evening reminder',
      subtitle: "Only on days you haven't ticked everything",
      enabled: st.eveningReminderEnabled,
      minutes: st.eveningReminderMinutes,
      onEnabled: (v) =>
          app.updateSettings(st.copyWith(eveningReminderEnabled: v)),
      onMinutes: (m) =>
          app.updateSettings(st.copyWith(eveningReminderMinutes: m)),
    );
  }
}

/// Settings rows for the nightly look at the next alarm.
class AlarmCheckSettings extends StatelessWidget {
  const AlarmCheckSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    return _ReminderRows(
      title: "Check tomorrow's alarm",
      subtitle: 'Every night, shows when your next alarm rings',
      enabled: st.alarmCheckEnabled,
      minutes: st.alarmCheckMinutes,
      onEnabled: (v) => app.updateSettings(st.copyWith(alarmCheckEnabled: v)),
      onMinutes: (m) => app.updateSettings(st.copyWith(alarmCheckMinutes: m)),
    );
  }
}

class _ReminderRows extends StatelessWidget {
  const _ReminderRows(
      {required this.title,
      required this.subtitle,
      required this.enabled,
      required this.minutes,
      required this.onEnabled,
      required this.onMinutes});
  final String title, subtitle;
  final bool enabled;
  final int minutes;
  final ValueChanged<bool> onEnabled;
  final ValueChanged<int> onMinutes;

  @override
  Widget build(BuildContext context) => RowGroup(children: [
        SwitchRow(
          title: title,
          subtitle: subtitle,
          value: enabled,
          onChanged: (v) {
            onEnabled(v);
            if (v) unawaited(ReminderService.instance.requestPermissions());
          },
        ),
        Opacity(
          opacity: enabled ? 1 : 0.4,
          child: ValueRow(
            title: 'Reminder time',
            value: formatMinutesOfDay(context, minutes),
            onTap: !enabled
                ? null
                : () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime:
                          TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
                    );
                    if (t != null) onMinutes(t.hour * 60 + t.minute);
                  },
          ),
        ),
      ]);
}
