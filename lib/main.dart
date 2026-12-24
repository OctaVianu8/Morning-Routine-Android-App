import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'design/theme.dart';
import 'models/habit.dart';
import 'screens/blocked_screen.dart';
import 'screens/shield_block_screen.dart';
import 'services/due_changes.dart';
import 'screens/dont_screen.dart';
import 'screens/earn_screen.dart';
import 'screens/focus_screen.dart';
import 'screens/home_shell.dart';
import 'screens/review_screen.dart';
import 'screens/ring_screen.dart';
import 'screens/settings/backup_screen.dart';
import 'screens/settings/test_alarm_screen.dart';
import 'screens/welcome_screen.dart';
import 'screens/why_screen.dart';
import 'services/alarm_scheduler.dart';
import 'services/app_state.dart';
import 'services/backup_service.dart';
import 'services/crash_reports.dart';
import 'services/habit_runner.dart';
import 'services/home_widget.dart';
import 'services/permission_status.dart';
import 'services/reminder_service.dart';
import 'services/social/social_service.dart';
import 'services/sound_service.dart';
import 'services/test_alarm.dart';
import 'services/tts_service.dart';
import 'services/wear_service.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  CrashReports.install();
  unawaited(SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]));

  final state = await AppState.load();

  // Each service swallows its own errors; a broken TTS engine or notification
  // channel must never keep the alarm from working.
  await TestAlarm.instance.load();
  await AlarmScheduler.instance.init();
  await Future.wait([
    TtsService.instance.init(),
    SoundService.instance.init(),
    ReminderService.instance.init(),
  ]);
  TtsService.instance.enabled = state.settings.voiceEnabled;
  // Engine/voice/rate/pitch; never throws, a broken engine falls back.
  await TtsService.instance.apply(state.settings);

  var askedPermissions = false;
  Future<void> syncAlarms() async {
    TtsService.instance.enabled = state.settings.voiceEnabled;
    unawaited(ReminderService.instance.syncNight(state));
    unawaited(TtsService.instance.apply(state.settings));
    // The welcome explains them first and asks by itself.
    if (!askedPermissions && !state.welcoming && state.alarms.any((a) => a.enabled)) {
      askedPermissions = true;
      await AlarmScheduler.instance.requestPermissions();
    }
    await AlarmScheduler.instance.sync(state.alarms, state.settings);
    await WearService.instance.syncPlan(state.alarms, dryRun: state.settings.smartWakeDryRun);
  }

  void syncLimits() {
    final json = state.limitsJson;
    if (json != null) unawaited(HabitRunner.instance.setLimits(json));
  }

  (bool, int)? weekly;
  void syncWeekly() {
    final s = state.settings;
    final wanted = (s.weeklyReviewEnabled, s.weeklyReviewMinutes);
    if (wanted == weekly) return;
    weekly = wanted;
    unawaited(ReminderService.instance.syncWeekly(s));
  }

  state.addListener(syncWeekly);
  state.onAlarmsChanged = syncAlarms;
  state.onLimitsChanged = syncLimits;
  Future<void> syncHabits() => ReminderService.instance
      .syncHabits(state.habits, breakEnd: state.currentBreak?.to);
  state.onHabitsChanged = syncHabits;
  state.onEveningInputsChanged = () => ReminderService.instance.syncEvening(state);

  state.addListener(() => SocialService.instance.scheduleStatusPush(state));
  state.addListener(() => HomeWidget.sync(state));

  runApp(ChangeNotifierProvider.value(value: state, child: const MorningGloryApp()));

  unawaited(syncAlarms());
  HomeWidget.sync(state);
  syncLimits();
  unawaited(applyDueChanges(state));
  unawaited(syncHabits());
  unawaited(ReminderService.instance.syncEvening(state));
  syncWeekly();
  unawaited(PermissionStatusService.instance.refresh());
  unawaited(BackupService.instance.attach(state, SocialService.instance.profile));
  // Friends: optional and slow-start; never delays the alarm path.
  unawaited(SocialService.instance
      .init()
      .timeout(const Duration(seconds: 20))
      .catchError((Object e) => debugPrint('SocialService init: $e'))
      .whenComplete(() => SocialService.instance.scheduleStatusPush(state)));
}

class MorningGloryApp extends StatefulWidget {
  const MorningGloryApp({super.key, this.ringing});

  /// Ringing alarm ids; tests replace the alarm plugin's stream.
  final Stream<Set<int>>? ringing;

  @override
  State<MorningGloryApp> createState() => _MorningGloryAppState();
}

class _MorningGloryAppState extends State<MorningGloryApp> with WidgetsBindingObserver {
  StreamSubscription<Set<int>>? _ringSub;

  /// Alarm whose RingScreen is currently on the navigator, if any.
  int? _showing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ringSub = (widget.ringing ?? AlarmScheduler.instance.ringingIds).listen(_onRinging);
    ReminderService.instance.openReviewRequest.addListener(_checkReview);
    BackupService.instance.addListener(_checkBackup);
    // The app may have been launched *by* a ringing alarm (full-screen intent).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkRinging();
      _checkFocus();
      _checkBlocked();
      _checkReview();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ringSub?.cancel();
    ReminderService.instance.openReviewRequest.removeListener(_checkReview);
    BackupService.instance.removeListener(_checkBackup);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || state == AppLifecycleState.paused) {
      unawaited(BackupService.instance.catchUp());
    }
    if (state != AppLifecycleState.resumed) return;
    unawaited(applyDueChanges(context.read<AppState>()));
    _checkRinging();
    _checkFocus();
    _checkBlocked();
    // Repeating alarms are re-armed from Dart, so top up whenever we come back.
    final app = context.read<AppState>();
    unawaited(AlarmScheduler.instance.sync(app.alarms, app.settings));
    unawaited(WearService.instance.syncPlan(app.alarms, dryRun: app.settings.smartWakeDryRun));
    unawaited(ReminderService.instance.syncEvening(app));
    unawaited(ReminderService.instance.syncNight(app));
    // After a break they repeat daily again.
    app.onHabitsChanged?.call();
    unawaited(PermissionStatusService.instance.refresh());
    SocialService.instance.scheduleStatusPush(app);
    HomeWidget.sync(app);
  }

  /// Ticks a focus block that ended while away; shows the running one if any.
  void _checkFocus() {
    final app = context.read<AppState>();
    app.reconcileAttempt(DateTime.now());
    final a = app.activeAttempt;
    final nav = navigatorKey.currentState;
    if (a == null || a.kind != HabitKind.focus || FocusScreen.showing || nav == null) {
      return;
    }
    final habit = app.habits.where((h) => h.id == a.habitId).firstOrNull;
    if (habit == null) return;
    nav.push(MaterialPageRoute<void>(builder: (_) => FocusScreen(habit: habit)));
  }

  /// Shows what Android just blocked. A ringing alarm or a running focus
  /// block wins; while ringing the event is left unread for later.
  Future<void> _checkBlocked() async {
    if (_showing != null) return;
    final e = await HabitRunner.instance.takeBlocked();
    if (e == null || !mounted || _showing != null) return;
    final nav = navigatorKey.currentState;
    final focus = context.read<AppState>().activeAttempt?.kind == HabitKind.focus;
    if (nav == null || focus) return;
    closeLimitScreens(nav);
    nav.push(limitRoute<void>((_) => switch (e.kind) {
          'why' => WhyScreen(limitId: e.limitId, package: e.package),
          'checkin' => CheckInScreen(limitId: e.limitId, package: e.package),
          'scroll' => CheckInScreen(package: e.package),
          'shield' => const ShieldBlockScreen(),
          'browser' => ShieldBlockScreen(browser: e.package),
          'guard' => const GuardScreen(),
          'dont' => DontScreen(habitId: e.limitId, package: e.package),
          _ => BlockedScreen(
              limitId: e.limitId, package: e.package, site: e.site),
        }));
  }

  /// Opens the review a notification asked for. While an alarm's screen is up
  /// the request waits; an alarm that starts later simply covers the review.
  void _checkReview() {
    final request = ReminderService.instance.openReviewRequest;
    final nav = navigatorKey.currentState;
    if (!request.value || _showing != null || nav == null) return;
    request.value = false;
    if (ReviewScreen.showing) return;
    nav.push(MaterialPageRoute<void>(builder: (_) => const ReviewScreen()));
  }

  bool _askingBackup = false;

  /// Asks what the backup needs to know; an alarm's screen goes first.
  Future<void> _checkBackup() async {
    final q = BackupService.instance.question;
    final context = navigatorKey.currentContext;
    if (q == null || _askingBackup || _showing != null || context == null) return;
    _askingBackup = true;
    await askBackupQuestion(context, BackupService.instance, q);
    _askingBackup = false;
    unawaited(_checkBackup());
  }

  Future<void> _checkRinging() async {
    final ids = await AlarmScheduler.instance.queryRinging();
    _onRinging(ids);
    if (_showing != null || !await TestAlarm.instance.checkMissed(ids)) return;
    if (TestAlarmScreen.showing) return;
    navigatorKey.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => const TestAlarmScreen()));
  }

  void _onRinging(Set<int> ids) {
    if (ids.isEmpty || _showing != null) return;
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final id = ids.where((id) => id != testAlarmId).firstOrNull ?? testAlarmId;
    _showing = id;
    // Removed, not popped: Earn must let go of the camera now.
    EarnScreen.alarmTakingOver = true;
    closeLimitScreens(nav);
    nav
        .push(MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => RingScreen(alarmId: id),
        ))
        .whenComplete(() {
      _showing = null;
      // Another alarm may have started while this one was on screen.
      _checkRinging().then((_) {
        _checkBlocked();
        _checkReview();
        _checkBackup();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    // Dark only: the app is used in a dark bedroom at dawn (see DESIGN.md).
    final theme = buildAppTheme();
    return MaterialApp(
      title: 'PushBack',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      home: Builder(
          builder: (context) => context.select<AppState, bool>((s) => s.welcoming)
              ? const WelcomeScreen()
              : const HomeShell()),
    );
  }
}
