import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/limit.dart';
import '../services/app_state.dart';
import '../services/habit_runner.dart';
import '../services/time_format.dart';
import '../widgets/limit_sheets.dart';
import 'alarm_edit_screen.dart' show DayToggle, dayNames;
import 'habits_edit_screen.dart' show pickBlockedApps;

enum _Time { minutes, always, none }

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
  final _siteInput = TextEditingController();
  late final List<String> _packages = {
    ...?_start?.packages,
    ...widget.packages,
  }.toList();
  late final List<String> _sites =
      {...?_start?.sites, ...widget.sites}.toList();
  late _Time _time = switch (_start?.minutes) {
    0 => _Time.always,
    null when _start != null => _Time.none,
    _ => _Time.minutes,
  };
  late final _minutes = TextEditingController(
      text: '${(_start?.minutes ?? 0) > 0 ? _start!.minutes : 30}');
  late final _opens = TextEditingController(text: '${_start?.opens ?? ''}');
  late bool _hoursOn = _start?.hours != null;
  late bool _asksWhy = _start?.asksWhy ?? false;
  late Strictness _strictness = _start?.strictness ?? Strictness.flexible;
  late final Set<int> _days = {
    ..._start?.hours?.days ?? {1, 2, 3, 4, 5, 6, 7}
  };
  late int _from = _start?.hours?.from ?? 22 * 60;
  late int _to = _start?.hours?.to ?? 7 * 60;
  Map<String, String> _labels = {};
  String? _nameError, _siteError, _minutesError, _opensError, _error;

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
    _siteInput.dispose();
    _minutes.dispose();
    _opens.dispose();
    super.dispose();
  }

  void _suggestName(String name) {
    if (_name.text.trim().isEmpty) _name.text = name;
  }

  Future<void> _pickApps() async {
    final picked = await pickBlockedApps(context, _packages);
    if (picked == null || !mounted) return;
    setState(() {
      _packages
        ..clear()
        ..addAll(picked);
      _error = null;
      if (picked.isNotEmpty) {
        _suggestName(_labels[picked.first] ?? picked.first);
      }
    });
  }

  /// False when the typed text isn't a site.
  bool _addSite() {
    if (_siteInput.text.trim().isEmpty) return true;
    final site = normalizeSite(_siteInput.text);
    setState(() {
      _siteError = site == null ? 'Enter a site like reddit.com' : null;
      if (site == null) return;
      if (!_sites.contains(site)) _sites.add(site);
      _siteInput.clear();
      _error = null;
      _suggestName(site);
    });
    return site != null;
  }

  Future<void> _pickTime(bool from) async {
    final m = from ? _from : _to;
    final t = await showTimePicker(
        context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
    if (t == null || !mounted) return;
    setState(() {
      if (from) {
        _from = t.hour * 60 + t.minute;
      } else {
        _to = t.hour * 60 + t.minute;
      }
    });
  }

  Future<void> _save() async {
    if (!_addSite()) return;
    final always = _time == _Time.always;
    final name = _name.text.trim();
    final minutes = int.tryParse(_minutes.text);
    final opensText = always ? '' : _opens.text;
    final opens = int.tryParse(opensText);
    final hours = _hoursOn && !always;
    setState(() {
      _nameError = name.isEmpty ? 'Give the limit a name' : null;
      _minutesError = _time == _Time.minutes &&
              (minutes == null || minutes < 1 || minutes > 1440)
          ? 'Enter 1 to 1440 minutes'
          : null;
      _opensError = opensText.isNotEmpty && (opens == null || opens < 1)
          ? 'Enter 1 or more, or leave empty'
          : null;
      _error = _packages.isEmpty && _sites.isEmpty
          ? 'Add at least one app or website'
          : _time == _Time.none && opens == null && !hours && !_asksWhy
              ? 'Set at least one rule: minutes, opens, blocked hours or asking why'
              : hours && _days.isEmpty
                  ? 'Choose at least one day for the blocked hours'
                  : null;
    });
    if ([_nameError, _minutesError, _opensError, _error].any((e) => e != null)) {
      return;
    }
    final app = context.read<AppState>();
    final id = _old?.id ?? newLimitId();
    AppLimit make([String? preset]) => AppLimit(
          id: id,
          name: name,
          packages: _packages,
          sites: _sites,
          minutes: switch (_time) {
            _Time.minutes => minutes,
            _Time.always => 0,
            _Time.none => null,
          },
          opens: opens,
          hours: hours ? LimitHours(days: _days, from: _from, to: _to) : null,
          asksWhy: !always && _asksWhy,
          preset: preset,
          strictness: _strictness,
        );
    // Still the same rules as its preset, or custom from now on.
    final preset = app.limitPresets
        .where((p) => p.id == _start?.preset && make().follows(p))
        .firstOrNull;
    final limit = make(preset?.id);
    if (_old != null) return _change(limit, 'Limit saved');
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

  Widget _chip(String label, VoidCallback onDeleted) => InputChip(
        label: Text(label, overflow: TextOverflow.ellipsis),
        deleteButtonTooltipMessage: 'Remove $label',
        onDeleted: () => setState(onDeleted),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );

  Widget _number(TextEditingController c, String label, String? error) =>
      TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label, errorText: error),
      );

  @override
  Widget build(BuildContext context) {
    const header = EdgeInsets.only(top: Space.s24, bottom: Space.s8);
    final always = _time == _Time.always;
    final small = Theme.of(context).textTheme.bodySmall;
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
      // Not a ListView: every field must stay built to keep its error visible.
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.s8, Space.gutter, Space.s32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration:
                  InputDecoration(labelText: 'Name', errorText: _nameError),
            ),
            const SectionHeader('Apps', padding: header),
            Wrap(spacing: Space.s8, children: [
              for (final p in _packages)
                _chip(_labels[p] ?? p, () => _packages.remove(p)),
            ]),
            OutlinedButton.icon(
              onPressed: _pickApps,
              icon: const Icon(Icons.apps_sharp),
              label: const Text('Choose apps'),
            ),
            const SectionHeader('Websites', padding: header),
            Wrap(spacing: Space.s8, children: [
              for (final s in _sites) _chip(s, () => _sites.remove(s)),
            ]),
            TextField(
              controller: _siteInput,
              keyboardType: TextInputType.url,
              autocorrect: false,
              onSubmitted: (_) => _addSite(),
              decoration: InputDecoration(
                labelText: 'Add a website',
                hintText: 'reddit.com',
                errorText: _siteError,
                suffixIcon: IconButton(
                    tooltip: 'Add website',
                    icon: const Icon(Icons.add_sharp),
                    onPressed: _addSite),
              ),
            ),
            const SectionHeader('Daily time', padding: header),
            DropdownButtonFormField<_Time>(
              initialValue: _time,
              isExpanded: true,
              items: const [
                DropdownMenuItem(
                    value: _Time.minutes, child: Text('Minutes per day')),
                DropdownMenuItem(
                    value: _Time.always, child: Text('Always blocked')),
                DropdownMenuItem(
                    value: _Time.none, child: Text('No minute limit')),
              ],
              onChanged: (v) => setState(() {
                _time = v ?? _time;
                _error = null;
              }),
            ),
            if (_time == _Time.minutes) ...[
              const SizedBox(height: Space.s12),
              _number(_minutes, 'Minutes per day', _minutesError),
            ],
            if (!always) ...[
              const SectionHeader('Opens', padding: header),
              _number(_opens, 'Opens per day (optional)', _opensError),
              const SizedBox(height: Space.s12),
              SwitchRow(
                title: 'Blocked hours',
                value: _hoursOn,
                onChanged: (v) => setState(() {
                  _hoursOn = v;
                  _error = null;
                }),
              ),
              if (_hoursOn) ...[
                Row(children: [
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
                ValueRow(
                    title: 'From',
                    value: formatMinutesOfDay(context, _from),
                    onTap: () => _pickTime(true)),
                ValueRow(
                    title: 'To',
                    value: formatMinutesOfDay(context, _to),
                    onTap: () => _pickTime(false)),
                if (_to <= _from)
                  Text(
                      'Runs past midnight into the next day. The days are the ones it starts on.',
                      style: small),
              ],
              SwitchRow(
                title: "Ask why I'm opening it",
                value: _asksWhy,
                onChanged: (v) => setState(() {
                  _asksWhy = v;
                  _error = null;
                }),
              ),
            ],
            const SectionHeader('How hard to change', padding: header),
            RadioGroup<Strictness>(
              groupValue: _strictness,
              onChanged: (v) => setState(() => _strictness = v ?? _strictness),
              child: Column(children: [
                for (final s in Strictness.values)
                  RadioListTile<Strictness>(
                    value: s,
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.label),
                    subtitle: Text(s.about),
                  ),
              ]),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.s16),
              Semantics(
                liveRegion: true,
                child: Text(_error!,
                    style: const TextStyle(color: Palette.negative)),
              ),
            ],
            const SizedBox(height: Space.s32),
            FilledButton.icon(
              onPressed: _save,
              icon: const Icon(Icons.check_sharp),
              label: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
