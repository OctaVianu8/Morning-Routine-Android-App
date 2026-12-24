import 'dart:async';
import 'dart:convert';

import '../models/day_break.dart';
import 'app_state.dart';
import 'habit_runner.dart';

/// Longer than a break and the freezes after it, so nothing changes later on.
const _daysAhead = 20;

/// What the home screen widget shows from now on if the app is never opened:
/// every ring, and for each day the streak and the habits left. Android picks
/// the current one, so it is right after midnight too. Android draws it, see
/// `TodayWidget.kt`; no habit is named, because others can see the screen.
String widgetPlan(AppState app, DateTime now) {
  final end = dayOf(now, _daysAhead);
  final rings = <int>{};
  for (final a in app.alarms.where((a) => a.enabled)) {
    var t = a.nextOccurrence(now);
    while (t.isBefore(end)) {
      rings.add(t.millisecondsSinceEpoch);
      if (!a.repeats) break;
      t = a.nextOccurrence(t);
    }
  }
  final total = app.dailyHabits.length;
  return jsonEncode({
    'rings': rings.toList()..sort(),
    'days': [
      for (var i = 0; i < _daysAhead; i++)
        {
          'from': dayOf(now, i).millisecondsSinceEpoch,
          'streak': app.streakOn(dayOf(now, i)),
          'total': total,
          'left': i == 0 ? total - app.doneCount(now) : total,
          'pause': app.onBreak(dayOf(now, i)),
        },
    ],
  });
}

class HomeWidget {
  HomeWidget._();

  static Timer? _timer;
  static String? _sent;

  /// Hands Android a new plan when it changed. Several changes make one.
  static void sync(AppState app) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 300), () async {
      final plan = widgetPlan(app, DateTime.now());
      if (plan != _sent && await HabitRunner.instance.setWidget(plan)) {
        _sent = plan;
      }
    });
  }
}
