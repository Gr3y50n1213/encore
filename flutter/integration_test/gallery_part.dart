// Pictures of the progress line and the player bar on the real engine and fonts, over
// the made-up core of test/support: every place in a song, names too long for their
// space, and the window widths. The bars are gathered on sheets.
part of 'app_test.dart';

const _long = 'The Unreasonably Long Title of a Song That Cannot Possibly Fit in Any Player Bar (Live, Remastered)';
const _japanese = 'とてもとても長い曲のタイトルはプレーヤーバーにどうしても収まりきらないのです（ライブ版）';
const _arabic = 'أغنية طويلة جدا لا يمكن أن تتسع في شريط التشغيل مهما كان عرض النافذة كبيرا أو صغيرا';

/// Pieces of the window, one under another with their names, written as one picture.
class _Sheet {
  final List<(String, ui.Image)> _pieces = [];

  Future<void> add(String label, Finder finder, WidgetTester tester) async {
    const ratio = 1.5;
    final rect = tester.getRect(finder);
    final boundary = _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final whole = await boundary.toImage(pixelRatio: ratio);
    final recorder = ui.PictureRecorder();
    final size = rect.size * ratio;
    Canvas(recorder).drawImageRect(
      whole,
      Rect.fromLTWH(rect.left * ratio, rect.top * ratio, size.width, size.height),
      Offset.zero & size,
      Paint(),
    );
    final picture = recorder.endRecording();
    _pieces.add((label, await picture.toImage(size.width.ceil(), size.height.ceil())));
    picture.dispose();
    whole.dispose();
  }

  Future<void> write(String name) async {
    if (_shots.isEmpty || _pieces.isEmpty) return;
    const words = 24.0;
    final width = _pieces.map((p) => p.$2.width).reduce((a, b) => a > b ? a : b).toDouble();
    final height = _pieces.fold(0.0, (sum, p) => sum + p.$2.height + words);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(const Color(0xFF808080), BlendMode.src);
    var y = 0.0;
    for (final (label, image) in _pieces) {
      TextPainter(
        text: TextSpan(text: label, style: const TextStyle(fontFamily: 'Inter', fontSize: 14, color: Color(0xFFFFFFFF))),
        textDirection: TextDirection.ltr,
      )
        ..layout()
        ..paint(canvas, Offset(6, y + 3));
      y += words;
      canvas.drawImage(image, Offset(0, y), Paint());
      y += image.height;
    }
    final picture = recorder.endRecording();
    final sheet = await picture.toImage(width.ceil(), height.ceil());
    final data = await sheet.toByteData(format: ui.ImageByteFormat.png);
    Directory(_shots).createSync(recursive: true);
    File('$_shots/${Platform.operatingSystem}-$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    sheet.dispose();
    picture.dispose();
    for (final p in _pieces) {
      p.$2.dispose();
    }
    _pieces.clear();
  }
}

Future<void> _gallery(WidgetTester tester) async {
  final app = fakes.Harness(signedIn: true);
  app.core.songsList[1] = fakes.song(2, title: _long);
  app.core.songsList[2] = fakes.song(3, title: _japanese);
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(app.container.dispose);
  await tester.pumpWidget(_app(app.container));
  await _frames(tester, 1200);
  final player = app.container.read(playerProvider);
  final router = app.container.read(routerProvider);

  Future<void> play(int start) async {
    player.playSongs(app.core.songsList, start, StartedFrom.album);
    await _frames(tester, 200);
    app.audio.tell(AudioEventKind.started, app.audio.loads.last.ticket);
    await _frames(tester, 400);
  }

  Future<void> at(double fraction) async {
    final ms = (200000 * fraction).round();
    app.audio.tell(AudioEventKind.position, app.audio.loads.last.ticket, position: ms, listened: ms);
    await _frames(tester, 150);
  }

  final bar = find.byKey(const Key('mini-player'));
  final bars = _Sheet();
  for (final width in const [1280.0, 700.0, 420.0]) {
    tester.view.physicalSize = Size(width, 800);
    await _frames(tester, 600);
    await play(0);
    for (final (label, fraction) in const [('0 %', 0.0), ('1 %', 0.01), ('5 %', 0.05), ('50 %', 0.5), ('99 %', 0.99), ('100 %', 1.0)]) {
      await at(fraction);
      await bars.add('${width.round()} px, playing, $label', bar, tester);
    }
    await at(0.5);
    player.pause();
    await _frames(tester, 600);
    await bars.add('${width.round()} px, paused, 50 %', bar, tester);
    await bars.write('50-bar-${width.round()}');
  }

  for (final width in const [1280.0, 1000.0, 700.0, 420.0]) {
    tester.view.physicalSize = Size(width, 800);
    await _frames(tester, 600);
    for (final (start, what) in const [(1, 'long name'), (2, 'Japanese name')]) {
      await play(start);
      await at(0.05);
      await bars.add('${width.round()} px, $what, holding at its start', bar, tester);
      await _frames(tester, 3500);
      await bars.add('${width.round()} px, $what, gliding', bar, tester);
    }
  }
  app.core.songsList[0] = fakes.song(1, title: _arabic);
  tester.view.physicalSize = const Size(1000, 800);
  await _frames(tester, 600);
  await play(0);
  await bars.add('1000 px, Arabic name, holding at its start', bar, tester);
  await _frames(tester, 3500);
  await bars.add('1000 px, Arabic name, gliding', bar, tester);
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  await play(1);
  await at(0.5);
  await bars.add('1000 px, animations off, long name', bar, tester);
  tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
  await bars.write('51-bar-names');

  // A drag along the line shows the time.
  tester.view.physicalSize = const Size(1280, 800);
  await _frames(tester, 600);
  await play(1);
  await at(0.3);
  final line = find.descendant(of: bar, matching: find.byType(WavyProgress));
  final rect = tester.getRect(line);
  final drag = await tester.startGesture(rect.center, kind: PointerDeviceKind.mouse);
  await drag.moveBy(const Offset(20, 0));
  await drag.moveTo(Offset(rect.left + rect.width * 0.65, rect.center.dy));
  await _frames(tester, 400);
  await _shot(tester, '52-seeking');
  await drag.up();
  await _frames(tester, 400);

  for (final (width, height, name) in const [
    (1280.0, 800.0, '53-now-playing-long'),
    (800.0, 700.0, '54-now-playing-medium'),
    (420.0, 700.0, '55-now-playing-narrow'),
  ]) {
    tester.view.physicalSize = Size(width, height);
    await _frames(tester, 600);
    router.push('/now-playing').ignore();
    await _frames(tester, 800);
    await at(0.05);
    await _shot(tester, name);
    router.pop();
    await _frames(tester, 600);
  }
  player.pause();
  await tester.pumpWidget(const SizedBox.shrink());
}

void _galleryTest() {
  testWidgets('pictures of the progress line and long names', _gallery, timeout: const Timeout(Duration(minutes: 5)));
}
