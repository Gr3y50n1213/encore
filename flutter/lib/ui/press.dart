// Section 22 of the design plan, as the Android app has it: a second press of Play,
// Previous or Next inside 200 ms is dropped, and what refuses a press shakes.
import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_tokens.dart';

import 'material.dart';

/// Lets one press through, then none for the transport's 200 ms.
class PressGuard {
  Timer? _held;

  void press(VoidCallback action) {
    if (_held?.isActive ?? false) return;
    _held = Timer(Duration(milliseconds: EncoreTokens.motion.timing.transportDebounceMs), () {});
    action();
  }

  void dispose() => _held?.cancel();
}

/// A button of the transport's: `builder` gets the press to give it, guarded. Each
/// button has its own guard, so Next straight after Play still counts.
class Guarded extends StatefulWidget {
  const Guarded({required this.onPressed, required this.builder, super.key});

  final VoidCallback onPressed;
  final Widget Function(BuildContext context, VoidCallback press) builder;

  @override
  State<Guarded> createState() => _GuardedState();
}

class _GuardedState extends State<Guarded> {
  final _guard = PressGuard();

  @override
  void dispose() {
    _guard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, () => _guard.press(widget.onPressed));
}

/// Shakes its child each time [refusals] goes up: 4 px, 3 cycles, 240 ms. Still with
/// Motion off.
class Shake extends StatefulWidget {
  const Shake({required this.refusals, required this.child, super.key});

  final int refusals;
  final Widget child;

  @override
  State<Shake> createState() => _ShakeState();
}

class _ShakeState extends State<Shake> with SingleTickerProviderStateMixin {
  static final _shape = EncoreTokens.motion.blockedActionShake;
  late final AnimationController _run =
      AnimationController(vsync: this, duration: Duration(milliseconds: _shape.durationMs));

  @override
  void didUpdateWidget(Shake old) {
    super.didUpdateWidget(old);
    if (widget.refusals > old.refusals && !MediaQuery.disableAnimationsOf(context)) _run.forward(from: 0);
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _run,
        child: widget.child,
        builder: (context, child) => Transform.translate(
          offset: Offset(_shape.amplitude * sin(_run.value * 2 * pi * _shape.cycles), 0),
          child: child,
        ),
      );
}
