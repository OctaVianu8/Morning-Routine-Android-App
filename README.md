# PushBack

Formerly MorningGlory.

A morning-routine app whose alarm **does not stop until you do your pushups**.
The phone camera tracks your body with on-device pose estimation, every rep
plays a chime, and the alarm goes quiet only when you hit your target
(20 by default, configurable globally and per alarm).

Built with Flutter: Android today, iOS from the same codebase.

## Features

- **Pushup alarm** – full-screen alarm over the lock screen, volume enforced,
  no stop/snooze button, back button disabled, keeps ringing if the
  notification is swiped away. Each alarm can use a built-in sound or an audio file you pick from your phone.
- **Camera rep counter** – Google ML Kit pose detection, fully on-device (no
  network, no video leaves the phone). A rep is elbow angle going below ~95°
  and back above ~150°, and only counts while the body is in a plank-like
  position, so bending your arms while standing doesn't work.
- **Chime per rep**, spoken rep count and a spoken good-morning announcement
  (text-to-speech).
- **Dark room** – when the camera can't see you because it's too dark, the app asks you
  to turn on a light.
- **Escape hatch** – if the camera can't see you (dark room, injury), a
  deliberately annoying math challenge unlocks after 60 s of ringing. Delay
  and problem count are configurable; it can be switched off for strict mode.
- **Math instead** – each alarm can be stopped with math from the start; the
  camera then never opens.
- **Habits** – recommended checklist (pushups, water, make the bed, yogurt,
  5 minutes outside, …), custom habits, daily reminder notifications.
  Finishing the alarm ticks off "Do pushups" automatically. An evening
  reminder (default 21:00, configurable) fires only on days when not
  everything is ticked; tapping it opens the Today checklist.
- **Welcome** – a new install asks what you want help with and sets up just that;
  Settings → What this app can do lists every feature.
- **Bedtime reminder** – counts back from your first morning alarm: "Bed by 23:30 for
  8 hours of sleep". Sleep length and how early it warns you are in Settings.
- **Backup** – with an account, habits, streaks, alarms, limits and settings are saved
  after every change and can be restored on a new install. Usage, morning notes and
  Shield keywords stay on the phone.
- **Alarm check** – every night at 23:00 (configurable) a notification shows when your
  next alarm rings, or that none is set. Tapping it opens the Alarms tab.
- **App and website limits** – give a group of apps and websites one daily
  budget (minutes, opens, blocked hours). When it runs out a block screen opens;
  20 pushups buy 5 more minutes, at most twice a day per limit, for that day only.
  The Limits tab leads to your time per app and per website; tap one to limit it.
- **Shield:** a ready-made website blocker with your own keywords. It is Locked: making it easier takes 50
  pushups or 3 days, and so does opening the settings pages that can switch PushBack off.
  Needs Accessibility access. Only site names and times are kept, for 30 days, on
  the phone and outside Google backup. Tested in Chrome; the address bars of
  Samsung Internet, Firefox, Edge, Brave and Opera are not verified yet.
- **Limit presets** – two taps: pick an app, pick Light, Balanced, Strict or
  Block. The matching website is added for you, and "Social media" puts the social
  apps you have under one limit.
- **How hard to change** – each limit is Flexible, Firm (making it easier waits
  until midnight) or Locked (no extra minutes; making it easier takes 50 pushups,
  or 3 days).
- **Why am I here?** – limits that ask want one tap on a reason before the app
  opens, then check in after 5 minutes of use.
- **Doomscrolling check** – after 5 minutes of steady scrolling in a social app or
  YouTube, it asks if you want to stop. Works without a limit; can be turned off.
- **Morning notes** – write one at bedtime from the Alarms tab: the next alarm fills
  the screen with it and reads it aloud before the briefing. The list shows what is
  next, what follows and what you already heard.
- **Notes when blocked** – take turns on the block and "why" screens (Limits tab).
  All notes are kept only on the phone.
- **Weekly review** – Sundays at 19:00 (configurable): habits, a chart of your time per day, time per app and
  site, pushups for extra time, your top reason, and one suggestion.
- **Day streak** – a day counts when every daily habit is ticked. The Today
  tab shows an animated flame, the last seven days, your best streak and the
  next milestone (3, 7, 14, 30, …); completing the routine triggers a confetti
  celebration with sound, haptics and voice.
- **Skip and breaks** – skip the next alarm with one tap, or take a break of up to 14 days
  when you are ill or away: missed days cost no streak and alarms can be silent.
- **Home screen widget** – next alarm, streak and habits left today, without naming any habit.
- **Streak freezes** – 5 full days in a row earn one, 3 at most. A missed day uses one
  by itself, so the streak stays.
- **Block apps after alarm** – "no social media for 30 minutes" starts when you turn the alarm
  off. Opening a listed app or site warns you first, and they have their own violet
  streak.
- **Weekly habits and timers** – habits for 1 to 6 days a week, and a countdown that
  ticks the habit when time is up.
- **Gym** – an optional weekly habit: pick what to train, get a short list that learns your
  exercises and their order, write down one best set each and see your progress. With a rest timer.
- **Habit history** – a month calendar for each habit; tap the streak card.
- **Morning briefing** – after the alarm stops (or on demand from the Today
  tab) the phone speaks a natural briefing composed from real data, no LLM:
  greeting with your name, date, weather, today's calendar events, remaining
  habits, streak and next alarm. Weather comes from Open-Meteo (no API key) and
  only the city name you type (geocoding) and its coordinates (forecast) leave
  the device; no device location is used. Calendar events are read on the
  device and never uploaded. Settings → Voice lets you pick the speech engine,
  an English voice (with preview), speed and pitch for a more natural sound.
- **Smart wake-up (Wear OS)** – give an alarm a wake window of up to 60
  minutes; a companion watch app (from `wear/`, installed per
  `wear/README.md`) watches your movement from an hour before the alarm and,
  if it sees light sleep inside the window, rings the alarm early. It never
  rings earlier than the window and falls back to the normal time if the watch
  says nothing. A **dry-run mode (on by default)** only records when the
  watch would have woken you while the alarm rings normally; review the
  recorded nights under Settings > Smart watch > Recent nights, then switch it
  off to let the watch wake you early. Needs a Galaxy Watch 4 or newer (Wear OS 3+); it is a
  movement-based estimate, not medical sleep staging. Settings > Smart watch warns when the installed watch app is outdated. Android only.
- **Test my alarm** – rings a real alarm in one minute and shows what worked (Settings → Alarm & dismissal).
- **Practice mode** – try the pushup counter without an alarm (Settings → Alarm & dismissal).

## Project layout

```
lib/
  main.dart                  app bootstrap, routes a ringing alarm to RingScreen
  models/                    AlarmConfig, Habit, AppSettings (plain JSON)
  services/
    app_state.dart           persisted state (shared_preferences) + ChangeNotifier
    alarm_scheduler.dart     wraps the `alarm` plugin; keeps the OS schedule in sync
    reminder_service.dart    daily habit notifications + evening reminder scheduling
    evening_plan.dart        pure evening-reminder planner (unit tested)
    tts_service.dart         text-to-speech
    briefing_service.dart    composes + speaks the morning briefing (pure composer, unit tested)
    weather_service.dart     Open-Meteo geocoding + forecast (cached, offline-safe)
    calendar_service.dart    today's events from the device calendar (read-only)
    sound_service.dart       chime / success sounds
    wear_service.dart        Wear OS link (plan, ping, status) + pure plan/pull-forward logic
  widgets/
    evening_reminder_settings.dart  settings tiles for the evening reminder
  pushup/
    pushup_counter.dart      pure-Dart rep state machine (unit tested)
    pose_camera_view.dart    camera stream -> ML Kit -> PushupCounter + skeleton overlay
  screens/                   Today, Alarms, Settings, alarm editor, ring screen, math challenge
android/app/src/main/kotlin/  WearBridge (MethodChannel morning_glory/wear), WearListenerService (early wake)
wear/                        Wear OS companion app (separate Gradle project, see wear/README.md)
assets/sounds/               synthesized alarm / chime sounds
test/                        unit tests (counter logic, models, state)
```

## Build (Android)

```bash
flutter pub get
```

```bash
flutter test
```

```bash
flutter build apk --release
```

The APK lands in `build/app/outputs/flutter-apk/app-release.apk`. Requires
Flutter 3.50+, Android SDK platform 37, JDK 17+.

A release build needs a signing key that is not in this repo. `android/key.properties`
(ignored by git) says where it is:

```
storeFile=/absolute/path/pushback.keystore
storePassword=...
```

The key's alias is `pushback`. The phone APK and the watch APK in `wear/` share it: the
Wear OS data layer only connects apps with the same package name **and** signature.

### First run on the phone

1. Create an alarm – the app asks for notification, exact-alarm and camera
   permissions.
2. On Xiaomi / Huawei / Samsung / OnePlus, disable battery optimisation for
   PushBack (Settings → Permissions in the app has a shortcut). Aggressive
   OEM task killers are the main reason alarms get dropped on Android.
3. Use **Practice pushups** (Settings → Alarm & dismissal) once to find a phone position that sees your whole
   upper body: on the floor, leaning against something, 1–1.5 m away, side-on
   works best.

Friends who try the app get the checklist in `docs/testing.md`.

## Releasing

Every push to `main` runs all tests, then publishes a GitHub release with the
phone and watch APKs, for example `v1.4.0-101`. The last number is the build
number and goes up by itself. Pushes that only change Markdown files are skipped.

Raise `version:` in `pubspec.yaml` (`MAJOR.MINOR.PATCH`) when the app changes
enough to deserve a new version number.

It needs three repository secrets:

- `GOOGLE_SERVICES_JSON_BASE64`: the output of `base64 -w0 android/app/google-services.json`
- `SIGNING_KEY_BASE64`: the output of `base64 -w0` for the keystore
- `SIGNING_KEY_PASSWORD`: its password

## Porting to iPhone

All app code is shared; the iOS project in `ios/` is already configured
(camera usage string, background audio, background task id, alarm plugin
registration in `AppDelegate.swift`). On a Mac:

```bash
flutter pub get
```

```bash
cd ios && pod install --repo-update
```

```bash
flutter run
```

Things to know on iOS:

- Set the deployment target to iOS 15.5+ in Xcode and in `ios/Podfile`
  (ML Kit requirement) and pick your signing team.
- iOS has no equivalent of Android's full-screen alarm intent. The alarm
  plugin keeps the sound going via background audio, but the user has to tap
  the notification to open the pushup screen, and force-quitting the app
  stops the alarm. That is a platform limit, not something app code can fix.
