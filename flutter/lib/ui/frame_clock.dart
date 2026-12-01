import 'dart:async';

/// One clock for the small things that keep moving (the wavy line, gliding names).
/// Their frames fall together, so the window is drawn once per tick instead of once for
/// each of them: on a slow computer every drawn frame costs the whole window.
abstract final class FrameClock {
  /// Twenty frames a second: smooth for a slow wave, at two thirds of the work of thirty.
  static const frame = Duration(milliseconds: 50);

  static final _listeners = <void Function()>[];
  static Timer? _timer;

  static void add(void Function() tick) {
    if (!_listeners.contains(tick)) _listeners.add(tick);
    _timer ??= Timer.periodic(frame, (_) {
      for (final listener in List.of(_listeners)) {
        listener();
      }
    });
  }

  static void remove(void Function() tick) {
    _listeners.remove(tick);
    if (_listeners.isEmpty) {
      _timer?.cancel();
      _timer = null;
    }
  }
}
