// The built app on a real system, against the Jellyfin replay server
// (tools/ci/replay.sh): sign in with Quick Connect, keep the token in the system's
// secret store, sync, browse, search, play through the real engine with no sound
// device, drive it from the system's media controls, close, open again, sign out.
// Screenshots of the way are written to ENCORE_SHOTS. CI runs it on Windows and
// Linux. Nothing here is real: the library is the repository's anonymized recording.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/core/bridge.dart';
import 'package:encore/core/downloads.dart';
import 'package:encore/core/folders.dart';
import 'package:encore/core/handoff.dart';
import 'package:encore/core/token_store.dart';
import 'package:encore/desktop/power.dart';
import 'package:encore/desktop/window_control.dart';
import 'package:encore/library/actions.dart';
import 'package:encore/player/audio_backend.dart';
import 'package:encore/recap/pages.dart' show SharePictureKind;
import 'package:encore/recap/saver.dart';
import 'package:encore/ui/library_screen.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/mix_page.dart';
import 'package:encore/ui/player_pane.dart';
import 'package:encore/ui/recap/story.dart' show RecapStoryState;
import 'package:encore/ui/recap_pages.dart';
import 'package:encore/ui/settings/servers_page.dart';
import 'package:encore/ui/settings/settings_pages.dart';
import 'package:encore/ui/shell.dart';
import 'package:encore/ui/toast.dart';
import 'package:encore/ui/wavy_progress.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/support/fakes.dart' as fakes;
import '../test/support/recap_demo.dart';

part 'companion_part.dart';
part 'gallery_part.dart';
part 'recap_part.dart';

const _replay = String.fromEnvironment('ENCORE_REPLAY_URL');
const _shots = String.fromEnvironment('ENCORE_SHOTS');

/// The library loads once per process, however many times the app starts.
class _Bridge extends NativeCoreBridge {
  _Bridge(Directory data) : super(data: data);

  static bool _loaded = false;

  @override
  Future<void> load() async {
    if (_loaded) return;
    await super.load();
    _loaded = true;
  }
}

ProviderContainer _container(Directory data) => ProviderContainer(
      overrides: [
        coreBridgeProvider.overrideWithValue(_Bridge(data)),
        // The system's real store, under a name of the test's own.
        secretBackendProvider.overrideWithValue(SystemSecretBackend('encore-integration-test')),
        audioBackendProvider.overrideWithValue(() => EngineAudioBackend(output: AudioOutput.silent)),
        urlOpenerProvider.overrideWithValue((_) async {}),
        foldersProvider.overrideWithValue(UserFolders(base: data)),
      ],
    );

final _shotKey = GlobalKey();

Widget _app(ProviderContainer container) => RepaintBoundary(
      key: _shotKey,
      child: UncontrolledProviderScope(container: container, child: const EncoreApp()),
    );

Future<void> _frames(WidgetTester tester, [int milliseconds = 600]) async {
  for (var i = 0; i < milliseconds ~/ 50; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _until(WidgetTester tester, bool Function() done, String what, {int seconds = 40}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('Waited $seconds s for $what');
    await tester.pump(const Duration(milliseconds: 100));
  }
  await _frames(tester, 300);
}

Future<void> _see(WidgetTester tester, Finder finder, {int seconds = 40}) =>
    _until(tester, () => finder.evaluate().isNotEmpty, '$finder', seconds: seconds);

Future<void> _shot(WidgetTester tester, String name, {bool atOnce = false}) async {
  if (_shots.isEmpty) return;
  // Covers arrive in their own time; a picture of something moving can't wait.
  if (!atOnce) await _frames(tester, 1500);
  final boundary = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  Directory(_shots).createSync(recursive: true);
  File('$_shots/${Platform.operatingSystem}-$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  image.dispose();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _see(tester, finder);
  await tester.ensureVisible(finder);
  await _frames(tester, 300);
  await tester.tap(finder);
  await _frames(tester);
}

Future<void> _control(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _frames(tester);
}

/// What another program on the session bus is told (Linux).
Future<String> _mpris(String name, String method, [List<String> arguments = const []]) async {
  final result = await Process.run('dbus-send', [
    '--session',
    '--print-reply',
    '--dest=$name',
    '/org/mpris/MediaPlayer2',
    method,
    ...arguments,
  ]);
  expect(result.exitCode, 0, reason: '${result.stderr}');
  return '${result.stdout}';
}

/// The sessions Windows lists for its media controls, as another program reads them.
const _smtcList = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Wait-Op($op, $type) { $task = $asTask.MakeGenericMethod($type).Invoke($null, @($op)); $null = $task.Wait(10000); $task.Result }
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$manager = Wait-Op ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
foreach ($session in $manager.GetSessions()) {
  $song = Wait-Op ($session.TryGetMediaPropertiesAsync()) ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
  "TITLE=$($song.Title) STATUS=$($session.GetPlaybackInfo().PlaybackStatus)"
}
"LISTED"
''';

/// Stage D4 on the real core: menus, playlists, likes, drag and drop, lyrics, the
/// full screen, Sleep mode and the sleep timer.
Future<void> _lyricsAndTheRest(WidgetTester tester, ProviderContainer container) async {
  final core = container.read(coreProvider);
  final player = container.read(playerProvider);
  final actions = container.read(actionsProvider);
  final router = container.read(routerProvider);

  final album = core
      .albums(sort: AlbumSort.recentlyAdded, offset: 0, limit: 20)
      .firstWhere((a) => a.songCount >= 3);
  final songs = core.album(albumId: album.id).songs;
  router.go('/album/${album.id}');
  await _see(tester, find.text('Play'));
  // The table row, not the player bar or the queue.
  final row = find.byKey(ValueKey('song-${songs[1].id}'));
  await _see(tester, row);
  await tester.ensureVisible(row);
  await _frames(tester);
  await tester.tap(row, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
  await _see(tester, find.text('Add to queue'));
  await _shot(tester, '14-song-menu');
  await _tap(tester, find.textContaining('playlist…'));
  await _see(tester, find.byKey(const Key('add-to-playlist')));
  // A new playlist, saved by the core.
  await _tap(tester, find.text('New playlist').last);
  await tester.enterText(find.byKey(const Key('new-playlist-name')), 'Integration list');
  await _tap(tester, find.byTooltip('Create playlist'));
  await _shot(tester, '15-add-to-playlist');
  await _tap(tester, find.text('Done'));
  final made = core.playlists(offset: 0, limit: 500).firstWhere((p) => p.name == 'Integration list');
  // The replay answers what it recorded when the core sends an edit, so what a
  // playlist holds afterwards is not asserted exactly.
  expect(made.songCount, greaterThan(0));

  // A row dragged onto it in the rail.
  final target = find.byKey(ValueKey('rail-${made.id}'));
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.descendant(of: find.byKey(const Key('nav-rail-expanded')), matching: find.byType(Scrollable)).first,
  );
  final third = find.byKey(ValueKey('song-${songs[2].id}'));
  await tester.ensureVisible(third);
  await _frames(tester);
  final gesture = await tester.startGesture(tester.getCenter(third), kind: PointerDeviceKind.mouse);
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.moveBy(const Offset(-20, 0));
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.moveTo(tester.getCenter(target));
  await _frames(tester, 200);
  await gesture.moveBy(const Offset(1, 0));
  await _frames(tester, 200);
  await _shot(tester, '16-drag');
  await gesture.up();
  await _see(tester, find.descendant(of: find.byKey(const Key('toast')), matching: find.textContaining('Integration list')));
  actions.undoLast();
  await _frames(tester);

  router.go('/playlist/${made.id}');
  await _see(tester, find.text('Integration list'));
  await _shot(tester, '17-playlist');
  expect(await actions.drop(tester.element(find.byType(AppShell)), DropPlace.playlist(made.id, made.name), [songs.first]), isTrue);
  final before = core.playlist(playlistId: made.id).entries;
  if (before.length > 1) {
    actions.moveInPlaylist(made.id, 1, 0);
    expect(core.playlist(playlistId: made.id).entries.first.song?.id, before[1].song?.id);
  }
  core.deletePlaylist(playlistId: made.id);
  expect(core.playlists(offset: 0, limit: 500).any((p) => p.id == made.id), isFalse);

  actions.setLiked([songs.first, songs[1]], true);
  router.go('/liked');
  await _see(tester, find.text('Liked Songs'));
  expect(core.likedSongs(offset: 0, limit: 10).map((s) => s.id), containsAll([songs.first.id, songs[1].id]));
  await _shot(tester, '18-liked');
  actions.setLiked([songs.first, songs[1]], false);

  // Lyrics: a song the server has them for.
  final all = core.songs(sort: SongSort.title, offset: 0, limit: 500);
  Song? sung;
  SongLyrics? words;
  for (final s in all.where((s) => s.hasLyrics).take(6)) {
    final found = await tester.runAsync(() => core.lyrics(songId: s.id));
    if (found != null && found.lines.isNotEmpty) {
      sung = s;
      words = found;
      if (found.syncLevel != LyricsSync.unsynced) break;
    }
  }
  expect(sung, isNotNull, reason: 'the replay library has lyrics');
  final at = words!.lines.length > 3 ? words.lines[2].startMs ?? 0 : 0;
  router.go('/home');
  await _frames(tester);
  player.playSongs([sung!, ...songs], 0, StartedFrom.songs, startMs: at);
  await _until(tester, () => player.state.value.positionMs > at + 500, 'the sung song');
  container.read(paneTabProvider.notifier).show(PaneTab.lyrics);
  await _see(tester, find.byKey(const Key('lyrics')));
  await _shot(tester, '19-lyrics-pane');
  await _control(tester, LogicalKeyboardKey.keyY);
  await _see(tester, find.byKey(const Key('lyrics-screen')));
  await _shot(tester, '20-lyrics-full');
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await _frames(tester);

  // The runner says what the power is: the build computers are on the mains.
  final power = await tester.runAsync(() => container.read(powerProbeProvider)!());
  expect(power, const PowerNow());
  expect(await tester.runAsync(() => container.read(windowControlProvider).power()), contains('saver'));

  // The runner fills the screen and keeps it on (these throw if it doesn't answer).
  for (final method in ['setFullScreen', 'setAwake']) {
    await tester.runAsync(() => WindowControl.channel.invokeMethod<void>(method, true));
    await _frames(tester, 500);
    await tester.runAsync(() => WindowControl.channel.invokeMethod<void>(method, false));
    await _frames(tester, 500);
  }
  await _control(tester, LogicalKeyboardKey.keyB);
  await _see(tester, find.byKey(const Key('sleep-mode')));
  await _shot(tester, '21-sleep-mode');
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await _see(tester, find.byTooltip('Leave Sleep mode'));
  await _shot(tester, '22-sleep-controls');
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await _frames(tester);

  await _control(tester, LogicalKeyboardKey.keyT);
  await _tap(tester, find.text('15 min'));
  await _tap(tester, find.text('Start for 15 minutes'));
  await _see(tester, find.byKey(const Key('sleep-left')));
  await _shot(tester, '23-sleep-timer');
  await _tap(tester, find.text('Cancel timer'));
  expect(core.sleepTimer(), isNull);

  // End of this song, on the real engine: it stops with the next song loaded.
  final playing = player.state.value.current!;
  expect(player.setSleepTimer(const SleepTimerSpec(mode: SleepTimerMode.endOfSong, minutes: 0)), isNotNull);
  player.seek(playing.song.durationMs - 1500);
  await _until(tester, () => !player.state.value.playing, 'the sleep timer to stop the music');
  expect(player.state.value.current!.uid, isNot(playing.uid));
  expect(core.sleepTimer(), isNull);
  player.play();
  await _until(tester, () => player.state.value.positionMs > 300, 'the next song after the timer');

  actions.startRadio(RadioSeed.song, songs.first.id, songs.first.title);
  await _until(tester, () => player.state.value.current!.song.id == songs.first.id, 'the radio');
}

/// Stage D5 on the real core: settings, privacy, a PIN, Guest, downloads, mixes and
/// the recap. No companion server runs here, so sync and "Play on" are only shown.
Future<void> _profilesAndTheRest(WidgetTester tester, ProviderContainer container) async {
  final core = container.read(coreProvider);
  Future<void> open(String path, String seen, String shot) async {
    container.read(routerProvider).go(path);
    await _see(tester, find.text(seen));
    await _shot(tester, shot);
  }

  await open('/settings', 'Privacy and data', '24-settings');
  await open('/settings/servers', 'Find on my network', '25-servers');
  expect(core.syncStatus().state, SyncState.notConnected);
  await open('/settings/playback', 'Volume normalization', '26-playback');
  // ADR windows-0010: the equalizer page, with a preset on, as the real engine plays it.
  await open('/settings/equalizer', 'Presets', '26-equalizer');
  await _tap(tester, find.byKey(const Key('eq-preset-rock')));
  await _shot(tester, '26-equalizer-rock');
  await _tap(tester, find.byKey(const Key('eq-switch')));
  await open('/settings/privacy', 'What this app connects to', '27-privacy');
  expect(core.connections(), isNotEmpty);
  await _tap(tester, find.text('Private listening'));
  expect(core.listeningState().privateListening, isTrue);
  await _tap(tester, find.text('Private listening'));
  expect(core.listeningState().privateListening, isFalse);

  await open('/settings/suggestions', 'Reset suggestions', '28-suggestions');
  // The model ships beside the app, and the core takes it.
  expect(soundModelFile().existsSync(), isTrue);
  expect(core.soundStatus().modelLoaded, isTrue);
  expect(core.soundStatus().settings.enabled, isFalse);
  final mixes = core.mixSettings();
  core.setMixSettings(enabled: false, refreshHour: mixes.refreshHour);
  expect(core.mixSettings().enabled, isFalse);
  core.setMixSettings(enabled: true, refreshHour: mixes.refreshHour);

  final profile = core.profiles().single.profileId;
  core.setProfilePin(profileId: profile, pin: '2580');
  expect(core.profiles().single.locked, isTrue);
  await open('/settings/profiles', 'Add a profile', '29-profiles');
  core.removeProfilePin(profileId: profile);
  await _tap(tester, find.text('Guest mode'));
  await _see(tester, find.text('Guest, nothing is saved'));
  expect(core.listeningState().guest, isTrue);
  await _tap(tester, find.text('Guest mode'));
  await _until(tester, () => !core.listeningState().guest, 'Guest to end');

  final album = core.albums(sort: AlbumSort.title, offset: 0, limit: 1).single;
  final downloads = container.read(downloadsProvider.notifier);
  expect(downloads.add(DownloadTarget(kind: DownloadKind.album, id: album.id)), isNull);
  await _frames(tester, 3000);
  await open('/downloads', 'Download quality', '30-downloads');
  expect(core.downloadsOverview().items, isNotEmpty);
  downloads.removeAll();

  final songs = core.songs(sort: SongSort.title, offset: 0, limit: 3);
  final home = await tester.runAsync(core.home);
  final mix = home!.madeForYou.mixes.firstOrNull;
  if (mix != null) {
    await open(mixPath(mix.mixId), 'Smart shuffle', '31-mix');
  }
  await open('/mixes', 'Mixes', '32-mixes');
  expect(songs, isNotEmpty);

  expect(core.recapEnabled(), isTrue);
  await open('/recap', 'Delete past recaps', '33-recap');
  container.read(routerProvider).go(recapPath(DateTime.now().year));
  await _frames(tester, 3000);
  await _shot(tester, '34-recap-story');

  await open('/settings/about', 'Licences', '35-about');
  container.read(themeModeProvider.notifier).set(ThemeMode.dark);
  await open('/settings', 'Privacy and data', '36-settings-dark');
  container.read(themeModeProvider.notifier).set(ThemeMode.system);
  container.read(routerProvider).go('/home');
  await _see(tester, find.text('Made for you'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign in, browse, play, media controls, restart and sign out', (tester) async {
    expect(_replay, isNotEmpty, reason: 'pass --dart-define=ENCORE_REPLAY_URL (tools/ci/replay.sh)');
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final data = Directory.systemTemp.createTempSync('encore-app-test');
    var container = _container(data);
    await tester.pumpWidget(_app(container));
    await _see(tester, find.text('Get started'));
    // On Windows the app's own title bar names it too (the runner says it may).
    if (Platform.isWindows) await _see(tester, find.byKey(const Key('title-bar')));
    expect(find.text(appName()), findsNWidgets(Platform.isWindows ? 2 : 1));
    await _shot(tester, '01-welcome');

    await _tap(tester, find.text('Get started'));
    await tester.enterText(find.byKey(const Key('address')), _replay);
    await _see(tester, find.textContaining('Found Jellyfin'));
    await _shot(tester, '02-connect');
    await _tap(tester, find.byKey(const Key('quick-connect')));
    await _see(tester, find.text('Made for you'));
    await _until(tester, () => !container.read(syncProvider).running, 'the first sync', seconds: 90);

    // The token is in the system's secret store and nowhere in the app's folder.
    final core = container.read(coreProvider);
    final key = core.profiles().single.credentials.first.key;
    final secrets = SystemSecretBackend('encore-integration-test');
    final token = await tester.runAsync(() => secrets.fetch(key));
    expect(token, isNotEmpty, reason: '${container.read(appProvider).notice}');
    expect(container.read(appProvider).notice, isNull);
    for (final file in data.listSync(recursive: true).whereType<File>()) {
      final String text;
      try {
        text = String.fromCharCodes(file.readAsBytesSync());
      } on FileSystemException {
        continue; // A part Windows holds locked while the database is open.
      }
      expect(text.contains(token!), isFalse, reason: 'the token is in ${file.path}');
    }
    await _shot(tester, '03-home');

    await _control(tester, LogicalKeyboardKey.digit3);
    await _see(tester, find.byType(LibraryScreen));
    await _shot(tester, '04-library-albums');
    final album = core
        .albums(sort: AlbumSort.recentlyAdded, offset: 0, limit: 20)
        .firstWhere((a) => a.songCount >= 3);
    await tester.scrollUntilVisible(find.text(album.title).first, 300,
        scrollable: find.descendant(of: find.byType(GridView), matching: find.byType(Scrollable)).first);
    await _tap(tester, find.text(album.title).first);
    await _see(tester, find.text('Play'));
    await _shot(tester, '05-album');

    final player = container.read(playerProvider);
    await _tap(tester, find.text('Play').first);
    await _until(
      tester,
      () => player.state.value.playing && player.state.value.positionMs > 1000,
      'the song to play (${player.state.value.problem})',
    );
    final first = player.state.value.current!;
    await _shot(tester, '06-playing');

    // The system's media controls.
    final media = await tester.runAsync(() => container.read(mediaProvider.future));
    expect(media, isNotNull, reason: 'the media controls did not start');
    await tester.runAsync(() => media!.settled);
    if (Platform.isLinux) {
      expect(media!.address, startsWith('org.mpris.MediaPlayer2.encore'));
      final properties = await tester.runAsync(() => _mpris(media.address,
          'org.freedesktop.DBus.Properties.GetAll', ['string:org.mpris.MediaPlayer2.Player']));
      expect(properties, contains(first.song.title));
      expect(properties, contains('Playing'));
      expect(properties, isNot(contains('ApiKey')));
      await tester.runAsync(() => _mpris(media.address, 'org.mpris.MediaPlayer2.Player.PlayPause'));
      await _until(tester, () => !player.state.value.playing, 'MPRIS to pause');
      await tester.runAsync(() => _mpris(media.address, 'org.mpris.MediaPlayer2.Player.PlayPause'));
      await _until(tester, () => player.state.value.playing, 'MPRIS to play');
    } else {
      expect(media!.address, 'SMTC');
      final asked = Stopwatch()..start();
      final listed = await tester.runAsync(() =>
          Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', _smtcList]));
      final out = '${listed!.stdout}';
      if (out.contains('TITLE=')) {
        // PowerShell can take as long as the 30-second song (seen on the ARM runner):
        // by its answer, the next one may be playing.
        await tester.runAsync(() => media.settled);
        final now = player.state.value.current!.song.title;
        expect(out, anyOf(contains('TITLE=${first.song.title} '), contains('TITLE=$now ')),
            reason: 'the app plays $now');
        debugPrint('SMTC: the system lists the song (asked for ${asked.elapsed.inSeconds} s)');
      } else {
        debugPrint('SMTC: this runner lists no sessions (${out.trim()} ${'${listed.stderr}'.split('\n').first})');
      }
    }

    await _control(tester, LogicalKeyboardKey.keyL);
    await _see(tester, find.byKey(const Key('now-playing')));
    await _shot(tester, '07-now-playing');
    await _tap(tester, find.byTooltip('Next song').first);
    await _until(
      tester,
      () => player.state.value.current!.uid != first.uid && player.state.value.positionMs > 500,
      'the next song',
    );
    // To near the end: the next song is prepared and takes over.
    final second = player.state.value.current!;
    player.seek(second.song.durationMs - 1000);
    await _frames(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await _frames(tester);
    await _shot(tester, '08-now-playing-dark');
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _frames(tester);

    await _control(tester, LogicalKeyboardKey.keyU);
    await _see(tester, find.byKey(const Key('queue')));
    await _shot(tester, '09-queue');

    await _control(tester, LogicalKeyboardKey.keyF);
    await _see(tester, find.byKey(const Key('search-field')));
    await tester.enterText(find.byKey(const Key('search-field')), first.song.title);
    await _frames(tester);
    expect(core.search(query: first.song.title).songs, isNotEmpty);
    await _shot(tester, '10-search');

    final artist = core.artists(offset: 0, limit: 1).single;
    container.read(routerProvider).go('/artist/${artist.id}');
    await _see(tester, find.text(artist.name));
    await _shot(tester, '11-artist');
    final list = core.playlists(offset: 0, limit: 1).single;
    container.read(routerProvider).go('/playlist/${list.id}');
    await _see(tester, find.text(list.name));
    await _shot(tester, '12-playlist');

    // A genre's page, and the library's Genres shelf, where the replay has any.
    final genre = core.genres().firstOrNull;
    if (genre != null) {
      expect(core.genreSongs(genre: genre.name, offset: 0, limit: 5), isNotEmpty);
      container.read(routerProvider).go(genrePath(genre.name));
      await _see(tester, find.text(genre.name));
      await _shot(tester, '37-genre');
      container.read(routerProvider).go('/library');
      await _see(tester, find.byType(LibraryScreen));
      await _tap(tester, find.text('Genres'));
      await _see(tester, find.text(genre.name));
      await _shot(tester, '38-genres');
      await _tap(tester, find.text('Albums'));
    }

    await _lyricsAndTheRest(tester, container);

    await _profilesAndTheRest(tester, container);

    // The narrow window.
    tester.view.physicalSize = const Size(480, 800);
    container.read(routerProvider).go('/home');
    await _see(tester, find.byKey(const Key('shell-compact')));
    await _shot(tester, '13-compact-home');
    tester.view.physicalSize = const Size(1280, 800);

    // Close, and open again: the saved sign-in opens the profile.
    await tester.runAsync(() => container.read(appProvider.notifier).close());
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await _frames(tester);
    container = _container(data);
    await tester.pumpWidget(_app(container));
    await _see(tester, find.text('Made for you'));
    final again = container.read(coreProvider);
    expect(again.servers().single.signedIn, isTrue);
    expect(again.queue().current, isNotNull, reason: 'the queue the profile left');

    final source = again.servers().single.sourceId;
    await tester.runAsync(() => container.read(appProvider.notifier).signOut(source));
    expect(await tester.runAsync(() => secrets.fetch(key)), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  }, timeout: const Timeout(Duration(minutes: 9)));

  _companionTest();

  _galleryTest();

  testWidgets('the engine plays a file through the bundle', (tester) async {
    await tester.runAsync(() async {
      await _Bridge(Directory.systemTemp.createTempSync('encore-engine-test')).load();
      final dir = Directory.systemTemp.createTempSync('encore-silence');
      final file = File('${dir.path}${Platform.pathSeparator}silence.wav')..writeAsBytesSync(_silence());
      final player = AudioPlayer.create(output: AudioOutput.silent);
      final ended = player.events().firstWhere((e) => e.kind == AudioEventKind.ended);
      final ticket = player.load(
        id: 1,
        stream: StreamInfo(
          songId: 1,
          url: file.uri.toString(),
          urlWithApiKey: file.uri.toString(),
          headers: const [],
          mayTranscode: false,
          local: true,
          cacheKey: 'test',
        ),
        startMs: 0,
        play: true,
      );
      final event = await ended.timeout(const Duration(seconds: 20));
      expect(event.ticket, ticket);
      player.stopEvents();
      player.dispose();
    });
  });
}

/// Half a second of silence as a 16-bit mono WAV file.
Uint8List _silence() {
  const frames = 22050;
  final bytes = ByteData(44 + frames * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  bytes.setUint32(4, 36 + frames * 2, Endian.little);
  text(8, 'WAVEfmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, 44100, Endian.little);
  bytes.setUint32(28, 88200, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  text(36, 'data');
  bytes.setUint32(40, frames * 2, Endian.little);
  return bytes.buffer.asUint8List();
}
