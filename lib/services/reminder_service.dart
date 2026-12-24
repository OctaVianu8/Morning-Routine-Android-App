import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/app_settings.dart';
import '../models/day_break.dart';
import '../models/habit.dart';
import 'app_state.dart';
import 'evening_plan.dart';
import 'time_format.dart';
import 'weekly_review.dart';

/// Daily habit reminders as local notifications. Never throws.
class ReminderService {
  ReminderService._();
  static final ReminderService instance = ReminderService._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _inited = false;

  /// Set to true when a tap on the evening notification asks for the Today
  /// tab; HomeShell consumes it (and resets it to false).
  final ValueNotifier<bool> openTodayRequest = ValueNotifier<bool>(false);

  /// The same for the nightly alarm check and the Alarms tab.
  final ValueNotifier<bool> openAlarmsRequest = ValueNotifier<bool>(false);

  /// Set by a tap on the weekly notification; main.dart consumes it.
  final ValueNotifier<bool> openReviewRequest = ValueNotifier<bool>(false);

  void _onResponse(NotificationResponse r) => handlePayload(r.payload);

  @visibleForTesting
  void handlePayload(String? payload) {
    if (payload == eveningPayload) openTodayRequest.value = true;
    if (payload == alarmCheckPayload) openAlarmsRequest.value = true;
    if (payload == reviewPayload) openReviewRequest.value = true;
  }

  Future<void> init() async {
    if (_inited) return;
    try {
      tzdata.initializeTimeZones();
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (e) {
        debugPrint('ReminderService: timezone fallback to UTC ($e)');
      }
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: _onResponse,
      );
      _inited = true;
      // Created up front so friend nudges that arrive while the app is in
      // the background (shown by FCM, channel 'friend_nudges') land in it.
      try {
        await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(const AndroidNotificationChannel(
              'friend_nudges',
              'Friend nudges',
              description: 'A friend reminds you to do your routine',
              importance: Importance.high,
            ));
      } catch (e) {
        debugPrint('ReminderService: nudge channel failed: $e');
      }
      try {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true) {
          final r = launch!.notificationResponse;
          if (r != null) _onResponse(r);
        }
      } catch (e) {
        debugPrint('ReminderService: launch details failed: $e');
      }
    } catch (e) {
      debugPrint('ReminderService.init failed: $e');
    }
  }

  Future<bool> requestPermissions() async {
    try {
      if (!_inited) await init();
      if (kIsWeb) return false;
      if (Platform.isAndroid) {
        final r = await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
        return r ?? false;
      }
      if (Platform.isIOS) {
        final r = await _plugin
            .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, sound: true);
        return r ?? false;
      }
    } catch (e) {
      debugPrint('ReminderService.requestPermissions failed: $e');
    }
    return false;
  }

  int _idFor(String habitId) {
    // Stable FNV-1a hash kept in 100000..(2^31-1).
    var h = 0x811c9dc5;
    for (final c in habitId.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return 100000 + h % 2000000000;
  }

  /// During a break that ends on [breakEnd] they start again the day after it.
  Future<void> syncHabits(List<Habit> habits, {DateTime? breakEnd}) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      // Only drop habit reminders; evening reminders live below id 100000.
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.id >= 100000) await _plugin.cancel(id: p.id);
      }
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'habit_reminders',
          'Habit reminders',
          channelDescription: 'Daily reminders for your morning habits',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      );
      final now = tz.TZDateTime.now(tz.local);
      for (final h in habits) {
        final m = h.reminderMinutes;
        if (!h.enabled || m == null) continue;
        try {
          if (breakEnd != null) {
            // A repeating one would start tomorrow, so the first week after the
            // break is planned day by day. Opening the app then repeats again.
            for (var i = 1; i <= 7; i++) {
              await _plugin.zonedSchedule(
                id: _idFor('${h.id}#$i'),
                title: h.title,
                body: 'Time for your morning habit',
                scheduledDate: tz.TZDateTime(tz.local, breakEnd.year,
                    breakEnd.month, breakEnd.day + i, m ~/ 60, m % 60),
                notificationDetails: details,
                androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
              );
            }
            continue;
          }
          var when = tz.TZDateTime(
              tz.local, now.year, now.month, now.day, m ~/ 60, m % 60);
          if (!when.isAfter(now)) {
            when = tz.TZDateTime(
                tz.local, now.year, now.month, now.day + 1, m ~/ 60, m % 60);
          }
          await _plugin.zonedSchedule(
            id: _idFor(h.id),
            title: h.title,
            body: 'Time for your morning habit',
            scheduledDate: when,
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: DateTimeComponents.time,
          );
        } catch (e) {
          debugPrint('ReminderService: schedule ${h.id} failed: $e');
        }
      }
    } catch (e) {
      debugPrint('ReminderService.syncHabits failed: $e');
    }
  }

  /// Re-plans the one-shot evening reminders for the next week. Never throws.
  Future<void> syncEvening(AppState app) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      final now = DateTime.now();
      final plan = planEveningReminders(
        now: now,
        enabled: app.settings.eveningReminderEnabled,
        minutes: app.settings.eveningReminderMinutes,
        isTodayPerfect: app.isPerfectDay(now),
        remaining: app.dailyHabits.length - app.doneCount(),
        streak: app.streak,
        onBreak: app.onBreak,
      );
      for (var i = 0; i < eveningDays; i++) {
        await _plugin.cancel(id: eveningIdBase + i);
      }
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'evening_reminder',
          'Evening reminder',
          channelDescription: 'Nudge when you have not ticked your routine',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
        ),
        iOS: DarwinNotificationDetails(),
      );
      for (final p in plan) {
        try {
          await _plugin.zonedSchedule(
            id: p.id,
            title: p.title,
            body: p.body,
            scheduledDate: tz.TZDateTime(tz.local, p.when.year, p.when.month,
                p.when.day, p.when.hour, p.when.minute),
            notificationDetails: details,
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            payload: eveningPayload,
          );
        } catch (e) {
          debugPrint('ReminderService: evening ${p.id} failed: $e');
        }
      }
    } catch (e) {
      debugPrint('ReminderService.syncEvening failed: $e');
    }
  }

  Future<void> _night = Future.value();

  /// Re-plans the alarm checks and bedtimes. One at a time, so an older plan can't
  /// overwrite a newer one. Never throws.
  Future<void> syncNight(AppState app) =>
      _night = _night.then((_) => _syncNight(app));

  Future<void> _syncNight(AppState app) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      final use24h = PlatformDispatcher.instance.alwaysUse24HourFormat;
      final s = app.settings;
      final now = DateTime.now();
      final pause = app.currentBreak;
      final plan = planNight(
        now: now,
        startDay: pause == null || pause.ring
            ? 0
            : (pause.to.difference(dayOf(now)).inHours / 24).round(),
        checkEnabled: s.alarmCheckEnabled,
        checkMinutes: s.alarmCheckMinutes,
        sleepMinutes: s.bedtimeEnabled ? s.sleepMinutes : null,
        leadMinutes: s.bedtimeLeadMinutes,
        alarms: app.alarms,
        clock: (t) => clockText(t.hour, t.minute, use24h: use24h),
      );
      for (var i = 0; i < eveningDays; i++) {
        await _plugin.cancel(id: alarmCheckIdBase + i);
      }
      for (var i = 0; i <= eveningDays; i++) {
        await _plugin.cancel(id: bedtimeIdBase + i);
      }
      for (final p in plan) {
        await _plugin.zonedSchedule(
          id: p.id,
          title: p.title,
          body: p.body,
          scheduledDate: tz.TZDateTime(tz.local, p.when.year, p.when.month,
              p.when.day, p.when.hour, p.when.minute),
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              'alarm_check',
              'Alarm check and bedtime',
              channelDescription:
                  'Shows your next alarm and when to go to bed for it',
              importance: Importance.defaultImportance,
              priority: Priority.defaultPriority,
            ),
            iOS: DarwinNotificationDetails(),
          ),
          // Too late is useless here: you'd be asleep.
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: alarmCheckPayload,
        );
      }
    } catch (e) {
      debugPrint('ReminderService.syncNight failed: $e');
    }
  }

  /// Re-plans the Sunday review notification. Never throws.
  Future<void> syncWeekly(AppSettings s) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      await _plugin.cancel(id: reviewId);
      if (!s.weeklyReviewEnabled) return;
      final when = nextReview(DateTime.now(), s.weeklyReviewMinutes);
      await _plugin.zonedSchedule(
        id: reviewId,
        title: 'Your week',
        body: 'Tap to see how it went.',
        scheduledDate: tz.TZDateTime(tz.local, when.year, when.month, when.day,
            when.hour, when.minute),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'weekly_review',
            'Weekly review',
            channelDescription: 'A look back at your week, on Sundays',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
        payload: reviewPayload,
      );
    } catch (e) {
      debugPrint('ReminderService.syncWeekly failed: $e');
    }
  }

  int _nudgeCounter = 0;

  /// Shows a friend's nudge immediately (ids 60100-60999). Never throws.
  Future<void> showNudge({required String title, required String body}) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      final id = 60100 + (_nudgeCounter++ % 900); // 60000-60099 reserved for habits
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'friend_nudges',
            'Friend nudges',
            channelDescription: 'A friend reminds you to do your routine',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (e) {
      debugPrint('ReminderService.showNudge failed: $e');
    }
  }

  static const focusDoneId = 60000;

  /// Notifies when a focus block or timer ends, even if the app is closed.
  /// Never throws.
  Future<void> scheduleFocusDone(DateTime at, String habitTitle,
      {String title = 'Timer done'}) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      await _plugin.zonedSchedule(
        id: focusDoneId,
        title: title,
        body: '$habitTitle: ticked off. Nice.',
        scheduledDate: tz.TZDateTime(
            tz.local, at.year, at.month, at.day, at.hour, at.minute, at.second),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'focus_done',
            'Timer done',
            channelDescription: 'Tells you when a timer has finished',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('ReminderService.scheduleFocusDone failed: $e');
    }
  }

  static const restDoneId = 60001;

  /// Buzzes at [at] without a sound, also with the screen off, and clears
  /// itself. Never throws.
  Future<void> scheduleRestDone(DateTime at) async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      await _plugin.zonedSchedule(
        id: restDoneId,
        title: 'Rest is over',
        scheduledDate: tz.TZDateTime.from(at, tz.local),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            'rest_timer',
            'Gym rest timer',
            channelDescription: 'Buzzes, without a sound, when your rest is over',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            playSound: false,
            enableVibration: true,
            vibrationPattern: Int64List.fromList([0, 400, 200, 400]),
            timeoutAfter: 20000,
          ),
          iOS: const DarwinNotificationDetails(presentSound: false),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (e) {
      debugPrint('ReminderService.scheduleRestDone failed: $e');
    }
  }

  Future<void> cancelRestDone() async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      await _plugin.cancel(id: restDoneId);
    } catch (e) {
      debugPrint('ReminderService.cancelRestDone failed: $e');
    }
  }

  Future<void> cancelFocusDone() async {
    try {
      if (!_inited) await init();
      if (!_inited) return;
      await _plugin.cancel(id: focusDoneId);
    } catch (e) {
      debugPrint('ReminderService.cancelFocusDone failed: $e');
    }
  }
}
