import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/alarm_config.dart';
import '../models/habit.dart';
import '../services/alarm_sound_store.dart';
import '../services/app_state.dart';
import '../services/time_format.dart';
import '../services/wear_service.dart';
import 'alarms_screen.dart';

class AlarmEditScreen extends StatefulWidget {
  const AlarmEditScreen({super.key, this.existing});
  final AlarmConfig? existing;

  @override
  State<AlarmEditScreen> createState() => _AlarmEditScreenState();
}

class _AlarmEditScreenState extends State<AlarmEditScreen> {
  late TimeOfDay _time;
  late Set<int> _days;
  late final TextEditingController _label;
  late String _sound;
  late bool _useDefault;
  late int _pushups;
  late bool _math;
  late int _smart;
  bool _watchReachable = true;

  static const _customKey = '__custom__';
  late final int _alarmId;
  String? _customPath;
  String? _customName;

  /// Files imported during this editing session (orphans unless saved).
  final List<String> _imported = [];
  bool _saved = false;
  bool _picking = false;
  AudioPlayer? _player;
  bool _previewing = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final app = context.read<AppState>();
    _time = e != null
        ? TimeOfDay(hour: e.hour, minute: e.minute)
        : const TimeOfDay(hour: 7, minute: 0);
    _days = {...?e?.weekdays};
    _label = TextEditingController(text: e?.label ?? '');
    _alarmId = e?.id ?? app.newAlarmId();
    _sound = e?.sound ?? 'classic';
    _customPath = e?.customSoundPath;
    _customName = e?.customSoundName;
    _useDefault = e?.pushupsOverride == null;
    _pushups = e?.pushupsOverride ?? app.settings.pushupTarget;
    _math = e?.math ?? false;
    _smart = (e?.smartWakeMinutes ?? 0).clamp(0, 60);
    _checkWatch();
  }

  Future<void> _checkWatch() async {
    final st = await WearService.instance.status();
    if (!mounted) return;
    // Only show the hint when the platform really answered "no watch".
    setState(() => _watchReachable = st.watchReachable);
  }

  @override
  void dispose() {
    _stopPreview(dispose: true);
    if (!_saved) {
      // Cancelled: discard files imported in this session, keep the saved one.
      for (final f in _imported) {
        AlarmSoundStore.instance.delete(f);
      }
    }
    _label.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null) setState(() => _time = t);
  }

  Future<void> _stopPreview({bool dispose = false}) async {
    final p = _player;
    if (dispose) _player = null;
    if (!dispose && mounted && _previewing) setState(() => _previewing = false);
    _previewing = false;
    if (p == null) return;
    try {
      await p.stop();
      if (dispose) await p.dispose();
    } catch (e) {
      debugPrint('preview stop failed: $e');
    }
  }

  Future<void> _togglePreview() async {
    if (_previewing) return _stopPreview();
    try {
      final p = _player ??= AudioPlayer();
      p.onPlayerComplete.listen((_) {
        if (mounted) setState(() => _previewing = false);
      });
      await p.setVolume(0.5);
      final custom = _sound == _customKey && _customPath != null;
      if (custom && !await AlarmSoundStore.instance.exists(_customPath!)) {
        _toast('That sound file is missing; the default sound will be used.');
        return;
      }
      await p.play(custom
          ? DeviceFileSource(_customPath!)
          : AssetSource((AlarmConfig.alarmSounds[_sound] ?? AlarmConfig.alarmSounds['classic']!)
              .replaceFirst('assets/', '')));
      if (mounted) setState(() => _previewing = true);
    } catch (e) {
      debugPrint('preview failed: $e');
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Opens the picker; returns true if a new file was imported.
  Future<bool> _chooseFile() async {
    if (_picking) return false;
    _picking = true;
    try {
      await _stopPreview();
      final store = AlarmSoundStore.instance;
      final r = await store.pickAndImport(_alarmId);
      if (!mounted) {
        if (r != null) await store.delete(r.path);
        return false;
      }
      if (r == null) {
        if (store.lastError != null) _toast(store.lastError!);
        return false;
      }
      final old = _customPath;
      setState(() {
        _imported.add(r.path);
        _customPath = r.path;
        _customName = r.name;
        _sound = _customKey;
      });
      // A replaced file from this session was never saved: drop it now.
      if (old != null && _imported.contains(old)) {
        _imported.remove(old);
        await store.delete(old);
      }
      return true;
    } finally {
      _picking = false;
    }
  }

  void _removeCustom() {
    _stopPreview();
    final old = _customPath;
    setState(() {
      if (old != null && _imported.contains(old)) {
        _imported.remove(old);
        AlarmSoundStore.instance.delete(old);
      }
      _customPath = null;
      _customName = null;
      _sound = 'classic';
    });
  }

  Future<void> _save() async {
    _stopPreview();
    final app = context.read<AppState>();
    final e = widget.existing;
    final useCustom = _sound == _customKey && _customPath != null;
    // A new time or new days are meant to ring; only a break goes on.
    final sameTime = e != null &&
        e.hour == _time.hour &&
        e.minute == _time.minute &&
        setEquals(e.weekdays, _days);
    final alarm = AlarmConfig(
      id: _alarmId,
      hour: _time.hour,
      minute: _time.minute,
      weekdays: _days,
      enabled: true,
      label: _label.text.trim(),
      pushupsOverride: _useDefault ? null : _pushups,
      math: _math,
      sound: useCustom ? 'classic' : _sound,
      smartWakeMinutes: _smart,
      customSoundPath: useCustom ? _customPath : null,
      customSoundName: useCustom ? _customName : null,
      quietUntil: sameTime
          ? e.quietUntil
          : e == null
              ? null
              : app.currentBreak?.quietUntil,
    );
    app.upsertAlarm(alarm);
    _saved = true;
    // Only now remove files the saved alarm no longer uses.
    final store = AlarmSoundStore.instance;
    final keep = alarm.customSoundPath;
    for (final f in [?e?.customSoundPath, ..._imported]) {
      if (f != keep) store.delete(f);
    }
    store.pruneUnused([for (final a in app.alarms) ?a.customSoundPath]);
    final rel = relativeTime(alarm.nextOccurrence(DateTime.now()).difference(DateTime.now()));
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text('Alarm set for $rel from now')));
    if (_math && !(e?.math ?? false)) await _offerPushupsOff(app);
    if (mounted) Navigator.of(context).pop();
  }

  /// A pushup habit that no alarm ticks any more would break the streak.
  Future<void> _offerPushupsOff(AppState app) async {
    final on = {for (final h in app.enabledHabits) h.id};
    if (!on.contains(Habit.pushupsId) ||
        app.alarms.any((a) => a.enabled && !a.math)) {
      return;
    }
    final off = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Turn off the pushups habit?'),
        content: const Text(
            'No alarm uses pushups now, so nothing ticks this habit for you. '
            'If you keep it, tick it yourself, or a missed day counts against your streak.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep it')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Turn off')),
        ],
      ),
    );
    if (off == true) app.setEnabledHabits(on..remove(Habit.pushupsId));
  }

  void _delete() {
    _stopPreview();
    final app = context.read<AppState>();
    final alarm = widget.existing!;
    app.deleteAlarm(alarm.id);
    final sound = alarm.customSoundPath;
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    messenger
        .showSnackBar(SnackBar(
          content: const Text('Alarm deleted'),
          persist: false,
          action: SnackBarAction(
              label: 'Undo', onPressed: () => app.upsertAlarm(alarm)),
        ))
        .closed
        .then((_) {
      // Keep the sound file while the alarm can still come back.
      if (sound != null && app.alarmById(alarm.id) == null) {
        AlarmSoundStore.instance.delete(sound);
      }
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final defaultN = context.watch<AppState>().settings.pushupTarget;
    const secondary = TextStyle(fontSize: 13, color: Palette.textSecondary);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'New alarm' : 'Edit alarm'),
        actions: [
          if (widget.existing != null)
            IconButton(
                icon: const Icon(Icons.delete_sharp),
                tooltip: 'Delete',
                onPressed: _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.s8, Space.gutter, Space.s32),
        children: [
          Plate(
            onTap: _pickTime,
            padding: const EdgeInsets.symmetric(vertical: Space.s24),
            child: Center(
              child: Text(formatClock(context, _time.hour, _time.minute),
                  style: TypeScale.scoreboard),
            ),
          ),
          const SectionHeader('Repeat',
              padding: EdgeInsets.only(top: Space.s24, bottom: Space.s8)),
          Row(children: [
            for (var d = DateTime.monday; d <= DateTime.sunday; d++) ...[
              if (d > DateTime.monday) const SizedBox(width: Space.s4),
              Expanded(
                child: DayToggle(
                  label: dayNames[d - 1],
                  selected: _days.contains(d),
                  onTap: () => setState(
                      () => _days.contains(d) ? _days.remove(d) : _days.add(d)),
                ),
              ),
            ],
          ]),
          Padding(
            padding: const EdgeInsets.only(top: Space.s8),
            child: Text(repeatSummary(_days), style: secondary),
          ),
          const SizedBox(height: Space.s24),
          TextField(
            controller: _label,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Label'),
          ),
          const SizedBox(height: Space.s16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('$_sound$_customPath'),
                initialValue: _sound,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Sound'),
                items: [
                  for (final k in AlarmConfig.alarmSounds.keys)
                    DropdownMenuItem(
                        value: k, child: Text(k[0].toUpperCase() + k.substring(1))),
                  const DropdownMenuItem(
                      value: _customKey, child: Text('From my phone\u2026')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  _stopPreview();
                  if (v == _customKey && _customPath == null) {
                    await _chooseFile();
                  } else {
                    setState(() => _sound = v);
                  }
                },
              ),
            ),
            const SizedBox(width: Space.s8),
            IconButton.filledTonal(
              tooltip: _previewing ? 'Stop preview' : 'Play preview',
              icon: Icon(_previewing ? Icons.stop_sharp : Icons.play_arrow_sharp),
              onPressed: _togglePreview,
            ),
          ]),
          if (_sound == _customKey && _customPath != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.s8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.music_note_sharp,
                      size: 20, color: Palette.textSecondary),
                  const SizedBox(width: Space.s8),
                  Expanded(
                    child: Text(displaySoundName(_customName ?? 'Custom sound'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14)),
                  ),
                ]),
                Wrap(spacing: Space.s8, children: [
                  TextButton(onPressed: _chooseFile, child: const Text('Change')),
                  TextButton(
                      onPressed: _removeCustom,
                      child: const Text('Remove (use default)')),
                ]),
              ]),
            ),
          const SectionHeader('Stop it with',
              padding: EdgeInsets.only(top: Space.s24, bottom: Space.s8)),
          StopWithPicker(
              math: _math, onChanged: (v) => setState(() => _math = v)),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s8),
            child: Text(stopWithText(math: _math), style: secondary),
          ),
          if (!_math) Plate(
            padding: EdgeInsets.zero,
            child: RowGroup(children: [
              SwitchRow(
                title: 'Use default pushups',
                subtitle: _useDefault ? '$defaultN${nbsp}pushups' : null,
                value: _useDefault,
                onChanged: (v) => setState(() => _useDefault = v),
              ),
              if (!_useDefault)
                StepperRow(
                  title: 'Pushups for this alarm',
                  value: _pushups,
                  min: 1,
                  max: 100,
                  onChanged: (v) => setState(() => _pushups = v),
                ),
            ]),
          ),
          const SectionHeader('Smart wake-up (watch)',
              padding: EdgeInsets.only(top: Space.s24, bottom: Space.s8)),
          Plate(
            padding: EdgeInsets.zero,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SliderRow(
                title: 'Window',
                subtitle: _smart == 0
                    ? 'Ring early when your watch detects light sleep'
                    : 'Ring up to $_smart${nbsp}min early when your watch detects light sleep',
                value: _smart.toDouble(),
                min: 0,
                max: 60,
                divisions: 12,
                label: _smart == 0 ? 'Off' : '$_smart${nbsp}min',
                minLabel: '0${nbsp}min',
                maxLabel: '60${nbsp}min',
                onChanged: (v) => setState(() => _smart = (v / 5).round() * 5),
              ),
              if (_smart > 0 && !_watchReachable)
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                      Space.gutter, 0, Space.gutter, Space.s12),
                  child: Text(
                      'No watch connected \u2014 the alarm will ring at the set time',
                      style: TextStyle(fontSize: 13, color: Palette.negative)),
                ),
            ]),
          ),
          const SizedBox(height: Space.s32),
          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.check_sharp),
            label: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

String stopWithText({required bool math}) => math
    ? 'Math problems stop it. The camera stays off.'
    : 'The phone stands on the floor and the camera counts. Knee pushups count too.';

/// Pushups or math, for one alarm.
class StopWithPicker extends StatelessWidget {
  const StopWithPicker({super.key, required this.math, required this.onChanged});

  final bool math;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Pushups')),
            ButtonSegment(value: true, label: Text('Math')),
          ],
          selected: {math},
          onSelectionChanged: (s) => onChanged(s.single),
        ),
      );
}

const dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Square cut-corner weekday toggle (48 high, no ripple).
class DayToggle extends StatelessWidget {
  const DayToggle(
      {super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : Motion.fast,
          curve: Motion.curve,
          height: Space.s48,
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: selected ? Palette.on : Palette.card,
            shape: plateShape(
              chamfer: Radii.chamferSmall,
              side: BorderSide(
                  color: selected ? Palette.on : Palette.hairline),
            ),
          ),
          child: Text(label,
              maxLines: 1,
              style: TextStyle(
                  fontFamily: TypeScale.display,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: selected ? Palette.onOn : Palette.textSecondary)),
        ),
      ),
    );
  }
}
