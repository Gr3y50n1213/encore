import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What Flutter can't ask of a desktop window itself: filling the screen, and keeping
/// the screen on. The runners answer (windows/runner, linux/runner).
class WindowControl {
  static const channel = MethodChannel('encore/window');

  final fullScreen = ValueNotifier(false);

  /// Whether the screen was last asked to stay on.
  bool awake = false;

  Future<void> setFullScreen(bool on) async {
    if (fullScreen.value == on) return;
    fullScreen.value = on;
    await _ask('setFullScreen', on);
  }

  Future<void> toggleFullScreen() => setFullScreen(!fullScreen.value);

  Future<void> setAwake(bool on) async {
    if (awake == on) return;
    awake = on;
    await _ask('setAwake', on);
  }

  Future<void> _ask(String method, bool on) async {
    try {
      await channel.invokeMethod<void>(method, on);
    } on MissingPluginException {
      // Widget tests have no runner.
    } on PlatformException {
      // The window stays as it is.
    }
  }
}

final windowControlProvider = Provider<WindowControl>((ref) => WindowControl());
