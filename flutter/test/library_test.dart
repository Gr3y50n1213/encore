// Likes, playlists, the menus, selection, drag and drop, lyrics, the sleep timer and
// the full-window screens, over the stand-ins.
import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/desktop/window_control.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/playlist_cover.dart';
import 'package:encore_core/encore_core.dart' hide TimeOfDay;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

Future<Harness> _open(WidgetTester tester, String path, {Size size = const Size(1000, 800)}) async {
  final app = Harness(signedIn: true);
  await app.pump(tester, size: size);
  await _go(tester, app, path);
  return app;
}

Future<void> _go(WidgetTester tester, Harness app, String path) async {
  app.container.read(routerProvider).go(path);
  await Harness.settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await Harness.settle(tester);
  await tester.tap(finder);
  await Harness.settle(tester);
}

Future<void> _rightClick(WidgetTester tester, Finder finder) async {
  await tester.tap(finder, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
  await Harness.settle(tester);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, {LogicalKeyboardKey? held}) async {
  if (held != null) await tester.sendKeyDownEvent(held);
  await tester.sendKeyEvent(key);
  if (held != null) await tester.sendKeyUpEvent(held);
  await Harness.settle(tester);
}

/// Drags with the mouse and stops over the target, before letting go.
Future<TestGesture> _drag(WidgetTester tester, Offset from, Offset to) async {
  final gesture = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.moveBy(const Offset(12, 0));
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.moveTo(to);
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.moveBy(const Offset(1, 0));
  await tester.pump(const Duration(milliseconds: 50));
  return gesture;
}

Future<void> _drop(WidgetTester tester, TestGesture gesture) async {
  await gesture.up();
  await Harness.settle(tester);
}

Finder _row(String title) => find.text(title).first;

const _words = SongLyrics(
  songId: 1,
  syncLevel: LyricsSync.line,
  origin: LyricsOrigin.mediaServer,
  format: LyricsFormat.lrc,
  lines: [
    LyricLine(text: 'first made-up line', startMs: 1000, endMs: 4000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'second made-up line', startMs: 4000, endMs: 9000, words: [], side: LyricSide.opposite, background: [], confidence: 1),
    LyricLine(text: 'third made-up line', startMs: 30000, endMs: 34000, words: [], side: LyricSide.main, background: [], confidence: 1),
  ],
  singers: [],
  gaps: [LyricGap(afterLine: 1, startMs: 9000, endMs: 30000)],
  instrumental: false,
  fetchedUtcMs: 0,
);

void main() {
  testWidgets('a playlist: a click selects, a double click plays, the menu removes with Undo', (tester) async {
    final app = await _open(tester, '/playlist/1');
    // Its cover is drawn from its songs, never the server's picture of it.
    expect(find.byType(PlaylistCover), findsWidgets);
    await tester.tap(_row('Song 2'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(app.audio.loads, isEmpty);
    await tester.tap(_row('Song 2'));
    await Harness.settle(tester);
    expect(app.audio.loads, hasLength(1));

    await _rightClick(tester, _row('Song 3'));
    expect(find.text('Play next'), findsOneWidget);
    expect(find.text('Remove from library'), findsOneWidget);
    await _tap(tester, find.text('Remove from playlist'));
    expect(app.core.lists[1]!.songs, [1, 2]);
    expect(find.textContaining('Removed 1 song from Examples'), findsOneWidget);
    await _tap(tester, find.text('Undo'));
    expect(app.core.lists[1]!.songs, [1, 2, 3]);
  });

  testWidgets('Ctrl and Shift select several, and one menu does them all', (tester) async {
    final app = await _open(tester, '/playlist/1');
    await tester.tap(_row('Song 1'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(_row('Song 3'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await Harness.settle(tester);
    await _rightClick(tester, _row('Song 2'));
    await _tap(tester, find.text('Like 3 songs'));
    expect(app.core.liked, [1, 2, 3]);
    await _key(tester, LogicalKeyboardKey.keyZ, held: LogicalKeyboardKey.controlLeft);
    expect(app.core.liked, isEmpty);

    await _key(tester, LogicalKeyboardKey.keyA, held: LogicalKeyboardKey.controlLeft);
    await _key(tester, LogicalKeyboardKey.delete);
    expect(app.core.lists[1]!.songs, isEmpty);
  });

  testWidgets('Add to playlist saves on a tap with its tick, takes out again, and makes a new one', (tester) async {
    final app = await _open(tester, '/playlist/1');
    await _rightClick(tester, _row('Song 1'));
    await _tap(tester, find.text('Add to playlist…'));
    expect(find.byKey(const Key('add-to-playlist')), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('add-2')));
    expect(app.core.lists[2]!.songs, [1]);
    // Both playlists hold it now.
    expect(find.text('Added'), findsNWidgets(2));
    await _tap(tester, find.byKey(const ValueKey('add-2')));
    expect(app.core.lists[2]!.songs, isEmpty);
    await _tap(tester, find.text('New playlist').last);
    await tester.enterText(find.byKey(const Key('new-playlist-name')), 'Evenings');
    await _tap(tester, find.byTooltip('Create playlist'));
    expect(app.core.lists[3], isNotNull);
    expect(app.core.log, contains('rename 3 Evenings'));
  });

  testWidgets('rename and delete a playlist from its menu', (tester) async {
    final app = await _open(tester, '/playlist/1');
    await _tap(tester, find.byTooltip('More for Examples').first);
    await _tap(tester, find.text('Rename playlist'));
    await tester.enterText(find.byKey(const Key('name-field')), 'Mornings');
    await _tap(tester, find.text('Rename').last);
    expect(app.core.lists[1]!.name, 'Mornings');
    await _tap(tester, find.byTooltip('More for Mornings').first);
    await _tap(tester, find.text('Delete playlist'));
    expect(find.text('Delete “Mornings”?'), findsOneWidget);
    await _tap(tester, find.text('Delete'));
    expect(app.core.lists.containsKey(1), isFalse);
  });

  testWidgets('a song dragged to a playlist in the rail adds it; Shift moves it', (tester) async {
    final app = await _open(tester, '/playlist/1');
    var gesture = await _drag(tester, tester.getCenter(_row('Song 2')), tester.getCenter(find.byKey(const ValueKey('rail-2'))));
    expect(find.text('Add 1 song to Quiet'), findsOneWidget);
    await _drop(tester, gesture);
    expect(app.core.lists[2]!.songs, [2]);
    expect(app.core.lists[1]!.songs, [1, 2, 3]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    gesture = await _drag(tester, tester.getCenter(_row('Song 3')), tester.getCenter(find.byKey(const ValueKey('rail-2'))));
    expect(find.text('Move 1 song to Quiet'), findsOneWidget);
    await _drop(tester, gesture);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(app.core.lists[2]!.songs, [2, 3]);
    expect(app.core.lists[1]!.songs, [1, 2]);
  });

  testWidgets('Escape cancels a drag, and a new playlist target names what it made', (tester) async {
    final app = await _open(tester, '/playlist/1');
    var gesture = await _drag(tester, tester.getCenter(_row('Song 2')), tester.getCenter(find.byKey(const Key('rail-liked'))));
    await _key(tester, LogicalKeyboardKey.escape);
    await _drop(tester, gesture);
    expect(app.core.liked, isEmpty);
    expect(find.byKey(const Key('drag-image')), findsNothing);

    gesture = await _drag(tester, tester.getCenter(_row('Song 2')), tester.getCenter(find.byKey(const Key('rail-new-playlist'))));
    await _drop(tester, gesture);
    expect(find.byKey(const Key('name-field')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('name-field')), 'Found');
    await _tap(tester, find.text('Save'));
    expect(app.core.lists[3]!.name, 'Found');
  });

  testWidgets('rows reorder inside a playlist, between rows', (tester) async {
    final app = await _open(tester, '/playlist/1');
    final first = tester.getRect(find.byKey(const ValueKey('song-0')));
    final gesture = await _drag(tester, tester.getCenter(_row('Song 3')), first.topCenter + const Offset(0, 6));
    // The row itself follows the pointer.
    await Harness.settle(tester);
    expect(find.byKey(const Key('drag-row')), findsOneWidget);
    await _drop(tester, gesture);
    expect(app.core.lists[1]!.songs, [3, 1, 2]);
  });

  testWidgets('a narrow window brings the playlists up at the left edge', (tester) async {
    final app = await _open(tester, '/playlist/1', size: const Size(700, 800));
    expect(find.byKey(const Key('rail-liked')), findsNothing);
    final gesture = await _drag(tester, tester.getCenter(_row('Song 1')), const Offset(8, 400));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.byKey(const Key('drag-playlists')), findsOneWidget);
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('rail-liked'))));
    await tester.pump(const Duration(milliseconds: 50));
    await _drop(tester, gesture);
    expect(app.core.liked, [1]);
    expect(find.byKey(const Key('drag-playlists')), findsNothing);
  });

  testWidgets('the player bar plays next, and Up next takes a drop between its rows', (tester) async {
    final app = await _open(tester, '/playlist/1', size: const Size(1400, 900));
    app.container.read(playerProvider).playSongs([app.core.songsList.first], 0, StartedFrom.songs);
    await Harness.settle(tester);
    var gesture = await _drag(tester, tester.getCenter(_row('Song 3')), tester.getCenter(find.byKey(const Key('mini-player'))));
    await _drop(tester, gesture);
    expect(app.core.state.upNext.map((e) => e.song.id), [3]);

    // The strip comes with the drag.
    gesture = await _drag(tester, tester.getCenter(_row('Song 2')), const Offset(700, 450));
    await gesture.moveTo(tester.getCenter(find.byKey(const Key('play-next-strip'))));
    await tester.pump(const Duration(milliseconds: 50));
    await _drop(tester, gesture);
    expect(app.core.log.where((l) => l.startsWith('addTo playNext')), hasLength(2));
  });

  testWidgets('a finger drags after a hold, and a swipe still scrolls', (tester) async {
    final app = await _open(tester, '/playlist/1');
    final gesture = await tester.startGesture(tester.getCenter(_row('Song 2')));
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveTo(tester.getCenter(find.byKey(const ValueKey('rail-2'))));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(1, 0));
    await tester.pump(const Duration(milliseconds: 50));
    await _drop(tester, gesture);
    expect(app.core.lists[2]!.songs, [2]);

    await tester.drag(_row('Song 2'), const Offset(0, -120));
    await Harness.settle(tester);
    expect(find.byKey(const Key('drag-image')), findsNothing);
  });

  testWidgets('the pane beside a large window is sized by its edge, and shows the lyrics', (tester) async {
    final app = await _open(tester, '/home', size: const Size(1500, 900));
    final pane = find.byKey(const Key('up-next-pane'));
    final before = tester.getSize(pane).width;
    await tester.drag(find.byKey(const Key('pane-divider')), const Offset(-100, 0));
    await Harness.settle(tester);
    expect(tester.getSize(pane).width, greaterThan(before + 50));
    expect(app.container.read(preferencesProvider).paneWidth, greaterThan(before + 50));
    await _tap(tester, find.text('Lyrics').first);
    expect(find.byTooltip('Full-screen lyrics'), findsOneWidget);
  });

  testWidgets('Liked Songs follows the heart', (tester) async {
    final app = await _open(tester, '/liked');
    expect(find.text('No liked songs yet'), findsOneWidget);
    app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    await _tap(tester, find.byTooltip('Like').first);
    expect(app.core.liked, [1]);
    expect(find.text('No liked songs yet'), findsNothing);
    await _key(tester, LogicalKeyboardKey.keyD, held: LogicalKeyboardKey.controlLeft);
    expect(app.core.liked, isEmpty);
  });

  testWidgets('radio, Why this song, Not interested and Remove from library', (tester) async {
    final app = await _open(tester, '/playlist/1');
    await _rightClick(tester, _row('Song 2'));
    await _tap(tester, find.text('Start radio'));
    expect(app.core.log, contains('radio song 2'));

    await _rightClick(tester, _row('Song 2'));
    await _tap(tester, find.text('Not interested'));
    await _tap(tester, find.text('Heard it too much'));
    expect(app.core.log, contains('notInterested 2 heardTooMuch'));

    await _rightClick(tester, _row('Song 3'));
    await _tap(tester, find.text('Remove from library'));
    expect(find.text('Remove Song 3 from your library?'), findsOneWidget);
    app.core.lists[1] = (name: 'Examples', songs: [1, 2, null]);
    await _tap(tester, find.text('Remove'));
    expect(app.core.log, contains('removeFromLibrary [3]'));
    expect(find.text("A song that's no longer in your library"), findsOneWidget);
  });

  testWidgets('lyrics follow the song, and a line seeks with a way back', (tester) async {
    final app = Harness(signedIn: true);
    app.core.words = _words;
    await app.pump(tester, size: const Size(1400, 900));
    final player = app.container.read(playerProvider);
    player.playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    await _tap(tester, find.text('Lyrics').first);
    expect(find.text('second made-up line'), findsOneWidget);
    await _tap(tester, find.text('second made-up line'));
    expect(app.core.log, contains('line 1 4000'));
    expect(app.audio.log, contains('seek 4000'));
    expect(find.byKey(const Key('lyrics-back')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byKey(const Key('lyrics-back')), findsNothing);
    player.seek(15000);
    await Harness.settle(tester);
    expect(find.byKey(const Key('lyric-dots')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in const [500.0, 700.0, 1000.0, 1400.0]) {
    testWidgets('lyrics, Sleep mode and the new pages fit a $width window', (tester) async {
      final app = Harness(signedIn: true);
      app.core.words = _words;
      app.core.liked.addAll([1, 2]);
      await app.pump(tester, size: Size(width, 700));
      final player = app.container.read(playerProvider);
      player.playSongs(app.core.songsList, 0, StartedFrom.album);
      await Harness.settle(tester);
      for (final path in ['/liked', '/playlist/1', '/library', '/queue']) {
        await _go(tester, app, path);
        expect(tester.takeException(), isNull, reason: path);
      }
      await _go(tester, app, '/home');
      await _key(tester, LogicalKeyboardKey.keyL, held: LogicalKeyboardKey.controlLeft);
      await _tap(tester, find.byTooltip('Lyrics').first);
      expect(find.byKey(const Key('lyrics')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _key(tester, LogicalKeyboardKey.keyY, held: LogicalKeyboardKey.controlLeft);
      expect(find.byKey(const Key('lyrics-screen')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _key(tester, LogicalKeyboardKey.escape);

      final window = app.container.read(windowControlProvider);
      await _key(tester, LogicalKeyboardKey.keyB, held: LogicalKeyboardKey.controlLeft);
      expect(find.byKey(const Key('sleep-mode')), findsOneWidget);
      expect(window.fullScreen.value, isTrue);
      expect(window.awake, isTrue);
      player.pause();
      await Harness.settle(tester);
      expect(window.awake, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await Harness.settle(tester);
      expect(find.byTooltip('Leave Sleep mode'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byKey(const Key('sleep-mode')), findsNothing);
      expect(window.fullScreen.value, isFalse);
    });
  }

  testWidgets('the sleep timer starts, is extended, cancelled and brought back', (tester) async {
    final app = await _open(tester, '/home');
    app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    await _key(tester, LogicalKeyboardKey.keyT, held: LogicalKeyboardKey.controlLeft);
    await _tap(tester, find.text('15 min'));
    await _tap(tester, find.text('Start for 15 minutes'));
    expect(app.core.log, contains('sleep minutes 15'));
    expect(find.byKey(const Key('sleep-left')), findsOneWidget);
    await _tap(tester, find.text('Add 15 min'));
    expect(app.core.log, contains('extend 15'));
    await _tap(tester, find.text('Cancel timer'));
    expect(find.text('Timer cancelled'), findsOneWidget);
    await _tap(tester, find.text('Undo'));
    expect(app.core.log, contains('restoreSleep'));
    expect(find.byKey(const Key('sleep-chip')), findsOneWidget);
    // The timer's own end timer goes with the player.
    app.container.read(playerProvider).cancelSleepTimer();
  });
}
