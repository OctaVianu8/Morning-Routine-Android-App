import 'dart:typed_data';

import 'pushup_counter.dart';

/// Whether the camera's picture has been too dark for a while.
class LightCheck {
  // shortcut: chosen without measuring; tune on a real phone in a dark room if
  // the hint comes too early or too late.
  static const darkBelow = 50.0;
  static const brightFrom = 65.0;

  /// The camera needs a moment to adjust, and a shadow passes.
  static const after = Duration(seconds: 2);

  DateTime? _since;
  bool _dark = false;
  bool get dark => _dark;

  /// Feed the [brightness] (0 to 255) of one frame.
  bool update(double brightness, {DateTime? now}) {
    now ??= DateTime.now();
    if (brightness >= (_dark ? brightFrom : darkBelow)) {
      _since = null;
      return _dark = false;
    }
    return _dark = _dark || now.difference(_since ??= now) >= after;
  }
}

/// Average of a sample of the pixels: every [stride]th byte of the first
/// [length], from [offset].
double averageBrightness(Uint8List bytes, int length,
    {int offset = 0, int stride = 101}) {
  var sum = 0, n = 0;
  for (var i = offset; i < length && i < bytes.length; i += stride) {
    sum += bytes[i];
    n++;
  }
  return n == 0 ? 255 : sum / n;
}

/// Darkness only matters while it keeps the camera from seeing pushups.
bool tooDark(PushupPhase phase, bool dark) =>
    dark &&
    (phase == PushupPhase.noBody || phase == PushupPhase.notInPosition);

const darkHint = "It's too dark to see you. Can you turn on a light?";

String pushupHint(PushupPhase phase, {required bool dark}) =>
    tooDark(phase, dark)
        ? darkHint
        : switch (phase) {
            PushupPhase.noBody =>
              'Place the phone on the floor and get into frame',
            PushupPhase.notInPosition => 'Get into pushup position',
            PushupPhase.up => 'Go down',
            PushupPhase.down => 'Push up!',
          };
