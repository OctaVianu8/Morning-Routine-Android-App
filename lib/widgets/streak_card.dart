import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../screens/habit_history_screen.dart';
import '../services/app_state.dart';
import '../services/sound_service.dart';
import '../services/streaks.dart';
import '../services/tts_service.dart';

const _milestones = [3, 7, 14, 21, 30, 50, 75, 100, 150, 200, 365, 500, 1000];

int _nextMilestone(int streak) =>
    _milestones.firstWhere((m) => m > streak, orElse: () => streak + 100);

bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// The streak scoreboard on the Today tab: flame, count-up number, the last
/// seven days as a tally, progress to the next milestone, and a celebration
/// the moment today's routine is completed.
class StreakCard extends StatefulWidget {
  const StreakCard({super.key});

  @override
  State<StreakCard> createState() => _StreakCardState();
}

class _StreakCardState extends State<StreakCard> {
  bool? _wasPerfect;
  Timer? _pending;

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  /// Fires the celebration on the false -> true transition of "today is
  /// perfect". If another screen (e.g. the ringing alarm) is on top, wait for
  /// it to close so its own `pop` can't dismiss our dialog.
  void _track(AppState app) {
    final perfect = app.isPerfectDay(DateTime.now());
    final was = _wasPerfect;
    _wasPerfect = perfect;
    if (was != false || !perfect || _pending != null) return;
    _pending = Timer.periodic(const Duration(milliseconds: 400), (t) {
      if (!mounted) return t.cancel();
      if (ModalRoute.of(context)?.isCurrent != true) return;
      t.cancel();
      _pending = null;
      if (app.isPerfectDay(DateTime.now())) showStreakCelebration(context, app.streak);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    _track(app);

    final tt = Theme.of(context).textTheme;
    final reduce = _reduceMotion(context);
    final streak = app.streak;
    final todayDone = app.isPerfectDay(DateTime.now());
    final habits = app.dailyHabits.length;
    final done = app.doneCount();
    final alive = streak > 0;

    final next = _nextMilestone(streak);
    final now = DateTime.now();
    final frozen = app.isFrozen(DateTime(now.year, now.month, now.day - 1));
    final freezes = app.freezes;
    final donts = app.dontStreak;
    final String message;
    if (todayDone) {
      message = 'Today is done. See you tomorrow!';
    } else if (alive) {
      message = '${frozen ? 'A freeze saved yesterday. ' : ''}'
          'Finish today to reach day ${streak + 1}';
    } else {
      message = 'Complete every habit today to light the flame';
    }

    final content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.local_fire_department_sharp,
            size: 48, color: alive ? Palette.accent : Palette.textMuted),
        const SizedBox(width: Space.s8),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              // The one authored reveal on Today: the number counts up.
              TweenAnimationBuilder<double>(
                tween: Tween(end: streak.toDouble()),
                duration: reduce ? Duration.zero : Motion.reveal,
                curve: Motion.curve,
                builder: (_, v, _) => Text('${v.round()}',
                    // Digits of their own width: a tabular "1" floats in a gap.
                    style: TypeScale.scoreboard.copyWith(
                        fontSize: 72,
                        fontFeatures: const [],
                        color: alive ? Palette.text : Palette.textMuted)),
              ),
              const SizedBox(width: Space.s8),
              Flexible(
                child: Text('day streak',
                    overflow: TextOverflow.ellipsis,
                    style: TypeScale.section.copyWith(color: Palette.textSecondary)),
              ),
            ],
          ),
        ),
      ]),
      const SizedBox(height: Space.s8),
      Text(message, style: tt.bodyMedium?.copyWith(color: Palette.textSecondary)),
      const SizedBox(height: Space.s16),
      _WeekRow(app),
      const SizedBox(height: Space.s12),
      Row(children: [
        Icon(Icons.ac_unit_sharp,
            size: 20, color: freezes > 0 ? Palette.info : Palette.textMuted),
        const SizedBox(width: Space.s8),
        Expanded(
          child: Text(
              freezes == maxFreezes
                  ? '$freezes freezes, the most you can keep'
                  : '${freezes == 0 ? 'No' : freezes} ${freezes == 1 ? 'freeze' : 'freezes'} · next after ${app.daysToFreeze} full ${app.daysToFreeze == 1 ? 'day' : 'days'}',
              style: tt.bodyMedium),
        ),
      ]),
      const SizedBox(height: Space.s16),
      // Progress sits right under its own label; the tally says the numbers,
      // the bar only shows the fraction.
      Row(children: [
        Expanded(
          child: Text('$done of $habits done today',
              style: tt.labelLarge?.copyWith(
                  color: Palette.text, fontFeatures: TypeScale.tabular)),
        ),
        const Icon(Icons.emoji_events_sharp, size: 16, color: Palette.textSecondary),
        const SizedBox(width: Space.s4),
        Text(streak > 0 && streak >= app.bestStreak
                ? 'Personal best'
                : 'Best ${app.bestStreak}',
            style: tt.labelLarge?.copyWith(
                color: Palette.text, fontFeatures: TypeScale.tabular)),
      ]),
      const SizedBox(height: Space.s8),
      TweenAnimationBuilder<double>(
        tween: Tween(end: habits == 0 ? 0 : done / habits),
        duration: reduce ? Duration.zero : Motion.slow,
        curve: Motion.curve,
        builder: (_, v, _) => LinearProgressIndicator(
          value: v,
          minHeight: 6,
          borderRadius: BorderRadius.zero,
          color: Palette.positive,
          backgroundColor: Palette.raised,
        ),
      ),
      if (streak > 0) ...[
        const SizedBox(height: Space.s12),
        Text(
          '${next - streak} ${next - streak == 1 ? 'day' : 'days'} to the $next-day milestone',
          style: tt.bodyMedium?.copyWith(color: Palette.textSecondary),
        ),
      ],
      if (donts > 0 || app.enabledHabits.any((h) => h.isDont)) ...[
        const SizedBox(height: Space.s16),
        Row(children: [
          Icon(Icons.local_fire_department_sharp,
              size: 32, color: donts > 0 ? Palette.violet : Palette.textMuted),
          const SizedBox(width: Space.s8),
          Text('$donts', style: TypeScale.number),
          const SizedBox(width: Space.s8),
          Expanded(
              child: Text("day streak of don'ts",
                  style: tt.bodyLarge?.copyWith(color: Palette.textSecondary))),
        ]),
      ],
      const SizedBox(height: Space.s16),
      Row(children: [
        Expanded(child: Text('Habit history', style: tt.labelLarge)),
        const Icon(Icons.chevron_right_sharp, color: Palette.textMuted),
      ]),
    ]);

    // The next alarm owns the accent edge on Today; the flame carries the
    // streak's colour.
    return Plate(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const HabitHistoryScreen())),
        child: content);
  }
}

class _WeekRow extends StatelessWidget {
  const _WeekRow(this.app);
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final now = DateTime.now();
    final reduce = _reduceMotion(context);
    final dates = [
      for (var i = 6; i >= 0; i--) DateTime(now.year, now.month, now.day - i),
    ];
    final days = [for (final d in dates) app.isPerfectDay(d)];
    const letters = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < days.length; i++)
          Flexible(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(children: [
            Text(
              letters[dates[i].weekday - 1],
              style: tt.labelSmall?.copyWith(
                  color: i == days.length - 1 ? Palette.text : Palette.textMuted,
                  fontWeight: i == days.length - 1 ? FontWeight.w700 : null),
            ),
            const SizedBox(height: Space.s4),
            AnimatedContainer(
              duration: reduce ? Duration.zero : Motion.base,
              curve: Motion.curve,
              width: 32,
              height: 32,
              decoration: ShapeDecoration(
                color: days[i] ? Palette.positive : Palette.raised,
                shape: plateShape(
                  chamfer: 6,
                  side: i == days.length - 1 && !days[i]
                      ? const BorderSide(color: Palette.text, width: 1.5)
                      : BorderSide.none,
                ),
              ),
              child: days[i]
                  ? const Icon(Icons.check_sharp, size: 20, color: Palette.onOn)
                  : app.isFrozen(dates[i])
                      ? const Icon(Icons.ac_unit_sharp,
                          size: 20, color: Palette.info, semanticLabel: 'Frozen')
                      : null,
            ),
            // Today is underlined.
            Container(
              margin: const EdgeInsets.only(top: Space.s4),
              width: 20,
              height: 2,
              color: i == days.length - 1 ? Palette.text : Colors.transparent,
            ),
          ]))),
      ],
    );
  }
}

/// Full-screen "you kept the streak" moment: a scoreboard plate with the
/// number counting up, haptics, the success jingle and a spoken line.
Future<void> showStreakCelebration(BuildContext context, int streak) {
  HapticFeedback.heavyImpact();
  SoundService.instance.success();
  final milestone = _milestones.contains(streak);
  TtsService.instance.speak(milestone
      ? '$streak day streak! Milestone unlocked!'
      : streak == 1
          ? 'Routine complete. Your streak has started!'
          : 'Routine complete. $streak day streak!');
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Palette.deepest.withValues(alpha: 0.94),
    transitionDuration: _reduceMotion(context) ? Duration.zero : Motion.enter,
    transitionBuilder: (context, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Motion.curve), child: child),
    pageBuilder: (_, _, _) => _Celebration(streak: streak, milestone: milestone),
  );
}

class _Celebration extends StatelessWidget {
  const _Celebration({required this.streak, required this.milestone});
  final int streak;
  final bool milestone;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final reduce = _reduceMotion(context);
    final next = _nextMilestone(streak);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.s32),
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Plate.accent(
              padding: const EdgeInsets.symmetric(
                  horizontal: Space.s32, vertical: Space.s24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.local_fire_department_sharp,
                    size: 56, color: Palette.accent),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: reduce ? streak.toDouble() : 0, end: streak.toDouble()),
                  duration: reduce ? Duration.zero : Motion.reveal,
                  curve: Motion.curve,
                  builder: (_, v, _) =>
                      Text('${v.round()}', style: TypeScale.scoreboard),
                ),
              ]),
            ),
            const SizedBox(height: Space.s24),
            Text(
              milestone
                  ? '$streak-day milestone!'
                  : streak == 1
                      ? 'Streak started!'
                      : '$streak-day streak!',
              textAlign: TextAlign.center,
              style: TypeScale.title,
            ),
            const SizedBox(height: Space.s8),
            Text(
              'Morning routine complete. '
              '${next - streak} more ${next - streak == 1 ? 'day' : 'days'} '
              'to the $next-day milestone.',
              textAlign: TextAlign.center,
              style: tt.bodyLarge?.copyWith(color: Palette.textSecondary),
            ),
            const SizedBox(height: Space.s24),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Keep it going'),
            ),
          ]),
        ),
      ),
    );
  }
}
