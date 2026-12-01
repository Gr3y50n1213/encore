import 'dart:math';

import 'package:flutter/services.dart';

import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'frame_clock.dart';
import 'material.dart';
import 'seen.dart';

/// The numbers of the wavy line: Material 3 Expressive's wavy progress and its
/// handle, as the Android app draws them, at desktop density.
abstract final class Wave {
  static const stroke = 4.0;
  static const length = 32.0;
  static const height = 3.0;
  static const handleWidth = 4.0;
  static const handleHeight = 18.0;

  /// The clear space on each side of the handle.
  static const gap = 4.0;

  /// How far the handle's clear space reaches from its centre.
  static const reach = handleWidth / 2 + gap;

  /// The wave's height grows from flat over this much of the played line, and
  /// falls back to flat over this much of what is left.
  static const ease = 56.0;

  /// How fast the wave travels, in pixels a second.
  static const speed = 24.0;
}

double _smooth(double t) {
  final v = t.clamp(0.0, 1.0);
  return v * v * (3 - 2 * v);
}

/// Where everything of the line goes at one position. A line is given by the ends of
/// its middle; its round caps reach half a stroke further.
@immutable
class WaveGeometry {
  const WaveGeometry._(this.head, this.played, this.rest, this.stop, this.amplitude);

  factory WaveGeometry.of({required double width, required double height, required double fraction, double waving = 1}) {
    const cap = Wave.stroke / 2;
    final travel = max(0.0, width - 2 * Wave.reach);
    final head = Wave.reach + fraction.clamp(0.0, 1.0) * travel;
    final playedEnd = head - Wave.reach - cap;
    final restStart = head + Wave.reach + cap;
    final restEnd = width - cap;
    final room = max(0.0, (height - Wave.stroke) / 2);
    final eased = min(_smooth((head - Wave.reach) / Wave.ease), _smooth((width - Wave.reach - head) / Wave.ease));
    return WaveGeometry._(
      head,
      // Nothing until a whole round end fits before the handle: no stub.
      playedEnd >= cap ? (cap, playedEnd) : null,
      restEnd >= restStart ? (restStart, restEnd) : null,
      // The track's end dot, while the handle is clear of it.
      restEnd - restStart >= 2 * Wave.stroke ? restEnd : null,
      min(Wave.height, room) * waving.clamp(0.0, 1.0) * eased,
    );
  }

  /// The handle's centre.
  final double head;
  final (double, double)? played;
  final (double, double)? rest;
  final double? stop;

  /// The wave's height from the middle, 0 when flat.
  final double amplitude;

  /// The wave's height at `x`: it leaves the start from the middle of the line, so
  /// its first crest is never cut.
  double offsetAt(double x, double phase) {
    final from = played?.$1 ?? 0;
    final lead = _smooth((x - from) / (Wave.length / 2));
    return amplitude * lead * sin((x - phase) / Wave.length * 2 * pi);
  }
}

/// What one frame of the line shows.
typedef WaveFrame = ({double fraction, double waving, double phase, bool held});

/// The wavy progress line, the same wherever a song's place is shown. The played
/// part waves while the song plays and lies flat when it is paused, loading or being
/// dragged; the wave grows in near the start and settles near the end. It glides
/// between the player's reports, draws only its own area, 20 times a second,
/// and not at all when paused, hidden or with animations off. A click seeks; a drag
/// shows the time under the pointer; the arrow keys move 5 seconds.
class WavyProgress extends StatefulWidget {
  const WavyProgress({required this.player, this.height = 24, super.key});

  final PlayerController player;
  final double height;

  static const frame = FrameClock.frame;

  @override
  State<WavyProgress> createState() => WavyProgressState();
}

class WavyProgressState extends State<WavyProgress> with Seen {
  /// The wave flattens, or rises, over this long.
  static const _settle = 300;

  /// A report this little behind what shows never pulls the line backwards.
  static const _jitterMs = 700;
  static const _stepMs = 5000;

  final _frame = ValueNotifier<WaveFrame>((fraction: 0, waving: 0, phase: 0, held: false));
  bool _ticking = false;
  bool _still = false;
  double _waving = 0;
  double _phase = 0;
  int _shownMs = 0;
  int? _uid;

  /// Where a press or drag is, 0 to 1.
  double? _held;

  /// The words a screen reader has, to build again only when they change.
  String _said = '';

  /// What shows now (for tests).
  WaveFrame get shown => _frame.value;

  /// Whether the line is drawing frames of its own (for tests).
  bool get animating => _ticking;

  PlaybackState get _state => widget.player.state.value;

  double get _target => _state.playing && !_state.loading && _held == null && !_still ? 1 : 0;

  @override
  void initState() {
    super.initState();
    widget.player.state.addListener(_changed);
    // A line that appears mid-song is already waving.
    _waving = _state.playing && !_state.loading ? 1 : 0;
  }

  @override
  void didUpdateWidget(WavyProgress old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) {
      old.player.state.removeListener(_changed);
      widget.player.state.addListener(_changed);
      _changed();
    }
  }

  @override
  void didChangeDependencies() {
    _still = MediaQuery.disableAnimationsOf(context);
    super.didChangeDependencies();
  }

  @override
  void seenChanged() {
    _run();
    _paint();
  }

  @override
  void dispose() {
    widget.player.state.removeListener(_changed);
    FrameClock.remove(_tick);
    _frame.dispose();
    super.dispose();
  }

  void _changed() {
    _run();
    _paint();
    if (mounted && _words(_state.positionMs) != _said) setState(() {});
  }

  /// Frames only while something moves in the window in use; behind another window the
  /// wave stays, still.
  void _run() {
    if (_still || !front) {
      _waving = _target;
    }
    final moving = !_still && front && (_target > 0 || _waving > 0);
    _ticking = moving;
    if (moving) {
      FrameClock.add(_tick);
    } else {
      FrameClock.remove(_tick);
    }
  }

  void _tick() {
    final step = WavyProgress.frame.inMilliseconds / _settle;
    final target = _target;
    _waving = target > _waving ? min(target, _waving + step) : max(target, _waving - step);
    _phase = (_phase + Wave.speed * WavyProgress.frame.inMilliseconds / 1000) % Wave.length;
    _paint();
    if (_target == 0 && _waving == 0) _run();
  }

  /// The place the line shows, in milliseconds.
  int _position() {
    final state = _state;
    final uid = state.current?.uid;
    var at = state.playing && !_still ? widget.player.smoothPositionMs : state.positionMs;
    if (uid == _uid && state.playing && at < _shownMs && _shownMs - at < _jitterMs) at = _shownMs;
    _uid = uid;
    return _shownMs = at;
  }

  void _paint() {
    if (!mounted) return;
    final duration = _state.durationMs;
    final at = _position();
    final fraction = _held ?? (duration <= 0 ? 0.0 : (at / duration).clamp(0.0, 1.0));
    _frame.value = (fraction: fraction, waving: _waving, phase: _phase, held: _held != null);
  }

  String _words(int ms) => '${formatTime(ms)} of ${formatTime(_state.durationMs)}';

  double _fractionAt(double x, double width) {
    final travel = width - 2 * Wave.reach;
    if (travel <= 0) return 0;
    var f = (x - Wave.reach) / travel;
    if (Directionality.of(context) == TextDirection.rtl) f = 1 - f;
    return f.clamp(0.0, 1.0);
  }

  void _hold(double? fraction) {
    setState(() => _held = fraction);
    _run();
    _paint();
  }

  void _release() {
    final f = _held;
    if (f == null) return;
    widget.player.seek((_state.durationMs * f).round());
    _shownMs = _state.positionMs;
    setState(() => _held = null);
    _changed();
  }

  void _step(int by) {
    widget.player.seek(_state.positionMs + by);
    _shownMs = _state.positionMs;
    _changed();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    // With a modifier they are the window's shortcuts.
    if (keys.isControlPressed || keys.isShiftPressed || keys.isAltPressed) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _step(-_stepMs);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _step(_stepMs);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _said = _words(_state.positionMs);
    final duration = _state.durationMs;
    String near(int by) => _words((_state.positionMs + by).clamp(0, max(0, duration)));
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final held = _held;
      return Semantics(
        slider: true,
        label: 'Song position',
        value: _said,
        increasedValue: near(_stepMs),
        decreasedValue: near(-_stepMs),
        onIncrease: () => _step(_stepMs),
        onDecrease: () => _step(-_stepMs),
        child: Focus(
          onKeyEvent: _onKey,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapDown: (d) => _hold(_fractionAt(d.localPosition.dx, width)),
              onTapUp: (_) => _release(),
              onTapCancel: () => _hold(null),
              onHorizontalDragStart: (d) => _hold(_fractionAt(d.localPosition.dx, width)),
              onHorizontalDragUpdate: (d) => _hold(_fractionAt(d.localPosition.dx, width)),
              onHorizontalDragEnd: (_) => _release(),
              onHorizontalDragCancel: () => _hold(null),
              child: SizedBox(
                width: width,
                height: widget.height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          key: const Key('wavy-line'),
                          painter: WavePainter(
                            frame: _frame,
                            played: scheme.primary,
                            rest: scheme.primary.withValues(alpha: 0.24),
                            rtl: rtl,
                          ),
                        ),
                      ),
                    ),
                    if (held != null && duration > 0)
                      Positioned(
                        left: (WaveGeometry.of(width: width, height: widget.height, fraction: rtl ? 1 - held : held).head - 32)
                            .clamp(0.0, max(0.0, width - 64)),
                        bottom: widget.height + 4,
                        width: 64,
                        child: IgnorePointer(
                          child: Center(
                            child: Container(
                              key: const Key('seek-time'),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(8)),
                              child: Text(
                                formatTime((duration * held).round()),
                                maxLines: 1,
                                softWrap: false,
                                style: type.caption.copyWith(color: scheme.onInverseSurface),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class WavePainter extends CustomPainter {
  WavePainter({required this.frame, required this.played, required this.rest, this.rtl = false}) : super(repaint: frame);

  final ValueNotifier<WaveFrame> frame;
  final Color played;
  final Color rest;
  final bool rtl;

  /// The wave is drawn as short straight steps this wide.
  static const _step = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final now = frame.value;
    final g = WaveGeometry.of(width: size.width, height: size.height, fraction: now.fraction, waving: now.waving);
    final y = size.height / 2;
    if (rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final line = Paint()
      ..strokeWidth = Wave.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final dot = Paint()..style = PaintingStyle.fill;
    if (g.rest case (final from, final to)) {
      if (to - from < 0.5) {
        canvas.drawCircle(Offset(to, y), Wave.stroke / 2, dot..color = rest);
      } else {
        canvas.drawLine(Offset(from, y), Offset(to, y), line..color = rest);
      }
    }
    if (g.stop case final x?) canvas.drawCircle(Offset(x, y), Wave.stroke / 2, dot..color = played);
    if (g.played case (final from, final to)) {
      if (to - from < 0.5) {
        canvas.drawCircle(Offset(from, y), Wave.stroke / 2, dot..color = played);
      } else if (g.amplitude < 0.05) {
        canvas.drawLine(Offset(from, y), Offset(to, y), line..color = played);
      } else {
        final path = Path()..moveTo(from, y + g.offsetAt(from, now.phase));
        for (var x = from + _step; x < to; x += _step) {
          path.lineTo(x, y + g.offsetAt(x, now.phase));
        }
        path.lineTo(to, y + g.offsetAt(to, now.phase));
        canvas.drawPath(path, line..color = played);
      }
    }
    // The handle: a tall pill, narrower while it is held.
    final w = now.held ? Wave.handleWidth / 2 : Wave.handleWidth;
    final h = min(Wave.handleHeight, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(g.head, y), width: w, height: h), Radius.circular(w / 2)),
      dot..color = played,
    );
  }

  @override
  bool shouldRepaint(WavePainter old) => old.played != played || old.rest != rest || old.rtl != rtl || old.frame != frame;
}
