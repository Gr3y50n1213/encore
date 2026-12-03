import 'package:encore_core/encore_core.dart' show Song;
import 'package:flutter/foundation.dart' show immutable;

import 'audio_effects.dart';

/// What decides for one song. Disc and track numbers as the library has them (null: unknown).
@immutable
class CrossfadeSong {
  const CrossfadeSong({required this.durationMs, this.albumId, this.disc, this.track});

  factory CrossfadeSong.of(Song song) =>
      CrossfadeSong(albumId: song.albumId, disc: song.discNumber, track: song.trackNumber, durationMs: song.durationMs);

  final int? albumId;
  final int? disc;
  final int? track;
  final int durationMs;
}

@immutable
class CrossfadeFacts {
  const CrossfadeFacts({
    required this.choice,
    required this.current,
    required this.next,
    required this.durationMs,
    required this.positionMs,
    this.onThisDevice = true,
    this.repeatOne = false,
    this.sleepStopsHere = false,
    this.sleepEndsInMs,
  });

  final CrossfadeChoice choice;

  /// The music plays on this computer (not on another device).
  final bool onThisDevice;
  final bool repeatOne;
  final CrossfadeSong current;

  /// What plays when this song ends by itself; null at the end of the queue.
  final CrossfadeSong? next;

  /// The song's length (the library's when the player's is unknown) and where it is.
  final int durationMs;
  final int positionMs;

  /// The sleep timer stops after this song, or is fading now.
  final bool sleepStopsHere;

  /// A Minutes sleep timer ends this many ms from now; null: none.
  final int? sleepEndsInMs;

  CrossfadeFacts copyWith({
    CrossfadeChoice? choice,
    bool? onThisDevice,
    bool? repeatOne,
    bool? sleepStopsHere,
    int? sleepEndsInMs,
  }) =>
      CrossfadeFacts(
        choice: choice ?? this.choice,
        current: current,
        next: next,
        durationMs: durationMs,
        positionMs: positionMs,
        onThisDevice: onThisDevice ?? this.onThisDevice,
        repeatOne: repeatOne ?? this.repeatOne,
        sleepStopsHere: sleepStopsHere ?? this.sleepStopsHere,
        sleepEndsInMs: sleepEndsInMs ?? this.sleepEndsInMs,
      );
}

/// Whether a song crossfades into the next, and for how long: the Android app's
/// `CrossfadeRules` (ADR android-0011), the same rules and sentences, so a queue fades the
/// same way on every device (ADR windows-0010). Pure; the player gathers the facts.
abstract final class CrossfadeRules {
  /// The Android app starts its helper player this long before a fade. The desktop engine
  /// needs no such lead, but keeps the same limit so both fade the same songs the same way.
  static const leadMs = 8000;

  /// Shorter than this, it isn't worth it: no crossfade.
  static const minFadeMs = 1000;

  /// A sleep timer ending within this of the song's end (plus the fade) turns crossfade off.
  static const sleepMarginMs = 15000;

  static const sleepEndsHere = 'No crossfade: the sleep timer ends here.';

  /// The fade in ms; 0 means this song plays to its end and the next follows gaplessly, as
  /// with crossfade off.
  static int fadeMs(CrossfadeFacts f) {
    if (!f.choice.on || !f.onThisDevice || f.repeatOne) return 0;
    final next = f.next;
    if (next == null) return 0;
    if (gapless(f.current, next)) return 0;
    if (f.sleepStopsHere) return 0;
    final duration = f.durationMs > 0 ? f.durationMs : f.current.durationMs;
    if (duration <= 0) return 0;
    final wanted = _wanted(f);
    // The sleep timer's own fade and stop come first: no crossfade into a song it would end.
    final left = duration - f.positionMs;
    final ends = f.sleepEndsInMs;
    if (ends != null && ends < left + wanted + sleepMarginMs) return 0;
    var fade = wanted < duration - leadMs ? wanted : duration - leadMs;
    if (next.durationMs > 0 && next.durationMs ~/ 2 < fade) fade = next.durationMs ~/ 2;
    return fade >= minFadeMs ? fade : 0;
  }

  /// Why [fadeMs] is 0, in a sentence for Settings; null when crossfade is off or the song
  /// does fade. The same checks in the same order as [fadeMs].
  static String? whyNot(CrossfadeFacts f) {
    if (!f.choice.on) return null;
    if (!f.onThisDevice) return 'No crossfade: the music is playing on another device.';
    if (f.repeatOne) return 'No crossfade: Repeat One is on.';
    final next = f.next;
    if (next == null) return 'No crossfade: it was the last song in the queue.';
    if (gapless(f.current, next)) {
      return 'No crossfade: the next song follows on the same album, so it stays gapless.';
    }
    if (f.sleepStopsHere) return sleepEndsHere;
    final duration = f.durationMs > 0 ? f.durationMs : f.current.durationMs;
    if (duration <= 0) return "No crossfade: the song's length isn't known.";
    final left = duration - f.positionMs;
    final ends = f.sleepEndsInMs;
    if (ends != null && ends < left + _wanted(f) + sleepMarginMs) return 'No crossfade: the sleep timer ends soon.';
    return fadeMs(f) <= 0 ? 'No crossfade: the song or the next one is too short.' : null;
  }

  static int _wanted(CrossfadeFacts f) => f.choice.seconds.clamp(CrossfadeChoice.minSeconds, CrossfadeChoice.maxSeconds) * 1000;

  /// Two songs meant to run into each other: the next track of the same album (or the first
  /// track of its next disc). Live albums, classical works and DJ mixes are albums played in
  /// order; the library can't say which albums are gapless, so every album played in order
  /// is treated as one. With the numbers unknown, the same album counts as in order.
  static bool gapless(CrossfadeSong a, CrossfadeSong b) {
    if (a.albumId == null || a.albumId != b.albumId) return false;
    final at = a.track;
    final bt = b.track;
    if (at == null || bt == null) return true;
    final ad = a.disc ?? 1;
    final bd = b.disc ?? 1;
    return (bd == ad && bt == at + 1) || (bd == ad + 1 && bt <= 1);
  }
}
