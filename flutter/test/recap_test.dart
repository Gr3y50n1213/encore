// The year recap (ADR windows-0009): which screens a document gets and their words,
// the story's rules, the colours' contrast whatever the art, and the story itself
// over the stand-in core, at window sizes and text sizes from the smallest up.

import 'dart:io';

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/core/folders.dart';
import 'package:encore/desktop/window_control.dart';
import 'package:encore/recap/colours.dart';
import 'package:encore/recap/document.dart';
import 'package:encore/recap/pages.dart';
import 'package:encore/recap/saver.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/recap/parts.dart';
import 'package:encore/ui/recap/story.dart' show RecapStoryState;
import 'package:encore/ui/recap_pages.dart';
import 'package:encore/ui/settings/settings_pages.dart' show motionProvider;
import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/recap_demo.dart';

/// Keeps what Save hands over.
class _Saver implements RecapSaver {
  final List<(String, Uint8List)> saved = [];

  @override
  Future<SavedPicture?> save(String name, Uint8List png) async {
    saved.add((name, png));
    return (path: name, chosen: true);
  }
}

Recap _parse(String json) => Recap.parse(json, year: 2026);

Recap _fixture(String name) =>
    _parse(File('../android/app/src/test/resources/recap/$name.expected.json').readAsStringSync());

/// Opens the story of a made-up year.
Future<Harness> _open(
  WidgetTester tester, {
  RecapDemo? demo,
  int? month,
  Size size = const Size(1200, 800),
  RecapSaver? saver,
  void Function(Harness app)? before,
}) async {
  final app = Harness(signedIn: true, saver: saver);
  (demo ?? RecapDemo()).into(app.core, month: month);
  await app.pump(tester);
  tester.view.physicalSize = size;
  before?.call(app);
  app.container.read(routerProvider).go(recapPath(2026, month));
  await Harness.settle(tester);
  return app;
}

RecapStoryState _story(WidgetTester tester) => tester.state<RecapStoryState>(find.byType(RecapStory));

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await Harness.settle(tester);
}

Future<void> _to(WidgetTester tester, int screen) async {
  while (_story(tester).index < screen) {
    await _key(tester, LogicalKeyboardKey.arrowRight);
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await Harness.settle(tester);
  await tester.tap(finder);
  await Harness.settle(tester);
}

/// The clock runs for [seconds], a frame at a time.
Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('screens and words', () {
    test('a full year gives the seven screens in their order', () {
      final pages = RecapPages.of(_parse(RecapDemo().document()));
      expect(pages.map((p) => p.runtimeType), [
        WelcomePage,
        ArtistPageData,
        SongsPageData,
        AlbumPageData,
        MinutesPageData,
        SharePageData,
        PlaylistPageData,
      ]);
      expect(RecapPages.segments(pages), [1, 2, 3, 4, 5]);
      expect(RecapPages.finishedFrom(pages), 5);
      expect((pages[5] as SharePageData).pictures, SharePictureKind.values);
    });

    test('a month shows the screens it has data for, in its own words', () {
      final recap = _parse(RecapDemo().document(month: 11));
      final pages = RecapPages.of(recap);
      expect(pages.map((p) => p.runtimeType), [WelcomePage, SongsPageData, MinutesPageData, SharePageData]);
      expect(RecapWords.mark(recap), 'Nov');
      expect(RecapWords.welcomeTitle(recap), 'Your November in music');
      expect(RecapWords.welcomeButton(recap), 'Play my month');
      expect(RecapWords.shareTitle(recap), 'Share your November');
      expect(recap.label, 'November');
    });

    test('the engine\'s own documents read, whatever else they hold', () {
      for (final name in ['heavy', 'light', 'so-far', 'cleared', 'very-new']) {
        final recap = _fixture(name);
        final pages = RecapPages.of(recap);
        expect(pages.isEmpty, recap.kind == 'none', reason: name);
      }
      final heavy = RecapPages.of(_fixture('heavy'));
      expect(heavy.first, isA<WelcomePage>());
      expect(heavy.whereType<SongsPageData>().single.top.length, lessThanOrEqualTo(5));
      expect(heavy.last, isA<PlaylistPageData>());
    });

    test('nothing, a broken beat and a document that is none', () {
      expect(RecapPages.of(_parse('{"kind":"none","noneReason":"off","beats":[]}')), isEmpty);
      final broken = _parse('{"kind":"full","beats":[{"id":"topArtist","data":{"type":"topArtist","top":[]}},'
          '{"id":"minutes","data":{"type":"minutes"}},{"id":"new","data":{"type":"new"}}]}');
      expect(RecapPages.of(broken), isEmpty);
      expect(() => _parse('[1]'), throwsFormatException);
      expect(() => _parse('no'), throwsFormatException);
    });

    test('the words', () {
      expect(RecapFormat.count(4466), '4,466');
      expect(RecapFormat.count(1234567), '1,234,567');
      expect(RecapFormat.hour(0), '12 am');
      expect(RecapFormat.hour(12), '12 pm');
      expect(RecapFormat.hour(23), '11 pm');
      expect(RecapFormat.day('2026-03-02'), 'Mar 2');
      expect(RecapFormat.day('not a day'), 'not a day');
      expect(RecapWords.listened(31 * 60000), '31 minutes');
      expect(RecapWords.listened(91 * 60000), '2 hours');
      expect(RecapWords.minutesLine(const MinutesPageData(22000, 22, null, 7)), '15 whole days, mostly around 10 pm');
      expect(RecapWords.minutesLine(const MinutesPageData(130, null, 'morning', 7)), '2 hours, mostly in the morning');
      expect(RecapWords.minutesLine(const MinutesPageData(40, null, null, 7)), isNull);
      const album = AlbumEntry(name: 'A', artist: 'B', plays: 1, listenedMs: 3600000);
      expect(RecapWords.albumBadge(const AlbumPageData(album, 14, 7)), ('14×', null));
      expect(RecapWords.albumBadge(const AlbumPageData(album, null, 7)), ('1', 'play'));
      expect(RecapWords.albumLine(const AlbumPageData(album, 1, 7)), '\u2068B\u2069 · front to back, once');
      expect(RecapWords.albumLine(const AlbumPageData(album, 0, 7)), '\u2068B\u2069 · 1 hour');
      expect(
        RecapWords.playlistLine(const CloserData(songKeys: ['a'], count: 100, durationMs: 24900000, durationKnown: 100)),
        '100 songs · 6 h 55 min',
      );
      expect(RecapWords.playlistLine(const CloserData(songKeys: ['a'], durationMs: 60000)), '1 song');
      final recap = _parse(RecapDemo().document(soFar: true));
      expect(RecapWords.welcomeNote(recap, RecapFormat.countedThrough(recap)), 'So far, to Dec 20');
      expect(RecapWords.pictureLabel(recap, SharePictureKind.artist), 'My top artist · ’26');
    });

    test('the story\'s rules', () {
      expect(RecapRules.tapZone(0, 1000), RecapTap.back);
      expect(RecapRules.tapZone(349, 1000), RecapTap.back);
      expect(RecapRules.tapZone(350, 1000), RecapTap.forward);
      expect(RecapRules.tapZone(999, 1000, rtl: true), RecapTap.back);
      expect(RecapRules.tapZone(10, 0), RecapTap.forward);
      expect(RecapRules.cardMillis(0), 6000);
      expect(RecapRules.cardMillis(7), 7000);
      expect(RecapRules.cardMillis(60), 9000);
      const day = Duration.millisecondsPerDay;
      const now = 100 * day;
      expect(RecapRules.resumeIndex(4, now - day, now, finished: false, count: 7), 4);
      expect(RecapRules.resumeIndex(4, now - 31 * day, now, finished: false, count: 7), 0);
      expect(RecapRules.resumeIndex(4, now - day, now, finished: true, count: 7), 0);
      expect(RecapRules.resumeIndex(9, now, now, finished: false, count: 3), 2);
      expect(RecapRules.resumeIndex(3, now + day, now, finished: false, count: 7), 0);
    });

    test('only a break inside a word counts', () {
      expect(breaksAWord('Raedonos', [4, 8]), isTrue);
      expect(breaksAWord('Long Name', [5, 9]), isFalse);
      expect(breaksAWord('Half-Light', [5, 10]), isFalse);
      expect(breaksAWord('夜に駆ける', [2, 5]), isFalse);
    });
  });

  group('colours', () {
    /// Pictures of every sort: each hue, pale, deep, grey, black, white.
    List<RecapSeed> seeds() {
      final hues = [
        for (var h = 0; h < 360; h += 12)
          for (final (s, l) in const [(1.0, 0.5), (0.6, 0.15), (0.5, 0.85)])
            HSLColor.fromAHSL(1, h.toDouble(), s, l).toColor().toARGB32(),
      ];
      const flat = [0xFF000000, RecapColour.white, 0xFF808080, 0xFF030204, 0xFFFEFDF8];
      return [
        for (final c in [...hues, ...flat, ...RecapTones.defaults]) RecapSeed(c),
        RecapSeed(hues[0], hues[30]),
      ];
    }

    test('every screen\'s colours read whatever the art', () {
      const least = RecapColour.minContrast;
      for (final seed in seeds()) {
        final t = RecapTones.of(seed);
        double on(Color a, Color b) => RecapColour.contrast(a.toARGB32(), b.toARGB32());
        final where = 'seed ${seed.main.toRadixString(16)}';
        for (final ground in [t.ground, t.container, t.containerHigh]) {
          expect(on(t.text, ground), greaterThanOrEqualTo(least), reason: 'text, $where');
          expect(on(Colors.white, ground), greaterThanOrEqualTo(least), reason: 'title, $where');
          expect(on(t.accent, ground), greaterThanOrEqualTo(least), reason: 'accent, $where');
        }
        expect(on(t.onAccent, t.accent), greaterThanOrEqualTo(least), reason: 'on accent, $where');
        expect(on(t.onAccent, Colors.white), greaterThanOrEqualTo(least), reason: 'number badge, $where');
        expect(on(t.onSoft, t.soft), greaterThanOrEqualTo(least), reason: 'on soft, $where');
        expect(on(t.onBadge, t.badge), greaterThanOrEqualTo(least), reason: 'on badge, $where');
        expect(on(t.accent, t.track), greaterThanOrEqualTo(3), reason: 'progress, $where');
      }
    });

    test('a tone keeps its lightness at any hue', () {
      for (final tone in [10.0, 25.0, 50.0, 82.0, 91.0]) {
        for (var hue = 0; hue < 360; hue += 15) {
          expect(RecapLab.of(RecapLab.colour(tone, 80, hue.toDouble())).$1, closeTo(tone, 1), reason: '$tone $hue');
        }
      }
      expect(RecapLab.colour(100, 0, 0), RecapColour.white);
    });

    test('a grey picture gives grey colours', () {
      final t = RecapTones.of(const RecapSeed(0xFF808080));
      for (final c in [t.ground, t.container, t.accent, t.text, t.badge]) {
        expect(RecapLab.of(c.toARGB32()).$2, lessThan(3));
      }
    });

    test('a picture leads with its colour', () {
      const grey = 0xFF202020;
      const red = 0xFFD83020;
      const blue = 0xFF2050D0;
      final seed = RecapSeed.of([for (var i = 0; i < 100; i++) i < 60 ? grey : (i < 85 ? red : blue)])!;
      expect(RecapLab.of(seed.main).$3, closeTo(RecapLab.of(red).$3, 8));
      expect(RecapLab.of(seed.second!).$3, closeTo(RecapLab.of(blue).$3, 8));
      final plain = RecapSeed.of([for (var i = 0; i < 100; i++) i.isEven ? grey : RecapColour.white])!;
      expect(RecapLab.of(plain.main).$2, lessThan(3));
      expect(plain.second, isNull);
      expect(RecapSeed.of(const []), isNull);
    });

    test('the year\'s colours leave out greys and always have some', () {
      final year = RecapTones.yearColours(['#eb77b3', '#1d1a1e', '#2f5b9c']);
      expect(year.take(2), [0xFFEB77B3, 0xFF2F5B9C]);
      expect(RecapTones.yearColours(const []), RecapTones.defaults);
    });
  });

  group('the story', () {
    testWidgets('the welcome waits; timed screens move on and their place is kept', (tester) async {
      final app = await _open(tester);
      expect(find.text('Your year in music'), findsOneWidget);
      expect(find.text('’26'), findsOneWidget);
      await _wait(tester, 20);
      expect(_story(tester).index, 0);
      await _tap(tester, find.text('Play my year'));
      expect(find.text('Your top artist'), findsOneWidget);
      expect(find.text('Mara Quill'), findsOneWidget);
      expect(find.text('248 plays'), findsOneWidget);
      expect(app.core.log, contains('recapProgress 2026 1 false'));
      await _wait(tester, 7);
      expect(_story(tester).index, 2);
      expect(find.text('Your songs'), findsOneWidget);
      await _wait(tester, 40);
      // Share waits, and reaching it finishes the story.
      expect(_story(tester).index, 5);
      expect(find.text('Share your year'), findsOneWidget);
      expect(app.core.log, contains('recapProgress 2026 5 true'));
      expect(_story(tester).ticking, isFalse);
      await _tap(tester, find.text('Your ’26 playlist'));
      expect(find.text('Your Top Songs 2026'), findsOneWidget);
      expect(find.text('12 songs · 40 min'), findsOneWidget);
      await _tap(tester, find.text('Watch again'));
      expect(_story(tester).index, 0);
    });

    testWidgets('Left and Right step, Space pauses and Escape closes', (tester) async {
      await _open(tester);
      await _to(tester, 2);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(_story(tester).index, 1);
      await _key(tester, LogicalKeyboardKey.space);
      expect(_story(tester).ticking, isFalse);
      await _wait(tester, 20);
      expect(_story(tester).index, 1);
      await _key(tester, LogicalKeyboardKey.space);
      expect(_story(tester).ticking, isTrue);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.byType(RecapStory), findsNothing);
    });

    testWidgets('a click on the left goes back, elsewhere forward, but not at once', (tester) async {
      await _open(tester);
      await _to(tester, 2);
      // Empty ground at each side, level with the middle.
      await tester.tapAt(const Offset(8, 400));
      await Harness.settle(tester);
      expect(_story(tester).index, 1);
      await tester.tapAt(const Offset(1192, 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_story(tester).index, 2);
      // The first 300 ms of a screen take no click.
      await tester.tapAt(const Offset(1192, 400));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_story(tester).index, 2);
      await Harness.settle(tester);
      await tester.tapAt(const Offset(1192, 400));
      await Harness.settle(tester);
      expect(_story(tester).index, 3);
    });

    testWidgets('holding the mouse pauses, hides the top row and does not step', (tester) async {
      await _open(tester);
      await _to(tester, 1);
      final hidden = find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0);
      final before = tester.widgetList(hidden).length;
      final press = await tester.startGesture(const Offset(1192, 400), kind: PointerDeviceKind.mouse);
      await Harness.settle(tester);
      expect(_story(tester).ticking, isFalse);
      expect(tester.widgetList(hidden).length, before + 2);
      await _wait(tester, 20);
      await press.up();
      await Harness.settle(tester);
      expect(_story(tester).index, 1);
      expect(_story(tester).ticking, isTrue);
      expect(tester.widgetList(hidden).length, before);
    });

    testWidgets('behind another window nothing moves or sounds on', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final app = await _open(tester);
      await _to(tester, 1);
      app.audio.log.clear();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await Harness.settle(tester);
      expect(_story(tester).ticking, isFalse);
      expect(app.audio.log, contains('pause'));
      final at = _story(tester).progress;
      await _wait(tester, 20);
      expect(_story(tester).progress, at);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await Harness.settle(tester);
      expect(_story(tester).ticking, isTrue);
      expect(app.audio.log, contains('play'));
    });

    testWidgets('it resumes where it was left, with Start over', (tester) async {
      await _open(tester, before: (app) {
        app.core.recapPlace = RecapProgress(
          year: 2026,
          card: 3,
          finished: false,
          updatedUtcMs: DateTime.now().millisecondsSinceEpoch,
        );
      });
      expect(_story(tester).index, 3);
      expect(find.text('Your top album'), findsOneWidget);
      await _tap(tester, find.text('Start over'));
      expect(_story(tester).index, 0);
    });

    testWidgets('a screen\'s song pauses the music, which comes back', (tester) async {
      final app = Harness(signedIn: true);
      final demo = RecapDemo()..into(app.core);
      await app.pump(tester, size: const Size(1200, 800));
      final player = app.container.read(playerProvider);
      player.playSongs(demo.songs, 0, StartedFrom.album);
      await Harness.settle(tester);
      app.container.read(routerProvider).go(recapPath(2026));
      await Harness.settle(tester);
      expect(player.state.value.playing, isTrue);
      final loads = app.audio.loads.length;
      await _to(tester, 1);
      expect(app.audio.loads.length, loads + 1);
      expect(player.state.value.playing, isFalse);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(app.audio.log, contains('dispose'));
      expect(player.state.value.playing, isTrue);
    });

    testWidgets('choosing a song plays it and stops the screen moving on', (tester) async {
      final app = await _open(tester);
      await _to(tester, 2);
      // The number one plays by itself, from where the document says.
      expect(app.audio.loads.last.startMs, 5000);
      await _tap(tester, find.byKey(const ValueKey('recap-song-2')));
      expect(app.audio.loads.last.id, 2);
      await _wait(tester, 20);
      expect(_story(tester).index, 2);
      await _tap(tester, find.text('Next'));
      expect(_story(tester).index, 3);
    });

    testWidgets('with the sound off nothing plays, and it stays off', (tester) async {
      final app = await _open(tester);
      await _to(tester, 1);
      await _tap(tester, find.byTooltip('Sound on'));
      expect(app.container.read(preferencesProvider).recapSound, isFalse);
      final loads = app.audio.loads.length;
      await _to(tester, 3);
      expect(app.audio.loads.length, loads);
    });

    testWidgets('Play album plays it, and the screens play no more songs over it', (tester) async {
      final app = await _open(tester);
      await _to(tester, 3);
      expect(find.text('14×'), findsOneWidget);
      await _tap(tester, find.text('Play album'));
      expect(app.core.log, contains('play 0'));
      expect(app.container.read(playerProvider).state.value.playing, isTrue);
      final loads = app.audio.loads.length;
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(app.audio.loads.length, loads);
      expect(app.container.read(playerProvider).state.value.playing, isTrue);
    });

    testWidgets('the playlist plays, shuffles and saves to the library', (tester) async {
      final app = await _open(tester);
      await _to(tester, 6);
      await _tap(tester, find.text('Play'));
      expect(app.core.log, contains('play 0'));
      await _tap(tester, find.byKey(const ValueKey('recap-track-2')));
      expect(app.core.log, contains('play 2'));
      await _tap(tester, find.byTooltip('Shuffle'));
      expect(app.container.read(playerProvider).state.value.queue!.shuffle, isTrue);
      await _tap(tester, find.byTooltip('Save to library'));
      expect(app.core.log.where((l) => l.startsWith('addTo newPlaylist')), hasLength(1));
      expect(app.core.log.where((l) => l.startsWith('rename ') && l.endsWith('Your Top Songs 2026')), hasLength(1));
      expect(find.text('Saved Your Top Songs 2026 to your library'), findsOneWidget);
      expect(find.byTooltip('Saved to your library'), findsOneWidget);
    });

    testWidgets('while the pictures are between two, the pills stay beside them', (tester) async {
      await _open(tester, size: const Size(900, 700));
      await _to(tester, 5);
      await _tap(tester, find.byKey(const Key('recap-dot-songs')));
      // What shows of a card: its own box, cut by its clip.
      Rect shows(SharePictureKind kind) {
        final clip = find.descendant(of: find.byKey(ValueKey(kind)), matching: find.byType(ClipRRect)).first;
        final box = tester.getRect(clip);
        return tester.widget<ClipRRect>(clip).clipper!.getClip(box.size).outerRect.shift(box.topLeft);
      }

      final whole = shows(SharePictureKind.songs);
      final drag = await tester.startGesture(whole.center);
      await drag.moveBy(const Offset(-30, 0));
      // About half way to the next picture, and held there.
      await drag.moveBy(Offset(-(whole.width / 2 - 30), 0));
      await tester.pump();
      final row = [for (final kind in SharePictureKind.values) shows(kind)];
      expect(row[1].width, lessThan(whole.width - 20), reason: 'the cards are between two');
      for (var i = 1; i < row.length; i++) {
        expect(row[i].left - row[i - 1].right, closeTo(8, 1), reason: 'the gap before picture $i');
      }
      await drag.up();
      await Harness.settle(tester);
    });

    testWidgets('Save draws the chosen picture at 1080 by 1920', (tester) async {
      final saver = _Saver();
      await _open(tester, saver: saver, size: const Size(900, 700));
      await _to(tester, 5);
      await _tap(tester, find.byKey(const Key('recap-dot-songs')));
      await tester.tap(find.text('Save'));
      for (var i = 0; i < 100 && saver.saved.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      final (name, png) = saver.saved.single;
      expect(name, 'Name from the core 2026 songs.png');
      final header = ByteData.sublistView(png, 0, 24);
      expect(header.getUint32(16), 1080);
      expect(header.getUint32(20), 1920);
      await Harness.settle(tester);
      expect(find.text('Picture saved'), findsOneWidget);
      // The message stands clear of the button.
      expect(tester.getBottomLeft(find.text('Picture saved')).dy, lessThan(tester.getTopLeft(find.text('Save')).dy));
    });

    testWidgets('a month keeps no place', (tester) async {
      final app = await _open(tester, month: 11);
      expect(find.text('Your November in music'), findsOneWidget);
      await _tap(tester, find.text('Play my month'));
      expect(find.text('Your songs'), findsOneWidget);
      expect(app.core.log.where((l) => l.startsWith('recapProgress')), isEmpty);
    });

    testWidgets('with motion off nothing moves by itself, but the story goes on', (tester) async {
      final app = await _open(tester, before: (app) => app.container.read(motionProvider.notifier).set('off'));
      expect(tester.stateList<DriftState>(find.byType(Drift)).where((d) => d.moving), isEmpty);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await _to(tester, 1);
      await _wait(tester, 8);
      expect(_story(tester).index, 2);
      await _to(tester, 5);
      expect(tester.binding.hasScheduledFrame, isFalse);
      app.container.read(motionProvider.notifier).set('system');
    });

    testWidgets('the welcome drifts only while it can be seen', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _open(tester);
      Iterable<DriftState> drifts() => tester.stateList<DriftState>(find.byType(Drift));
      expect(drifts().every((d) => d.moving), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await Harness.settle(tester);
      expect(drifts().any((d) => d.moving), isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('with a screen reader buttons step, and nothing moves or plays by itself', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final app = await _open(tester);
      await _tap(tester, find.byTooltip('Next screen'));
      expect(app.audio.loads, isEmpty);
      await _wait(tester, 20);
      expect(_story(tester).index, 1);
      await _tap(tester, find.byTooltip('Previous screen'));
      expect(_story(tester).index, 0);
    });

    testWidgets('no recap: it says so plainly', (tester) async {
      final app = Harness(signedIn: true);
      await app.pump(tester);
      app.container.read(routerProvider).go(recapPath(2026));
      await Harness.settle(tester);
      expect(find.text('Your 2026 builds as you listen'), findsOneWidget);
      app.core.recapJson = '{"kind":"none","noneReason":"off","beats":[]}';
      await _tap(tester, find.text('Close'));
      app.container.read(routerProvider).go(recapPath(2026, 3));
      await Harness.settle(tester);
      expect(find.text('Recap is off. Turn it on under Your recap.'), findsOneWidget);
    });
  });

  group('layout', () {
    const sizes = [
      Size(360, 432),
      Size(420, 760),
      Size(720, 480),
      Size(900, 1000),
      Size(1280, 752),
      Size(1920, 1032),
    ];
    for (final (name, demo) in [
      ('short names', RecapDemo()),
      ('long names', RecapDemo(suffix: recapLong)),
      (
        'other scripts',
        RecapDemo(names: const [
          ('夜に駆けるとても長い曲の名前はここに収まりきらないのです', 'とてもとても長いアーティストの名前'),
          ('أغنية طويلة جدا لا يمكن أن تتسع', 'فرقة الفوانيس'),
          ('Supercalifragilisticexpialidocious', 'Antidisestablishmentarianism'),
        ])
      ),
    ]) {
      for (final scale in [1.0, 2.0]) {
        // An overflow is an error, which fails the test.
        testWidgets('every screen fits, $name, text $scale', (tester) async {
          final app = await _open(tester, demo: demo);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          app.container.read(motionProvider.notifier).set('off');
          for (var screen = 0; screen < 7; screen++) {
            await _to(tester, screen);
            // Paused, so no screen moves on while the sizes are tried.
            await _key(tester, LogicalKeyboardKey.space);
            for (final size in sizes) {
              tester.view.physicalSize = size;
              await Harness.settle(tester);
              expect(tester.takeException(), isNull, reason: 'screen $screen at $size');
            }
          }
        });
      }
    }

    testWidgets('the smallest window shows the way in and Save without scrolling', (tester) async {
      const smallest = Size(360, 432);
      await _open(tester, size: smallest);
      expect(tester.getBottomLeft(find.text('Play my year')).dy, lessThan(smallest.height));
      await _to(tester, 5);
      expect(tester.getBottomLeft(find.text('Save')).dy, lessThan(smallest.height));
    });

    // Each screen's main button, whole in the window without scrolling.
    const main = ['Play my year', 'Next', 'Next', 'Play album', 'Next', 'Save', 'Play'];
    for (final scale in [1.0, 1.6, 2.0]) {
      testWidgets('the main button is always whole, text $scale', (tester) async {
        final app = await _open(tester);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        app.container.read(motionProvider.notifier).set('off');
        for (var screen = 0; screen < 7; screen++) {
          await _to(tester, screen);
          await _key(tester, LogicalKeyboardKey.space);
          for (final size in const [Size(360, 432), Size(420, 760), Size(720, 432), Size(720, 480)]) {
            tester.view.physicalSize = size;
            await Harness.settle(tester);
            final button = find.widgetWithText(FilledButton, main[screen]);
            final reason = 'screen $screen at $size';
            expect(button, findsOneWidget, reason: reason);
            final at = tester.getRect(button);
            expect(at.top, greaterThanOrEqualTo(0), reason: reason);
            expect(at.bottom, lessThanOrEqualTo(size.height), reason: reason);
            expect(at.height, greaterThanOrEqualTo(48), reason: reason);
            // Nothing lies over it, and no scroll view cuts it.
            expect(button.hitTestable(), findsOneWidget, reason: reason);
          }
        }
      });
    }

    testWidgets('a cut screen keeps its scroll bar, a whole one has none', (tester) async {
      final app = await _open(tester, size: const Size(360, 432));
      app.container.read(motionProvider.notifier).set('off');
      await _to(tester, 2);
      await _key(tester, LogicalKeyboardKey.space);
      bool bar() => tester.widgetList<Scrollbar>(find.byType(Scrollbar)).any((b) => b.thumbVisibility ?? false);
      expect(bar(), isTrue);
      tester.view.physicalSize = const Size(1280, 800);
      await Harness.settle(tester);
      expect(bar(), isFalse);
    });

    testWidgets('two panes in a wide window, one column in a narrow one', (tester) async {
      await _open(tester);
      await _to(tester, 1);
      final picture = find.bySemanticsLabel('Picture of your top artist');
      final name = find.text('Mara Quill');
      expect(tester.getCenter(picture).dx, lessThan(tester.getTopLeft(name).dx));
      tester.view.physicalSize = const Size(500, 800);
      await Harness.settle(tester);
      expect(tester.getBottomLeft(picture).dy, lessThan(tester.getTopLeft(name).dy));
    });
  });

  group('saving', () {
    test('without a file chooser it goes to Pictures, never over another', () async {
      final home = Directory.systemTemp.createTempSync('recap-save');
      addTearDown(() => home.deleteSync(recursive: true));
      final saver = RecapSaver(WindowControl(), UserFolders(base: home));
      final first = await saver.save('a.png', Uint8List.fromList([1]));
      final second = await saver.save('a.png', Uint8List.fromList([2]));
      expect(first!.chosen, isFalse);
      expect(second!.path, endsWith('a (2).png'));
      expect(File(first.path).readAsBytesSync(), [1]);
    });

    testWidgets('with one, the person chooses, and closing it saves nothing', (tester) async {
      final home = Directory.systemTemp.createTempSync('recap-choose');
      addTearDown(() => home.deleteSync(recursive: true));
      String? answer;
      final asked = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(WindowControl.channel, (call) async {
        if (call.method == 'start') return {'chooser': true};
        asked.add(call.arguments);
        return answer;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(WindowControl.channel, null));
      final window = WindowControl();
      await window.start();
      final saver = RecapSaver(window, UserFolders(base: home));
      await tester.runAsync(() async {
        expect(await saver.save('a.png', Uint8List.fromList([1])), isNull);
        answer = '${home.path}${Platform.pathSeparator}mine';
        final saved = await saver.save('a.png', Uint8List.fromList([1]));
        expect(saved!.chosen, isTrue);
        expect(saved.path, endsWith('mine.png'));
        expect(File(saved.path).existsSync(), isTrue);
      });
      expect(asked.first, containsPair('name', 'a.png'));
      window.dispose();
    });
  });
}
