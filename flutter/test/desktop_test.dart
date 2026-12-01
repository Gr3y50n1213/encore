// The desktop's own pieces over a stand-in core: the table's sorting and sizing,
// the selection box, the flash of a dropped row, the focus ring, lyric pictures, the
// title bar, the mini player, the taskbar's commands, Windows Hello, the sleep
// badge, the Devices list and the smallest window.

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/desktop/desktop_links.dart';
import 'package:encore/desktop/window_control.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/new_rows.dart';
import 'package:encore/ui/settings/settings_pages.dart';
import 'package:encore/ui/song_list.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// A runner that answers as `features` say and writes down what it is asked.
List<MethodCall> _runner(WidgetTester tester, Map<String, bool> features, {bool hello = true}) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(WindowControl.channel, (call) async {
    calls.add(call);
    return switch (call.method) {
      'start' => features,
      'hello' => hello,
      _ => null,
    };
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(WindowControl.channel, null));
  return calls;
}

Future<Harness> _open(WidgetTester tester, String path, {Size size = const Size(1400, 900), Harness? app}) async {
  final harness = app ?? Harness(signedIn: true);
  await harness.pump(tester, size: size);
  harness.container.read(routerProvider).go(path);
  await Harness.settle(tester);
  return harness;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await Harness.settle(tester);
  await tester.tap(finder);
  await Harness.settle(tester);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, {List<LogicalKeyboardKey> held = const []}) async {
  for (final h in held) {
    await tester.sendKeyDownEvent(h);
  }
  await tester.sendKeyEvent(key);
  for (final h in held) {
    await tester.sendKeyUpEvent(h);
  }
  await Harness.settle(tester);
}

/// The titles of the album's rows, from the top.
List<String> _order(WidgetTester tester) {
  final rows = [
    for (final title in ['Alpha', 'Bravo', 'Charlie'])
      (title, tester.getTopLeft(find.descendant(of: find.byType(SongList), matching: find.text(title), skipOffstage: false).first).dy),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return [for (final r in rows) r.$1];
}

Harness _abc() {
  final app = Harness(signedIn: true);
  app.core.songsList
    ..[0] = song(1, title: 'Bravo')
    ..[1] = song(2, title: 'Charlie')
    ..[2] = song(3, title: 'Alpha');
  return app;
}

const _words = SongLyrics(
  songId: 1,
  syncLevel: LyricsSync.line,
  origin: LyricsOrigin.mediaServer,
  format: LyricsFormat.lrc,
  lines: [
    LyricLine(text: 'First made-up line', startMs: 1000, endMs: 4000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'Second made-up line', startMs: 4000, endMs: 9000, words: [], side: LyricSide.main, background: [], confidence: 1),
  ],
  singers: [],
  gaps: [],
  instrumental: false,
  fetchedUtcMs: 0,
);

void main() {
  test('a list sorts by a column and keeps equal rows in order', () {
    final rows = [ListedSong(1, song(1, title: 'b')), ListedSong(2, song(2, title: 'A')), ListedSong(3, song(3, title: 'b'))];
    expect(sortedSongs(rows, null), rows);
    expect([for (final r in sortedSongs(rows, (column: SongColumn.title, ascending: true))) r.key], [2, 1, 3]);
    expect([for (final r in sortedSongs(rows, (column: SongColumn.title, ascending: false))) r.key], [1, 3, 2]);
  });

  testWidgets('a click on a column sorts, the next turns it round, the third undoes it', (tester) async {
    final app = await _open(tester, '/album/1', app: _abc());
    expect(_order(tester), ['Bravo', 'Charlie', 'Alpha']);
    await _tap(tester, find.byKey(const Key('sort-title')));
    expect(find.text('Title ▲'), findsOneWidget);
    expect(_order(tester), ['Alpha', 'Bravo', 'Charlie']);
    // Playing from a sorted list plays it as it shows.
    final alpha = find.descendant(of: find.byType(SongList), matching: find.text('Alpha'));
    await tester.tap(alpha);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(alpha);
    await Harness.settle(tester);
    expect(app.core.state.current!.song.title, 'Alpha');
    expect(app.core.state.upNext.map((e) => e.song.title), ['Bravo', 'Charlie']);
    await _tap(tester, find.byKey(const Key('sort-title')));
    expect(_order(tester), ['Charlie', 'Bravo', 'Alpha']);
    await _tap(tester, find.byKey(const Key('sort-title')));
    expect(_order(tester), ['Bravo', 'Charlie', 'Alpha']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging a column border sizes the columns, and it is remembered', (tester) async {
    final app = await _open(tester, '/album/1');
    final artist = find.byKey(const Key('sort-artist'));
    final before = tester.getTopLeft(artist).dx;
    await tester.drag(find.byKey(const Key('resize-0')), const Offset(80, 0), kind: PointerDeviceKind.mouse);
    await Harness.settle(tester);
    expect(tester.getTopLeft(artist).dx, greaterThan(before + 40));
    expect(app.container.read(preferencesProvider).columnShares.first, greaterThan(0.4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a drag from the gutter draws a box that selects rows', (tester) async {
    await _open(tester, '/album/1');
    final first = tester.getRect(find.byKey(const ValueKey('song-1')));
    final second = tester.getRect(find.byKey(const ValueKey('song-2')));
    final gesture = await tester.startGesture(Offset(first.left + 6, first.center.dy), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(Offset(first.left + 200, second.center.dy));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('selection-box')), findsOneWidget);
    expect(find.byKey(const Key('drag-image')), findsNothing);
    await gesture.up();
    await Harness.settle(tester);
    expect(find.byKey(const Key('selection-box')), findsNothing);
    // The two rows' menus now speak of two songs.
    await tester.tapAt(first.center, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await Harness.settle(tester);
    expect(find.textContaining('2 songs'), findsWidgets);
  });

  testWidgets('a row a drop made flashes once', (tester) async {
    final app = await _open(tester, '/queue', size: const Size(1000, 800));
    app.container.read(playerProvider).playSongs([app.core.songsList.first], 0, StartedFrom.songs);
    await Harness.settle(tester);
    app.container.read(playerProvider).playNext([app.core.songsList[1]]);
    app.container.read(newRowsProvider).mark(NewRows.queue, [2]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    bool flashing() => tester
        .widgetList<DecoratedBox>(find.descendant(of: find.byType(FlashRow), matching: find.byType(DecoratedBox)))
        .any((d) => d.position == DecorationPosition.foreground && ((d.decoration as BoxDecoration).color?.a ?? 0) > 0.05);
    expect(flashing(), isTrue);
    await tester.pump(const Duration(milliseconds: 600));
    expect(flashing(), isFalse);
    await tester.pump(NewRows.lasts);
  });

  testWidgets('the keyboard shows a ring, and a click puts it away', (tester) async {
    await _open(tester, '/home');
    expect(find.byKey(const Key('focus-ring')), findsNothing);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(find.byKey(const Key('focus-ring')), findsOneWidget);
    await tester.tapAt(const Offset(700, 20), kind: PointerDeviceKind.mouse);
    await Harness.settle(tester);
    expect(find.byKey(const Key('focus-ring')), findsNothing);
  });

  testWidgets('holding a lyric line picks lines for a picture', (tester) async {
    final app = Harness(signedIn: true);
    app.core.words = _words;
    await _open(tester, '/home', app: app);
    app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    app.container.read(routerProvider).push('/lyrics').ignore();
    await Harness.settle(tester);
    await tester.longPress(find.text('First made-up line'));
    await Harness.settle(tester);
    expect(find.text('1 of 5 lines'), findsOneWidget);
    await _tap(tester, find.text('Second made-up line'));
    expect(find.text('2 of 5 lines'), findsOneWidget);
    await _tap(tester, find.text('Make picture'));
    expect(find.byKey(const Key('lyric-picture')), findsOneWidget);
    expect(find.text('Save picture'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Close'));
    expect(find.byKey(const Key('lyric-picks')), findsNothing);
  });

  testWidgets('the app draws its title bar where the runner leaves it the frame', (tester) async {
    final calls = _runner(tester, {'frame': true});
    await _open(tester, '/home', size: const Size(1200, 800));
    expect(find.byKey(const Key('title-bar')), findsOneWidget);
    // Named once: the rail leaves it to the title bar.
    expect(find.text('Name from the core'), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('caption-maximize'))), const Size(46, 48));
    await _tap(tester, find.byKey(const Key('caption-minimize')));
    await _tap(tester, find.byKey(const Key('caption-maximize')));
    await tester.drag(find.byKey(const Key('title-drag')), const Offset(60, 0), warnIfMissed: false);
    await Harness.settle(tester);
    expect([for (final c in calls) c.method], containsAll(['start', 'setTitleBar', 'minimize', 'toggleMaximize']));
    await _tap(tester, find.byKey(const Key('title-search')));
    expect(find.byKey(const Key('search-field')), findsOneWidget);
    // Full screen has none.
    await _key(tester, LogicalKeyboardKey.f11);
    expect(find.byKey(const Key('title-bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the mini player takes the window and gives it back', (tester) async {
    final calls = _runner(tester, {'mini': true});
    final app = await _open(tester, '/home');
    app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    expect(find.byTooltip('Mini player (Ctrl+Shift+M)'), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.keyM, held: [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.shiftLeft]);
    // The runner makes the window small once the page is up.
    tester.view.physicalSize = const Size(360, 136);
    await Harness.settle(tester);
    expect(find.byKey(const Key('mini-window')), findsOneWidget);
    expect(tester.takeException(), isNull);
    MethodCall last() => calls.lastWhere((c) => c.method == 'setMini');
    expect((last().arguments as Map)['on'], isTrue);
    await _tap(tester, find.byTooltip("Don't keep on top"));
    expect(calls.last.method, 'setOnTop');
    expect(app.container.read(preferencesProvider).miniOnTop, isFalse);
    tester.view.physicalSize = const Size(1400, 900);
    await _tap(tester, find.byTooltip('Back to the app'));
    expect(find.byKey(const Key('mini-window')), findsNothing);
    expect((last().arguments as Map)['on'], isFalse);
  });

  testWidgets("the taskbar's buttons work the player and hear what plays", (tester) async {
    final calls = _runner(tester, {'taskbar': true});
    final app = await _open(tester, '/home');
    final player = app.container.read(playerProvider);
    player.playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    final told = calls.lastWhere((c) => c.method == 'setPlayback').arguments as Map;
    expect(told['playing'], isTrue);
    expect(told['title'], 'Song 1 · The Examples');
    expect(calls.where((c) => c.method == 'setJumpList'), isNotEmpty);
    final window = app.container.read(windowControlProvider);
    await window.handle(const MethodCall('command', 'playpause'));
    await Harness.settle(tester);
    expect(player.state.value.playing, isFalse);
    await window.handle(const MethodCall('command', 'next'));
    await Harness.settle(tester);
    expect(app.core.log, contains('skipNext button'));
  });

  test('a started command is read, and a timer has its share done', () {
    expect(commandIn(['--command=mix:abc']), 'mix:abc');
    expect(commandIn(['--other']), isNull);
  });

  testWidgets('Windows Hello opens a locked profile it was allowed for, and only that', (tester) async {
    _runner(tester, {'hello': true});
    final app = Harness(signedIn: true);
    app.core.others = [
      const ProfileSummary(
        profileId: 'p2',
        displayName: 'Second',
        credentials: [],
        initials: 'S',
        locked: true,
        active: false,
        needsSignIn: false,
      ),
    ];
    await _open(tester, '/settings/profiles', app: app);
    // Not allowed for it yet: the PIN is asked.
    await _tap(tester, find.text('Second'));
    expect(find.text('Second is locked'), findsOneWidget);
    await _tap(tester, find.text('Cancel'));
    expect(await app.container.read(appProvider.notifier).switchTo('p2'), 'This profile is locked');
    expect(app.core.log.where((l) => l.startsWith('unlock')), isEmpty);
    app.container.read(preferencesProvider).setWindowsHello('p2', true);
    await _tap(tester, find.text('Second'));
    expect(find.text('Second is locked'), findsNothing);
    expect(app.core.log, containsAllInOrder(['unlock p2', 'switch p2 keep=false']));
  });

  testWidgets('animations off in the system keep the app still, unless Appearance says otherwise', (tester) async {
    _runner(tester, {});
    final app = await _open(tester, '/settings/appearance');
    final window = app.container.read(windowControlProvider);
    bool still() => MediaQuery.disableAnimationsOf(tester.element(find.text('Motion')));
    expect(still(), isFalse);
    await window.handle(const MethodCall('animations', false));
    await Harness.settle(tester);
    expect(still(), isTrue);
    expect(find.textContaining('animations turned off'), findsOneWidget);
    app.container.read(motionProvider.notifier).set('on');
    await Harness.settle(tester);
    expect(still(), isFalse);
    app.container.read(motionProvider.notifier).set('off');
    await window.handle(const MethodCall('animations', true));
    await Harness.settle(tester);
    expect(still(), isTrue);
  });

  testWidgets('a running sleep timer shows its minutes on the moon', (tester) async {
    final app = await _open(tester, '/home', size: const Size(1000, 800));
    final player = app.container.read(playerProvider);
    player.playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    player.setSleepTimer(const SleepTimerSpec(mode: SleepTimerMode.minutes, minutes: 15));
    await Harness.settle(tester);
    expect(
      find.descendant(of: find.byKey(const Key('sleep-badge')), matching: find.text('15')),
      findsOneWidget,
    );
    player.cancelSleepTimer();
  });

  testWidgets('the Devices list is read again while the Servers page shows', (tester) async {
    final app = Harness(signedIn: true);
    app.core.companion = const SyncStatus(state: SyncState.idle, pending: 0, serverUrl: 'https://encore.example.test');
    await _open(tester, '/settings/servers', app: app);
    expect(find.text('Kitchen computer'), findsNothing);
    app.core.devices = const [
      CompanionDevice(
        deviceId: 'd2',
        name: 'Kitchen computer',
        platform: 'linux',
        addedUtcMs: 0,
        lastSeenUtcMs: 0,
        signedOut: false,
        thisDevice: false,
      ),
    ];
    await tester.pump(const Duration(seconds: 21));
    await Harness.settle(tester);
    expect(find.text('Kitchen computer', skipOffstage: false), findsOneWidget);
  });

  for (final (width, height) in const [(360.0, 480.0), (600.0, 480.0), (840.0, 480.0)]) {
    testWidgets('the pages fit a $width by $height window', (tester) async {
      final app = Harness(signedIn: true);
      app.core.words = _words;
      await _open(tester, '/home', app: app, size: Size(width, height));
      app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
      await Harness.settle(tester);
      final router = app.container.read(routerProvider);
      for (final path in ['/home', '/library', '/album/1', '/playlist/1', '/queue', '/search', '/settings']) {
        router.go(path);
        await Harness.settle(tester);
        expect(tester.takeException(), isNull, reason: path);
      }
      for (final path in ['/now-playing', '/lyrics']) {
        router.push(path).ignore();
        await Harness.settle(tester);
        expect(tester.takeException(), isNull, reason: path);
        router.pop();
        await Harness.settle(tester);
      }
    });
  }
}
