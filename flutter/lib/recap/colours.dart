// The recap's colours: the Android app's recap/RecapColours.kt, the same numbers. A
// screen's colour roles are made from its own picture: the leading hue, by area and,
// up to a limit, by colourfulness, set at fixed CIELAB lightness steps.
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;

/// Colour arithmetic on opaque ARGB ints.
abstract final class RecapColour {
  /// Board 40, item 9: text passes a 4.5:1 contrast check.
  static const minContrast = 4.5;
  static const white = 0xFFFFFFFF;

  static int? hex(String? s) {
    var t = s?.trim();
    if (t == null) return null;
    if (t.startsWith('#')) t = t.substring(1);
    if (t.length != 6) return null;
    final v = int.tryParse(t, radix: 16);
    return v == null ? null : 0xFF000000 | v;
  }

  static int red(int c) => (c >> 16) & 0xFF;
  static int green(int c) => (c >> 8) & 0xFF;
  static int blue(int c) => c & 0xFF;
  static int rgb(int r, int g, int b) =>
      0xFF000000 | (r.clamp(0, 255).toInt() << 16) | (g.clamp(0, 255).toInt() << 8) | b.clamp(0, 255).toInt();

  /// An sRGB channel (0 to 255) in linear light.
  static double linear(int v) {
    final s = v / 255;
    return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4).toDouble();
  }

  /// WCAG relative luminance.
  static double luminance(int c) => 0.2126 * linear(red(c)) + 0.7152 * linear(green(c)) + 0.0722 * linear(blue(c));

  /// WCAG contrast ratio, 1 to 21.
  static double contrast(int a, int b) {
    final la = luminance(a);
    final lb = luminance(b);
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
  }
}

/// A colour as CIELAB lightness ("tone", 0 to 100), chroma and hue. The tone fixes
/// the relative luminance, so two tones far enough apart have a readable contrast
/// whatever the hue.
abstract final class RecapLab {
  static const _xn = 0.95047;
  static const _zn = 1.08883;
  static const _e = 216.0 / 24389.0;
  static const _k = 24389.0 / 27.0;

  /// Tone, chroma and hue (0 to 360) of [c].
  static (double, double, double) of(int c) {
    final r = RecapColour.linear(RecapColour.red(c));
    final g = RecapColour.linear(RecapColour.green(c));
    final b = RecapColour.linear(RecapColour.blue(c));
    double f(double t) => t > _e ? pow(t, 1 / 3).toDouble() : (_k * t + 16) / 116;
    final x = f((0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / _xn);
    final y = f(0.2126729 * r + 0.7151522 * g + 0.0721750 * b);
    final z = f((0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / _zn);
    final aa = 500 * (x - y);
    final bb = 200 * (y - z);
    final hue = atan2(bb, aa) * 180 / pi;
    return (116 * y - 16, sqrt(aa * aa + bb * bb), (hue + 360) % 360);
  }

  /// The colour of [tone] and [hue] with [chroma], or with as much of it as the
  /// screen can show: the chroma gives way, the tone and hue stay.
  static int colour(double tone, double chroma, double hue) {
    var low = 0.0;
    var high = max(0.0, chroma);
    final whole = _solve(tone, high, hue);
    if (whole != null) return whole;
    for (var i = 0; i < 20; i++) {
      final mid = (low + high) / 2;
      if (_solve(tone, mid, hue) != null) {
        low = mid;
      } else {
        high = mid;
      }
    }
    return _solve(tone, low, hue) ?? _grey(tone);
  }

  static int _grey(double tone) {
    final v = _encode(_lightness(tone));
    return RecapColour.rgb(v, v, v);
  }

  static double _lightness(double tone) {
    final t = tone.clamp(0.0, 100.0).toDouble();
    return t > _k * _e ? pow((t + 16) / 116, 3).toDouble() : t / _k;
  }

  static int _encode(double linear) {
    final v = linear.clamp(0.0, 1.0).toDouble();
    final s = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055;
    return (s * 255 + 0.5).toInt();
  }

  /// Null when the colour lies outside sRGB.
  static int? _solve(double tone, double chroma, double hue) {
    final a = chroma * cos(hue * pi / 180);
    final b = chroma * sin(hue * pi / 180);
    final fy = (tone + 16) / 116;
    final fx = fy + a / 500;
    final fz = fy - b / 200;
    double inverse(double f) => f * f * f > _e ? f * f * f : (116 * f - 16) / _k;
    final x = inverse(fx) * _xn;
    final y = _lightness(tone);
    final z = inverse(fz) * _zn;
    final r = 3.2404542 * x - 1.5371385 * y - 0.4985314 * z;
    final g = -0.9692660 * x + 1.8760108 * y + 0.0415560 * z;
    final bl = 0.0556434 * x - 0.2040259 * y + 1.0572252 * z;
    bool out(double v) => v < -0.0008 || v > 1.0008;
    if (out(r) || out(g) || out(bl)) return null;
    return RecapColour.rgb(_encode(r), _encode(g), _encode(bl));
  }
}

/// A picture's leading colour, and a second one well away from it when there is one.
@immutable
class RecapSeed {
  const RecapSeed(this.main, [this.second]);

  final int main;
  final int? second;

  @override
  bool operator ==(Object other) => other is RecapSeed && other.main == main && other.second == second;

  @override
  int get hashCode => Object.hash(main, second);

  static const _bins = 24;
  static const _greyChroma = 8.0;

  /// Past this chroma a pixel counts no more, so a wide ground can outweigh a vivid
  /// detail.
  static const _weightChromaMax = 30.0;

  /// Under this share of coloured pixels a picture counts as black and white.
  static const _colouredShare = 0.03;

  /// The second colour is at least this many bins (60 degrees) from the first.
  static const _apart = 4;
  static const _secondShare = 0.15;

  /// The colour a picture leads with: its coloured pixels gathered by hue and
  /// weighted by how coloured they are (up to a limit), so area counts and greys do
  /// not. A picture with next to no colour gives its average (a neutral palette).
  /// [pixels] are ARGB, best a small copy of the picture; null when there are none.
  static RecapSeed? of(List<int> pixels) {
    if (pixels.isEmpty) return null;
    final weight = List<double>.filled(_bins, 0);
    final sums = List.generate(_bins, (_) => List<double>.filled(3, 0));
    final all = List<double>.filled(3, 0);
    var coloured = 0;
    for (final p in pixels) {
      final (tone, chroma, hue) = RecapLab.of(p);
      all[0] += RecapColour.red(p);
      all[1] += RecapColour.green(p);
      all[2] += RecapColour.blue(p);
      if (chroma < _greyChroma || tone < 8 || tone > 96) continue;
      coloured++;
      final bin = (hue / 360 * _bins).toInt().clamp(0, _bins - 1).toInt();
      final counts = min(chroma, _weightChromaMax);
      weight[bin] += counts;
      sums[bin][0] += RecapColour.red(p) * counts;
      sums[bin][1] += RecapColour.green(p) * counts;
      sums[bin][2] += RecapColour.blue(p) * counts;
    }
    final n = pixels.length;
    if (coloured < n * _colouredShare) {
      return RecapSeed(RecapColour.rgb(all[0] ~/ n, all[1] ~/ n, all[2] ~/ n));
    }
    // A hue and its two neighbours count together, so one colour split by a bin's
    // edge is not beaten by a smaller one.
    double around(int i) => weight[(i + _bins - 1) % _bins] * 0.5 + weight[i] + weight[(i + 1) % _bins] * 0.5;
    int colourAt(int i) {
      var r = 0.0, g = 0.0, b = 0.0, w = 0.0;
      for (var d = -1; d <= 1; d++) {
        final j = (i + d + _bins) % _bins;
        r += sums[j][0];
        g += sums[j][1];
        b += sums[j][2];
        w += weight[j];
      }
      return RecapColour.rgb(r ~/ w, g ~/ w, b ~/ w);
    }

    var first = 0;
    for (var i = 1; i < _bins; i++) {
      if (around(i) > around(first)) first = i;
    }
    int? second;
    for (var i = 0; i < _bins; i++) {
      final away = min((i - first).abs(), _bins - (i - first).abs());
      if (weight[i] > 0 && away >= _apart && (second == null || around(i) > around(second))) second = i;
    }
    if (second != null && around(second) < around(first) * _secondShare) second = null;
    return RecapSeed(colourAt(first), second == null ? null : colourAt(second));
  }
}

/// Which screen's colours.
enum RecapRole { welcome, artist, songs, album, minutes, share, playlist }

/// One recap screen's colour roles. Always dark, as the approved screens are: a deep
/// ground, two containers, a light accent with dark words on it, a soft fill for the
/// quieter button, and a badge in a second colour. A grey picture gives grey roles.
/// Every pair of text and ground passes [RecapColour.minContrast] (tested).
@immutable
class RecapTones {
  const RecapTones({
    required this.ground,
    required this.container,
    required this.containerHigh,
    required this.track,
    required this.accent,
    required this.onAccent,
    required this.soft,
    required this.onSoft,
    required this.text,
    required this.badge,
    required this.onBadge,
  });

  factory RecapTones.of(RecapSeed seed) {
    final (_, chroma, hue) = RecapLab.of(seed.main);
    final strength = (chroma / _fullChroma).clamp(0.0, 1.0).toDouble();
    Color tone(double t, double c) => Color(RecapLab.colour(t, c * strength, hue));
    final second = seed.second;
    final other = second == null ? (hue + 150) % 360 : RecapLab.of(second).$3;
    return RecapTones(
      ground: tone(10, 20),
      container: tone(18, 26),
      containerHigh: tone(25, 28),
      track: tone(30, 28),
      accent: tone(82, 44),
      onAccent: tone(15, 30),
      soft: tone(91, 18),
      onSoft: tone(15, 30),
      text: tone(91, 14),
      badge: Color(RecapLab.colour(90, 48 * strength, other)),
      onBadge: Color(RecapLab.colour(14, 24 * strength, other)),
    );
  }

  /// A seed this colourful or more gives the full palette; a greyer one less of it.
  static const _fullChroma = 30.0;

  final Color ground;

  /// Grouped rows.
  final Color container;

  /// Chips, the snippet card, secondary buttons.
  final Color containerHigh;

  /// The part of a progress bar still to come.
  final Color track;
  final Color accent;
  final Color onAccent;
  final Color soft;
  final Color onSoft;

  /// Secondary words on the ground and containers. Titles are white.
  final Color text;
  final Color badge;
  final Color onBadge;

  /// The core's own year colours come first, then these: one for each screen.
  static const defaults = [0xFF7C5CD6, 0xFF1F8AA8, 0xFFC4466F, 0xFF1F9580, 0xFF3F74C4, 0xFFD2622F];

  /// The year's colours for screens without a picture of their own: the document's
  /// coloured ones (near-greys left out), then the defaults.
  static List<int> yearColours(List<String> palette) => [
        for (final c in palette.map(RecapColour.hex).nonNulls)
          if (RecapLab.of(c).$2 >= 20) c,
        ...defaults,
      ];

  /// A screen's colours: from its own picture's seed, else one of the year's colours.
  /// The screens with no picture of their own take them each a hue apart.
  static RecapTones forRole(RecapRole role, List<int> years, Map<RecapRole, RecapSeed> seeds) {
    final seed = seeds[role];
    if (seed != null) return RecapTones.of(seed);
    return RecapTones.of(RecapSeed(switch (role) {
      RecapRole.welcome || RecapRole.minutes => years[0],
      RecapRole.artist || RecapRole.share => _hueApart(years, 1),
      RecapRole.songs || RecapRole.playlist => _hueApart(years, 2),
      RecapRole.album => _hueApart(years, 3),
    }));
  }

  /// The [n]th year colour whose hue is at least 50 degrees from those taken before.
  static int _hueApart(List<int> years, int n) {
    final taken = [years[0]];
    bool far(int a, int b) {
      final d = (RecapLab.of(a).$3 - RecapLab.of(b).$3).abs();
      return min(d, 360 - d) >= 50;
    }

    for (final c in years) {
      if (taken.length > n) break;
      if (taken.every((t) => far(t, c))) taken.add(c);
    }
    return n < taken.length ? taken[n] : years[n % years.length];
  }
}
