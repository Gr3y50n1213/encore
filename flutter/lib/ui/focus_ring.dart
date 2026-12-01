import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'material.dart';

/// Board 30, item 2 and section 22: every control the keyboard is on shows a 3 px
/// ring in the primary colour, 3 px clear of it. A click or a touch puts it away.
class FocusRing extends StatefulWidget {
  const FocusRing({required this.child, super.key});

  final Widget child;

  static const width = 3.0;
  static const gap = 3.0;

  @override
  State<FocusRing> createState() => FocusRingState();
}

class FocusRingState extends State<FocusRing> {
  /// The keys that move the keyboard about.
  static final _moving = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  bool _keys = false;
  bool _asked = false;
  Rect? _at;

  /// Where the ring is, in this widget, or null (for tests).
  Rect? get ring => _at;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    FocusManager.instance.addListener(_look);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    FocusManager.instance.removeListener(_look);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && _moving.contains(event.logicalKey)) {
      _keys = true;
      _look();
    }
    // Only watched, never taken.
    return false;
  }

  void _onPointer(PointerEvent event) {
    if (event is! PointerDownEvent || !_keys) return;
    _keys = false;
    _look();
  }

  /// Finds the ring's place after the next frame, and again after each frame drawn
  /// while it shows (a list scrolls under it). It asks for no frames of its own.
  void _look() {
    if (!mounted) return;
    if (!_asked) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _place());
    }
    // Focus changes don't always draw anything by themselves.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _place() {
    _asked = false;
    if (!mounted) return;
    final next = _keys ? _find() : null;
    if (next != _at) setState(() => _at = next);
    if (next != null) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _place());
    }
  }

  Rect? _find() {
    final node = FocusManager.instance.primaryFocus;
    // A scope, or a node that only listens for keys, is no control.
    if (node == null || node is FocusScopeNode || node.skipTraversal || !node.canRequestFocus) return null;
    final box = node.context?.findRenderObject();
    final here = context.findRenderObject();
    if (box is! RenderBox || here is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(box.getTransformTo(here), Offset.zero & box.size);
    // A whole page or pane that can hold the keyboard gets no ring.
    if (rect.width > here.size.width * 0.9 && rect.height > here.size.height * 0.5) return null;
    return rect;
  }

  @override
  Widget build(BuildContext context) {
    final at = _at;
    return Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        widget.child,
        if (at != null)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const Key('focus-ring'),
                painter: _RingPainter(at, Theme.of(context).colorScheme.primary),
              ),
            ),
          ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.at, this.colour);

  final Rect at;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    const out = FocusRing.gap + FocusRing.width / 2;
    final around = at.inflate(out);
    // Round buttons keep a round ring; rows and tiles a rounded one.
    final round = (at.width - at.height).abs() < 6 && at.height <= 80;
    final radius = Radius.circular(round ? around.height / 2 : 14);
    canvas.drawRRect(
      RRect.fromRectAndRadius(around, radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = FocusRing.width
        ..color = colour,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.at != at || old.colour != colour;
}
