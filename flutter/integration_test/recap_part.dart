// Pictures of every recap screen on the real engine and fonts, over a made-up year
// with invented stand-in art: a wide window, a narrow one, the smallest, a large
// one, long names, other scripts, large text, a month, no art, and the saved share
// pictures.
part of 'app_test.dart';

/// Writes what Save hands over beside the screenshots.
class _ShotSaver implements RecapSaver {
  int saved = 0;

  @override
  Future<SavedPicture?> save(String name, Uint8List png) async {
    saved++;
    if (_shots.isNotEmpty) {
      Directory(_shots).createSync(recursive: true);
      final kind = name.split(' ').last;
      File('$_shots/${Platform.operatingSystem}-78-recap-picture-$kind').writeAsBytesSync(png);
    }
    return (path: name, chosen: true);
  }
}

/// A square of invented art: a ground and two or three large shapes.
Future<String> _art(Directory folder, String name, List<int> colours, void Function(Canvas, double, List<Paint>) draw) async {
  const side = 640.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..clipRect(const Rect.fromLTWH(0, 0, side, side));
  final paints = [for (final c in colours) Paint()..color = Color(0xFF000000 | c)];
  canvas.drawRect(const Rect.fromLTWH(0, 0, side, side), paints.first);
  draw(canvas, side, paints);
  final picture = recorder.endRecording();
  final image = await picture.toImage(side.toInt(), side.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('${folder.path}/$name.png')..writeAsBytesSync(data!.buffer.asUint8List());
  image.dispose();
  picture.dispose();
  return file.path;
}

/// Five covers and a figure for the artist.
Future<(List<String>, String)> _recapArt() async {
  final folder = Directory.systemTemp.createTempSync('encore-recap-art');
  Path hill(double s, double from, double peak, double to) => Path()
    ..moveTo(0, s * from)
    ..quadraticBezierTo(s * 0.45, s * peak, s, s * to)
    ..lineTo(s, s)
    ..lineTo(0, s)
    ..close();
  final covers = [
    await _art(folder, 'sunset', [0xff8a5c, 0xffd27a, 0xb93e63], (c, s, p) {
      c
        ..drawCircle(Offset(s * 0.68, s * 0.3), s * 0.34, p[1])
        ..drawPath(hill(s, 0.8, 0.45, 0.7), p[2]);
    }),
    await _art(folder, 'rings', [0x1f6e78, 0x4fd1a5, 0x113c48], (c, s, p) {
      c
        ..drawCircle(Offset(s * 0.36, s * 0.66), s * 0.4, p[1])
        ..drawCircle(Offset(s * 0.34, s * 0.66), s * 0.13, p[2]);
    }),
    await _art(folder, 'peak', [0x3b2f8f, 0x7e6bff, 0xffe08a], (c, s, p) {
      c
        ..drawPath(
          Path()
            ..moveTo(0, s)
            ..lineTo(s * 0.52, s * 0.16)
            ..lineTo(s, s)
            ..close(),
          p[1],
        )
        ..drawCircle(Offset(s * 0.52, s * 0.66), s * 0.11, p[2]);
    }),
    await _art(folder, 'door', [0xe9507a, 0x2c1745, 0xffb3c8], (c, s, p) {
      c
        ..drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(s * 0.22, s * 0.3, s * 0.56, s * 0.8),
            topLeft: Radius.circular(s * 0.28),
            topRight: Radius.circular(s * 0.28),
          ),
          p[1],
        )
        ..drawCircle(Offset(s * 0.5, s * 0.56), s * 0.12, p[2]);
    }),
    await _art(folder, 'wave', [0x0f4c5c, 0xe36414, 0xfb8b24], (c, s, p) {
      c
        ..drawPath(hill(s, 0.55, 0.25, 0.58), p[1])
        ..drawPath(hill(s, 0.75, 0.95, 0.5), p[2])
        ..drawCircle(Offset(s * 0.72, s * 0.25), s * 0.14, Paint()..color = const Color(0xFFFFE08A));
    }),
  ];
  final figure = await _art(folder, 'figure', [0x2f7f8f, 0xf0a868, 0x1c2a42], (c, s, p) {
    c
      ..drawCircle(Offset(s * 0.7, s * 0.28), s * 0.32, p[1])
      ..drawCircle(Offset(s * 0.5, s * 0.44), s * 0.2, p[2])
      ..drawOval(Rect.fromLTWH(s * 0.18, s * 0.66, s * 0.64, s * 0.66), p[2]);
  });
  return (covers, figure);
}

Future<void> _recapGallery(WidgetTester tester) async {
  final (covers, figure) = await _recapArt();
  final saver = _ShotSaver();
  final app = fakes.Harness(signedIn: true, saver: saver);
  addTearDown(app.container.dispose);

  void give(fakes.FakeCore core, RecapDemo demo, {int? month, bool art = true}) {
    demo.into(core, month: month);
    final songs = {for (final s in demo.songs) s.id: s.albumId!};
    core.artworkFile = !art
        ? null
        : (of, id) => switch (of) {
              ArtworkOf.artist => figure,
              ArtworkOf.album => covers[(id - 1) % covers.length],
              ArtworkOf.song => covers[((songs[id] ?? 1) - 1) % covers.length],
              ArtworkOf.playlist => null,
            };
  }

  app.core.brand = 'Encore';
  give(app.core, RecapDemo());
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  await tester.pumpWidget(_app(app.container));
  await _frames(tester, 1200);
  final router = app.container.read(routerProvider);
  app.container.read(motionProvider.notifier).set('on');

  Future<void> open({int? month}) async {
    // Another recap first, so the story starts afresh without passing the app's
    // own pages (Home is not made for the large text tried below).
    router.go(recapPath(2025, 1));
    await _frames(tester, 500);
    app.container.read(toastProvider).messenger.currentState?.clearSnackBars();
    router.go(recapPath(2026, month));
    await _frames(tester, 1500);
    // A runner's window may not be the one in use.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _frames(tester, 300);
  }

  const names = ['welcome', 'artist', 'songs', 'album', 'minutes', 'share', 'playlist'];

  /// Every screen at [size]; [only] some of them.
  Future<void> shoot(String set, Size size, {List<String> screens = names, int? month}) async {
    tester.view.physicalSize = size;
    await open(month: month);
    for (var i = 0; i < 12; i++) {
      final shown = names.where((n) => find.byKey(Key('recap-$n')).evaluate().isNotEmpty).lastOrNull;
      if (shown != null && screens.contains(shown)) {
        // The sound "starts", so the wave under the song shows.
        final loads = app.audio.loads;
        if (loads.isNotEmpty) app.audio.tell(AudioEventKind.started, loads.last.ticket);
        await _frames(tester, 1800);
        await _shot(tester, '$set-${names.indexOf(shown) + 1}-$shown', atOnce: true);
      }
      final before = tester.state<RecapStoryState>(find.byType(RecapStory)).index;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _frames(tester, 500);
      if (tester.state<RecapStoryState>(find.byType(RecapStory)).index == before) break;
    }
    expect(tester.takeException(), isNull, reason: set);
  }

  await shoot('70-recap-wide', const Size(1280, 800));
  await shoot('71-recap-narrow', const Size(420, 800));
  await shoot('72-recap-smallest', const Size(360, 432));
  await shoot('73-recap-large', const Size(1920, 1080));

  // The share pictures as they are saved.
  tester.view.physicalSize = const Size(1280, 800);
  await open();
  for (var i = 0; i < 5; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _frames(tester, 400);
  }
  await _frames(tester, 1000);
  for (final (i, kind) in SharePictureKind.values.indexed) {
    app.container.read(toastProvider).messenger.currentState?.clearSnackBars();
    await _frames(tester, 500);
    await tester.tap(find.byKey(Key('recap-dot-${kind.name}')));
    await _frames(tester, 900);
    if (i == 1) await _shot(tester, '70-recap-wide-6-share-second', atOnce: true);
    await tester.tap(find.text('Save'));
    await _until(tester, () => saver.saved == i + 1, 'the ${kind.name} picture');
    await _frames(tester, 400);
    if (i == 3) await _shot(tester, '70-recap-wide-6-share-saved', atOnce: true);
  }

  give(app.core, RecapDemo(suffix: recapLong));
  await shoot('74-recap-long', const Size(1280, 800));
  await shoot('75-recap-long-narrow', const Size(420, 760), screens: const ['artist', 'songs', 'album', 'share', 'playlist']);

  give(
    app.core,
    RecapDemo(names: const [
      ('夜に駆けるとても長い曲の名前はここに収まりきらないのです', 'とてもとても長いアーティストの名前'),
      ('أغنية طويلة جدا لا يمكن أن تتسع', 'فرقة الفوانيس'),
      ('Supercalifragilisticexpialidocious', 'Antidisestablishmentarianism'),
    ]),
  );
  await shoot('76-recap-scripts', const Size(1100, 720), screens: const ['artist', 'songs', 'share']);

  give(app.core, RecapDemo());
  tester.platformDispatcher.textScaleFactorTestValue = 1.6;
  await shoot('77-recap-text-wide', const Size(1280, 800));
  await shoot('77-recap-text-narrow', const Size(420, 760));
  await shoot('78-recap-text-smallest', const Size(360, 432));
  tester.platformDispatcher.clearTextScaleFactorTestValue();

  // Home's card in its season, and the title bar over the story (Windows).
  final card = fakes.Harness(signedIn: true, today: DateTime(2026, 12, 2));
  addTearDown(card.container.dispose);
  card.core.brand = 'Encore';
  give(card.core, RecapDemo());
  card.core.recapJson = RecapDemo().document(soFar: true);
  tester.view.physicalSize = const Size(1280, 800);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(_app(card.container));
  await _see(tester, find.byKey(const Key('recap-card')));
  await _shot(tester, '81-recap-card-home');
  card.container.read(routerProvider).go(recapPath(2026));
  await _see(tester, find.byKey(const Key('recap-welcome')));
  await _frames(tester, 1500);
  await _shot(tester, '82-recap-title-bar', atOnce: true);
  card.container.read(routerProvider).go('/home');
  await _see(tester, find.byKey(const Key('recap-card')));
  tester.view.physicalSize = const Size(420, 800);
  await _frames(tester, 600);
  await _shot(tester, '83-recap-card-narrow');
  await tester.pumpWidget(const SizedBox.shrink());
  tester.view.physicalSize = const Size(1280, 800);
  await tester.pumpWidget(_app(app.container));
  await _frames(tester, 600);

  give(app.core, RecapDemo(), month: 11);
  await shoot('79-recap-month', const Size(1000, 700), month: 11);

  give(app.core, RecapDemo(), art: false);
  await shoot('80-recap-no-art', const Size(1280, 800), screens: const ['welcome', 'artist', 'songs', 'share', 'playlist']);

  router.go('/home');
  await _frames(tester, 400);
  await tester.pumpWidget(const SizedBox.shrink());
}
