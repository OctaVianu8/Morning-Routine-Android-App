# MorningGlory — UI/UX Design Review

Nov 30, 2026 · @Stănescu Matei-Octavian

## Summary

MorningGlory has a strong, recognisable visual identity, but it has no consistent system underneath. The same orange carries six different meanings. Time shows in two formats. The Settings screen is one long scroll that also holds data and tools. Nearly every problem below is a consistency or hierarchy issue, not an aesthetic one, so most fixes are cheap.

**What works**

- The streak card is a clear, confident hero: a huge number, one accent colour, one message ("Today is done").
- The privacy copy is excellent: "Sends only your city name and its coordinates to Open-Meteo" and "Read on the phone only; never uploaded" are specific and build trust.
- The city field resolves its input underneath ("Bucharest, Romania"), so you can confirm the lookup.
- The escape hatch explains itself in one sentence.
- The bottom navigation is simple: three tabs, clear labels, an obvious selected state.

**Top 5 problems by severity**

1. **Mixed 12h/24h time.** "10:05" on Today, "10:05 AM" on Alarms, "21:00" and "09:05" in Settings. In an alarm app, time is the core data, and it is inconsistent.
2. **An oversized sticky header clips content.** It leaves orphaned controls, such as a slider with no label and a half-visible "21:00".
3. **Settings is a junk drawer.** Alarm behaviour, voice, reminders, briefing, watch, a wake history log, permissions and a practice mode all sit in one scroll.
4. **States contradict each other.** "Read remaining habits after alarm" is greyed out as disabled, but its toggle is bright orange and looks on.
5. **The orange accent is overloaded.** It means primary action, on, done, selected, next alarm, a data series and a destructive action ("Clear history"). When everything is orange, nothing stands out.

## Global issues (all screens)

### 1. One accent colour, too many meanings

Orange is used for:

- primary CTAs (Play briefing, the + FAB)
- the on state of every toggle
- ticked checkboxes
- the selected segment and nav tab
- card borders that mean "hero" on Today and "next to ring" on Alarms
- text links (Edit habits, Open, Look up)
- the "movement" data series
- a destructive action (Clear history)

The Voice section alone shows four orange toggles in a row, which reads as a warning, not a list of settings. **Fix:** keep orange for one or two meanings: the primary action and the active or next item. Give toggles a muted on state, such as an off-white track with a dark thumb. Give destructive actions a red tone and a confirmation dialog.

### 2. The chamfered-corner motif is applied inconsistently

The cut top-right corner appears on cards, checklist rows, the Play briefing button and the FAB. It does not appear on text fields, day chips, the segmented control, toggles, the Stop button (a circle) or settings rows. On 2–3 surfaces it is a signature. On every list row it becomes noise, and the five chamfered checklist rows stacked together look like folder tabs. **Fix:** reserve the chamfer for top-level cards and the primary CTA. Settings rows and list items should be plain.

### 3. The sticky header wastes space and clips content

The header ("MorningGlory" or "Settings") is about 10% of the screen height and never collapses. Content scrolls under it with no divider, scrim or elevation. That causes:

- a bare orange bar from the briefing card peeking under the header (Today, scrolled)
- the Math problems slider at the top of Settings with its label scrolled away
- a half-cut "21:00" above Morning briefing

**Fix:** use a large title that collapses into a small top app bar on scroll (Material 3 LargeTopAppBar with exitUntilCollapsed), and add a 1px divider or tonal elevation once content is underneath.

### 4. Two competing titles on Today

The "MorningGlory" brand title and "Good evening" are both large display headings, stacked. The brand name adds nothing on a screen you open every day. **Fix:** drop the brand title from Today and let the greeting be the H1. Or keep the brand as a small wordmark.

### 5. Mixed icon styles

There are four icon styles:

- full-colour 3D emoji (💪💧🛏️🌤️🚫📱)
- custom flat filled icons (flame, cloud)
- outline icons (alarm clock, watch, dumbbell)
- filled grey icons (shield, battery, trash)

The pink-red "no phone" emoji clashes badly with the palette. **Fix:** pick one family, such as Material Symbols Rounded, with a single weight and fill. If you want habits to stay personal, let users pick from a tinted icon set instead of system emoji.

### 6. Time, date, spelling and language are inconsistent

- 12h ("7:00 AM") and 24h ("10:05", "21:00", "09:05") appear side by side. Follow the system setting (DateFormat.is24HourFormat()) everywhere.
- The date reads "Monday, November 30" (US order) for a user in Bucharest with the city set to Romania. Use the locale.
- US spelling ("US English") sits next to UK spelling ("optimisation").
- Romanian content ("Vineri", "Marți", "Sf. Andrei") mixes with English UI. That is user data, not a bug, but the layout should not repeat it (see Alarms).

### 7. Typography is mostly good, with two problems

The condensed display face for headings and numbers, paired with a neutral sans for body text, works well. Two problems:

- Body text uses wide letter-spacing, which slows reading in long helper strings.
- Right-aligned values have no shared style: the large bold "21:00" and "100%" sit next to small grey helper text, and "Open" is an orange text button.

## Today screen

### Hierarchy ignores the time of day

At 22:22 the order is streak, then "Play briefing" as the biggest CTA on screen, then the next alarm, cut off below the fold. At night, the one thing you need is "when does my alarm ring, and is it right?". The morning briefing is irrelevant until tomorrow. **Fix:** make the layout state-aware:

- **Evening / after checklist done:** next alarm first (time, label, "in 11 h 45 min", Skip once), then the streak. Collapse the briefing.
- **Morning, after the alarm:** briefing and checklist first.

### Streak card

- **Ambiguous week strip.** "T W T F S S M" is a rolling 7-day window ending today. Duplicate letters (T/T, S/S) and a non-standard start day make it hard to read. Today (M) is not marked. Use two-letter labels or dates, and outline or underline today.
- **The progress bar is unexplained.** A full-width orange bar under the week strip reads as week progress. It actually means "5 of 5 done today". Put it next to that label, or drop it, since the checkmark row already says it.
- **Redundant stats.** "Best 14" equals the current streak. When current equals best, say "Personal best" once instead of repeating the number.
- **Crowded footer.** "7 days to the 21-day milestone · 14-day badge earned" crams two ideas into small, low-contrast grey text. "14-day badge earned" also points to nothing, since no screen shows badges. Make it tappable or remove it.

### Daily briefing card

- **Duplicated calendar events.** "Sf. Andrei's birthday" and "St Andrew's Day" are the same day from two calendars (a name day, not a birthday). Remove duplicates that share a date and have near-identical titles, or let users choose which calendars feed the briefing.
- **Thin weather line.** "-4°" has no unit and no high/low or precipitation, which matter more than the current temperature for planning a morning.
- **Stop button always visible.** The grey circular Stop button shows even when nothing is playing. It looks disabled, is a different shape from everything else, and its hit area looks smaller than 48dp. Show it only during playback, or turn the main button into a Play/Stop toggle.
- **CTA duplicated in Settings.** "Play briefing now" exists in both places. That is fine, but they should look and behave the same.

### Next alarm card

It shows "10:05" with no AM/PM, no label ("Marți"), no smart-wake window and no action. It is the most decision-relevant card in an alarm app, but it is the least informative. Add the label, the window and a "Skip once" action, and make it tap through to the alarm.

### Morning checklist

- **Done items are too faded.** Strikethrough, grey text and a dimmed emoji make a fully completed list look disabled and hard to read. Done can be shown with the checkbox plus a slight dim; drop the strikethrough or the grey.
- **Rows are too heavy.** Each single-line habit is a bordered, chamfered card about 90dp tall. Five habits take a full screen. Plain rows with dividers would fit them in half the height.
- **The Today/Yesterday toggle is unexplained.** Is Yesterday for late check-ins or just viewing? If it allows retro-ticking, that undermines the streak, and users will wonder. Add a short caption or limit it to a grace period.
- **"Edit habits" floats.** Its indent matches nothing above it. Align it to the card edge or move it into an overflow menu on the section header.

## Alarms screen

- **Days are shown twice.** Each card lists the days in its subtitle ("Wed, Thu, Sat, Sun") and again as seven chips below. On the first card the label repeats them a third time ("Vineri · Fri"). Keep the chips, and drop the day list from the subtitle.
- **Weak chip states.** Active days are a dark-grey fill with white text, and inactive days are an outline with grey text. On a near-black card the difference is subtle; on the 7:30 card the Fri chip is hard to classify. Active days could use the accent tint or a solid light fill, and inactive days plain grey text with no outline. Chips in a list also look tappable. If they are not editable here, render them as text.
- **Hidden user need: one time per day.** Three alarms whose labels are day names (Vineri, Marți) suggest the user wants a different wake time per weekday, and the app forces a separate alarm for each. Consider a "different time per day" mode inside one alarm.
- **Raw file names.** "Wake The Fuck Up Samurai!.mp3" shows the extension, and only one card shows a sound line, so cards have different heights. Strip the extension, and either show the sound on every card or on none (keep it in the edit sheet).
- **Bad line breaks.** "≤ 15 / min early" splits the number from its unit. Use non-breaking spaces ( ) between number and unit, and keep the watch glyph with its value.
- **Obscure smart-wake icon.** A small watch glyph plus "≤ 20 min early" needs a tooltip to understand. Try "Smart wake 20 min" or a labelled chip.
- **Ambiguous "next" highlight.** The orange-bordered 10:05 card is the one that rings next, but the border looks like a selection or focus state. The banner "Rings in 11 h 45 min" does not say which alarm. Put "Next · in 11 h 45 min" inside the highlighted card.
- **Per-alarm vs global settings.** Every card says "20 pushups", and Settings also has a global "Pushups to stop the alarm: 20". It is unclear which one wins. Make it a default ("Default pushups") or remove one of them.
- **Toggles compete with the time.** Three large orange toggles have as much visual weight as the times. With the toggle colour toned down (global issue 1), the times will lead.

## Settings screen

### Information architecture

One scroll holds nine groups: Alarm, Escape hatch, Voice, Reminders, Morning briefing, Smart watch, a wake-history log, Permissions and Practice. Two of these are not settings. The history is data, and Practice is a feature. A suggested structure:

- **Settings (top level, short list of rows with chevrons)**
  - Alarm & dismissal: default pushups, volume, vibrate, escape hatch
  - Voice & briefing: voice, rep counting, briefing contents, name, city
  - Reminders
  - Smart watch: dry run, window defaults → link to Wake history
  - Permissions & reliability: with a live status badge per item
- **Wake history:** moves under Smart watch or into the Alarms tab
- **Practice pushups:** moves to Today ("Practice") or into the alarm edit sheet ("Test this alarm")

### Disabled-state contradiction

"Read remaining habits after alarm" has grey label text and a helper saying "The morning briefing replaces this while it is on". But its toggle is fully orange and looks active. You cannot tell whether it is on, off or disabled. **Fix:** render the toggle disabled (reduced-opacity track and thumb). Better, nest it under the briefing toggle so the dependency is visible.

### Rows that do not look tappable

"Test voice", "Play briefing now" and "Reminder time 21:00" have no chevron, icon, button styling or ripple hint. They look like static labels. Some rows use a chevron (Voice, Practice), one uses an orange "Open" text button (Battery), and some use nothing. **Fix:** give actions a leading play icon or a tonal button, give navigation a chevron, and show editable values in the secondary text colour with the standard trailing-value pattern.

### Leaked implementation details

"Voice: US English · iom" exposes the raw TTS voice ID (Google's en-us-x-iom-local). Map voice IDs to friendly names ("Voice 3, female") or hide them.

### Sliders

- **Inconsistent steps.** Pushups has no tick marks, volume has 10 ticks, "Unlocks after" has about 28 dense ticks, and Math problems has 9. Show ticks only when there are 10 or fewer steps.
- **No range.** None of the sliders shows min or max, so you cannot tell whether 20 pushups is low or high, or how far "Unlocks after" goes. Add end labels or show the range in the helper text.
- **Misalignment.** Labels start at the 16dp content edge, but slider tracks are inset by about 24dp more, and the "Unlocks after" thumb sits further left than the others. Align the tracks to the text edge.
- **Imprecise for small values.** A slider is a poor control for exact counts like pushups (1–50) or math problems (1–10). A stepper (− 20 +) is faster and more precise.

### Copy

- **"Escape hatch" is jargon,** but the description is clear. Consider "Backup dismiss: if the camera can't see you".
- **"Unlocks after 30 s" is ambiguous:** after what? Say "Available 30 s after the alarm starts".

### Wake history visualisation

- **Colour-only encoding with two near-identical colours.** "Raised heart rate" (light grey) and "both" (white) look almost the same, and "still" (dark grey) barely stands out from the background. Use height or a second row for heart rate instead of colour alone.
- **No time axis.** Forty half-minute bars with no labels. You cannot see where 08:25 (would-wake) or 08:40 (alarm) falls. Add start and end times and a marker for the wake point.
- **It is not a setting.** Move it (see the IA section above).

### Destructive action

"Clear history" uses the primary orange with a trash icon. It is the most eye-catching element on that screen. Make it a neutral or red text button, and confirm with an undo snackbar.

### Permissions

- **No status.** "Check alarm permissions" does not say whether anything is missing, and Battery optimisation does not say whether it is already disabled. These are reliability-critical for an alarm. Show a status ("All granted" or "1 missing") and surface a warning banner on Today when something is wrong.
- **Inconsistent row layout.** Icon rows indent text to about 56dp while plain rows start at 16dp. Mixed filled and outline icons.

## Accessibility checklist

| Issue | Where | WCAG / guideline | Fix |
| --- | --- | --- | --- |
| Colour-only meaning, near-identical greys | Wake history bars | 1.4.1 Use of Color | Add a second encoding (height, row, pattern) |
| Low-contrast secondary text | Streak footer, disabled labels, done habits | 1.4.3 Contrast (4.5:1) | Lighten to at least #A0A0A0 on #1A1A1A, and check each pair |
| Off toggle barely visible | Dry run toggle (grey on grey) | 1.4.11 Non-text Contrast (3:1) | Add an outline to the off track |
| Small or ambiguous touch target | Stop button beside Play briefing | Android 48×48dp minimum | Larger target, or merge into one Play/Stop |
| Strikethrough on completed items | Morning checklist | Readability | Use the checkbox plus a dim, no strikethrough |
| Rows with no role or affordance | Test voice, Play briefing now, Reminder time | 4.1.2 Name, Role, Value | Button/role semantics and visible affordance |
| Disabled label with an enabled-looking control | Read remaining habits | 4.1.2 / state clarity | Mark the toggle disabled, and expose it to TalkBack |
| Emoji as the only habit identifier | Checklist | TalkBack reads "flexed biceps" | Set a contentDescription or hide the emoji from accessibility |
| Fixed header with a large title | All tabs | 1.4.10 Reflow, font scaling | Collapsing app bar, test at 200% font size |

## Prioritised fix list

P0 fixes affect trust in the alarm itself. P1 fixes are about clarity. P2 fixes are polish.

| Priority | Fix | Screen | Effort |
| --- | --- | --- | --- |
| P0 | One time format everywhere, following the system 12/24h setting and locale | All | S |
| P0 | Show permission and battery status, plus a warning banner on Today | Settings, Today | M |
| P0 | Evening layout: next alarm first, with label, window and Skip once | Today | M |
| P0 | Fix the disabled toggle contradiction | Settings | S |
| P1 | Collapsing header with a divider, so no orphan controls | All | S |
| P1 | Reduce orange to primary action and next/active; red for destructive actions | All | M |
| P1 | Split Settings into sub-screens; move history and practice out | Settings | M |
| P1 | Clear affordances for action rows (icon, chevron, button) | Settings | S |
| P1 | Remove duplicate calendar events | Today | S |
| P1 | Clarify per-alarm vs global pushups | Alarms, Settings | S |
| P1 | Remove the duplicated day list; stronger chip states | Alarms | S |
| P2 | One icon family; drop system emoji or tint them | All | M |
| P2 | Chamfer only on hero cards and the primary CTA | All | S |
| P2 | Week strip: mark today, unambiguous labels, relocate the progress bar | Today | S |
| P2 | Lighter checklist rows, no strikethrough | Today | S |
| P2 | Wake history: time axis, wake marker, non-colour encoding | History | M |
| P2 | Friendly voice names; strip .mp3; non-breaking spaces | Settings, Alarms | S |
| P2 | Steppers instead of sliders for counts; show slider ranges | Settings | S |

Effort: S = under 1 hour, M = half a day to a day.
