import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/habit_icons.dart';
import '../design/components.dart';
import '../models/app_pairs.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/habit_logic.dart';
import '../services/habit_runner.dart';
import '../widgets/app_icon.dart';
import '../services/reminder_service.dart';
import '../services/time_format.dart';
import 'limit_edit_screen.dart' show askWebsite;

class HabitsEditScreen extends StatelessWidget {
  const HabitsEditScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final builtIn = s.habits.where((h) => h.isBuiltIn).toList();
    final own = s.habits.where((h) => !h.isBuiltIn).toList();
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
          SliverList.list(children: [
            if (builtIn.isNotEmpty) ...[
              const SectionHeader('Built in', first: true),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: Plate(
                  padding: EdgeInsets.zero,
                  child: RowGroup(children: [
                    for (final h in builtIn)
                      _tile(context, s, h,
                          note: h.id == Habit.gymId
                              ? 'Your first exercise of the day ticks it'
                              : 'The pushups of your alarm tick it'),
                  ]),
                ),
              ),
            ],
            SectionHeader('Your habits', first: builtIn.isEmpty),
          ]),
          SliverReorderableList(
            itemCount: own.length,
            proxyDecorator: (child, index, animation) =>
                Material(color: Palette.raised, child: child),
            onReorderItem: s.reorderHabits,
            itemBuilder: (context, i) => DecoratedBox(
              key: ValueKey(own[i].id),
              decoration: BoxDecoration(
                border: i == own.length - 1
                    ? null
                    : const Border(bottom: BorderSide(color: Palette.hairline)),
              ),
              child: _tile(context, s, own[i], index: i),
            ),
          ),
        ],
      ),
    );
  }

  /// [index] is the place among the user's own habits, for dragging.
  Widget _tile(BuildContext context, AppState s, Habit h,
      {int? index, String? note}) {
    final details = [
      ?habitKindSummary(h),
      if (!h.isDont) ?perWeekText(h.perWeek),
      if (h.reminderMinutes != null && !h.isDont)
        'Reminder ${formatMinutesOfDay(context, h.reminderMinutes!)}',
      ?note,
    ];
    return ListTile(
      leading: HabitGlyph(h),
      title: h.isPublic
          ? Row(children: [
              Flexible(child: Text(h.title)),
              const SizedBox(width: Space.s8),
              const Tag('Public'),
            ])
          : Text(h.title),
      subtitle: details.isEmpty
          ? null
          : Text(details.join(' · '),
              style: const TextStyle(fontFeatures: TypeScale.tabular)),
      onTap: () => _edit(context, h),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: h.enabled,
            onChanged: (v) => s.upsertHabit(h.copyWith(enabled: v)),
          ),
          if (index != null) ...[
            const SizedBox(width: Space.s8),
            ReorderableDragStartListener(
              index: index,
              child: const SizedBox(
                width: Space.s48,
                height: Space.s48,
                child: Icon(Icons.drag_handle_sharp),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, Habit? existing) async {
    final s = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await showModalBottomSheet<_EditResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HabitSheet(habit: existing),
    );
    if (result == null) return;
    if (result.delete && existing != null) {
      final index = s.habits.indexWhere((h) => h.id == existing.id);
      s.deleteHabit(existing.id);
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(
          content: const Text('Habit deleted'),
          persist: false,
          action: SnackBarAction(
              label: 'Undo', onPressed: () => s.restoreHabit(existing, index)),
        ));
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
  late HabitKind _kind = widget.habit?.kind ?? HabitKind.check;
  late PartOfDay _part = widget.habit?.partOfDay ?? PartOfDay.morning;
  late List<String> _blocked = [...?widget.habit?.blockedPackages];
  late final List<String> _sites = [...?widget.habit?.blockedSites];
  late int? _perWeek = widget.habit?.perWeek;
  Set<String> _installed = {};
  bool _canBlock = true;
  late final TextEditingController _target =
      TextEditingController(text: widget.habit?.target?.toString() ?? '');
  String? _targetError;
  String? _titleError;
  String? _appsError;
  bool _iconsOpen = false;
  final _titleFocus = FocusNode();

  String get _unit => _kind == HabitKind.steps ? 'steps' : 'min';

  @override
  void initState() {
    super.initState();
    _minutes = widget.habit?.reminderMinutes;
    HabitRunner.instance.blockerEnabled().then((on) {
      if (mounted) setState(() => _canBlock = on);
    });
    HabitRunner.instance.launchableApps().then((apps) {
      if (mounted) setState(() => _installed = {for (final a in apps) a.package});
    });
  }

  /// The ready-made list also names apps this phone doesn't have.
  int get _blockedCount => _installed.isEmpty
      ? _blocked.length
      : _blocked.where(_installed.contains).length;

  Future<void> _addSite() async {
    final site = await askWebsite(context);
    if (site == null || !mounted) return;
    setState(() {
      if (!_sites.contains(site)) _sites.add(site);
      _appsError = null;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _titleFocus.dispose();
    _target.dispose();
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
    if (title.isEmpty) {
      setState(() => _titleError = 'Give the habit a name');
      _titleFocus.requestFocus();
      return;
    }
    var target = int.tryParse(_target.text.trim());
    if (_kind.isInteractive && (target == null || target <= 0)) {
      setState(() => _targetError = 'Enter a number above 0');
      return;
    }
    if (_kind == HabitKind.focus && _blocked.isEmpty) {
      setState(() => _appsError = 'Choose at least one app to block');
      return;
    }
    final dont = _kind == HabitKind.dont;
    if (dont && _blocked.isEmpty && _sites.isEmpty) {
      setState(() => _appsError = 'Choose at least one app or website');
      return;
    }
    if (!_kind.isInteractive) target = null;
    final base = widget.habit ??
        Habit(id: 'custom_${DateTime.now().millisecondsSinceEpoch}', title: title);
    var h = base.copyWith(
        title: title,
        icon: _icon,
        isPublic: _public && !dont,
        kind: _kind,
        perWeek: _perWeek,
        everyDay: dont || _perWeek == null,
        target: target,
        partOfDay: _part,
        blockedPackages:
            dont || _kind == HabitKind.focus ? _blocked : const [],
        blockedSites: dont ? _sites : const []);
    h = _minutes == null || dont
        ? h.copyWith(clearReminder: true)
        : h.copyWith(reminderMinutes: _minutes);
    Navigator.pop(context, _EditResult.save(h));
  }

  Future<void> _pickApps() async {
    final picked = await pickBlockedApps(context, _blocked);
    if (picked == null || !mounted) return;
    setState(() {
      _blocked = picked;
      if (picked.isNotEmpty) _appsError = null;
    });
  }

  void _setKind(HabitKind k) {
    // Another timer keeps the minutes.
    final sameTarget =
        timerPhone.containsKey(k) && timerPhone.containsKey(_kind);
    setState(() {
      if (k.isInteractive && !sameTarget) {
        _target.text = defaultTarget(k).toString();
      }
      _kind = k;
      _targetError = null;
      if (k == HabitKind.dont && _blocked.isEmpty && _sites.isEmpty) {
        _blocked = [...socialPackages];
        _sites.addAll(socialSites);
      }
    });
  }

  /// A dropdown that says what each choice does.
  Widget _explained(String label,
          Map<HabitKind, ({String name, String help})> choices, HabitKind value,
          {bool help = true}) =>
      DropdownButtonFormField<HabitKind>(
        key: ValueKey(label),
        initialValue: value,
        decoration: InputDecoration(
            labelText: label,
            helperText: help ? choices[value]!.help : null,
            helperMaxLines: 8),
        isExpanded: true,
        // As tall as each explanation needs.
        itemHeight: null,
        selectedItemBuilder: (_) => [
          for (final c in choices.values)
            Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ],
        items: [
          for (final e in choices.entries)
            DropdownMenuItem(
              value: e.key,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.s8),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.value.name),
                      Text(e.value.help,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: Palette.textSecondary)),
                    ]),
              ),
            ),
        ],
        onChanged: (k) {
          // Picking Timer again must not undo the choice below it.
          if (k != null && k != value) _setKind(k);
        },
      );

  Widget _targetField() => TextField(
        controller: _target,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
            labelText: 'Target', suffixText: _unit, errorText: _targetError),
      );

  Widget _partField() => DropdownButtonFormField<PartOfDay>(
        initialValue: _part,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Part of day'),
        items: [
          for (final p in PartOfDay.values)
            DropdownMenuItem(value: p, child: Text(p.label)),
        ],
        onChanged: (p) => setState(() => _part = p ?? _part),
      );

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
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(
                label: 'Icon: $_icon',
                button: true,
                expanded: _iconsOpen,
                excludeSemantics: true,
                onTap: () => setState(() => _iconsOpen = !_iconsOpen),
                child: Pressable(
                  onTap: () => setState(() => _iconsOpen = !_iconsOpen),
                  child: Container(
                    width: 56,
                    height: 56,
                    color: Palette.raised,
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(habitIcons[_icon] ?? Icons.check_sharp,
                              color: Palette.text),
                          Icon(
                              _iconsOpen
                                  ? Icons.expand_less_sharp
                                  : Icons.expand_more_sharp,
                              size: 16,
                              color: Palette.textSecondary),
                        ]),
                  ),
                ),
              ),
              const SizedBox(width: Space.s12),
              Expanded(
                child: TextField(
                  controller: _title,
                  focusNode: _titleFocus,
                  autofocus: existing == null,
                  textCapitalization: TextCapitalization.sentences,
                  decoration:
                      InputDecoration(labelText: 'Title', errorText: _titleError),
                  onChanged: (_) {
                    if (_titleError != null) setState(() => _titleError = null);
                  },
                ),
              ),
            ]),
            if (_iconsOpen) ...[
              const SizedBox(height: Space.s12),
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
                      onTap: () => setState(() {
                        _icon = e.key;
                        _iconsOpen = false;
                      }),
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
            ],
            if (!(existing?.isBuiltIn ?? false)) ...[
              const SizedBox(height: Space.s16),
              _explained('Type', habitTypes, habitTypeOf(_kind)),
            ],
            if (_kind.isInteractive) ...[
              const SizedBox(height: Space.s16),
              if (timerPhone.containsKey(_kind)) ...[
                SideBySide(
                    _explained('Your phone is', timerPhone, _kind, help: false),
                    _targetField()),
                // Across both, or the narrow field would wrap it into a column.
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      Space.s16, Space.s8, Space.s16, 0),
                  child: Text(timerPhone[_kind]!.help,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Palette.textSecondary)),
                ),
              ] else if (_kind == HabitKind.dont)
                SideBySide(_targetField(), _partField())
              else
                _targetField(),
            ],
            if (_kind == HabitKind.focus)
              ActionRow(
                title: 'Blocked apps (${_blocked.length})',
                icon: Icons.block_sharp,
                onTap: _pickApps,
              ),
            if (_kind == HabitKind.dont) ...[
              const SizedBox(height: Space.s8),
              const Text(
                  'Changes count from the next alarm.',
                  style: TextStyle(color: Palette.textSecondary)),
              if (!_canBlock)
                ActionRow(
                  title: 'Turn on Accessibility, or days are not counted',
                  icon: Icons.warning_amber_sharp,
                  onTap: () {
                    HabitRunner.instance.openBlockerSettings();
                  },
                ),
              ActionRow(
                title: 'Apps ($_blockedCount)',
                icon: Icons.block_sharp,
                onTap: _pickApps,
              ),
              Wrap(spacing: Space.s8, runSpacing: Space.s4, children: [
                for (final site in _sites)
                  InputChip(
                    label: Text(site),
                    deleteButtonTooltipMessage: 'Remove $site',
                    onDeleted: () => setState(() => _sites.remove(site)),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add_sharp, size: 18),
                  label: const Text('Website'),
                  onPressed: _addSite,
                ),
              ]),
            ],
            if ((_kind == HabitKind.focus || _kind == HabitKind.dont) &&
                _appsError != null)
              Text(_appsError!, style: const TextStyle(color: Palette.negative)),
            if (_kind != HabitKind.dont) ...[
              const SizedBox(height: Space.s16),
              SideBySide(
                  DropdownButtonFormField<int>(
                initialValue: _perWeek ?? 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'How often'),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Every day')),
                  for (var i = 1; i <= 6; i++)
                    DropdownMenuItem(value: i, child: Text(perWeekText(i)!)),
                ],
                onChanged: (n) => setState(() => _perWeek = n == 0 ? null : n),
              ), _partField()),
            ],
            if (_kind != HabitKind.dont) ...[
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
            ],
            const SizedBox(height: Space.s16),
            // One line, or two when the text is large.
            OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                if (existing != null && !existing.isBuiltIn)
                  TextButton.icon(
                    icon: const Icon(Icons.delete_sharp),
                    label: const Text('Delete'),
                    style: TextButton.styleFrom(
                        foregroundColor: Palette.negative),
                    onPressed: () => Navigator.pop(context, _EditResult.remove()),
                  )
                else
                  const SizedBox.shrink(),
                Wrap(alignment: WrapAlignment.end, spacing: Space.s8, children: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel')),
                  FilledButton(onPressed: _save, child: const Text('Save')),
                ]),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Multi-select of installed apps; pops the chosen package names.
/// Lets the user choose the apps a focus block blocks; null when dismissed.
Future<List<String>?> pickBlockedApps(
        BuildContext context, List<String> selected) =>
    showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AppPicker(selected: selected),
    );

class _AppPicker extends StatefulWidget {
  const _AppPicker({required this.selected});
  final List<String> selected;

  @override
  State<_AppPicker> createState() => _AppPickerState();
}

class _AppPickerState extends State<_AppPicker> {
  late final Set<String> _sel = {...widget.selected};

  /// Shown first. Follows [_sel] only when the search changes, so a row never
  /// jumps away from under a finger.
  late Set<String> _top = {..._sel};
  List<({String package, String label})>? _apps;
  String _query = '';

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.launchableApps().then((a) {
      if (mounted) setState(() => _apps = a);
    });
  }

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    final found = [
      for (final a in apps ?? const <({String package, String label})>[])
        if (a.label.toLowerCase().contains(_query.toLowerCase())) a,
    ];
    final shown = [
      ...found.where((a) => _top.contains(a.package)),
      ...found.where((a) => !_top.contains(a.package)),
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: TextField(
            decoration: const InputDecoration(
                labelText: 'Search apps', prefixIcon: Icon(Icons.search_sharp)),
            onChanged: (v) => setState(() {
              _query = v;
              _top = {..._sel};
            }),
          ),
        ),
        Expanded(
          child: apps == null
              ? const Center(child: CircularProgressIndicator())
              : apps.isEmpty
                  ? const Center(child: Text('App list unavailable'))
                  : ListView(children: [
                      for (final a in shown)
                        CheckboxListTile(
                          secondary: AppIcon(a.package, size: 32),
                          title: Text(a.label),
                          value: _sel.contains(a.package),
                          onChanged: (v) => setState(() => v == true
                              ? _sel.add(a.package)
                              : _sel.remove(a.package)),
                        ),
                    ]),
        ),
        Padding(
          padding: const EdgeInsets.all(Space.gutter),
          child: FilledButton(
              onPressed: () => Navigator.pop(context, _sel.toList()),
              child: Text('Done (${_sel.length})')),
        ),
      ]),
    );
  }
}
