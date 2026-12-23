import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/rows.dart';
import '../services/app_state.dart';
import '../services/reminder_service.dart';
import '../services/time_format.dart';

/// Settings rows for the Sunday weekly review.
class WeeklyReviewSettings extends StatelessWidget {
  const WeeklyReviewSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final st = app.settings;
    final m = st.weeklyReviewMinutes;
    return RowGroup(children: [
      SwitchRow(
        title: 'Weekly review',
        subtitle: 'A look back at your week, on Sundays',
        value: st.weeklyReviewEnabled,
        onChanged: (v) {
          app.updateSettings(st.copyWith(weeklyReviewEnabled: v));
          if (v) unawaited(ReminderService.instance.requestPermissions());
        },
      ),
      Opacity(
        opacity: st.weeklyReviewEnabled ? 1 : 0.4,
        child: ValueRow(
          title: 'Review time',
          value: formatMinutesOfDay(context, m),
          onTap: !st.weeklyReviewEnabled
              ? null
              : () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
                  );
                  if (t != null) {
                    app.updateSettings(app.settings.copyWith(
                        weeklyReviewMinutes: t.hour * 60 + t.minute));
                  }
                },
        ),
      ),
    ]);
  }
}
