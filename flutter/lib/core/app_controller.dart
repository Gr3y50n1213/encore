import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../desktop/media_bridge.dart';
import '../desktop/power.dart';
import '../player/audio_backend.dart';
import '../player/audio_effects.dart';
import '../player/player_controller.dart';
import 'artwork_store.dart';
import 'bridge.dart';
import 'downloads.dart';
import 'handoff.dart';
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

  AppState copyWith({String? profileId, bool clearProfile = false, String? notice, bool clearNotice = false}) => AppState(
        phase: phase,
        appName: appName,
        greeting: greeting,
        coreVersion: coreVersion,
        problem: problem,
        core: core,
        profileId: clearProfile ? null : (profileId ?? this.profileId),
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
      _giveSoundModel(core);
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
      unawaited(finishPendingDeletes());
    } on Object catch (e) {
      state = AppState(
        phase: StartPhase.failed,
        problem: e is ApiError ? e.message : "The app's core could not start. $e",
      );
    } finally {
      _starting = false;
    }
  }

  /// The model the sound analysis reads songs with ships beside the app (core-0019).
  /// A build without it plays all the same, and analyses nothing.
  static void _giveSoundModel(Encore core) {
    final model = soundModelFile();
    if (!model.existsSync()) return;
    try {
      core.setSoundModel(path: model.path);
    } on Object {
      // A damaged file: the analysis says it has no model, and the app starts all
      // the same.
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
      // Locked (the profile picker asks for the PIN) or gone.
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
    if (!joined) _leaving();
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
    ref.read(listeningProvider.notifier).bump();
    ref.read(handoffProvider.notifier).refresh();
    unawaited(ref.read(downloadsProvider.notifier).profileOpened());
    unawaited(ref.read(syncProvider.notifier).run());
  }

  // ------------------------------------------------------------ profiles

  /// Runs a call; null when it worked, else the core's sentence.
  static Future<String?> attempt(FutureOr<void> Function() call) async {
    try {
      await call();
      return null;
    } on ApiError catch (e) {
      return e.message;
    }
  }

  ProfileSummary? profile(String id) => state.core == null
      ? null
      : _tryRead(state.core!.profiles)?.where((p) => p.profileId == id).firstOrNull;

  /// Opens another profile, asking nothing: a locked one needs its PIN. With
  /// `keepPlaying` the queue and the music move over. Null when it worked.
  /// `verified`: the person has just passed Windows Hello, or has this profile open
  /// already; otherwise a locked profile opens only with its PIN.
  Future<String?> switchTo(String profileId, {String? pin, bool verified = false, bool keepPlaying = false}) async {
    final core = state.core;
    final target = profile(profileId);
    if (core == null || target == null) return "That profile isn't on this computer";
    if (profileId == state.profileId) return null;
    if (target.locked && pin == null && !verified) return 'This profile is locked';
    final player = ref.read(playerProvider);
    final from = state.profileId;
    var left = false;
    var stopped = false;
    final problem = await attempt(() async {
      // No PIN tells the core that the system's own check passed.
      if (target.locked) core.unlockProfile(profileId: profileId, pin: verified ? null : pin);
      final tokens = await ref.read(tokenStoreProvider).tokensFor(target);
      if (from == null) {
        core.openProfile(profileId: profileId, tokens: tokens);
        return;
      }
      _leaving();
      left = true;
      if (!keepPlaying) {
        player.shutdown();
        stopped = true;
      }
      await core.switchProfile(profileId: profileId, tokens: tokens, keepPlaying: keepPlaying);
    });
    if (problem != null) {
      // The profile that stays open carries on.
      if (left) _profileOpened(keepPlayer: !stopped);
      return problem;
    }
    state = state.copyWith(profileId: profileId, notice: ref.read(tokenStoreProvider).problem);
    final kept = keepPlaying && from != null;
    if (kept) player.keptThroughSwitch();
    _profileOpened(keepPlayer: kept);
    return null;
  }

  /// What belongs to the open profile alone stops before it changes.
  void _leaving() {
    ref.read(handoffProvider.notifier).stopControl();
    ref.read(handoffProvider.notifier).profileClosed();
    ref.read(downloadsProvider.notifier).profileClosed();
    ref.read(soundProvider.notifier).stop();
  }

  /// No profile is open any more.
  void _closed() => state = state.copyWith(clearProfile: true);

  Future<void> _forgetKeys(Iterable<String> keys) async {
    for (final key in keys) {
      await ref.read(tokenStoreProvider).delete(key);
    }
  }

  /// Stops what plays when `profileId` is the open one; says whether it is.
  bool _stopIfOpen(String profileId) {
    if (profileId != state.profileId) return false;
    _leaving();
    ref.read(playerProvider).shutdown();
    return true;
  }

  /// This computer's copy only; the server's data stays.
  Future<String?> removeProfile(ProfileSummary p) async {
    final core = state.core;
    if (core == null) return null;
    final open = _stopIfOpen(p.profileId);
    final problem = await attempt(() => core.removeProfileFromDevice(profileId: p.profileId));
    if (problem == null) {
      await _forgetKeys([for (final c in p.credentials) c.key]);
      if (open) _closed();
    } else if (open) {
      _profileOpened();
    }
    ref.read(syncProvider.notifier).changed();
    return problem;
  }

  /// Signs the profile out of every server; it stays and reads "Sign in again".
  Future<String?> signOutProfile(ProfileSummary p) async {
    final core = state.core;
    if (core == null) return null;
    final tokens = await ref.read(tokenStoreProvider).tokensFor(p);
    final open = _stopIfOpen(p.profileId);
    var reached = true;
    final problem = await attempt(() async {
      reached = await core.signOutProfile(profileId: p.profileId, tokens: tokens);
    });
    if (problem == null) {
      await _forgetKeys([for (final c in p.credentials) c.key]);
      if (open) _closed();
    } else if (open) {
      _profileOpened();
    }
    ref.read(syncProvider.notifier).changed();
    return problem ?? (reached ? null : "Signed out here. A server couldn't be reached to be told.");
  }

  /// Board 19: deletes the open profile on the companion server and here. What can't
  /// be reached is finished later.
  Future<String?> deleteEverywhere(ProfileSummary p, String typedName) async {
    final core = state.core;
    if (core == null) return null;
    _stopIfOpen(p.profileId);
    ProfileDeletion? done;
    final problem = await attempt(() async {
      done = await core.deleteProfileEverywhereOrQueue(profileId: p.profileId, typedName: typedName);
    });
    final deletion = done;
    if (deletion == null) {
      _profileOpened();
      return problem;
    }
    final keep = deletion.finished ? null : deletion.waiting?.credentialKey;
    await _forgetKeys([for (final c in p.credentials) if (c.key != keep) c.key]);
    _closed();
    ref.read(syncProvider.notifier).changed();
    return null;
  }

  /// At launch and on "Try again": deletions a companion server hasn't heard of yet.
  Future<void> finishPendingDeletes() async {
    final core = state.core;
    if (core == null) return;
    for (final p in _tryRead(core.pendingProfileDeletes) ?? const <PendingDelete>[]) {
      final tokens = ref.read(tokenStoreProvider);
      final token = await tokens.read(p.credentialKey);
      if (token == null) continue;
      await attempt(() async {
        final result = await core.finishProfileDelete(profileId: p.profileId, companionToken: token);
        final renewed = result.token;
        if (result.finished) {
          await tokens.delete(p.credentialKey);
        } else if (renewed != null) {
          await tokens.save(p.credentialKey, renewed);
        }
      });
    }
  }

  Future<String?> cancelPendingDelete(PendingDelete p) async {
    final core = state.core;
    if (core == null) return null;
    final problem = await attempt(() => core.cancelProfileDelete(profileId: p.profileId));
    if (problem == null) await ref.read(tokenStoreProvider).delete(p.credentialKey);
    return problem;
  }

  /// Puts a backup in the profile's place; an open one is closed and opened again.
  Future<String?> restore(ProfileSummary p, String path) async {
    final core = state.core;
    if (core == null) return null;
    final open = _stopIfOpen(p.profileId);
    final problem = await attempt(() => core.restoreProfile(profileId: p.profileId, fromPath: path));
    if (!open) return problem;
    if (problem != null) {
      _profileOpened();
      return problem;
    }
    // The restore closed it.
    _closed();
    // It was open a moment ago.
    return switchTo(p.profileId, verified: true);
  }

  /// Guest: the queue starts empty and the profile's own comes back at the end.
  Future<String?> setGuest(bool on) async {
    final core = state.core;
    if (core == null) return null;
    final player = ref.read(playerProvider)..shutdown();
    final problem = await attempt(() => on ? core.startGuest() : core.endGuest());
    player.profileOpened();
    ref.read(listeningProvider.notifier).bump();
    ref.read(syncProvider.notifier).changed();
    return problem;
  }

  /// The companion server's token is kept by `CredentialChanged`.
  Future<String?> disconnectCompanion() async {
    final core = state.core;
    final id = state.profileId;
    if (core == null || id == null) return null;
    final key = profile(id)?.credentials.where((c) => c.sourceId == 0).firstOrNull?.key;
    final problem = await attempt(core.disconnectCompanion);
    if (problem == null && key != null) await ref.read(tokenStoreProvider).delete(key);
    ref.read(handoffProvider.notifier).profileClosed();
    ref.read(handoffProvider.notifier).refresh();
    return problem;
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
      case EventKind.devicesChanged ||
            EventKind.continueAvailable ||
            EventKind.handoffIncoming ||
            EventKind.handoffConfirmed ||
            EventKind.handoffFailed ||
            EventKind.remoteCommand ||
            EventKind.remoteState:
        if (state.profileId != null) ref.read(handoffProvider.notifier).onEvent(e);
      case EventKind.downloadsChanged:
        final downloads = ref.read(downloadsProvider.notifier)..refresh();
        unawaited(downloads.run());
      case EventKind.downloadProgress:
        ref.read(downloadsProvider.notifier).progress(e.download);
      case EventKind.syncStatusChanged:
        ref.read(companionProvider.notifier).bump();
        ref.read(handoffProvider.notifier).refresh();
      case EventKind.listeningChanged:
        ref.read(listeningProvider.notifier).bump();
      case EventKind.soundAnalysisChanged:
        ref.read(soundProvider.notifier).changed(e.sound);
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
    ref.read(downloadsProvider.notifier).profileClosed();
    ref.read(soundProvider.notifier).stop();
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
    equalizer: EqChoice(
      on: prefs.eqOn,
      preset: EqPreset.byId(prefs.eqPreset),
      custom: prefs.eqCustom ?? EqBands.flat,
      preampDb: prefs.eqPreamp,
    ),
    crossfade: CrossfadeChoice(on: prefs.crossfadeOn, seconds: prefs.crossfadeSeconds),
  );
  player.state.addListener(() {
    prefs.volume = player.state.value.volume;
    prefs.normalise = player.state.value.normalise;
  });
  // ADR windows-0010: kept per computer, like the volume.
  player.equalizer.addListener(() {
    final eq = player.equalizer.value;
    prefs
      ..eqOn = eq.on
      ..eqPreset = eq.preset.id
      ..eqCustom = eq.custom
      ..eqPreamp = eq.preampDb;
  });
  player.crossfade.addListener(() {
    final crossfade = player.crossfade.value;
    prefs
      ..crossfadeOn = crossfade.on
      ..crossfadeSeconds = crossfade.seconds;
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
  static const _lyricsBatch = 25;
  bool _tidying = false;

  @override
  SyncUi build() => const SyncUi();

  Future<void> run() async {
    final core = ref.read(coreSlotProvider);
    if (core == null || state.running) return;
    state = SyncUi(running: true, generation: state.generation);
    try {
      await core.syncLibrary();
      state = SyncUi(generation: state.generation + 1);
      unawaited(_afterSync(core));
    } on ApiError catch (e) {
      state = SyncUi(problem: e.message, generation: state.generation + 1);
    }
  }

  /// What waits for a synced library, quietly (CORE-API): the suggestions learn from
  /// the plays, lyrics are kept so search finds songs by their words before they are
  /// opened, and the sound analysis carries on when it is on.
  Future<void> _afterSync(Encore core) async {
    unawaited(ref.read(soundProvider.notifier).run());
    if (_tidying) return;
    _tidying = true;
    try {
      await core.trainRankerIfDue();
      for (var batch = 0; batch < 2000 && ref.mounted; batch++) {
        if (await core.fetchLyricsAhead(maxSongs: _lyricsBatch) == 0) break;
      }
    } on Object {
      // The profile closed or the server went away: the next sync tries again.
    } finally {
      _tidying = false;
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

/// Where the app's build puts the sound model (flutter/encore_core.cmake).
File soundModelFile([String? executable]) =>
    File('${File(executable ?? Platform.resolvedExecutable).parent.path}/data/yamnet-v1.bin');

/// Sound analysis (Phase 10; ADR core-0019): what the songs sound like, for moods and
/// even volume. The core does the work, one song at a time, while the app is open and
/// the computer is plugged in with battery saver off. The state is what the core last
/// said, or null before it was asked.
class SoundController extends Notifier<SoundStatus?> {
  /// How often the power is looked at while the analysis is on.
  static const powerEvery = Duration(seconds: 30);

  Timer? _watch;

  /// The power stopped it, or kept it from starting: it starts when that changes.
  bool _held = false;

  @override
  SoundStatus? build() {
    ref.onDispose(() => _watch?.cancel());
    return null;
  }

  void changed(SoundStatus? status) {
    if (status != null) {
      state = status;
    } else {
      refresh();
    }
  }

  void refresh() {
    final core = ref.read(coreSlotProvider);
    if (core == null) return;
    try {
      state = core.soundStatus();
    } on ApiError {
      state = null;
    }
  }

  /// Carries on with what waits, when the person turned it on and the power allows.
  Future<void> run() async {
    final core = ref.read(coreSlotProvider);
    if (core == null) return;
    try {
      final settings = core.soundSettings();
      if (!settings.enabled) return _unwatch();
      // Version 1.1.0 turned it on without the charging rule.
      if (!settings.chargingOnly) {
        core.setSoundSettings(
          settings: SoundSettings(enabled: true, wifiOnly: settings.wifiOnly, chargingOnly: true),
        );
      }
      if (ref.read(powerProbeProvider) != null) {
        _watch ??= Timer.periodic(powerEvery, (_) => unawaited(checkPower()));
      }
      final power = await _power();
      if (!ref.mounted) return;
      if (!power.allows) {
        _held = true;
      } else {
        await core.runSoundAnalysis(
          network: Network.wifi,
          power: PowerState(charging: power.pluggedIn, batterySaver: power.saver, hot: false),
        );
      }
    } on Object {
      // No profile now, or the server went away: the next sync tries again.
    }
    if (ref.mounted) refresh();
  }

  /// Stops the run when the computer is unplugged or battery saver comes on, and
  /// starts it again when it may.
  Future<void> checkPower() async {
    final core = ref.read(coreSlotProvider);
    if (core == null) return;
    try {
      if (!core.soundSettings().enabled) return _unwatch();
      final power = await _power();
      if (!ref.mounted) return;
      refresh();
      final running = state?.running ?? false;
      if (!power.allows) {
        _held = true;
        if (running) core.stopSoundAnalysis();
      } else if (_held && !running) {
        _held = false;
        unawaited(run());
      }
    } on Object {
      // No profile now.
    }
  }

  Future<PowerNow> _power() async {
    final probe = ref.read(powerProbeProvider);
    if (probe == null) return const PowerNow();
    var now = const PowerNow();
    try {
      now = await probe();
    } on Object {
      // The system didn't say: as a computer with no battery.
    }
    if (ref.mounted) ref.read(powerSeenProvider.notifier).seen(now);
    return now;
  }

  void _unwatch() {
    _watch?.cancel();
    _watch = null;
    _held = false;
  }

  void stop() {
    _unwatch();
    try {
      ref.read(coreSlotProvider)?.stopSoundAnalysis();
    } on Object {
      // Stopping is best effort.
    }
    state = null;
  }

  /// Null when it worked, else the core's sentence.
  Future<String?> setEnabled(bool on) async {
    final core = ref.read(coreSlotProvider);
    if (core == null) return null;
    final problem = await AppController.attempt(
      () => core.setSoundSettings(settings: SoundSettings(enabled: on, wifiOnly: true, chargingOnly: true)),
    );
    if (problem == null) {
      if (on) {
        unawaited(run());
      } else {
        _unwatch();
        core.stopSoundAnalysis();
      }
    }
    refresh();
    return problem;
  }
}

/// The power as it was last looked at, for the analysis's line in Settings.
class PowerSeen extends Notifier<PowerNow?> {
  @override
  PowerNow? build() => null;

  void seen(PowerNow power) => state = power;
}

final powerSeenProvider = NotifierProvider<PowerSeen, PowerNow?>(PowerSeen.new);

final soundProvider = NotifierProvider<SoundController, SoundStatus?>(SoundController.new);

/// Goes up when something it names changed here or on another device, so what shows it
/// reads again without the rest of the library doing so.
class Revision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

/// A recap's story was looked at or finished here.
final recapLookedProvider = NotifierProvider<Revision, int>(Revision.new);

/// Profile pictures.
final profilePictureProvider = NotifierProvider<Revision, int>(Revision.new);

/// The hearts and Liked Songs.
final likesProvider = NotifierProvider<Revision, int>(Revision.new);

/// Guest, private listening and learning.
final listeningProvider = NotifierProvider<Revision, int>(Revision.new);

/// The companion server's sync row.
final companionProvider = NotifierProvider<Revision, int>(Revision.new);

/// Playlists: their names and their songs.
final playlistsProvider = NotifierProvider<Revision, int>(Revision.new);
