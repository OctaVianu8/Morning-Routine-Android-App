import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../models/alarm_config.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/briefing_service.dart';
import '../services/calendar_service.dart';
import '../services/weather_service.dart';
import '../services/tts_service.dart';
import '../widgets/streak_card.dart';
import 'alarms_screen.dart';
import 'habits_edit_screen.dart';
import 'ring_screen.dart';

String formatMinutes(BuildContext context, int minutes) =>
    TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60).format(context);

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  bool _yesterday = false;
  String _dayKey = AppState.dayKey(DateTime.now());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _yesterday) {
      setState(() => _yesterday = false);
    }
  }

  void _toggle(AppState s, Habit h, bool done, DateTime day) {
    if (!_yesterday) {
      s.setDone(h.id, done);
      return;
    }
    final before = s.isPerfectDay(day);
    s.setDone(h.id, done, day);
    if (!before && s.isPerfectDay(day)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(
                'Yesterday complete \u2014 streak restored: ${s.streak} ${s.streak == 1 ? 'day' : 'days'}')));
    }
  }

  String _greeting(DateTime now) {
    if (now.hour < 12) return 'Good morning';
    if (now.hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final habits = s.enabledHabits;
    // The date rolled over while the app stayed open: back to Today.
    final key = AppState.dayKey(now);
    if (key != _dayKey) {
      _dayKey = key;
      _yesterday = false;
    }
    final day = _yesterday
        ? DateTime(now.year, now.month, now.day - 1)
        : DateTime(now.year, now.month, now.day);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          Space.gutter, Space.s8, Space.gutter, Space.s24),
      children: [
        Text(_greeting(now), style: TypeScale.title),
        const SizedBox(height: Space.s4),
        Text(DateFormat.MMMMEEEEd().format(now),
            style: tt.bodyLarge?.copyWith(color: Palette.textSecondary)),
        const SizedBox(height: Space.s16),
        const StreakCard(),
        if (s.settings.briefingEnabled) ...[
          const SizedBox(height: Space.s12),
          const _BriefingCard(),
        ],
        const SizedBox(height: Space.s12),
        _NextAlarmCard(alarms: s.alarms, now: now),
        const SectionHeader('Morning checklist',
            padding: EdgeInsets.fromLTRB(0, Space.s24, 0, Space.s12)),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Today')),
            ButtonSegment(value: true, label: Text('Yesterday')),
          ],
          selected: {_yesterday},
          onSelectionChanged: (v) => setState(() => _yesterday = v.first),
        ),
        if (_yesterday)
          Padding(
            padding: const EdgeInsets.only(top: Space.s8),
            child: Text("Ticking here repairs yesterday's streak",
                style: tt.bodySmall?.copyWith(color: Palette.textSecondary)),
          ),
        const SizedBox(height: Space.s12),
        if (habits.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s24),
            child: Text('No habits enabled. Tap "Edit habits" to add some.',
                style: tt.bodyMedium?.copyWith(color: Palette.textSecondary)),
          ),
        for (final h in habits)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s8),
            child: _HabitTile(
              habit: h,
              state: s,
              day: day,
              isToday: !_yesterday,
              onChanged: (v) => _toggle(s, h, v, day),
            ),
          ),
        const SizedBox(height: Space.s8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            icon: const Icon(Icons.edit_sharp, size: 20),
            label: const Text('Edit habits'),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HabitsEditScreen())),
          ),
        ),
      ],
    );
  }
}

class _NextAlarmCard extends StatelessWidget {
  const _NextAlarmCard({required this.alarms, required this.now});
  final List<AlarmConfig> alarms;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    DateTime? next;
    for (final a in alarms.where((a) => a.enabled)) {
      final t = a.nextOccurrence(now);
      if (next == null || t.isBefore(next)) next = t;
    }
    return Plate(
      child: Row(
        children: [
          const Icon(Icons.alarm_sharp, size: 24, color: Palette.textSecondary),
          const SizedBox(width: Space.s16),
          Expanded(
            child: next == null
                ? Text('No alarm set',
                    style: tt.titleMedium?.copyWith(color: Palette.text))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        TimeOfDay.fromDateTime(next).format(context),
                        style: TypeScale.number,
                      ),
                      const SizedBox(height: Space.s4),
                      Text(
                        'in ${_until(next.difference(now))}',
                        style: tt.bodyMedium?.copyWith(
                            color: Palette.textSecondary,
                            fontFeatures: TypeScale.tabular),
                      ),
                    ],
                  ),
          ),
          if (next == null)
            OutlinedButton(
              onPressed: () => AlarmsScreen.openEditor(context),
              child: const Text('Add alarm'),
            ),
        ],
      ),
    );
  }

  static String _until(Duration d) {
    final mins = (d.inSeconds / 60).ceil();
    final days = mins ~/ (24 * 60);
    final h = (mins % (24 * 60)) ~/ 60;
    final m = mins % 60;
    if (days > 0) return '$days d $h h';
    if (h > 0) return '$h h $m min';
    return '$m min';
  }
}

class _HabitTile extends StatelessWidget {
  const _HabitTile({
    required this.habit,
    required this.state,
    required this.day,
    required this.isToday,
    required this.onChanged,
  });
  final Habit habit;
  final AppState state;
  final DateTime day;
  final bool isToday;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final done = state.isDone(habit.id, day);
    final isPushups = habit.id == Habit.pushupsId;
    return Plate(
      chamfer: Radii.chamferSmall,
      padding: const EdgeInsets.symmetric(
          horizontal: Space.s12, vertical: Space.s4),
      onTap: () => onChanged(!done),
      child: Row(
        children: [
          Opacity(
            opacity: done ? 0.5 : 1,
            child: Text(habit.emoji, style: const TextStyle(fontSize: 26)),
          ),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  habit.title,
                  style: tt.bodyLarge?.copyWith(
                    decoration: done ? TextDecoration.lineThrough : null,
                    color: done ? Palette.textMuted : Palette.text,
                  ),
                ),
                if (habit.reminderMinutes != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s4),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.notifications_none_sharp,
                          size: 16, color: Palette.textSecondary),
                      const SizedBox(width: Space.s4),
                      Text(formatMinutes(context, habit.reminderMinutes!),
                          style: tt.bodySmall?.copyWith(
                              color: Palette.textSecondary,
                              fontFeatures: TypeScale.tabular)),
                    ]),
                  ),
              ],
            ),
          ),
          if (isPushups && !done && isToday)
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const RingScreen(alarmId: -1, practice: true))),
              child: const Text('Start'),
            ),
          Checkbox(
            value: done,
            onChanged: (v) => onChanged(v ?? false),
          ),
        ],
      ),
    );
  }
}

/// "Daily briefing" card: weather line, next events and a play button.
class _BriefingCard extends StatefulWidget {
  const _BriefingCard();

  @override
  State<_BriefingCard> createState() => _BriefingCardState();
}

class _BriefingCardState extends State<_BriefingCard> with WidgetsBindingObserver {
  late AppState _app;
  WeatherReport? _weather;
  List<DayEvent>? _events; // null = calendar off / no permission
  bool _calendarMissing = false;
  bool _playing = false;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = context.read<AppState>();
    final st = context.watch<AppState>().settings;
    final key = '${st.briefingWeather}|${st.cityLat}|${st.cityLon}|${st.briefingCalendar}';
    if (key != _loadedFor) {
      _loadedFor = key;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final st = _app.settings;
      WeatherReport? w;
      if (st.briefingWeather && st.hasCity) {
        w = await WeatherService.instance.today(st.cityLat!, st.cityLon!);
      }
      List<DayEvent>? ev;
      var missing = false;
      if (st.briefingCalendar) {
        if (await CalendarService.instance.hasPermission()) {
          ev = await CalendarService.instance.todayEvents();
        } else {
          missing = true;
        }
      }
      if (!mounted) return;
      setState(() {
        _weather = w;
        _events = ev;
        _calendarMissing = missing;
      });
    } catch (e) {
      debugPrint('Briefing card load failed: $e');
    }
  }

  Future<void> _connect() async {
    await CalendarService.instance.connect(ScaffoldMessenger.of(context));
    if (mounted) await _load();
  }

  Future<void> _play() async {
    if (_playing) return;
    setState(() => _playing = true);
    try {
      await BriefingService.instance.speak(_app);
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  Future<void> _stop() => TtsService.instance.stop();

  IconData _icon(int code) {
    if (code == 0 || code == 1) return Icons.wb_sunny_sharp;
    if (code == 2 || code == 3) return Icons.cloud_sharp;
    if (code == 45 || code == 48) return Icons.foggy;
    if (code >= 71 && code <= 77 || code == 85 || code == 86) return Icons.ac_unit_sharp;
    if (code >= 95) return Icons.thunderstorm_sharp;
    return Icons.water_drop_sharp;
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final st = context.watch<AppState>().settings;
    final w = _weather;

    String weatherLine;
    IconData weatherIcon = Icons.cloud_sharp;
    if (!st.briefingWeather) {
      weatherLine = '';
    } else if (!st.hasCity) {
      weatherLine = 'Set your city in Settings for weather';
    } else if (w == null) {
      weatherLine = 'Weather unavailable';
    } else {
      weatherIcon = _icon(w.code);
      final d = w.description;
      weatherLine = '${w.now.round()}\u00b0 \u00b7 '
          '${d[0].toUpperCase()}${d.substring(1)}'
          '${st.cityLabel.isEmpty ? '' : ' \u00b7 ${st.cityLabel.split(',').first}'}';
    }

    return Plate(
      child: Padding(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader('Daily briefing', padding: EdgeInsets.zero),
            if (weatherLine.isNotEmpty) ...[
              const SizedBox(height: Space.s8),
              Row(children: [
                Icon(weatherIcon, size: 20, color: Palette.textSecondary),
                const SizedBox(width: Space.s8),
                Expanded(child: Text(weatherLine, style: tt.bodyMedium)),
              ]),
            ],
            if (st.briefingCalendar) ...[
              const SizedBox(height: Space.s8),
              if (_calendarMissing)
                Row(children: [
                  Icon(Icons.event_sharp, size: 20, color: Palette.textSecondary),
                  const SizedBox(width: Space.s8),
                  Expanded(
                      child: Text('Calendar not connected',
                          style: tt.bodyMedium?.copyWith(color: Palette.textSecondary))),
                  TextButton(onPressed: _connect, child: const Text('Connect calendar')),
                ])
              else if (_events != null && _events!.isEmpty)
                Row(children: [
                  Icon(Icons.event_available_sharp, size: 20, color: Palette.textSecondary),
                  const SizedBox(width: Space.s8),
                  Text('Calendar is clear', style: tt.bodyMedium),
                ])
              else if (_events != null)
                for (final e in _events!.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.s4),
                    child: Row(children: [
                      SizedBox(
                        width: 72,
                        child: Text(
                            e.allDay ? 'All day' : DateFormat.jm().format(e.start),
                            style: tt.bodyMedium?.copyWith(
                                color: Palette.text,
                                fontFeatures: TypeScale.tabular)),
                      ),
                      Expanded(
                          child: Text(e.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodyMedium)),
                    ]),
                  ),
            ],
            const SizedBox(height: Space.s12),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _playing ? null : _play,
                  icon: _playing
                      ? const DelayedLoader(size: 18)
                      : const Icon(Icons.play_arrow_sharp),
                  label: const Text('Play briefing'),
                ),
              ),
              IconButton(
                tooltip: 'Stop',
                icon: const Icon(Icons.stop_circle_sharp),
                onPressed: _stop,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
