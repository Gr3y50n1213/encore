import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What this system's runner can do with its window and its taskbar.
@immutable
class WindowFeatures {
  const WindowFeatures({
    this.frame = false,
    this.mini = false,
    this.taskbar = false,
    this.tray = false,
    this.hello = false,
    this.chooser = false,
  });

  factory WindowFeatures.from(Object? answer) {
    final map = answer is Map ? answer : const <Object?, Object?>{};
    bool has(String name) => map[name] == true;
    return WindowFeatures(
      frame: has('frame'),
      mini: has('mini'),
      taskbar: has('taskbar'),
      tray: has('tray'),
      hello: has('hello'),
      chooser: has('chooser'),
    );
  }

  /// The app draws the title bar (Windows).
  final bool frame;

  /// A small window that stays on top.
  final bool mini;

  /// Buttons under the taskbar picture, progress on its button and a Jump List.
  final bool taskbar;

  /// An icon in the notification area.
  final bool tray;

  /// Windows Hello is set up for this account.
  final bool hello;

  /// The system's file chooser.
  final bool chooser;

  WindowFeatures withHello(bool there) => WindowFeatures(
        frame: frame,
        mini: mini,
        taskbar: taskbar,
        tray: tray,
        hello: there,
        chooser: chooser,
      );
}

/// A line of the Jump List: what it says and the command it sends.
typedef JumpTask = ({String title, String command});

/// What Flutter can't ask of a desktop window itself. The runners answer
/// (windows/runner, linux/runner); without one (tests) nothing is offered.
class WindowControl {
  static const channel = MethodChannel('encore/window');

  final fullScreen = ValueNotifier(false);
  final features = ValueNotifier(const WindowFeatures());
  final maximized = ValueNotifier(false);

  /// The pointer is on the maximise button, which Windows itself watches (for Snap
  /// Layouts).
  final maximizeHovered = ValueNotifier(false);

  /// The system's "show animations" is off.
  final animationsOff = ValueNotifier(false);

  /// The mini player has the window.
  final mini = ValueNotifier(false);

  final _commands = StreamController<String>.broadcast();

  /// From the taskbar, the Jump List, the notification area or a second start:
  /// "previous", "playpause", "next", "mix:<id>", "settings", "quit".
  Stream<String> get commands => _commands.stream;

  /// Whether the screen was last asked to stay on.
  bool awake = false;

  Future<void>? _starting;

  /// Asks the runner what it can do, and listens to it. Once.
  Future<void> start() => _starting ??= _start();

  Future<void> _start() async {
    channel.setMethodCallHandler(handle);
    final answer = await _ask<Object>('start');
    if (answer is! Map) return;
    features.value = WindowFeatures.from(answer);
    animationsOff.value = answer['animations'] == false;
    maximized.value = answer['maximized'] == true;
  }

  /// A call from the runner.
  @visibleForTesting
  Future<Object?> handle(MethodCall call) async {
    final value = call.arguments;
    switch (call.method) {
      case 'command' when value is String:
        _commands.add(value);
      case 'maximized' when value is bool:
        maximized.value = value;
      case 'maximizeHover' when value is bool:
        maximizeHovered.value = value;
      case 'animations' when value is bool:
        animationsOff.value = !value;
      case 'hello' when value is bool:
        // Asked once the window is up: Windows answers in its own time.
        features.value = features.value.withHello(value);
    }
    return null;
  }

  Future<void> setFullScreen(bool on) async {
    if (fullScreen.value == on) return;
    fullScreen.value = on;
    await _ask<void>('setFullScreen', on);
  }

  Future<void> toggleFullScreen() => setFullScreen(!fullScreen.value);

  Future<void> setAwake(bool on) async {
    if (awake == on) return;
    awake = on;
    await _ask<void>('setAwake', on);
  }

  Future<void> minimize() => _ask<void>('minimize');
  Future<void> toggleMaximize() => _ask<void>('toggleMaximize');
  Future<void> close() => _ask<void>('close');

  /// Moves the window with the pointer that is down.
  Future<void> startDrag() => _ask<void>('startDrag');

  /// The window's own menu (Restore, Move, Close), at the pointer.
  Future<void> systemMenu() => _ask<void>('systemMenu');

  /// Whether the app's title bar shows, so the runner knows where its buttons are.
  Future<void> setTitleBar(bool shown) async {
    if (!features.value.frame || _titleBar == shown) return;
    _titleBar = shown;
    await _ask<void>('setTitleBar', shown);
  }

  bool? _titleBar;

  Future<void> setMini(bool on, {bool onTop = true}) async {
    if (mini.value == on) return;
    mini.value = on;
    await _ask<void>('setMini', {'on': on, 'onTop': onTop});
  }

  Future<void> setOnTop(bool on) => _ask<void>('setOnTop', on);

  /// Progress on the taskbar button, 0 to 1; null takes it away.
  Future<void> setProgress(double? value) => _ask<void>('setProgress', value ?? -1.0);

  /// What the taskbar's buttons and the notification area's menu show.
  Future<void> setPlayback({required bool song, required bool playing, required String title}) =>
      _ask<void>('setPlayback', {'song': song, 'playing': playing, 'title': title});

  Future<void> setJumpList(List<JumpTask> tasks) => _ask<void>('setJumpList', [
        for (final t in tasks) {'title': t.title, 'command': t.command},
      ]);

  Future<void> setTray(bool on) => _ask<void>('setTray', on);

  /// Windows Hello's own prompt. True when the person passed it.
  Future<bool> hello(String message) async => await _ask<bool>('hello', message) ?? false;

  /// The system's file chooser; the chosen file's path, or null. `extensions` are
  /// the endings offered ("png"), and `kind` is what they are ("Pictures").
  Future<String?> chooseFile(String title, {required String kind, required List<String> extensions}) =>
      _ask<String>('chooseFile', {'title': title, 'kind': kind, 'extensions': extensions.join(';')});

  /// The system's "save as" box, offering [name]; the path to write, or null. It
  /// asks before a file there is replaced. Offered where [WindowFeatures.chooser].
  Future<String?> saveFile(String title, {required String name, required String kind, required String extension}) =>
      _ask<String>('saveFile', {'title': title, 'name': name, 'kind': kind, 'extensions': extension});

  /// What the runner knows of the power: `saver`, and on Windows `pluggedIn`
  /// (power.dart). Null without a runner.
  Future<Map<Object?, Object?>?> power() async {
    final answer = await _ask<Object>('power');
    return answer is Map ? answer : null;
  }

  Future<T?> _ask<T>(String method, [Object? argument]) async {
    try {
      return await channel.invokeMethod<T>(method, argument);
    } on MissingPluginException {
      // Widget tests have no runner.
      return null;
    } on PlatformException {
      // The window stays as it is.
      return null;
    }
  }

  void dispose() => unawaited(_commands.close());
}

final windowControlProvider = Provider<WindowControl>((ref) {
  final window = WindowControl();
  ref.onDispose(window.dispose);
  return window;
});
