import 'dart:async';

import 'package:encore_core/encore_core.dart';

import '../player/player_controller.dart';

/// The system's media controls, behind a seam so tests can stand in for them: SMTC
/// on Windows, MPRIS on Linux (`core/encore-desktop`).
abstract class MediaBackend {
  Stream<DesktopMediaCommand> get commands;
  Future<void> setTrack(DesktopTrack? track);
  Future<void> setStatus(DesktopStatus status);
  Future<void> seeked(int positionMs);

  /// The MPRIS bus name, or "SMTC".
  String get address;
  void dispose();
}

class SystemMediaBackend implements MediaBackend {
  SystemMediaBackend._(this._session) {
    commands = _session.commands().asBroadcastStream();
  }

  /// Throws the system's sentence when it has no media controls.
  static Future<MediaBackend> start(String appName) async =>
      SystemMediaBackend._(await MediaSession.start(appName: appName));

  final MediaSession _session;

  @override
  late final Stream<DesktopMediaCommand> commands;

  @override
  Future<void> setTrack(DesktopTrack? track) => _session.setTrack(track: track);

  @override
  Future<void> setStatus(DesktopStatus status) => _session.setStatus(status: status);

  @override
  Future<void> seeked(int positionMs) => _session.seeked(positionMs: positionMs);

  @override
  String get address => _session.address();

  @override
  void dispose() {
    _session.stopCommands();
    _session.dispose();
  }
}

/// Keeps the system's media controls showing what the player does, and does what
/// they ask. Without them (they can't start) the app plays on.
class MediaBridge {
  MediaBridge(this._player, this._backend, {required this.coverPath, required this.onQuit}) {
    _commands = _backend.commands.listen(_onCommand);
    _player.state.addListener(_changed);
    _player.onSeeked = (ms) => _tell(() => _backend.seeked(ms));
    _changed();
  }

  /// How often the position is told while playing.
  static const _positionEvery = 5000;

  final PlayerController _player;
  final MediaBackend _backend;

  /// A cover file for the song, or null.
  final Future<String?> Function(int songId) coverPath;
  final void Function() onQuit;

  late final StreamSubscription<DesktopMediaCommand> _commands;

  /// What was last told, to tell only what changed.
  int? _uid;
  Object? _told;
  int _toldPosition = 0;

  /// Calls go one after another, so a later state never lands first.
  Future<void> _queue = Future.value();

  String get address => _backend.address;

  /// Done when everything told so far has reached the system.
  Future<void> get settled => _queue;

  void _tell(Future<void> Function() call) {
    _queue = _queue.then((_) => call()).catchError((Object _) {
      // The system said no: the music matters more than its overlay.
    });
  }

  void _changed() {
    final state = _player.state.value;
    final entry = state.current;
    if (entry?.uid != _uid) {
      _uid = entry?.uid;
      if (entry == null) {
        _tell(() => _backend.setTrack(null));
      } else {
        final song = entry.song;
        DesktopTrack track(String? art) => DesktopTrack(
              id: entry.uid,
              title: song.title,
              artist: song.artist,
              album: song.albumTitle ?? '',
              artPath: art,
              durationMs: song.durationMs,
            );
        _tell(() => _backend.setTrack(track(null)));
        // The cover follows once it is a file here, unless the song has moved on.
        unawaited(coverPath(song.id).then((path) {
          if (path != null && _uid == entry.uid) _tell(() => _backend.setTrack(track(path)));
        }).catchError((Object _) {}));
      }
    }
    final queue = state.queue;
    final what = (
      entry?.uid,
      state.playing,
      state.canNext,
      queue?.shuffle ?? false,
      queue?.repeat ?? RepeatMode.off,
      state.volume,
    );
    if (what == _told && (state.positionMs - _toldPosition).abs() < _positionEvery) return;
    _told = what;
    _toldPosition = state.positionMs;
    final status = DesktopStatus(
      state: entry == null
          ? DesktopPlayState.stopped
          : state.playing
              ? DesktopPlayState.playing
              : DesktopPlayState.paused,
      positionMs: state.positionMs,
      canNext: state.canNext,
      canPrevious: entry != null,
      shuffle: queue?.shuffle ?? false,
      repeat: switch (queue?.repeat ?? RepeatMode.off) {
        RepeatMode.off => DesktopRepeat.off,
        RepeatMode.all => DesktopRepeat.all,
        RepeatMode.one => DesktopRepeat.one,
      },
      volume: state.volume,
    );
    _tell(() => _backend.setStatus(status));
  }

  void _onCommand(DesktopMediaCommand command) {
    switch (command.kind) {
      case DesktopCommandKind.play:
        _player.play();
      case DesktopCommandKind.pause:
        _player.pause();
      case DesktopCommandKind.playPause:
        _player.togglePlayPause();
      case DesktopCommandKind.stop:
        _player.pause();
        _player.seek(0);
      case DesktopCommandKind.next:
        _player.next(origin: SkipOrigin.keyboard);
      case DesktopCommandKind.previous:
        _player.previous(origin: SkipOrigin.keyboard);
      case DesktopCommandKind.seekTo:
        _player.seek(command.positionMs);
      case DesktopCommandKind.seekBy:
        _player.seekBy(command.positionMs);
      case DesktopCommandKind.setShuffle:
        _player.setShuffle(command.on_);
      case DesktopCommandKind.setRepeat:
        _player.setRepeat(switch (command.repeat) {
          DesktopRepeat.off => RepeatMode.off,
          DesktopRepeat.all => RepeatMode.all,
          DesktopRepeat.one => RepeatMode.one,
        });
      case DesktopCommandKind.setVolume:
        _player.setVolume(command.volume);
      case DesktopCommandKind.quit:
        onQuit();
      case DesktopCommandKind.raise:
        // Not offered (CanRaise is false): the app can't raise its own window yet.
        break;
    }
  }

  void dispose() {
    unawaited(_commands.cancel());
    _player.state.removeListener(_changed);
    _player.onSeeked = null;
    _backend.dispose();
  }
}
