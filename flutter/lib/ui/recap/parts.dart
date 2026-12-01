// The recap's pieces in Material 3 Expressive (the Android app's
// ui/recap/RecapParts.kt): a screen's colours, the shapes, the type, the art and
// its stand-ins, the motion and the controls. What moves repaints its own area
// only, 20 times a second, and not at all behind another window.
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../recap/colours.dart';
import '../../recap/library.dart';
import '../components.dart' show artworkProvider;
import '../frame_clock.dart';
import '../material.dart';
import '../seen.dart';

// ------------------------------------------------------------ colour and shape

final _themes = <(int, int, int), ThemeData>{};

/// A screen's colours as a Material theme, so its buttons, ripples and tooltips are
/// Material 3's own in the screen's tones.
class RecapSkin extends StatelessWidget {
  const RecapSkin({required this.tones, required this.child, super.key});

  final RecapTones tones;
  final Widget child;

  static ThemeData themeOf(RecapTones t) => _themes.putIfAbsent(
        (t.ground.toARGB32(), t.accent.toARGB32(), t.badge.toARGB32()),
        () => ThemeData(
          fontFamily: 'Inter',
          // The design's own sizes: the desktop's compact density would shrink them.
          visualDensity: VisualDensity.standard,
          colorScheme: ColorScheme.dark(
            primary: t.accent,
            onPrimary: t.onAccent,
            primaryContainer: t.soft,
            onPrimaryContainer: t.onSoft,
            secondary: t.soft,
            onSecondary: t.onSoft,
            secondaryContainer: t.containerHigh,
            onSecondaryContainer: t.text,
            tertiary: t.badge,
            onTertiary: t.onBadge,
            tertiaryContainer: t.badge,
            onTertiaryContainer: t.onBadge,
            surface: t.ground,
            onSurface: Colors.white,
            onSurfaceVariant: t.text,
            surfaceContainerLowest: t.ground,
            surfaceContainerLow: t.container,
            surfaceContainer: t.container,
            surfaceContainerHigh: t.containerHigh,
            surfaceContainerHighest: t.containerHigh,
            outline: t.track,
            outlineVariant: t.track,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Theme(
        data: themeOf(tones),
        child: Builder(
          builder: (context) => DefaultTextStyle(
            style: recapStyle(14, 500, Theme.of(context).colorScheme.onSurface),
            child: IconTheme(data: IconThemeData(color: Theme.of(context).colorScheme.onSurfaceVariant), child: child),
          ),
        ),
      );
}

/// A rounded many-sided "cookie", as Material 3 Expressive draws it.
class CookieBorder extends ShapeBorder {
  const CookieBorder(this.sides, this.depth);

  final int sides;

  /// How far the dips go in, as a share of the radius.
  final double depth;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final radius = rect.shortestSide / 2;
    final path = Path();
    const steps = 180;
    for (var i = 0; i <= steps; i++) {
      final t = 2 * pi * i / steps;
      final r = radius * (1 - depth / 2 + depth / 2 * cos(sides * t));
      final at = rect.center + Offset(r * sin(t), -r * cos(t));
      if (i == 0) {
        path.moveTo(at.dx, at.dy);
      } else {
        path.lineTo(at.dx, at.dy);
      }
    }
    return path..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) => this;

  @override
  bool operator ==(Object other) => other is CookieBorder && other.sides == sides && other.depth == depth;

  @override
  int get hashCode => Object.hash(sides, depth);
}

abstract final class RecapShapes {
  static const ShapeBorder cookie = CookieBorder(9, 0.13);
  static const ShapeBorder badge = CookieBorder(12, 0.1);
  static const ShapeBorder round = StadiumBorder();
  static ShapeBorder soft(double radius) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
}

// ------------------------------------------------------------ type

TextStyle recapStyle(double size, int weight, Color color, {double height = 1.3, double spacing = 0}) => TextStyle(
      fontFamily: 'Inter',
      fontSize: size,
      height: height,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: spacing,
      fontWeight: FontWeight.values[(weight ~/ 100 - 1).clamp(0, 8).toInt()],
      fontVariations: [FontVariation('wght', weight.toDouble())],
      color: color,
    );

/// Latin, Greek and Cyrillic take tight lines and spacing; other scripts need room
/// and no spacing.
bool tightScript(String text) => text.runes.every((c) => c < 0x0590 || (c >= 0x1E00 && c < 0x2C00));

/// Which way a name reads: by its first letter of either kind.
TextDirection directionOf(String text) {
  for (final c in text.runes) {
    if ((c >= 0x0590 && c <= 0x08FF) || (c >= 0xFB1D && c <= 0xFDFF) || (c >= 0xFE70 && c <= 0xFEFF)) {
      return TextDirection.rtl;
    }
    final latin = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0xC0 && c < 0x0590);
    if (latin || (c >= 0x0900 && c < 0x2000) || c >= 0x3040) return TextDirection.ltr;
  }
  return TextDirection.ltr;
}

/// Plain words at the person's text size, wrapping as far as they need.
class Words extends StatelessWidget {
  const Words(this.text, this.size, this.weight, {this.color, this.align = TextAlign.left, this.direction, super.key});

  final String text;
  final double size;
  final int weight;
  final Color? color;
  final TextAlign align;

  /// Null: by the words themselves.
  final TextDirection? direction;

  @override
  Widget build(BuildContext context) => Text(
        text,
        textAlign: align,
        textDirection: direction ?? directionOf(text),
        style: recapStyle(
          size,
          weight,
          color ?? Theme.of(context).colorScheme.onSurfaceVariant,
          height: tightScript(text) ? 1.3 : 1.45,
        ),
      );
}

/// Whether any line but the last stops inside a word.
bool breaksAWord(String text, List<int> lineEnds) {
  bool inWord(int at) {
    final c = text.codeUnitAt(at);
    // Scripts that may break between any two characters.
    if ((c >= 0x0E00 && c <= 0x0EFF) || (c >= 0x1000 && c <= 0x109F) || (c >= 0x1780 && c <= 0x17FF)) return false;
    if (c >= 0x2E80 && c <= 0x9FFF) return false;
    if (c >= 0xAC00 && c <= 0xD7FF) return false;
    return !RegExp(r'[\s\-\u2010-\u2015/.,;:!?()\[\]{}&+|]').hasMatch(text[at]);
  }

  for (var i = 0; i < lineEnds.length - 1; i++) {
    final end = lineEnds[i];
    if (end > 0 && end < text.length && inWord(end - 1) && inWord(end)) return true;
  }
  return false;
}

/// Big words: set at [size], made smaller until no word is cut in two and they fit
/// [maxLines] (never below [smallest]), and then wrapped over as many lines as they
/// need, so a long name is never cut off. [oneLine] shrinks a number until it fits
/// across; [preferOneLine] keeps a short name on one line if a little smaller does
/// it. They grow with the person's text size only to 1.3: they are huge already.
class Headline extends StatelessWidget {
  const Headline(
    this.text,
    this.size, {
    this.color,
    this.maxLines = 3,
    this.smallest = 24,
    this.oneLine = false,
    this.preferOneLine = false,
    this.centred = false,
    this.heading = false,
    this.fixed = false,
    super.key,
  });

  final String text;
  final double size;
  final Color? color;
  final int maxLines;
  final double smallest;
  final bool oneLine;
  final bool preferOneLine;
  final bool centred;
  final bool heading;

  /// Words inside a shape keep their design size.
  final bool fixed;

  static const _scaleMax = 1.3;
  static const _step = 0.94;

  /// A name stays on one line if that takes no less than this share of its size.
  static const _oneLineFrom = 0.72;

  @override
  Widget build(BuildContext context) {
    final scale = fixed ? 1.0 : min(_scaleMax, MediaQuery.textScalerOf(context).scale(100) / 100);
    final latin = tightScript(text);
    // Other scripts' letters look larger at the same size and need taller lines.
    final big = (latin ? size : size * 0.82) * scale;
    final small = min(big, smallest * scale);
    final tracking = !latin ? 0.0 : (size >= 80 ? -0.05 : (size >= 40 ? -0.035 : -0.015));
    final ink = color ?? Theme.of(context).colorScheme.onSurface;
    final direction = directionOf(text);
    TextStyle at(double s) => recapStyle(s, 900, ink, height: latin ? 1.06 : 1.35, spacing: tracking * s);
    final align = centred ? TextAlign.center : TextAlign.left;

    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      var chosen = big;
      var wraps = !oneLine;
      if (width.isFinite) {
        final painter = TextPainter(textDirection: direction, textAlign: align);
        bool across(double s) {
          painter
            ..text = TextSpan(text: text, style: at(s))
            ..layout();
          return painter.width <= width;
        }

        var found = false;
        if (preferOneLine) {
          for (var s = big; s >= big * _oneLineFrom; s *= _step) {
            if (across(s)) {
              chosen = s;
              wraps = false;
              found = true;
              break;
            }
          }
        }
        if (!found) {
          final floor = oneLine ? 16.0 : small;
          var s = big;
          while (true) {
            bool fits;
            if (oneLine) {
              fits = across(s);
            } else {
              painter
                ..text = TextSpan(text: text, style: at(s))
                ..layout(maxWidth: width);
              final lines = painter.computeLineMetrics().length;
              final ends = <int>[];
              var from = 0;
              while (from < text.length && ends.length <= lines) {
                final end = painter.getLineBoundary(TextPosition(offset: from)).end;
                if (end <= from) break;
                ends.add(end);
                from = end;
                // The space a line broke at belongs to neither.
                while (from < text.length && text[from] == ' ') {
                  from++;
                }
              }
              fits = lines <= maxLines && !breaksAWord(text, ends);
            }
            if (fits || s <= floor) break;
            s = max(floor, s * _step);
          }
          chosen = s;
        }
        painter.dispose();
      }
      final words = Text(
        text,
        style: at(chosen),
        textAlign: align,
        textDirection: direction,
        softWrap: wraps,
        textScaler: TextScaler.noScaling,
      );
      final placed = centred ? SizedBox(width: double.infinity, child: words) : words;
      return heading ? Semantics(header: true, child: placed) : placed;
    });
  }
}

// ------------------------------------------------------------ art

/// A picture in [shape], cropped to fill it. With none (no art, or offline), shapes
/// in the screen's colours stand in, one of four by [variant].
class RecapPicture extends StatelessWidget {
  const RecapPicture(this.image, {this.shape = const RoundedRectangleBorder(), this.variant = 0, this.label, super.key});

  final RecapImage? image;
  final ShapeBorder shape;
  final int variant;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stand = CustomPaint(
      key: const Key('recap-stand-in'),
      painter: ShapeArtPainter(variant, scheme.surfaceContainerHigh, scheme.primary, scheme.tertiary, scheme.onPrimary),
      child: const SizedBox.expand(),
    );
    final picture = image;
    final child = picture == null
        ? stand
        : Image(
            image: recapProvider(picture),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => stand,
            frameBuilder: (context, shown, frame, sync) => sync || frame != null ? shown : stand,
          );
    final clipped = ClipPath(clipper: ShapeBorderClipper(shape: shape), child: child);
    final said = label;
    return said == null ? ExcludeSemantics(child: clipped) : Semantics(container: true, image: true, label: said, child: clipped);
  }
}

ImageProvider recapProvider(RecapImage image) => ResizeImage(FileImage(image.file), width: image.px);

/// Stand-in art: a few large shapes in the screen's colours.
class ShapeArtPainter extends CustomPainter {
  const ShapeArtPainter(this.variant, this.ground, this.accent, this.badge, this.deep);

  final int variant;
  final Color ground;
  final Color accent;
  final Color badge;
  final Color deep;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final d = size.longestSide;
    final fill = Paint()..isAntiAlias = true;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, fill..color = ground);
    switch (variant % 4) {
      case 0:
        canvas.drawCircle(Offset(w * 0.72, h * 0.28), d * 0.38, fill..color = accent);
        final wave = Path()
          ..moveTo(0, h * 0.76)
          ..cubicTo(w * 0.35, h * 0.45, w * 0.65, h * 0.9, w, h * 0.68)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(wave, fill..color = deep);
      case 1:
        canvas
          ..drawCircle(Offset(w * 0.34, h * 0.66), d * 0.36, fill..color = accent)
          ..drawCircle(Offset(w * 0.34, h * 0.66), d * 0.13, fill..color = deep);
      case 2:
        final peak = Path()
          ..moveTo(-w * 0.05, h)
          ..lineTo(w * 0.52, h * 0.16)
          ..lineTo(w * 1.05, h)
          ..close();
        canvas
          ..drawPath(peak, fill..color = accent)
          ..drawCircle(Offset(w * 0.52, h * 0.66), d * 0.13, fill..color = badge);
      default:
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), d * 0.3, fill..color = badge);
        for (var k = 0; k < 3; k++) {
          final y = h * (0.68 + k * 0.11);
          final line = Path();
          for (var i = 0; i <= 24; i++) {
            final x = w * i / 24;
            final at = y + h * 0.025 * sin(2 * pi * i / 12 + k);
            if (i == 0) {
              line.moveTo(x, at);
            } else {
              line.lineTo(x, at);
            }
          }
          line
            ..lineTo(w, h)
            ..lineTo(0, h)
            ..close();
          canvas.drawPath(line, fill..color = k.isEven ? deep : accent);
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ShapeArtPainter old) =>
      old.variant != variant || old.ground != ground || old.accent != accent || old.badge != badge || old.deep != deep;
}

/// A song's cover: the loaded picture, else the library's (loaded as the row
/// appears), over the stand-in shapes.
class RecapCover extends ConsumerWidget {
  const RecapCover({required this.pictures, required this.songKey, required this.song, required this.size, required this.radius, this.variant = 0, super.key});

  final RecapPictures pictures;
  final String songKey;
  final Song? song;
  final double size;
  final double radius;
  final int variant;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var image = pictures.songs[songKey];
    final id = song?.id;
    if (image == null && id != null) {
      final file = ref.watch(artworkProvider((of: ArtworkOf.song, id: id, px: 96))).value;
      if (file != null) image = RecapImage(file, 96);
    }
    return SizedBox.square(
      dimension: size,
      child: RecapPicture(image, shape: RecapShapes.soft(radius), variant: variant),
    );
  }
}

// ------------------------------------------------------------ motion

/// A spring that overshoots a little and settles.
class _Spring extends Curve {
  const _Spring();

  @override
  double transformInternal(double t) => 1 - exp(-7 * t) * cos(7 * t);
}

/// A piece's entrance, [after] milliseconds into its screen: it grows and rises
/// into place. [still] (motion off): it is simply there.
class Entrance extends StatefulWidget {
  const Entrance({required this.still, required this.child, this.after = 0, this.from = 0.86, this.rise = 24, super.key});

  final bool still;
  final Widget child;
  final int after;
  final double from;
  final double rise;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  static const _length = 550;

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: Duration(milliseconds: widget.after + _length));
  late final double _begin = widget.after / (widget.after + _length);
  late final Animation<double> _grow = CurvedAnimation(parent: _controller, curve: Interval(_begin, 1, curve: const _Spring()));
  late final Animation<double> _show =
      CurvedAnimation(parent: _controller, curve: Interval(_begin, min(1, _begin + 0.4), curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    if (widget.still) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(Entrance old) {
    super.didUpdateWidget(old);
    if (widget.still && !_controller.isCompleted) _controller.value = 1;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _show,
        child: AnimatedBuilder(
          animation: _grow,
          child: widget.child,
          builder: (context, child) {
            final v = _grow.value;
            final scale = widget.from + (1 - widget.from) * v;
            return Transform.translate(
              offset: Offset(0, (1 - v) * widget.rise),
              child: Transform.scale(scale: scale, child: child),
            );
          },
        ),
      );
}

/// The welcome's slow motion: a shape that turns, or bobs up and down over
/// [bob] milliseconds. The picture itself is drawn once.
class Drift extends StatefulWidget {
  const Drift({required this.still, required this.child, this.bob, super.key});

  final bool still;
  final Widget child;

  /// Null: it turns, once in 40 s.
  final int? bob;

  @override
  State<Drift> createState() => DriftState();
}

class DriftState extends State<Drift> with Seen {
  final _time = ValueNotifier(0);

  /// Whether it is drawing frames of its own (for tests).
  bool moving = false;

  void _tick() => _time.value += FrameClock.frame.inMilliseconds;

  @override
  void seenChanged() {
    final run = !widget.still && front;
    if (run == moving) return;
    moving = run;
    if (run) {
      FrameClock.add(_tick);
    } else {
      FrameClock.remove(_tick);
    }
  }

  @override
  void didUpdateWidget(Drift old) {
    super.didUpdateWidget(old);
    seenChanged();
  }

  @override
  void dispose() {
    FrameClock.remove(_tick);
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: _time,
        child: RepaintBoundary(child: widget.child),
        builder: (context, ms, child) {
          if (widget.still) return child!;
          final bob = widget.bob;
          if (bob == null) return Transform.rotate(angle: 2 * pi * (ms % 40000) / 40000, child: child);
          return Transform.translate(offset: Offset(0, -7 * (1 - cos(pi * ms / bob))), child: child);
        },
      );
}

// ------------------------------------------------------------ progress

/// A wavy line from [from] to [to].
void _wave(Canvas canvas, double from, double to, double y, double amplitude, double length, double phase, Paint paint) {
  if (to - from < 0.5) {
    canvas.drawCircle(Offset(from, y), paint.strokeWidth / 2, Paint()..color = paint.color);
    return;
  }
  final path = Path();
  for (var x = from;; x += 1.5) {
    final at = min(x, to);
    final dy = y + amplitude * sin((at - phase) / length * 2 * pi);
    if (x == from) {
      path.moveTo(at, dy);
    } else {
      path.lineTo(at, dy);
    }
    if (at >= to) break;
  }
  canvas.drawPath(path, paint);
}

Paint _stroke(Color color) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = 4
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

/// How far the current screen's time has run, and where its wave is.
typedef StoryFrame = ({double progress, double phase});

/// The story's progress: a bar per screen, the current one wavy and wider.
class SegmentsPainter extends CustomPainter {
  SegmentsPainter({required this.count, required this.current, required this.frame, required this.accent, required this.track})
      : super(repaint: frame);

  final int count;
  final int current;

  /// Null: the current bar is full (a screen on its way out).
  final ValueListenable<StoryFrame>? frame;
  final Color accent;
  final Color track;

  static const gap = 6.0;
  static const _wide = 2.4;

  @override
  void paint(Canvas canvas, Size size) {
    if (count <= 0) return;
    final unit = max(0.0, size.width - gap * (count - 1)) / (count - 1 + _wide);
    final y = size.height / 2;
    var x = 0.0;
    for (var i = 0; i < count; i++) {
      final w = i == current ? unit * _wide : unit;
      final from = x + 2;
      final to = max(from, x + w - 2);
      if (i == current) {
        final now = frame?.value ?? (progress: 1.0, phase: 0.0);
        final head = from + (to - from) * now.progress.clamp(0.0, 1.0);
        final rest = head + 8;
        if (rest < to) canvas.drawLine(Offset(rest, y), Offset(to, y), _stroke(track));
        _wave(canvas, from, head, y, 3, 18, now.phase, _stroke(accent));
      } else {
        canvas.drawLine(Offset(from, y), Offset(to, y), _stroke(i < current ? accent : track));
      }
      x += w + gap;
    }
  }

  @override
  bool shouldRepaint(SegmentsPainter old) =>
      old.count != count || old.current != current || old.frame != frame || old.accent != accent || old.track != track;
}

/// The wavy line under the playing song, filling as the snippet goes.
class SnippetWavePainter extends CustomPainter {
  SnippetWavePainter({required this.progress, required this.playing, required this.still, required this.accent, required this.track})
      : super(repaint: progress);

  final ValueListenable<double> progress;
  final bool playing;
  final bool still;
  final Color accent;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    const from = 2.0;
    final to = max(from, size.width - 2);
    final p = progress.value.clamp(0.0, 1.0);
    final head = from + (to - from) * p;
    final rest = head + (p > 0 ? 8 : 0);
    if (rest < to) canvas.drawLine(Offset(rest, y), Offset(to, y), _stroke(track));
    if (p > 0) _wave(canvas, from, head, y, playing ? 3 : 0, 24, still ? 0 : p * 288, _stroke(accent));
  }

  @override
  bool shouldRepaint(SnippetWavePainter old) =>
      old.playing != playing || old.still != still || old.accent != accent || old.track != track || old.progress != progress;
}

// ------------------------------------------------------------ controls

/// A single large button that squares off while pressed.
class RecapPill extends StatelessWidget {
  const RecapPill(this.label, this.onPressed, {this.container, this.content, this.icon, this.height = 56, this.minWidth = 144, super.key});

  final String label;
  final VoidCallback? onPressed;
  final Color? container;
  final Color? content;
  final IconData? icon;
  final double height;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final grow = (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(1.0, 1.4).toDouble();
    final ink = content ?? scheme.onPrimary;
    return FilledButton(
      onPressed: onPressed,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(container ?? scheme.primary),
        foregroundColor: WidgetStatePropertyAll(ink),
        iconColor: WidgetStatePropertyAll(ink),
        minimumSize: WidgetStatePropertyAll(Size(minWidth, height * grow)),
        padding: WidgetStatePropertyAll(EdgeInsets.fromLTRB(icon != null ? 24 : 28, 8, 30, 8)),
        textStyle: WidgetStatePropertyAll(recapStyle(17, 800, ink, height: 1.25)),
        shape: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed)
              ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))
              : const StadiumBorder(),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 24), const SizedBox(width: 10)],
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ],
      ),
    );
  }
}

/// One button of a connected group: words, or an icon with [tooltip].
@immutable
class GroupButton {
  const GroupButton({
    required this.container,
    required this.content,
    required this.onPressed,
    this.label,
    this.icon,
    this.tooltip,
    this.weight = 1,
  });

  final String? label;
  final IconData? icon;
  final String? tooltip;
  final Color container;
  final Color content;
  final double weight;
  final VoidCallback? onPressed;
}

/// A connected button group; with large text each labelled button takes a row of its
/// own, unless [oneRow] keeps them together (a short window).
class RecapGroup extends StatelessWidget {
  const RecapGroup(this.buttons, {this.oneRow = false, super.key});

  final List<GroupButton> buttons;
  final bool oneRow;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
    if (scale < 1.4 || oneRow) return _row(buttons, height);
    final icons = buttons.where((b) => b.label == null).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final b in buttons.where((b) => b.label != null))
          Padding(padding: const EdgeInsets.only(bottom: 4), child: _row([b], height * min(scale, 1.6))),
        if (icons.isNotEmpty) _row(icons, height),
      ],
    );
  }

  Widget _row(List<GroupButton> row, double tall) => SizedBox(
        height: tall,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, b) in row.indexed) ...[
              if (i > 0) const SizedBox(width: 3),
              Expanded(flex: (b.weight * 100).round(), child: _button(b, first: i == 0, last: i == row.length - 1)),
            ],
          ],
        ),
      );

  Widget _button(GroupButton b, {required bool first, required bool last}) {
    const outer = Radius.circular(32);
    const inner = Radius.circular(8);
    final label = b.label;
    // A button that cannot be pressed yet says so faintly.
    final ink = b.onPressed == null ? b.content.withValues(alpha: 0.5) : b.content;
    final button = FilledButton(
      onPressed: b.onPressed,
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(b.container),
        foregroundColor: WidgetStatePropertyAll(ink),
        iconColor: WidgetStatePropertyAll(ink),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
        textStyle: WidgetStatePropertyAll(recapStyle(17, 800, ink, height: 1.25)),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: states.contains(WidgetState.pressed)
                ? BorderRadius.circular(14)
                : BorderRadius.horizontal(left: first ? outer : inner, right: last ? outer : inner),
          ),
        ),
      ),
      child: label != null
          ? FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false))
          : Icon(b.icon, size: 26, semanticLabel: b.tooltip),
    );
    final tip = b.tooltip;
    return tip == null ? button : Tooltip(message: tip, excludeFromSemantics: true, child: button);
  }
}

/// A square play button with round corners that grow rounder when pressed.
class SquirclePlay extends StatelessWidget {
  const SquirclePlay({required this.playing, required this.title, required this.size, required this.radius, required this.onPressed, super.key});

  final bool playing;
  final String title;
  final double size;
  final double radius;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: Tooltip(
        message: playing ? 'Pause' : 'Play $title',
        child: FilledButton(
          onPressed: onPressed,
          style: ButtonStyle(
            backgroundColor: WidgetStatePropertyAll(scheme.primary),
            foregroundColor: WidgetStatePropertyAll(scheme.onPrimary),
            iconColor: WidgetStatePropertyAll(scheme.onPrimary),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            minimumSize: WidgetStatePropertyAll(Size.square(size)),
            shape: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.pressed)
                  ? const CircleBorder()
                  : RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
            ),
          ),
          child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: size * 0.46),
        ),
      ),
    );
  }
}

/// One row of a grouped list: the group's outer corners are large, the ones between
/// rows small.
class RecapRow extends StatelessWidget {
  const RecapRow({required this.first, required this.last, required this.child, this.selected = false, this.height = 68, this.onTap, super.key});

  final bool first;
  final bool last;
  final bool selected;
  final double height;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const big = Radius.circular(28);
    const little = Radius.circular(8);
    final radius = BorderRadius.vertical(top: first ? big : little, bottom: last ? big : little);
    return Material(
      color: selected ? scheme.secondaryContainer : scheme.surfaceContainer,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: child),
          ),
        ),
      ),
    );
  }
}

/// A fact about the screen's subject; the corners differ from chip to chip.
class RecapChip extends StatelessWidget {
  const RecapChip(this.text, this.index, {super.key});

  final String text;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(index.isEven ? 12 : 18),
      ),
      child: Center(widthFactor: 1, heightFactor: 1, child: Words(text, 15, 700, color: scheme.onSecondaryContainer)),
    );
  }
}

// ------------------------------------------------------------ layout

/// A picture and words in [height]: the words are measured first and the picture gets
/// what they leave, between [smallest] and [largest]. With more words than room it
/// all grows past [height] (and scrolls), so nothing is cut off. [artFirst] puts the
/// picture above; [wordsAtFoot] keeps the words at the foot of the room; with [fill]
/// false it is only as tall as what it holds. An [overlay] hangs [overlayDrop] below
/// the picture's foot, [overlayInset] from its right, where it can be clicked.
class ArtGivesWay extends MultiChildRenderObjectWidget {
  ArtGivesWay({
    required this.height,
    required this.smallest,
    required this.largest,
    required Widget art,
    required Widget words,
    Widget? overlay,
    this.artFirst = true,
    this.wordsAtFoot = false,
    this.fill = true,
    this.overlayInset = 0,
    this.overlayDrop = 0,
    super.key,
  }) : super(children: [words, art, ?overlay]);

  final double height;
  final double smallest;
  final double largest;
  final bool artFirst;
  final bool wordsAtFoot;
  final bool fill;
  final double overlayInset;
  final double overlayDrop;

  @override
  RenderArtGivesWay createRenderObject(BuildContext context) => RenderArtGivesWay(this);

  @override
  void updateRenderObject(BuildContext context, RenderArtGivesWay renderObject) => renderObject.rule = this;
}

class _Place extends ContainerBoxParentData<RenderBox> {}

class RenderArtGivesWay extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _Place>, RenderBoxContainerDefaultsMixin<RenderBox, _Place> {
  RenderArtGivesWay(this._rule);

  ArtGivesWay _rule;

  set rule(ArtGivesWay value) {
    _rule = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _Place) child.parentData = _Place();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final words = firstChild!;
    final art = childAfter(words)!;
    final overlay = childAfter(art);
    words.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final room = (_rule.height - words.size.height).clamp(_rule.smallest, max(_rule.smallest, _rule.largest)).toDouble();
    art.layout(BoxConstraints(minWidth: width, maxWidth: width, maxHeight: room), parentUsesSize: true);
    final total = max(_rule.fill ? _rule.height : 0.0, art.size.height + words.size.height);
    final artTop = _rule.artFirst ? 0.0 : words.size.height;
    (art.parentData! as _Place).offset = Offset(0, artTop);
    (words.parentData! as _Place).offset = Offset(
      0,
      !_rule.artFirst ? 0 : (_rule.wordsAtFoot ? total - words.size.height : art.size.height),
    );
    if (overlay != null) {
      overlay.layout(const BoxConstraints(), parentUsesSize: true);
      (overlay.parentData! as _Place).offset = Offset(
        width - _rule.overlayInset - overlay.size.width,
        artTop + art.size.height - overlay.size.height + _rule.overlayDrop,
      );
    }
    size = constraints.constrain(Size(width, total));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);
}
