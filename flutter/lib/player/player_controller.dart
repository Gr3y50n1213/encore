import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier, immutable;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;

import 'audio_backend.dart';
import 'audio_effects.dart';
import 'crossfade_rules.dart';
import 'loudness.dart';
import 'sleep_fade.dart';

/// What the screens and the media keys see of playback.
@immutable
class PlaybackState {
  const PlaybackState({
    this.queue,
    this.playing = false,
    this.loading = false,
    this.positionMs = 0,
    this.problem,
    this.volume = 1,
    this.normalise = false,
  });

  /// The core's queue: the current song, Up next, Autoplay, shuffle and repeat.
  final QueueState? queue;

  /// Music is wanted: playing, or on its way.
  final bool playing;

  /// Playing, but no sound yet (opening or buffering).
  final bool loading;
  final int positionMs;

  /// A sentence for the person, never an address or a token.
  final String? problem;

  /// The volume control's position, 0 to 1.
  final double volume;
  final bool normalise;

  QueueEntry? get current => queue?.current;
  int get durationMs => current?.song.durationMs ?? 0;

  bool get canNext {
    final q = queue;
    if (q == null || q.current == null) return false;
    return q.upNext.isNotEmpty ||
        (q.autoplayEnabled && q.autoplay.isNotEmpty) ||
        q.repeat != RepeatMode.off;
  }

  PlaybackState copyWith({
    QueueState? queue,
    bool? playing,
    bool? loading,
    int? positionMs,
    String? problem,
    bool clearProblem = false,
    double? volume,
    bool? normalise,
  }) =>
      PlaybackState(
        queue: queue ?? this.queue,
        playing: playing ?? this.playing,
        loading: loading ?? this.loading,
        positionMs: positionMs ?? this.positionMs,
        problem: clearProblem ? null : (problem ?? this.problem),
        volume: volume ?? this.volume,
        normalise: normalise ?? this.normalise,
      );
}

/// One song handed to the engine.
class _Loaded {
  _Loaded(this.entry, this.ticket, this.stream);

  /// The queue entry's `uid`: it changes when the core renames the same song.
  QueueEntry entry;
  final int ticket;
  final StreamInfo stream;

  /// `playback_started` was reported.
  bool started = false;

  /// As the next song: how long it was asked to fade in over the current one (0: gapless).
  int crossfadeMs = 0;

  /// Heard on earlier tickets of the same play (a stream tried again).
  int listenedBefore = 0;
  int listenedMs = 0;
  int reportedListenedMs = 0;
  int reportedPositionMs = 0;
}

/// Turns buttons into core calls and engine commands, and the engine's events into
/// what the core is told (CORE-API "Playback reporting"; ADR windows-0002).
///
/// The core owns the queue and the play log. `stream_for` gives what to load,
/// `playback_started` is reported when sound starts, `playback_progress` about once a
/// second, `playback_ended` when a song ends or fails. A song left by Next or
/// Previous needs no call: the next `playback_started` closes it.
class PlayerController {
  PlayerController(
    this._core,
    this._audio, {
    double volume = 1,
    bool normalise = false,
    EqChoice equalizer = const EqChoice(),
    CrossfadeChoice crossfade = const CrossfadeChoice(),
    Random? random,
    int Function()? utcOffsetMinutes,
    int Function()? clockMs,
  })  : _clock = clockMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _random = random ?? Random(),
        _utcOffset = utcOffsetMinutes ?? (() => DateTime.now().timeZoneOffset.inMinutes),
        _state = ValueNotifier(PlaybackState(volume: volume, normalise: normalise)),
        _equalizer = ValueNotifier(equalizer.clean()),
        _crossfade = ValueNotifier(crossfade.clean()) {
    _audio.setVolume(volume);
    _sendEqualizer();
    _events = _audio.events.listen(_onAudio);
  }

  /// How often the volume is set while the sleep timer fades it out.
  static const fadeStep = Duration(milliseconds: 60);

  /// Songs that fail one after another before playback stops.
  static const maxFailures = 3;

  final Encore _core;
  final AudioBackend _audio;
  final Random _random;
  final int Function() _utcOffset;
  final int Function() _clock;
  late final SleepFade _fade = SleepFade(_clock);
  final ValueNotifier<SleepTimer?> _sleep = ValueNotifier(null);
  Timer? _fadeTicks;
  Timer? _sleepExpiry;

  /// Previous or Next held (board 09, item 6): the ticks, and where it began.
  Timer? _scanTicks;
  int _scanFrom = 0;

  /// When the last position came, to know the position between two of them.
  int _positionAt = 0;
  final ValueNotifier<PlaybackState> _state;
  late final StreamSubscription<AudioEvent> _events;

  /// Called after a seek, so the system's controls can jump too.
  void Function(int positionMs)? onSeeked;

  _Loaded? _loaded;
  _Loaded? _next;

  /// The core asked for the next song (`Preload`).
  bool _preloadDue = false;
  int? _nextFailedUid;
  int _failures = 0;

  /// Streams of the current entry that failed, by address.
  final Set<String> _tried = {};
  bool _retried = false;
  bool _disposed = false;

  ValueListenable<PlaybackState> get state => _state;

  /// The running sleep timer (the core owns it), or null.
  ValueListenable<SleepTimer?> get sleepTimer => _sleep;

  // ------------------------------------------------------------ equalizer and crossfade

  final ValueNotifier<EqChoice> _equalizer;
  final ValueNotifier<CrossfadeChoice> _crossfade;
  final ValueNotifier<String?> _crossfadeNote = ValueNotifier(null);

  /// The equalizer as chosen on this computer (ADR windows-0010).
  ValueListenable<EqChoice> get equalizer => _equalizer;

  /// Crossfade as chosen on this computer.
  ValueListenable<CrossfadeChoice> get crossfade => _crossfade;

  /// What happened to the last song's crossfade, in a sentence for Settings (null: nothing
  /// yet since the app started). Nobody can hear a crossfade from a settings page, so the
  /// app says, as the Android app does.
  ValueListenable<String?> get crossfadeNote => _crossfadeNote;

  /// The fade asked for at the current song's end (0: none), and why not when none.
  int _plannedFadeMs = 0;
  String? _fadeWhyNot;

  /// The last seek landed too near the end for the asked-for fade to be held back.
  bool _seekedNearEnd = false;

  /// While a crossfade is heard: when it ends, on [_clock].
  int _fadingUntil = 0;

  /// Heard from the engine's next buffer; saved by the app.
  void setEqualizer(EqChoice choice) {
    if (_disposed) return;
    _equalizer.value = choice.clean();
    _sendEqualizer();
  }

  void _sendEqualizer() {
    final c = _equalizer.value;
    _audio.setEqualizer(enabled: c.on, gainsDb: c.gainsDb, preampDb: c.preampDb);
  }

  /// From the next song's end: the song already set to follow is set again with the new fade.
  void setCrossfade(CrossfadeChoice choice) {
    if (_disposed) return;
    _crossfade.value = choice.clean();
    _guard(_keepNext);
  }

  void _noteCrossfade(String? text) {
    if (!_disposed) _crossfadeNote.value = text;
  }

  /// Whether the song after the current one fades in, and for how long.
  CrossfadeFacts _facts(_Loaded loaded, QueueEntry? next) {
    final timer = _sleep.value;
    return CrossfadeFacts(
      choice: _crossfade.value,
      // The engine plays only on this computer; music moved to another device stops here.
      onThisDevice: true,
      repeatOne: _now.queue?.repeat == RepeatMode.one,
      current: CrossfadeSong.of(loaded.entry.song),
      next: next == null ? null : CrossfadeSong.of(next.song),
      durationMs: loaded.entry.song.durationMs,
      positionMs: _now.positionMs,
      sleepStopsHere: _stopsAfterThis,
      sleepEndsInMs: timer != null && timer.mode == SleepTimerMode.minutes ? timer.endsAtUtcMs - _clock() : null,
    );
  }

  /// Works out the fade into `next` and remembers what to say about it.
  int _judgeFade(_Loaded loaded, QueueEntry? next) {
    final facts = _facts(loaded, next);
    _plannedFadeMs = CrossfadeRules.fadeMs(facts);
    _fadeWhyNot = CrossfadeRules.whyNot(facts);
    return _plannedFadeMs;
  }

  /// A seek or another song while a crossfade is heard ends it (the engine drops the old
  /// song's end).
  void _crossfadeStopped(String reason) {
    if (_fadingUntil == 0) return;
    if (_clock() < _fadingUntil) _noteCrossfade('The crossfade stopped early: $reason.');
    _fadingUntil = 0;
  }

  /// The song ended: say what happened to its crossfade.
  void _sayCrossfade(_Loaded loaded, AudioEvent event, QueueEntry? following) {
    if (!_crossfade.value.on) return;
    final faded = event.crossfadeMs;
    if (faded > 0) {
      _fadingUntil = _clock() + faded;
      _noteCrossfade('Faded over ${(faded + 500) ~/ 1000} s into the next song.');
    } else if (_plannedFadeMs > 0) {
      _noteCrossfade(_seekedNearEnd ? 'No crossfade: you jumped too close to the end of the song.' : _notReady);
    } else {
      _noteCrossfade(_fadeWhyNot ?? (following == null ? CrossfadeRules.whyNot(_facts(loaded, null)) : _notReady));
    }
  }

  static const _notReady = "No crossfade this time: the next song wasn't ready in time.";

  /// A new song is the current one: its own fade is still to be decided.
  void _newSongForFade() {
    _plannedFadeMs = 0;
    _fadeWhyNot = null;
    _seekedNearEnd = false;
  }

  /// The position now, carried on from the engine's last report while playing.
  int get smoothPositionMs {
    final s = _now;
    if (!s.playing || s.loading || !(_loaded?.started ?? false)) return s.positionMs;
    final since = (_clock() - _positionAt).clamp(0, 700).toInt();
    return min(s.positionMs + since, max(s.durationMs, s.positionMs));
  }
  PlaybackState get _now => _state.value;
  set _now(PlaybackState next) {
    if (!_disposed) _state.value = next;
  }

  // ------------------------------------------------------------ profile

  /// A profile opened: says what the engine plays and shows the queue it left,
  /// paused.
  void profileOpened() {
    _forget();
    _guard(() {
      _core.setPlaybackCapabilities(
        directPlayContainers: _audio.directPlayContainers,
        transcodeCodec: TranscodeCodec.aac,
      );
      _now = PlaybackState(queue: _core.queue(), volume: _now.volume, normalise: _now.normalise);
      _core.setVolumeLevel(level: _now.volume);
    });
    // The timer is the device's: it carries on through a profile switch.
    _guard(() => _timerIs(_core.sleepTimer()));
  }

  /// Closes the open play and stops the sound: before the app quits, or before the
  /// profile closes.
  void shutdown() {
    final loaded = _loaded;
    if (loaded != null && loaded.started) {
      _guard(() => _core.playbackEnded(
            // Quitting or switching profile isn't an interruption (a call, say), which
            // the year recap leaves out: this song was listened to.
            reason: _now.playing ? EndReason.endedBySystem : EndReason.pausedAbandoned,
            listenedMs: loaded.listenedMs,
          ));
    }
    _forget();
    _now = PlaybackState(volume: _now.volume, normalise: _now.normalise);
  }

  void _forget() {
    _endScan();
    _endFade();
    _fadingUntil = 0;
    _audio.stop();
    _loaded = null;
    _next = null;
    _preloadDue = false;
    _nextFailedUid = null;
    _failures = 0;
  }

  // ------------------------------------------------------------ starting songs

  /// Goes up each time the core refuses to play what was asked ([PlaybackState.problem]
  /// says why), so what was pressed can shake.
  int refusals = 0;

  /// Plays `songs` from `start` (an album, a playlist, search results).
  void playSongs(
    List<Song> songs,
    int start,
    StartedFrom from, {
    String? contextId,
    bool shuffle = false,
    int startMs = 0,
  }) {
    if (songs.isEmpty) return;
    final done = _guard(() {
      final ids = Int64List.fromList([for (final s in songs) s.id]);
      final first = shuffle ? _random.nextInt(songs.length) : start.clamp(0, songs.length - 1);
      var queue = _core.play(songIds: ids, startIndex: first, startedFrom: from, contextId: contextId);
      if (shuffle != queue.shuffle) queue = _core.setShuffle(on_: shuffle);
      _failures = 0;
      _show(queue, play: true, reload: true);
      if (startMs > 0) seek(startMs);
    });
    if (!done) refusals++;
  }

  /// Plays the seed, then Autoplay keeps to it (`start_radio`). True when it started.
  bool startRadio(RadioSeed seed, int id) => _guard(() {
        final queue = _core.startRadio(seed: seed, id: id);
        _failures = 0;
        _show(queue, play: true, reload: true);
      });

  /// A click on a lyric line: logged with the play, and the song goes there.
  void tapLyricLine(int index, int startMs) {
    _guard(() => _core.lyricLineTapped(lineIndex: index, lineStartMs: startMs));
    seek(startMs);
  }

  /// Songs left the library or came back, or an edit changed the queue.
  void refreshQueue() {
    if (_now.queue == null) return;
    _guard(() => _onQueue(_core.queue()));
  }

  void playMix(String mixId) => _guard(() {
        final queue = _core.playMix(mix: MixRef(kind: MixRefKind.id, mixId: mixId));
        _failures = 0;
        _show(queue, play: true, reload: true);
      });

  /// The list shuffled with suggestions between (board 35).
  void smartShuffle(List<Song> songs, StartedFrom from, {String? contextId}) {
    if (songs.isEmpty) return;
    _guard(() {
      final queue = _core.smartShuffle(
        songIds: Int64List.fromList([for (final s in songs) s.id]),
        startedFrom: from,
        contextId: contextId,
      );
      _failures = 0;
      _show(queue, play: true, reload: true);
    });
  }

  bool smartShuffleUpNext() => _edit(_core.smartShuffleUpNext);

  void jumpTo(int uid) => _guard(() {
        _failures = 0;
        _show(_core.jumpTo(uid: uid), play: true);
      });

  void replay(int uid) => _guard(() {
        _failures = 0;
        _show(_core.replayFromHistory(uid: uid), play: true);
      });

  // ------------------------------------------------------------ handoff

  /// Another device's music arrives (`HandoffIncoming`): the queue is already in
  /// place; the song is loaded, and starts where the core says.
  void takeOver(HandoffInfo handoff) {
    if (_disposed) return;
    try {
      final queue = _core.queue();
      final entry = handoff.entry ?? queue.current;
      if (entry == null) {
        _core.handoffFailed(transferId: handoff.transferId, reason: "Those songs aren't in this library");
        return;
      }
      final stream = _core.streamFor(songId: entry.song.id, network: Network.wifi);
      final startMs = _core.handoffReady(transferId: handoff.transferId);
      _forget();
      _now = _now.copyWith(queue: queue, clearProblem: true);
      _open(entry, stream, play: handoff.playing, startMs: startMs);
    } on ApiError catch (e) {
      _guard(() => _core.handoffFailed(transferId: handoff.transferId, reason: e.message));
    }
  }

  /// A controlling device's button, done as if pressed here. Queue edits are the
  /// core's own.
  void obey(RemoteCommand command) {
    switch (command.kind) {
      case RemoteCommandKind.play:
        play();
      case RemoteCommandKind.pause:
        pause();
      case RemoteCommandKind.next:
        next();
      case RemoteCommandKind.previous:
        // A phone's swipe goes back; its button restarts first, as here.
        previous(origin: command.swipe ? SkipOrigin.swipe : SkipOrigin.button);
      case RemoteCommandKind.seekTo:
        final to = command.positionMs;
        if (to != null) seek(to);
      case RemoteCommandKind.setVolume:
        final level = command.level;
        if (level != null) setVolume(level);
      default:
        break;
    }
  }

  /// A profile switch that kept the music: the queue moved over, the sound carries on,
  /// and the rest of the song counts for the new profile.
  void keptThroughSwitch() {
    final loaded = _loaded;
    _guard(() {
      _core.setPlaybackCapabilities(
        directPlayContainers: _audio.directPlayContainers,
        transcodeCodec: TranscodeCodec.aac,
      );
      _core.setVolumeLevel(level: _now.volume);
      _onQueue(_core.queue());
      if (loaded != null && identical(loaded, _loaded) && loaded.started) {
        // Counting starts again from here.
        loaded.listenedBefore -= loaded.listenedMs;
        loaded.listenedMs = 0;
        loaded.reportedListenedMs = 0;
        _core.playbackStarted(uid: loaded.entry.uid, utcOffsetMinutes: _utcOffset());
      }
    });
  }

  // ------------------------------------------------------------ transport

  void togglePlayPause() => _now.playing ? pause() : play();

  void play() {
    final current = _now.current;
    if (current == null || _now.playing) return;
    final loaded = _loaded;
    if (loaded == null || loaded.entry.uid != current.uid) {
      // The queue the profile left, or a song that failed while paused.
      _failures = 0;
      _guard(() => _load(current, play: true, startMs: loaded == null ? _now.positionMs : 0));
      return;
    }
    _positionAt = _clock();
    _audio.play();
    _now = _now.copyWith(playing: true, loading: !loaded.started, clearProblem: true);
    if (loaded.started) _guard(() => _core.playbackResumed(positionMs: _now.positionMs));
  }

  void pause() {
    if (!_now.playing) return;
    _endFade();
    _audio.pause();
    _now = _now.copyWith(playing: false, loading: false);
    if (_loaded?.started ?? false) {
      _guard(() => _core.playbackPaused(positionMs: _now.positionMs));
    }
  }

  void next({SkipOrigin origin = SkipOrigin.button}) => _guard(() {
        _failures = 0;
        _show(_core.skipNext(origin: origin), play: _now.playing);
      });

  void previous({SkipOrigin origin = SkipOrigin.button}) => _guard(() {
        final result = _core.skipPrevious(origin: origin, positionMs: _now.positionMs);
        if (result == PreviousResult.restarted) {
          if (_loaded != null) _audio.seek(0);
          _positionAt = _clock();
          _now = _now.copyWith(positionMs: 0);
          onSeeked?.call(0);
        } else {
          _failures = 0;
          _show(_core.queue(), play: _now.playing);
        }
      });

  void seek(int positionMs) {
    final current = _now.current;
    if (current == null) return;
    final to = positionMs.clamp(0, max(0, current.song.durationMs)).toInt();
    _guard(() {
      if (_loaded != null) {
        final from = _now.positionMs;
        _crossfadeStopped('a seek');
        _seekedNearEnd = current.song.durationMs - to < _crossfade.value.seconds * 1000 + _seekMarginMs;
        _audio.seek(to);
        if (_loaded!.started) _core.playbackSeeked(fromMs: from, toMs: to);
      }
      _positionAt = _clock();
      _now = _now.copyWith(positionMs: to);
      onSeeked?.call(to);
    });
  }

  void seekBy(int deltaMs) => seek(_now.positionMs + deltaMs);

  /// A seek this close to the end, plus the fade, leaves the engine too little to hold back.
  static const _seekMarginMs = 4000;

  /// How often a held button moves the song, and how many times faster than
  /// playing it goes.
  static const scanStep = Duration(milliseconds: 250);
  static const scanSpeed = 4;

  /// Previous or Next held: the song runs on or back at four times its speed until
  /// [stopScan]. The core hears of one seek, when it ends.
  void startScan({required bool forward}) {
    _endScan();
    if (_loaded == null) return;
    _scanFrom = _now.positionMs;
    _scanTicks = Timer.periodic(scanStep, (_) => _scan(forward));
  }

  void _scan(bool forward) {
    final current = _now.current;
    if (current == null || _loaded == null) return _endScan();
    // While playing, the song itself moves one step of the four.
    final own = _now.playing ? 1 : 0;
    final delta = scanStep.inMilliseconds * (forward ? scanSpeed - own : -scanSpeed - own);
    // Short of the very end, so letting go doesn't land on the next song.
    final to = (_now.positionMs + delta).clamp(0, max(0, current.song.durationMs - 1000)).toInt();
    _guard(() => _audio.seek(to));
    _positionAt = _clock();
    _now = _now.copyWith(positionMs: to);
  }

  void stopScan() {
    if (_scanTicks == null) return;
    _endScan();
    final loaded = _loaded;
    final to = _now.positionMs;
    if (loaded != null && loaded.started) _guard(() => _core.playbackSeeked(fromMs: _scanFrom, toMs: to));
    onSeeked?.call(to);
  }

  void _endScan() {
    _scanTicks?.cancel();
    _scanTicks = null;
  }

  void setVolume(double level) {
    final v = level.clamp(0.0, 1.0);
    _audio.setVolume(v * _fade.level(smoothPositionMs));
    _now = _now.copyWith(volume: v);
    _guard(() => _core.setVolumeLevel(level: v));
  }

  /// Applies from the next song to be loaded.
  void setNormalise(bool on) {
    _now = _now.copyWith(normalise: on);
    if (_next != null) {
      _dropNext();
      _guard(_keepNext);
    }
  }

  // ------------------------------------------------------------ the queue

  void setShuffle(bool on) => _edit(() => _core.setShuffle(on_: on));

  /// Off, shuffle, Smart shuffle, and off again. With nothing up next there is
  /// nothing to be smart about, so shuffle goes straight off.
  void cycleShuffle() {
    final queue = _now.queue;
    if (!(queue?.shuffle ?? false)) {
      setShuffle(true);
    } else if (queue!.smartShuffle || queue.upNext.isEmpty || !smartShuffleUpNext()) {
      setShuffle(false);
    }
  }

  void setRepeat(RepeatMode mode) => _edit(() => _core.setRepeat(mode: mode));

  void cycleRepeat() => setRepeat(switch (_now.queue?.repeat ?? RepeatMode.off) {
        RepeatMode.off => RepeatMode.all,
        RepeatMode.all => RepeatMode.one,
        RepeatMode.one => RepeatMode.off,
      });

  void setAutoplay(bool on) => _edit(() => _core.setAutoplay(enabled: on));

  void remove(int uid) => _edit(() => _core.removeFromQueue(uid: uid));

  /// `toIndex` is the place in Up next once the song has been taken out.
  void move(int uid, int toIndex) => _edit(() => _core.moveInQueue(uid: uid, toIndex: toIndex));

  void clearUpNext() => _edit(_core.clearUpNext);

  void undo() => _edit(_core.undoQueue);

  bool playNext(List<Song> songs) =>
      _edit(() => _core.playNext(songIds: Int64List.fromList([for (final s in songs) s.id])));

  bool addToQueue(List<Song> songs) =>
      _edit(() => _core.addToUpNext(songIds: Int64List.fromList([for (final s in songs) s.id])));

  bool _edit(QueueState Function() change) => _guard(() => _onQueue(change()));

  // ------------------------------------------------------------ the sleep timer

  /// Starts a timer, replacing any other. Null: the core refused, and `problem` says why.
  SleepTimer? setSleepTimer(SleepTimerSpec spec) => _changeTimer(() => _core.setSleepTimer(spec: spec));

  SleepTimer? extendSleepTimer(int minutes) => _changeTimer(() => _core.extendSleepTimer(minutes: minutes));

  /// The cancelled timer, for Undo.
  SleepTimer? cancelSleepTimer() {
    SleepTimer? cancelled;
    _guard(() {
      cancelled = _core.cancelSleepTimer();
      _timerIs(null);
    });
    return cancelled;
  }

  SleepTimer? restoreSleepTimer(SleepTimer timer) => _changeTimer(() => _core.restoreSleepTimer(timer: timer));

  SleepTimer? _changeTimer(SleepTimer Function() change) {
    SleepTimer? made;
    _guard(() {
      final timer = change();
      made = timer;
      // A new end: a fade that runs starts again from the core's next plan.
      _endFade();
      _timerIs(timer);
    });
    return made;
  }

  void _timerIs(SleepTimer? timer) {
    if (_disposed) return;
    _sleep.value = timer;
    if (timer == null) _endFade();
    _sleepExpiry?.cancel();
    _sleepExpiry = null;
    if (timer != null && timer.mode == SleepTimerMode.minutes) {
      // The player's reports run the fade. This is for an end that comes while paused
      // or with no reports at all.
      final wait = max<int>(0, timer.endsAtUtcMs - _clock()) + 1500;
      _sleepExpiry = Timer(Duration(milliseconds: wait), () {
        if (_sleep.value?.endsAtUtcMs == timer.endsAtUtcMs) _finishSleep();
      });
    }
    _keepNext();
  }

  /// No next song past the sleep timer's stop point.
  bool get _stopsAfterThis {
    final uid = _loaded?.entry.uid;
    return _fade.phase == FadePhase.songEnd || (uid != null && _sleep.value?.stopAfterUid == uid);
  }

  void _tickSleep(_Loaded loaded, int positionMs) {
    if (_sleep.value == null || !_now.playing) return;
    final before = _fade.phase;
    _fade.update(_core.sleepFadePlan(positionMs: positionMs, durationMs: loaded.entry.song.durationMs), positionMs);
    if (_fade.fading) {
      _fadeTicks ??= Timer.periodic(fadeStep, (_) => _fadeTick());
    } else if (before != FadePhase.idle) {
      _fadeTicks?.cancel();
      _fadeTicks = null;
      _audio.setVolume(_now.volume);
    }
    if (before != _fade.phase) _keepNext();
    if (_fade.fading) _fadeTick();
  }

  void _fadeTick() {
    if (!_fade.fading) return;
    final at = smoothPositionMs;
    _audio.setVolume(_now.volume * _fade.level(at));
    if (_fade.timeIsUp(at)) _finishSleep();
  }

  void _endFade() {
    _fadeTicks?.cancel();
    _fadeTicks = null;
    if (!_fade.fading) return;
    _fade.clear();
    _audio.setVolume(_now.volume);
  }

  /// The timer's end: pause, and the play is closed as ended by the system, never a
  /// skip. Play then starts a new play of the song from here.
  void _finishSleep() {
    _guard(() {
      final loaded = _loaded;
      if (_now.playing) {
        _audio.pause();
        _now = _now.copyWith(playing: false, loading: false);
        if (loaded?.started ?? false) _core.playbackPaused(positionMs: _now.positionMs);
      }
      _core.sleepTimerEnded(listenedMs: loaded?.listenedMs ?? 0);
      if (loaded?.started ?? false) {
        _audio.stop();
        _loaded = null;
        _next = null;
        _preloadDue = false;
      }
      _endFade();
      _timerIs(_core.sleepTimer());
    });
  }

  // ------------------------------------------------------------ the core's events

  void onCoreEvent(CoreEvent event) {
    switch (event.kind) {
      case EventKind.queueChanged || EventKind.nowPlaying:
        // Read afresh: an event can be older than what was just done here.
        _guard(() => _onQueue(_core.queue()));
      case EventKind.sleepTimerChanged:
        _guard(() => _timerIs(event.sleepTimer));
      case EventKind.preload:
        final entry = event.preload;
        if (entry == null || _loaded == null) return;
        _guard(() {
          final target = _songAfterThis();
          if (target?.uid != entry.uid) return;
          _preloadDue = true;
          _keepNext();
        });
      default:
        break;
    }
  }

  void _onQueue(QueueState queue) {
    final loaded = _loaded;
    if (loaded != null && queue.current?.uid != loaded.entry.uid) {
      // Something else moved the queue (the current song left the library, say).
      _show(queue, play: _now.playing);
      return;
    }
    _now = _now.copyWith(queue: queue);
    _keepNext();
  }

  /// Makes the queue's current song the loaded one.
  void _show(QueueState queue, {required bool play, bool reload = false}) {
    final entry = queue.current;
    if (entry == null) {
      _forget();
      _now = _now.copyWith(queue: queue, playing: false, loading: false, positionMs: 0);
      return;
    }
    if (!reload && _loaded?.entry.uid == entry.uid) {
      _now = _now.copyWith(queue: queue);
      if (play) this.play();
      _keepNext();
      return;
    }
    _now = _now.copyWith(queue: queue, positionMs: 0, clearProblem: true);
    _load(entry, play: play);
  }

  void _load(QueueEntry entry, {required bool play, int startMs = 0}) {
    _endScan();
    _next = null;
    _preloadDue = false;
    _nextFailedUid = null;
    _tried.clear();
    _retried = false;
    final StreamInfo stream;
    try {
      stream = _core.streamFor(songId: entry.song.id, network: Network.wifi);
    } on ApiError catch (e) {
      // Signed out, say. Nothing plays, and the sentence says why.
      _audio.stop();
      _loaded = null;
      _now = _now.copyWith(playing: false, loading: false, problem: e.message);
      return;
    }
    _open(entry, stream, play: play, startMs: startMs);
  }

  void _open(QueueEntry entry, StreamInfo stream, {required bool play, required int startMs}) {
    final ticket = _audio.load(
      id: entry.uid,
      stream: stream,
      gainDb: _gain(entry),
      startMs: startMs,
      certificate: certificate(stream),
      play: play,
    );
    _crossfadeStopped('the song changed');
    _newSongForFade();
    _loaded = _Loaded(entry, ticket, stream);
    _positionAt = _clock();
    _now = _now.copyWith(playing: play, loading: play, positionMs: startMs);
  }

  double? _gain(QueueEntry entry) => _now.normalise ? replayGainFor(_now.queue, entry) : null;

  /// The certificate trusted for the stream's server, and the request counted in
  /// "What this app connects to".
  String? certificate(StreamInfo stream) {
    if (stream.local) return null;
    _core.recordConnection(url: stream.url);
    return _core.trustedCertificate(url: stream.url);
  }

  // ------------------------------------------------------------ the next song

  /// What plays when the current song ends by itself.
  QueueEntry? _songAfterThis() {
    final queue = _now.queue;
    if (queue?.repeat == RepeatMode.one) return queue?.current;
    return _core.nextTarget().song;
  }

  void _keepNext() {
    final loaded = _loaded;
    if (loaded != null && _stopsAfterThis) {
      _plannedFadeMs = 0;
      _fadeWhyNot = CrossfadeRules.sleepEndsHere;
      _dropNext();
      return;
    }
    if (loaded == null || !_preloadDue) return;
    final target = _songAfterThis();
    if (target == null || target.uid == _nextFailedUid) {
      _judgeFade(loaded, null);
      _dropNext();
      return;
    }
    // ADR windows-0010: whether the next song fades in, by the Android app's rules.
    final fade = _judgeFade(loaded, target);
    final next = _next;
    if (next != null && next.crossfadeMs == fade) {
      if (next.entry.uid == target.uid) return;
      if (next.entry.song.id == target.song.id) {
        // The same song under a new uid (Autoplay refilled): keep what is loading.
        next.entry = target;
        return;
      }
    }
    try {
      final stream = _core.streamFor(songId: target.song.id, network: Network.wifi);
      final ticket = _audio.setNext(
        id: target.uid,
        stream: stream,
        gainDb: _gain(target),
        certificate: certificate(stream),
        crossfadeMs: fade,
      );
      _next = ticket == 0 ? null : (_Loaded(target, ticket, stream)..crossfadeMs = fade);
    } on ApiError {
      // It is tried again as the current song, and says why then.
      _dropNext();
    }
  }

  void _dropNext() {
    if (_next == null) return;
    _audio.clearNext();
    _next = null;
  }

  // ------------------------------------------------------------ the engine's events

  void _onAudio(AudioEvent event) {
    if (_disposed) return;
    if (event.kind == AudioEventKind.output) {
      _onOutput(event);
      return;
    }
    if (_next != null && event.ticket == _next!.ticket) {
      if (event.kind == AudioEventKind.nextFailed) {
        _nextFailedUid = _next!.entry.uid;
        _next = null;
      }
      return;
    }
    final loaded = _loaded;
    if (loaded == null || event.ticket != loaded.ticket) return;
    _guard(() {
      switch (event.kind) {
        case AudioEventKind.started:
          _onStarted(loaded);
        case AudioEventKind.position:
          _onPosition(loaded, event);
        case AudioEventKind.buffering:
          _now = _now.copyWith(loading: _now.playing && event.buffering);
        case AudioEventKind.ended:
          _onEnded(loaded, event);
        case AudioEventKind.failed:
          _onFailed(loaded, event);
        case AudioEventKind.ready || AudioEventKind.nextFailed || AudioEventKind.output:
          break;
      }
    });
  }

  void _onStarted(_Loaded loaded) {
    _failures = 0;
    _positionAt = _clock();
    _now = _now.copyWith(loading: false, clearProblem: true);
    if (loaded.started) return;
    loaded.started = true;
    _core.playbackStarted(uid: loaded.entry.uid, utcOffsetMinutes: _utcOffset());
  }

  void _onPosition(_Loaded loaded, AudioEvent event) {
    loaded.listenedMs = loaded.listenedBefore + event.listenedMs;
    _positionAt = _clock();
    _now = _now.copyWith(positionMs: event.positionMs);
    if (!loaded.started) return;
    // The engine tells twice a second; the core wants about once.
    if (loaded.listenedMs - loaded.reportedListenedMs >= 900 ||
        (event.positionMs - loaded.reportedPositionMs).abs() >= 900) {
      loaded.reportedListenedMs = loaded.listenedMs;
      loaded.reportedPositionMs = event.positionMs;
      _core.playbackProgress(positionMs: event.positionMs, listenedMs: loaded.listenedMs);
    }
    _tickSleep(loaded, event.positionMs);
  }

  void _onEnded(_Loaded loaded, AudioEvent event) {
    final listened = loaded.listenedBefore + event.listenedMs;
    // The uid held as the song ended: the stop point moves once the queue does.
    final sleepStops = _fade.fading || _sleep.value?.stopAfterUid == loaded.entry.uid;
    final prepared = _next;
    _endScan();
    _loaded = null;
    _next = null;
    _preloadDue = false;
    // A song too short to have said it started still counts.
    if (!loaded.started) {
      _core.playbackStarted(uid: loaded.entry.uid, utcOffsetMinutes: _utcOffset());
    }
    // With a crossfade, `listened` already counts the end heard under the next song: the
    // play reads as an ordinary finish, once.
    final following = _core.playbackEnded(reason: EndReason.finished, listenedMs: listened);
    _sayCrossfade(loaded, event, following);
    final queue = _core.queue();
    _now = _now.copyWith(queue: queue, positionMs: 0);
    if (sleepStops) {
      // Pause with the next song loaded.
      _audio.stop();
      _endFade();
      _now = _now.copyWith(playing: false, loading: false);
      _core.sleepTimerEnded(listenedMs: 0);
      _timerIs(_core.sleepTimer());
      if (following != null) _load(following, play: false);
      return;
    }
    if (following == null) {
      _audio.stop();
      _now = _now.copyWith(playing: false, loading: false);
      return;
    }
    final same = prepared != null &&
        (prepared.entry.uid == following.uid || prepared.entry.song.id == following.song.id);
    if (same && _audio.currentTicket() == prepared.ticket) {
      // Gapless (or fading in): it is already playing. Its `started` event reports it.
      prepared.entry = following;
      _loaded = prepared;
      _tried.clear();
      _retried = false;
      _nextFailedUid = null;
      _newSongForFade();
      return;
    }
    _load(following, play: _now.playing);
  }

  void _onFailed(_Loaded loaded, AudioEvent event) {
    final listened = loaded.listenedBefore + event.listenedMs;
    final at = max(event.positionMs, 0);
    final playing = _now.playing;
    if (event.failure == AudioFailKind.network) {
      // Another server's copy first, then the same stream once more.
      _tried.add(loaded.stream.url);
      final copy = _core
          .streamFallbacks(songId: loaded.entry.song.id, network: Network.wifi)
          .where((s) => !_tried.contains(s.url))
          .firstOrNull;
      final again = copy ?? (_retried ? null : loaded.stream);
      if (again != null) {
        if (copy == null) _retried = true;
        _next = null;
        _preloadDue = false;
        _open(loaded.entry, again, play: playing, startMs: at);
        _loaded!
          ..started = loaded.started
          ..listenedBefore = listened
          ..listenedMs = listened
          ..reportedListenedMs = listened;
        return;
      }
    }
    final title = loaded.entry.song.title;
    final why = switch (event.failure) {
      AudioFailKind.network => "The server can't be reached",
      AudioFailKind.unauthorized => 'Sign in to this server again',
      AudioFailKind.notFound => "The server doesn't have it",
      AudioFailKind.certificate => "The server's certificate is not trusted",
      AudioFailKind.unsupported => "This computer can't play this format",
      AudioFailKind.file || null => "The file can't be read",
    };
    _audio.stop();
    _loaded = null;
    _next = null;
    _preloadDue = false;
    if (!playing) {
      // Nobody is waiting: Play tries it again, and the queue stays.
      _now = _now.copyWith(loading: false, positionMs: at, problem: "Couldn't play $title. $why.");
      return;
    }
    _failures++;
    final stop = _failures >= maxFailures || event.failure == AudioFailKind.unauthorized;
    if (!loaded.started) {
      _core.playbackStarted(uid: loaded.entry.uid, utcOffsetMinutes: _utcOffset());
    }
    final following = _core.playbackEnded(reason: EndReason.error, listenedMs: listened);
    _now = _now.copyWith(queue: _core.queue(), positionMs: 0);
    if (following != null && !stop && following.uid != loaded.entry.uid) {
      _load(following, play: true);
      _now = _now.copyWith(problem: 'Skipped $title. $why.');
    } else {
      _now = _now.copyWith(playing: false, loading: false, problem: "Couldn't play $title. $why.");
    }
  }

  void _onOutput(AudioEvent event) {
    if (event.available) {
      if (_now.problem == noOutput) _now = _now.copyWith(clearProblem: true);
      return;
    }
    if (_now.playing) {
      _guard(() => _core.playbackInterrupted(kind: InterruptionKind.outputChanged));
      pause();
    }
    _now = _now.copyWith(problem: noOutput);
  }

  static const noOutput = 'No sound output. Connect one and press Play.';

  /// True when `body` ran to its end.
  bool _guard(void Function() body) {
    if (_disposed) return false;
    try {
      body();
      return true;
    } on ApiError catch (e) {
      // The core's sentence is written for people and holds no address or token.
      _now = _now.copyWith(loading: false, problem: e.message);
      return false;
    }
  }

  void dispose() {
    _disposed = true;
    _endScan();
    _fadeTicks?.cancel();
    _sleepExpiry?.cancel();
    _sleep.dispose();
    _equalizer.dispose();
    _crossfade.dispose();
    _crossfadeNote.dispose();
    unawaited(_events.cancel());
    _audio.dispose();
    _state.dispose();
  }
}
