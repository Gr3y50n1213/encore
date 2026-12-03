// The player against a stand-in core and engine: what it loads, what it tells the
// core, and what it does when songs end or fail.
import 'package:encore/core/artwork_store.dart';
import 'package:encore/core/token_store.dart';
import 'package:encore/desktop/media_bridge.dart';
import 'package:encore/player/loudness.dart';
import 'package:encore/player/player_controller.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

void main() {
  late FakeCore core;
  late FakeAudio audio;
  late PlayerController player;

  setUp(() {
    core = FakeCore();
    audio = FakeAudio();
    player = PlayerController(core, audio, utcOffsetMinutes: () => 60);
    player.profileOpened();
    core.log.clear();
    audio.log.clear();
  });

  tearDown(() => player.dispose());

  PlaybackState now() => player.state.value;

  /// Plays the three songs and lets the first start.
  Load start() {
    player.playSongs(core.songsList, 0, StartedFrom.album);
    final load = audio.loads.single;
    audio.tell(AudioEventKind.started, load.ticket);
    return load;
  }

  void preload() => player.onCoreEvent(CoreEvent(
        kind: EventKind.preload,
        preload: core.state.upNext.firstOrNull ?? core.state.current,
        syncDone: 0,
        syncTotal: 0,
      ));

  test('a song is loaded, reported when it starts, and its progress told about once a second', () {
    final load = start();
    expect(load.play, isTrue);
    expect(load.id, core.state.current!.uid);
    expect(core.log, contains('started ${load.id}'));
    for (final ms in [500, 1000, 1500, 2000]) {
      audio.tell(AudioEventKind.position, load.ticket, position: ms, listened: ms);
    }
    expect(core.log.where((l) => l.startsWith('progress')), ['progress 1000 1000', 'progress 2000 2000']);
    expect(now().positionMs, 2000);
    expect(now().playing, isTrue);
    expect(now().loading, isFalse);
  });

  test('pause, resume, seek and the button back', () {
    start();
    player.togglePlayPause();
    expect(now().playing, isFalse);
    player.togglePlayPause();
    player.seek(90000);
    player.previous();
    expect(core.log, containsAllInOrder(['paused', 'resumed', 'seeked 0 90000', 'skipPrevious button']));
    expect(audio.log, containsAllInOrder(['pause', 'play', 'seek 90000', 'seek 0']));
    expect(now().positionMs, 0);
  });

  test('the next song is prepared on Preload, and taken over when the first ends', () {
    final first = start();
    expect(audio.nexts, isEmpty);
    preload();
    final next = audio.nexts.single;
    final second = core.state.upNext.first;
    expect(next.id, second.uid);

    audio.playing = next.ticket;
    audio.tell(AudioEventKind.ended, first.ticket, position: 200000, listened: 200000);
    audio.tell(AudioEventKind.started, next.ticket);
    expect(core.log, containsAllInOrder(['ended finished 200000', 'started ${second.uid}']));
    // Not loaded again: it was already playing.
    expect(audio.loads, hasLength(1));
    expect(now().current!.uid, second.uid);
    // A late event of the first song changes nothing.
    audio.tell(AudioEventKind.position, first.ticket, position: 1, listened: 1);
    expect(now().positionMs, 0);
  });

  test('a change to the queue after Preload replaces the next song', () {
    start();
    preload();
    player.playNext([core.songsList.last]);
    expect(audio.nexts, hasLength(2));
    expect(audio.nexts.last.id, core.state.upNext.first.uid);
  });

  test('an engine that did not join the next song gets it loaded', () {
    final first = start();
    audio.tell(AudioEventKind.ended, first.ticket, listened: 200000);
    expect(audio.loads, hasLength(2));
    expect(audio.loads.last.play, isTrue);
  });

  test('a network failure tries the other copy, then once more, then moves on', () {
    final first = start();
    core.fallbacks = [FakeCore.stream(1, 'https://other.example.test/1')];
    audio.tell(AudioEventKind.failed, first.ticket, position: 5000, listened: 5000, failure: AudioFailKind.network);
    expect(audio.loads.last.url, 'https://other.example.test/1');
    expect(audio.loads.last.startMs, 5000);
    audio.tell(AudioEventKind.failed, audio.loads.last.ticket,
        position: 6000, listened: 1000, failure: AudioFailKind.network);
    expect(audio.loads, hasLength(3));
    audio.tell(AudioEventKind.failed, audio.loads.last.ticket,
        position: 6000, listened: 0, failure: AudioFailKind.network);
    // The play is closed with all that was heard, and the next song starts.
    expect(core.log, contains('ended error 6000'));
    expect(audio.loads, hasLength(4));
    expect(audio.loads.last.id, core.state.current!.uid);
    expect(now().problem, startsWith('Skipped Song 1.'));
  });

  test('three songs failing in a row stop playback', () {
    start();
    for (var i = 0; i < PlayerController.maxFailures; i++) {
      audio.tell(AudioEventKind.failed, audio.loads.last.ticket, failure: AudioFailKind.unsupported);
    }
    expect(now().playing, isFalse);
    expect(now().problem, contains("can't play this format"));
  });

  test('a failure while paused keeps the queue', () {
    final first = start();
    player.pause();
    audio.tell(AudioEventKind.failed, first.ticket, position: 7000, failure: AudioFailKind.network);
    audio.tell(AudioEventKind.failed, audio.loads.last.ticket, position: 7000, failure: AudioFailKind.network);
    expect(core.log.where((l) => l.startsWith('ended')), isEmpty);
    expect(now().current!.song.id, 1);
    player.play();
    expect(audio.loads.last.startMs, 7000);
  });

  test('repeat one prepares the same entry again', () {
    final first = start();
    player.setRepeat(RepeatMode.one);
    player.onCoreEvent(CoreEvent(kind: EventKind.preload, preload: core.state.current, syncDone: 0, syncTotal: 0));
    expect(audio.nexts.single.id, first.id);
  });

  test('losing the sound output pauses, and says so', () {
    start();
    audio.tell(AudioEventKind.output, 0);
    expect(now().playing, isFalse);
    expect(now().problem, PlayerController.noOutput);
    expect(core.log, contains('interrupted outputChanged'));
    audio.tell(AudioEventKind.output, 0, available: true);
    expect(now().problem, isNull);
  });

  test('a song the core refuses says why and loads nothing', () {
    core.failures['stream'] = const ApiError(kind: ErrorKind.sessionExpired, message: 'Sign in again');
    player.playSongs(core.songsList, 0, StartedFrom.album);
    expect(audio.loads, isEmpty);
    expect(now().problem, 'Sign in again');
    expect(now().playing, isFalse);
  });

  test('quitting closes the open play', () {
    start();
    player.shutdown();
    expect(core.log.last, startsWith('ended endedBySystem'));
  });

  test("the album's gain in an album run, else the song's own, only when asked", () {
    final songs = [song(1, trackGain: -3, albumGain: -6), song(2, trackGain: -4, albumGain: -6)];
    final queue = QueueState(
      history: const [],
      current: core.entry(songs[0]),
      upNext: [core.entry(songs[1])],
      autoplay: const [],
      shuffle: false,
      smartShuffle: false,
      repeat: RepeatMode.off,
      autoplayEnabled: false,
      canUndo: false,
    );
    expect(replayGainFor(queue, queue.current!), -6);
    expect(replayGainFor(null, queue.current!), -3);
    expect(runsInto(song(1), song(3)), isFalse);
    expect(runsInto(song(1), song(2, album: 2)), isFalse);

    core.songsList[0] = song(1, trackGain: -3);
    core.songsList[1] = song(2, album: 2, trackGain: -4);
    start();
    expect(audio.loads.last.gainDb, isNull);
    player.setNormalise(true);
    player.next();
    expect(audio.loads.last.gainDb, -4);
  });

  test('the media controls hear what plays and drive the player', () async {
    final media = FakeMedia();
    final bridge = MediaBridge(player, media, coverPath: (_) async => '/tmp/cover', onQuit: () {});
    start();
    await bridge.settled;
    await Future<void>.delayed(Duration.zero);
    await bridge.settled;
    expect(media.tracks.last!.title, 'Song 1');
    expect(media.tracks.last!.artPath, '/tmp/cover');
    expect(media.statuses.last.state, DesktopPlayState.playing);
    expect(media.statuses.last.canNext, isTrue);

    media.press(DesktopCommandKind.playPause);
    await bridge.settled;
    expect(media.statuses.last.state, DesktopPlayState.paused);
    media.press(DesktopCommandKind.seekTo, position: 30000);
    media.press(DesktopCommandKind.next);
    media.press(DesktopCommandKind.setVolume, volume: 0.5);
    await bridge.settled;
    expect(media.seeks, [30000]);
    expect(core.log, contains('skipNext keyboard'));
    expect(audio.volume, 0.5);
    bridge.dispose();
  });

  test("a cover's file name follows the picture, not the sign-in", () {
    String mark(String url) => ArtworkStore.pictureMark(url);
    const base = 'https://music.example.test/rest/getCoverArt?id=al-1&size=320';
    expect(mark('$base&t=one&s=two'), mark('$base&t=three&s=four'));
    expect(mark(base), isNot(mark(base.replaceFirst('al-1', 'al-2'))));
  });

  test('tokens go to the secret store; without one the person is told', () async {
    final secrets = FakeSecrets();
    final store = TokenStore(secrets);
    await store.save('p1/1', 'made-up-token');
    expect(secrets.kept, {'p1/1': 'made-up-token'});
    expect(store.problem, isNull);
    expect(store.toString(), isNot(contains('made-up-token')));
    await store.save('p1/1', '');
    expect(secrets.kept, isEmpty);

    final without = TokenStore(FakeSecrets(broken: true));
    await without.save('p1/1', 'made-up-token');
    expect(without.problem, startsWith(TokenStore.unsaved));
    expect(without.problem, isNot(contains('made-up-token')));
    // Held for this run.
    expect(await without.read('p1/1'), 'made-up-token');
  });
}
