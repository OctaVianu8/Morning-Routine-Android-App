# Version 1.3: limit presets, "Why am I here?", future-you messages, weekly review

Status: approved by the owner on 2026-12-23.

## Why
Setting up a limit has too many fields, so the owner puts it off. Adding one must take two
taps. The new features must need almost no setup.

## Rules (approved)
1. **Presets.** Adding a limit = choose the target, tap a preset. Defaults:

   | id | Name | Minutes | Opens | Blocked hours | Asks why |
   |---|---|---|---|---|---|
   | `light` | Light | 60 | - | - | no |
   | `balanced` (suggested) | Balanced | 30 | - | - | yes |
   | `strict` | Strict | 15 | 5 | every day 22:00-07:00 | yes |
   | `block` | Block | 0 | - | - | no |

   **Presets are data, never hardcoded in screens.** They live in one saved list in
   `AppState` (defaults when nothing is saved), and every label, description and button is
   made from that list. A settings editor comes later; do not build it now.
2. "Customize..." opens the existing editor. Switching a limit's preset is one tap.
3. Name and website fill themselves in: Instagram adds instagram.com, and so on for common
   apps. "Social media" puts the installed social apps under one shared limit.
4. Existing limits stay as they are until a preset is chosen for them.
5. **"Why am I here?"** shows when a limit that asks is opened, but not on a return within
   30 s or straight after earning time. Reasons: Reply to someone, Post something, Look
   something up, Just bored. **One tap on a reason opens the app.** "Never mind" leaves.
   "Just bored" first shows one habit still open today, with "Open anyway".
6. After 5 minutes of use it checks in: "Done?" with **Leave** or **5 more minutes**. The
   daily limit still applies.
7. **Future-you messages:** one text box and a list to delete from. Shown one at a time on
   the block and Why screens, and once after the next alarm: on its own screen until "Got it", and spoken before
   the briefing (each note once).
   Changed the same day: two kinds of note. `"for"` is `alarm` (given once, newest first,
   optional `"heardAt"` in ms) or `block` (rotates). A note without it becomes one of each.
8. **Weekly review:** on by default, Sunday 19:00, with a switch and time in Settings. Also
   reachable from the Limits tab. Habits done, best and worst day, time per app and site
   against the week before, pushups done for time, most common reason, and one suggestion
   with a button (for example Balanced to Strict). Missing data is said plainly, never shown
   as zero.
9. Reasons and notes stay on the phone, outside Google backup, never sent to friends.

## Approaches
- **Extend the service and limits from 1.2 (chosen).** The service already knows when a limit
  is opened, and can put a screen over the app.
- An overlay window drawn over other apps: smoother, but one more permission and a second UI
  outside Flutter.
- A notification instead of a screen: easy to ignore, which defeats the question.

## Contract additions (`morning_glory/habits`)
Everything from 1.2 stays. New:

- Limit JSON gets `"asksWhy": bool` (missing = false). Android ignores unknown keys such as
  `"preset"`.
- `takeBlocked` map gets `"kind"`: `"block"` | `"why"` | `"checkin"`. Missing = `"block"`.
- `answerWhy` `{id, reason}` -> bool. `reason`: `reply|post|lookup|bored`. Records it and lets
  the limit open; the 5-minute check-in starts with use.
- `extendVisit` `{id}` -> bool. Another 5 minutes until the next check-in.
- `endVisit` `{id}` -> bool. For Leave: the next opening asks again, even within 30 s.
- `weekly` `{weeksAgo: 0 or 1}` -> JSON `{"days": n, "apps": {}, "sites": {}, "earns": n,
  "reasons": {limitId: {reason: n}}}` for 7 days; week 0 ends today. `days` = days that have data.
- Notes are kept natively because Flutter's own preferences file is part of Google backup:
  `notes` -> JSON `[{"id","text","spoken":bool}]`, `saveNotes` `{json}` -> null.

Android rules:
- A Why question holds the limit until answered: leaving and opening it again asks again.
  Blocks (always, hours, minutes, opens) come before Why; a focus block before everything.
- An unanswered question adds no open and no used time. An answer counts one open.
- For a site, Why and check-in open over the browser WITHOUT leaving the page. `package` is
  the browser, so `openApp` brings the same page back. Only blocks leave the page.
- A visit ends after 30 s away (time on the check-in screen itself does not count as away). The next opening asks again.
- Check-in counts used time in that visit, and never fires in a visit that was not asked.
- Reasons and earns are in the day data (30 days, excluded from backup); notes are in an
  excluded file. `deleteUsage` clears reasons, keeps today's counters and notes.
