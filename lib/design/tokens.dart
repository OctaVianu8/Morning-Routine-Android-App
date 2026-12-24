import 'package:flutter/widgets.dart';

/// Design tokens for MorningGlory's "bold athletic" direction.
///
/// Direction (see DESIGN.md):
///   World: a training gym before sunrise — scoreboards, chalk, rubber floors.
///   Dark only: the app is used in a dark bedroom at dawn.
///   Orange is what to do next; the status colours say how things stand.
///   Signature: the "plate" — flat surfaces with ONE chamfered corner.
///
/// Widgets read these constants directly (not only via Theme) so they look
/// right in widget tests that pump a bare MaterialApp.
abstract final class Palette {
  // Warm graphite ramp, deepest to raised.
  static const deepest = Color(0xFF0E0D0C);
  static const page = Color(0xFF141312);
  static const card = Color(0xFF1C1A18);
  static const raised = Color(0xFF262421);
  static const hairline = Color(0xFF34302C);

  // Text roles.
  static const text = Color(0xFFF2EDE6);
  static const textSecondary = Color(0xFFB8B1A7);

  /// Meta text and disabled labels; ≥ 5:1 on [card] (review: ≥ #A0A0A0).
  static const textMuted = Color(0xFFA39C92);

  /// Sunrise orange. Near-black text on it reaches 6.5:1; as text on [page]
  /// it reaches 6.5:1 too.
  static const accent = Color(0xFFFF6B1F);
  static const onAccent = Color(0xFF141312);

  /// Accent at low opacity, for selected rows/chips backgrounds only.
  static const accentWash = Color(0x26FF6B1F);

  // Status colours. Always next to a word or an icon, never on their own;
  // all ≥ 4.5:1 as text on [card].

  /// Done, or fine.
  static const positive = Color(0xFF4CC38A);

  /// Running low. Yellow, to stay clear of the orange accent.
  static const caution = Color(0xFFF5D04E);

  /// Blocked, failed or destructive (never the accent).
  static const negative = Color(0xFFF2666A);

  /// Waiting or scheduled: nothing to do.
  static const info = Color(0xFF7AB8F5);

  /// The "don't" streak only, so its flame can't be taken for the orange one.
  static const violet = Color(0xFFC08CF5);

  /// Off-white used for "on" states (toggles, ticks, selected segments) so
  /// orange is left for the primary action and the next/active item only.
  static const on = Color(0xFFF2EDE6);
  static const onOn = Color(0xFF141312);
}

/// What a row is about, shown as the colour of its [IconTile], the same on every
/// screen. Only ever inside a tile: a bare colour next to a word is a status.
abstract final class Topic {
  /// Alarms, sleep, reminders.
  static const wake = Palette.caution;

  /// Where your time goes.
  static const time = Palette.info;

  /// What blocks or protects.
  static const guard = Palette.positive;

  /// Voice and notes.
  static const words = Palette.violet;

  /// Your habits, account and friends.
  static const you = Color(0xFF5CC8C2);

  /// About the app itself.
  static const app = Palette.textSecondary;
}

/// 4-pt spacing scale.
abstract final class Space {
  static const s4 = 4.0;
  static const s8 = 8.0;
  static const s12 = 12.0;
  static const s16 = 16.0;
  static const s20 = 20.0;
  static const s24 = 24.0;
  static const s32 = 32.0;
  static const s40 = 40.0;
  static const s48 = 48.0;
  static const s64 = 64.0;

  /// Page edge padding.
  static const gutter = s16;
}

/// Sharp corners: athletic gear, not soft bubbles.
abstract final class Radii {
  static const tag = 2.0;
  static const control = 4.0;
  static const plate = 4.0;

  /// The signature chamfer cut on one corner of a plate or primary button.
  static const chamfer = 12.0;
  static const chamferSmall = 8.0;
}

/// Type. Display face = Barlow Condensed (bundled, OFL). Interface text uses
/// the platform font (Roboto on Android) through the theme.
abstract final class TypeScale {
  static const display = 'BarlowCondensed';
  static const tabular = [FontFeature.tabularFigures()];

  /// Giant scoreboard numerals (rep counter, alarm time).
  static const scoreboard = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w800,
    fontSize: 96,
    height: 0.95,
    letterSpacing: -1,
    color: Palette.text,
    fontFeatures: tabular,
  );

  /// Large numbers in lists (alarm times, streak count).
  static const number = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w700,
    fontSize: 44,
    height: 1.0,
    color: Palette.text,
    fontFeatures: tabular,
  );

  /// Screen titles.
  static const title = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w800,
    fontSize: 30,
    height: 1.1,
    color: Palette.text,
  );

  /// Section headings inside a screen.
  static const section = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w700,
    fontSize: 22,
    height: 1.15,
    color: Palette.text,
  );

  /// Right-aligned values in rows (times, percentages, counts).
  static const value = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w500,
    color: Palette.textSecondary,
    fontFeatures: tabular,
  );

  /// Labels on primary buttons.
  static const button = TextStyle(
    fontFamily: display,
    fontWeight: FontWeight.w700,
    fontSize: 20,
    height: 1.0,
    letterSpacing: 0.2,
  );
}
