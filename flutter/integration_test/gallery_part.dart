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
  // The pictures show the app moving, whatever the computer that takes them says.
  final motion = app.container.read(motionProvider.notifier)..set('on');
  await _frames(tester, 300);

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
  motion.set('off');
  await play(1);
  await at(0.5);
  await bars.add('1000 px, animations off, long name', bar, tester);
  motion.set('on');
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
  // The table sorted, and the keyboard's ring on it.
  tester.view.physicalSize = const Size(1280, 800);
  await _frames(tester, 600);
  router.go('/album/1');
  await _frames(tester, 800);
  await tester.tap(find.byKey(const Key('sort-title')));
  for (var i = 0; i < 3; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await _frames(tester, 200);
  }
  await _shot(tester, '56-table-sorted-ring');

  // The mini player at its window's size.
  router.push('/mini').ignore();
  await _frames(tester, 600);
  tester.view.physicalSize = const Size(360, 136);
  await _frames(tester, 600);
  await _shot(tester, '57-mini-player');
  tester.view.physicalSize = const Size(1280, 800);
  router.pop();
  await _frames(tester, 600);

  // A picture of two lyric lines.
  app.core.words = _galleryWords;
  await play(0);
  router.push('/lyrics').ignore();
  await _frames(tester, 800);
  await tester.longPress(find.text('First made-up line'));
  await _frames(tester, 300);
  await tester.tap(find.text('Second made-up line'));
  await _frames(tester, 300);
  await _shot(tester, '58-lyric-picking');
  await tester.tap(find.text('Make picture'));
  await _frames(tester, 600);
  await _shot(tester, '59-lyric-picture');
  await tester.tap(find.text('Close'));
  await _frames(tester, 300);
  router.pop();
  await _frames(tester, 600);
  player.pause();

  await _dragAndGlide(tester, app, play);

  // The recap's four packs.
  tester.view.physicalSize = const Size(1280, 1100);
  final grid = [for (var i = 0; i < 168; i++) (i * 7 + i ~/ 24) % 11].join(',');
  final cards = _Sheet();
  for (final pack in const ['editorial', 'tide', 'bloom', 'glass']) {
    app.core.recapJson = '{"kind":"short","pack":{"id":"$pack","version":1},'
        '"palette":{"lead":"#eb77b3","colours":["#eb77b3","#2fa7a0","#f2c14e","#0e3b5c"]},"beats":['
        '{"id":"topSong","text":"You played it 82 times.","shapeSeed":2,"data":{"top":['
        '{"title":"Song 1","artist":"The Examples","plays":82},{"title":"Song 2","artist":"The Examples","plays":40}]},'
        '"math":{"counts":[],"rule":"Ranked by plays."}},'
        '{"id":"listeningClock","text":"Mostly late at night.","data":{"grid":[$grid],"peakWeekday":4,"peakHour":22},'
        '"math":{"counts":[],"rule":""}}]}';
    router.go('/home');
    await _frames(tester, 400);
    router.go('/recap/story?year=2025');
    await _frames(tester, 1200);
    await cards.add('$pack, a song', find.byKey(const Key('recap-topSong')), tester);
    await tester.tap(find.byTooltip('Next card'));
    await _frames(tester, 1200);
    await cards.add('$pack, the clock', find.byKey(const Key('recap-listeningClock')), tester);
  }
  await cards.write('60-recap-packs');
  router.go('/home');
  await _frames(tester, 400);
  await tester.pumpWidget(const SizedBox.shrink());
}

/// A row held over another in Up next and in a playlist, with the rows part way out
/// of its way and then clear of it; Sleep mode between two lines.
Future<void> _dragAndGlide(WidgetTester tester, fakes.Harness app, Future<void> Function(int) play) async {
  final router = app.container.read(routerProvider);
  final player = app.container.read(playerProvider);
  tester.view.physicalSize = const Size(1500, 900);
  router.go('/playlist/1');
  await _frames(tester, 600);
  await play(0);
  await _frames(tester, 600);

  Future<void> drag(Finder from, Finder to, String name) async {
    final start = tester.getCenter(from);
    final end = tester.getCenter(to);
    final gesture = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, -8));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(end);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await _shot(tester, '$name-moving', atOnce: true);
    await _frames(tester, 400);
    await _shot(tester, '$name-open', atOnce: true);
    // Not Escape: this binding keeps the app's own cancel from its pointers.
    await gesture.cancel();
    await _frames(tester, 400);
    expect(find.byKey(const Key('drag-image')), findsNothing);
  }

  Finder queued(int place) {
    final entry = player.state.value.queue!.upNext[place];
    return find.descendant(of: find.byKey(ValueKey('next-${entry.uid}')), matching: find.text(entry.song.title));
  }

  await drag(queued(1), queued(0), '61-drag-queue');
  Finder listed(int i) => find.descendant(
        of: find.byKey(ValueKey('song-$i')),
        matching: find.text(app.core.songsList[i].title),
      );
  await drag(listed(2), listed(0), '62-drag-playlist');
  // Smart shuffle on, in the bar, with Autoplay's switch in the queue's heading.
  await play(0);
  player.smartShuffleUpNext();
  await _frames(tester, 400);
  await _shot(tester, '66-smart-shuffle');
  player.setShuffle(false);

  app.core.words = _glideWords;
  await play(0);
  void at(int ms) => app.audio.tell(AudioEventKind.position, app.audio.playing!, position: ms, listened: ms);
  at(5000);
  router.push('/sleep').ignore();
  await _frames(tester, 900);
  at(5000);
  await _frames(tester, 900);
  await _shot(tester, '63-sleep-before', atOnce: true);
  at(9000);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await _shot(tester, '64-sleep-gliding', atOnce: true);
  await _frames(tester, 900);
  await _shot(tester, '65-sleep-after', atOnce: true);
  router.pop();
  await _frames(tester, 600);
  player.pause();
}

const _glideWords = SongLyrics(
  songId: 1,
  syncLevel: LyricsSync.line,
  origin: LyricsOrigin.mediaServer,
  format: LyricsFormat.lrc,
  lines: [
    LyricLine(text: 'A first made-up line', startMs: 1000, endMs: 5000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'The second one is being sung', startMs: 5000, endMs: 9000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'A third line, rather longer than the others, to be wrapped over two rows of the screen', startMs: 9000, endMs: 14000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'And a fourth comes after', startMs: 60000, endMs: 64000, words: [], side: LyricSide.main, background: [], confidence: 1),
  ],
  singers: [],
  gaps: [],
  instrumental: false,
  fetchedUtcMs: 0,
);

const _galleryWords = SongLyrics(
  songId: 1,
  syncLevel: LyricsSync.line,
  origin: LyricsOrigin.mediaServer,
  format: LyricsFormat.lrc,
  lines: [
    LyricLine(text: 'An earlier made-up line', startMs: 0, endMs: 1000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'First made-up line', startMs: 1000, endMs: 4000, words: [], side: LyricSide.main, background: [], confidence: 1),
    LyricLine(text: 'Second made-up line', startMs: 4000, endMs: 9000, words: [], side: LyricSide.main, background: [], confidence: 1),
  ],
  singers: [],
  gaps: [],
  instrumental: false,
  fetchedUtcMs: 0,
);

void _galleryTest() {
  testWidgets('pictures of the progress line and long names', _gallery, timeout: const Timeout(Duration(minutes: 5)));
}
