import 'package:encore_core/encore_core.dart';

/// The sound, as the player drives it: `core/encore-audio` behind [EngineAudioBackend],
/// or a stand-in in tests. Every [load] and [setNext] returns a ticket, and every
/// event about a song carries it.
///
/// Nothing here may log a stream: its address and headers can carry the token.
abstract class AudioBackend {
  Stream<AudioEvent> get events;

  /// What the engine plays as it is (`set_playback_capabilities`, with AAC).
  List<String> get directPlayContainers;

  int load({
    required int id,
    required StreamInfo stream,
    required int startMs,
    required bool play,
    double? gainDb,
    String? certificate,
  });

  /// The song to follow without a gap. 0 when nothing is loaded.
  int setNext({required int id, required StreamInfo stream, double? gainDb, String? certificate});

  void clearNext();
  void play();
  void pause();
  void seek(int positionMs);
  void setVolume(double level);
  void stop();

  /// The ticket of the song being heard (or opened), or null.
  int? currentTicket();

  void dispose();
}

class EngineAudioBackend implements AudioBackend {
  /// Throws when the engine can't start. A computer with no sound device is not that:
  /// it arrives as an `output` event.
  EngineAudioBackend({AudioOutput output = AudioOutput.system})
      : _engine = AudioPlayer.create(output: output) {
    events = _engine.events().asBroadcastStream();
  }

  final AudioPlayer _engine;

  @override
  late final Stream<AudioEvent> events;

  @override
  List<String> get directPlayContainers => audioDirectPlayContainers();

  @override
  int load({
    required int id,
    required StreamInfo stream,
    required int startMs,
    required bool play,
    double? gainDb,
    String? certificate,
  }) =>
      _engine.load(
        id: id,
        stream: stream,
        replayGainDb: gainDb,
        startMs: startMs,
        certificateSha256: certificate,
        play: play,
      );

  @override
  int setNext({required int id, required StreamInfo stream, double? gainDb, String? certificate}) =>
      _engine.setNext(id: id, stream: stream, replayGainDb: gainDb, certificateSha256: certificate);

  @override
  void clearNext() => _engine.clearNext();

  @override
  void play() => _engine.play();

  @override
  void pause() => _engine.pause();

  @override
  void seek(int positionMs) => _engine.seek(positionMs: positionMs);

  @override
  void setVolume(double level) => _engine.setVolume(level: level);

  @override
  void stop() => _engine.stop();

  @override
  int? currentTicket() => _engine.status()?.ticket;

  @override
  void dispose() {
    _engine.stopEvents();
    _engine.dispose();
  }
}
