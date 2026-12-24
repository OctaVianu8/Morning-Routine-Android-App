import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/app_pairs.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/app_icon.dart';
import '../widgets/limit_sheets.dart';
import 'alarm_edit_screen.dart' show DayToggle, dayNames;
import 'habits_edit_screen.dart' show pickBlockedApps;

class LimitEditScreen extends StatefulWidget {
  const LimitEditScreen(
      {super.key,
      this.existing,
      this.draft,
      this.packages = const [],
      this.sites = const []});
  final AppLimit? existing;

  /// What a new limit starts from.
  final AppLimit? draft;

  /// Targets to add to [existing].
  final List<String> packages;
  final List<String> sites;

  @override
  State<LimitEditScreen> createState() => _LimitEditScreenState();
}

class _LimitEditScreenState extends State<LimitEditScreen> {
  late final AppLimit? _old = widget.existing;
  late final AppLimit? _start = _old ?? widget.draft;
  late final _name = TextEditingController(text: _start?.name ?? '');
  late final List<String> _packages = {
    ...?_start?.packages,
    ...widget.packages,
  }.toList();
  late final List<String> _sites =
      {...?_start?.sites, ...widget.sites}.toList();
  late bool _always = _start?.minutes == 0;
  late int? _minutes = _always ? null : _start?.minutes;
  late int? _opens = _start?.opens;
  late LimitHours? _hours = _start?.hours;
  late bool _asksWhy = _start?.asksWhy ?? false;
  late Strictness _strictness = _start?.strictness ?? Strictness.flexible;

  /// Follows the targets until the user types a name.
  late bool _autoName = _name.text.isEmpty;
  bool _tried = false;
  Map<String, String> _labels = {};

  @override
  void initState() {
    super.initState();
    HabitRunner.instance.launchableApps().then((apps) {
      if (mounted) {
        setState(
            () => _labels = {for (final a in apps) a.package: a.label});
      }
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _targetsChanged() {
    if (_autoName) _name.text = targetsName(_packages, _sites, _labels);
  }

  Future<void> _pickApps() async {
    final picked = await pickBlockedApps(context, _packages);
    if (picked == null || !mounted) return;
    setState(() {
      _packages
        ..clear()
        ..addAll(picked);
      _targetsChanged();
    });
  }

  Future<void> _addSite() async {
    final site = await askWebsite(context);
    if (site == null || !mounted) return;
    setState(() {
      if (!_sites.contains(site)) _sites.add(site);
      _targetsChanged();
    });
  }

  Future<void> _pickNumber(String title, String label, int? value, int max,
      ValueChanged<int?> onSet) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _InputDialog(
        title: title,
        label: label,
        initial: '${value ?? ''}',
        keyboard: TextInputType.number,
        formatters: [FilteringTextInputFormatter.digitsOnly],
        action: 'Set',
        canTurnOff: value != null,
        parse: (t) {
          final n = int.tryParse(t);
          return n == null || n < 1 || n > max ? null : '$n';
        },
        error: 'Enter 1 to $max',
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => onSet(int.tryParse(picked)));
  }

  Future<void> _pickHours() async {
    final picked = await showModalBottomSheet<({LimitHours? hours})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _HoursSheet(start: _hours),
    );
    if (picked != null && mounted) setState(() => _hours = picked.hours);
  }

  /// What stops this from being saved, or null.
  String? get _problem => _packages.isEmpty && _sites.isEmpty
      ? 'Add at least one app or website.'
      : !_always &&
              _minutes == null &&
              _opens == null &&
              _hours == null &&
              !_asksWhy
          ? 'Turn on at least one rule.'
          : null;

  void _save() {
    setState(() => _tried = true);
    if (_problem != null) return;
    final app = context.read<AppState>();
    final id = _old?.id ?? newLimitId();
    final typed = _name.text.trim();
    AppLimit make([String? preset]) => AppLimit(
          id: id,
          name: typed.isEmpty ? targetsName(_packages, _sites, _labels) : typed,
          packages: _packages,
          sites: _sites,
          minutes: _always ? 0 : _minutes,
          opens: _always ? null : _opens,
          hours: _always ? null : _hours,
          asksWhy: !_always && _asksWhy,
          preset: preset,
          strictness: _strictness,
        );
    // Still the same rules as its preset, or custom from now on.
    final preset = app.limitPresets
        .where((p) => p.id == _start?.preset && make().follows(p))
        .firstOrNull;
    final limit = make(preset?.id);
    if (_old != null) {
      _change(limit, 'Limit saved');
      return;
    }
    app.upsertLimit(limit);
    sayWithUndo(ScaffoldMessenger.of(context), 'Limit added',
        () => app.deleteLimit(id));
    Navigator.of(context).pop();
  }

  Future<void> _change(AppLimit? limit, String done) async {
    if (await requestLimitChange(context, _old!.id, limit, done) && mounted) {
      Navigator.of(context).pop();
    }
  }

  Widget _chip(String label, AppIcon icon, VoidCallback onDeleted) => InputChip(
        avatar: icon,
        label: Text(label, overflow: TextOverflow.ellipsis),
        deleteButtonTooltipMessage: 'Remove $label',
        onDeleted: () => setState(() {
          onDeleted();
          _targetsChanged();
        }),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );

  @override
  Widget build(BuildContext context) {
    const gutter = EdgeInsets.symmetric(horizontal: Space.gutter);
    final problem = _problem;
    final hours = _hours;
    final missing = missingSites(_packages, _sites);
    return Scaffold(
      appBar: AppBar(
        title: Text(_old == null ? 'New limit' : 'Edit limit'),
        actions: [
          if (_old != null)
            IconButton(
                icon: const Icon(Icons.delete_sharp),
                tooltip: 'Delete',
                onPressed: () => _change(null, 'Limit deleted')),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Space.s32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionHeader('What to block',
                padding: EdgeInsets.fromLTRB(
                    Space.gutter, Space.s8, Space.gutter, Space.s8)),
            Padding(
              padding: gutter,
              child: Wrap(spacing: Space.s8, children: [
                for (final p in _packages)
                  _chip(_labels[p] ?? p, AppIcon(p), () => _packages.remove(p)),
                for (final s in _sites) _chip(s, const AppIcon.site(), () => _sites.remove(s)),
              ]),
            ),
            Padding(
              padding: gutter,
              child: Wrap(
                  spacing: Space.s12,
                  runSpacing: Space.s8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickApps,
                      icon: const Icon(Icons.add_sharp),
                      label: const Text('Apps'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _addSite,
                      icon: const Icon(Icons.add_sharp),
                      label: const Text('Website'),
                    ),
                  ]),
            ),
            if (missing.isNotEmpty)
              ActionRow(
                title:
                    'Also block the ${missing.length == 1 ? 'website' : 'websites'}',
                subtitle: missing.join(', '),
                icon: Icons.language_sharp,
                onTap: () => setState(() {
                  _sites.addAll(missing);
                  _targetsChanged();
                }),
              ),
            const SectionHeader('When to block it'),
            Padding(
              padding: gutter,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Always')),
                  ButtonSegment(value: false, label: Text('With rules')),
                ],
                selected: {_always},
                onSelectionChanged: (v) => setState(() => _always = v.first),
              ),
            ),
            if (!_always) ...[
              const SizedBox(height: Space.s8),
              RowGroup(children: [
                ValueRow(
                  title: 'Time per day',
                  value: _minutes == null
                      ? 'Off'
                      : durationText(Duration(minutes: _minutes!)),
                  onTap: () => _pickNumber('Time per day', 'Minutes per day',
                      _minutes, 1440, (v) => _minutes = v),
                ),
                ValueRow(
                  title: 'Opens per day',
                  value: '${_opens ?? 'Off'}',
                  onTap: () => _pickNumber('Opens per day', 'Opens per day',
                      _opens, 999, (v) => _opens = v),
                ),
                ValueRow(
                  title: 'Blocked hours',
                  subtitle: hours == null ? null : daysText(hours.days),
                  value: hours == null
                      ? 'Off'
                      : '${formatMinutesOfDay(context, hours.from)}–${formatMinutesOfDay(context, hours.to)}',
                  onTap: _pickHours,
                ),
                SwitchRow(
                  title: 'Ask me why',
                  value: _asksWhy,
                  onChanged: (v) => setState(() => _asksWhy = v),
                ),
              ]),
            ],
            const SectionHeader('How hard to change'),
            NavRow(
              title: _strictness.label,
              subtitle: _strictness.about,
              onTap: () => strictnessSheet(
                  context,
                  _strictness,
                  targetsName(_packages, _sites, _labels),
                  (v) => setState(() => _strictness = v)),
            ),
            const SizedBox(height: Space.s16),
            Padding(
              padding: gutter,
              child: TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (v) => _autoName = v.trim().isEmpty,
              ),
            ),
            const SizedBox(height: Space.s24),
            Padding(
              padding: gutter,
              child: Semantics(
                liveRegion: _tried && problem != null,
                child: Text(
                  problem ??
                      limitSummary(
                        [for (final p in _packages) _labels[p] ?? p, ..._sites],
                        clock: (m) => formatMinutesOfDay(context, m),
                        minutes: _always ? 0 : _minutes,
                        opens: _opens,
                        hours: hours,
                        asksWhy: _asksWhy,
                      ),
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: problem == null
                          ? null
                          : _tried
                              ? Palette.negative
                              : Palette.textSecondary),
                ),
              ),
            ),
            const SizedBox(height: Space.s16),
            Padding(
              padding: gutter,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check_sharp),
                label: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The site typed, without "www." and the page, or null.
Future<String?> askWebsite(BuildContext context) => showDialog<String>(
    context: context,
    builder: (_) => _InputDialog(
          title: 'Add a website',
          label: 'Website',
          hint: 'reddit.com',
          keyboard: TextInputType.url,
          action: 'Add',
          parse: normalizeSite,
          error: 'Enter a site like reddit.com',
        ));

/// One text field. Pops the parsed text, '' for "Turn off", or null.
class _InputDialog extends StatefulWidget {
  const _InputDialog({
    required this.title,
    required this.label,
    required this.keyboard,
    required this.action,
    required this.parse,
    required this.error,
    this.hint,
    this.initial = '',
    this.formatters,
    this.canTurnOff = false,
  });
  final String title, label, action, error, initial;
  final String? hint;
  final TextInputType keyboard;
  final List<TextInputFormatter>? formatters;
  final bool canTurnOff;

  /// Null when the text can't be used.
  final String? Function(String) parse;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  late final _text = TextEditingController(text: widget.initial);
  bool _bad = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final value = widget.parse(_text.text);
    if (value == null) return setState(() => _bad = true);
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(widget.title),
        content: TextField(
          controller: _text,
          autofocus: true,
          autocorrect: false,
          keyboardType: widget.keyboard,
          inputFormatters: widget.formatters,
          decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
              errorText: _bad ? widget.error : null),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          if (widget.canTurnOff)
            TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Turn off')),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(onPressed: _submit, child: Text(widget.action)),
        ],
      );
}

class _HoursSheet extends StatefulWidget {
  const _HoursSheet({this.start});
  final LimitHours? start;

  @override
  State<_HoursSheet> createState() => _HoursSheetState();
}

class _HoursSheetState extends State<_HoursSheet> {
  late final Set<int> _days = {
    ...widget.start?.days ?? {1, 2, 3, 4, 5, 6, 7}
  };
  late int _from = widget.start?.from ?? 22 * 60;
  late int _to = widget.start?.to ?? 7 * 60;

  Future<void> _pick(int minutes, ValueChanged<int> onSet) async {
    final t = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: minutes ~/ 60 % 24, minute: minutes % 60));
    if (t != null && mounted) {
      setState(() => onSet(t.hour * 60 + t.minute));
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const SectionHeader('Blocked hours',
                padding: EdgeInsets.fromLTRB(
                    Space.gutter, 0, Space.gutter, Space.s8)),
            ValueRow(
                title: 'From',
                value: formatMinutesOfDay(context, _from),
                onTap: () => _pick(_from, (v) => _from = v)),
            ValueRow(
                title: 'To',
                value: formatMinutesOfDay(context, _to),
                onTap: () => _pick(_to, (v) => _to = v)),
            Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: Space.gutter, vertical: Space.s8),
              child: Row(children: [
                for (var d = 1; d <= 7; d++) ...[
                  if (d > 1) const SizedBox(width: Space.s4),
                  Expanded(
                    child: DayToggle(
                      label: dayNames[d - 1],
                      selected: _days.contains(d),
                      onTap: () => setState(() =>
                          _days.contains(d) ? _days.remove(d) : _days.add(d)),
                    ),
                  ),
                ],
              ]),
            ),
            if (_days.isEmpty || _to <= _from)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
                child: Text(
                    _days.isEmpty
                        ? 'Choose at least one day.'
                        : 'Runs past midnight. The days are the ones it starts on.',
                    style: Theme.of(context).textTheme.bodySmall),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  Space.gutter, Space.s16, Space.gutter, Space.s8),
              child: FilledButton(
                  onPressed: _days.isEmpty
                      ? null
                      : () => Navigator.pop(context, (
                            hours:
                                LimitHours(days: _days, from: _from, to: _to)
                          )),
                  child: const Text('Set')),
            ),
            if (widget.start != null)
              TextButton(
                  onPressed: () => Navigator.pop(context, (hours: null)),
                  child: const Text('Turn off')),
          ],
        ),
      );
}
