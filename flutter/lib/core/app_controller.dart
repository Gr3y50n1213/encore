import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../desktop/media_bridge.dart';
import '../player/audio_backend.dart';
import '../player/player_controller.dart';
import 'artwork_store.dart';
import 'bridge.dart';
import 'preferences.dart';
import 'token_store.dart';

/// The native core, or a fake in widget tests.
final coreBridgeProvider = Provider<CoreBridge>((ref) => NativeCoreBridge());

/// The system's secret store. The service name is the entries' prefix there.
final secretBackendProvider =
    Provider<SecretBackend>((ref) => SystemSecretBackend('uk.gcartee.encore'));

final tokenStoreProvider = Provider<TokenStore>((ref) => TokenStore(ref.watch(secretBackendProvider)));

/// Makes the audio engine (tests give a silent one or a stand-in).
final audioBackendProvider = Provider<AudioBackend Function()>((ref) => EngineAudioBackend.new);

/// Makes the system's media controls; null in tests that have none.
final mediaBackendProvider = Provider<Future<MediaBackend> Function(String appName)?>(
  (ref) => SystemMediaBackend.start,
);

/// Opens a web page in the person's browser (Plex's sign-in page).
final urlOpenerProvider = Provider<Future<void> Function(String url)>((ref) => openInBrowser);

/// Only `https` pages, passed as an argument and never through a shell.
Future<void> openInBrowser(String url) async {
  if (Uri.tryParse(url)?.scheme != 'https') return;
  if (Platform.isWindows) {
    await Process.start('rundll32', ['url.dll,FileProtocolHandler', url], mode: ProcessStartMode.detached);
  } else {
    await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
  }
}

enum StartPhase { starting, ready, failed }

@immutable
class AppState {
  const AppState({
    this.phase = StartPhase.starting,
    this.appName = '',
    this.greeting = '',
    this.coreVersion = '',
    this.problem = '',
    this.core,
    this.profileId,
    this.notice,
  });

  final StartPhase phase;

  /// The name, the sentence and the version are the core's own words.
  final String appName;
  final String greeting;
  final String coreVersion;

  /// Why the core could not start.
  final String problem;

  final Encore? core;

  /// The open profile, or null before the first sign-in.
  final String? profileId;

  /// Something about the sign-in or the system worth saying, once.
  final String? notice;

  AppState copyWith({String? profileId, String? notice, bool clearNotice = false}) => AppState(
        phase: phase,
        appName: appName,
        greeting: greeting,
        coreVersion: coreVersion,
        problem: problem,
        core: core,
        profileId: profileId ?? this.profileId,
        notice: clearNotice ? null : (notice ?? this.notice),
      );
}

/// Starts the core, opens the profile with its saved tokens, and passes the core's
/// events on.
class AppController extends Notifier<AppState> {
  StreamSubscription<CoreEvent>? _events;
  Encore? _core;
  bool _starting = false;

  @override
  AppState build() {
    ref.onDispose(_stop);
    return const AppState();
  }

  Future<void> start() async {
    if (_starting || state.phase == StartPhase.ready) return;
    _starting = true;
    final bridge = ref.read(coreBridgeProvider);
    try {
      await bridge.load();
      final core = bridge.open();
      _core = core;
      ref.read(coreSlotProvider.notifier).set(core);
      final started = AppState(
        phase: StartPhase.ready,
        appName: bridge.appName(),
        greeting: bridge.greeting(),
        coreVersion: bridge.version(),
        core: core,
      );
      _events = core.events().listen(_onEvent);
      // CORE-API "Starting up": open last_active_profile at launch, with its tokens.
      String? opened;
      final last = _tryRead(core.lastActiveProfile);
      if (last != null) opened = await _open(core, last);
      state = AppState(
        phase: StartPhase.ready,
        appName: started.appName,
        greeting: started.greeting,
        coreVersion: started.coreVersion,
        core: core,
        profileId: opened,
        notice: opened == null ? null : ref.read(tokenStoreProvider).problem,
      );
      if (opened != null) _profileOpened();
    } on Object catch (e) {
      state = AppState(
        phase: StartPhase.failed,
        problem: e is ApiError ? e.message : "The app's core could not start. $e",
      );
    } finally {
      _starting = false;
    }
  }

  static T? _tryRead<T>(T Function() read) {
    try {
      return read();
    } on ApiError {
      return null;
    }
  }

  /// Welcome's "I already have a profile": the last one used.
  Future<bool> openExisting() async {
    final core = state.core;
    if (core == null) return false;
    final id = _tryRead(core.lastActiveProfile) ?? _tryRead(core.profiles)?.firstOrNull?.profileId;
    if (id == null) return false;
    final opened = await _open(core, id);
    if (opened == null) return false;
    state = state.copyWith(profileId: opened, notice: ref.read(tokenStoreProvider).problem);
    _profileOpened();
    return true;
  }

  Future<String?> _open(Encore core, String profileId) async {
    try {
      final profile = core.profiles().firstWhere((p) => p.profileId == profileId);
      final tokens = await ref.read(tokenStoreProvider).tokensFor(profile);
      core.openProfile(profileId: profileId, tokens: tokens);
      return profileId;
    } on Object {
      // Locked (a PIN, which comes with stage D5) or gone: Welcome stays, and signing
      // in brings it back.
      return null;
    }
  }

  /// After Connect: the core has opened the profile; keep the token and sync.
  Future<void> signedIn(SignedIn signed) async {
    final core = state.core;
    if (core == null) return;
    final tokens = ref.read(tokenStoreProvider);
    // A second server joins the open profile: the music plays on.
    final joined = state.profileId == signed.profileId;
    await tokens.save(signed.credentialKey, signed.token);
    state = state.copyWith(
      profileId: signed.profileId,
      notice: tokens.problem,
      clearNotice: tokens.problem == null,
    );
    _profileOpened(keepPlayer: joined);
  }

  void _profileOpened({bool keepPlayer = false}) {
    if (!keepPlayer) ref.read(playerProvider).profileOpened();
    // The media controls need the window, so they start once a profile is open (the
    // window is up by then).
    ref.read(mediaProvider);
    ref.read(syncProvider.notifier).changed();
    ref.read(likesProvider.notifier).bump();
    ref.read(playlistsProvider.notifier).bump();
    unawaited(ref.read(syncProvider.notifier).run());
  }

  /// Signs out of one server: its token is revoked there and removed here. Returns
  /// the core's sentence when that failed.
  Future<String?> signOut(int sourceId) async {
    final core = state.core;
    if (core == null) return null;
    final key = _tryRead(core.profiles)
        ?.where((p) => p.active)
        .firstOrNull
        ?.credentials
        .where((c) => c.sourceId == sourceId)
        .firstOrNull
        ?.key;
    String? problem;
    try {
      await core.signOut(sourceId: sourceId);
    } on ApiError catch (e) {
      problem = e.message;
    }
    if (key != null) await ref.read(tokenStoreProvider).delete(key);
    ref.read(syncProvider.notifier).changed();
    return problem;
  }

  void dismissNotice() => state = state.copyWith(clearNotice: true);

  void _onEvent(CoreEvent e) {
    final core = state.core;
    switch (e.kind) {
      case EventKind.syncProgress:
        ref.read(syncProvider.notifier).progress(e.syncDone, e.syncTotal);
      case EventKind.credentialChanged:
        // A token rotated: keep the new one before anything else.
        final credential = e.credential;
        if (credential == null || core == null) return;
        final key = _tryRead(core.profiles)
            ?.where((p) => p.active)
            .firstOrNull
            ?.credentials
            .where((c) => c.sourceId == credential.sourceId)
            .firstOrNull
            ?.key;
        if (key != null) unawaited(ref.read(tokenStoreProvider).save(key, credential.token));
      case EventKind.queueChanged || EventKind.nowPlaying || EventKind.preload || EventKind.sleepTimerChanged:
        if (state.profileId != null) ref.read(playerProvider).onCoreEvent(e);
        // CORE-API: a song's lyrics are fetched when it is next, so they are ready
        // before the view opens.
        final next = e.preload?.song.id;
        if (next != null && core != null) {
          unawaited(core.lyrics(songId: next).then<void>((_) {}).catchError((Object _) {}));
        }
      case EventKind.remoteChange:
        // Another device's likes and playlist edits.
        ref.read(likesProvider.notifier).bump();
        ref.read(playlistsProvider.notifier).bump();
        if (e.remoteChange?.librarySyncSuggested ?? false) {
          unawaited(ref.read(syncProvider.notifier).run());
        }
      default:
        break;
    }
  }

  /// Before the window closes: the open play is closed, and the profile with it.
  Future<void> close() async {
    final core = state.core;
    if (core == null || state.profileId == null) return;
    ref.read(playerProvider).shutdown();
    try {
      core.closeProfile();
    } on Object {
      // Closing is best effort.
    }
  }

  void _stop() {
    unawaited(_events?.cancel());
    try {
      _core?.stopEvents();
    } on Object {
      // Stopping is best effort.
    }
  }
}

final appProvider = NotifierProvider<AppController, AppState>(AppController.new);

/// Holds the core once the controller has started it. The controller reads the player
/// and the library, so they can't depend on the controller itself.
class CoreSlot extends Notifier<Encore?> {
  @override
  Encore? build() => null;

  void set(Encore core) => state = core;
}

final coreSlotProvider = NotifierProvider<CoreSlot, Encore?>(CoreSlot.new);

/// The started core. Screens past the first one are only built once it exists.
final coreProvider = Provider<Encore>((ref) {
  final core = ref.watch(coreSlotProvider);
  if (core == null) throw StateError('The core has not started.');
  return core;
});

final preferencesProvider = Provider<Preferences>(
  (ref) => Preferences.open(ref.watch(coreBridgeProvider).folder()),
);

/// Playback, built on the core's queue and the audio engine.
final playerProvider = Provider<PlayerController>((ref) {
  final prefs = ref.watch(preferencesProvider);
  final player = PlayerController(
    ref.watch(coreProvider),
    ref.watch(audioBackendProvider)(),
    volume: prefs.volume,
    normalise: prefs.normalise,
  );
  player.state.addListener(() {
    prefs.volume = player.state.value.volume;
    prefs.normalise = player.state.value.normalise;
  });
  ref.onDispose(player.dispose);
  return player;
});

final artworkStoreProvider = Provider<ArtworkStore>(
  (ref) => ArtworkStore(
    ref.watch(coreProvider),
    Directory('${ref.watch(coreBridgeProvider).folder().path}/cache/art'),
  ),
);

/// The system's media controls, or null when there are none.
final mediaProvider = FutureProvider<MediaBridge?>(
  (ref) async {
    final start = ref.watch(mediaBackendProvider);
    if (start == null) return null;
    final player = ref.watch(playerProvider);
    final artwork = ref.watch(artworkStoreProvider);
    final bridge = ref.watch(coreBridgeProvider);
    final MediaBackend backend;
    try {
      backend = await start(bridge.appName());
    } on Object {
      // No session bus, or no window: the app plays without them.
      return null;
    }
    final media = MediaBridge(
      player,
      backend,
      coverPath: (songId) async => (await artwork.file(ArtworkOf.song, songId, 320))?.path,
      // The system's Quit asks the app to close, as its close button does.
      onQuit: () => unawaited(ServicesBinding.instance.exitApplication(AppExitType.cancelable)),
    );
    ref.onDispose(media.dispose);
    return media;
  },
  retry: (_, _) => null,
);

/// The library sync (board 06: "Indexing 3,200 of 12,480").
@immutable
class SyncUi {
  const SyncUi({this.running = false, this.done = 0, this.total = 0, this.problem, this.generation = 0});

  final bool running;
  final int done;
  final int total;
  final String? problem;

  /// Goes up whenever the library may have changed, so pages read it again.
  final int generation;
}

class SyncController extends Notifier<SyncUi> {
  @override
  SyncUi build() => const SyncUi();

  Future<void> run() async {
    final core = ref.read(coreSlotProvider);
    if (core == null || state.running) return;
    state = SyncUi(running: true, generation: state.generation);
    try {
      await core.syncLibrary();
      state = SyncUi(generation: state.generation + 1);
    } on ApiError catch (e) {
      state = SyncUi(problem: e.message, generation: state.generation + 1);
    }
  }

  void progress(int done, int total) {
    if (!state.running) return;
    state = SyncUi(running: true, done: done, total: total, generation: state.generation);
  }

  /// Another profile or server: read everything again.
  void changed() => state = SyncUi(
        running: state.running,
        done: state.done,
        total: state.total,
        problem: state.problem,
        generation: state.generation + 1,
      );
}

final syncProvider = NotifierProvider<SyncController, SyncUi>(SyncController.new);

/// Goes up when something it names changed here or on another device, so what shows it
/// reads again without the rest of the library doing so.
class Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// The hearts and Liked Songs.
final likesProvider = NotifierProvider<Revision, int>(Revision.new);

/// Playlists: their names and their songs.
final playlistsProvider = NotifierProvider<Revision, int>(Revision.new);
