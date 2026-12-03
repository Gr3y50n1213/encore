// Stand-ins for the core, the sound, the secret store and the media controls, with
// made-up music. integration_test/ runs the real ones.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show Int32List;

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/core/bridge.dart';
import 'package:encore/core/downloads.dart';
import 'package:encore/core/folders.dart';
import 'package:encore/core/preferences.dart';
import 'package:encore/core/token_store.dart';
import 'package:encore/desktop/media_bridge.dart';
import 'package:encore/desktop/power.dart';
import 'package:encore/player/audio_backend.dart';
import 'package:encore/recap/saver.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/recap_pages.dart' show todayProvider;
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

  /// The app's name, as the bridge gives it; pictures set the real one.
  String brand = 'Name from the core';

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
    smartShuffle: false,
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
    bool? smart,
    RepeatMode? repeat,
    bool? autoplayEnabled,
  }) =>
      state = QueueState(
        history: history ?? state.history,
        current: current ?? state.current,
        upNext: upNext ?? state.upNext,
        autoplay: const [],
        shuffle: shuffle ?? state.shuffle,
        smartShuffle: smart ?? state.smartShuffle,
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
          ProfileSummary(
            profileId: 'p1',
            displayName: 'Listener',
            credentials: const [CredentialKey(sourceId: 1, key: 'p1/1')],
            initials: 'L',
            locked: false,
            active: openId == 'p1',
            needsSignIn: false,
          ),
        ...others,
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
      offset == 0 ? [for (final id in lists.keys) _summary(id)] : const [];

  // playlists and likes, kept in memory
  final Map<int, ({String name, List<int?> songs})> lists = {
    1: (name: 'Examples', songs: [1, 2, 3]),
    2: (name: 'Quiet', songs: []),
  };
  final List<int> liked = [];
  final Map<String, void Function()> _undos = {};
  int _edit = 0;

  Song _song(int id) => songsList.firstWhere((s) => s.id == id);

  PlaylistSummary _summary(int id) {
    final songs = lists[id]!.songs;
    return PlaylistSummary(id: id, name: lists[id]!.name, songCount: songs.length, durationMs: songs.length * 200000);
  }

  EditResult _done(void Function() back, {int added = 0, int already = 0, int? playlist}) {
    final id = 'edit-${++_edit}';
    _undos[id] = back;
    return EditResult(
      editId: id,
      added: added,
      alreadyThere: already,
      playlistId: playlist,
      undoUntilUtcMs: DateTime.now().millisecondsSinceEpoch + 10000,
    );
  }

  void Function() _keep(int id) {
    final was = (name: lists[id]!.name, songs: [...lists[id]!.songs]);
    return () => lists[id] = was;
  }

  @override
  Int64List playlistCover({required int playlistId}) {
    final ids = <int>[
      for (final id in lists[playlistId]?.songs ?? const <int?>[]) ?id,
    ];
    return Int64List.fromList(ids.isEmpty ? ids : [ids.first]);
  }

  @override
  PlaylistDetail playlist({required int playlistId}) {
    final list = lists[playlistId];
    if (list == null) throw const ApiError(kind: ErrorKind.notFound, message: 'No such playlist');
    return PlaylistDetail(
      playlist: _summary(playlistId),
      entries: [
        for (final (i, id) in list.songs.indexed) PlaylistEntry(position: i, song: id == null ? null : _song(id)),
      ],
    );
  }

  @override
  Future<ArtworkPalette?> playlistPalette({required int playlistId}) async => null;

  @override
  DropPreview dropPreview({required DropTarget target, required Int64List songIds}) {
    final album = target.kind == DropTargetKind.album;
    final there = switch (target.kind) {
      DropTargetKind.playlist => songIds.where((s) => lists[target.id]!.songs.contains(s.toInt())).length,
      DropTargetKind.likedSongs => songIds.where((s) => liked.contains(s.toInt())).length,
      _ => 0,
    };
    return DropPreview(
      count: songIds.length,
      alreadyThere: there,
      needsConfirm: songIds.length > 100,
      suggestedName: target.kind == DropTargetKind.newPlaylist ? 'Album 1' : null,
      refusal: album ? DropRefusal.albumsTakeNoSongs : null,
      refusalReason: album ? 'Albums take no songs' : null,
    );
  }

  @override
  EditResult addTo({required DropTarget target, required Int64List songIds, int? position, required bool allowDuplicates}) {
    final ids = [for (final s in songIds) s.toInt()];
    log.add('addTo ${target.kind.name} ${target.id ?? '-'} $ids ${position ?? '-'}');
    switch (target.kind) {
      case DropTargetKind.playlist:
        final id = target.id!;
        final back = _keep(id);
        final fresh = [for (final s in ids) if (allowDuplicates || !lists[id]!.songs.contains(s)) s];
        lists[id]!.songs.insertAll(position ?? lists[id]!.songs.length, fresh);
        return _done(back, added: fresh.length, already: ids.length - fresh.length, playlist: id);
      case DropTargetKind.newPlaylist:
        final id = lists.keys.reduce((a, b) => a > b ? a : b) + 1;
        lists[id] = (name: 'Album 1', songs: [...ids]);
        return _done(() => lists.remove(id), added: ids.length, playlist: id);
      case DropTargetKind.likedSongs:
        return like(songIds: songIds);
      case DropTargetKind.playNext:
        playNext(songIds: songIds);
        return _done(() {}, added: ids.length);
      case DropTargetKind.upNext:
        final next = [...state.upNext];
        next.insertAll(position ?? next.length, [for (final s in ids) entry(_song(s))]);
        _queue(upNext: next);
        return _done(() {}, added: ids.length);
      case DropTargetKind.album:
        throw const ApiError(kind: ErrorKind.notAllowed, message: 'Albums take no songs');
    }
  }

  @override
  EditResult like({required Int64List songIds}) {
    final was = [...liked];
    final fresh = [for (final s in songIds) if (!liked.contains(s.toInt())) s.toInt()];
    liked.insertAll(0, fresh);
    log.add('like $fresh');
    return _done(() => liked..clear()..addAll(was), added: fresh.length, already: songIds.length - fresh.length);
  }

  @override
  EditResult unlike({required Int64List songIds}) {
    final was = [...liked];
    for (final s in songIds) {
      liked.remove(s.toInt());
    }
    log.add('unlike ${songIds.toList()}');
    return _done(() => liked..clear()..addAll(was));
  }

  @override
  List<bool> areLiked({required Int64List songIds}) => [for (final s in songIds) liked.contains(s.toInt())];

  @override
  List<Song> likedSongs({required int offset, required int limit}) =>
      offset == 0 ? [for (final id in liked) _song(id)] : const [];

  @override
  EditResult removeFromPlaylist({required int playlistId, required List<int> positions}) {
    final back = _keep(playlistId);
    for (final p in [...positions]..sort((a, b) => b - a)) {
      lists[playlistId]!.songs.removeAt(p);
    }
    log.add('removeFromPlaylist $playlistId $positions');
    return _done(back, playlist: playlistId);
  }

  @override
  EditResult moveInPlaylist({required int playlistId, required int fromPosition, required int toPosition}) {
    final back = _keep(playlistId);
    final songs = lists[playlistId]!.songs;
    final moved = songs.removeAt(fromPosition);
    songs.insert(toPosition, moved);
    log.add('moveInPlaylist $playlistId $fromPosition $toPosition');
    return _done(back, playlist: playlistId);
  }

  @override
  EditResult renamePlaylist({required int playlistId, required String name}) {
    final back = _keep(playlistId);
    lists[playlistId] = (name: name, songs: lists[playlistId]!.songs);
    log.add('rename $playlistId $name');
    return _done(back, playlist: playlistId);
  }

  @override
  EditResult deletePlaylist({required int playlistId}) {
    lists.remove(playlistId);
    log.add('delete $playlistId');
    return _done(() {});
  }

  @override
  void undo({required String editId}) {
    log.add('undo $editId');
    _undos.remove(editId)?.call();
  }

  // smart picks and the library
  @override
  QueueState startRadio({required RadioSeed seed, required int id}) {
    log.add('radio ${seed.name} $id');
    return _queue(history: [], current: entry(songsList.first), upNext: []);
  }

  @override
  WhyThisSong whyThisSong({required int songId}) => const WhyThisSong(
        reasons: [PickReason(kind: ReasonKind.finishedOften, count: 4, of: 5)],
        soundsLike: [],
      );
  @override
  void moreLikeThis({required int songId}) => log.add('more $songId');
  @override
  void fewerLikeThis({required int songId}) => log.add('fewer $songId');
  @override
  NotInterestedItem notInterestedSong({required int songId, required NotInterestedReason reason}) {
    log.add('notInterested $songId ${reason.name}');
    return NotInterestedItem(songId: songId, label: 'Song', reason: reason, addedUtcMs: 0);
  }

  @override
  NotInterestedItem notInterestedArtist({required String artist, required NotInterestedReason reason}) {
    log.add('notInterested $artist ${reason.name}');
    return NotInterestedItem(artist: artist, label: artist, reason: reason, addedUtcMs: 0);
  }

  @override
  void removeNotInterested({required NotInterestedItem item}) => log.add('interested again');
  @override
  int removeFromLibrary({required Int64List songIds}) {
    log.add('removeFromLibrary ${songIds.toList()}');
    songsList.removeWhere((s) => songIds.contains(s.id));
    return songIds.length;
  }

  // lyrics
  SongLyrics? words;
  OnlineLyrics online = const OnlineLyrics(
    enabled: false,
    provider: 'LRCLIB',
    state: OnlineLyricsState.off,
    privacy: '',
  );
  @override
  Future<SongLyrics?> lyrics({required int songId}) async => words;
  @override
  Future<SongLyrics?> refreshLyrics({required int songId}) async {
    log.add('refreshLyrics $songId');
    return words;
  }

  @override
  OnlineLyrics onlineLyrics() => online;
  @override
  void lyricLineTapped({required int lineIndex, required int lineStartMs}) => log.add('line $lineIndex $lineStartMs');

  // the sleep timer
  SleepTimer? timer;
  SleepFadePlan plan = const SleepFadePlan(action: SleepFadeAction.keepPlaying, fadeFromMs: 0, fadeMs: 0);
  @override
  SleepTimer? sleepTimer() => timer;
  @override
  SleepTimer setSleepTimer({required SleepTimerSpec spec}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    log.add('sleep ${spec.mode.name} ${spec.minutes}');
    return timer = SleepTimer(
      mode: spec.mode,
      setUtcMs: now,
      endsAtUtcMs: now + (spec.minutes > 0 ? spec.minutes * 60000 : 200000),
      stopAfterUid: spec.mode == SleepTimerMode.minutes ? null : state.current?.uid,
      fadeMs: 10000,
    );
  }

  @override
  SleepTimer extendSleepTimer({required int minutes}) {
    log.add('extend $minutes');
    final t = timer!;
    return timer = SleepTimer(
      mode: SleepTimerMode.minutes,
      setUtcMs: t.setUtcMs,
      endsAtUtcMs: t.endsAtUtcMs + minutes * 60000,
      fadeMs: t.fadeMs,
    );
  }

  @override
  SleepTimer? cancelSleepTimer() {
    log.add('cancelSleep');
    final was = timer;
    timer = null;
    return was;
  }

  @override
  SleepTimer restoreSleepTimer({required SleepTimer timer}) {
    log.add('restoreSleep');
    return this.timer = timer;
  }

  @override
  SleepFadePlan sleepFadePlan({required int positionMs, required int durationMs}) => plan;
  @override
  void sleepTimerEnded({required int listenedMs}) {
    log.add('sleepEnded $listenedMs');
    timer = null;
  }
  @override
  Future<ArtworkPalette?> albumPalette({required int albumId}) async => null;
  @override
  ArtworkRequest artwork({required ArtworkOf of, required int id, required int sizePx}) {
    final file = artworkFile?.call(of, id);
    if (file == null) throw const ApiError(kind: ErrorKind.notFound, message: 'No picture');
    return ArtworkRequest(url: Uri.file(file).toString(), headers: const []);
  }
  @override
  SearchResults search({required String query}) => SearchResults(
        songs: [
          for (final s in songsList)
            if (s.title.toLowerCase().contains(query.toLowerCase())) s,
        ],
        albums: const [],
        artists: [
          for (final a in foundArtists)
            if (a.name.toLowerCase().contains(query.toLowerCase())) a,
        ],
        playlists: const [],
        lyrics: const [],
      );

  /// The artists a search finds.
  List<ArtistSummary> foundArtists = const [];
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
    _fail('play');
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
  QueueState setShuffle({required bool on_}) => _queue(shuffle: on_, smart: false);
  @override
  QueueState smartShuffleUpNext() {
    log.add('smartShuffleUpNext');
    return _queue(shuffle: true, smart: true);
  }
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
  List<RecapSong> recapSongs({required List<String> songKeys}) => [
        for (final key in songKeys)
          RecapSong(
            songKey: key,
            song: recapLibrary == null ? songsList.first : recapLibrary![key],
            fallbackStartMs: 3000,
            snippetMs: 12000,
            crossfadeMs: 400,
            playableNow: recapPlayable,
          ),
      ];

  /// The library's songs by recap key; null: every key is the first song.
  Map<String, Song>? recapLibrary;
  bool recapPlayable = true;

  /// A picture file for a cover; null: there is none.
  String? Function(ArtworkOf of, int id)? artworkFile;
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

  // ------------------------------------------------------------ stage D5

  @override
  StreamQuality streamQuality({required Network network}) => StreamQuality.original;
  @override
  void setStreamQuality({required Network network, required StreamQuality quality}) {}

  /// Profiles beside the first, for switching.
  List<ProfileSummary> others = [];
  bool guest = false;
  bool learning = true;
  bool privateListening = false;
  bool syncMine = true;
  ExplicitFilter explicit = const ExplicitFilter(
    hideExplicit: false,
    pinNeededToTurnOff: false,
    markedSongs: 0,
    sources: [],
  );
  SyncStatus companion = const SyncStatus(state: SyncState.notConnected, pending: 0);
  List<CompanionDevice> devices = const [];
  List<FoundCompanion> found = const [];
  OutputDevices outputs = const OutputDevices(state: OutputState.noCompanion, devices: []);
  Set<int> savedSongs = {};
  final List<DownloadTarget> kept = [];
  List<MixSummary> capsules = const [];
  List<RemovedSong> removed = [];
  bool mixesOn = true;
  int mixHour = 6;
  bool recapOn = true;
  String recapJson = '{"kind":"none","noneReason":"notEnoughPlays","beats":[]}';
  String pin = '1234';
  String openId = 'p1';
  bool connected = true;

  DownloadedItem _item(DownloadTarget t) => DownloadedItem(
        target: t,
        title: 'Song ${t.id}',
        subtitle: '',
        state: DownloadState.saved,
        saved: 1,
        total: 1,
        failed: 0,
        bytes: BigInt.from(1 << 20),
        auto: false,
        addedUtcMs: 0,
      );

  DownloadSettings settings = DownloadSettings(
    quality: StreamQuality.original,
    wifiOnly: true,
    removeUnplayed: false,
    likedSongs: false,
    smartDownloads: false,
    cacheLimitBytes: BigInt.from(1 << 30),
  );

  @override
  int removeUnplayedDownloads() => 0;
  @override
  int refreshSmartDownloads() => 0;
  @override
  void setConnectivity({required bool online, required Network network, required List<String> cachedKeys}) =>
      connected = online;
  @override
  void stopDownloads() {}
  @override
  DownloadMarks downloadMarks() => DownloadMarks(
        savedSongIds: Int64List.fromList(savedSongs.toList()),
        pendingSongIds: Int64List(0),
        failedSongIds: Int64List(0),
        playableOfflineSongIds: Int64List.fromList(savedSongs.toList()),
        items: [for (final t in kept) _item(t)],
        online: connected,
      );
  @override
  DownloadedItem download({required DownloadTarget target}) {
    log.add('download ${target.kind.name} ${target.mixId ?? target.id}');
    kept.add(target);
    if (target.kind == DownloadKind.song) savedSongs.add(target.id);
    return _item(target);
  }

  @override
  void removeDownload({required DownloadTarget target}) {
    log.add('removeDownload ${target.kind.name} ${target.id}');
    kept.remove(target);
    savedSongs.remove(target.id);
  }

  @override
  DownloadsOverview downloadsOverview() => DownloadsOverview(
        usedBytes: BigInt.from(kept.length << 20),
        songCount: savedSongs.length,
        items: [for (final t in kept) _item(t)],
        queued: 0,
        failed: 0,
        settings: settings,
      );
  @override
  void setDownloadSettings({required DownloadSettings settings}) {
    log.add('downloadSettings smart=${settings.smartDownloads}');
    this.settings = settings;
  }

  @override
  OutputDevices outputDevices() => outputs;
  @override
  Future<void> handOffTo({required String deviceId}) async => log.add('handOff $deviceId');
  @override
  Future<void> pullFrom({required String deviceId}) async => log.add('pull $deviceId');
  @override
  void dismissContinue({required String deviceId}) => log.add('dismiss $deviceId');
  @override
  OutputDevice? controlOnly({required String deviceId}) =>
      outputs.devices.where((d) => d.deviceId == deviceId).firstOrNull;
  @override
  void stopRemoteControl() => log.add('stopRemote');
  @override
  Future<void> remoteCommand({required String deviceId, required RemoteCommand command}) async =>
      log.add('remote $deviceId ${command.kind.name} ${command.songIds.join(',')}');
  @override
  int handoffReady({required String transferId}) {
    log.add('handoffReady $transferId');
    return 42000;
  }

  @override
  void handoffFailed({required String transferId, required String reason}) => log.add('handoffFailed $transferId');

  @override
  List<PendingDelete> pendingProfileDeletes() => const [];
  @override
  ListeningState listeningState() => ListeningState(
        mode: guest ? ListeningMode.guest : ListeningMode.normal,
        learning: learning,
        privateListening: privateListening,
        guest: guest,
      );
  @override
  ListeningState setLearning({required bool on_}) {
    log.add('learning $on_');
    learning = on_;
    return listeningState();
  }

  @override
  ListeningState setPrivateListening({required bool on_}) {
    log.add('private $on_');
    privateListening = on_;
    return listeningState();
  }

  @override
  bool syncListening() => syncMine;
  @override
  void setSyncListening({required bool on_}) => syncMine = on_;
  @override
  Future<HouseholdLearning> householdLearning() async =>
      const HouseholdLearning(available: false, enabled: false, others: 0, privacy: '');
  @override
  ExplicitFilter explicitFilter() => explicit;
  @override
  ExplicitFilter setHideExplicit({required bool hide_, String? pin}) {
    log.add('explicit $hide_ ${pin ?? ''}');
    return explicit = ExplicitFilter(
      hideExplicit: hide_,
      pinNeededToTurnOff: explicit.pinNeededToTurnOff,
      markedSongs: explicit.markedSongs,
      sources: explicit.sources,
    );
  }

  @override
  List<ContactedAddress> connections() => const [];
  @override
  int clearListeningHistory() {
    log.add('clearHistory');
    return 3;
  }

  @override
  void deletePastRecaps() => log.add('deletePastRecaps');
  @override
  Future<void> backupProfile({required String profileId, required String destPath}) async =>
      log.add('backup $profileId');

  @override
  void unlockProfile({required String profileId, String? pin}) {
    // No PIN: the system's own check passed, as the core takes it.
    if (pin != null && pin != this.pin) throw const ApiError(kind: ErrorKind.notAllowed, message: 'Wrong PIN');
    log.add('unlock $profileId');
  }

  @override
  Future<QueueState> switchProfile({
    required String profileId,
    required List<SourceToken> tokens,
    required bool keepPlaying,
  }) async {
    log.add('switch $profileId keep=$keepPlaying');
    openId = profileId;
    openedWith = profileId;
    return state;
  }

  @override
  QueueState startGuest() {
    log.add('startGuest');
    guest = true;
    return state;
  }

  @override
  QueueState endGuest() {
    log.add('endGuest');
    guest = false;
    return state;
  }

  @override
  SyncStatus syncStatus() => companion;
  @override
  Future<List<FoundCompanion>> discoverCompanions({required int timeoutMs}) async => found;
  @override
  Future<SyncStatus> connectCompanion({required String url}) async {
    log.add('connectCompanion $url');
    return companion = SyncStatus(state: SyncState.idle, pending: 0, serverUrl: url);
  }

  @override
  Future<List<CompanionDevice>> companionDevices() async => devices;
  @override
  Future<void> revokeDevice({required String deviceId}) async => log.add('revoke $deviceId');
  @override
  List<ServerProblem> serverProblems() => const [];

  @override
  MixSettings mixSettings() => MixSettings(enabled: mixesOn, refreshHour: mixHour);
  @override
  MixSettings setMixSettings({required bool enabled, required int refreshHour}) {
    log.add('mixSettings $enabled $refreshHour');
    mixesOn = enabled;
    mixHour = refreshHour;
    return mixSettings();
  }

  List<HiddenMix> hidden = const [];
  @override
  List<HiddenMix> hiddenMixes() => hidden;
  @override
  void unhideMix({required String mixId}) {
    log.add('unhide $mixId');
    hidden = [for (final m in hidden) if (m.mixId != mixId) m];
  }

  @override
  Adventurousness adventurousness() => Adventurousness.balanced;
  @override
  SuggestionStats suggestionStats() => const SuggestionStats(sinceUtcMs: 0, shelves: []);
  @override
  List<NotInterestedItem> notInterestedList() => const [];
  @override
  List<RemovedSong> removedFromLibrary() => removed;
  @override
  int restoreToLibrary({required List<String> songKeys}) {
    log.add('restore ${songKeys.join(',')}');
    removed = [for (final r in removed) if (!songKeys.contains(r.songKey)) r];
    return songKeys.length;
  }

  @override
  List<MixSummary> timeCapsules({required bool southern}) => capsules;

  MixSummary mixSummary(String id, {String title = 'Evening Mix', MixKind kind = MixKind.strongest}) => MixSummary(
        mixId: id,
        kind: kind,
        title: title,
        subtitle: 'The Examples',
        coverSongIds: Int64List.fromList([1]),
        songCount: songsList.length,
        pinned: false,
        madeUtcMs: 0,
      );

  @override
  MixPage mix({required String mixId}) => MixPage(
        summary: mixSummary(mixId),
        songs: [for (final s in songsList) MixSong(song: s, newToYou: false)],
      );
  @override
  void pinMix({required String mixId, required bool pinned}) => log.add('pin $mixId $pinned');
  @override
  void renameMix({required String mixId, required String title}) => log.add('renameMix $mixId $title');
  @override
  void notInThisMix({required String mixId, required int songId}) => log.add('notInMix $mixId $songId');

  @override
  bool recapEnabled() => recapOn;
  @override
  void setRecapEnabled({required bool enabled}) => recapOn = enabled;
  @override
  Future<Int32List> recapKeptYears() async => Int32List.fromList([2025]);
  @override
  Future<String> recap({
    required int year,
    required List<String> packs,
    required bool southern,
    required int utcOffsetMinutes,
  }) async =>
      recapJson;
  @override
  Future<String> recapMonth({
    required int year,
    required int month,
    required List<String> packs,
    required bool southern,
    required int utcOffsetMinutes,
  }) async =>
      recapJson;
  @override
  RecapProgress? recapProgress({required int year}) => recapPlace;
  RecapProgress? recapPlace;
  @override
  RecapProgress setRecapProgress({required int year, required int card, required bool finished}) {
    log.add('recapProgress $year $card $finished');
    return RecapProgress(year: year, card: card, finished: finished, updatedUtcMs: 0);
  }

  // Sound analysis, moods, genres and the artist page.
  bool soundOn = false;
  bool soundWaitsForPower = false;

  /// A run goes on until it is stopped.
  bool soundTakesLong = false;
  Completer<SoundRun>? soundRun;
  int analysed = 0;
  List<MoodTile> moodTiles = const [];
  List<GenreSummary> genreList = const [];
  List<ArtistSummary> similar = const [];
  int lyricsToKeep = 0;

  @override
  void setSoundModel({required String path}) => log.add('soundModel');
  @override
  SoundSettings soundSettings() => SoundSettings(enabled: soundOn, wifiOnly: true, chargingOnly: soundWaitsForPower);
  @override
  void setSoundSettings({required SoundSettings settings}) {
    soundOn = settings.enabled;
    soundWaitsForPower = settings.chargingOnly;
    log.add('sound $soundOn');
  }

  @override
  SoundStatus soundStatus() => SoundStatus(
        settings: soundSettings(),
        songs: songsList.length,
        analysed: analysed,
        unavailable: 0,
        running: soundRun != null,
        modelLoaded: true,
        bytesEstimate: BigInt.zero,
        minutesEstimate: 0,
      );
  @override
  Future<SoundRun> runSoundAnalysis({required Network network, required PowerState power}) async {
    log.add('analyse');
    expect(power.charging && !power.batterySaver, isTrue);
    const done = SoundRun(analysed: 0, unreadable: 0, remaining: 0, stop: SoundStop.done);
    if (!soundTakesLong) return done;
    soundRun = Completer<SoundRun>();
    return soundRun!.future;
  }

  @override
  void stopSoundAnalysis() {
    if (soundRun == null) return;
    log.add('stopSound');
    soundRun!.complete(const SoundRun(analysed: 0, unreadable: 0, remaining: 1, stop: SoundStop.stopped));
    soundRun = null;
  }
  @override
  int deleteSoundAnalysis() {
    log.add('deleteSound');
    final n = analysed;
    analysed = 0;
    return n;
  }

  @override
  List<MoodTile> moods() => moodTiles;
  @override
  Future<bool> trainRankerIfDue() async {
    log.add('train');
    return false;
  }

  @override
  Future<int> fetchLyricsAhead({required int maxSongs}) async {
    log.add('lyricsAhead');
    final n = lyricsToKeep < maxSongs ? lyricsToKeep : maxSongs;
    lyricsToKeep -= n;
    return n;
  }

  @override
  GuestSession? guestSession() => guest ? const GuestSession(startedUtcMs: 0, endsIfIdleUtcMs: 0) : null;
  @override
  List<GenreSummary> genres() => genreList;
  @override
  List<Song> genreSongs({required String genre, required int offset, required int limit}) =>
      offset == 0 && genreList.any((g) => g.name == genre) ? songsList : const [];
  @override
  ArtistDetail artist({required int artistId}) => const ArtistDetail(
        artist: ArtistSummary(id: 1, name: 'The Examples', albumCount: 1),
        albums: [_album],
      );
  @override
  List<Song> artistSongs({required int artistId, required int offset, required int limit}) =>
      offset == 0 ? songsList : const [];
  @override
  List<Song> artistTopSongs({required int artistId, required int limit}) => songsList.reversed.take(limit).toList();
  @override
  List<ArtistSummary> similarArtists({required int artistId, required int limit}) => similar;
  @override
  SearchResults searchDownloaded({required String query}) {
    final found = search(query: query);
    return SearchResults(
      songs: [for (final s in found.songs) if (savedSongs.contains(s.id)) s],
      albums: const [],
      artists: const [],
      playlists: const [],
      lyrics: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Load {
  Load(this.ticket, this.id, this.url, this.startMs, this.play, this.gainDb, {this.crossfadeMs = 0});
  final int ticket;
  final int id;
  final String url;
  final int startMs;
  final bool play;
  final double? gainDb;

  /// As a next song: how long it was asked to fade in (0: gapless).
  final int crossfadeMs;
}

class FakeAudio implements AudioBackend {
  final _events = StreamController<AudioEvent>.broadcast(sync: true);
  final List<Load> loads = [];
  final List<Load> nexts = [];
  final List<String> log = [];
  int _ticket = 0;
  int? playing;
  double volume = 1;

  /// The equalizer as last set: on, the ten bands, the preamp.
  (bool, List<double>, double)? equalizer;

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
  int setNext({required int id, required StreamInfo stream, double? gainDb, String? certificate, int crossfadeMs = 0}) {
    nexts.add(Load(++_ticket, id, stream.url, 0, true, gainDb, crossfadeMs: crossfadeMs));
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
  void setEqualizer({required bool enabled, required List<double> gainsDb, required double preampDb}) =>
      equalizer = (enabled, [...gainsDb], preampDb);
  @override
  void stop() => log.add('stop');
  @override
  int? currentTicket() => playing;
  @override
  void dispose() => log.add('dispose');

  void tell(
    AudioEventKind kind,
    int ticket, {
    int position = 0,
    int listened = 0,
    int crossfade = 0,
    AudioFailKind? failure,
    bool available = false,
  }) =>
      _events.add(AudioEvent(
        kind: kind,
        ticket: ticket,
        id: 0,
        positionMs: position,
        listenedMs: listened,
        crossfadeMs: crossfade,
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
  String appName() => core.brand;
  @override
  String greeting() => 'Hello from the core.';
  @override
  String version() => '9.9.9';
  @override
  Directory folder() => Directory.systemTemp;

  int free = 0;

  @override
  Future<int> freeSpace() async => free;

  @override
  Future<bool> online(List<String> servers) async => true;
}

/// The whole app over the stand-ins.
class Harness {
  Harness({
    bool signedIn = false,
    bool brokenKeyring = false,
    bool brokenCore = false,
    RecapSaver? saver,
    PowerProbe? power,
    DateTime? today,
  })  : today = today ?? DateTime(2026, 6, 15),
        core = FakeCore(signedInAlready: signedIn),
        secrets = FakeSecrets(broken: brokenKeyring) {
    if (signedIn) secrets.kept['p1/1'] = 'made-up-token';
    container = ProviderContainer(
      overrides: [
        coreBridgeProvider.overrideWithValue(FakeBridge(core, broken: brokenCore)),
        secretBackendProvider.overrideWithValue(secrets),
        audioBackendProvider.overrideWithValue(() => audio),
        mediaBackendProvider.overrideWithValue(null),
        preferencesProvider.overrideWithValue(Preferences.inMemory()),
        networkProbeProvider.overrideWithValue(null),
        powerProbeProvider.overrideWithValue(power),
        todayProvider.overrideWithValue(() => this.today),
        foldersProvider.overrideWithValue(UserFolders(base: Directory.systemTemp)),
        urlOpenerProvider.overrideWithValue((url) async => opened.add(url)),
        if (saver != null) recapSaverProvider.overrideWithValue(saver),
      ],
    );
  }

  /// The computer's day: outside the recap's season unless a test says otherwise.
  final DateTime today;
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
