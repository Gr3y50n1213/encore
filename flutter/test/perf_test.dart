// What playing costs: the widgets built again for each position report, and the frames
// asked for in a second. The numbers are printed, so a change can be compared, and the
// limits keep them from creeping back.

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/ui/material.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';

/// Widgets built again over `reports` position reports, half a second apart.
Future<int> _builds(WidgetTester tester, Harness app, int ticket, {int reports = 10, int from = 20000}) async {
  var built = 0;
  debugOnRebuildDirtyWidget = (_, _) => built++;
  for (var i = 1; i <= reports; i++) {
    app.audio.tell(AudioEventKind.position, ticket, position: from + i * 500, listened: from + i * 500);
    await tester.pump();
  }
  debugOnRebuildDirtyWidget = null;
  return built;
}

/// Frames drawn over one second of a 60 Hz screen.
Future<int> _frames(WidgetTester tester) async {
  var frames = 0;
  var counting = true;
  // A frame callback can't be taken off again, so this one stops counting.
  tester.binding.addPersistentFrameCallback((_) {
    if (counting) frames++;
  });
  for (var i = 0; i < 60; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
  counting = false;
  return frames;
}

void _say(String line) {
  // ignore: avoid_print
  print('PERF $line');
}

void main() {
  for (final (name, route) in const [
    ('library', '/library'),
    ('now playing', '/now-playing'),
    ('full-screen lyrics', '/lyrics'),
  ]) {
    testWidgets('$name: what a playing song costs', (tester) async {
      final app = Harness(signedIn: true);
      await app.pump(tester, size: const Size(1400, 900));
      app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.album);
      await Harness.settle(tester);
      final ticket = app.audio.loads.single.ticket;
      app.audio.tell(AudioEventKind.started, ticket);
      if (route == '/library') {
        app.container.read(routerProvider).go(route);
      } else {
        app.container.read(routerProvider).push(route).ignore();
      }
      await Harness.settle(tester);
      final built = await _builds(tester, app, ticket);
      final playing = await _frames(tester);
      app.container.read(playerProvider).pause();
      await Harness.settle(tester);
      final paused = await _frames(tester);
      _say('$name: $built widgets built over 10 position reports; frames in 1 s: $playing playing, $paused paused');
      // Before the polish: 2,150 to 6,240 widgets, and a frame at every vsync.
      expect(built, lessThan(600));
      expect(playing, inInclusiveRange(1, 40));
      // Paused, only what is on its way out (a fade) draws.
      expect(paused, lessThanOrEqualTo(route == '/lyrics' ? 40 : 2));
    });
  }
}
