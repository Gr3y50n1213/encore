import 'dart:math';

import 'package:encore_core/encore_core.dart';

/// Which stretch of fading is under way.
enum FadePhase { idle, timed, songEnd }

/// The sleep timer's fade-out (CORE-API "Sleep timer"; board 31, "Fading"), the same
/// rule as the Android app's `SleepFade`. The core says what to do ([update] with
/// `sleep_fade_plan`); this works out the volume in between ([level]) and when to stop
/// ([timeIsUp]). The player applies the level to its own volume and puts it back after.
///
/// - `fadeNow` fades by the clock. A skip doesn't stop it.
/// - `stopAtSongEnd` fades by the song's position: full until `fade_from_ms`, silent at
///   the song's end. The player stops at that end instead of moving on.
/// - `keepPlaying` while fading means the timer moved or went: back to full.
///
/// A fade only goes down. The clock is given, so tests can drive it.
class SleepFade {
  SleepFade(this._now);

  final int Function() _now;

  /// Jitter between the core's answers a second apart.
  static const _slackMs = 250;

  /// How far past its expected end a song may run before the fade stops it anyway.
  static const songEndGraceMs = 3000;

  FadePhase phase = FadePhase.idle;
  double _startLevel = 1;
  int _startAt = 0;
  int _endAt = 0;
  int _fromMs = 0;
  int _toMs = 0;
  double _last = 1;

  bool get fading => phase != FadePhase.idle;

  void update(SleepFadePlan plan, int positionMs) {
    switch (plan.action) {
      case SleepFadeAction.keepPlaying:
        if (fading) clear();
      case SleepFadeAction.fadeNow:
        final now = _now();
        final end = now + max<int>(0, plan.fadeMs);
        // Start a new stretch only on the way in, or when the end came sooner.
        if (phase != FadePhase.timed || end < _endAt - _slackMs) {
          _startLevel = fading ? _last : 1;
          _startAt = now;
          _endAt = end;
          phase = FadePhase.timed;
        }
      case SleepFadeAction.stopAtSongEnd:
        final to = plan.fadeFromMs + max<int>(0, plan.fadeMs);
        // Another song has another end: go on from the level reached.
        if (phase != FadePhase.songEnd || (to - _toMs).abs() > _slackMs) {
          _startLevel = fading ? _last : 1;
          _fromMs = max<int>(plan.fadeFromMs, positionMs);
          _toMs = to;
          phase = FadePhase.songEnd;
        }
    }
  }

  /// The volume to apply now, 0 to 1, as a share of the volume before the fade.
  double level(int positionMs) {
    final double raw;
    switch (phase) {
      case FadePhase.idle:
        return _last = 1;
      case FadePhase.timed:
        final span = _endAt - _startAt;
        raw = span <= 0 ? 0 : _startLevel * (_endAt - _now()) / span;
      case FadePhase.songEnd:
        if (positionMs <= _fromMs) {
          raw = _startLevel;
        } else if (_toMs <= _fromMs) {
          raw = 0;
        } else {
          raw = _startLevel * (_toMs - positionMs) / (_toMs - _fromMs);
        }
    }
    return _last = min(_last, raw.clamp(0.0, 1.0).toDouble());
  }

  /// Silence reached: pause and end the timer now.
  bool timeIsUp(int positionMs) => switch (phase) {
        FadePhase.idle => false,
        FadePhase.timed => _now() >= _endAt,
        FadePhase.songEnd => positionMs >= _toMs + songEndGraceMs,
      };

  void clear() {
    phase = FadePhase.idle;
    _startLevel = 1;
    _last = 1;
  }
}
