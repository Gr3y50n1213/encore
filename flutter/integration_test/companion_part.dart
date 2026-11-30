// Two computers of one person against this commit's real companion server
// (tools/ci/companion.sh): the app on screen, and a second computer that is the app's
// own logic with no window. Connect, sync, the live link, Continue, "Play on",
// control only, a restart, signing the other computer out and disconnecting.
part of 'app_test.dart';

const _companion = String.fromEnvironment('ENCORE_COMPANION_URL');

final _serversList = find.descendant(of: find.byType(ServersPage), matching: find.byType(Scrollable)).first;

/// The second computer: its own folder, device ID and name.
class _OtherBridge extends _Bridge {
  _OtherBridge(super.data);

  @override
  Encore open() => Encore.create(
        config: CoreConfig(
          dataDir: folder().path,
          deviceId: deviceId(folder()),
          deviceName: 'Second computer',
          platform: Platform.isWindows ? 'windows' : 'linux',
        ),
      );
}

void _companionTest() {
  testWidgets('two computers and the companion server', (tester) async {
    expect(_replay, isNotEmpty);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // The first computer, on screen.
    final data = Directory.systemTemp.createTempSync('encore-companion-a');
    var a = _container(data);
    await tester.pumpWidget(_app(a));
    await _tap(tester, find.text('Get started'));
    await tester.enterText(find.byKey(const Key('address')), _replay);
    await _see(tester, find.textContaining('Found Jellyfin'));
    await _tap(tester, find.byKey(const Key('quick-connect')));
    await _see(tester, find.text('Made for you'));
    await _until(tester, () => !a.read(syncProvider).running, 'the first sync', seconds: 90);

    a.read(routerProvider).go('/settings/servers');
    await _see(tester, find.byKey(const Key('companion-address')));
    await tester.enterText(find.byKey(const Key('companion-address')), _companion);
    await _tap(tester, find.widgetWithText(FilledButton, 'Connect'));
    var core = a.read(coreProvider);
    await _until(tester, () => core.syncStatus().state == SyncState.idle, 'the companion (${core.syncStatus().reason})');
    await _frames(tester, 2000);
    await _shot(tester, '40-companion');
    final secrets = SystemSecretBackend('encore-integration-test');
    final companionKey = core.profiles().single.credentials.firstWhere((c) => c.sourceId == 0).key;
    expect(await tester.runAsync(() => secrets.fetch(companionKey)), isNotEmpty, reason: 'the companion token is kept');

    // The second computer.
    final otherData = Directory.systemTemp.createTempSync('encore-companion-b');
    final b = ProviderContainer(
      overrides: [
        coreBridgeProvider.overrideWithValue(_OtherBridge(otherData)),
        secretBackendProvider.overrideWithValue(SystemSecretBackend('encore-integration-test-b')),
        audioBackendProvider.overrideWithValue(() => EngineAudioBackend(output: AudioOutput.silent)),
        urlOpenerProvider.overrideWithValue((_) async {}),
        foldersProvider.overrideWithValue(UserFolders(base: otherData)),
        mediaBackendProvider.overrideWithValue(null),
      ],
    );
    await tester.runAsync(() async {
      await b.read(appProvider.notifier).start();
      final other = b.read(coreProvider);
      final check = await other.checkAddress(address: _replay);
      await other.quickConnectStart(baseUrl: check.baseUrl);
      await b.read(appProvider.notifier).signedIn(await other.quickConnectWait());
    });
    final other = b.read(coreProvider);
    await _until(
      tester,
      () => !b.read(syncProvider).running && other.songs(sort: SongSort.title, offset: 0, limit: 1).isNotEmpty,
      "the second computer's sync",
      seconds: 90,
    );
    await tester.runAsync(() => other.connectCompanion(url: _companion));

    // Each sees the other on the live link.
    OutputDevice? seenBy(ProviderContainer c) => c
        .read(handoffProvider)
        .devices
        ?.devices
        .where((d) => !d.thisDevice && d.state != DeviceState.offline)
        .firstOrNull;
    await _until(tester, () => seenBy(a) != null && seenBy(b) != null, 'the two computers to see each other', seconds: 90);
    final bId = seenBy(a)!.deviceId;
    expect(seenBy(a)!.name, 'Second computer');

    // A like and a synced choice travel.
    final liked = core.songs(sort: SongSort.title, offset: 0, limit: 1).single;
    a.read(actionsProvider).setLiked([liked], true);
    core.setRecapEnabled(enabled: false);
    await tester.runAsync(core.syncNow);
    await _untilSynced(tester, other, () {
      final same = [
        for (final s in other.search(query: liked.title).songs)
          if (s.title == liked.title) s.id,
      ];
      return !other.recapEnabled() && other.areLiked(songIds: Int64List.fromList(same)).contains(true);
    }, 'the like and the recap choice');
    core.setRecapEnabled(enabled: true);
    await tester.runAsync(core.syncNow);

    // The second computer starts playing: the first offers to continue.
    final playerA = a.read(playerProvider);
    final playerB = b.read(playerProvider);
    final album = other.albums(sort: AlbumSort.recentlyAdded, offset: 0, limit: 20).firstWhere((al) => al.songCount >= 3);
    final songs = other.album(albumId: album.id).songs;
    a.read(routerProvider).go('/home');
    await _frames(tester);
    playerB.playSongs(songs, 0, StartedFrom.songs);
    await _until(tester, () => playerB.state.value.positionMs > 1500, 'the second computer to play (${playerB.state.value.problem})');
    await _see(tester, find.byKey(const Key('continue-banner')), seconds: 30);
    await _shot(tester, '41-continue');
    await _tap(tester, find.text('Continue'));
    await _until(tester, () => playerA.state.value.playing && !playerB.state.value.playing, 'the music to come here', seconds: 30);
    expect(playerA.state.value.current!.song.title, songs.first.title);
    expect(playerA.state.value.positionMs, greaterThan(1000), reason: 'it carries on at the same place');

    // "Play on" sends it back.
    await _tap(tester, find.byKey(const Key('play-on')).first);
    await _see(tester, find.byKey(ValueKey('output-$bId')));
    await _shot(tester, '42-play-on');
    await _tap(tester, find.byKey(ValueKey('output-$bId')));
    await _until(tester, () => playerB.state.value.playing && !playerA.state.value.playing, 'the music to go there', seconds: 30);
    await _see(tester, find.text('Playing on Second computer'));
    // The toast lies over the player bar's end until it goes.
    await _until(tester, () => find.byKey(const Key('toast')).evaluate().isEmpty, 'the toast to go', seconds: 15);

    // Control only: the music stays there.
    await _tap(tester, find.byKey(const Key('play-on')).first);
    await _tap(tester, find.byTooltip('Manage Second computer'));
    await _tap(tester, find.text('Control only'));
    await _see(tester, find.byKey(const Key('remote-bar')));
    await _tap(tester, find.byTooltip('Pause Second computer'));
    await _until(tester, () => !playerB.state.value.playing, 'the remote pause');
    await _tap(tester, find.byTooltip('Play on Second computer'));
    await _until(tester, () => playerB.state.value.playing, 'the remote play');
    final before = playerB.state.value.current!.uid;
    await _tap(tester, find.byTooltip('Next on Second computer'));
    await _until(tester, () => playerB.state.value.current!.uid != before, 'the remote next song');
    a.read(handoffProvider.notifier).send(RemoteCommandKind.setVolume, level: 0.4);
    await _until(tester, () => (playerB.state.value.volume - 0.4).abs() < 0.01, 'the remote volume');
    await _tap(tester, find.byTooltip('Its queue and volume'));
    await _see(tester, find.text('Up Next'));
    await _shot(tester, '43-remote-queue');
    await _tap(tester, find.text('Close'));
    await _shot(tester, '44-remote-bar');

    // The narrow window has "Play on" too.
    tester.view.physicalSize = const Size(480, 800);
    await _see(tester, find.byKey(const Key('shell-compact')));
    await _see(tester, find.byKey(const Key('play-on')));
    await _shot(tester, '45-narrow-play-on');
    tester.view.physicalSize = const Size(1280, 800);
    await _frames(tester);

    await _tap(tester, find.byTooltip('Move the music here'));
    await _until(tester, () => playerA.state.value.playing && !playerB.state.value.playing, 'the music to come back', seconds: 30);
    playerA.pause();
    await _frames(tester);

    // Close and open again: the companion's kept token carries on.
    await tester.runAsync(() => a.read(appProvider.notifier).close());
    await tester.pumpWidget(const SizedBox.shrink());
    a.dispose();
    await _frames(tester);
    a = _container(data);
    await tester.pumpWidget(_app(a));
    await _see(tester, find.text('Made for you'));
    core = a.read(coreProvider);
    await _untilSynced(tester, core, () => core.syncStatus().state == SyncState.idle, 'sync after a restart');
    await _until(tester, () => seenBy(a) != null, 'the second computer after a restart', seconds: 60);

    // The devices list: sign the second computer out.
    a.read(routerProvider).go('/settings/servers');
    await _see(tester, find.text('Add server'));
    final row = find.byKey(ValueKey('device-$bId'));
    await tester.scrollUntilVisible(row, 200, scrollable: _serversList);
    await _shot(tester, '46-devices');
    await _tap(tester, find.descendant(of: row, matching: find.byTooltip('Manage Second computer')));
    await _tap(tester, find.text('Sign out').last);
    await _tap(tester, find.text('Sign out').last);
    await _untilSynced(tester, other, () => other.syncStatus().state == SyncState.signedOut, 'the other to be signed out');

    await tester.scrollUntilVisible(find.text('Disconnect'), 200, scrollable: _serversList);
    await _tap(tester, find.text('Disconnect'));
    await _tap(tester, find.text('Disconnect').last);
    await _until(tester, () => core.syncStatus().state == SyncState.notConnected, 'the disconnect');
    await _frames(tester, 1500);
    expect(await tester.runAsync(() => secrets.fetch(companionKey)), isNull, reason: 'the token goes with it');

    for (final c in [a, b]) {
      final app = c.read(appProvider.notifier);
      final source = c.read(coreProvider).servers().single.sourceId;
      await tester.runAsync(() => app.signOut(source));
      await tester.runAsync(app.close);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    a.dispose();
    b.dispose();
  }, skip: _companion.isEmpty, timeout: const Timeout(Duration(minutes: 8)));
}

/// Asks the companion until `done`: sync passes are the core's, in their own time.
Future<void> _untilSynced(WidgetTester tester, Encore core, bool Function() done, String what, {int seconds = 60}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (true) {
    await tester.runAsync(() async {
      try {
        await core.syncNow();
      } on ApiError {
        // Said by the state, which `done` reads.
      }
    });
    await _frames(tester, 500);
    if (done()) return;
    if (DateTime.now().isAfter(end)) fail('Waited $seconds s for $what (${core.syncStatus().reason})');
  }
}
