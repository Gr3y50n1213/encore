import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/encore_theme.dart';
import 'material.dart';

/// A button on a toast: Undo, Add anyway.
class ToastAction {
  const ToastAction(this.label, this.run);

  final String label;
  final VoidCallback run;
}

/// The one line at the foot of the window that says what happened (boards 13 and 43):
/// 6 seconds, with Undo when there is something to take back.
class Toaster {
  /// Given to the app's `MaterialApp`, so a toast shows over every page.
  final messenger = GlobalKey<ScaffoldMessengerState>();

  static const stays = Duration(seconds: 6);

  /// How tall the player bar (and what sits with it) under the pages is, so a
  /// toast floats above it and covers none of its buttons.
  double under = 0;

  void show(String message, {List<ToastAction> actions = const [], Duration duration = stays}) {
    final state = messenger.currentState;
    if (state == null) return;
    final context = state.context;
    final width = MediaQuery.maybeSizeOf(context)?.width ?? 600;
    final side = max(16.0, (width - min(520, max(280, width - 32))) / 2);
    state.clearSnackBars();
    state.showSnackBar(SnackBar(
      key: const Key('toast'),
      behavior: SnackBarBehavior.floating,
      // Above the player bar; a narrow window's bottom bar is below that already.
      margin: EdgeInsets.fromLTRB(side, 0, side, under + 12),
      duration: duration,
      content: Builder(builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        final type = EncoreType.of(context);
        return Row(
          children: [
            Expanded(child: Text(message, style: type.body.copyWith(color: scheme.onInverseSurface))),
            for (final a in actions)
              TextButton(
                onPressed: () {
                  state.hideCurrentSnackBar();
                  a.run();
                },
                child: Text(a.label, style: type.buttonLabel.copyWith(color: scheme.inversePrimary)),
              ),
          ],
        );
      }),
    ));
  }
}

final toastProvider = Provider<Toaster>((ref) => Toaster());
