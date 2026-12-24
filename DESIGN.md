# MorningGlory design direction

The direction file for the UI. New screens inherit it; they don't re-decide it.
Code lives in `lib/design/` (`tokens.dart`, `motion.dart`, `theme.dart`,
`components.dart`). Method adapted from unslop-skills (CC BY 4.0).

## Direction

- **Product.** An alarm you can only silence with camera-counted pushups, plus
  a morning habit checklist and streak.
- **Character.** Loud, disciplined, honest about effort.
- **World.** A training gym before sunrise: scoreboards, rep counters, chalk,
  rubber plates, a coach's whistle. Sunrise orange means "do this next".
- **Moments.** (1) The rep counter on the ring screen: a giant scoreboard
  number. (2) The streak on Today: the number and flame, the one place with
  authored motion.
- **Signature.** The *plate*: flat surfaces with one chamfered (cut) top-right
  corner, used for cards, the primary button and the FAB.

## Rules

- Dark only (`ThemeMode.dark`); used in a dark bedroom at dawn.
- Colour: graphite neutrals from `Palette`; `Palette.accent` covers a few
  percent of a screen (primary action, the next alarm, a running counter, the
  streak flame). No gradients, glows or coloured shadows.
- Status colours have one meaning each, everywhere: `positive` green = done or
  fine, `caution` yellow = running low, `negative` red = blocked, failed or
  delete, `info` blue = waiting, scheduled or a frozen day. `violet` belongs to
  the "don't" streak only (as a status). Never colour alone: always with a
  word or an icon. Plain data and switches stay neutral.
- Topic colours (`Topic`) say what a row is about, the same on every screen: yellow
  alarms and reminders, blue where time goes, green what blocks or protects,
  violet voice and notes, teal you (habits, account, friends), grey the app
  itself. Only inside an `IconTile`, so they can't be taken for a status.
- Space: the title sits in the top bar next to Back, never on a row of its own.
  Short fields and paired links go in one row (`SideBySide`, which stacks them for
  large text). Say each number once. Settings that are rarely touched get their
  own page instead of a place in a tab.
- Type: Barlow Condensed (bundled) for screen titles, section headings,
  numbers and button labels; the platform face (Roboto) for rows and body.
  Numbers use tabular figures. Strings are never upper-cased in code.
- Spacing on the 4-pt `Space` scale; page gutter 16; tap targets ≥ 48.
- Corners are cut, not rounded: `plateShape()` / `BeveledRectangleBorder`.
- One primary (filled, accent) button per screen.
- No Material ripples (`NoSplash`); press feedback is `Pressable` (scale
  0.97 + selection haptic).
- Motion: only the three curves and durations in `Motion`; no bounce/elastic
  curves; nothing repeats forever except a live indicator; respect
  `MediaQuery.disableAnimationsOf`.
- Loading: `Skeleton` blocks in lists and cards, `DelayedLoader` for short
  inline waits (never flashes before 300 ms). Errors are never shown as empty.
- Android-native structure stays: `NavigationBar`, `AppBar`, FAB, Material
  page routes, Material switches — restyled, not replaced by iOS widgets.
