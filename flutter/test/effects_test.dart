// The equalizer and crossfade (ADR windows-0010): the Android app's crossfade rules, how the
// player hands both to the engine and reports a faded song, and the settings screens.
import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/player/audio_effects.dart';
import 'package:encore/player/crossfade_rules.dart';
import 'package:encore/player/player_controller.dart';
import 'package:encore/ui/material.dart';
import 'package:encore/ui/settings/audio_pages.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const _on = CrossfadeChoice(on: true);

CrossfadeSong _song({int? album = 1, int? disc = 1, int? track = 1, int ms = 200000}) =>
    CrossfadeSong(albumId: album, disc: disc, track: track, durationMs: ms);

CrossfadeFacts _facts({
  CrossfadeSong current = const CrossfadeSong(albumId: 1, disc: 1, track: 3, durationMs: 200000),
  CrossfadeSong? next = const CrossfadeSong(albumId: 2, disc: 1, track: 1, durationMs: 200000),
  CrossfadeChoice choice = _on,
  int position = 180000,
}) =>
    CrossfadeFacts(choice: choice, current: current, next: next, durationMs: current.durationMs, positionMs: position);

int _fade(CrossfadeSong a, CrossfadeSong? b) => CrossfadeRules.fadeMs(_facts(current: a, next: b));

void main() {
  group('the rules, as on Android', () {
    test('off by default and when turned off', () {
      expect(const CrossfadeChoice().on, isFalse);
      expect(const CrossfadeChoice().seconds, 6);
      expect(CrossfadeRules.fadeMs(_facts(choice: const CrossfadeChoice())), 0);
    });

    test('between songs of different albums it is the chosen length', () {
      expect(CrossfadeRules.fadeMs(_facts()), 6000);
      expect(CrossfadeRules.fadeMs(_facts(choice: const CrossfadeChoice(on: true, seconds: 12))), 12000);
      expect(CrossfadeRules.fadeMs(_facts(choice: const CrossfadeChoice(on: true, seconds: 1))), 1000);
      // Out of range, held to it.
      expect(CrossfadeRules.fadeMs(_facts(choice: const CrossfadeChoice(on: true, seconds: 40))), 12000);
    });

    test('the next track of the same album stays gapless', () {
      expect(_fade(_song(album: 7, track: 4), _song(album: 7, track: 5)), 0);
      // The first track of the next disc follows the last of this one.
      expect(_fade(_song(album: 7, disc: 1, track: 12), _song(album: 7, disc: 2, track: 1)), 0);
      // Numbers unknown: the same album counts as in order.
      expect(_fade(_song(album: 7, track: null), _song(album: 7, track: null)), 0);
    });

    test('the same album out of order crossfades', () {
      expect(_fade(_song(album: 7, track: 2), _song(album: 7, track: 9)), 6000);
      expect(_fade(_song(album: 7, track: 5), _song(album: 7, track: 4)), 6000);
      // No album on either: nothing ties them.
      expect(_fade(_song(album: null), _song(album: null)), 6000);
    });

    test('Repeat One, the end of the queue and another device mean no crossfade', () {
      expect(CrossfadeRules.fadeMs(_facts().copyWith(repeatOne: true)), 0);
      expect(CrossfadeRules.fadeMs(_facts(next: null)), 0);
      expect(CrossfadeRules.fadeMs(_facts().copyWith(onThisDevice: false)), 0);
    });

    test('the sleep timer comes first', () {
      expect(CrossfadeRules.fadeMs(_facts().copyWith(sleepStopsHere: true)), 0);
      // Ends 20 s from now, the song in 20 s: it would end inside the next song's fade.
      expect(CrossfadeRules.fadeMs(_facts().copyWith(sleepEndsInMs: 20000)), 0);
      expect(CrossfadeRules.fadeMs(_facts().copyWith(sleepEndsInMs: 3600000)), 6000);
    });

    test('short songs get a shorter fade or none', () {
      expect(CrossfadeRules.fadeMs(_facts(next: _song(album: 2, ms: 6000))), 3000);
      expect(CrossfadeRules.fadeMs(_facts(current: _song(album: 1, ms: 12000), position: 0)), 4000);
      expect(CrossfadeRules.fadeMs(_facts(current: _song(album: 1, ms: 8500), position: 0)), 0);
      expect(CrossfadeRules.fadeMs(_facts(next: _song(album: 2, ms: 1500))), 0);
    });

    test('when it does not fade it says why, and nothing when it does', () {
      final cases = [
        _facts(),
        _facts().copyWith(repeatOne: true),
        _facts(next: null),
        _facts().copyWith(onThisDevice: false),
        _facts(current: _song(album: 7, track: 4), next: _song(album: 7, track: 5)),
        _facts().copyWith(sleepStopsHere: true),
        _facts().copyWith(sleepEndsInMs: 20000),
        _facts(next: _song(album: 2, ms: 1500)),
        _facts(current: _song(album: 1, ms: 8500), position: 0),
        _facts(choice: const CrossfadeChoice()),
      ];
      for (final f in cases) {
        final why = CrossfadeRules.whyNot(f);
        if (!f.choice.on) {
          expect(why, isNull);
        } else if (CrossfadeRules.fadeMs(f) > 0) {
          expect(why, isNull);
        } else {
          expect(why, startsWith('No crossfade:'));
        }
      }
      expect(
        CrossfadeRules.whyNot(_facts(current: _song(album: 7, track: 4), next: _song(album: 7, track: 5))),
        contains('same album'),
      );
    });

    test('presets are Android’s, Custom keeps the listener’s bands, and values stay in range', () {
      final custom = [for (var i = 0; i < 10; i++) i.toDouble()];
      expect(EqChoice(on: true, preset: EqPreset.rock, custom: custom).gainsDb, EqPreset.rock.gainsDb);
      expect(EqChoice(on: true, preset: EqPreset.custom, custom: custom).gainsDb, custom);
      expect(EqPreset.byId('nothing-like-it'), EqPreset.flat);
      expect(EqPreset.byId('hip-hop'), EqPreset.hipHop);
      expect(const EqChoice().on, isFalse);
      expect(EqPreset.values.every((p) => p.gainsDb == null || p.gainsDb!.length == 10), isTrue);
      final wild = const EqChoice(custom: [40, -40, 0, 0, 0, 0, 0, 0, 0, 0], preampDb: double.nan).clean();
      expect(wild.custom.take(2), [12, -12]);
      expect(wild.preampDb, 0);
      expect(const EqChoice(custom: [1, 2]).clean().custom, EqBands.flat);
    });

    test('the drawn curve brings a boost down to 0 dB, as the engine does', () {
      final boost = EqCurve(const [0, 0, 0, 0, 0, 6, 0, 0, 0, 0], 0);
      expect(boost.responseDb(1000), closeTo(0, 0.1));
      expect(boost.responseDb(62.5), closeTo(-6, 0.3));
      final cut = EqCurve(const [0, 0, 0, 0, 0, -6, 0, 0, 0, 0], -2);
      expect(cut.responseDb(1000), closeTo(-8, 0.1));
      expect(cut.responseDb(62.5), closeTo(-2, 0.3));
    });
  });

  group('the player', () {
    late FakeCore core;
    late FakeAudio audio;
    late PlayerController player;
    var clock = 0;

    PlayerController make({CrossfadeChoice crossfade = const CrossfadeChoice(), EqChoice equalizer = const EqChoice()}) {
      final made = PlayerController(
        core,
        audio,
        utcOffsetMinutes: () => 60,
        clockMs: () => clock,
        crossfade: crossfade,
        equalizer: equalizer,
      );
      made.profileOpened();
      return made;
    }

    setUp(() {
      core = FakeCore();
      audio = FakeAudio();
      clock = 1000000;
    });

    tearDown(() => player.dispose());

    Load start() {
      player.playSongs(core.songsList, 0, StartedFrom.album);
      final load = audio.loads.single;
      audio.tell(AudioEventKind.started, load.ticket);
      return load;
    }

    void preload() => player.onCoreEvent(CoreEvent(
          kind: EventKind.preload,
          preload: core.state.upNext.firstOrNull ?? core.state.current,
          syncDone: 0,
          syncTotal: 0,
        ));

    test('off, the next song is set to follow with no gap', () {
      core.songsList[1] = song(2, album: 2);
      player = make();
      start();
      preload();
      expect(audio.nexts.single.crossfadeMs, 0);
    });

    test('on, a song of another album fades in for the chosen length', () {
      core.songsList[1] = song(2, album: 2);
      player = make(crossfade: _on);
      start();
      preload();
      expect(audio.nexts.single.crossfadeMs, 6000);
    });

    test('the album’s next track stays gapless, and Settings says why', () {
      player = make(crossfade: _on);
      final first = start();
      preload();
      final next = audio.nexts.single;
      expect(next.crossfadeMs, 0);
      audio.playing = next.ticket;
      audio.tell(AudioEventKind.ended, first.ticket, position: 200000, listened: 200000);
      expect(player.crossfadeNote.value, 'No crossfade: the next song follows on the same album, so it stays gapless.');
    });

    test('a faded song is logged once, as finished, with its end heard under the next counted', () {
      core.songsList[1] = song(2, album: 2);
      player = make(crossfade: _on);
      final first = start();
      preload();
      final next = audio.nexts.single;
      final second = core.state.upNext.first;
      audio.playing = next.ticket;
      // The engine ends it as the next one starts to fade in, its last 6 s counted.
      audio.tell(AudioEventKind.ended, first.ticket, position: 200000, listened: 200000, crossfade: 6000);
      audio.tell(AudioEventKind.started, next.ticket);
      expect(core.log.where((l) => l.startsWith('ended')), ['ended finished 200000']);
      expect(core.log, contains('started ${second.uid}'));
      expect(audio.loads, hasLength(1), reason: 'not loaded again: it is already playing');
      expect(player.state.value.current!.uid, second.uid);
      expect(player.crossfadeNote.value, 'Faded over 6 s into the next song.');

      // A seek while the fade is heard ends it.
      clock += 2000;
      player.seek(30000);
      expect(player.crossfadeNote.value, 'The crossfade stopped early: a seek.');
    });

    test('a fade the engine could not make is said', () {
      core.songsList[1] = song(2, album: 2);
      player = make(crossfade: _on);
      final first = start();
      preload();
      audio.playing = audio.nexts.single.ticket;
      audio.tell(AudioEventKind.ended, first.ticket, position: 200000, listened: 200000);
      expect(player.crossfadeNote.value, "No crossfade this time: the next song wasn't ready in time.");
    });

    test('the last song says so', () {
      player = make(crossfade: _on);
      player.playSongs([core.songsList.first], 0, StartedFrom.album);
      final first = audio.loads.single;
      audio.tell(AudioEventKind.started, first.ticket);
      audio.tell(AudioEventKind.ended, first.ticket, position: 200000, listened: 200000);
      expect(player.crossfadeNote.value, 'No crossfade: it was the last song in the queue.');
    });

    test('turning crossfade on sets the next song again with its fade; Repeat One takes it off', () {
      core.songsList[1] = song(2, album: 2);
      player = make();
      start();
      preload();
      expect(audio.nexts.single.crossfadeMs, 0);
      player.setCrossfade(const CrossfadeChoice(on: true, seconds: 4));
      expect(audio.nexts, hasLength(2));
      expect(audio.nexts.last.crossfadeMs, 4000);
      expect(audio.nexts.last.id, core.state.upNext.first.uid);
      player.setRepeat(RepeatMode.one);
      expect(audio.nexts.last.crossfadeMs, 0);
      expect(audio.nexts.last.id, core.state.current!.uid);
    });

    test('the equalizer goes to the engine at the start and with every change', () {
      player = make(equalizer: const EqChoice(on: true, preset: EqPreset.rock, preampDb: -2));
      expect(audio.equalizer!.$1, isTrue);
      expect(audio.equalizer!.$2, EqPreset.rock.gainsDb);
      expect(audio.equalizer!.$3, -2);
      player.setEqualizer(player.equalizer.value.copyWith(on: false));
      expect(audio.equalizer!.$1, isFalse);
      player.setEqualizer(
        const EqChoice(on: true, preset: EqPreset.custom, custom: [40, 0, 0, 0, 0, 0, 0, 0, 0, -40], preampDb: 30),
      );
      expect(audio.equalizer!.$2.first, 12);
      expect(audio.equalizer!.$2.last, -12);
      expect(audio.equalizer!.$3, 12);
    });
  });

  group('the screens', () {
    Future<void> go(WidgetTester tester, Harness app, String path) async {
      app.container.read(routerProvider).go(path);
      await Harness.settle(tester);
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await Harness.settle(tester);
      await tester.tap(finder);
      await Harness.settle(tester);
    }

    testWidgets('the equalizer page: presets, bands, the preamp and reset, kept on this computer', (tester) async {
      final app = Harness(signedIn: true);
      await app.pump(tester);
      await go(tester, app, '/settings/equalizer');
      final player = app.container.read(playerProvider);
      final kept = app.container.read(preferencesProvider);
      expect(find.text('For sound played on this computer'), findsOneWidget);
      expect(player.equalizer.value.on, isFalse);

      await tap(tester, find.byKey(const Key('eq-preset-rock')));
      expect(player.equalizer.value.on, isTrue);
      expect(player.equalizer.value.preset, EqPreset.rock);
      expect(app.audio.equalizer!.$2, EqPreset.rock.gainsDb);
      expect((kept.eqOn, kept.eqPreset), (true, 'rock'));

      // A band moved (to the middle, 0 dB): Custom, from the preset's other bands.
      await tap(tester, find.descendant(of: find.byKey(const Key('eq-band-0')), matching: find.byType(Slider)));
      expect(player.equalizer.value.preset, EqPreset.custom);
      expect(player.equalizer.value.custom.first, 0);
      expect(player.equalizer.value.custom.skip(1), EqPreset.rock.gainsDb!.skip(1));
      expect(kept.eqCustom, player.equalizer.value.custom);

      await tap(tester, find.text('Reset to flat'));
      expect(player.equalizer.value.gainsDb, EqBands.flat);
      expect(player.equalizer.value.preampDb, 0);

      await tap(tester, find.byKey(const Key('eq-switch')));
      expect(player.equalizer.value.on, isFalse);
      expect(app.audio.equalizer!.$1, isFalse);
      expect(kept.eqOn, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each slider tells a screen reader its name and value', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = Harness(signedIn: true);
      await app.pump(tester);
      await go(tester, app, '/settings/equalizer');
      final band = find.bySemanticsLabel('1 kilohertz');
      expect(band, findsWidgets);
      // The merged node is what a screen reader gets: name and value in one.
      final heard = tester.getSemantics(band.first).getSemanticsData();
      expect(heard.label, '1 kilohertz');
      expect(heard.value, '0 decibels');
      semantics.dispose();
    });

    testWidgets('the Equalizer row says Off or the preset, and opens its page', (tester) async {
      final app = Harness(signedIn: true);
      await app.pump(tester);
      await go(tester, app, '/settings/playback');
      final row = find.byKey(const Key('equalizer-row'));
      expect(find.descendant(of: row, matching: find.text('Off')), findsOneWidget);
      app.container.read(playerProvider).setEqualizer(const EqChoice(on: true, preset: EqPreset.jazz));
      await Harness.settle(tester);
      expect(find.descendant(of: row, matching: find.text('Jazz')), findsOneWidget);
      await tap(tester, row);
      expect(find.text('Presets'), findsOneWidget);
    });

    testWidgets('the crossfade length is set once, when the slider is let go', (tester) async {
      final app = Harness(signedIn: true);
      await app.pump(tester);
      await go(tester, app, '/settings/playback');
      await tap(tester, find.byKey(const Key('crossfade-switch')));
      final player = app.container.read(playerProvider);
      var changes = 0;
      player.crossfade.addListener(() => changes++);
      final slider = find.descendant(of: find.byKey(const Key('crossfade-length')), matching: find.byType(Slider));
      await tester.ensureVisible(slider);
      await Harness.settle(tester);
      final finger = await tester.startGesture(tester.getCenter(slider));
      for (var i = 0; i < 4; i++) {
        await finger.moveBy(const Offset(40, 0));
        await tester.pump();
      }
      expect(changes, 0, reason: 'nothing is set while the slider is held');
      await finger.up();
      await Harness.settle(tester);
      expect(changes, 1);
      expect(player.crossfade.value.seconds, greaterThan(6));
    });

    testWidgets('crossfade: the switch, its length, the last crossfade and when it never happens', (tester) async {
      final app = Harness(signedIn: true);
      app.core.songsList[1] = song(2, album: 2);
      await app.pump(tester);
      await go(tester, app, '/settings/playback');
      expect(find.text('Off: songs follow each other with no gap'), findsOneWidget);
      expect(find.text(crossfadeExplained), findsOneWidget);
      expect(find.byKey(const Key('crossfade-length')), findsNothing);

      await tap(tester, find.byKey(const Key('crossfade-switch')));
      final player = app.container.read(playerProvider);
      expect(player.crossfade.value, _on);
      expect(app.container.read(preferencesProvider).crossfadeOn, isTrue);
      expect(find.text('Songs overlap as one ends and the next begins'), findsOneWidget);
      expect(find.byKey(const Key('crossfade-length')), findsOneWidget);
      expect(find.text('6 s'), findsOneWidget);

      // A song fades into the next: the page says what happened.
      player.playSongs(app.core.songsList, 0, StartedFrom.songs);
      await Harness.settle(tester);
      final first = app.audio.loads.last;
      app.audio.tell(AudioEventKind.started, first.ticket);
      player.onCoreEvent(CoreEvent(
        kind: EventKind.preload,
        preload: app.core.state.upNext.first,
        syncDone: 0,
        syncTotal: 0,
      ));
      final next = app.audio.nexts.last;
      expect(next.crossfadeMs, 6000);
      app.audio.playing = next.ticket;
      app.audio.tell(AudioEventKind.ended, first.ticket, position: 200000, listened: 200000, crossfade: 6000);
      await Harness.settle(tester);
      expect(find.text('Last crossfade'), findsOneWidget);
      expect(find.text('Faded over 6 s into the next song.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('both fit the smallest window with large text', (tester) async {
      final app = Harness(signedIn: true);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await app.pump(tester, size: const Size(360, 480));
      await go(tester, app, '/settings/equalizer');
      await tester.ensureVisible(find.text('Reset to flat'));
      await Harness.settle(tester);
      expect(tester.takeException(), isNull);
      app.container.read(playerProvider).setCrossfade(_on);
      await go(tester, app, '/settings/playback');
      await tester.ensureVisible(find.byKey(const Key('crossfade-length')));
      await Harness.settle(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
