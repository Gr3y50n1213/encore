// Stand-ins for the core, the sound, the secret store and the media controls, with
// made-up music. integration_test/ runs the real ones.
import 'dart:async';
import 'dart:io';

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/core/bridge.dart';
import 'package:encore/core/preferences.dart';
import 'package:encore/core/token_store.dart';
import 'package:encore/desktop/media_bridge.dart';
import 'package:encore/player/audio_backend.dart';
import 'package:encore/ui/material.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';

Song song(int id, {String? title, int album = 1, int? track, double? trackGain, double? albumGain}) => Song(
      id: id,
      sourceId: 1,
      title: title ?? 'Song $id',
      artist: 'The Examples',
      albumArtist: 'The Examples',
      albumId: album,
      albumTitle: 'Album $album',
      trackNumber: track ?? id,
      durationMs: 200000,
      hasLyrics: false,
      trackGainDb: trackGain,
      albumGainDb: albumGain,
    );

const _album = AlbumSummary(
  id: 1,
  title: 'Album 1',
  artist: 'The Examples',
  year: 2020,
  songCount: 3,
  durationMs: 600000,
  hasArtwork: false,
  onDevice: false,
);

/// A core with one profile, three songs and a plain queue. Every call that matters
/// is written to [log].
class FakeCore implements Encore {
  FakeCore({this.signedInAlready = false}) : songsList = [song(1), song(2), song(3)];

  /// A profile is there to open at launch.
  bool signedInAlready;
  final List<Song> songsList;
  final List<String> log = [];

  /// What the next calls answer or throw, by name.
  final Map<String, ApiError> failures = {};
  final events_ = StreamController<CoreEvent>.broadcast();
  ServerCheck check = const ServerCheck(
    kind: ServerKind.jellyfin,
    baseUrl: 'https://music.example.test',
    name: 'Example',
    version: '10.11.0',
    serverId: 'server-1',
    plainHttpOnLocalNetwork: false,
  );

  /// An untrusted certificate until it is trusted.
  String? untrusted;
  List<StreamInfo> fallbacks = const [];
  Completer<SignedIn> quickConnect = Completer();
  Completer<List<PlexServerChoice>> plex = Completer();
  String? openedWith;

  QueueState state = const QueueState(
    history: [],
    upNext: [],
    autoplay: [],
    shuffle: false,
    repeat: RepeatMode.off,
    autoplayEnabled: false,
    canUndo: false,
  );
  int _uid = 100;

  QueueEntry entry(Song s) => QueueEntry(uid: ++_uid, song: s, chosenBy: ChosenBy.user);

  QueueState _queue({
    List<QueueEntry>? history,
    QueueEntry? current,
    List<QueueEntry>? upNext,
    bool? shuffle,
    RepeatMode? repeat,
    bool? autoplayEnabled,
  }) =>
      state = QueueState(
        history: history ?? state.history,
        current: current ?? state.current,
        upNext: upNext ?? state.upNext,
        autoplay: const [],
        shuffle: shuffle ?? state.shuffle,
        repeat: repeat ?? state.repeat,
        autoplayEnabled: autoplayEnabled ?? state.autoplayEnabled,
        canUndo: true,
      );

  void _fail(String name) {
    final e = failures[name];
    if (e != null) throw e;
  }

  SignedIn get signedIn => const SignedIn(
        profileId: 'p1',
        sourceId: 1,
        credentialKey: 'p1/1',
        token: 'made-up-token',
        userName: 'Listener',
      );

  SignedIn _signIn(String call) {
    log.add(call);
    signedInAlready = true;
    openedWith = 'p1';
    return signedIn;
  }

  @override
  Stream<CoreEvent> events() => events_.stream;
  @override
  void stopEvents() {}
  @override
  String? lastActiveProfile() => signedInAlready ? 'p1' : null;
  @override
  String? currentProfile() => openedWith;
  @override
  List<ProfileSummary> profiles() => [
        if (signedInAlready)
          const ProfileSummary(
            profileId: 'p1',
            displayName: 'Listener',
            credentials: [CredentialKey(sourceId: 1, key: 'p1/1')],
            initials: 'L',
            locked: false,
            active: true,
            needsSignIn: false,
          ),
      ];
  @override
  void openProfile({required String profileId, required List<SourceToken> tokens}) {
    openedWith = profileId;
    log.add('open $profileId tokens=${tokens.length}');
  }

  @override
  void closeProfile() => log.add('close');
  @override
  List<ServerRow> servers() => const [
        ServerRow(
          sourceId: 1,
          kind: 'jellyfin',
          name: 'Example',
          baseUrl: 'https://music.example.test',
          userName: 'Listener',
          songCount: 3,
          signedIn: true,
        ),
      ];
  @override
  Future<List<SyncResult>> syncLibrary() async => const [];
  @override
  Future<Home> home() async => Home(
        madeForYou: const MixShelf(
          state: MixState.notEnoughPlays,
          mixes: [],
          playsSoFar: 3,
          playsNeeded: 50,
          fromCompanion: false,
        ),
        rediscover: const [],
        recentlyPlayed: [songsList.first],
        deepCuts: const [],
        recentlyAdded: songsList,
        mostPlayed: const [],
      );
  @override
  List<AlbumSummary> albums({required AlbumSort sort, required int offset, required int limit}) =>
      offset == 0 ? const [_album] : const [];
  @override
  AlbumDetail album({required int albumId}) => AlbumDetail(album: _album, songs: songsList);
  @override
  List<Song> songs({required SongSort sort, required int offset, required int limit}) =>
      offset == 0 ? songsList : const [];
  @override
  List<ArtistSummary> artists({required int offset, required int limit}) =>
      offset == 0 ? const [ArtistSummary(id: 1, name: 'The Examples', albumCount: 1)] : const [];
  @override
  List<PlaylistSummary> playlists({required int offset, required int limit}) =>
      offset == 0 ? const [PlaylistSummary(id: 1, name: 'Examples', songCount: 3, durationMs: 600000)] : const [];
  @override
  Future<ArtworkPalette?> albumPalette({required int albumId}) async => null;
  @override
  ArtworkRequest artwork({required ArtworkOf of, required int id, required int sizePx}) =>
      throw const ApiError(kind: ErrorKind.notFound, message: 'No picture');
  @override
  SearchResults search({required String query}) => SearchResults(
        songs: [
          for (final s in songsList)
            if (s.title.toLowerCase().contains(query.toLowerCase())) s,
        ],
        albums: const [],
        artists: const [],
        playlists: const [],
        lyrics: const [],
      );
  @override
  List<String> recentSearches() => const [];

  // connect
  @override
  Future<ServerCheck> checkAddress({required String address}) async {
    log.add('check $address');
    final sha = untrusted;
    if (sha != null) {
      throw ApiError(kind: ErrorKind.certificateUntrusted, message: 'Not trusted', sha256: sha);
    }
    _fail('check');
    return check;
  }

  @override
  void trustCertificate({required String address, required String sha256}) {
    log.add('trust $address $sha256');
    untrusted = null;
  }

  @override
  Future<SignedIn> signIn({required String baseUrl, required String username, required String password}) async {
    _fail('signIn');
    return _signIn('signIn $username');
  }

  @override
  Future<SignedIn> addServer({required String baseUrl, required String username, required String password}) async =>
      _signIn('addServer $username');
  @override
  Future<QuickConnectStart> quickConnectStart({required String baseUrl}) async =>
      const QuickConnectStart(code: 'ABC123', expiresInSeconds: 300);
  @override
  Future<SignedIn> quickConnectWait() async {
    final signed = await quickConnect.future;
    _signIn('quickConnect');
    return signed;
  }

  @override
  void quickConnectCancel() => log.add('quickConnectCancel');
  @override
  Future<PlexLinkStart> plexLinkStart() async => const PlexLinkStart(
        code: 'WXYZ',
        linkUrl: 'https://plex.tv/link',
        authUrl: 'https://app.plex.tv/auth#example',
        expiresInSeconds: 900,
      );
  @override
  Future<List<PlexServerChoice>> plexLinkWait() => plex.future;
  @override
  Future<SignedIn> plexSignIn({required String serverId}) async => _signIn('plexSignIn $serverId');
  @override
  void plexLinkCancel() => log.add('plexLinkCancel');

  // queue
  @override
  QueueState queue() => state;
  @override
  QueueState play({
    required Int64List songIds,
    required int startIndex,
    required StartedFrom startedFrom,
    String? contextId,
  }) {
    final all = [for (final id in songIds) entry(songsList.firstWhere((s) => s.id == id.toInt()))];
    log.add('play $startIndex');
    return _queue(history: [], current: all[startIndex], upNext: all.sublist(startIndex + 1));
  }

  QueueEntry? _advance() {
    final current = state.current;
    if (current == null || state.upNext.isEmpty) return null;
    _queue(history: [...state.history, current], current: state.upNext.first, upNext: state.upNext.sublist(1));
    return state.current;
  }

  @override
  QueueState skipNext({required SkipOrigin origin}) {
    log.add('skipNext ${origin.name}');
    _advance();
    return state;
  }

  PreviousResult previousResult = PreviousResult.restarted;
  @override
  PreviousResult skipPrevious({required SkipOrigin origin, required int positionMs}) {
    log.add('skipPrevious ${origin.name}');
    return previousResult;
  }

  @override
  SkipTarget nextTarget() =>
      SkipTarget(song: state.upNext.firstOrNull, endOfQueue: state.upNext.isEmpty);
  @override
  QueueState setShuffle({required bool on_}) => _queue(shuffle: on_);
  @override
  QueueState setRepeat({required RepeatMode mode}) => _queue(repeat: mode);
  @override
  QueueState setAutoplay({required bool enabled}) => _queue(autoplayEnabled: enabled);
  @override
  QueueState playNext({required Int64List songIds}) => _queue(upNext: [
        for (final id in songIds) entry(songsList.firstWhere((s) => s.id == id.toInt())),
        ...state.upNext,
      ]);
  @override
  QueueState removeFromQueue({required int uid}) =>
      _queue(upNext: [for (final e in state.upNext) if (e.uid != uid) e]);
  @override
  QueueState moveInQueue({required int uid, required int toIndex}) {
    log.add('move $uid $toIndex');
    final moved = state.upNext.firstWhere((e) => e.uid == uid);
    final rest = [for (final e in state.upNext) if (e.uid != uid) e]..insert(toIndex, moved);
    return _queue(upNext: rest);
  }

  // playback
  @override
  StreamInfo streamFor({required int songId, required Network network}) {
    _fail('stream');
    return stream(songId, 'https://music.example.test/stream/$songId');
  }

  static StreamInfo stream(int songId, String url) => StreamInfo(
        songId: songId,
        url: url,
        urlWithApiKey: url,
        headers: const [],
        mayTranscode: false,
        local: false,
        cacheKey: 'c$songId',
      );

  @override
  List<StreamInfo> streamFallbacks({required int songId, required Network network}) => fallbacks;
  @override
  String? trustedCertificate({required String url}) => null;
  @override
  void recordConnection({required String url}) {}
  @override
  void setPlaybackCapabilities({required List<String> directPlayContainers, required TranscodeCodec transcodeCodec}) =>
      log.add('capabilities ${transcodeCodec.name}');
  @override
  void setVolumeLevel({required double level}) {}
  @override
  void playbackStarted({required int uid, required int utcOffsetMinutes}) => log.add('started $uid');
  @override
  void playbackProgress({required int positionMs, required int listenedMs}) =>
      log.add('progress $positionMs $listenedMs');
  @override
  QueueEntry? playbackEnded({required EndReason reason, required int listenedMs}) {
    log.add('ended ${reason.name} $listenedMs');
    if (reason == EndReason.finished && state.repeat == RepeatMode.one) return state.current;
    if (reason == EndReason.finished || reason == EndReason.error) return _advance();
    return state.current;
  }

  @override
  void playbackPaused({required int positionMs}) => log.add('paused');
  @override
  void playbackResumed({required int positionMs}) => log.add('resumed');
  @override
  void playbackSeeked({required int fromMs, required int toMs}) => log.add('seeked $fromMs $toMs');
  @override
  void playbackInterrupted({required InterruptionKind kind}) => log.add('interrupted ${kind.name}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Load {
  Load(this.ticket, this.id, this.url, this.startMs, this.play, this.gainDb);
  final int ticket;
  final int id;
  final String url;
  final int startMs;
  final bool play;
  final double? gainDb;
}

class FakeAudio implements AudioBackend {
  final _events = StreamController<AudioEvent>.broadcast(sync: true);
  final List<Load> loads = [];
  final List<Load> nexts = [];
  final List<String> log = [];
  int _ticket = 0;
  int? playing;
  double volume = 1;

  @override
  Stream<AudioEvent> get events => _events.stream;
  @override
  List<String> get directPlayContainers => const ['flac', 'mp3'];

  @override
  int load({
    required int id,
    required StreamInfo stream,
    required int startMs,
    required bool play,
    double? gainDb,
    String? certificate,
  }) {
    loads.add(Load(++_ticket, id, stream.url, startMs, play, gainDb));
    return playing = _ticket;
  }

  @override
  int setNext({required int id, required StreamInfo stream, double? gainDb, String? certificate}) {
    nexts.add(Load(++_ticket, id, stream.url, 0, true, gainDb));
    return _ticket;
  }

  @override
  void clearNext() => log.add('clearNext');
  @override
  void play() => log.add('play');
  @override
  void pause() => log.add('pause');
  @override
  void seek(int positionMs) => log.add('seek $positionMs');
  @override
  void setVolume(double level) => volume = level;
  @override
  void stop() => log.add('stop');
  @override
  int? currentTicket() => playing;
  @override
  void dispose() {}

  void tell(
    AudioEventKind kind,
    int ticket, {
    int position = 0,
    int listened = 0,
    AudioFailKind? failure,
    bool available = false,
  }) =>
      _events.add(AudioEvent(
        kind: kind,
        ticket: ticket,
        id: 0,
        positionMs: position,
        listenedMs: listened,
        buffering: false,
        available: available,
        failure: failure,
      ));
}

class FakeSecrets implements SecretBackend {
  FakeSecrets({this.broken = false});
  bool broken;
  final Map<String, String> kept = {};

  void _check() {
    if (broken) {
      // What the system's calls throw: a sentence.
      // ignore: only_throw_errors
      throw 'No keyring answered';
    }
  }

  @override
  Future<void> store(String key, String secret) async {
    _check();
    kept[key] = secret;
  }

  @override
  Future<String?> fetch(String key) async {
    _check();
    return kept[key];
  }

  @override
  Future<void> erase(String key) async {
    _check();
    kept.remove(key);
  }
}

class FakeMedia implements MediaBackend {
  final commands_ = StreamController<DesktopMediaCommand>.broadcast(sync: true);
  final List<DesktopTrack?> tracks = [];
  final List<DesktopStatus> statuses = [];
  final List<int> seeks = [];

  @override
  Stream<DesktopMediaCommand> get commands => commands_.stream;
  @override
  Future<void> setTrack(DesktopTrack? track) async => tracks.add(track);
  @override
  Future<void> setStatus(DesktopStatus status) async => statuses.add(status);
  @override
  Future<void> seeked(int positionMs) async => seeks.add(positionMs);
  @override
  String get address => 'fake';
  @override
  void dispose() {}

  void press(DesktopCommandKind kind, {int position = 0, double volume = 0}) => commands_.add(DesktopMediaCommand(
        kind: kind,
        positionMs: position,
        on_: true,
        repeat: DesktopRepeat.all,
        volume: volume,
      ));
}

class FakeBridge implements CoreBridge {
  FakeBridge(this.core, {this.broken = false});

  final FakeCore core;
  final bool broken;

  @override
  Future<void> load() async {
    if (broken) throw StateError('no library');
  }

  @override
  Encore open() => core;
  @override
  String appName() => 'Name from the core';
  @override
  String greeting() => 'Hello from the core.';
  @override
  String version() => '9.9.9';
  @override
  Directory folder() => Directory.systemTemp;
}

/// The whole app over the stand-ins.
class Harness {
  Harness({bool signedIn = false, bool brokenKeyring = false, bool brokenCore = false})
      : core = FakeCore(signedInAlready: signedIn),
        secrets = FakeSecrets(broken: brokenKeyring) {
    if (signedIn) secrets.kept['p1/1'] = 'made-up-token';
    container = ProviderContainer(
      overrides: [
        coreBridgeProvider.overrideWithValue(FakeBridge(core, broken: brokenCore)),
        secretBackendProvider.overrideWithValue(secrets),
        audioBackendProvider.overrideWithValue(() => audio),
        mediaBackendProvider.overrideWithValue(null),
        preferencesProvider.overrideWithValue(Preferences.inMemory()),
        urlOpenerProvider.overrideWithValue((url) async => opened.add(url)),
      ],
    );
  }

  final FakeCore core;
  final FakeAudio audio = FakeAudio();
  final FakeSecrets secrets;
  final List<String> opened = [];
  late final ProviderContainer container;

  Future<void> pump(WidgetTester tester, {Size size = const Size(1000, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const EncoreApp()));
    await settle(tester);
  }

  /// The welcome screen and a playing bar never stop moving, so a few frames, not
  /// "until still".
  static Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}
