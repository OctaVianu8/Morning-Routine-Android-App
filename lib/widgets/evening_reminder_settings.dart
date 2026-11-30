import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../services/app_state.dart';
import '../services/reminder_service.dart';

/// Settings tiles for the evening "did you tick your routine?" reminder.
class EveningReminderSettings extends StatelessWidget {
  const EveningReminderSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    final m = st.eveningReminderMinutes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Reminders'),
        SwitchListTile(
          title: const Text('Evening reminder'),
          subtitle: const Text("Only on days you haven't ticked everything"),
          value: st.eveningReminderEnabled,
          onChanged: (v) {
            app.updateSettings(st.copyWith(eveningReminderEnabled: v));
            if (v) unawaited(ReminderService.instance.requestPermissions());
          },
        ),
        const Divider(indent: Space.gutter, endIndent: Space.gutter),
        ListTile(
          title: const Text('Reminder time'),
          trailing: Text(
            TimeOfDay(hour: m ~/ 60, minute: m % 60).format(context),
            style: TypeScale.section.copyWith(
              fontSize: 20,
              fontFeatures: TypeScale.tabular,
              color: st.eveningReminderEnabled ? Palette.text : Palette.textMuted,
            ),
          ),
          enabled: st.eveningReminderEnabled,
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
      ],
    );
  }
}
