# Interactive habits (focus block, phone-down timer, step walk) + all-day habits

## Context
Habits are plain checkboxes today (`lib/models/habit.dart`: id, title, icon, enabled,
reminderMinutes, isPublic). The owner wants some habits to *run* in the app and only tick
when they really happened, and wants the app to cover the whole day, not only mornings.
Owner decisions (this session):
- Mechanism per habit: some block apps, some prove it with sensors.
- First round: **Focus block** (app blocker), **Phone-down timer** (e.g. 5 min outside),
  **Step walk**. Camera reps/holds deferred.
- Leaving a running phone-down timer: Android screen pinning; unpinning before the end
  fails the attempt.
- Focus block early exit costs effort: solve math problems (reuse `MathChallengeScreen`);
  habit stays unticked.
- Habits start when the user presses Start (no auto-start schedule). Existing per-habit
  reminders stay as the nudge.
- Today groups habits by part of day: Morning / Afternoon / Evening / Anytime.
- This reverses the CLAUDE.md note "App-blocking of social media: deliberately not built".

My calls (correct me on approval):
- Interactive habits can't be ticked by hand on Today (only by finishing). "Fix yesterday"
  still allows manual edits, as today.
- Phone-down timer = pinned countdown only, no motion/face-down check in this round.
- Steps come from the phone's step-counter sensor (no watch work, watch APK unchanged).
- Habit kind/target are never sent to friends (no Firestore/SOCIAL.md change).

## Design

### Model (`lib/models/habit.dart`)
Add, JSON-backward-compatible (missing = defaults):
- `HabitKind kind` = `check | focus | phoneDown | steps` (default `check`)
- `int? target` — minutes for focus/phoneDown, steps for steps
- `List<String> blockedPackages` — focus only
- `PartOfDay partOfDay` = `morning | afternoon | evening | anytime` (default: `morning`
  for existing habits, since they were all morning habits)
- `Habit.recommended`: `outside` → phoneDown 5, `nophone` → focus 30, add disabled
  `walk` → steps 1000 (afternoon).

### Native (Kotlin, `android/app/src/main/kotlin/com/octavianu/morning_glory/`)
One new channel `morning_glory/habits` registered in `MainActivity` (same pattern as
`morning_glory/calendar`):
- `blockerEnabled` / `openBlockerSettings` — is the Accessibility service on; open settings.
- `launchableApps` → `[{package, label}]` (needs `<queries>` MAIN/LAUNCHER in manifest).
- `startFocus(packages, endsAtMillis)` / `stopFocus` / `focusState` → `{endsAt, packages}`.
  State stored in native SharedPreferences so blocking works with Flutter dead.
- `pin` / `unpin` / `isPinned` — `startLockTask()`, `stopLockTask()`,
  `ActivityManager.lockTaskModeState`.
- `stepCount` → current `TYPE_STEP_COUNTER` value (one-shot sensor read; cumulative since boot).

New `AppBlockerService : AccessibilityService` (+ `res/xml/app_blocker.xml`, manifest
entry with `BIND_ACCESSIBILITY_SERVICE`): on `TYPE_WINDOW_STATE_CHANGED`, if the package is
blocked and `now < endsAt` → `performGlobalAction(GLOBAL_ACTION_HOME)` and launch
`MainActivity` with extra `route=focus`. After `endsAt` it does nothing.
Manifest also: `ACTIVITY_RECOGNITION` permission.

### Dart services (`lib/services/`)
- `habit_runner.dart` — thin wrapper over the channel; never throws (try/catch +
  `debugPrint`, tolerates `MissingPluginException`), like `CalendarService`.
- Pure, unit-tested logic in `lib/services/habit_logic.dart`:
  - `focusOutcome(endsAt, gaveUp, now)` → running / done / failed
  - `stepsSince(baseline, current)` (counter < baseline after reboot → rebaseline;
    `shortcut:` comment, steps before reboot are lost)
  - `groupByPartOfDay(habits)` in display order.
- Running-attempt state (habit id, kind, endsAt or step baseline) persisted in `AppState`
  (`activeAttempt`), so the app can tick on launch/resume. Focus completion: on resume /
  launch, if `focusOutcome == done` → `setDone`. A local notification at `endsAt`
  ("Focus block done") via the existing `flutter_local_notifications` setup; new id range
  60000–60099 (don't `cancelAll()`).
- `main.dart`: route `route=focus` intent extra (and launch check) → `FocusScreen`, same
  way it routes ring intents.

### Screens (`lib/screens/`)
- `focus_screen.dart` — countdown "Social media blocked — 12:34 left", list of blocked
  apps, "Give up" → `MathChallengeScreen(problems: settings value)` → `stopFocus`,
  attempt failed. First run: explain + button to enable the Accessibility service.
- `timer_habit_screen.dart` (phoneDown) — Start pins the screen, wall-clock countdown
  (`endsAt`, not tick counting, so screen-off is fine). Each second checks `isPinned`; if
  unpinned before end → "Attempt failed, try again". At end → unpin, `setDone`.
- `step_walk_screen.dart` — requests `ACTIVITY_RECOGNITION` (permission_handler), stores
  baseline, shows progress `n / target`, polls `stepCount` while open; ticks when reached.
  Baseline survives app kill, so steps walked with the app closed still count.
- `today_screen.dart` — sections per part of day; `_HabitRow` for an interactive kind shows
  a Start/progress chip and opens its screen instead of toggling.
- `habits_edit_screen.dart` — kind picker, target field, part-of-day picker, app picker
  for focus (from `launchableApps`, multi-select).

### Docs
- Design doc `docs/superpowers/specs/2026-12-01-interactive-habits-design.md` (this plan,
  trimmed), committed.
- CLAUDE.md: replace the "app-blocking not built" note with the decisions above, add the
  `morning_glory/habits` channel and the 60000 notification range, update test counts.

## Work split (Sonnet sub-agents, strict file ownership; main session reviews/integrates)
1. **Native agent**: all Kotlin, `AndroidManifest.xml`, `res/xml/app_blocker.xml`.
2. **Model + logic agent**: `habit.dart`, `habit_logic.dart`, `habit_runner.dart`,
   `app_state.dart` (activeAttempt), tests in `test/`.
3. **UI agent** (after 2): the three new screens, `today_screen.dart`,
   `habits_edit_screen.dart`, `main.dart` routing.
Channel contract above is fixed up front so 1 and 2 run in parallel.

## Verification
- `flutter analyze` clean; `flutter test` green (new tests: habit JSON round-trip incl.
  old JSON without new fields, `focusOutcome`, `stepsSince` incl. reboot, grouping).
- `flutter build apk --release --target-platform android-arm64`; watch APK unchanged
  (no `wear/` change); Firebase untouched.
- Real-device checklist for the owner: enable Accessibility → start 2-min focus → open
  Instagram → bounced to FocusScreen; give up via math; phone-down pin + unpin fails;
  step walk counts with app closed.
- Merge to `main` only when the owner says so (work on a feature branch).

Not in this round: camera reps/holds, auto-start schedules, motion/face-down checks, watch
steps, iOS (Accessibility/lock-task are Android-only; on iOS these kinds fall back to
manual tick).
