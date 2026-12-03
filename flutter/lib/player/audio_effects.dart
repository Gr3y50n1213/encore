import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, listEquals;

/*
 * The equalizer's and crossfade's choices on this computer (ADR windows-0010), as the Android
 * app has them (ADR android-0011): the same bands, presets, ranges and defaults. The sound
 * itself is made in the engine (core/encore-audio); this is what the screens and the saved
 * preferences hold, and the curve the Equalizer page draws.
 */

/// The bands: octaves from 31 Hz to 16 kHz, as on a graphic equalizer.
abstract final class EqBands {
  static const count = 10;

  /// Exact centres, octaves of 1 kHz; [labels] are the names people know.
  static const centersHz = <double>[31.25, 62.5, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  static const labels = ['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];

  /// Each band and the preamp move from -12 dB to +12 dB, a decibel at a time.
  static const minDb = -12.0;
  static const maxDb = 12.0;

  static const flat = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  /// "31 Hz", "1 kHz".
  static String name(int i) => _named(i, 'Hz', 'kHz');

  /// For a screen reader: "31 hertz", "1 kilohertz".
  static String spoken(int i) => _named(i, 'hertz', 'kilohertz');

  static String _named(int i, String unit, String thousands) {
    final label = labels[i];
    return label.endsWith('k') ? '${label.substring(0, label.length - 1)} $thousands' : '$label $unit';
  }

  /// Within the range, whole decibels; anything that is not a number is 0.
  static double clamp(num db) => db.isFinite ? db.toDouble().clamp(minDb, maxDb).roundToDouble() : 0;
}

/// The presets, plus Custom (whatever the listener moved the sliders to). Android's own.
enum EqPreset {
  flat('flat', 'Flat', EqBands.flat),
  bassBoost('bass-boost', 'Bass boost', [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
  bassCut('bass-cut', 'Less bass', [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]),
  trebleBoost('treble-boost', 'Treble boost', [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]),
  trebleCut('treble-cut', 'Less treble', [0, 0, 0, 0, 0, 0, -2, -4, -5, -6]),
  vocal('vocal', 'Voices', [-3, -2, -1, 1, 3, 4, 3, 1, 0, -1]),
  loudness('loudness', 'Loudness', [6, 4, 2, 0, -1, -1, 0, 2, 4, 5]),
  rock('rock', 'Rock', [5, 4, 2, -1, -2, -1, 1, 3, 4, 5]),
  pop('pop', 'Pop', [-1, 0, 2, 3, 4, 3, 1, 0, -1, -1]),
  jazz('jazz', 'Jazz', [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
  classical('classical', 'Classical', [4, 3, 2, 1, 0, 0, 0, 1, 2, 3]),
  electronic('electronic', 'Electronic', [5, 4, 1, 0, -2, 1, 0, 1, 4, 5]),
  hipHop('hip-hop', 'Hip-hop', [5, 4, 2, 3, -1, -1, 1, -1, 2, 3]),
  acoustic('acoustic', 'Acoustic', [4, 3, 2, 1, 2, 2, 3, 3, 2, 1]),
  smallSpeakers('small-speakers', 'Small speakers', [-6, -3, 3, 3, 2, 1, 2, 2, 1, 0]),
  custom('custom', 'Custom', null);

  const EqPreset(this.id, this.label, this.gainsDb);

  /// The name it is saved under, the same as Android's.
  final String id;
  final String label;

  /// Null for Custom.
  final List<double>? gainsDb;

  static EqPreset byId(String? id) => values.firstWhere((p) => p.id == id, orElse: () => flat);
}

/// The equalizer as chosen on this computer: on or off, a preset (or Custom) and the preamp.
/// Off by default.
@immutable
class EqChoice {
  const EqChoice({this.on = false, this.preset = EqPreset.flat, this.custom = EqBands.flat, this.preampDb = 0});

  final bool on;
  final EqPreset preset;

  /// Custom's own bands, kept while a preset is chosen.
  final List<double> custom;
  final double preampDb;

  /// What the bands are set to now.
  List<double> get gainsDb => preset.gainsDb ?? custom;

  /// On, with something to change: off or flat leaves the sound untouched.
  bool get changesSound => on && (gainsDb.any((g) => g != 0) || preampDb != 0);

  EqChoice copyWith({bool? on, EqPreset? preset, List<double>? custom, double? preampDb}) => EqChoice(
        on: on ?? this.on,
        preset: preset ?? this.preset,
        custom: custom ?? this.custom,
        preampDb: preampDb ?? this.preampDb,
      );

  /// Every value in range; Custom always has ten bands.
  EqChoice clean() => EqChoice(
        on: on,
        preset: preset,
        custom: custom.length == EqBands.count ? [for (final g in custom) EqBands.clamp(g)] : EqBands.flat,
        preampDb: EqBands.clamp(preampDb),
      );

  @override
  bool operator ==(Object other) =>
      other is EqChoice &&
      other.on == on &&
      other.preset == preset &&
      listEquals(other.custom, custom) &&
      other.preampDb == preampDb;

  @override
  int get hashCode => Object.hash(on, preset, Object.hashAll(custom), preampDb);
}

/// Crossfade as chosen on this computer: off by default, 1 to 12 seconds.
@immutable
class CrossfadeChoice {
  const CrossfadeChoice({this.on = false, this.seconds = defaultSeconds});

  static const minSeconds = 1;
  static const maxSeconds = 12;
  static const defaultSeconds = 6;

  final bool on;
  final int seconds;

  CrossfadeChoice copyWith({bool? on, int? seconds}) => CrossfadeChoice(on: on ?? this.on, seconds: seconds ?? this.seconds);

  CrossfadeChoice clean() => CrossfadeChoice(on: on, seconds: seconds.clamp(minSeconds, maxSeconds));

  @override
  bool operator ==(Object other) => other is CrossfadeChoice && other.on == on && other.seconds == seconds;

  @override
  int get hashCode => Object.hash(on, seconds);
}

/// "Off", or the preset that is on: the Equalizer row's value.
String eqSummary(EqChoice choice) => choice.on ? choice.preset.label : 'Off';

/// "Off", or "6 s": the Crossfade row's value.
String crossfadeSummary(CrossfadeChoice choice) => choice.on ? '${choice.seconds} s' : 'Off';

/// dB as it is written: "+3 dB", "0 dB", "−4 dB" (a true minus sign).
String dbText(double db) {
  final r = db.round();
  if (r > 0) return '+$r dB';
  if (r < 0) return '−${-r} dB';
  return '0 dB';
}

/// For a screen reader: "plus 3 decibels".
String dbSpoken(double db) {
  final r = db.round();
  if (r > 0) return 'plus $r decibels';
  if (r < 0) return 'minus ${-r} decibels';
  return '0 decibels';
}

/// The curve the engine plays (core/encore-audio/src/eq.rs), worked out again for drawing:
/// what is heard at each frequency, in dB, with the bands, the headroom and the preamp.
class EqCurve {
  EqCurve(this.gainsDb, this.preampDb, {this.rate = 48000});

  final List<double> gainsDb;
  final double preampDb;
  final int rate;

  late final List<_Biquad> _filters = [
    for (var i = 0; i < EqBands.count && i < gainsDb.length; i++)
      if (gainsDb[i].abs() >= 0.01 && EqBands.centersHz[i] < rate * 0.45)
        _Biquad.peaking(EqBands.centersHz[i], gainsDb[i], rate),
  ];

  /// When the bands lift the curve above 0 dB anywhere, all of it comes down by as much.
  late final double headroomDb = grid(240).map(_bandsDb).fold(0.0, math.max);

  double _bandsDb(double hz) {
    var ratio = 1.0;
    for (final f in _filters) {
      ratio *= f.magnitude(hz, rate);
    }
    return 20 * math.log(ratio) / math.ln10;
  }

  /// What is heard at [hz], in dB.
  double responseDb(double hz) => _bandsDb(hz) + preampDb - headroomDb;

  /// [points] frequencies, evenly spread on a log scale from 20 Hz to 20 kHz.
  List<double> grid(int points) {
    final top = math.min(20000.0, rate * 0.49);
    final lo = math.log(20) / math.ln10;
    final hi = math.log(top) / math.ln10;
    return [for (var i = 0; i < points; i++) math.pow(10, lo + (hi - lo) * i / (points - 1)).toDouble()];
  }
}

class _Biquad {
  _Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  /// A peaking filter (R. Bristow-Johnson's Audio EQ Cookbook), one octave wide.
  factory _Biquad.peaking(double hz, double gainDb, int rate) {
    final a = math.pow(10, gainDb / 40).toDouble();
    final w0 = 2 * math.pi * hz / rate;
    final alpha = math.sin(w0) / (2 * math.sqrt2);
    final cw = math.cos(w0);
    final a0 = 1 + alpha / a;
    return _Biquad((1 + alpha * a) / a0, -2 * cw / a0, (1 - alpha * a) / a0, -2 * cw / a0, (1 - alpha / a) / a0);
  }

  final double b0, b1, b2, a1, a2;

  double magnitude(double hz, int rate) {
    final w = 2 * math.pi * hz / rate;
    final nr = b0 + b1 * math.cos(w) + b2 * math.cos(2 * w);
    final ni = -(b1 * math.sin(w) + b2 * math.sin(2 * w));
    final dr = 1 + a1 * math.cos(w) + a2 * math.cos(2 * w);
    final di = -(a1 * math.sin(w) + a2 * math.sin(2 * w));
    return math.sqrt((nr * nr + ni * ni) / (dr * dr + di * di));
  }
}
