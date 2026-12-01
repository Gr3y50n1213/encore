// A drag opens a gap: rows slide apart under it, in Up next and in a playlist; and
// Sleep mode's lines move from place to place rather than fade.
import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/ui/components.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/mini_player.dart';
import 'package:encore/ui/settings/settings_pages.dart';
import 'package:encore_core/encore_core.dart' hide TimeOfDay;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

Future<Harness> _open(WidgetTester tester, String path, {Size size = const Size(1500, 900)}) async {
  final app = Harness(signedIn: true);
  await app.pump(tester, size: size);
  app.container.read(routerProvider).go(path);
  await Harness.settle(tester);
  return app;
}

/// The song playing, and the others after it in Up next.
Future<Harness> _queued(WidgetTester tester) async {
  final app = await _open(tester, '/home');
  app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.songs);
  await Harness.settle(tester);
  return app;
}

/// The title of the song at `place` in Up next.
Finder _next(Harness app, int place) {
  final entry = app.core.state.upNext[place];
  return find.descendant(of: find.byKey(ValueKey('next-${entry.uid}')), matching: find.text(entry.song.title));
}

Future<TestGesture> _lift(WidgetTester tester, Offset from) async {
  final gesture = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump(const Duration(milliseconds: 20));
  await gesture.moveBy(const Offset(0, 7));
  await tester.pump(const Duration(milliseconds: 20));
  return gesture;
}

/// Moves there and draws the first frame of the rows' slide.
Future<void> _over(WidgetTester tester, TestGesture gesture, Offset to) async {
  await gesture.moveTo(to);
  await tester.pump();
}

const _words = SongLyrics(
  songId: 1,
  syncLevel: LyricsSync.line,
  origin: LyricsOrigin.mediaServer,
  format: LyricsFormat.lrc,
  lines: [
    LyricLine(text: 'first made-up line', startMs: 1000, endMs: 4000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'second made-up line', startMs: 4000, endMs: 9000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'third made-up line', startMs: 30000, endMs: 34000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'fourth made-up line', startMs: 34000, endMs: 38000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'fifth made-up line', startMs: 38000, endMs: 42000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'sixth made-up line', startMs: 42000, endMs: 46000, words: [], side: LyricSide.main, background: [], confidence: 1),
  ],
  singers: [],
  gaps: [LyricGap(afterLine: 1, startMs: 9000, endMs: 30000)],
  instrumental: false,
  fetchedUtcMs: 0,
);

void main() {
  testWidgets('Up next: rows slide out of the way of a dragged row, which lands in the gap', (tester) async {
    final app = await _queued(tester);
    final ids = [for (final e in app.core.state.upNext) e.song.id];
    expect(ids.length, greaterThanOrEqualTo(2));
    final a = tester.getCenter(_next(app, 0));
    final b = tester.getCenter(_next(app, 1));
    final first = _next(app, 0);
    final height = b.dy - a.dy;

    final gesture = await _lift(tester, b);
    await _over(tester, gesture, a);
    await tester.pump(const Duration(milliseconds: 60));
    // On its way: neither where it was nor yet a row down.
    final mid = tester.getCenter(first).dy;
    expect(mid, greaterThan(a.dy + 1));
    expect(mid, lessThan(a.dy + height - 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(first).dy, closeTo(a.dy + height, 0.5));
    // The row follows the pointer.
    final held = tester.getTopLeft(find.byKey(const Key('drag-row')));
    await gesture.moveBy(const Offset(0, 5));
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const Key('drag-row'))).dy, closeTo(held.dy + 5, 0.5));
    // No strip comes to push the rows away.
    expect(find.byKey(const Key('play-next-strip')), findsNothing);

    await gesture.up();
    await Harness.settle(tester);
    expect([for (final e in app.core.state.upNext) e.song.id].take(2), [ids[1], ids[0]]);
    expect(tester.getCenter(_next(app, 0)).dy, closeTo(a.dy, 0.5));
    expect(tester.getCenter(_next(app, 1)).dy, closeTo(b.dy, 0.5));
  });

  testWidgets('Up next: Escape slides the rows back and moves nothing', (tester) async {
    final app = await _queued(tester);
    final ids = [for (final e in app.core.state.upNext) e.song.id];
    final a = tester.getCenter(_next(app, 0));
    final gesture = await _lift(tester, tester.getCenter(_next(app, 1)));
    await _over(tester, gesture, a);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await gesture.up();
    await Harness.settle(tester);
    expect(find.byKey(const Key('drag-image')), findsNothing);
    expect([for (final e in app.core.state.upNext) e.song.id], ids);
    expect(tester.getCenter(_next(app, 0)).dy, closeTo(a.dy, 0.5));
  });

  testWidgets('a selection dragged along a playlist opens room for all of it', (tester) async {
    final app = await _open(tester, '/playlist/1');
    Offset at(int i) => tester.getCenter(
          find.descendant(of: find.byKey(ValueKey('song-$i')), matching: find.text('Song ${i + 1}')),
        );
    final first = at(0);
    final second = at(1);
    final third = at(2);
    final height = second.dy - first.dy;
    await tester.tapAt(second);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(third);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await Harness.settle(tester);

    final gesture = await _lift(tester, second);
    await _over(tester, gesture, first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(at(0).dy, closeTo(first.dy + 2 * height, 0.5));
    await gesture.up();
    await Harness.settle(tester);
    expect(app.core.lists[1]!.songs, [2, 3, 1]);
    // The first place holds the second song now, and stands where the row stood.
    final moved = find.descendant(of: find.byKey(const ValueKey('song-0')), matching: find.text('Song 2'));
    expect(tester.getCenter(moved).dy, closeTo(first.dy, 0.5));
  });

  testWidgets('a song from a list opens room in Up next, and the room closes when it leaves', (tester) async {
    final app = await _open(tester, '/playlist/1');
    app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.songs);
    await Harness.settle(tester);
    final source = find.descendant(of: find.byKey(const ValueKey('song-2')), matching: find.text('Song 3'));
    final count = app.core.state.upNext.length;
    final gesture = await _lift(tester, tester.getCenter(source));
    // The "Play next" strip comes with the drag and moves the queue down once.
    final top = tester.getCenter(_next(app, 0));
    await _over(tester, gesture, top);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(_next(app, 0)).dy, greaterThan(top.dy + 30));
    final tail = find.descendant(of: find.byKey(const Key('queue')), matching: find.byKey(const Key('gap-tail')));
    expect(tester.getSize(tail).height, greaterThan(30));
    // Away from the list the gap closes.
    await _over(tester, gesture, const Offset(300, 20));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getCenter(_next(app, 0)).dy, closeTo(top.dy, 0.5));
    await _over(tester, gesture, top);
    await gesture.up();
    await Harness.settle(tester);
    expect(app.core.state.upNext.length, count + 1);
    expect(app.core.log, contains('addTo upNext - [3] 0'));
  });

  testWidgets('shuffle goes off, shuffle, Smart shuffle, off; Play is as tall as its neighbours', (tester) async {
    final app = await _queued(tester);
    Future<void> press(String now) async {
      await tester.tap(find.byTooltip(now).first);
      await Harness.settle(tester);
    }

    await press('Shuffle off');
    expect(find.byTooltip('Shuffle on'), findsWidgets);
    await press('Shuffle on');
    expect(app.core.log, contains('smartShuffleUpNext'));
    expect(find.byIcon(Icons.auto_awesome_rounded), findsWidgets);
    await press('Smart shuffle on');
    expect(app.core.state.shuffle, isFalse);
    expect(find.byTooltip('Shuffle off'), findsWidgets);

    // Autoplay is switched in the queue's heading.
    final was = app.core.state.autoplayEnabled;
    await tester.tap(find.byKey(const Key('autoplay')));
    await Harness.settle(tester);
    expect(app.core.state.autoplayEnabled, !was);

    app.container.read(routerProvider).push('/now-playing').ignore();
    await Harness.settle(tester);
    final play = find.byType(PlayButton).hitTestable();
    expect(tester.getSize(play), const Size(86, 52));
    expect(tester.getSize(find.byType(TransportArrow).hitTestable().first).height, 52);
  });

  testWidgets('Sleep mode: a new line glides into the middle; a seek and Motion off cut', (tester) async {
    final app = await _open(tester, '/home', size: const Size(1280, 800));
    app.core.words = _words;
    app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
    await Harness.settle(tester);
    final ticket = app.audio.loads.single.ticket;
    app.audio.tell(AudioEventKind.started, ticket);
    app.audio.tell(AudioEventKind.position, ticket, position: 1500, listened: 1500);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await Harness.settle(tester);
    Finder line(String which) => find.text('$which made-up line');
    double y(String which) => tester.getCenter(line(which)).dy;
    final middle = y('first');
    final below = y('second');
    expect(below, greaterThan(middle + 20));

    Future<void> to(int ms) async {
      app.audio.tell(AudioEventKind.position, ticket, position: ms, listened: ms);
      await tester.pump();
      await tester.pump();
    }

    await to(4100);
    await tester.pump(const Duration(milliseconds: 350));
    final mid = y('second');
    expect(mid, greaterThan(middle + 5));
    expect(mid, lessThan(below - 5));
    expect(y('first'), lessThan(middle - 5));
    await tester.pump(const Duration(milliseconds: 500));
    expect(y('second'), closeTo(middle, 1));

    // Far on: it is there at once.
    await to(42500);
    expect(y('sixth'), closeTo(middle, 1));

    app.container.read(motionProvider.notifier).set('off');
    await Harness.settle(tester);
    await to(38500);
    expect(y('fifth'), closeTo(middle, 1));
    app.container.read(playerProvider).pause();
    await Harness.settle(tester);
    // The controls' own timer.
    await tester.pump(const Duration(seconds: 6));
  });
}
