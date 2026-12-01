// A screen's song in the recap (board 39, item 5; the Android app's `RecapSnippets`):
// 12 s with a fade in and out, on an engine of its own, so it is never a play in the
// history. Music that was playing pauses and comes back by itself.
import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';

import '../recap/pages.dart' show SnippetAsk;
import 'audio_backend.dart';
import 'player_controller.dart';

/// What the story's sound is doing, for the snippet card, the rows and tests.
enum SnippetState { silent, playing, offline, gone }

class RecapSnippet {
  RecapSnippet(this._core, this._player, this._create) {
    _player.state.addListener(_music);
  }

  static const step = Duration(milliseconds: 40);

  /// A song whose sound never starts is given up after this long.
  static const _patience = Duration(seconds: 15);

  final Encore _core;
  final PlayerController _player;
  final AudioBackend Function() _create;

  /// What the sound is doing.
  final state = ValueNotifier(SnippetState.silent);

  /// How far through its 12 s the sound is, 0 to 1.
  final progress = ValueNotifier(0.0);

  AudioBackend? _engine;
  StreamSubscription<AudioEvent>? _events;
  Timer? _clock;
  SnippetAsk? _asked;

  /// The story is held, paused or in the background.
  bool _held = false;

  /// The app's own music was paused for a snippet.
  bool _pausedMusic = false;

  /// Plays [ask]'s snippet, or stops when null (a screen with no song). Asking again
  /// for a snippet that has finished plays it again.
  void show(SnippetAsk? ask) {
    if (ask != null && ask == _asked) return;
    _release();
    if (ask == null) return _resume();
    try {
      _start(ask);
    } on Object {
      // A snippet is an extra: the story carries on without it.
      stop();
    }
  }

  void _start(SnippetAsk ask) {
    final found = _core.recapSongs(songKeys: [ask.songKey]).firstOrNull;
    final song = found?.song;
    if (found == null || song == null || !found.playableNow) {
      _asked = ask;
      state.value = song == null ? SnippetState.gone : SnippetState.offline;
      return _resume();
    }
    final stream = _core.streamFor(songId: song.id, network: Network.wifi);
    // Counted, and the server's own certificate trusted, as the player does.
    final certificate = _player.certificate(stream);
    var from = ask.startMs ?? found.fallbackStartMs;
    if (from < 0 || (song.durationMs > 0 && from >= song.durationMs)) from = max(0, found.fallbackStartMs);
    if (_player.state.value.playing) {
      _pausedMusic = true;
      _player.pause();
    }
    final engine = _create();
    _engine = engine;
    _asked = ask;
    var started = false;
    _events = engine.events.listen((e) {
      switch (e.kind) {
        case AudioEventKind.started || AudioEventKind.position:
          started = true;
          state.value = SnippetState.playing;
        case AudioEventKind.ended || AudioEventKind.failed:
          stop();
        default:
          break;
      }
    });
    engine.setVolume(0);
    engine.load(id: song.id, stream: stream, startMs: from, play: !_held, certificate: certificate);
    final length = found.snippetMs;
    final fade = max(1, found.crossfadeMs);
    final level = _player.state.value.volume;
    var elapsed = 0;
    var waited = 0;
    _clock = Timer.periodic(step, (_) {
      if (_held) return;
      if (!started) {
        waited += step.inMilliseconds;
        if (waited >= _patience.inMilliseconds) stop();
        return;
      }
      elapsed += step.inMilliseconds;
      if (elapsed >= length) return stop();
      engine.setVolume(level * max(0.0, min(1.0, min(elapsed / fade, (length - elapsed) / fade))));
      progress.value = (elapsed / length).clamp(0.0, 1.0).toDouble();
    });
  }

  /// A held mouse, Pause, the window in the background.
  void setPaused(bool paused) {
    if (_held == paused) return;
    _held = paused;
    if (paused) {
      _engine?.pause();
    } else {
      _engine?.play();
    }
  }

  /// The sound ends. With [resume] what was playing before carries on; without, the
  /// caller is about to play something else.
  void stop({bool resume = true}) {
    _release();
    if (!resume) _pausedMusic = false;
    _resume();
  }

  /// The story closed: stop at once and give the sound back.
  void close() {
    _player.state.removeListener(_music);
    stop();
  }

  /// Music started from outside (the keyboard's media keys, the system's controls):
  /// the snippet gives way and nothing is resumed over it.
  void _music() {
    if (_pausedMusic && _player.state.value.playing) {
      _pausedMusic = false;
      _release();
    }
  }

  void _resume() {
    if (!_pausedMusic) return;
    _pausedMusic = false;
    _player.play();
  }

  void _release() {
    _clock?.cancel();
    _clock = null;
    _asked = null;
    unawaited(_events?.cancel());
    _events = null;
    _engine?.stop();
    _engine?.dispose();
    _engine = null;
    progress.value = 0;
    state.value = SnippetState.silent;
  }
}
