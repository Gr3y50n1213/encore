// The wavy progress line and the player bar's names: the line at every position and
// when paused, seeking and hidden; names too long for their space; and a layout that
// never moves with them.

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/ui/components.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/scrolling_text.dart';
import 'package:encore/ui/wavy_progress.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const longName = 'The Unreasonably Long Title of a Song That Cannot Possibly Fit in Any Player Bar (Live, Remastered)';
const arabicName = 'أغنية طويلة جدا لا يمكن أن تتسع في شريط التشغيل مهما كان عرض النافذة كبيرا أو صغيرا';
const japaneseName = 'とてもとても長い曲のタイトルはプレーヤーバーにどうしても収まりきらないのです（ライブ版）';

const _bar = Key('mini-player');

/// Plays the first song, started, in a window of `size`.
Future<(Harness, int)> _playing(WidgetTester tester, {Size size = const Size(1400, 900), String? title}) async {
  final app = Harness(signedIn: true);
  if (title != null) app.core.songsList[0] = song(1, title: title);
  await app.pump(tester, size: size);
  app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
  await Harness.settle(tester);
  final ticket = app.audio.loads.last.ticket;
  app.audio.tell(AudioEventKind.started, ticket);
  await Harness.settle(tester);
  return (app, ticket);
}

Finder _line() => find.descendant(of: find.byKey(_bar), matching: find.byType(WavyProgress));

Finder _marquee(Key name) => find.descendant(of: find.byKey(name), matching: find.byType(Marquee));

void main() {
  test('the line is clean at every position', () {
    for (final width in [60.0, 240.0, 600.0]) {
      for (var i = 0; i <= 1000; i++) {
        final g = WaveGeometry.of(width: width, height: 20, fraction: i / 1000);
        expect(g.head, inInclusiveRange(Wave.reach, width - Wave.reach));
        // The clear space on both sides of the handle holds nothing of the line.
        if (g.played case (final from, final to)) {
          expect(to, greaterThanOrEqualTo(from));
          expect(to + Wave.stroke / 2, closeTo(g.head - Wave.reach, 0.001));
          expect(g.offsetAt(from, 7), 0, reason: 'the wave leaves the start from the middle');
        }
        if (g.rest case (final from, final to)) {
          expect(to, greaterThanOrEqualTo(from));
          expect(from - Wave.stroke / 2, closeTo(g.head + Wave.reach, 0.001));
        }
        expect(g.amplitude, inInclusiveRange(0, Wave.height));
      }
    }
    WaveGeometry at(double f) => WaveGeometry.of(width: 600, height: 20, fraction: f);
    expect(at(0).played, isNull);
    expect(at(0).amplitude, 0);
    expect(at(0.01).amplitude, lessThan(0.5));
    expect(at(0.05).amplitude, inExclusiveRange(0.5, Wave.height));
    expect(at(0.5).amplitude, Wave.height);
    expect(at(0.99).amplitude, lessThan(0.5));
    expect(at(1).rest, isNull);
    expect(at(1).stop, isNull);
    // The height grows steadily from flat.
    var before = 0.0;
    for (var i = 0; i <= 100; i++) {
      final a = at(i / 1000).amplitude;
      expect(a, greaterThanOrEqualTo(before));
      before = a;
    }
    expect(WaveGeometry.of(width: 600, height: 20, fraction: 0.5, waving: 0).amplitude, 0);
  });

  testWidgets('the line waves while playing, flattens when paused, and rests when hidden', (tester) async {
    final (app, ticket) = await _playing(tester);
    final state = tester.state<WavyProgressState>(_line());
    app.audio.tell(AudioEventKind.position, ticket, position: 60000, listened: 60000);
    await Harness.settle(tester);
    expect(state.animating, isTrue);
    expect(state.shown.waving, 1);
    final phase = state.shown.phase;
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.shown.phase, isNot(phase));

    // Behind another window: the wave stays, still.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(state.animating, isFalse);
    expect(state.shown.waving, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(state.animating, isTrue);

    // Minimized: no frames of its own.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(state.animating, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(state.animating, isTrue);

    app.container.read(playerProvider).pause();
    await Harness.settle(tester);
    expect(state.shown.waving, 0);
    expect(state.animating, isFalse);
    expect(state.shown.fraction, closeTo(0.3, 0.01));
  });

  testWidgets('with animations off the line is flat and draws no frames of its own', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final (app, ticket) = await _playing(tester, title: longName);
    app.audio.tell(AudioEventKind.position, ticket, position: 100000, listened: 100000);
    await Harness.settle(tester);
    final state = tester.state<WavyProgressState>(_line());
    expect(state.animating, isFalse);
    expect(state.shown.waving, 0);
    expect(state.shown.fraction, 0.5);
    // The long name is cut off, and whole in a tooltip.
    expect(_marquee(const Key('bar-title')), findsNothing);
    expect(find.byTooltip(longName), findsOneWidget);
  });

  testWidgets('a click seeks, a drag shows the time, and the arrow keys move', (tester) async {
    final (app, _) = await _playing(tester);
    final rect = tester.getRect(_line());
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(app.container.read(playerProvider).state.value.positionMs, closeTo(100000, 1000));

    final drag = await tester.startGesture(rect.center, kind: PointerDeviceKind.mouse);
    await drag.moveBy(const Offset(10, 0));
    await drag.moveTo(Offset(rect.left + rect.width * 0.75, rect.center.dy));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('seek-time')), findsOneWidget);
    final state = tester.state<WavyProgressState>(_line());
    expect(state.shown.held, isTrue);
    expect(state.shown.waving, 0);
    expect(state.shown.fraction, closeTo(0.75, 0.03));
    app.audio.log.clear();
    await drag.up();
    await tester.pump();
    expect(find.byKey(const Key('seek-time')), findsNothing);
    expect(app.audio.log.single, startsWith('seek '));
    expect(app.container.read(playerProvider).state.value.positionMs, closeTo(150000, 6000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling over the volume changes it by 5 percent', (tester) async {
    final (app, _) = await _playing(tester);
    final player = app.container.read(playerProvider);
    final at = tester.getCenter(find.byKey(const Key('volume')));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(at);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    await tester.pump();
    expect(player.state.value.volume, closeTo(0.95, 0.001));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.pump();
    expect(player.state.value.volume, 1);
  });

  testWidgets('a name too long holds, glides to its end, holds and comes back', (tester) async {
    final (app, _) = await _playing(tester, title: longName);
    final marquee = tester.state<MarqueeState>(_marquee(const Key('bar-title')));
    final space = marquee.widget.overflow;
    expect(space, greaterThan(100));
    // From the start: pause and play again.
    app.container.read(playerProvider).pause();
    await Harness.settle(tester);
    expect(marquee.offset.value, 0);
    app.container.read(playerProvider).play();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1900));
    expect(marquee.offset.value, 0);
    final glide = Duration(milliseconds: (space / ScrollingText.speed * 1000).round() + 500);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(marquee.offset.value, greaterThan(0));
    expect(marquee.offset.value, lessThan(space));
    await tester.pump(glide - const Duration(seconds: 1));
    expect(marquee.offset.value, space);
    await tester.pump(const Duration(seconds: 1));
    expect(marquee.offset.value, space);
    await tester.pump(glide + const Duration(seconds: 2));
    expect(marquee.offset.value, lessThan(space));
    // Hidden: it rests.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(marquee.offset.value, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a name that fits stays still', (tester) async {
    await _playing(tester);
    expect(_marquee(const Key('bar-title')), findsNothing);
  });

  test('the reading side follows the name', () {
    expect(ScrollingText.readsFromRight(arabicName), isTrue);
    expect(ScrollingText.readsFromRight('123 שיר'), isTrue);
    expect(ScrollingText.readsFromRight(japaneseName), isFalse);
    expect(ScrollingText.readsFromRight(longName), isFalse);
  });

  for (final width in const [420.0, 640.0, 760.0, 900.0, 1000.0, 1200.0, 1400.0, 1900.0]) {
    testWidgets('at $width px nothing moves with the name', (tester) async {
      final (app, _) = await _playing(tester, size: Size(width, 800));
      final player = app.container.read(playerProvider);
      app.core.songsList[1] = song(2, title: longName);
      app.core.songsList[2] = song(3, title: arabicName);

      List<Rect> places() => [
            tester.getRect(find.byKey(_bar)),
            tester.getRect(_line()),
            tester.getRect(find.descendant(of: find.byKey(_bar), matching: find.byType(PlayButton))),
            tester.getRect(find.descendant(of: find.byKey(_bar), matching: find.byKey(const Key('bar-names')))),
          ];
      final short = places();
      expect(tester.takeException(), isNull);
      for (final start in [1, 2]) {
        player.playSongs(app.core.songsList, start, StartedFrom.album);
        await Harness.settle(tester);
        expect(places(), short);
        expect(tester.takeException(), isNull);
      }

      // Now Playing too.
      player.playSongs(app.core.songsList, 0, StartedFrom.album);
      app.container.read(routerProvider).push('/now-playing').ignore();
      await Harness.settle(tester);
      Finder here(Finder f) => find.descendant(of: find.byKey(const Key('now-playing')), matching: f);
      List<Rect> page() => [
            tester.getRect(here(find.byType(WavyProgress))),
            tester.getRect(here(find.byType(PlayButton))),
            tester.getRect(here(find.byKey(const Key('now-title')))),
            tester.getRect(here(find.byKey(const Key('now-artist')))),
          ];
      final before = page();
      for (final start in [1, 2]) {
        player.playSongs(app.core.songsList, start, StartedFrom.album);
        await Harness.settle(tester);
        expect(page(), before);
        expect(tester.takeException(), isNull);
      }
    });
  }
}
