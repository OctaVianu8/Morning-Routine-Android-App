import 'package:material_ui/material_ui.dart';

import '../models/habit.dart';
import 'tokens.dart';

/// Habits are identified by one icon family (Material, sharp) in one muted
/// tint instead of system emoji (review: emoji clashed with the palette and
/// TalkBack read them aloud as "flexed biceps").
///
/// Keys are persisted in the habit JSON, so never rename one.
const Map<String, IconData> habitIcons = {
  'check': Icons.check_sharp,
  'pushups': Icons.sports_gymnastics_sharp,
  'fitness': Icons.fitness_center_sharp,
  'run': Icons.directions_run_sharp,
  'walk': Icons.directions_walk_sharp,
  'bike': Icons.directions_bike_sharp,
  'yoga': Icons.self_improvement_sharp,
  'water': Icons.water_drop_sharp,
  'drink': Icons.local_drink_sharp,
  'coffee': Icons.coffee_sharp,
  'food': Icons.restaurant_sharp,
  'fruit': Icons.eco_sharp,
  'pill': Icons.medication_sharp,
  'bed': Icons.bed_sharp,
  'sun': Icons.wb_sunny_sharp,
  'outside': Icons.park_sharp,
  'shower': Icons.shower_sharp,
  'teeth': Icons.clean_hands_sharp,
  'book': Icons.menu_book_sharp,
  'write': Icons.edit_note_sharp,
  'study': Icons.school_sharp,
  'work': Icons.work_sharp,
  'plan': Icons.checklist_sharp,
  'music': Icons.music_note_sharp,
  'meditate': Icons.spa_sharp,
  'nophone': Icons.phonelink_erase_sharp,
  'clean': Icons.cleaning_services_sharp,
  'plant': Icons.local_florist_sharp,
  'pet': Icons.pets_sharp,
  'call': Icons.call_sharp,
  'money': Icons.savings_sharp,
  'heart': Icons.favorite_sharp,
  'alarm': Icons.alarm_sharp,
};

IconData habitIconData(String key) => habitIcons[key] ?? Icons.check_sharp;

/// The habit's icon in the muted tint, hidden from screen readers (the
/// title next to it already names the habit).
class HabitGlyph extends StatelessWidget {
  const HabitGlyph(this.habit, {super.key, this.size = 22, this.dim = false});

  final Habit habit;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Icon(
        habitIconData(habit.icon),
        size: size,
        color: dim ? Palette.textMuted : Palette.textSecondary,
      ),
    );
  }
}
