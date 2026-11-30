// The sleep timer: the fade rule on its own, and what the player does with it.
import 'package:encore/player/player_controller.dart';
import 'package:encore/player/sleep_fade.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

const _keep = SleepFadePlan(action: SleepFadeAction.keepPlaying, fadeFromMs: 0, fadeMs: 0);
const _now = SleepFadePlan(action: SleepFadeAction.fadeNow, fadeFromMs: 0, fadeMs: 10000);

void main() {
  group('the fade rule', () {
    var clock = 0;
    late SleepFade fade;
    setUp(() {
      clock = 0;
      fade = SleepFade(() => clock);
    });

    test('a timed fade goes down by the clock and ends', () {
      fade.update(_now, 0);
      expect(fade.level(0), 1);
      clock = 5000;
      fade.update(const SleepFadePlan(action: SleepFadeAction.fadeNow, fadeFromMs: 0, fadeMs: 5000), 0);
      expect(fade.level(0), closeTo(0.5, 0.01));
      expect(fade.timeIsUp(0), isFalse);
      clock = 10000;
      expect(fade.level(0), 0);
      expect(fade.timeIsUp(0), isTrue);
    });

    test('a fade to the song end follows the position, and only goes down', () {
      fade.update(const SleepFadePlan(action: SleepFadeAction.stopAtSongEnd, fadeFromMs: 190000, fadeMs: 10000), 100000);
      expect(fade.level(150000), 1);
      expect(fade.level(195000), closeTo(0.5, 0.01));
      expect(fade.level(191000), closeTo(0.5, 0.01));
      expect(fade.timeIsUp(200000), isFalse);
      expect(fade.timeIsUp(203000), isTrue);
    });

    test('a timer that moved brings the volume back', () {
      fade.update(_now, 0);
      clock = 8000;
      expect(fade.level(0), lessThan(0.3));
      fade.update(_keep, 0);
      expect(fade.fading, isFalse);
      expect(fade.level(0), 1);
    });
  });

  group('the player', () {
    late FakeCore core;
    late FakeAudio audio;

    int ms(WidgetTester tester) => tester.binding.clock.now().millisecondsSinceEpoch;

    PlayerController make(WidgetTester tester) {
      core = FakeCore();
      audio = FakeAudio();
      return PlayerController(core, audio, clockMs: () => ms(tester))..profileOpened();
    }

    Load start(PlayerController player) {
      player.playSongs(core.songsList, 0, StartedFrom.album);
      final load = audio.loads.single;
      audio.tell(AudioEventKind.started, load.ticket);
      core.log.clear();
      return load;
    }

    SleepTimer minutes(WidgetTester tester, int length) => SleepTimer(
          mode: SleepTimerMode.minutes,
          setUtcMs: ms(tester),
          endsAtUtcMs: ms(tester) + length,
          fadeMs: 10000,
        );

    testWidgets('fades out, pauses, ends the timer, and Play starts a new play there', (tester) async {
      final player = make(tester);
      final load = start(player);
      core.timer = minutes(tester, 10000);
      player.onCoreEvent(CoreEvent(kind: EventKind.sleepTimerChanged, sleepTimer: core.timer, syncDone: 0, syncTotal: 0));
      core.plan = _now;
      audio.tell(AudioEventKind.position, load.ticket, position: 5000, listened: 5000);
      await tester.pump(const Duration(seconds: 5));
      expect(audio.volume, closeTo(0.5, 0.05));
      await tester.pump(const Duration(seconds: 6));
      expect(player.state.value.playing, isFalse);
      expect(core.log, containsAllInOrder(['paused', 'sleepEnded 5000']));
      expect(audio.volume, 1);
      expect(player.sleepTimer.value, isNull);

      player.play();
      expect(audio.loads.last.startMs, 5000);
      audio.tell(AudioEventKind.started, audio.loads.last.ticket);
      expect(core.log.last, startsWith('started'));
      expect(core.log, isNot(contains('resumed')));
      player.dispose();
    });

    testWidgets('Cancel during the fade brings the volume back', (tester) async {
      final player = make(tester);
      final load = start(player);
      core.timer = minutes(tester, 10000);
      player.onCoreEvent(CoreEvent(kind: EventKind.sleepTimerChanged, sleepTimer: core.timer, syncDone: 0, syncTotal: 0));
      core.plan = _now;
      audio.tell(AudioEventKind.position, load.ticket, position: 5000, listened: 5000);
      await tester.pump(const Duration(seconds: 4));
      expect(audio.volume, lessThan(0.8));
      expect(player.cancelSleepTimer(), isNotNull);
      expect(audio.volume, 1);
      await tester.pump(const Duration(seconds: 20));
      expect(player.state.value.playing, isTrue);
      player.dispose();
    });

    testWidgets('End of song: no next song is prepared, and it pauses with it loaded', (tester) async {
      final player = make(tester);
      final load = start(player);
      player.onCoreEvent(CoreEvent(
        kind: EventKind.preload,
        preload: core.state.upNext.first,
        syncDone: 0,
        syncTotal: 0,
      ));
      expect(audio.nexts, hasLength(1));
      expect(player.setSleepTimer(const SleepTimerSpec(mode: SleepTimerMode.endOfSong, minutes: 0)), isNotNull);
      expect(audio.log, contains('clearNext'));

      final second = core.state.upNext.first;
      audio.tell(AudioEventKind.ended, load.ticket, position: 200000, listened: 200000);
      expect(core.log, containsAllInOrder(['ended finished 200000', 'sleepEnded 0']));
      expect(player.state.value.playing, isFalse);
      expect(player.state.value.current!.uid, second.uid);
      expect(audio.loads.last.play, isFalse);
      expect(core.log.where((l) => l.startsWith('started')), isEmpty);
      player.dispose();
    });

    testWidgets('an end that comes while paused closes the play', (tester) async {
      final player = make(tester);
      start(player);
      core.timer = minutes(tester, 60000);
      player.onCoreEvent(CoreEvent(kind: EventKind.sleepTimerChanged, sleepTimer: core.timer, syncDone: 0, syncTotal: 0));
      player.pause();
      await tester.pump(const Duration(seconds: 62));
      expect(core.log, contains('sleepEnded 0'));
      player.dispose();
    });
  });
}
