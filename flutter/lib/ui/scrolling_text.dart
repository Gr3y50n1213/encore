import 'dart:async';
import 'dart:math';

import 'material.dart';
import 'seen.dart';

/// A name in a space of its own: nothing around it moves, whatever it says.
///
/// It shows whole when it fits. When it doesn't and [scroll] is set, it holds at its
/// start for 2 s, glides to its end, holds, glides back and starts again; it moves
/// while [running] (the song plays) or the pointer is on it, and rests at its start
/// otherwise. With animations off, or without [scroll], it is cut off with "…" and
/// the whole name is in a tooltip.
class ScrollingText extends StatelessWidget {
  const ScrollingText(
    this.text, {
    required this.style,
    this.scroll = true,
    this.running = true,
    this.centre = false,
    super.key,
  });

  final String text;
  final TextStyle style;
  final bool scroll;
  final bool running;

  /// A name that fits sits in the middle.
  final bool centre;

  static const hold = Duration(seconds: 2);

  /// Pixels a second: slow enough to read along.
  static const speed = 30.0;

  /// Whether the name's own script reads from the right (Hebrew, Arabic).
  static bool readsFromRight(String text) {
    for (final c in text.runes) {
      if ((c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFF)) return true;
      if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0xC0 && c <= 0x058F) || c >= 0x0900) {
        return false;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final merged = DefaultTextStyle.of(context).style.merge(style);
    final direction = readsFromRight(text) ? TextDirection.rtl : Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final still = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final painter = TextPainter(
        text: TextSpan(text: text, style: merged),
        maxLines: 1,
        textDirection: direction,
        textScaler: scaler,
      )..layout();
      final natural = painter.width.ceilToDouble();
      final height = painter.height.ceilToDouble();
      painter.dispose();
      Widget line({bool cut = false}) => Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: cut ? TextOverflow.ellipsis : TextOverflow.visible,
            textAlign: centre && !cut ? TextAlign.center : TextAlign.start,
            textDirection: direction,
            style: style,
          );
      final fits = natural <= width;
      final Widget child;
      if (fits) {
        // Aligned by the window's direction, whatever the name's script.
        child = Align(
          alignment: centre ? Alignment.center : AlignmentDirectional.centerStart,
          child: line(),
        );
      } else if (!scroll || still) {
        child = Tooltip(message: text, child: Align(alignment: AlignmentDirectional.centerStart, child: line(cut: true)));
      } else {
        child = Marquee(
          key: ValueKey(text),
          overflow: natural - width,
          textWidth: natural,
          running: running,
          fromRight: direction == TextDirection.rtl,
          child: line(),
        );
      }
      return SizedBox(width: width, height: height, child: child);
    });
  }
}

/// A name too long for its space, gliding there and back.
class Marquee extends StatefulWidget {
  const Marquee({
    required this.overflow,
    required this.textWidth,
    required this.running,
    required this.fromRight,
    required this.child,
    super.key,
  });

  final double overflow;
  final double textWidth;
  final bool running;
  final bool fromRight;
  final Widget child;

  @override
  State<Marquee> createState() => MarqueeState();
}

enum _Leg { atStart, forward, atEnd, back }

class MarqueeState extends State<Marquee> with Seen {
  static const _frame = Duration(milliseconds: 33);

  /// How far the name has moved from its start.
  final offset = ValueNotifier<double>(0);
  Timer? _timer;
  _Leg _leg = _Leg.atStart;
  bool _hovered = false;

  bool get _moves => seen && (widget.running || _hovered);

  @override
  void seenChanged() => _sync();

  @override
  void didUpdateWidget(Marquee old) {
    super.didUpdateWidget(old);
    // A narrower or wider space: from the start again.
    if (old.overflow != widget.overflow) _rest();
    _sync();
  }

  void _rest() {
    _timer?.cancel();
    _timer = null;
    _leg = _Leg.atStart;
    offset.value = 0;
  }

  void _sync() {
    if (!_moves) {
      // Called while building: the notifier is only listened to by painting.
      if (_timer != null || offset.value != 0) _rest();
    } else if (_timer == null) {
      _next();
    }
  }

  /// Starts the leg the name is on: a rest is one timer, a glide a frame at a time.
  void _next() {
    _timer?.cancel();
    switch (_leg) {
      case _Leg.atStart || _Leg.atEnd:
        _timer = Timer(ScrollingText.hold, () {
          _leg = _leg == _Leg.atStart ? _Leg.forward : _Leg.back;
          _next();
        });
      case _Leg.forward || _Leg.back:
        _timer = Timer.periodic(_frame, (_) => _step());
    }
  }

  void _step() {
    final forward = _leg == _Leg.forward;
    final by = ScrollingText.speed * _frame.inMilliseconds / 1000;
    final to = forward ? min(widget.overflow, offset.value + by) : max(0.0, offset.value - by);
    offset.value = to;
    if (to == (forward ? widget.overflow : 0.0)) {
      _leg = forward ? _Leg.atEnd : _Leg.atStart;
      _next();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    offset.dispose();
    super.dispose();
  }

  void _hover(bool on) {
    _hovered = on;
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    final side = widget.fromRight ? Alignment.centerRight : Alignment.centerLeft;
    return MouseRegion(
      onEnter: (_) => _hover(true),
      onExit: (_) => _hover(false),
      // Repaints stay inside the name's own space.
      child: RepaintBoundary(
        child: ClipRect(
          child: ValueListenableBuilder<double>(
            valueListenable: offset,
            child: widget.child,
            builder: (context, at, child) {
              final left = widget.fromRight ? widget.overflow - at : at;
              // The edge with more name behind it fades out.
              return ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) {
                  final edge = bounds.width <= 0 ? 0.0 : min(0.25, 16 / bounds.width);
                  const solid = Color(0xFF000000);
                  const clear = Color(0x00000000);
                  return LinearGradient(
                    colors: [left > 0.5 ? clear : solid, solid, solid, left < widget.overflow - 0.5 ? clear : solid],
                    stops: [0, edge, 1 - edge, 1],
                  ).createShader(bounds);
                },
                child: OverflowBox(
                  alignment: side,
                  minWidth: widget.textWidth,
                  maxWidth: widget.textWidth,
                  child: Transform.translate(offset: Offset(widget.fromRight ? at : -at, 0), child: child),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
