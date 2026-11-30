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
    final m = st.eveningReminderMinutes;
    return RowGroup(children: [
      SwitchRow(
        title: 'Evening reminder',
        subtitle: "Only on days you haven't ticked everything",
        value: st.eveningReminderEnabled,
        onChanged: (v) {
          app.updateSettings(st.copyWith(eveningReminderEnabled: v));
          if (v) unawaited(ReminderService.instance.requestPermissions());
        },
      ),
      Opacity(
        opacity: st.eveningReminderEnabled ? 1 : 0.4,
        child: ValueRow(
          title: 'Reminder time',
          value: formatMinutesOfDay(context, m),
          onTap: !st.eveningReminderEnabled
              ? null
              : () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
                  );
                  if (t != null) {
                    app.updateSettings(
                        st.copyWith(eveningReminderMinutes: t.hour * 60 + t.minute));
                  }
                },
        ),
      ),
    ]);
  }
}
