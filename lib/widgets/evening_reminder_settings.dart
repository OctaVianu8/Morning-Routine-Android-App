import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/rows.dart';
import '../services/app_state.dart';
import '../services/evening_plan.dart';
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

/// Settings rows for the bedtime reminder.
class BedtimeSettings extends StatelessWidget {
  const BedtimeSettings({super.key});

  Future<void> _pick(BuildContext context, String title, List<int> choices,
      int current, String Function(int) label, ValueChanged<int> onPicked) async {
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(title: Text(title), children: [
        for (final c in choices)
          ListTile(
            title: Text(label(c)),
            selected: c == current,
            trailing: c == current ? const Icon(Icons.check_sharp) : null,
            onTap: () => Navigator.pop(ctx, c),
          ),
      ]),
    );
    if (v != null) onPicked(v);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    final on = st.bedtimeEnabled;
    String lead(int m) => '${durationText(Duration(minutes: m))} before';
    return RowGroup(children: [
      SwitchRow(
        title: 'Bedtime reminder',
        subtitle: 'Counted back from your morning alarm',
        value: on,
        onChanged: (v) {
          app.updateSettings(st.copyWith(bedtimeEnabled: v));
          if (v) unawaited(ReminderService.instance.requestPermissions());
        },
      ),
      Opacity(
        opacity: on ? 1 : 0.4,
        child: ValueRow(
          title: 'Sleep',
          value: sleepText(st.sleepMinutes),
          onTap: !on
              ? null
              : () => _pick(
                  context,
                  'How long do you want to sleep?',
                  [for (var m = 5 * 60; m <= 10 * 60; m += 30) m],
                  st.sleepMinutes,
                  sleepText,
                  (m) => app.updateSettings(st.copyWith(sleepMinutes: m))),
        ),
      ),
      Opacity(
        opacity: on ? 1 : 0.4,
        child: ValueRow(
          title: 'Remind me',
          value: lead(st.bedtimeLeadMinutes),
          onTap: !on
              ? null
              : () => _pick(
                  context,
                  'How early?',
                  const [10, 15, 30, 45, 60, 90],
                  st.bedtimeLeadMinutes,
                  lead,
                  (m) => app.updateSettings(st.copyWith(bedtimeLeadMinutes: m))),
        ),
      ),
    ]);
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
