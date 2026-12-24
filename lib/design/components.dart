import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'rows.dart';
import 'theme.dart';
import 'tokens.dart';

export 'motion.dart';
export 'rows.dart';
export 'theme.dart' show plateShape;
export 'tokens.dart';

/// A screen with its title in one top bar, next to Back when there is one, that
/// turns tonal once content is underneath.
///
/// Every tab and settings sub-screen uses this instead of `AppBar` +
/// `ListView`. Put content in [slivers] (e.g. `SliverList.list`,
/// `SliverToBoxAdapter`); [bottomPadding] leaves room for a FAB.
class CollapsingPage extends StatelessWidget {
  const CollapsingPage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions,
    this.bottomPadding = Space.s32,
  });

  final String title;
  final List<Widget> slivers;
  final List<Widget>? actions;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverAppBar(
            pinned: true,
            titleSpacing: Space.gutter,
            title: Text(title),
            actions: actions),
        ...slivers,
        SliverPadding(padding: EdgeInsets.only(bottom: bottomPadding)),
      ],
    );
  }
}

/// The signature surface: flat, hairline edge, one chamfered corner.
/// Use instead of `Card` for grouped content. Never nest plates.
class Plate extends StatelessWidget {
  const Plate({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.s16),
    this.color = Palette.card,
    this.borderColor = Palette.hairline,
    this.chamfer = Radii.chamfer,
    this.onTap,
    this.semanticLabel,
  });

  /// A plate that carries the accent edge: use for the ONE highlighted thing
  /// on a screen (next alarm, today's streak).
  const Plate.accent({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(Space.s16),
    this.color = Palette.card,
    this.chamfer = Radii.chamfer,
    this.onTap,
    this.semanticLabel,
  }) : borderColor = Palette.accent;

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color borderColor;
  final double chamfer;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    Widget plate = DecoratedBox(
      decoration: ShapeDecoration(
        color: color,
        shape: plateShape(
          chamfer: chamfer,
          side: BorderSide(color: borderColor, width: 1),
        ),
      ),
      // Transparent Material so ListTiles/InkWells inside a plate have a
      // surface to paint on (the plate's own colour is painted above).
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
    if (onTap != null) {
      plate = Pressable(
        onTap: onTap,
        scale: 0.985,
        semanticLabel: semanticLabel,
        child: plate,
      );
    }
    return plate;
  }
}

/// Press feedback without ripples: a quick scale-down and a selection haptic.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.scale = Motion.pressScale,
    this.haptic = true,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down && !reduce ? widget.scale : 1,
          duration: Motion.press,
          curve: Motion.curve,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Section heading in the display face, with an optional trailing action.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title,
      {super.key, this.trailing, this.padding, this.first = false});

  /// Right under the page's title, where the usual gap would be an empty band.
  final bool first;

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ??
          EdgeInsets.fromLTRB(Space.gutter, first ? Space.s8 : Space.s24,
              Space.gutter, Space.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: TypeScale.section),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Two things in one row, or under each other when large text needs the width.
class SideBySide extends StatelessWidget {
  const SideBySide(this.left, this.right, {super.key});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: Space.s12), right]);
    }
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: left),
        const SizedBox(width: Space.s12),
        Expanded(child: right),
      ]),
    );
  }
}

/// A big tabular number with a small label under it (streak, reps, best).
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.value,
    required this.label,
    this.accent = false,
    this.size = 44,
  });

  final String value;
  final String label;
  final bool accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TypeScale.number.copyWith(
            fontSize: size,
            color: accent ? Palette.accent : Palette.text,
          ),
        ),
        const SizedBox(height: Space.s4),
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: Palette.textSecondary),
        ),
      ],
    );
  }
}

/// A placeholder block shown while content loads (instead of a spinner in
/// lists and cards).
class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.width, this.height = 16});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        color: Palette.raised,
        borderRadius: BorderRadius.all(Radius.circular(Radii.tag)),
      ),
    );
  }
}

/// A small progress indicator that only appears if the wait passes
/// [Wait.loaderDelay], so fast operations never flash a spinner.
class DelayedLoader extends StatefulWidget {
  const DelayedLoader({super.key, this.size = 20});

  final double size;

  @override
  State<DelayedLoader> createState() => _DelayedLoaderState();
}

class _DelayedLoaderState extends State<DelayedLoader> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Wait.loaderDelay, () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: _visible
          ? const CircularProgressIndicator(
              strokeWidth: 2.5, color: Palette.accent)
          : null,
    );
  }
}

/// A small square tag in the display face (e.g. "SMART", "DRY RUN" status).
class Tag extends StatelessWidget {
  const Tag(this.label,
      {super.key,
      this.accent = false,
      this.danger = false,
      this.good = false,
      this.info = false});

  final String label;

  /// The next/active item only.
  final bool accent;

  /// A problem the user must fix (missing permission).
  final bool danger;

  /// Done, or fine.
  final bool good;

  /// Waiting, or not for real yet.
  final bool info;

  @override
  Widget build(BuildContext context) {
    final bg = danger
        ? Palette.negative
        : accent
            ? Palette.accent
            : Palette.raised;
    final fg = danger || accent
        ? Palette.onAccent
        : good
            ? Palette.positive
            : info
                ? Palette.info
                : Palette.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.all(Radius.circular(Radii.tag)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: TypeScale.display,
          fontWeight: FontWeight.w700,
          fontSize: 14,
          height: 1.2,
          color: fg,
        ),
      ),
    );
  }
}
