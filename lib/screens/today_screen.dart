import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/habit_icons.dart';
import '../design/components.dart';
import '../models/alarm_config.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/calendar_service.dart';
import '../services/habit_logic.dart';
import '../services/time_format.dart';
import '../services/weather_service.dart';
import '../widgets/briefing_button.dart';
import '../widgets/permission_banner.dart';
import '../widgets/streak_card.dart';
import 'alarms_screen.dart';
import 'habit_runner_routes.dart';
import 'habits_edit_screen.dart';
import 'ring_screen.dart';

/// Kept for habits_edit_screen.dart; delegates to the shared formatter.
String formatMinutes(BuildContext context, int minutes) =>
    formatMinutesOfDay(context, minutes);

enum TodaySection { nextAlarm, streak, briefing, checklist }

/// Which sections come in which order. In the evening, or once the checklist
/// is complete, the next alarm matters most and the briefing is secondary;
/// during the day the briefing and the checklist lead.
List<TodaySection> todayOrder({required DateTime now, required bool checklistDone}) {
  if (now.hour >= 18 || checklistDone) {
    return const [
      TodaySection.nextAlarm,
      TodaySection.streak,
      TodaySection.briefing,
      TodaySection.checklist,
    ];
  }
  return const [
    TodaySection.briefing,
    TodaySection.checklist,
    TodaySection.streak,
    TodaySection.nextAlarm,
  ];
}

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
                'Yesterday complete — streak restored: ${s.streak} ${s.streak == 1 ? 'day' : 'days'}')));
    }
  }

  String _greeting(DateTime now) {
    if (now.hour < 12) return 'Good morning';
    if (now.hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  Widget _checklist(AppState s, DateTime day) {
    final tt = Theme.of(context).textTheme;
    final habits = s.habitsOn(day);
    return Column(
      key: const ValueKey('checklist'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Checklist',
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, Space.s24, Space.s4, Space.s8),
          trailing: IconButton(
            tooltip: 'Edit habits',
            icon: const Icon(Icons.edit_sharp),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HabitsEditScreen())),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('Today')),
              ButtonSegment(value: true, label: Text('Yesterday')),
            ],
            selected: {_yesterday},
            onSelectionChanged: (v) => setState(() => _yesterday = v.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, Space.s8, Space.gutter, Space.s8),
          child: Text(
              _yesterday
                  ? "Missed a tick yesterday? Fix it until midnight.\n"
                      "Ticking here repairs yesterday's streak"
                  : 'Missed a tick yesterday? Fix it until midnight.',
              style: tt.bodySmall?.copyWith(color: Palette.textSecondary)),
        ),
        if (habits.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Space.gutter),
            child: Text('No habits enabled. Tap the pencil to add some.',
                style: tt.bodyMedium?.copyWith(color: Palette.textSecondary)),
          )
        else
          for (final (part, group) in groupByPartOfDay(habits)) ...[
            SectionHeader(part.label,
                padding: const EdgeInsets.fromLTRB(
                    Space.gutter, Space.s16, Space.gutter, Space.s8)),
            RowGroup(children: [
              for (final h in group)
                _HabitRow(
                  habit: h,
                  state: s,
                  day: day,
                  isToday: !_yesterday,
                  onChanged: (v) => _toggle(s, h, v, day),
                ),
            ]),
          ],
        Padding(
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, Space.s16, Space.gutter, Space.s24),
          child: OutlinedButton.icon(
            icon: const Icon(Icons.fitness_center_sharp),
            label: const Text('Practice pushups'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const RingScreen(alarmId: -1, practice: true))),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    // The date rolled over while the app stayed open: back to Today.
    final key = AppState.dayKey(now);
    if (key != _dayKey) {
      _dayKey = key;
      _yesterday = false;
    }
    final day = _yesterday
        ? DateTime(now.year, now.month, now.day - 1)
        : DateTime(now.year, now.month, now.day);
    final todayDone = s.enabledHabits.isNotEmpty &&
        s.enabledHabits.every((h) => s.isDone(h.id, DateTime(now.year, now.month, now.day)));
    final order = todayOrder(now: now, checklistDone: todayDone);
    final evening = order.first == TodaySection.nextAlarm;

    Widget card(Widget c, Key k) => Padding(
        key: k,
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, 0, Space.gutter, Space.s12),
        child: c);

    Widget? build1(TodaySection sec) => switch (sec) {
          TodaySection.nextAlarm =>
            card(_NextAlarmCard(alarms: s.alarms, now: now), const ValueKey('alarm')),
          TodaySection.streak => card(const StreakCard(), const ValueKey('streak')),
          TodaySection.briefing => s.settings.briefingEnabled
              ? card(_BriefingCard(compact: evening), const ValueKey('briefing'))
              : null,
          TodaySection.checklist => _checklist(s, day),
        };

    // All children keyed: reordering keeps each section's state (the streak
    // card must keep watching for the "routine complete" transition).
    return CollapsingPage(
      title: _greeting(now),
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    Space.gutter, 0, Space.gutter, Space.s16),
                child: Text(formatLongDate(now),
                    style: tt.bodyLarge?.copyWith(color: Palette.textSecondary)),
              ),
              const Padding(
                key: ValueKey('banner'),
                padding: EdgeInsets.symmetric(horizontal: Space.gutter),
                child: PermissionBanner(),
              ),
              for (final sec in order) ?build1(sec),
            ],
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
    AlarmConfig? alarm;
    for (final a in alarms.where((a) => a.enabled)) {
      final t = a.nextOccurrence(now);
      if (next == null || t.isBefore(next)) {
        next = t;
        alarm = a;
      }
    }
    if (next == null || alarm == null) {
      return Plate(
        child: Row(children: [
          const Icon(Icons.alarm_sharp, size: 24, color: Palette.textSecondary),
          const SizedBox(width: Space.s16),
          Expanded(
              child: Text('No alarm set',
                  style: tt.titleMedium?.copyWith(color: Palette.text))),
          OutlinedButton(
            onPressed: () => AlarmsScreen.openEditor(context),
            child: const Text('Add alarm'),
          ),
        ]),
      );
    }
    final a = alarm;
    final meta = [
      if (a.label.trim().isNotEmpty) a.label.trim(),
      if (a.smartWakeMinutes > 0) 'Smart wake ${a.smartWakeMinutes}${nbsp}min',
    ].join(' · ');
    return Plate.accent(
      onTap: () => AlarmsScreen.openEditor(context, existing: a),
      semanticLabel: 'Next alarm, edit',
      child: Row(children: [
        const Icon(Icons.alarm_sharp, size: 24, color: Palette.textSecondary),
        const SizedBox(width: Space.s16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(formatClockOf(context, next), style: TypeScale.number),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: Space.s4),
                Text(meta, style: tt.bodyMedium),
              ],
              const SizedBox(height: Space.s4),
              Text('in ${durationText(next.difference(now))}',
                  style: tt.bodyMedium?.copyWith(
                      color: Palette.textSecondary,
                      fontFeatures: TypeScale.tabular)),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
      ]),
    );
  }
}

class _HabitRow extends StatelessWidget {
  const _HabitRow({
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
    // Interactive habits are earned in their runner, not ticked by hand (today only).
    final runner = habit.kind.isInteractive && isToday;
    final running = state.activeAttempt?.habitId == habit.id;
    return InkWell(
      onTap: runner ? () => openHabitRunner(context, habit) : () => onChanged(!done),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
              horizontal: Space.gutter, vertical: Space.s8),
          child: Row(
            children: [
              HabitGlyph(habit, dim: done),
              const SizedBox(width: Space.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Opacity(
                      opacity: done ? 0.6 : 1,
                      child: Text(habit.title, style: tt.bodyLarge),
                    ),
                    if (habitKindSummary(habit) case final kind?)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.s4),
                        child: Text(kind,
                            style: tt.bodySmall
                                ?.copyWith(color: Palette.textSecondary)),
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
              if (runner && !done)
                TextButton(
                  onPressed: () => openHabitRunner(context, habit),
                  child: Text(running ? 'Running' : 'Start'),
                ),
              if (isPushups && !done && isToday)
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) =>
                              const RingScreen(alarmId: -1, practice: true))),
                  child: const Text('Start'),
                ),
              // Earned in its runner, so there is nothing to tick until it's done.
              if (!runner || done)
                Checkbox(
                  value: done,
                  activeColor: Palette.positive,
                  onChanged: runner ? null : (v) => onChanged(v ?? false),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Daily briefing" card: weather, next events and one Play/Stop button.
/// [compact] (evening / routine done) shows a one-line row that expands.
class _BriefingCard extends StatefulWidget {
  const _BriefingCard({this.compact = false});
  final bool compact;

  @override
  State<_BriefingCard> createState() => _BriefingCardState();
}

class _BriefingCardState extends State<_BriefingCard> with WidgetsBindingObserver {
  late AppState _app;
  WeatherReport? _weather;
  List<DayEvent>? _events; // null = calendar off / no permission
  bool _calendarMissing = false;
  bool _expanded = false;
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

  IconData _icon(int code) {
    if (code == 0 || code == 1) return Icons.wb_sunny_sharp;
    if (code == 2 || code == 3) return Icons.cloud_sharp;
    if (code == 45 || code == 48) return Icons.foggy;
    if (code >= 71 && code <= 77 || code == 85 || code == 86) return Icons.ac_unit_sharp;
    if (code >= 95) return Icons.thunderstorm_sharp;
    return Icons.water_drop_sharp;
  }

  /// "−4" with a real minus sign.
  static String _deg(double v) => '${v.round()}'.replaceFirst('-', '−');

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final st = context.watch<AppState>().settings;

    if (widget.compact && !_expanded) {
      return Plate(
        chamfer: Radii.chamferSmall,
        padding: const EdgeInsets.symmetric(
            horizontal: Space.s16, vertical: Space.s12),
        onTap: () => setState(() => _expanded = true),
        child: Row(children: [
          const Icon(Icons.record_voice_over_sharp,
              size: 20, color: Palette.textSecondary),
          const SizedBox(width: Space.s12),
          Expanded(child: Text('Daily briefing', style: tt.bodyLarge)),
          const Icon(Icons.expand_more_sharp, color: Palette.textMuted),
        ]),
      );
    }

    final w = _weather;
    String weatherLine;
    String? weatherDetail;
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
      weatherLine = '${_deg(w.now)}$nbsp°C · '
          '${d[0].toUpperCase()}${d.substring(1)}'
          '${st.cityLabel.isEmpty ? '' : ' · ${st.cityLabel.split(',').first}'}';
      weatherDetail = 'High ${_deg(w.max)}° · Low ${_deg(w.min)}°'
          '${w.rainChance == null ? '' : ' · ${w.rainChance}%${nbsp}chance of rain'}';
    }

    return Plate(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader('Daily briefing',
              padding: EdgeInsets.zero,
              trailing: widget.compact
                  ? IconButton(
                      tooltip: 'Collapse',
                      icon: const Icon(Icons.expand_less_sharp),
                      onPressed: () => setState(() => _expanded = false))
                  : null),
          if (weatherLine.isNotEmpty) ...[
            const SizedBox(height: Space.s8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(weatherIcon, size: 20, color: Palette.textSecondary),
              const SizedBox(width: Space.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(weatherLine, style: tt.bodyMedium),
                    if (weatherDetail != null)
                      Text(weatherDetail,
                          style: tt.bodySmall?.copyWith(color: Palette.textSecondary)),
                  ],
                ),
              ),
            ]),
          ],
          if (st.briefingCalendar) ...[
            const SizedBox(height: Space.s8),
            if (_calendarMissing)
              Row(children: [
                const Icon(Icons.event_sharp, size: 20, color: Palette.textSecondary),
                const SizedBox(width: Space.s8),
                Expanded(
                    child: Text('Calendar not connected',
                        style: tt.bodyMedium?.copyWith(color: Palette.textSecondary))),
                TextButton(onPressed: _connect, child: const Text('Connect calendar')),
              ])
            else if (_events != null && _events!.isEmpty)
              Row(children: [
                const Icon(Icons.event_available_sharp,
                    size: 20, color: Palette.textSecondary),
                const SizedBox(width: Space.s8),
                Text('Calendar is clear', style: tt.bodyMedium),
              ])
            else if (_events != null)
              for (final e in _events!.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.s4),
                  child: Row(children: [
                    SizedBox(
                      width: 88,
                      child: Text(e.allDay ? 'All day' : formatClockOf(context, e.start),
                          style: tt.bodyMedium?.copyWith(
                              color: Palette.text, fontFeatures: TypeScale.tabular)),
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
          const BriefingPlayButton(expand: true),
        ],
      ),
    );
  }
}
