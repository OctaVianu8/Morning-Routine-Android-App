import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/habit_icons.dart';
import '../design/components.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/reminder_service.dart';
import '../services/time_format.dart';

class HabitsEditScreen extends StatelessWidget {
  const HabitsEditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final habits = s.habits;
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add habit',
        onPressed: () => _edit(context, null),
        child: const Icon(Icons.add_sharp),
      ),
      body: CollapsingPage(
        title: 'Edit habits',
        bottomPadding: Space.s64 + Space.s32,
        slivers: [
          SliverReorderableList(
        itemCount: habits.length,
        proxyDecorator: (child, index, animation) =>
            Material(color: Palette.raised, child: child),
        onReorderItem: (o, n) => s.reorderHabits(o, n > o ? n + 1 : n),
        itemBuilder: (context, i) {
          final h = habits[i];
          return DecoratedBox(
            key: ValueKey(h.id),
            decoration: BoxDecoration(
              border: i == habits.length - 1
                  ? null
                  : const Border(bottom: BorderSide(color: Palette.hairline)),
            ),
            child: ListTile(
              leading: HabitGlyph(h),
              title: h.isPublic
                  ? Row(children: [
                      Flexible(child: Text(h.title)),
                      const SizedBox(width: Space.s8),
                      const Tag('Public'),
                    ])
                  : Text(h.title),
              subtitle: h.reminderMinutes == null
                  ? null
                  : Text(
                      'Reminder ${formatMinutesOfDay(context, h.reminderMinutes!)}',
                      style: const TextStyle(
                          fontFeatures: TypeScale.tabular)),
              onTap: () => _edit(context, h),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Switch(
                    value: h.enabled,
                    onChanged: (v) => s.upsertHabit(h.copyWith(enabled: v)),
                  ),
                  const SizedBox(width: Space.s8),
                  ReorderableDragStartListener(
                    index: i,
                    child: const SizedBox(
                      width: Space.s48,
                      height: Space.s48,
                      child: Icon(Icons.drag_handle_sharp),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
          ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, Habit? existing) async {
    final s = context.read<AppState>();
    final result = await showModalBottomSheet<_EditResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HabitSheet(habit: existing),
    );
    if (result == null) return;
    if (result.delete && existing != null) {
      s.deleteHabit(existing.id);
      return;
    }
    final h = result.habit!;
    final firstReminder = h.reminderMinutes != null &&
        (existing == null || existing.reminderMinutes == null);
    s.upsertHabit(h);
    if (firstReminder) ReminderService.instance.requestPermissions();
  }
}

class _EditResult {
  _EditResult.save(Habit this.habit) : delete = false;
  _EditResult.remove()
      : habit = null,
        delete = true;
  final Habit? habit;
  final bool delete;
}

class _HabitSheet extends StatefulWidget {
  const _HabitSheet({this.habit});
  final Habit? habit;

  @override
  State<_HabitSheet> createState() => _HabitSheetState();
}

class _HabitSheetState extends State<_HabitSheet> {
  late final TextEditingController _title =
      TextEditingController(text: widget.habit?.title ?? '');
  late String _icon = widget.habit?.icon ?? 'check';
  int? _minutes;
  late bool _public = widget.habit?.isPublic ?? false;

  @override
  void initState() {
    super.initState();
    _minutes = widget.habit?.reminderMinutes;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final m = _minutes ?? 7 * 60;
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
    if (t != null) setState(() => _minutes = t.hour * 60 + t.minute);
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final base = widget.habit ??
        Habit(id: 'custom_${DateTime.now().millisecondsSinceEpoch}', title: title);
    var h = base.copyWith(title: title, icon: _icon, isPublic: _public);
    h = _minutes == null
        ? h.copyWith(clearReminder: true)
        : h.copyWith(reminderMinutes: _minutes);
    Navigator.pop(context, _EditResult.save(h));
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.habit;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          Space.gutter, 0, Space.gutter,
          Space.s16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(existing == null ? 'New habit' : 'Edit habit',
                style: TypeScale.section),
            const SizedBox(height: Space.s16),
            TextField(
              controller: _title,
              autofocus: existing == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: Space.s16),
            Wrap(
              spacing: Space.s8,
              runSpacing: Space.s8,
              children: [
                for (final e in habitIcons.entries)
                  Semantics(
                    label: e.key,
                    selected: e.key == _icon,
                    button: true,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: () => setState(() => _icon = e.key),
                      child: Container(
                        width: 48,
                        height: 48,
                        color: e.key == _icon ? Palette.on : Palette.raised,
                        child: Icon(e.value,
                            color: e.key == _icon
                                ? Palette.onOn
                                : Palette.textSecondary),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Space.s16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.notifications_sharp),
                    label: Text(_minutes == null
                        ? 'Set reminder'
                        : 'Reminder ${formatMinutesOfDay(context, _minutes!)}'),
                    onPressed: _pickTime,
                  ),
                ),
                if (_minutes != null)
                  TextButton(
                    onPressed: () => setState(() => _minutes = null),
                    child: const Text('No reminder'),
                  ),
              ],
            ),
            SwitchRow(
              title: 'Public',
              subtitle: "Friends can see this habit and whether it's done",
              value: _public,
              onChanged: (v) => setState(() => _public = v),
              indent: 0,
            ),
            const SizedBox(height: Space.s16),
            Row(
              children: [
                if (existing != null && existing.id != Habit.pushupsId)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_sharp),
                    label: const Text('Delete'),
                    style: TextButton.styleFrom(
                        foregroundColor: Palette.negative),
                    onPressed: () => Navigator.pop(context, _EditResult.remove()),
                  ),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
                const SizedBox(width: Space.s8),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
