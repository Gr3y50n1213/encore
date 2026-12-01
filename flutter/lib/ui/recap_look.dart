// The recap's four design packs (board 40), as the Android app draws them
// (ui/recap/RecapLook.kt and recap/RecapColours.kt): each fits the year's colours to
// its grounds, checks that text reads on them, and has its own type and shapes.
import 'dart:async';
import 'dart:math';

import 'material.dart';
import 'seen.dart';

/// The four launch packs. A pack this app doesn't know draws Editorial and says so.
enum RecapPack {
  editorial,
  tide,
  bloom,
  glass;

  static RecapPack? of(String? id) => values.where((p) => p.name == id).firstOrNull;
}

/// A card's ground (board 39): Editorial's spot colour, paper, a second paper and
/// ink; the other packs read them as moods.
enum GroundKind { spot, paper, paper2, ink }

/// One card's colours.
@immutable
class Ground {
  const Ground(this.kind, this.top, this.bottom, this.text, this.accentText, this.accent, this.shapes);

  final GroundKind kind;
  final Color top;
  final Color bottom;
  final Color text;
  final Color accentText;
  final Color accent;

  /// The pack's chart and cover colours for this card, most prominent first.
  final List<Color> shapes;
}

/// Colour arithmetic: board 40, item 9, every pack passes a 4.5 to 1 text check.
abstract final class RecapColour {
  static const minContrast = 4.5;
  static const white = Color(0xFFFFFFFF);

  static Color? hex(String? s) {
    final t = s?.trim().replaceFirst('#', '');
    final v = t == null || t.length != 6 ? null : int.tryParse(t, radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }

  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
  }

  static double lightness(Color c) => HSLColor.fromColor(c).lightness;
  static double saturation(Color c) => HSLColor.fromColor(c).saturation;
  static Color withLightness(Color c, double l) => HSLColor.fromColor(c).withLightness(l.clamp(0.0, 1.0)).toColor();
  static Color withSaturation(Color c, double s) => HSLColor.fromColor(c).withSaturation(s.clamp(0.0, 1.0)).toColor();

  /// `c` darkened or lightened in small steps until `ok` holds, keeping its hue;
  /// null when it would have to pass `limit`.
  static Color? fit(Color c, {required bool darker, required double limit, required bool Function(Color) ok}) {
    final hsl = HSLColor.fromColor(c);
    var l = hsl.lightness;
    for (var step = 0; step <= 100; step++) {
      final x = hsl.withLightness(l.clamp(0.0, 1.0)).toColor();
      if (ok(x)) return x;
      l += darker ? -0.01 : 0.01;
      if (darker ? l < limit : l > limit) return null;
    }
    return null;
  }

  static Color? darkForWhite(Color c) =>
      fit(c, darker: true, limit: 0.04, ok: (x) => contrast(x, white) >= minContrast);

  static Color? lightForInk(Color c, Color ink, [double limit = 0.9]) =>
      fit(c, darker: false, limit: limit, ok: (x) => contrast(x, ink) >= minContrast);
}

/// A pack fitted to one year's colours.
class RecapLook {
  factory RecapLook(String? packId, List<String> palette) {
    final known = RecapPack.of(packId);
    return RecapLook._(
      known ?? RecapPack.editorial,
      [for (final c in palette) ?RecapColour.hex(c)],
      packId != null && known == null,
    );
  }

  RecapLook._(this.pack, this.year, this.fallback);

  final RecapPack pack;

  /// The year's colours, lead first.
  final List<Color> year;

  /// The document names a pack this app doesn't draw.
  final bool fallback;

  static const _paper = Color(0xFFF3EEE4);
  static const _paper2 = Color(0xFFE7DDCB);
  static const _ink = Color(0xFF15110E);
  static const _cream = Color(0xFFFFF0D2);
  static const _bloomInk = Color(0xFF1E0F0A);
  static const _glassBase = Color(0xFF120E1A);

  /// Glass's frosted lens: 14 % white over the glow.
  static const lensWhite = 0.14;

  /// Where each beat's ground starts; the beat's layout turns it.
  static GroundKind groundFor(String beat, int layout) {
    final base = switch (beat) {
      'intro' || 'topArtist' || 'obsessionWeek' || 'longestStreak' || 'mostSungLine' => GroundKind.spot,
      'topSong' || 'listeningClock' || 'comeback' || 'mostReplayedDay' => GroundKind.ink,
      'yourSound' || 'songOfEachSeason' => GroundKind.paper2,
      _ => GroundKind.paper,
    };
    if (layout <= 0 || beat == 'closer') return base;
    const turn = [GroundKind.spot, GroundKind.paper, GroundKind.ink, GroundKind.paper2];
    return turn[(turn.indexOf(base) + layout) % turn.length];
  }

  Ground ground(GroundKind kind) {
    switch (pack) {
      case RecapPack.editorial:
        var spot = const Color(0xFFE8452C);
        for (final c in year) {
          if (RecapColour.saturation(c) < 0.25) continue;
          final lit = RecapColour.lightForInk(c, _ink, 0.8);
          if (lit != null && RecapColour.contrast(lit, _paper) >= 1.3) {
            spot = lit;
            break;
          }
        }
        return switch (kind) {
          GroundKind.spot => Ground(kind, spot, spot, _ink, _ink, _ink, const [_ink, _paper, _paper2]),
          GroundKind.paper => Ground(kind, _paper, _paper, _ink, _ink, spot, [_ink, spot, _paper2]),
          GroundKind.paper2 => Ground(kind, _paper2, _paper2, _ink, _ink, spot, [_ink, spot, _paper]),
          GroundKind.ink => Ground(kind, _ink, _ink, _paper, spot, spot, [_paper, spot, _paper2]),
        };
      case RecapPack.tide:
        const defaults = [
          Color(0xFFE8452C),
          Color(0xFFF7A23B),
          Color(0xFF2FA7A0),
          Color(0xFF1F6F8B),
          Color(0xFF145079),
          Color(0xFF0B2E4E),
        ];
        final source = {...year, ...defaults}.toList();
        final skyTop = RecapColour.darkForWhite(source[0]) ?? const Color(0xFFB8361F);
        final second = source.skip(1).where((c) => RecapColour.saturation(c) > 0.2).firstOrNull ?? defaults[1];
        final skyBottom = RecapColour.darkForWhite(second) ?? const Color(0xFF9E4A12);
        // Each wave a little deeper than the one above it.
        final waves = [
          for (var k = 0; k < 4; k++)
            () {
              final base = RecapColour.darkForWhite(source[(k + 2) % source.length]) ?? defaults[k + 2];
              return k == 0 ? base : RecapColour.withLightness(base, max(0.06, RecapColour.lightness(base) * (1 - 0.12 * k)));
            }(),
        ];
        final darkest = waves.reduce((a, b) => RecapColour.lightness(a) <= RecapColour.lightness(b) ? a : b);
        final deep = RecapColour.withLightness(darkest, 0.1);
        final nightTop = RecapColour.withLightness(RecapColour.withSaturation(deep, 0.45), 0.2);
        final nightBottom = RecapColour.withLightness(deep, 0.07);
        final bright = [...year, const Color(0xFFF2C14E)]
          ..sort((a, b) => b.computeLuminance().compareTo(a.computeLuminance()));
        var gold = RecapColour.white;
        for (final c in bright) {
          final fitted = RecapColour.fit(
            c,
            darker: false,
            limit: 0.92,
            ok: (x) =>
                RecapColour.contrast(x, nightTop) >= RecapColour.minContrast &&
                RecapColour.contrast(x, waves[0]) >= RecapColour.minContrast,
          );
          if (fitted != null) {
            gold = fitted;
            break;
          }
        }
        return switch (kind) {
          GroundKind.spot => Ground(kind, skyTop, skyBottom, RecapColour.white, RecapColour.white, gold, waves),
          GroundKind.ink => Ground(kind, nightTop, nightBottom, RecapColour.white, gold, gold, waves),
          _ => Ground(kind, waves[0], deep, RecapColour.white, gold, gold, waves),
        };
      case RecapPack.bloom:
        const defaults = [Color(0xFFFF9F1C), Color(0xFFF0442B), Color(0xFFFF5C9A), Color(0xFF6A4CFF)];
        final fields = [
          for (final c in {...year.where((c) => RecapColour.saturation(c) >= 0.25), ...defaults}.take(4))
            RecapColour.lightForInk(RecapColour.withSaturation(c, max(RecapColour.saturation(c), 0.75)), _bloomInk) ??
                const Color(0xFFFF9F1C),
        ];
        final turned = [for (var i = 0; i < fields.length; i++) fields[(i + kind.index) % fields.length]];
        return Ground(kind, _cream, _cream, _bloomInk, _bloomInk, turned[0], turned);
      case RecapPack.glass:
        const defaults = [Color(0xFFE8452C), Color(0xFF0E3B5C), Color(0xFF1F3D2B), Color(0xFFF2C14E)];
        final glows = [
          for (final c in {...year.where((c) => RecapColour.saturation(c) >= 0.2), ...defaults}.take(4))
            RecapColour.fit(
                  c,
                  darker: true,
                  limit: 0.03,
                  ok: (x) =>
                      RecapColour.contrast(Color.lerp(x, RecapColour.white, lensWhite)!, RecapColour.white) >=
                      RecapColour.minContrast,
                ) ??
                const Color(0xFF0E3B5C),
        ];
        final turned = [for (var i = 0; i < glows.length; i++) glows[(i + kind.index) % glows.length]];
        // The charts' lines and dots stand well off the near-black, keeping the hue.
        var chart = RecapColour.white;
        for (var step = 0; step <= 20; step++) {
          final mixed = Color.lerp(turned[0], RecapColour.white, step / 20)!;
          if (RecapColour.contrast(mixed, _glassBase) >= 7) {
            chart = mixed;
            break;
          }
        }
        return Ground(kind, _glassBase, _glassBase, RecapColour.white, RecapColour.white, chart, turned);
    }
  }

  // ------------------------------------------------------------ type

  /// A heavy serif for Editorial's numbers and names (the computer's own serif);
  /// Inter, heavy, for the others.
  TextStyle display(Ground g, double size) {
    final weight = switch (pack) { RecapPack.editorial || RecapPack.glass => 700, _ => 800 };
    return TextStyle(
      fontFamily: pack == RecapPack.editorial ? 'Georgia' : 'Inter',
      fontFamilyFallback: const ['DejaVu Serif', 'serif'],
      fontSize: size,
      height: 1.02,
      letterSpacing: size * (pack == RecapPack.editorial ? -0.03 : -0.035),
      fontWeight: weight >= 800 ? FontWeight.w800 : FontWeight.w700,
      fontVariations: [FontVariation('wght', weight.toDouble())],
      color: g.text,
    );
  }

  /// Editorial and Glass set their small labels in spaced capitals.
  bool get capitals => pack == RecapPack.editorial || pack == RecapPack.glass;

  TextStyle label(Ground g) => TextStyle(
        fontFamily: 'Inter',
        fontSize: capitals ? 12 : 14,
        letterSpacing: capitals ? 1.6 : 0.2,
        fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation('wght', 600)],
        color: g.text,
      );

  TextStyle body(Ground g, [double size = 15]) => TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        height: 1.4,
        fontWeight: FontWeight.w500,
        fontVariations: const [FontVariation('wght', 500)],
        color: g.text,
      );
}

/// A card's background: flat paper, ink or spot (Editorial), waves under a sky
/// (Tide), soft colour fields on cream (Bloom) or glows on near-black (Glass).
class GroundPainter extends CustomPainter {
  GroundPainter({required this.pack, required this.ground, required this.seed, required this.level, required this.time})
      : super(repaint: time);

  final RecapPack pack;
  final Ground ground;
  final int seed;

  /// Where Tide's water line sits, as a share of the height.
  final double level;

  /// Seconds of ambient drift.
  final ValueNotifier<double> time;

  /// Where a card's water line sits.
  static double tideLevel(String beat, int layout) => 0.6 + 0.05 * (layout % 3) - (beat == 'intro' ? 0.08 : 0);

  /// A drift's cycle, between 8 and 14 seconds.
  static double _cycle(int k) => 8 + 6 * k / 3;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final whole = Offset.zero & size;
    final base = Paint();
    if (ground.top == ground.bottom) {
      base.color = ground.top;
    } else {
      base.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [ground.top, ground.bottom],
      ).createShader(whole);
    }
    canvas.drawRect(whole, base);
    final random = Random(seed);
    final t = time.value;
    void glow(Offset at, double r, List<Color> colours) => canvas.drawCircle(
          at,
          r,
          Paint()..shader = RadialGradient(colors: colours).createShader(Rect.fromCircle(center: at, radius: r)),
        );
    switch (pack) {
      case RecapPack.editorial:
        break;
      case RecapPack.tide:
        final sun = ground.accent;
        glow(Offset(w * 0.5, h * 0.2), w * 0.7, [sun.withValues(alpha: 0.35), sun.withValues(alpha: 0)]);
        for (var k = 0; k < 4; k++) {
          final y0 = h * level + k * h * 0.055;
          final amplitude = h * (0.014 + 0.006 * k);
          final length = w * (0.8 + 0.3 * random.nextDouble());
          final phase = random.nextDouble() * 2 * pi + t / _cycle(k) * 2 * pi * (k.isEven ? 1 : -1);
          final crest = Path();
          for (var i = 0; i <= 48; i++) {
            final x = w * i / 48;
            final y = y0 + amplitude * sin(2 * pi * x / length + phase);
            if (i == 0) {
              crest.moveTo(x, y);
            } else {
              crest.lineTo(x, y);
            }
          }
          final fill = Path.from(crest)
            ..lineTo(w, h)
            ..lineTo(0, h)
            ..close();
          canvas
            ..drawPath(fill, Paint()..color = ground.shapes[k % ground.shapes.length])
            ..drawPath(
              crest,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5
                ..color = Colors.white.withValues(alpha: 0.3),
            );
        }
      case RecapPack.bloom:
        for (var k = 0; k < 4; k++) {
          final c = ground.shapes[k % ground.shapes.length];
          final at = Offset(w * (0.1 + 0.8 * random.nextDouble()), h * (0.05 + 0.9 * random.nextDouble()));
          final r = w * (0.38 + 0.22 * random.nextDouble()) * (1 + 0.04 * sin(t / _cycle(k) * 2 * pi));
          glow(at, r, [c, c.withValues(alpha: 0.85), c.withValues(alpha: 0)]);
        }
        // A cream wash keeps the dark words readable over the fields.
        canvas.drawRect(whole, Paint()..color = ground.top.withValues(alpha: 0.35));
      case RecapPack.glass:
        const spots = [Offset(0.12, 0.08), Offset(0.92, 0.3), Offset(0.2, 0.95), Offset(0.95, 0.92)];
        for (var k = 0; k < 4; k++) {
          final c = ground.shapes[k % ground.shapes.length];
          final drift = sin(t / _cycle(k) * 2 * pi) * w * 0.04;
          final at = Offset(w * spots[k].dx + drift, h * spots[k].dy - drift * 0.5);
          glow(at, w * (0.7 + 0.2 * random.nextDouble()), [c, c.withValues(alpha: 0)]);
        }
    }
  }

  @override
  bool shouldRepaint(GroundPainter old) =>
      old.pack != pack || old.ground.top != ground.top || old.seed != seed || old.level != level;
}

/// The ground behind a card, drifting at 30 frames a second while it can be seen;
/// still with animations off.
class RecapGround extends StatefulWidget {
  const RecapGround({required this.look, required this.beat, required this.layout, required this.seed, required this.child, super.key});

  final RecapLook look;
  final String beat;
  final int layout;
  final int seed;
  final Widget child;

  @override
  State<RecapGround> createState() => _RecapGroundState();
}

class _RecapGroundState extends State<RecapGround> with Seen {
  static const _frame = Duration(milliseconds: 33);

  final _time = ValueNotifier<double>(0);
  Timer? _drift;
  bool _still = false;

  @override
  void didChangeDependencies() {
    _still = MediaQuery.disableAnimationsOf(context);
    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(RecapGround old) {
    super.didUpdateWidget(old);
    _run();
  }

  @override
  void seenChanged() => _run();

  /// Editorial's grounds are flat: nothing to move.
  void _run() {
    if (_still || !seen || widget.look.pack == RecapPack.editorial) {
      _drift?.cancel();
      _drift = null;
    } else {
      _drift ??= Timer.periodic(_frame, (_) => _time.value += _frame.inMilliseconds / 1000);
    }
  }

  @override
  void dispose() {
    _drift?.cancel();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kind = RecapLook.groundFor(widget.beat, widget.layout);
    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: GroundPainter(
                pack: widget.look.pack,
                ground: widget.look.ground(kind),
                seed: widget.seed,
                level: GroundPainter.tideLevel(widget.beat, widget.layout),
                time: _time,
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Offline or not, the cards draw covers as shapes: a sunset, waves under a moon, an
/// arch or a ball, in the year's colours and the pack's own frame.
class RecapCover extends StatelessWidget {
  const RecapCover({required this.look, required this.ground, required this.motif, this.size = 150, this.block = true, super.key});

  /// Editorial's spot-colour block behind the cover.
  final bool block;

  final RecapLook look;
  final Ground ground;
  final int motif;
  final double size;

  @override
  Widget build(BuildContext context) {
    const defaults = [
      Color(0xFFE8452C),
      Color(0xFFF7A23B),
      Color(0xFF2FA7A0),
      Color(0xFF0B2E4E),
      Color(0xFF1F3D2B),
      Color(0xFFF3EEE4),
    ];
    final art = SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _CoverPainter(motif % 4, [...look.year, ...defaults])),
    );
    return ExcludeSemantics(
      child: switch (look.pack) {
        // A square with a spot-colour block behind it.
        RecapPack.editorial when !block => SizedBox.square(
            dimension: size,
            child: ClipRRect(borderRadius: BorderRadius.circular(6), child: art),
          ),
        RecapPack.editorial => SizedBox.square(
            dimension: size * 1.1,
            child: Stack(
              children: [
                PositionedDirectional(
                  start: size * 0.1,
                  top: size * 0.1,
                  child: Container(
                    width: size,
                    height: size,
                    color: ground.kind == GroundKind.spot ? ground.text : ground.accent,
                  ),
                ),
                ClipRRect(borderRadius: BorderRadius.circular(6), child: art),
              ],
            ),
          ),
        // A sun with a soft ring.
        RecapPack.tide => Container(
            padding: EdgeInsets.all(block ? 8 : min(8, size * 0.08)),
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.28)),
            child: ClipOval(child: art),
          ),
        // A tilted blob.
        RecapPack.bloom => Transform.rotate(
            angle: -0.1,
            child: ClipRRect(
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(size * 0.58),
                topRight: Radius.circular(size * 0.42),
                bottomRight: Radius.circular(size * 0.55),
                bottomLeft: Radius.circular(size * 0.45),
              ),
              child: art,
            ),
          ),
        // A lens.
        RecapPack.glass => Container(
            foregroundDecoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
              gradient: RadialGradient(
                colors: [Colors.white.withValues(alpha: 0.4), Colors.white.withValues(alpha: 0.05)],
              ),
            ),
            child: ClipOval(child: art),
          ),
      },
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.motif, this.colours);

  final int motif;
  final List<Color> colours;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final whole = Offset.zero & size;
    Color c(int i) => colours[i % colours.length];
    Paint fill(Color colour) => Paint()..color = colour;
    switch (motif) {
      case 0:
        canvas.drawRect(
          whole,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [c(0), c(1)],
            ).createShader(whole),
        );
        canvas.drawCircle(Offset(w * 0.5, h * 0.55), w * 0.24, fill(const Color(0xFFF7C96B)));
        for (var k = 0; k < 4; k++) {
          canvas.drawRect(Rect.fromLTWH(0, h * (0.66 + k * 0.085), w, h * 0.04), fill(c(3)));
        }
      case 1:
        canvas.drawRect(whole, fill(c(3)));
        canvas.drawCircle(Offset(w * 0.7, h * 0.3), w * 0.11, fill(const Color(0xFFF3EEE4)));
        final waves = [c(2), const Color(0xFF7FD3C8), const Color(0xFFD8F1EC)];
        for (var k = 0; k < 3; k++) {
          final y0 = h * (0.52 + k * 0.13);
          final path = Path()..moveTo(0, y0);
          for (var i = 0; i <= 24; i++) {
            final x = w * i / 24;
            path.lineTo(x, y0 + h * 0.04 * sin(2 * pi * x / w * 1.5 + k));
          }
          path
            ..lineTo(w, h)
            ..lineTo(0, h)
            ..close();
          canvas.drawPath(path, fill(waves[k]));
        }
      case 2:
        canvas.drawRect(whole, fill(c(4)));
        final rings = [c(0), const Color(0xFFF7C96B), const Color(0xFFB9E07A), c(2)];
        final stroke = w * 0.075;
        for (var k = 0; k < rings.length; k++) {
          final r = w * (0.34 - k * 0.08);
          if (r <= stroke) break;
          final ring = Paint()
            ..color = rings[k]
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke;
          final top = h * 0.58;
          canvas
            ..drawArc(Rect.fromCircle(center: Offset(w * 0.5, top), radius: r), pi, pi, false, ring)
            ..drawLine(Offset(w * 0.5 - r, top), Offset(w * 0.5 - r, h), ring)
            ..drawLine(Offset(w * 0.5 + r, top), Offset(w * 0.5 + r, h), ring);
        }
      default:
        canvas.drawRect(whole, fill(c(5)));
        canvas
          ..drawLine(
            Offset(w * 0.2, h * 0.8),
            Offset(w * 0.8, h * 0.8),
            Paint()
              ..color = c(3).withValues(alpha: 0.5)
              ..strokeWidth = w * 0.02
              ..strokeCap = StrokeCap.round,
          )
          ..drawCircle(Offset(w * 0.5, h * 0.48), w * 0.26, fill(c(0)))
          ..drawCircle(Offset(w * 0.42, h * 0.4), w * 0.06, fill(Colors.white.withValues(alpha: 0.55)));
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) => old.motif != motif || old.colours != colours;
}
