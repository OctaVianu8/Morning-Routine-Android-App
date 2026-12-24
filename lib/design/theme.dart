import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'tokens.dart';

/// Shape of the signature plate: one chamfered corner (top right), the other
/// corners cut by a hair so the whole set reads as cut metal/rubber, not
/// rounded plastic.
BeveledRectangleBorder plateShape({
  double chamfer = Radii.chamfer,
  BorderSide side = BorderSide.none,
}) =>
    BeveledRectangleBorder(
      side: side,
      borderRadius: BorderRadius.only(
        topLeft: const Radius.circular(Radii.tag),
        topRight: Radius.circular(chamfer),
        bottomLeft: const Radius.circular(Radii.tag),
        bottomRight: const Radius.circular(Radii.tag),
      ),
    );

const _controlShape = BeveledRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(Radii.tag)),
);

/// The single app theme. Dark only (see DESIGN.md).
ThemeData buildAppTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Palette.accent,
    onPrimary: Palette.onAccent,
    primaryContainer: Palette.accentWash,
    onPrimaryContainer: Palette.text,
    secondary: Palette.text,
    onSecondary: Palette.page,
    secondaryContainer: Palette.raised,
    onSecondaryContainer: Palette.text,
    tertiary: Palette.positive,
    onTertiary: Palette.page,
    error: Palette.negative,
    onError: Palette.text,
    surface: Palette.page,
    onSurface: Palette.text,
    onSurfaceVariant: Palette.textSecondary,
    surfaceContainerLowest: Palette.deepest,
    surfaceContainerLow: Palette.card,
    surfaceContainer: Palette.card,
    surfaceContainerHigh: Palette.raised,
    surfaceContainerHighest: Palette.raised,
    outline: Palette.textMuted,
    outlineVariant: Palette.hairline,
    inverseSurface: Palette.text,
    onInverseSurface: Palette.page,
    inversePrimary: Palette.accent,
    shadow: Color(0xFF000000),
    scrim: Color(0xCC000000),
    surfaceTint: Color(0x00000000),
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  // Material's default tracking (0.25-0.5) slows reading of helper text.
  TextStyle? tight(TextStyle? t) => t?.copyWith(letterSpacing: 0);
  final raw = base.textTheme.apply(
    bodyColor: Palette.text,
    displayColor: Palette.text,
  );
  final text = raw.copyWith(
    bodyLarge: tight(raw.bodyLarge),
    bodyMedium: tight(raw.bodyMedium),
    bodySmall: tight(raw.bodySmall),
    labelLarge: tight(raw.labelLarge),
    labelMedium: tight(raw.labelMedium),
    labelSmall: tight(raw.labelSmall),
    titleMedium: tight(raw.titleMedium),
    titleSmall: tight(raw.titleSmall),
  );

  TextStyle display(TextStyle? s, double size, FontWeight w) =>
      (s ?? const TextStyle()).copyWith(
        fontFamily: TypeScale.display,
        fontSize: size,
        fontWeight: w,
        height: 1.1,
        letterSpacing: 0,
        fontFeatures: TypeScale.tabular,
      );

  final textTheme = text.copyWith(
    displayLarge: display(text.displayLarge, 96, FontWeight.w800),
    displayMedium: display(text.displayMedium, 64, FontWeight.w800),
    displaySmall: display(text.displaySmall, 44, FontWeight.w700),
    headlineLarge: display(text.headlineLarge, 36, FontWeight.w800),
    headlineMedium: display(text.headlineMedium, 30, FontWeight.w800),
    headlineSmall: display(text.headlineSmall, 26, FontWeight.w700),
    titleLarge: display(text.titleLarge, 24, FontWeight.w700),
    // titleMedium and below stay in the platform face: rows, body, labels.
    titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    bodySmall: text.bodySmall?.copyWith(color: Palette.textSecondary),
  );

  final buttonText = WidgetStatePropertyAll(TypeScale.button);
  const buttonPadding = WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: Space.s20, vertical: Space.s12));
  const minSize = WidgetStatePropertyAll(Size(64, 48));

  return base.copyWith(
    scaffoldBackgroundColor: Palette.page,
    canvasColor: Palette.page,
    textTheme: textTheme,
    splashFactory: NoSplash.splashFactory,
    highlightColor: const Color(0x14FFFFFF),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      // Tonal step once content scrolls underneath (review: no orphaned
      // controls hiding under a flat header).
      backgroundColor: WidgetStateColor.resolveWith((s) =>
          s.contains(WidgetState.scrolledUnder) ? Palette.card : Palette.page),
      surfaceTintColor: const Color(0x00000000),
      foregroundColor: Palette.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TypeScale.section.copyWith(fontSize: 24),
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: const Color(0x00000000),
        systemNavigationBarColor: Palette.deepest,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Palette.deepest,
      surfaceTintColor: const Color(0x00000000),
      elevation: 0,
      height: 68,
      indicatorColor: Palette.raised,
      indicatorShape: _controlShape,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: TypeScale.display,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: s.contains(WidgetState.selected)
                ? Palette.text
                : Palette.textMuted,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected)
                ? Palette.text
                : Palette.textMuted,
          )),
    ),
    cardTheme: CardThemeData(
      color: Palette.card,
      surfaceTintColor: const Color(0x00000000),
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: plateShape(side: const BorderSide(color: Palette.hairline)),
      clipBehavior: Clip.antiAlias,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled) ? Palette.raised : Palette.accent),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled)
                ? Palette.textMuted
                : Palette.onAccent),
        overlayColor: const WidgetStatePropertyAll(Color(0x1F000000)),
        textStyle: buttonText,
        padding: buttonPadding,
        minimumSize: minSize,
        elevation: const WidgetStatePropertyAll(0),
        shape: WidgetStatePropertyAll(plateShape(chamfer: Radii.chamferSmall)),
        animationDuration: Motion.base,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll(Palette.raised),
        foregroundColor: const WidgetStatePropertyAll(Palette.text),
        textStyle: buttonText,
        padding: buttonPadding,
        minimumSize: minSize,
        elevation: const WidgetStatePropertyAll(0),
        shape: const WidgetStatePropertyAll(_controlShape),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(Palette.text),
        overlayColor: const WidgetStatePropertyAll(Color(0x14FFFFFF)),
        side: const WidgetStatePropertyAll(
            BorderSide(color: Palette.hairline, width: 1.5)),
        textStyle: buttonText,
        padding: buttonPadding,
        minimumSize: minSize,
        shape: const WidgetStatePropertyAll(_controlShape),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(Palette.text),
        overlayColor: const WidgetStatePropertyAll(Color(0x14FFFFFF)),
        textStyle: WidgetStatePropertyAll(
            TypeScale.button.copyWith(fontSize: 18)),
        shape: const WidgetStatePropertyAll(_controlShape),
        minimumSize: minSize,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.disabled)
                ? Palette.textMuted.withValues(alpha: 0.35)
                : Palette.textSecondary),
        shape: const WidgetStatePropertyAll(_controlShape),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Palette.accent,
      foregroundColor: Palette.onAccent,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: plateShape(),
      extendedTextStyle: TypeScale.button,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? Palette.on
                : const Color(0x00000000)),
        foregroundColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected)
                ? Palette.onOn
                : Palette.textSecondary),
        side: const WidgetStatePropertyAll(
            BorderSide(color: Palette.hairline, width: 1.5)),
        shape: const WidgetStatePropertyAll(_controlShape),
        textStyle: WidgetStatePropertyAll(
            TypeScale.button.copyWith(fontSize: 17)),
      ),
      selectedIcon: const SizedBox.shrink(),
    ),
    switchTheme: SwitchThemeData(
      // On = off-white track + dark thumb; off = outlined dark track (3:1
      // non-text contrast); disabled = both at 38% so it never looks on.
      thumbColor: WidgetStateProperty.resolveWith((s) {
        final on = s.contains(WidgetState.selected);
        final c = on ? Palette.onOn : Palette.textMuted;
        return s.contains(WidgetState.disabled) ? c.withValues(alpha: 0.38) : c;
      }),
      trackColor: WidgetStateProperty.resolveWith((s) {
        final on = s.contains(WidgetState.selected);
        final c = on ? Palette.on : Palette.deepest;
        return s.contains(WidgetState.disabled) ? c.withValues(alpha: 0.38) : c;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) {
        final on = s.contains(WidgetState.selected);
        final c = on ? Palette.on : Palette.textMuted;
        return s.contains(WidgetState.disabled) ? c.withValues(alpha: 0.38) : c;
      }),
      trackOutlineWidth: const WidgetStatePropertyAll(1.5),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: _controlShape,
      side: const BorderSide(color: Palette.textMuted, width: 2),
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.on : null),
      checkColor: const WidgetStatePropertyAll(Palette.onOn),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.on : Palette.textMuted),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Palette.on,
      inactiveTrackColor: Palette.raised,
      thumbColor: Palette.on,
      overlayColor: Color(0x1FFFFFFF),
      activeTickMarkColor: Palette.onOn,
      inactiveTickMarkColor: Palette.textMuted,
      trackHeight: 4,
      valueIndicatorColor: Palette.on,
      valueIndicatorTextStyle: TextStyle(
          color: Palette.onOn,
          fontFamily: TypeScale.display,
          fontWeight: FontWeight.w700,
          fontSize: 16),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: Palette.textSecondary,
      textColor: Palette.text,
      subtitleTextStyle: text.bodyMedium?.copyWith(color: Palette.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.gutter),
      minVerticalPadding: Space.s12,
      selectedColor: Palette.text,
      selectedTileColor: Palette.raised,
    ),
    dividerTheme: const DividerThemeData(
        color: Palette.hairline, thickness: 1, space: 1),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Palette.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(Radii.control)),
        borderSide: BorderSide(color: Palette.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(Radii.control)),
        borderSide: BorderSide(color: Palette.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(Radii.control)),
        borderSide: BorderSide(color: Palette.accent, width: 2),
      ),
      labelStyle: TextStyle(color: Palette.textSecondary),
      hintStyle: TextStyle(color: Palette.textMuted),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: Palette.card,
      selectedColor: Palette.on,
      side: BorderSide(color: Palette.hairline),
      shape: _controlShape,
      labelStyle: TextStyle(
          fontFamily: TypeScale.display,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: Palette.text),
      secondaryLabelStyle: TextStyle(
          fontFamily: TypeScale.display,
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: Palette.onOn),
      checkmarkColor: Palette.onOn,
      showCheckmark: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.card,
      surfaceTintColor: const Color(0x00000000),
      shape: plateShape(side: const BorderSide(color: Palette.hairline)),
      titleTextStyle: TypeScale.section,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.card,
      surfaceTintColor: Color(0x00000000),
      shape: BeveledRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(Radii.tag),
          topRight: Radius.circular(Radii.chamfer),
        ),
      ),
      showDragHandle: true,
      dragHandleColor: Palette.hairline,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Palette.raised,
      contentTextStyle: text.bodyMedium?.copyWith(color: Palette.text),
      actionTextColor: Palette.accent,
      behavior: SnackBarBehavior.floating,
      shape: _controlShape,
      elevation: 0,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Palette.on,
      linearTrackColor: Palette.raised,
      circularTrackColor: Color(0x00000000),
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: Palette.card,
      shape: plateShape(),
      hourMinuteShape: _controlShape,
      dayPeriodShape: _controlShape,
      hourMinuteColor: WidgetStateColor.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.accentWash : Palette.raised),
      hourMinuteTextColor: WidgetStateColor.resolveWith((s) =>
          s.contains(WidgetState.selected) ? Palette.accent : Palette.text),
      hourMinuteTextStyle: const TextStyle(
          fontFamily: TypeScale.display,
          fontWeight: FontWeight.w800,
          fontSize: 56,
          fontFeatures: TypeScale.tabular),
      dialHandColor: Palette.accent,
      dialBackgroundColor: Palette.raised,
      entryModeIconColor: Palette.textSecondary,
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: Palette.raised,
        borderRadius: BorderRadius.all(Radius.circular(Radii.tag)),
      ),
      textStyle: TextStyle(color: Palette.text, fontSize: 13),
    ),
  );
}
