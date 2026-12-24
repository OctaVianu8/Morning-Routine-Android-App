import 'package:material_ui/material_ui.dart';

import '../../design/components.dart';
import '../../widgets/evening_reminder_settings.dart';
import '../../widgets/weekly_review_settings.dart';

/// Settings → Reminders. (Per-habit reminders are set on each habit.)
class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: CollapsingPage(title: 'Reminders', slivers: [
          SliverToBoxAdapter(child: EveningReminderSettings()),
          SliverToBoxAdapter(child: AlarmCheckSettings()),
          SliverToBoxAdapter(child: BedtimeSettings()),
          SliverToBoxAdapter(child: WeeklyReviewSettings()),
        ]),
      );
}
