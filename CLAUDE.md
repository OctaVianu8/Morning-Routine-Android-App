# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## PushBack (formerly MorningGlory) — overview

A morning-routine app whose alarm only stops after camera-counted pushups.
Flutter app for Android, plus an iOS build (first built 2026-12-28, see "iOS build"
below; most Android-only features are missing there), plus a native Wear OS companion app in `wear/` for smart wake-up. `README.md` lists
the features for humans; this file is the working knowledge for a new session.

## Working with the owner

- The owner is a CS student (OOP, data structures, algorithms, OS, numerical
  methods); explain at that level, in English.
- Ask before deciding product behaviour (wording, tone, what a feature does,
  defaults). Earlier choices are recorded below — don't re-ask those.
- The owner likes work to be split among cheaper sub-agents (Sonnet) with strict
  file ownership, while the main session reviews, builds and integrates.
- Deliver a built APK after each feature round, and say whether the watch APK
  changed too (the watch only needs reinstalling when `wear/` changed).
- Merge to `main` only when the owner says so.

## Toolchain and commands

Flutter 3.50 / Dart 3.14, Android SDK platform 37 (compileSdk 37 is required by
flutter_local_notifications), JDK 17+.

```bash
flutter analyze
```

```bash
flutter test
```

```bash
flutter build apk --release --target-platform android-arm64
```

Single test file / single test by name:

```bash
flutter test test/wear_test.dart --plain-name "keeps a freshly pulled-forward alarm"
```

Phone APK lands in `build/app/outputs/flutter-apk/app-release.apk`.

iOS build (macOS with Xcode, CocoaPods from Homebrew; minimum iOS 15.5 for ML Kit).
Plugins come through Swift Package Manager, except `flutter_tts`, which still needs CocoaPods:

```bash
flutter build ios --release
```

```bash
xcrun devicectl device install app --device <UDID> build/ios/iphoneos/Runner.app
```

- Signing is per person: `ios/Flutter/Local.xcconfig` (git-ignored, copy
  `Local.xcconfig.example`) sets `DEVELOPMENT_TEAM` and may override
  `APP_BUNDLE_ID` (default `com.octavianu.pushback`, like Android). With a free
  Apple ID, use a bundle ID of your own; the install then expires after 7 days.
- All Firebase plugins must want the same `firebase-ios-sdk` version, or SwiftPM
  refuses to resolve; upgrade them together (`flutter pub upgrade
  --unlock-transitive firebase_core firebase_auth ...`). Android doesn't notice.
- When the build fails, `flutter build ios` may only show "select a Development
  Team". Run `xcodebuild` in `ios/` to see the real error (often a Dart one).
- Without `ios/Runner/GoogleService-Info.plist` (git-ignored, like
  `google-services.json`) Firebase stays off and the app works without an account.
- Not on iOS: app blocker, limits, Shield, Guard, widget, watch (all Kotlin).
  Alarms ring reliably only while the app isn't swiped away.

Watch app (standalone Gradle project, AGP 9.3.1, Kotlin 2.4.20, Gradle 9.5.0;
install steps in `wear/README.md`):

```bash
cd wear && ./gradlew :app:testDebugUnitTest :app:assembleRelease
```

Single watch test class:

```bash
cd wear && ./gradlew :app:testDebugUnitTest --tests '*LightSleepDetectorTest'
```

Firebase backend (`firebase/`, project `morningglory-e997e`; needs
`npm install` in `firebase/functions` and `firebase/tests` once). Tests run on
an offline emulator; deploys go to the real project, so show the owner first:

```bash
firebase emulators:exec --project demo-morningglory --only auth,firestore,functions "npm --prefix firebase/tests test"
```

```bash
firebase deploy --project morningglory-e997e --only firestore:rules,firestore:indexes,functions
```

- `android/app/google-services.json` is local only (the repo is public); a
  fresh clone needs it downloaded from the Firebase console.
- Flutter and the Android SDK are not on PATH, and the owner's two computers
  differ, so check which paths exist:
  - `~/flutter` and `~/Android/Sdk`: `export PATH=$HOME/flutter/bin:$PATH`.
  - `~/flutter/flutter` and `~/android-sdk`:
    `export PATH=$HOME/flutter/flutter/bin:$PATH`. Flutter there is configured to
    use JDK 17 (`/usr/lib/jvm/java-17-openjdk-amd64`); the system Java 21 is a
    JRE without `javac`. For bare Gradle runs set `JAVA_HOME` to JDK 17.
- Always finish with `flutter analyze` clean and all tests green (411 phone,
  23 watch and 27 Firebase emulator tests at the time of writing).
- Release builds of the phone app need Java 21+ (lint calls `List.removeLast()`);
  GitHub's release job uses 25, like the first computer above.
- Maven Central sometimes answers HTTP 429 during Gradle builds: wait and retry,
  it is not a code error.
- Don't run two Gradle builds, or two `flutter test` runs, of the same project at once. Two test runs write the same
  `build/test_cache` file; a damaged one makes the compiler eat all memory (fix: move the newest `.dill` there away).

## Code conventions and gotchas

- **Material import:** `package:flutter/material.dart` is deprecated in this
  Flutter version. Import Material widgets from
  `package:material_ui/material_ui.dart`. `widgets.dart`, `services.dart` and
  `foundation.dart` are fine.
- **Plugin APIs move fast**: check the installed source in
  `~/.pub-cache/hosted/pub.dev/<pkg>-<version>/` before using an API.
- **Services never throw into the UI**: try/catch + `debugPrint`, and must
  tolerate `MissingPluginException` (widget tests run without plugins).
- **State:** `AppState` (`lib/services/app_state.dart`) is the single
  `ChangeNotifier` (via `provider`), persisted in shared_preferences. Its
  mutators fire `onAlarmsChanged` / `onHabitsChanged` /
  `onEveningInputsChanged`, wired in `main.dart` to re-schedule alarms, sync
  the watch plan, apply TTS settings and re-plan reminders. Screens never
  schedule directly.
- **Ring routing:** `main.dart` listens to `AlarmScheduler.ringingIds` (and
  checks on launch, since a full-screen intent may start the app) and pushes
  `RingScreen` → pushups or, after the delay, `MathChallengeScreen`.
- **Platform channels** (Dart ↔ `android/app/src/main/kotlin/`):
  `morning_glory/wear` (`WearBridge`), `morning_glory/calendar` and
  `morning_glory/tts_settings` (both in `MainActivity`), and
  `morning_glory/habits` (`HabitsChannel`: app blocker, screen pinning, step
  counter). `AppBlockerService` (Accessibility) bounces blocked apps back to
  the app while a focus block runs, reading native prefs `habit_blocker`, and
  runs the daily limits. Never press Home before opening the block screen: Home
  ends up covering it.
- **Limits:** Android owns the rules and counting (`LimitRules`, `UsageClock`,
  `LimitStore`), Dart only shows them; contract in
  `docs/superpowers/specs/2026-12-23-limits-and-websites-design.md`. Android unit
  tests (62): `cd android && ./gradlew :app:testDebugUnitTest`. `siteOf` (Kotlin)
  and `normalizeSite` (Dart) must match. The `usage` prefs file is excluded from
  backups; keep it that way.
- **Presets are data** (`AppState.limitPresets`, defaults in `limit.dart`): the owner
  wants to edit them in Settings later, so no screen may name a preset or its numbers.
- **Streaks** (`streaks.dart`, pure): always counted again from the saved days, never stored, except the best.
  Only `Habit.isDaily` habits count (`dailyHabits`); weekly goals are recorded in `weeklyGoals` the way
  `requiredHabits` is. Only today can be ticked (`setDone`); tests fill earlier days with `test/seed.dart`.
- **"Don't" habits** (`dontRuns`): `RingScreen` → `HabitRunner.startDonts` tells Android first, then records the end
  time (0 = broken; no entry = not counted). Android keeps its own copy until the time is up, so editing or
  deleting the habit opens nothing early. Event `kind: dont` carries the habit id as `limitId`; limits win over it.
- **Visits** (`UsageClock.Visit`): one stay in a limit's targets, over after 30 s away;
  carries the "why" answer, the open count and the 5-minute check-in.
- **Scroll events need `flagIncludeNotImportantViews`** (`app_blocker.xml`): without it Android
  silently drops the ones YouTube Shorts sends.
- **Blocked event `kind: scroll`** belongs to no limit (`limitId` is empty).
- **Status colours** (`Palette`, rules in DESIGN.md): green done/fine, yellow running low, red
  blocked/failed/delete, blue waiting; orange only for the next thing to do. Always with a word or icon.
- **Limits tab** stays short and is about restrictions, not statistics (the owner removed its Day / 7 days switch;
  the chart is in the weekly review): usage lists live on their own Websites and Apps screens (`UsageScreen`),
  limits are sorted blocked first, then least time left (`byUrgency`).
  A card also says when another limit blocks its targets (`blockedByOthers`). The editor offers the websites of
  the apps in a limit (`missingSites`, pairs in `app_pairs.dart`).
- **Shield** (`Shield.kt`, `ShieldRules`): Android stores and applies the rules (native `shield` prefs,
  excluded from backups), Dart decides what counts as easier and when it applies (`Shield.change`). Only the
  time of an attempt is saved, never an address, and a blocked site never reaches the history. The list is
  downloaded weekly into `noBackupFilesDir`; no site list belongs in this repo.
- **Guard** (`GuardPages`): while a limit or Shield is Locked, covers PushBack's App info, accessibility
  switch, uninstall window and Samsung's "Battery usage for app" (Device care, `com.samsung.android.lool`). It matches view ids read from One UI and must let anything else through,
  updates included.
  It starts only after camera, notifications and battery were all allowed once (`checkSetup`, 2026-12-24), then for good.
  Only tested on Samsung (`GuardPages.tested`); Shield's window says so on other phones.
- **Waits** end through `applyDueChanges`, only while the phone sets its own time.
- **App icons** come from `AppIcon`; websites get a globe, because fetching a logo reveals the visit.
- **Widget** (`TodayWidget.kt`): Dart writes a plan for 20 days (`widgetPlan`), Android picks the current moment and draws it, so midnight
  needs no app. `TodayWidgetClear` is the same without the card. No habit names in it. New things on it go into the plan; Android has no rules of its own.
- **Accessibility settings** open only through `turnOnBlocker` (consent screen; Google Play requires it). A test finds callers that go around it.
- **Crash reports** (`CrashReports`, `App.kt`): off by default, the switch lives in Crashlytics itself and so is in no backup. Only an error's type
  and place are sent, never its message, because that can quote a habit or a site. Never add logs, keys or a user id to them.
- **Privacy policy:** `site/privacy.html`, put online by `pages.yml` on a push to `main`. Whatever newly leaves the phone must be added there first.
- **Weights** are saved in kg, always. `GymLog.pounds` only changes how they are shown and typed (`inUnit`, `toKg`).
- **Notes** live in the native `notes` prefs file (not Flutter's), because only that can
  be kept out of Google backup.
- **SnackBars with an action** never close by themselves in this Flutter version: always
  pass `persist: false`.
- Browser address-bar ids are in `BrowserAddress.kt`; only Chrome's is verified.
  `WearListenerService` receives the watch's wake message natively, even when
  the Flutter app isn't running.
- **Pure logic is unit-tested**: pushup counter, briefing text
  (`composeBriefing`), evening reminder planner, watch plan selection,
  light-sleep detector. Keep new decision logic pure and testable.
- **Backup** (`BackupService`, `backups/{uid}`): a backup is only replaced by the phone that last saved or
  restored it (`rev`); anything else becomes a `question`. A new saved value belongs in `AppState._backupKeys`.
  Never add Shield keywords, morning notes or usage. Firm and Locked limits on the phone survive a restore.
- **Saved file** (`SavedFile`, Settings → Backup): everything, also what the account backup leaves out, encrypted by Android
  (`SealedFile.kt`; never change its format, a test opens the first one). Loading adds notes, usage and Shield rules to what is
  there and must never make anything easier (`mergeShield`, `Day.raiseTo`). A new saved value goes here too.
- **Welcome** (`WelcomeScreen`, `AppState.welcoming`): the flag is set on the first start of a new install and is not in
  the backup. While it is true `syncAlarms` asks for no permissions. Tests that pump `MorningGloryApp` call
  `finishWelcome()` first. A new feature needs a row in `FeaturesScreen`.
- **Gym** (`GymLog` in `gym_log.dart`, pure; `models/gym.dart`): the habit is `Habit.gymId`, ticked by the first entry of a day.
  Change it only through `AppState.changeGym` / `logExercise`. Exercise ids and `MusclePart` names are saved: never rename one.
- **Test alarm** (`TestAlarm`, id `testAlarmId`): rings through the real path but is not in `AppState.alarms`, so nothing about
  habits, streaks, notes or the watch may learn of it. A test refuses to start within 10 minutes of a real
  alarm and ends itself after 5, so it never delays one.
- **Name (2026-12-24):** MorningGlory became PushBack with 2.1, with a new ID and key. Code names (Dart package, Kotlin namespace,
  channels, Wear paths, `MorningGloryApp`) keep the old name on purpose; anything a person reads says PushBack.
- **Signing:** both apps are signed with a private key that is NOT in the repo: `~/keys/pushback/`, named by `android/key.properties`
  (git-ignored). The owner's copy is in their password manager. Without the key there is no installable release build. Never print the
  password, commit the key or make a new one: updates only install with the same key. The Wear data layer only links apps with the
  same package name (`com.octavianu.pushback`) AND signature.
- **Old app:** `OldAppBanner` on Today shows while `com.octavianu.morning_glory` is installed, because both would ring.
- **Release builds** have code shrinking off on purpose (the alarm and ML Kit
  plugins use reflection).

### Alarm plugin (`alarm` 5.15.0) — read before touching alarms

- The plugin keeps TWO copies of each alarm: a native one (DataStore, used to
  ring) and a Dart one (legacy shared_preferences, key
  `flutter.__alarm_id__<id>`, ISO local `dateTime`). On `Alarm.init()` it
  reconciles from the Dart copy and calls `set()` for any future alarm, which
  STOPS a ringing alarm with the same id.
- Smart wake-up therefore rewrites the Dart copy before `Alarm.init()`
  (`AlarmScheduler.init`) and natively in `WearListenerService.updateDartCopy`.
  This was the bug that made early wake-ups stop after a second.
- `AlarmScheduler._sync` must never re-set a ringing alarm or an alarm the watch
  just pulled forward (`keepPulledForwardAlarm`). Today's regular ring is
  skipped only after the early alarm was actually dismissed
  (`nextOccurrenceAfterEarlyWake` + recorded dismissal). An alarm must never end
  up silent.
- An alarm that goes off while another rings waits for its turn (`allowSameSecondScheduling`; without it the plugin
  silently DROPS the second one). While one rings, `_sync` leaves every overdue alarm alone: it is waiting.
- Notification dismissal must not stop the alarm
  (`androidStopAlarmOnDismiss: false`).

### Other gotchas found the hard way

- **Calendar:** `device_calendar_plus` refuses its own permission calls unless
  WRITE_CALENDAR is declared. The app only reads, so `MainActivity` requests
  READ_CALENDAR itself over the `morning_glory/calendar` channel.
- **Notification ids:** habit reminders use ids ≥ 100000, evening reminders
  50000–50006, alarm checks 50010–50016, bedtime 50020–50027, interactive habits 60000–60099 (focus done = 60000, gym rest = 60001), friend
  nudges 60100–60999, limit warning 61000, weekly review 61010. Don't `cancelAll()`.
- **Notification icon:** use `ic_notification`, never the launcher icon: Android keeps
  only the outline, and the launcher icon's is a solid shape.
- **TTS:** `TtsService.apply` skips when settings are unchanged, so speech in
  progress (the briefing) isn't interrupted by unrelated syncs.
  `speak` returns when speech starts; `speakToEnd` waits for the end. Whether the briefing is on: `BriefingService.playing`.

## Phone ↔ watch protocol (Wearable Data Layer)

Paths are in `wear/.../Protocol.kt` and `WearBridge.kt`; keep both sides in sync.

- `/morningglory/plan` (DataItem, phone → watch): `alarmId`,
  `alarmTimeMillis`, `windowMinutes` (0 = cancel), `updatedAt`, `dryRun`.
- `/morningglory/ping` → `/morningglory/pong` (messages); the pong payload is
  JSON `{"versionCode","versionName"}`.
- `/morningglory/wake` (message, watch → phone): JSON `{alarmId, reason, at}`;
  `reason` is `movement` or `movement+hr`.
- `/morningglory/status` (DataItem, watch → phone):
  - state and session: `state`, `alarmId`, `alarmTimeMillis`,
    `windowMinutes`, `dryRun`, `trace`, `epochs`;
  - outcome: `wokeAt`, `reason`, `decisionAt`;
  - wake-signal delivery: `sendAttempts`, `sendOkAt`, `lastSendError`,
    `nodesSeen`, `sessionDryRun`;
  - device: `battery`, `hrAvailable`, `watchVersionCode`, `watchVersionName`.

**On every watch release:** bump `versionCode`/`versionName` in
`wear/app/build.gradle.kts` AND `kLatestWatchVersionCode` /
`kLatestWatchVersionName` in `lib/services/wear_service.dart`. Otherwise the
phone's "watch app outdated" notice is wrong. Current: 5 / 1.4.0.

Light-sleep rule (watch, `LightSleepDetector.kt`): 30-s epochs, movement in at
least 2 of the last 4 epochs inside the window. Heart rate only labels the
decision, because REM has raised heart rate and a still body. Dry run (default on)
records without waking. Settings → Smart watch shows recent nights and the last
wake signal's outcome.

## Decisions already made by the owner

- **Escape hatch:** math problems unlock after 60 s of ringing (configurable).
- **No camera while ringing:** math is offered at once, even when it is turned off
  in Settings, so the alarm can always be stopped.
- **Dark room (2026-12-24):** `LightCheck` measures the camera's picture; dark for 2 s while no pushup position is seen
  shows a hint asking for light, and at an alarm also says it once. The owner tried its thresholds on the phone: they work.
- **Skip and breaks (2026-12-24):** both are `AlarmConfig.quietUntil`; ask `nextOccurrence` for the next ring, never the hour and weekdays.
  A break (`DayBreak`, 14 days at most, 7 normal days between two) starts today, never in the past. A missed day changes nothing, a full
  one counts, "don't" habits don't start, a week with a break can't end a weekly streak. Limits and Shield stay on. One-time alarms
  still ring. `BreakBanner` on top of Today shows the days left and cancels it; opening the app never does. A repeating notification can't start later, so reminders after a break are planned one by one (`syncHabits`).
- **Pushups or math (2026-12-24):** `AlarmConfig.math`, per alarm; with it `RingScreen` never opens the camera and nothing asks for that
  permission. When no enabled alarm uses pushups any more, the editor offers to turn the Pushups habit off. The welcome suggests half of
  what someone can do in a row (`suggestedPushups`, 3 to 20) and makes it the default. Knee pushups count.
- **Leaving the phone-down timer:** hold to quit (2 s); the habit fails.
- **Language:** English only.
- **Briefing:** spoken after the alarm and from a Play button; energetic "drill
  coach" tone; full length (~40 s). Covers weather (Open-Meteo, city typed in
  Settings), calendar and habits + streak. No alarm/sleep facts.
- **Evening reminder:** 21:00 by default (configurable), only on days not
  everything is ticked; tapping opens the checklist (no "all done" button).
- **Alarm check (2026-12-24):** every night at 23:00 (configurable), a notification names the alarms of the next
  24 hours, or says none is set; tapping opens the Alarms tab.
- **Today's order (2026-12-24)** never changes: next alarm, briefing, checklist, streak. Practice pushups is in
  Settings → Alarm & dismissal.
- **Streak and habit changes:** each day is judged by the habits enabled on that
  day (`requiredHabits` in `AppState`), so a new habit counts only from the day it
  is added.
- **1.7 (2026-12-24):** two streaks. Orange: every daily habit done; 5 full days in a row earn a freeze (3 at most),
  a missed day uses one by itself, the streak then stays but doesn't grow. Violet: "don't" habits, started by
  turning off the first alarm of the day; opening a listed app or site shows "HEY!", and "Open anyway" (hold 2 s)
  breaks only this streak, which no freeze saves; days without an alarm are skipped. Weekly habits (1 to 6 times,
  Monday to Sunday) count their own weeks. "Fix yesterday" is gone on purpose. Violet stays on the phone.
- **Smart wake window:** configurable per alarm (0–60 min). The watch monitors
  from 1 h before the alarm.
- **Interactive habits (2026-12-01, spec in
  `docs/superpowers/specs/2026-12-01-interactive-habits-design.md`):** habits
  have a kind (checkbox, focus block, phone-down timer, step walk, plain timer, "don't") and a part
  of day (Today groups by it). They start only when the user presses Start and
  can't be ticked by hand on Today. Focus block blocks
  chosen apps; giving up early costs the math problems. Phone-down timer pins
  the screen; unpinning early fails it (screen-off doesn't). Steps come from
  the phone's step counter. One attempt runs at a time. Kind/target never go to
  friends. Camera reps/holds and auto-start schedules are not built yet.
- **Limits (2026-12-23):** one budget per group of apps and sites; 20 pushups = 5
  more minutes, twice a day per limit, that day only, camera only (no math). Not
  during blocked hours, "always blocked" or a focus block. History keeps site
  names and times only.
- **1.3 (2026-12-23, spec `docs/superpowers/specs/2026-12-23-presets-why-review-design.md`):**
  setup must stay at two taps. Presets Light 60, Balanced 30 + why (suggested), Strict
  15 + 5 opens + 22:00-07:00 + why, Block. Notes are text only and of two kinds: morning
  notes (Alarms tab; given once, newest first, read before the briefing and on screen until
  "Got it"; the last 30 heard are kept) and block notes (Limits tab; rotate, never used up). Next: see 1.8.
- **1.4 is only the doomscrolling check** (2026-12-23; the owner turned down a separate
  Reels/Shorts limit as too much). `ScrollWatch`: 5 min of scroll events with no pause over
  2 min and no keyboard, in its list of apps; asks again every 3 min. On by default, one switch.
- **1.5 strictness (2026-12-23, spec `docs/superpowers/specs/2026-12-23-strictness-design.md`):** per limit Flexible / Firm / Locked. Easier changes wait
  until midnight (Firm), or cost 50 pushups and then work at once, or wait 3 days (Locked, which also
  has no extra minutes). Stricter changes work at once. Every change to an existing limit goes
  through `requestLimitChange` → `AppState.changeLimit`; `upsertLimit`/`deleteLimit` skip the
  check and are only for new limits and Undo. Waiting changes apply when the app is next opened.

- **1.6 Shield, guard, icons (2026-12-24):** Shield is a ready-made website blocker, Locked from the start,
  plus the owner's own keywords. A blocked page closes the browser for 10 minutes or until 10 pushups; they never
  open the page. Browsers Shield can't read stay closed (one switch). Guard exits: 50 pushups open the pages for
  10 minutes, or wait 3 days. The owner left a timer lock without any way out for later.
- **1.8 (2026-12-24):** bedtime reminder (8 h, 30 min before, first alarm between 3:00 and noon; within 30 min
  of the alarm check they are one notification) and a backup to the account. Easy days after bad sleep and camera
  habits were turned down.
- **1.9 (2026-12-24):** a welcome for new installs only: goals, setup of what was picked (water and bed start ticked),
  permissions with reasons, sign-in last. Everything else is in Settings → What this app can do.
- **2.0 gym (2026-12-24):** a habit, not a part of the app: off by default, one row on Today, no tab, never the headline. One entry
  per exercise and day (best set: kg and reps), no sets to tick, no advice on what to lift. One exercise per part of a muscle, 7 at
  most (3 to 12, configurable). It learns: last logged is suggested, left undone twice is replaced, "Don't suggest again" is final;
  the order follows the user after 3 workouts. The rest timer only buzzes. Weights never go to friends.
- **Habit types (2026-12-24):** the editor shows four (`habitTypes`): Checkbox, Timer, Steps, "Block apps after alarm" (kind `dont`; the
  owner's name for it). Focus block and phone-down are Timer plus "Your phone is" (`timerPhone`); the saved kinds
  stay as they were. Built-in habits (`isBuiltIn`: pushups, gym) are on top, with a fixed type and no delete or drag.
- **Less scrolling (2026-12-24):** + for a new limit beside the day's total, Websites and Apps side by side, history settings on
  their own page (`HistorySettingsScreen`); Today's first part of the day carries the list's title ("Morning checklist") and the pencil;
  the streak card no longer repeats the checklist. Rows about different things get coloured tiles (`Topic`, DESIGN.md).
- **Test my alarm (2026-12-24):** full real ring in one minute, "Stop test" always there, result per step; a step not reached is
  "not tested", never failed. No watch test and no automatic tests. Own exercises can be renamed and deleted (with results).
- **Limit editor:** tapping a limit opens it directly; presets are only for a new limit (2026-12-24). One line per rule, "Off" when unused, and a sentence above Save that says what it does.
- **Friends & streaks (built and deployed 2026-12-01; contract in SOCIAL.md):** optional sign-in
  (the app must keep working fully offline without an account); backend
  Firebase only (Auth with Google Sign-In, Firestore, Cloud Functions, Cloud
  Messaging), chosen for one vendor and room for future features; must also
  work on iOS, but no push on iPhone for now. Friends see streak, "done today" and only the
  habits the user marked public (per-habit public/private). Friends can send a
  nudge push, at most once every 4 hours per sender→friend pair, enforced on
  the server regardless of taps. The owner created the Firebase
  project (Blaze plan, €1 budget alert).

## Open ideas (not started)

- **Encrypted account backups (the owner wants this later, 2026-12-24):** end-to-end, so not even the developer can read `backups/{uid}`.
  Backups saved before it must still open. Then change the backup part of `site/privacy.html`, which now says they can be read.
- **Smarter sleep detection:** collect labelled nights by reading Samsung
  Health's sleep stages from Health Connect next to the watch's per-epoch
  features. Then train a small model (logistic regression / trees, pure Kotlin
  on the watch), starting from the public Walch et al. 2019 PhysioNet dataset.
  Heart-rate variability would help most but needs Samsung's Health Sensor
  SDK; check whether it is usable for a sideloaded personal app.
- **More natural voice:** option 1 (voice picker) is done. Next options are an
  on-device neural TTS (e.g. Piper via sherpa-onnx, offline, +20–60 MB) or a
  cloud TTS with the owner's API key (pre-render the briefing; keep rep counting
  local).
- **Changelog:** every new version needs a part at the top of `CHANGELOG.md`, one line per feature in the user's words. Settings →
  What's new shows it and the GitHub release uses it; a test fails when it is missing.
- **Versioning:** the phone app version (`pubspec.yaml`) is 2.1.0+13 on
  `feat/pushback`, not published yet; `main` has 2.0.1 (published 2026-12-24). Every push to
  `main` publishes a GitHub release with both APKs (`.github/workflows/release.yml`,
  which sets the build number itself). Raise `MAJOR.MINOR.PATCH` for real changes.
- **Unverified on real devices so far:** most features were written and
  tested without a phone or watch. The early-ring fix, evening reminder tap
  routing, voice picker, custom sounds and calendar permission still need a
  real-device check. New in 2.1 and not tried either: Google sign-in and the watch with the new
  key, a break, the widget at midnight, a crash report, the alarm over the lock screen under the new ID.
