import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/components.dart';
import '../screens/habit_runner_routes.dart';

/// Centres a habit runner's content at full width; scrolls when large text
/// makes it taller than the screen.
class RunnerBody extends StatelessWidget {
  const RunnerBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(Space.s24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: (box.maxHeight - 2 * Space.s24)
                      .clamp(0, double.infinity)),
              child: child,
            ),
          ),
        ),
      );
}

/// Scoreboard text that shrinks to stay on one line.
class RunnerScore extends StatelessWidget {
  const RunnerScore(this.text,
      {super.key, this.fontSize = 112, this.color = Palette.accent});
  RunnerScore.countdown(Duration left, {super.key})
      : text = formatCountdown(left),
        fontSize = 112,
        color = Palette.accent;
  final String text;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text,
            maxLines: 1,
            style: TypeScale.scoreboard
                .copyWith(fontSize: fontSize, color: color)),
      );
}

/// Rebuilds every second until [until], with the time left.
class Ticking extends StatefulWidget {
  const Ticking(
      {super.key, required this.until, required this.builder, this.onEnd});
  final DateTime until;
  final Widget Function(Duration left) builder;
  final VoidCallback? onEnd;

  @override
  State<Ticking> createState() => _TickingState();
}

class _TickingState extends State<Ticking> {
  late final Timer _timer =
      Timer.periodic(const Duration(seconds: 1), (_) => _tick());

  Duration get _left {
    final left = widget.until.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  @override
  void initState() {
    super.initState();
    _timer; // starts it
  }

  void _tick() {
    setState(() {});
    if (_left > Duration.zero) return;
    _timer.cancel();
    widget.onEnd?.call();
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_left);
}

/// A button that acts only after being held, so a stray touch does nothing.
/// Screen readers activate it directly.
class HoldButton extends StatefulWidget {
  const HoldButton(
      {super.key, required this.label, required this.hint, required this.onHeld});
  final String label;
  final String hint;
  final VoidCallback onHeld;

  static const hold = Duration(seconds: 2);

  @override
  State<HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<HoldButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: HoldButton.hold)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onHeld();
        });

  // The finger may lift after the hold already closed this button.
  void _release() {
    if (mounted) _c.reset();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '${widget.label}. ${widget.hint}',
        onTap: widget.onHeld,
        excludeSemantics: true,
        child: Listener(
          onPointerDown: (_) => _c.forward(from: 0),
          onPointerUp: (_) => _release(),
          onPointerCancel: (_) => _release(),
          child: Container(
            constraints: const BoxConstraints(minHeight: Space.s48),
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(
              color: Palette.card,
              shape: plateShape(
                  chamfer: Radii.chamferSmall,
                  side: const BorderSide(color: Palette.hairline)),
            ),
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: _c.value,
                    child: const ColoredBox(color: Palette.hairline),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: Space.s24, vertical: Space.s12),
                child: Text(widget.label,
                    textAlign: TextAlign.center,
                    style: TypeScale.section.copyWith(fontSize: 18)),
              ),
            ]),
          ),
        ),
      );
}
