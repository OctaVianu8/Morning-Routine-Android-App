# Version 1.2: app and website limits, website history, earning more time

Status: approved by the owner on 2026-12-23 (approach A; 20 pushups for 5 minutes, twice a day).

## Why
MorningGlory should become a personal habit tracker and helper that also covers what
AppBlock does. The first step is a daily limit on the apps and websites that eat time, and
seeing which websites are visited so the bad ones can be added to the block list.

## Decided by the owner
- 1.2 comes first: daily minutes and opens, schedules, time left, usage report.
- When time runs out, **earn more**: pushups buy extra minutes.
- Website visits are shown, and a site can be added to the block list from there.
- Later versions include: "Why am I here?", doomscroll detection, sleep-aware days,
  future-you messages, weekly review.

## Rules (approved)
1. **A limit is a named group of apps and websites sharing one budget.** "Instagram" = the
   app + instagram.com, so the browser is not a way around it.
2. A limit has any of: minutes a day, opens a day, blocked hours (days + from-to).
   "Always blocked" is 0 minutes. Budgets reset at midnight.
3. **Earning:** 20 pushups = 5 more minutes, at most 2 times a day per limit. It works when
   the minutes or opens run out (after opens run out, the 5 minutes allow any number of
   opens). It does not work during blocked hours, for "always blocked", or in a focus block.
4. Earning needs the camera. There are no math problems here; those stay for the alarm.
5. One notification when 5 minutes are left.
6. **Website history keeps only the site name and time** (`reddit.com, 14 min`), never full
   addresses, page titles or searches. It is deleted after 30 days, has a "Delete history"
   button and an off switch. Off still allows limits on chosen sites.
7. History never leaves the phone: no Firebase, no friends, and it is excluded from
   Android's Google backup (the app currently allows that backup).
8. Private tabs cannot be told apart reliably, so they may be counted too. The app says so
   where history is turned on.
9. Never blockable: MorningGlory, the launcher, phone/dialer, Settings, system screens.
10. A new fifth tab, **Limits**.
11. Limits can be loosened or removed at any time in 1.2. Strict mode is 1.5.

## What it looks like
```
LIMITS                               BLOCKED
Today   2 h 10 min                   INSTAGRAM
                                     30 of 30 min used today
Instagram        12 min left
app + instagram.com                  Still open today
[########------]  18 / 30            [ ] Read 10 pages
                                     [ ] Step walk
News             blocked to 17:00
                                     [ 20 pushups = 5 more min ]
Websites today                       1 of 2 left today
reddit.com      41 min  [Limit]      Close
youtube.com     22 min  [Limit]
Apps today
WhatsApp        35 min  [Limit]
```
A Day / 7 days switch changes the two usage lists. "Limit" opens the editor with that app
or site already filled in, or adds it to an existing limit.

## Approaches
- **A. Extend the existing blocker service (chosen).** It already sees which app is in
  front. Allow it to read the browser's address bar and run a clock. One permission the
  owner already knows, one clock for apps and sites, and it can block at the exact second.
  Costs: it counts only while the service is on, and reading address bars depends on each
  browser.
- **B. Android usage access + the blocker.** Has app history from before installation, but it
  is a second permission, knows nothing about websites, and gives two sets of numbers that
  can disagree.
- **C. A local VPN for websites.** Works in every browser and app, but it takes the phone's
  only VPN slot, runs all the time, and sees connections rather than time spent on a page.

## Design (approach A)

### Android (`AppBlockerService`, `HabitsChannel`)
- `app_blocker.xml`: `canRetrieveWindowContent="true"` and window-content events. Text is
  read only from the address bar of supported browsers. Update the service description.
- `BrowserAddress.kt`: address-bar view id per browser (Chrome, Samsung Internet, Firefox,
  Edge, Brave, Opera); pure `siteOf(text)` returns the site name or null. Ignore the bar
  while it is being typed in. A limit on `reddit.com` also covers `old.reddit.com`.
- `UsageClock.kt` (pure): adds foreground time per app and site. Stops when the screen is off
  or locked; ignores the keyboard and system panels; splits time at midnight; an "open" is a
  switch into the target, but not a return within 30 seconds.
- `LimitRules.kt` (pure): rules + usage + earned time + now -> allowed until / blocked, why.
- Blocking an app: as today, go Home and open MorningGlory, now on the Blocked screen.
- Blocking a site: the tab must leave the page, or the browser stays unusable. Try sending
  that same tab to a blank page, then open the Blocked screen. **Prototype this first.**
- Storage: native preferences files, because blocking must work with Flutter closed: `limits`
  (rules), `usage_<date>` (saved on each switch and every 15 s), `earned`. Damaged data means
  "no limit" plus a log line, never a crash or a phone that cannot be used.
- Backup rules exclude the usage files.
- `HabitsChannel`: see "Channel contract". The daily

  maximum for earning is checked natively.

### App (Dart)
- `lib/models/limit.dart`; limits saved in `AppState` and sent to Android on every change and
  at start-up.
- `lib/screens/limits_screen.dart`, `limit_edit_screen.dart` (reuses `pickBlockedApps`),
  `blocked_screen.dart`, `earn_screen.dart` (reuses `PushupCameraView`, not `RingScreen`,
  whose rules belong to the alarm).
- A ringing alarm always wins over the Blocked screen.
- With the service off, Limits shows one clear "Turn on" step instead of empty numbers.

### Unchanged
Focus blocks keep their behaviour and win over limits. No watch or Firebase changes.

## Known limits
- Browsers built into other apps count towards that app, not the website.
- Unsupported browsers can still be limited as whole apps.
- A browser update can hide its address bar from us. Then that browser's sites stop being
  counted; app limits continue.

## Checks
- Kotlin unit tests (the phone app has none yet; add them to the CI phone job) for `siteOf`,
  `UsageClock` (midnight, screen off, quick return) and `LimitRules` (opens, hours past
  midnight, earned time, maximum of 2).
- Dart tests: limit saving, editor, Blocked screen, no earning without a camera.
- On the real phone: each installed browser, site blocking and return, alarm during a block,
  service after a restart, battery over one day.

## Order of work
1. Prototype on the phone: read the address bar and leave a blocked site.
2. Android clock, rules and storage with tests.
3. Limits tab, editor, usage lists.
4. Blocked screen and earning.
5. Version 1.2.0, README and CLAUDE.md, APK for the owner to try. Merge only on their word.

## After 1.2
- **1.3** "Why am I here?", future-you messages on the Blocked screen, weekly review.
- **1.4** Hide Reels and Shorts, doomscroll detection.
- **1.5** Strict mode.
- **1.6** Better habits: x times a week, amounts, streak freezes, charts, backup.
- **1.7** Sleep-aware days and the smart coach.

## Channel contract (`morning_glory/habits`)
Android owns the rules and all counting; Dart only shows the answers. JSON travels as strings.

| Method | Arguments | Returns |
|---|---|---|
| `setLimits` | `{json}`: list of limits (below) | null |
| `limitStatus` | none | JSON: `{limitId: status}` (below) |
| `usage` | `{days: 1 or 7}` | JSON: `{"apps": {package: seconds}, "sites": {site: seconds}}`, summed, today included |
| `earn` | `{id}` | bool; false if not allowed |
| `takeBlocked` | none | `{limitId, package, site}` or null; reading clears it |
| `historyEnabled` / `setHistoryEnabled` | none / `{enabled}` | bool (default true) / null |
| `deleteUsage` | none | null; clears app and site history, keeps today's limit counters |
| `openApp` | `{package}` | bool |

Limit: `{"id","name","packages":[],"sites":[],"minutes":int|null,"opens":int|null,
"hours":{"days":[1..7, Monday=1],"from":minuteOfDay,"to":minuteOfDay}|null}`.
`minutes: 0` = always blocked. `to <= from` runs past midnight; `days` are the start days.

Status: `{"usedSeconds","opens","earnsLeft","secondsLeft":int|null,
"blocked":"always"|"hours"|"minutes"|"opens"|null,"blockedUntil":epochMillis|null,"canEarn":bool}`.
`secondsLeft` is null without a minutes budget (unless earned time is running).

- Order of reasons: always, hours, minutes, opens. If a target is in several limits, any one
  blocking is enough.
- Counters belong to the limit and start when it is created; editing it keeps them.
- Earning is allowed only while blocked by `minutes` or `opens`, twice a day per limit. It sets
  `passUntil = usedSeconds + 300`; while `usedSeconds < passUntil` neither budget blocks.
- With history off, sites and apps outside a limit are not recorded.
