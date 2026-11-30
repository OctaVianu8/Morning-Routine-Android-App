// Motion tokens. Values from unslop-motion (Damir Sokolovsky / unslop-skills,
// CC BY 4.0). Every Duration and Curve in the UI comes from here.
import 'dart:math' as math;

import 'package:flutter/animation.dart';

/// SwiftUI-style spring: response in seconds, damping ratio 0..1.
SpringDescription spring(double response, double dampingFraction) {
  final omega = 2 * math.pi / response;
  return SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: omega * omega,
    ratio: dampingFraction,
  );
}

abstract final class Springs {
  static final pop = spring(0.35, 0.60); // toggles, chips
  static final settle = spring(0.40, 0.65); // small cards
  static final dial = spring(0.30, 0.70); // numbers
  static final press = spring(0.30, 0.60); // press down and release
  static final enter = spring(0.50, 0.82); // content assembling
}

abstract final class Motion {
  // Three curves, no more. No bounce or elastic curves anywhere.
  static const curve = Cubic(0.23, 1, 0.32, 1); // enter / exit / respond: default
  static const move = Cubic(0.77, 0, 0.175, 1); // element moving on screen
  static const drawer = Cubic(0.32, 0.72, 0, 1); // sheets

  static const press = Duration(milliseconds: 120);
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 200);
  static const slow = Duration(milliseconds: 300);

  static const enter = Duration(milliseconds: 360);
  static const exit = Duration(milliseconds: 250);

  /// The one authored moment per screen (streak flame, rep counted).
  static const reveal = Duration(milliseconds: 700);
  static const stagger = Duration(milliseconds: 50);
  static const maxStaggered = 6;

  static const riseDistance = 8.0;
  static const pressScale = 0.97;
  static const pressScaleIcon = 0.92;
  static const enterScale = 0.95;
}

/// Perception thresholds for waiting.
abstract final class Wait {
  static const loaderDelay = Duration(milliseconds: 300);
  static const loaderMinVisible = Duration(milliseconds: 500);
}
