// The title bar in the recap's colours, the transport's 200 ms guard, the shake of a
// refused press, sound analysis waiting for the mains, and Home's recap card.

import 'dart:io';

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/desktop/power.dart';
import 'package:encore/desktop/window_control.dart';
import 'package:encore/recap/saver.dart';
import 'package:encore/recap/season.dart';
import 'package:encore/ui/components.dart' show PlayButton;
import 'package:encore/ui/material.dart';
import 'package:encore/ui/press.dart';
import 'package:encore/ui/recap_pages.dart';
import 'package:encore/ui/settings/settings_pages.dart' show motionProvider;
import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fakes.dart';
import 'support/recap_demo.dart';

/// Takes what Save hands over.
class _Saver implements RecapSaver {
  int saved = 0;

  @override
  Future<SavedPicture?> save(String name, Uint8List png) async {
    saved++;
    return (path: name, chosen: true);
  }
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

Future<void> _play(WidgetTester tester, Harness app) async {
  app.container.read(playerProvider).playSongs(app.core.songsList, 0, StartedFrom.songs);
  await Harness.settle(tester);
  app.audio.tell(AudioEventKind.started, app.audio.playing!);
  await Harness.settle(tester);
}

int _count(Harness app, String line) => app.core.log.where((l) => l == line).length;

/// How far sideways the shake round [finder] has it.
double _shift(WidgetTester tester, Finder finder) {
  final moved = find.descendant(
    of: find.ancestor(of: finder, matching: find.byType(Shake)).first,
    matching: find.byType(Transform),
  );
  return tester.widget<Transform>(moved.first).transform.getTranslation().x;
}

/// The furthest [finder] gets from its place in the 240 ms after now.
Future<double> _furthest(WidgetTester tester, Finder finder) async {
  var far = 0.0;
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    final x = _shift(tester, finder).abs();
    if (x > far) far = x;
  }
  return far;
}

void main() {
  testWidgets("the title bar wears the story's colours and gets its own back", (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      WindowControl.channel,
      (call) async => call.method == 'start' ? {'frame': true} : null,
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(WindowControl.channel, null));
    final app = Harness(signedIn: true);
    RecapDemo().into(app.core);
    await app.pump(tester, size: const Size(1200, 800));
    Material bar() => tester.widget<Material>(find.byKey(const Key('title-bar')));
    final own = bar().color!;
    expect(own.computeLuminance(), greaterThan(0.5));

    await _go(tester, app, recapPath(2026));
    final screen = tester.widget<Material>(find.byKey(const Key('recap-welcome')));
    expect(bar().color, screen.color);
    expect(bar().color!.computeLuminance(), lessThan(0.1));
    // The next screen's colours follow.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await Harness.settle(tester);
    expect(bar().color, tester.widget<Material>(find.byKey(const Key('recap-artist'))).color);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await Harness.settle(tester);
    expect(bar().color, own);
    expect(tester.takeException(), isNull);
  });

  for (final (width, height) in const [(1200.0, 800.0), (420.0, 760.0)]) {
    testWidgets('a saved picture is told above the dots and buttons ($width by $height)', (tester) async {
      final saver = _Saver();
      final app = Harness(signedIn: true, saver: saver);
      RecapDemo().into(app.core);
      await app.pump(tester, size: Size(width, height));
      await _go(tester, app, recapPath(2026));
      while (find.byKey(const Key('recap-share')).evaluate().isEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await Harness.settle(tester);
      }
      await tester.tap(find.text('Save'));
      // The picture is drawn by the engine, outside the test's own clock.
      for (var i = 0; i < 100 && saver.saved == 0; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(saver.saved, 1);
      await Harness.settle(tester);
      final said = find.descendant(of: find.byKey(const Key('toast')), matching: find.byType(Material)).first;
      final dots = tester.getRect(find.byKey(const Key('recap-dot-artist')));
      expect(tester.getRect(said).bottom, lessThanOrEqualTo(dots.top));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a button that waits can still be seen', (tester) async {
    final app = Harness();
    await app.pump(tester);
    await _go(tester, app, '/connect');
    final button = find.widgetWithText(FilledButton, 'Sign in');
    final surface = Theme.of(tester.element(button)).colorScheme.surface;
    final label = tester.widget<RichText>(find.descendant(of: button, matching: find.byType(RichText)));
    final ink = Color.alphaBlend(label.text.style!.color!, surface);
    expect((ink.computeLuminance() - surface.computeLuminance()).abs(), greaterThan(0.15));
  });

  testWidgets('a second press of Play, Previous or Next inside 200 ms is dropped', (tester) async {
    final app = Harness(signedIn: true);
    await app.pump(tester);
    await _play(tester, app);
    await _go(tester, app, '/now-playing');
    final next = find.byTooltip('Next song');
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 20));
    expect(_count(app, 'skipNext button'), 1);
    // Another button of the transport's counts at once.
    await tester.tap(find.byTooltip('Previous song'));
    await tester.tap(find.byTooltip('Previous song'));
    expect(_count(app, 'skipPrevious button'), 1);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(next);
    await tester.pump();
    expect(_count(app, 'skipNext button'), 2);

    await tester.pump(const Duration(milliseconds: 250));
    final player = app.container.read(playerProvider);
    final play = find.byType(PlayButton).hitTestable();
    final before = player.state.value.playing;
    await tester.tap(play);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(play);
    await tester.pump(const Duration(milliseconds: 50));
    expect(player.state.value.playing, !before);
    await Harness.settle(tester);
    expect(tester.takeException(), isNull);
  });

  for (final motion in ['on', 'off']) {
    testWidgets('a song the core refuses shakes and says why (motion $motion)', (tester) async {
      final app = Harness(signedIn: true);
      app.core.failures['play'] = const ApiError(kind: ErrorKind.notAllowed, message: "This song isn't downloaded");
      await app.pump(tester, size: const Size(500, 800));
      app.container.read(motionProvider.notifier).set(motion);
      await _go(tester, app, '/album/1');
      final row = find.text('Song 2');
      await tester.ensureVisible(row);
      await Harness.settle(tester);
      await tester.tap(row);
      await tester.pump();
      final far = await _furthest(tester, row);
      expect(far, motion == 'on' ? greaterThan(2) : 0);
      expect(far, lessThanOrEqualTo(4));
      await Harness.settle(tester);
      expect(_shift(tester, row), closeTo(0, 0.001));
      expect(
        find.descendant(of: find.byKey(const Key('toast')), matching: find.text("This song isn't downloaded")),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a wrong password shakes the two fields', (tester) async {
    final app = Harness();
    app.core.failures['signIn'] = const ApiError(kind: ErrorKind.wrongCredentials, message: 'Wrong name or password');
    await app.pump(tester);
    await _go(tester, app, '/connect');
    await tester.enterText(find.byKey(const Key('address')), 'music.example.test');
    await tester.pump(const Duration(seconds: 1));
    await Harness.settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Username'), 'listener');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'made-up-password');
    await Harness.settle(tester);
    await tester.ensureVisible(find.text('Sign in'));
    await Harness.settle(tester);
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    final fields = find.byKey(const Key('credentials'));
    expect(await _furthest(tester, fields), greaterThan(2));
    await Harness.settle(tester);
    expect(find.text('Wrong name or password'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sound analysis waits for the mains and for battery saver to end', (tester) async {
    var power = const PowerNow(pluggedIn: false);
    final app = Harness(signedIn: true, power: () async => power);
    app.core
      ..soundTakesLong = true
      ..analysed = 1;
    await app.pump(tester);
    await _go(tester, app, '/settings/suggestions');
    expect(find.textContaining('the computer is plugged in and battery saver is off'), findsOneWidget);
    await _tap(tester, find.text('Sound analysis'));
    expect(app.core.soundWaitsForPower, isTrue);
    expect(app.core.log, isNot(contains('analyse')));
    expect(find.text('Waiting for the charger'), findsOneWidget);

    Future<void> look() async {
      await tester.pump(SoundController.powerEvery);
      await Harness.settle(tester);
    }

    power = const PowerNow();
    await look();
    expect(_count(app, 'analyse'), 1);
    power = const PowerNow(saver: true);
    await look();
    expect(app.core.log, contains('stopSound'));
    expect(find.text('Paused: battery saver is on'), findsOneWidget);
    await look();
    expect(_count(app, 'analyse'), 1);
    power = const PowerNow();
    await look();
    expect(_count(app, 'analyse'), 2);
    // Turned off: nothing is looked at or started again.
    await _tap(tester, find.text('Sound analysis'));
    await look();
    expect(_count(app, 'analyse'), 2);
    expect(tester.takeException(), isNull);
  });

  test("Linux: the mains by the system's power supplies", () {
    final root = Directory.systemTemp.createTempSync('encore-power');
    addTearDown(() => root.deleteSync(recursive: true));
    var n = 0;
    bool plugged(List<Map<String, String>> supplies) {
      final folder = Directory('${root.path}/${n++}')..createSync();
      for (final (i, files) in supplies.indexed) {
        final supply = Directory('${folder.path}/$i')..createSync();
        for (final f in files.entries) {
          File('${supply.path}/${f.key}').writeAsStringSync('${f.value}\n');
        }
      }
      return linuxPluggedIn(folder);
    }

    Map<String, String> mains(int on) => {'type': 'Mains', 'online': '$on'};
    Map<String, String> usb(int on) => {'type': 'USB', 'online': '$on'};
    Map<String, String> battery(String status) => {'type': 'Battery', 'status': status};
    expect(linuxPluggedIn(Directory('${root.path}/none')), isTrue);
    expect(plugged([]), isTrue);
    expect(plugged([mains(1)]), isTrue);
    // A mouse's battery is not the computer's.
    expect(plugged([{...battery('Discharging'), 'scope': 'Device'}]), isTrue);
    expect(plugged([mains(1), battery('Not charging')]), isTrue);
    expect(plugged([mains(0), battery('Discharging')]), isFalse);
    expect(plugged([mains(0), battery('Unknown')]), isFalse);
    expect(plugged([mains(0), usb(1), battery('Charging')]), isTrue);
    expect(plugged([usb(1), battery('Discharging')]), isFalse);
    expect(plugged([battery('Full')]), isTrue);
    expect(plugged([battery('Discharging')]), isFalse);
  });

  test('the season runs from 1 December to 8 January', () {
    expect(seasonYear(DateTime(2026, 11, 30)), isNull);
    expect(seasonYear(DateTime(2026, 12)), 2026);
    expect(seasonYear(DateTime(2027, 1, 8)), 2026);
    expect(seasonYear(DateTime(2027, 1, 9)), isNull);
    expect(inFinalRun(DateTime(2026, 12, 31)), isFalse);
    expect(inFinalRun(DateTime(2027)), isTrue);
  });

  testWidgets("Home's recap card: New until the story is finished, and it opens it", (tester) async {
    final app = Harness(signedIn: true, today: DateTime(2026, 12, 2));
    RecapDemo().into(app.core);
    app.core.recapJson = RecapDemo().document(soFar: true);
    await app.pump(tester);
    final card = find.byKey(const Key('recap-card'));
    expect(card, findsOneWidget);
    expect(find.text('Your year in music'), findsOneWidget);
    expect(find.text('So far, to Dec 20'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Play your year'), findsOneWidget);
    await _tap(tester, card);
    expect(find.byKey(const Key('recap-welcome')), findsOneWidget);

    app.core.recapPlace = const RecapProgress(year: 2026, card: 5, finished: true, updatedUtcMs: 0);
    app.container.read(recapLookedProvider.notifier).bump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await Harness.settle(tester);
    expect(find.text('New'), findsNothing);
    expect(find.text('Play it again'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in January the card counts the plays since the story was last opened', (tester) async {
    final app = Harness(signedIn: true, today: DateTime(2027, 1, 3));
    String document(int plays) {
      final year = RecapDemo().document();
      return '{"totals":{"plays":$plays},${year.substring(1)}';
    }

    RecapDemo().into(app.core);
    app.core.recapJson = document(100);
    await app.pump(tester);
    expect(find.text('Your 2026 is ready'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('recap-card')));
    app.core.recapJson = document(112);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await Harness.settle(tester);
    app.container.read(recapLookedProvider.notifier).bump();
    await Harness.settle(tester);
    expect(find.text('12 more plays since you last looked'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no card out of season, for Guest, with Recap off or too few plays', (tester) async {
    Future<void> none(DateTime day, void Function(Harness app) before) async {
      final app = Harness(signedIn: true, today: day);
      RecapDemo().into(app.core);
      before(app);
      await app.pump(tester);
      expect(find.byKey(const Key('recap-card')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }

    await none(DateTime(2026, 6), (_) {});
    await none(DateTime(2026, 12, 2), (app) => app.core.guest = true);
    await none(DateTime(2026, 12, 2), (app) => app.core.recapOn = false);
    await none(DateTime(2026, 12, 2), (app) => app.core.recapJson = '{"kind":"none","beats":[]}');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card fits the smallest window with large words', (tester) async {
    final app = Harness(signedIn: true, today: DateTime(2026, 12, 2));
    RecapDemo().into(app.core);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await app.pump(tester, size: const Size(360, 480));
    await tester.ensureVisible(find.byKey(const Key('recap-card')));
    await Harness.settle(tester);
    expect(tester.takeException(), isNull);
  });
}
