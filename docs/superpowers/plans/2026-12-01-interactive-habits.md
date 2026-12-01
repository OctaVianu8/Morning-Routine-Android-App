# Interactive Habits Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Habits of kind focus block / phone-down timer / step walk that run in the app and only tick when finished; Today grouped by part of day.

**Architecture:** `Habit` gains `kind`, `target`, `blockedPackages`, `partOfDay`. Pure decision logic lives in `lib/services/habit_logic.dart`. One running attempt is persisted in `AppState`. Native work (Accessibility blocker, screen pinning, step sensor) sits behind one channel `morning_glory/habits`, wrapped by `HabitRunner` which never throws.

**Tech Stack:** Flutter 3.50 / Dart 3.14, Kotlin, existing packages only (permission_handler, flutter_local_notifications, provider, shared_preferences). No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-01-interactive-habits-design.md`

## Global Constraints

- Import Material from `package:material_ui/material_ui.dart`, never `package:flutter/material.dart`.
- Services never throw into the UI: try/catch + `debugPrint`, tolerate `MissingPluginException`.
- Screens never schedule directly; persisted state goes through `AppState` mutators.
- Notification ids: focus-done notification uses id `60000` (range 60000–60099 reserved). Never `cancelAll()`.
- Habit kind/target/packages never go to Firestore (`SOCIAL.md` unchanged).
- English UI text. Don't touch `wear/`, `firebase/`, signing or alarm code.
- Finish: `flutter analyze` clean, `flutter test` all green.

## Review Focus

1. Old saved habits JSON (no new fields) must load unchanged: kind `check`, partOfDay `morning`. → Task 1 test.
2. Phone reboot during a step walk (counter resets below baseline) must not show negative steps. → Task 1 test.
3. App killed during a focus block, reopened after `endsAt` → habit ticks once, attempt cleared. → Task 2 test.
4. Screen turning off during a phone-down timer must not fail it (wall clock + pin state, not lifecycle). → Task 5 step.
5. Starting a second interactive habit while one is running → refused with a message, not silently overwriting. → Task 2 test.

---

### Task 1: Model + pure logic

**Files:**
- Modify: `lib/models/habit.dart`
- Create: `lib/services/habit_logic.dart`
- Test: `test/habit_logic_test.dart`

**Interfaces:**
- Produces:
  - `enum HabitKind { check, focus, phoneDown, steps }`, `bool get isInteractive` (extension: `this != check`)
  - `enum PartOfDay { morning, afternoon, evening, anytime }` with `String get label` ('Morning', 'Afternoon', 'Evening', 'Anytime')
  - `Habit` fields `HabitKind kind = HabitKind.check`, `int? target`, `List<String> blockedPackages = const []`, `PartOfDay partOfDay = PartOfDay.morning`; `copyWith` and JSON (`'kind'`, `'target'`, `'blocked'`, `'partOfDay'` stored as enum `.name`; unknown/missing → defaults).
  - `Habit.recommended`: `outside` → `kind: phoneDown, target: 5`; `nophone` → `kind: focus, target: 30, partOfDay: anytime`; new `Habit(id: 'walk', title: 'Walk 1,000 steps', icon: 'walk', enabled: false, kind: HabitKind.steps, target: 1000, partOfDay: PartOfDay.afternoon)`.
  - `enum FocusOutcome { running, done, failed }`; `FocusOutcome focusOutcome({required DateTime endsAt, required bool gaveUp, required DateTime now})` — gaveUp → failed; `now >= endsAt` → done; else running.
  - `int stepsSince(int baseline, int current)` — `current >= baseline ? current - baseline : current` (reboot reset; `// shortcut: steps walked before a reboot are lost, upgrade by persisting last seen value`).
  - `List<(PartOfDay, List<Habit>)> groupByPartOfDay(List<Habit> habits)` — enum order, keeps habit order within a group, omits empty groups.

- [ ] **Step 1: Write failing tests** in `test/habit_logic_test.dart`:
  - `old JSON without new fields loads with defaults`: `Habit.fromJson({'id':'x','title':'X'})` → `kind == HabitKind.check`, `partOfDay == PartOfDay.morning`, `target == null`, `blockedPackages` empty.
  - `round trip keeps interactive fields`: focus habit with target 30, blocked `['com.instagram.android']`, `PartOfDay.evening` → toJson/fromJson equal on all four fields.
  - `focusOutcome`: running at endsAt−1s; done at endsAt exactly; failed when gaveUp even after endsAt.
  - `stepsSince`: (1000, 1500) → 500; (1000, 1000) → 0; (5000, 120) → 120.
  - `groupByPartOfDay`: input [evening A, morning B, evening C] → `[(morning,[B]), (evening,[A,C])]`.
- [ ] **Step 2:** `flutter test test/habit_logic_test.dart` → FAIL (missing symbols).
- [ ] **Step 3:** Implement the interfaces above.
- [ ] **Step 4:** `flutter test` → all pass (existing `models_test.dart` round trip still green).
- [ ] **Step 5:** Commit `Interactive habits: Habit kind/target/partOfDay and pure logic`.

### Task 2: Active attempt in AppState

**Files:**
- Modify: `lib/services/app_state.dart`
- Test: `test/habit_logic_test.dart` (AppState group, use `SharedPreferences.setMockInitialValues({})` like `models_test.dart`)

**Interfaces:**
- Consumes: Task 1 types.
- Produces:
  - `class HabitAttempt { final String habitId; final HabitKind kind; final DateTime startedAt; final DateTime? endsAt; final int? stepBaseline; }` with toJson/fromJson (in `habit_logic.dart`).
  - `AppState.activeAttempt` (`HabitAttempt?`, persisted under key `'activeAttempt'`).
  - `bool startAttempt(HabitAttempt a)` — false if another attempt is active (Review Focus 5).
  - `void endAttempt({required bool success})` — clears; on success `setDone(habitId, true)`.
  - `void reconcileFocus(DateTime now)` — if active attempt is focus and `focusOutcome(endsAt, gaveUp: false, now) == done` → `endAttempt(success: true)`.

- [ ] **Step 1: Failing tests:** `startAttempt refuses a second attempt`; `reconcileFocus ticks once after endsAt and clears` (persist, reload a new `AppState` from same prefs, reconcile at endsAt+1min → `isDone` true, `activeAttempt == null`; reconcile again → no change); `reconcileFocus before endsAt does nothing`.
- [ ] **Step 2:** run → FAIL.
- [ ] **Step 3:** Implement; mutators `notifyListeners()`.
- [ ] **Step 4:** `flutter test` → pass.
- [ ] **Step 5:** Commit.

### Task 3: Native channel, app blocker, pinning, step sensor

**Files:**
- Create: `android/app/src/main/kotlin/com/octavianu/morning_glory/HabitsChannel.kt`, `.../AppBlockerService.kt`, `android/app/src/main/res/xml/app_blocker.xml`
- Modify: `MainActivity.kt` (register channel, pass `this` activity), `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/res/values/strings.xml` (create if absent: `app_blocker_description` = "Blocks the apps you chose while a MorningGlory focus block runs.")

**Interfaces (channel `morning_glory/habits`, fixed contract):**
| method | args | returns |
|---|---|---|
| `blockerEnabled` | – | `bool` (service listed in `Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES`) |
| `openBlockerSettings` | – | `bool` (`ACTION_ACCESSIBILITY_SETTINGS`) |
| `launchableApps` | – | `List<Map>{package,label}`, excludes own package, sorted by label |
| `startFocus` | `{packages: List<String>, endsAt: int millis}` | `null` |
| `stopFocus` | – | `null` |
| `pin` / `unpin` | – | `bool` (`startLockTask` / `stopLockTask`, false on exception) |
| `isPinned` | – | `bool` (`lockTaskModeState != LOCK_TASK_MODE_NONE`) |
| `stepCount` | – | `int?` — first `TYPE_STEP_COUNTER` event value, null if no sensor/permission or no event in 2 s |

- Focus state in SharedPreferences file `"habit_blocker"`: `endsAt` (Long), `packages` (StringSet). Written by `startFocus`, cleared by `stopFocus`.
- `AppBlockerService.onAccessibilityEvent`: for `TYPE_WINDOW_STATE_CHANGED`, read prefs; if `event.packageName in packages && now < endsAt` → `performGlobalAction(GLOBAL_ACTION_HOME)` then `startActivity(Intent(this, MainActivity::class.java).addFlags(FLAG_ACTIVITY_NEW_TASK or FLAG_ACTIVITY_SINGLE_TOP))`.
- `app_blocker.xml`: `accessibilityEventTypes="typeWindowStateChanged"`, `accessibilityFeedbackType="feedbackGeneric"`, `canRetrieveWindowContent="false"`, `description="@string/app_blocker_description"`.
- Manifest: `<service android:name=".AppBlockerService" android:exported="false" android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">` + intent-filter `android.accessibilityservice.AccessibilityService` + meta-data `android.accessibilityservice` → `@xml/app_blocker`; `<uses-permission ACTIVITY_RECOGNITION>`; inside existing (or new) `<queries>`: intent MAIN + category LAUNCHER.

- [ ] **Step 1:** Implement.
- [ ] **Step 2:** `flutter build apk --debug --target-platform android-arm64` → BUILD SUCCESSFUL.
- [ ] **Step 3:** Commit.

### Task 4: Dart bridge + focus-done notification

**Files:**
- Create: `lib/services/habit_runner.dart`
- Modify: `lib/services/reminder_service.dart`

**Interfaces:**
- Produces `class HabitRunner { static final instance; }` with one Dart method per channel row above (same names; `startFocus(List<String> packages, DateTime endsAt)`, `launchableApps()` → `List<({String package, String label})>`). Each catches all errors → `debugPrint` and returns `false` / `[]` / `null`.
- `ReminderService.scheduleFocusDone(DateTime at, String habitTitle)` (id `60000`, title "Focus block done", body "$habitTitle — ticked off. Nice." ) and `cancelFocusDone()`; same channel/details pattern as `syncEvening`.

- [ ] **Step 1:** Implement; `flutter analyze` clean.
- [ ] **Step 2:** Commit.

### Task 5: Running screens + resume routing

**Files:**
- Create: `lib/screens/focus_screen.dart`, `lib/screens/timer_habit_screen.dart`, `lib/screens/step_walk_screen.dart`
- Modify: `lib/main.dart`

**Interfaces:**
- Consumes: Tasks 1–4.
- Produces: `FocusScreen({required Habit habit})`, `TimerHabitScreen({required Habit habit})`, `StepWalkScreen({required Habit habit})`, and `Future<void> openHabitRunner(BuildContext context, Habit habit)` in new `lib/screens/habit_runner_routes.dart`, which pushes the screen for `habit.kind`.

Behaviour:
- **FocusScreen:** if no active attempt: explain + if `!blockerEnabled` show "Turn on app blocker" → `openBlockerSettings` (re-check on resume); "Start N min" → `startAttempt(endsAt: now+target)`, `HabitRunner.startFocus(habit.blockedPackages, endsAt)`, `scheduleFocusDone`. If `blockedPackages` empty, Start disabled with "Choose apps in Edit habits". Running: big countdown `mm:ss` ("Blocked — 12:34 left"), blocked app labels, "Give up" → push `MathChallengeScreen(problems: settings.mathProblems)`; on pop with success (check how RingScreen consumes its result and mirror it) → `stopFocus`, `cancelFocusDone`, `endAttempt(success: false)`. At 0 → `stopFocus`, `reconcileFocus(now)`, show "Done".
- **TimerHabitScreen:** Start → `pin()`; if false show "Couldn't pin the screen" and don't start. `startAttempt(endsAt: now+target)`. 1-s `Timer.periodic`: remaining = `endsAt − DateTime.now()`; if `!await isPinned()` and remaining > 0 → `endAttempt(success:false)`, show "You left early — try again". At remaining ≤ 0 → `unpin()`, `endAttempt(success:true)`. Don't use `AppLifecycleState` to fail (Review Focus 4). `PopScope(canPop: false)` while running.
- **StepWalkScreen:** request `Permission.activityRecognition`; denied → message + `openAppSettings`. Start → `stepCount()` as baseline (null → "This phone has no step sensor"), `startAttempt(stepBaseline:)`. Poll every 3 s while open: `stepsSince(baseline, current)`; show `n / target` + `LinearProgressIndicator`; reached → `endAttempt(success:true)`. "Cancel walk" → `endAttempt(success:false)`.
- **main.dart:** in `didChangeAppLifecycleState(resumed)` and after first frame: `app.reconcileFocus(DateTime.now())`; then if `activeAttempt?.kind == HabitKind.focus` and no FocusScreen showing (guard flag like `_showing`) → push `FocusScreen` for that habit.

- [ ] **Step 1:** Implement. Add a widget test in `test/ui_smoke_test.dart`: `FocusScreen with no blocked apps disables Start` (pump with AppState from mock prefs; plugins absent → HabitRunner returns false; expect Start button `onPressed == null`).
- [ ] **Step 2:** `flutter analyze && flutter test` → clean/green.
- [ ] **Step 3:** Commit.

### Task 6: Today sections + habit editor

**Files:**
- Modify: `lib/screens/today_screen.dart`, `lib/screens/habits_edit_screen.dart`

- Today: render `groupByPartOfDay(enabledHabits)` with a section header (`label`) before each group (reuse existing section header style in the file). For `habit.kind.isInteractive` and `isToday`: row tap → `openHabitRunner`; trailing shows "Start" (or "Running" if it's the active attempt) instead of a tappable checkbox; checkbox shown read-only (`onChanged: null`). Past day ("Fix yesterday") keeps today's toggle behaviour for all kinds.
- Editor (habit edit sheet/dialog in `habits_edit_screen.dart`): segmented/dropdown for kind (Checkbox, Focus block, Phone-down timer, Step walk); number field for target with unit ("min" / "steps", required >0 for interactive kinds, defaults 30 / 5 / 1000); part-of-day dropdown; for focus a "Blocked apps (N)" row opening a multi-select list from `HabitRunner.launchableApps()` (search field; empty list → "App list unavailable").
- Widget test in `ui_smoke_test.dart`: `Today groups habits by part of day` → finds 'Morning' and 'Afternoon' headers when such habits are enabled.

- [ ] **Step 1:** Implement + test. **Step 2:** `flutter analyze && flutter test`. **Step 3:** Commit.

### Task 7: Docs, build, hand-off

- [ ] Update `CLAUDE.md`: remove "App-blocking of social media: deliberately not built"; add owner decisions (spec's list) under "Decisions already made"; add `morning_glory/habits` to Platform channels; add 60000–60099 to Notification ids; update phone test count.
- [ ] `flutter analyze`, `flutter test`, `flutter build apk --release --target-platform android-arm64` → all succeed.
- [ ] Commit `docs + CLAUDE.md for interactive habits`. Don't merge to main.
