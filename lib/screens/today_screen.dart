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
import '../services/reminder_service.dart';
import '../services/time_format.dart';
import '../services/weather_service.dart';
import '../widgets/break_banner.dart';
import '../widgets/briefing_button.dart';
import '../widgets/old_app_banner.dart';
import '../widgets/permission_banner.dart';
import '../widgets/runner_parts.dart';
import '../widgets/skip_row.dart';
import '../widgets/streak_card.dart';
import 'alarms_screen.dart';
import 'gym_screen.dart';
import 'habit_runner_routes.dart';
import 'habits_edit_screen.dart';
import 'ring_screen.dart';

/// Kept for habits_edit_screen.dart; delegates to the shared formatter.
String formatMinutes(BuildContext context, int minutes) =>
    formatMinutesOfDay(context, minutes);

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  String _greeting(DateTime now) {
    if (now.hour < 12) return 'Good morning';
    if (now.hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  Widget _checklist(AppState s) {
    final tt = Theme.of(context).textTheme;
    final habits = s.enabledHabits;
    Widget title(String text) => SectionHeader(
          text,
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, 0, Space.s4, Space.s4),
          trailing: IconButton(
            tooltip: 'Edit habits',
            icon: const Icon(Icons.edit_sharp),
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HabitsEditScreen())),
          ),
        );
    return Column(
      key: const ValueKey('checklist'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (habits.isEmpty) title('Checklist'),
        if (habits.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Space.gutter),
            child: Text('No habits enabled. Tap the pencil to add some.',
                style: tt.bodyMedium?.copyWith(color: Palette.textSecondary)),
          )
        else
          for (final (i, (part, group)) in groupByPartOfDay(habits).indexed) ...[
            // The first part of the day is also the title of the whole list.
            if (i == 0)
              title('${part.label} checklist')
            else
              SectionHeader(part.label,
                  padding: const EdgeInsets.fromLTRB(
                      Space.gutter, Space.s8, Space.gutter, Space.s4)),
            RowGroup(children: [
              for (final h in group)
                _HabitRow(
                  habit: h,
                  state: s,
                  onChanged: (v) => s.setDone(h.id, v),
                ),
            ]),
          ],
        const SizedBox(height: Space.s16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    Widget card(Widget c, Key k) => Padding(
        key: k,
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, 0, Space.gutter, Space.s12),
        child: c);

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
                child: Column(
                    children: [BreakBanner(), OldAppBanner(), PermissionBanner()]),
              ),
              // Always in this order, so everything stays where you look for it.
              card(_NextAlarmCard(alarms: s.alarms, now: now), const ValueKey('alarm')),
              if (s.settings.briefingEnabled)
                card(const _BriefingCard(), const ValueKey('briefing')),
              _checklist(s),
              card(const StreakCard(), const ValueKey('streak')),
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
    // Any that would have rung first, or the next one.
    final silent = alarms
        .where((x) => x.enabled && x.skippedAfter(now) != null)
        .firstOrNull;
    final far = next.isAfter(DateTime(now.year, now.month, now.day + 2));
    final meta = [
      if (a.label.trim().isNotEmpty) a.label.trim(),
      if (a.smartWakeMinutes > 0) 'Smart wake ${a.smartWakeMinutes}${nbsp}min',
    ].join(' · ');
    // The banner above already says why a break keeps it silent.
    final skip = silent == null ||
        (context.watch<AppState>().currentBreak?.ring ?? true);
    return Plate.accent(
      padding: EdgeInsets.fromLTRB(
          Space.s16, Space.s16, Space.s16, skip ? Space.s4 : Space.s16),
      onTap: () => AlarmsScreen.openEditor(context, existing: a),
      semanticLabel: 'Next alarm, edit',
      child: Column(children: [
       Row(children: [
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
              Text(
                  far
                      ? formatNearDay(next)
                      : 'in ${durationText(next.difference(now))}',
                  style: tt.bodyMedium?.copyWith(
                      color: Palette.textSecondary,
                      fontFeatures: TypeScale.tabular)),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
      ]),
        if (skip) SkipRow(silent ?? a),
      ]),
    );
  }
}

class _HabitRow extends StatelessWidget {
  const _HabitRow({
    required this.habit,
    required this.state,
    required this.onChanged,
  });
  final Habit habit;
  final AppState state;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final dont = habit.isDont ? state.dontStatus(habit.id) : null;
    final done = dont == DontStatus.kept || state.isDone(habit.id);
    final timer = habit.kind == HabitKind.timer;
    final isPushups = habit.id == Habit.pushupsId;
    final isGym = habit.id == Habit.gymId;
    // Interactive habits are earned in their runner, not ticked by hand.
    final runner = habit.kind.isInteractive && !habit.isDont;
    final attempt = state.activeAttempt;
    final running = attempt?.habitId == habit.id;
    final weeks = habit.perWeek == null ? 0 : state.weeksInARow(habit.id);
    final details = [
      ?habitKindSummary(habit),
      if (habit.perWeek != null && !habit.isDont)
        '${state.doneThisWeek(habit.id)} of ${habit.perWeek} this week',
      if (weeks > 0) '$weeks ${weeks == 1 ? 'week' : 'weeks'} in a row',
    ];
    return InkWell(
      onTap: habit.isDont || (timer && (running || done))
          ? null
          : isGym
              ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const GymScreen()))
              : runner
              ? () => openHabitRunner(context, habit)
              : () => onChanged(!done),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          // The checkbox brings its own space, so its box lines up with the edge.
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, Space.s8, 0, Space.s8),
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
                    if (details.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: Space.s4),
                        child: Text(details.join(' · '),
                            style: tt.bodySmall
                                ?.copyWith(color: Palette.textSecondary)),
                      ),
                    if (dont != null)
                      _DontMark(habit: habit, status: dont, state: state),
                    if (timer && running && attempt!.endsAt != null)
                      Ticking(
                        key: ValueKey(attempt.endsAt),
                        until: attempt.endsAt!,
                        onEnd: state.timeUp,
                        builder: (left) => _RowStatus(Icons.timer_sharp,
                            Palette.info, '${formatCountdown(left)} left'),
                      ),
                    if (habit.reminderMinutes != null && !habit.isDont)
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
              if (timer && running)
                TextButton(
                  onPressed: () {
                    state.endAttempt(success: false);
                    unawaited(ReminderService.instance.cancelFocusDone());
                  },
                  child: const Text('Stop'),
                )
              else if (runner && !done)
                TextButton(
                  onPressed: () => openHabitRunner(context, habit),
                  child: Text(running ? 'Running' : 'Start'),
                ),
              if (isPushups && !done)
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) =>
                              const RingScreen(alarmId: -1, practice: true))),
                  child: const Text('Start'),
                ),
              // Earned in its runner, so there is nothing to tick until it's done.
              if (dont == null && (!runner || done))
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

/// A line under a habit's title: an icon and a word, never colour alone.
class _RowStatus extends StatelessWidget {
  const _RowStatus(this.icon, this.color, this.text);
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Space.s4),
        child: Row(children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: Space.s4),
          Flexible(
              child: Text(text,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontFeatures: TypeScale.tabular))),
        ]),
      );
}

/// How today's "don't" went so far; nothing before the alarm.
class _DontMark extends StatelessWidget {
  const _DontMark(
      {required this.habit, required this.status, required this.state});
  final Habit habit;
  final DontStatus status;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final end = state.dontEndsAt(habit.id);
    return switch (status) {
      DontStatus.none => const SizedBox.shrink(),
      DontStatus.kept => const _RowStatus(Icons.check_sharp, Palette.positive, 'Kept'),
      DontStatus.broken => const _RowStatus(Icons.close_sharp, Palette.negative, 'Broken'),
      DontStatus.running => Ticking(
          key: ValueKey(end),
          until: end ?? DateTime.now(),
          onEnd: state.timeUp,
          builder: (left) => _RowStatus(Icons.hourglass_bottom_sharp, Palette.info,
              '${(left.inSeconds / 60).ceil()} min left'),
        ),
    };
  }
}

/// "Daily briefing" card: weather, next events and one Play/Stop button.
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
          const SectionHeader('Daily briefing',
              padding: EdgeInsets.zero,
              trailing: BriefingPlayButton(label: 'Play')),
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
        ],
      ),
    );
  }
}
