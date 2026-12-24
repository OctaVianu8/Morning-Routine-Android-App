import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/components.dart';
import '../design/habit_icons.dart';
import '../models/alarm_config.dart';
import '../models/habit.dart';
import '../services/app_state.dart';
import '../services/backup_service.dart';
import '../services/habit_runner.dart';
import '../services/permission_status.dart';
import '../services/saved_file.dart';
import '../services/social/social_service.dart';
import '../services/time_format.dart';
import '../widgets/limit_sheets.dart';
import 'alarm_edit_screen.dart' show DayToggle, StopWithPicker, dayNames, stopWithText;
import 'blocked_screen.dart' show limitRoute;
import 'earn_screen.dart';
import 'friends_screen.dart' show signInAndReport;
import 'settings/backup_screen.dart' show loadSavedFile;
import 'settings/features_screen.dart';
import 'settings/test_alarm_screen.dart';
import 'blocker_consent_screen.dart';
import 'settings/privacy_screen.dart';

enum _Step { hello, goals, wake, habits, phone, permissions, account }

enum _Goal {
  wake(Icons.alarm_sharp, 'Getting up',
      'An alarm that only stops after your pushups'),
  habits(Icons.checklist_sharp, 'Building habits',
      'A short daily list and a streak to protect'),
  phone(Icons.hourglass_bottom_sharp, 'Less phone time',
      'Daily limits for apps and websites');

  const _Goal(this.icon, this.title, this.text);
  final IconData icon;
  final String title;
  final String text;
}

/// Signs in and waits until the backup question is answered. True when that
/// brought the user's data back.
Future<bool> _signInAndRestore(BuildContext context) async {
  final app = context.read<AppState>();
  final had = app.hasOwnData;
  if (!await signInAndReport(context)) return false;
  // The profile arrives a moment after the sign-in itself.
  final profile = SocialService.instance.profile;
  final arrived = Completer<void>();
  void check() {
    if (profile.value != null && !arrived.isCompleted) arrived.complete();
  }

  profile.addListener(check);
  check();
  await arrived.future
      .timeout(const Duration(seconds: 20), onTimeout: () {});
  profile.removeListener(check);
  await BackupService.instance.settled();
  return !had && app.hasOwnData;
}

/// The first screens of a new install, and from Settings a replay. Each step
/// saves only what the user confirms in it, so a replay changes nothing.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen(
      {super.key,
      this.signIn = _signInAndRestore,
      this.file = const SavedFile()});

  /// True when a backup was restored; tests replace it.
  final Future<bool> Function(BuildContext) signIn;
  final SavedFile file;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  _Step _step = _Step.hello;
  final _goals = <_Goal>{};
  bool _restored = false;
  bool _busy = false;

  // The alarm being set up. Its id stays, so coming back changes the same one.
  late final int _alarmId = context.read<AppState>().newAlarmId();
  TimeOfDay _time = const TimeOfDay(hour: 7, minute: 0);
  final _days = {1, 2, 3, 4, 5};
  bool _math = false;
  // A new install starts at half of 20; a replay at what is set now.
  late int _inARow = context.read<AppState>().welcoming
      ? 20
      : context.read<AppState>().settings.pushupTarget * 2;
  late int _pushups = context.read<AppState>().welcoming
      ? suggestedPushups(_inARow)
      : context.read<AppState>().settings.pushupTarget;
  late final Set<String> _habits = {
    for (final h in context.read<AppState>().enabledHabits) h.id,
  };

  List<_Step> get _steps => [
        _Step.hello,
        if (!_restored) ...[
          _Step.goals,
          if (_goals.contains(_Goal.wake)) _Step.wake,
          if (_goals.contains(_Goal.habits)) _Step.habits,
          if (_goals.contains(_Goal.phone)) _Step.phone,
        ],
        if (_restored || _goals.isNotEmpty) _Step.permissions,
        _Step.account,
      ];

  void _move(int by) => setState(
      () => _step = _steps[(_steps.indexOf(_step) + by).clamp(0, _steps.length - 1)]);
  void _next() => _move(1);

  void _finish({bool explore = false}) {
    final app = context.read<AppState>();
    final nav = Navigator.of(context);
    if (!app.welcoming) return nav.pop(); // a replay, back to the feature list
    app.finishWelcome();
    if (explore) {
      nav.push(MaterialPageRoute<void>(builder: (_) => const FeaturesScreen()));
    }
  }

  Future<void> _signIn() async {
    setState(() => _busy = true);
    final restored = await widget.signIn(context);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (restored) _restored = true;
    });
    if (_step == _Step.hello &&
        (restored || SocialService.instance.profile.value != null)) {
      _next();
    }
  }

  Future<void> _loadFile() async {
    if (!await loadSavedFile(context, widget.file) || !mounted) return;
    setState(() => _restored = true);
    _next();
  }

  void _saveAlarm() {
    final app = context.read<AppState>();
    // The first answer is also the default for alarms added later.
    if (app.welcoming && !_math) {
      app.updateSettings(app.settings.copyWith(pushupTarget: _pushups));
    }
    app.upsertAlarm(AlarmConfig(
      id: _alarmId,
      hour: _time.hour,
      minute: _time.minute,
      weekdays: {..._days},
      enabled: true,
      label: '',
      pushupsOverride: _pushups == app.settings.pushupTarget ? null : _pushups,
      math: _math,
    ));
    _next();
  }

  void _saveHabits() {
    context.read<AppState>().setEnabledHabits(_habits);
    _next();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final steps = _steps;
    final at = steps.indexOf(_step);
    final first = at == 0;
    // Very large text on a small phone: fixed buttons would leave no room.
    final tight = MediaQuery.sizeOf(context).height /
            MediaQuery.textScalerOf(context).scale(1) <
        400;
    final buttons = Padding(
      padding: const EdgeInsets.all(Space.gutter),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _buttons(app),
      ),
    );
    return PopScope(
      canPop: first,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _move(-1);
      },
      child: Scaffold(
        // Here, so "Undo" shows above the buttons and not over them.
        bottomNavigationBar: tight ? null : SafeArea(child: buttons),
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.s4),
              child: Row(children: [
                if (first)
                  const SizedBox(width: Space.s48, height: Space.s48)
                else
                  IconButton(
                      tooltip: 'Back',
                      onPressed: () => _move(-1),
                      icon: const Icon(Icons.arrow_back_sharp)),
                Expanded(
                  child: Semantics(
                    label: 'Step ${at + 1} of ${steps.length}',
                    child: Row(children: [
                      for (var i = 0; i < steps.length; i++)
                        Expanded(
                          child: Container(
                            height: Space.s4,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            color: i <= at ? Palette.on : Palette.raised,
                          ),
                        ),
                    ]),
                  ),
                ),
                if (_step == _Step.account)
                  const SizedBox(width: Space.s48)
                else
                  TextButton(
                      onPressed: _busy ? null : (first ? _finish : _next),
                      child: const Text('Skip')),
              ]),
            ),
            Expanded(
              child: ListView(
                key: ValueKey(_step),
                padding: const EdgeInsets.symmetric(vertical: Space.s24),
                children: [...switch (_step) {
                  _Step.hello => _hello(),
                  _Step.goals => _goalList(),
                  _Step.wake => _wake(context),
                  _Step.habits => _habitList(app),
                  _Step.phone => _phone(context, app),
                  _Step.permissions => [
                      ..._head('Let it do its job',
                          'Android asks you about each of these. You can say no and change it later.'),
                      const _Permissions(),
                    ],
                  _Step.account => _account(context, app),
                }, if (tight) buttons],
              ),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _buttons(AppState app) {
    final signedOut = SocialService.instance.profile.value == null;
    return switch (_step) {
      _Step.hello => [
          FilledButton(
              onPressed: _busy ? null : _next, child: const Text('Get started')),
          if (signedOut) ...[
            const SizedBox(height: Space.s8),
            TextButton(
                onPressed: _busy ? null : _signIn,
                child: Text(
                    _busy ? 'Signing in…' : 'I already have an account',
                    textAlign: TextAlign.center)),
          ],
          TextButton(
              onPressed: _busy ? null : _loadFile,
              child:
                  const Text('Load a saved file', textAlign: TextAlign.center)),
        ],
      _Step.goals => [
          FilledButton(
              onPressed: _goals.isEmpty ? null : _next,
              child: const Text('Continue')),
        ],
      _Step.wake => [
          FilledButton(onPressed: _saveAlarm, child: const Text('Set alarm')),
        ],
      _Step.habits => [
          FilledButton(
              onPressed: _saveHabits, child: const Text('Use these habits')),
        ],
      _Step.phone => [
          if (app.limits.isEmpty)
            FilledButton(
                onPressed: () => addLimitSheet(context),
                child: const Text('Choose apps'))
          else ...[
            FilledButton(onPressed: _next, child: const Text('Continue')),
            const SizedBox(height: Space.s8),
            TextButton(
                onPressed: () => addLimitSheet(context),
                child: const Text('Add another limit')),
          ],
        ],
      _Step.permissions => [
          FilledButton(onPressed: _next, child: const Text('Continue')),
        ],
      _Step.account => [
          if (signedOut) ...[
            FilledButton(
                onPressed: _busy ? null : _signIn,
                child: Text(_busy ? 'Signing in…' : 'Sign in with Google')),
            const SizedBox(height: Space.s8),
            TextButton(
                onPressed: _busy ? null : _finish,
                child: const Text('Continue without an account',
                    textAlign: TextAlign.center)),
          ] else
            FilledButton(onPressed: _finish, child: const Text('Done')),
        ],
    };
  }

  List<Widget> _head(String title, String text) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              Space.gutter, 0, Space.gutter, Space.s16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text(title, style: TypeScale.title)),
            const SizedBox(height: Space.s8),
            Text(text,
                style: const TextStyle(
                    fontSize: 16, color: Palette.textSecondary)),
          ]),
        ),
      ];

  List<Widget> _hello() => [
        const Padding(
          padding: EdgeInsets.fromLTRB(
              Space.gutter, 0, Space.gutter, Space.s32),
          child: _RepDemo(),
        ),
        ..._head('Your alarm stops after your pushups',
            'PushBack gets you out of bed, keeps your habits going and keeps your phone from eating your day.'),
      ];

  List<Widget> _goalList() => [
        ..._head('What do you want help with?',
            'Pick any or all. You can add the rest later.'),
        RowGroup(children: [
          for (final g in _Goal.values)
            CheckboxListTile(
              secondary: Icon(g.icon),
              title: Text(g.title),
              subtitle: Text(g.text),
              value: _goals.contains(g),
              onChanged: (v) =>
                  setState(() => v == true ? _goals.add(g) : _goals.remove(g)),
            ),
        ]),
      ];

  List<Widget> _wake(BuildContext context) => [
        ..._head('When do you get up?',
            'Your alarm rings until you do your part.'),
        Center(
          child: Pressable(
            semanticLabel: 'Alarm time, ${_time.format(context)}',
            onTap: () async {
              final t =
                  await showTimePicker(context: context, initialTime: _time);
              if (t != null && mounted) setState(() => _time = t);
            },
            child: Padding(
              padding: const EdgeInsets.all(Space.s16),
              child: FittedBox(
                child: Text(_time.format(context), style: TypeScale.scoreboard),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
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
        if (_days.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(
                Space.gutter, Space.s8, Space.gutter, 0),
            child: Text('Rings once',
                style: TextStyle(color: Palette.textSecondary)),
          ),
        const SectionHeader('Stop it with'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            StopWithPicker(
                math: _math, onChanged: (v) => setState(() => _math = v)),
            const SizedBox(height: Space.s8),
            Text(stopWithText(math: _math),
                style: const TextStyle(color: Palette.textSecondary)),
          ]),
        ),
        if (!_math) ...[
          StepperRow(
            title: 'How many can you do in a row?',
            value: _inARow,
            min: 1,
            max: 200,
            onChanged: (v) => setState(() {
              _inARow = v;
              _pushups = suggestedPushups(v);
            }),
          ),
          StepperRow(
            title: 'Pushups to stop it',
            subtitle: 'About half is a good start',
            value: _pushups,
            min: 1,
            max: 100,
            onChanged: (v) => setState(() => _pushups = v),
          ),
          ActionRow(
            icon: Icons.videocam_sharp,
            title: 'Try 3 pushups',
            subtitle: 'See how the camera counts. Nothing is recorded.',
            // A limit route, so a ringing alarm can take the camera from it.
            onTap: () => Navigator.of(context).push(limitRoute<bool>((_) =>
                const EarnScreen(
                    pushups: 3, doneText: "That's how your alarm stops"))),
          ),
        ],
      ];

  List<Widget> _habitList(AppState app) => [
        ..._head('Which habits do you want?',
            'Start small: two or three you will really do. You can add your own later.'),
        RowGroup(children: [
          for (final h in app.habits)
            CheckboxListTile(
              secondary: Icon(habitIcons[h.icon] ?? Icons.check_sharp),
              title: Text(h.title),
              subtitle: h.id == Habit.pushupsId
                  ? (_math ? null : const Text('Ticked by your alarm'))
                  : h.isDont
                      ? const Text('Starts when you turn your alarm off')
                      : null,
              value: _habits.contains(h.id),
              onChanged: (v) => setState(() =>
                  v == true ? _habits.add(h.id) : _habits.remove(h.id)),
            ),
        ]),
      ];

  List<Widget> _phone(BuildContext context, AppState app) => [
        ..._head('What takes too much of your time?',
            'Choose the apps, then how strict to be. Their websites are included.'),
        RowGroup(children: [
          for (final l in app.limits)
            ListTile(
              leading: const Icon(Icons.check_sharp, color: Palette.positive),
              title: Text(l.name),
              subtitle: Text(rulesText(context,
                  minutes: l.minutes,
                  opens: l.opens,
                  hours: l.hours,
                  asksWhy: l.asksWhy)),
            ),
        ]),
      ];

  List<Widget> _account(BuildContext context, AppState app) {
    final profile = SocialService.instance.profile.value;
    final next = [
      for (final a in app.alarms)
        if (a.enabled) formatMinutesOfDay(context, a.hour * 60 + a.minute),
    ];
    final habits = app.enabledHabits.length;
    final limits = app.limits.length;
    Widget ready(String text) => ListTile(
        leading: const Icon(Icons.check_sharp, color: Palette.positive),
        title: Text(text));
    return [
      ...profile == null
          ? _head('Keep it safe',
              'With an account, a new phone or a reinstall brings everything back, and friends can see your streak. It\'s optional.')
          : _head("You're all set", 'Signed in as ${profile.displayName}.'),
      RowGroup(children: [
        if (next.isNotEmpty)
          ready('${next.length == 1 ? 'Alarm' : 'Alarms'}: ${next.join(', ')}'),
        if (habits > 0) ready('$habits ${habits == 1 ? 'habit' : 'habits'}'),
        if (limits > 0) ready('$limits ${limits == 1 ? 'limit' : 'limits'}'),
      ]),
      const SizedBox(height: Space.s16),
      if (next.isNotEmpty)
        NavRow(
          icon: Icons.alarm_on_sharp,
          title: 'Test my alarm',
          subtitle: 'Rings for real in one minute, so tomorrow is no surprise',
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const TestAlarmScreen())),
        ),
      NavRow(
        icon: Icons.explore_sharp,
        title: "There's more to explore",
        subtitle: 'Friends, notes, a website blocker and more',
        onTap: () => _finish(explore: true),
      ),
      if (profile == null)
        NavRow(
          icon: Icons.privacy_tip_sharp,
          title: 'Privacy policy',
          subtitle: 'What an account saves, and how to delete it',
          onTap: () => openPrivacyPolicy(context),
        ),
    ];
  }
}

/// The rep counter of the ring screen, counting to ten once.
class _RepDemo extends StatelessWidget {
  const _RepDemo();

  static const _reps = 10;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: still ? _reps.toDouble() : 0, end: _reps.toDouble()),
        duration: still ? Duration.zero : Motion.reveal * _reps,
        builder: (context, v, _) {
          final done = v >= _reps;
          return Plate(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${v.floor()}',
                      style: TypeScale.scoreboard.copyWith(
                          fontSize: 144,
                          color: v < 1 ? Palette.text : Palette.accent)),
                ),
                const SizedBox(height: Space.s16),
                LinearProgressIndicator(
                    value: v.floor() / _reps,
                    minHeight: Space.s8,
                    backgroundColor: Palette.raised,
                    color: Palette.accent),
                const SizedBox(height: Space.s12),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(done ? Icons.check_sharp : Icons.alarm_sharp,
                      color: done ? Palette.positive : Palette.textSecondary),
                  const SizedBox(width: Space.s8),
                  Flexible(
                    child: Text(done ? 'Alarm off' : 'Ringing',
                        style: TypeScale.section),
                  ),
                ]),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The permissions that what is set up needs, each with its reason.
class _Permissions extends StatefulWidget {
  const _Permissions();

  @override
  State<_Permissions> createState() => _PermissionsState();
}

class _PermissionsState extends State<_Permissions>
    with WidgetsBindingObserver {
  final _asked = <String>{};
  bool _blocker = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    await PermissionStatusService.instance.refresh();
    final on = await HabitRunner.instance.blockerEnabled();
    if (mounted) setState(() => _blocker = on);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final alarm = app.alarms.any((a) => a.enabled);
    final pushups = app.alarms.any((a) => a.enabled && !a.math);
    final blocks = app.limits.isNotEmpty ||
        app.enabledHabits
            .any((h) => h.isDont || h.kind == HabitKind.focus);
    final items = PermissionStatusService.instance.report.value?.items ?? const [];
    bool has(PermissionKind k) =>
        items.any((i) => i.kind == k && i.granted == true);

    Widget row(IconData icon, String title, String why, String without,
        bool granted, Future<void> Function() ask) {
      final refused = !granted && _asked.contains(title);
      return ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(why),
          if (refused)
            Text('Not allowed yet: $without',
                style: const TextStyle(color: Palette.caution)),
          const SizedBox(height: Space.s8),
          if (granted)
            const Tag('Allowed', good: true)
          else
            OutlinedButton(
              onPressed: () async {
                await ask();
                _asked.add(title);
                await _refresh();
              },
              child: Text('Allow', semanticsLabel: 'Allow $title'),
            ),
        ]),
      );
    }

    return RowGroup(children: [
      row(
          Icons.notifications_sharp,
          'Notifications',
          alarm
              ? 'For your alarm and your reminders.'
              : 'For your reminders.',
          alarm ? 'your alarm may not show up.' : 'you get no reminders.',
          has(PermissionKind.notifications),
          () => PermissionStatusService.instance.ask(PermissionKind.notifications)),
      if (alarm) ...[
        row(
            Icons.screen_lock_portrait_sharp,
            'Open over the lock screen',
            'Shows the alarm at once, without unlocking your phone.',
            'you hear the alarm, but have to unlock the phone to stop it.',
            has(PermissionKind.fullScreen),
            () => PermissionStatusService.instance.ask(PermissionKind.fullScreen)),
        if (pushups) row(
            Icons.videocam_sharp,
            'Camera',
            'Counts your pushups. Nothing is recorded.',
            'only math problems stop your alarm.',
            has(PermissionKind.camera),
            () => PermissionStatusService.instance.ask(PermissionKind.camera)),
        row(
            Icons.battery_alert_sharp,
            'Run in the background',
            'Keeps battery saving from stopping your alarm.',
            'your alarm may ring late.',
            has(PermissionKind.battery),
            () => PermissionStatusService.instance.ask(PermissionKind.battery)),
      ],
      if (blocks)
        row(
            Icons.accessibility_new_sharp,
            'Accessibility',
            'Lets PushBack see which app or website is open, to count the time and block it. This stays on your phone.',
            'nothing is counted or blocked.',
            _blocker,
            () => turnOnBlocker(context)),
    ]);
  }
}
