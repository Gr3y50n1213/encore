// A card's song in the recap (board 39, item 5; the Android app's `RecapSnippets`):
// 12 s with a fade in and out, on an engine of its own, so it is never a play in the
// history. Music that was playing pauses and comes back by itself.
import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';

import 'audio_backend.dart';
import 'player_controller.dart';

class RecapSnippet {
  RecapSnippet(this._core, this._player, this._create);

  static const _step = Duration(milliseconds: 40);

  final Encore _core;
  final PlayerController _player;
  final AudioBackend Function() _create;

  AudioBackend? _engine;
  StreamSubscription<AudioEvent>? _events;
  Timer? _clock;
  bool _paused = false;

  /// Plays `songKey`'s snippet from `startMs` (null: where the core says). Silent
  /// when the song left the library or can't play now.
  void play(String songKey, int? startMs) {
    _release();
    try {
      final found = _core.recapSongs(songKeys: [songKey]).firstOrNull;
      final song = found?.song;
      if (found == null || song == null || !found.playableNow) return _resume();
      final stream = _core.streamFor(songId: song.id, network: Network.wifi);
      // Counted, and the server's own certificate trusted, as the player does.
      final certificate = _player.certificate(stream);
      var from = startMs ?? found.fallbackStartMs;
      if (from < 0 || (song.durationMs > 0 && from >= song.durationMs)) from = found.fallbackStartMs;
      if (_player.state.value.playing) {
        _paused = true;
        _player.pause();
      }
      final engine = _create();
      _engine = engine;
      engine.setVolume(0);
      engine.load(id: song.id, stream: stream, startMs: from, play: true, certificate: certificate);
      _events = engine.events.listen((e) {
        if (e.kind == AudioEventKind.ended || e.kind == AudioEventKind.failed) stop();
      });
      final length = found.snippetMs;
      final fade = max(1, found.crossfadeMs);
      final level = _player.state.value.volume;
      var elapsed = 0;
      _clock = Timer.periodic(_step, (_) {
        elapsed += _step.inMilliseconds;
        if (elapsed >= length) return stop();
        engine.setVolume(level * min(1.0, min(elapsed / fade, (length - elapsed) / fade)));
      });
    } on Object {
      // A snippet is an extra: the story carries on without it.
      stop();
    }
  }

  /// The sound ends, and what was playing before carries on.
  void stop() {
    _release();
    _resume();
  }

  void _resume() {
    if (!_paused) return;
    _paused = false;
    _player.play();
  }

  void _release() {
    _clock?.cancel();
    _clock = null;
    unawaited(_events?.cancel());
    _events = null;
    _engine?.stop();
    _engine?.dispose();
    _engine = null;
  }
}
