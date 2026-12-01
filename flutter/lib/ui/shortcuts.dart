import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../desktop/window_control.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import 'drag.dart';
import 'material.dart';
import 'sleep_timer.dart';

/// The keyboard's list, as the help dialog shows it.
const shortcutHelp = <(String, String)>[
  ('Space', 'Play or pause'),
  ('Ctrl + Right', 'Next song'),
  ('Ctrl + Left', 'Previous song'),
  ('Shift + Right', 'Forward 10 seconds'),
  ('Shift + Left', 'Back 10 seconds'),
  ('Ctrl + Up', 'Louder'),
  ('Ctrl + Down', 'Quieter'),
  ('Ctrl + M', 'Mute or unmute'),
  ('Ctrl + S', 'Shuffle'),
  ('Ctrl + R', 'Repeat'),
  ('Ctrl + 1 to 4', 'Home, Mixes, Library, Search'),
  ('Ctrl + F', 'Search'),
  ('Ctrl + L', 'Now playing'),
  ('Ctrl + U', 'Queue'),
  ('Ctrl + D', 'Like or unlike the song'),
  ('Ctrl + Y', 'Full-screen lyrics'),
  ('F11', 'Full screen'),
  ('Ctrl + T', 'Sleep timer'),
  ('Ctrl + B', 'Sleep mode'),
  ('Ctrl + Shift + M', 'Mini player'),
  ('Ctrl + Z', 'Undo the last drop or playlist edit'),
  ('Ctrl + A', 'Select every song in the list'),
  ('Ctrl or Shift + click', 'Select songs'),
  ('Shift while dropping', 'Move instead of copy'),
  ('Alt while dropping', 'Add to the end of Up Next'),
  ('Menu key or Shift + F10', "A song's menu"),
  ('Delete', 'Remove from the playlist'),
  ('Esc or Alt + Left', 'Back, or cancel a drag'),
  ('F1', 'This list'),
];

/// Goes up when Search is asked for, so its field takes the keyboard.
class SearchAsked extends Notifier<int> {
  @override
  int build() => 0;

  void ask() => state++;
}

final searchAskedProvider = NotifierProvider<SearchAsked, int>(SearchAsked.new);

/// The window's keyboard shortcuts and the mouse's back button. While a text field
/// has the keyboard, the keys it uses are left to it. The media keys are not here:
/// the system's media controls bring them (SMTC, MPRIS).
class AppShortcuts extends ConsumerStatefulWidget {
  const AppShortcuts({required this.router, required this.child, super.key});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<AppShortcuts> createState() => _AppShortcutsState();
}

class _AppShortcutsState extends ConsumerState<AppShortcuts> {
  static const _step = 10000;
  double _beforeMute = 1;
  bool _helpOpen = false;

  static bool get _typing {
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    return context.widget is EditableText || context.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  String get _path => widget.router.routerDelegate.currentConfiguration.isEmpty
      ? '/'
      : widget.router.routerDelegate.currentConfiguration.last.matchedLocation;

  bool _back() {
    final navigator = widget.router.routerDelegate.navigatorKey.currentState;
    // A dialog or menu closes first.
    if (navigator != null && navigator.canPop()) {
      unawaited(navigator.maybePop());
      return true;
    }
    if (widget.router.canPop()) {
      widget.router.pop();
      return true;
    }
    return false;
  }

  void _toggle(String path) {
    if (_path == path) {
      _back();
    } else if (_path == '/now-playing' && path == '/queue') {
      return;
    } else {
      unawaited(widget.router.push(path));
    }
  }

  bool _timerOpen = false;

  void _sleepTimer() {
    final context = widget.router.routerDelegate.navigatorKey.currentContext;
    if (context == null || _timerOpen) return;
    _timerOpen = true;
    unawaited(showSleepTimer(context).whenComplete(() => _timerOpen = false));
  }

  void _search() {
    widget.router.go('/search');
    ref.read(searchAskedProvider.notifier).ask();
  }

  void _help() {
    final context = widget.router.routerDelegate.navigatorKey.currentContext;
    if (context == null || _helpOpen) return;
    _helpOpen = true;
    unawaited(showShortcutHelp(context).whenComplete(() => _helpOpen = false));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final control = keys.isControlPressed;
    final shift = keys.isShiftPressed;
    final alt = keys.isAltPressed;
    if (keys.isMetaPressed) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;

    // Escape first cancels a drag under way.
    final dragging = ref.read(draggingProvider);
    if (key == LogicalKeyboardKey.escape && dragging.active) {
      dragging.cancel();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.f11) {
      unawaited(ref.read(windowControlProvider).toggleFullScreen());
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.f1) {
      _help();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape || (alt && key == LogicalKeyboardKey.arrowLeft)) {
      return _back() ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (alt) return KeyEventResult.ignored;
    // Nothing else works before a profile is open.
    if (ref.read(appProvider).profileId == null) return KeyEventResult.ignored;
    if (control && shift && key == LogicalKeyboardKey.keyM) {
      if (!repeat && ref.read(windowControlProvider).features.value.mini) _toggle('/mini');
      return KeyEventResult.handled;
    }
    final player = ref.read(playerProvider);
    final state = player.state.value;

    void Function()? action;
    if (control && !shift) {
      if (key == LogicalKeyboardKey.comma) {
        action = () => unawaited(widget.router.push('/settings'));
      } else if (key == LogicalKeyboardKey.keyF || key == LogicalKeyboardKey.keyK) {
        action = _search;
      } else if (key == LogicalKeyboardKey.digit1) {
        action = () => widget.router.go('/home');
      } else if (key == LogicalKeyboardKey.digit2) {
        action = () => widget.router.go('/mixes');
      } else if (key == LogicalKeyboardKey.digit3) {
        action = () => widget.router.go('/library');
      } else if (key == LogicalKeyboardKey.digit4) {
        action = _search;
      } else if (_typing) {
        return KeyEventResult.ignored;
      } else if (key == LogicalKeyboardKey.arrowRight) {
        action = () => player.next(origin: SkipOrigin.keyboard);
      } else if (key == LogicalKeyboardKey.arrowLeft) {
        action = () => player.previous(origin: SkipOrigin.keyboard);
      } else if (key == LogicalKeyboardKey.arrowUp) {
        action = () => player.setVolume(state.volume + 0.05);
      } else if (key == LogicalKeyboardKey.arrowDown) {
        action = () => player.setVolume(state.volume - 0.05);
      } else if (key == LogicalKeyboardKey.keyM) {
        action = () {
          if (state.volume > 0) _beforeMute = state.volume;
          player.setVolume(state.volume > 0 ? 0 : _beforeMute);
        };
      } else if (key == LogicalKeyboardKey.keyS) {
        action = () => player.setShuffle(!(state.queue?.shuffle ?? false));
      } else if (key == LogicalKeyboardKey.keyR) {
        action = player.cycleRepeat;
      } else if (key == LogicalKeyboardKey.keyL) {
        action = () => _toggle('/now-playing');
      } else if (key == LogicalKeyboardKey.keyU) {
        action = () => _toggle('/queue');
      } else if (key == LogicalKeyboardKey.keyY) {
        action = () => _toggle('/lyrics');
      } else if (key == LogicalKeyboardKey.keyB) {
        action = () => _toggle('/sleep');
      } else if (key == LogicalKeyboardKey.keyT) {
        action = _sleepTimer;
      } else if (key == LogicalKeyboardKey.keyZ) {
        action = ref.read(actionsProvider).undoLast;
      } else if (key == LogicalKeyboardKey.keyD) {
        final song = state.current?.song;
        if (song != null) action = () => ref.read(actionsProvider).toggleLiked(song);
      }
    } else if (!control && !_typing) {
      if (!shift && key == LogicalKeyboardKey.space) {
        // Held down, it doesn't flutter between playing and paused.
        action = repeat ? () {} : player.togglePlayPause;
      } else if (shift && key == LogicalKeyboardKey.arrowRight) {
        action = () => player.seekBy(_step);
      } else if (shift && key == LogicalKeyboardKey.arrowLeft) {
        action = () => player.seekBy(-_step);
      }
    }
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        if (event.buttons & kBackMouseButton != 0) _back();
      },
      child: Focus(
        autofocus: true,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: widget.child,
      ),
    );
  }
}

Future<void> showShortcutHelp(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) {
      final type = EncoreType.of(context);
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        title: const Text('Keyboard shortcuts'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (keys, what) in shortcutHelp)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(width: 160, child: Text(keys, style: type.listRowTitle.copyWith(color: scheme.onSurface))),
                        Expanded(child: Text(what, style: type.body.copyWith(color: scheme.onSurfaceVariant))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      );
    },
  );
}
