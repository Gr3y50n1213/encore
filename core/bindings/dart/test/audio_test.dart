// Dart drives the desktop audio engine (core/encore-audio) through the generated
// bindings, on generated tones and with no sound device (the silent output).
// Run like hello_test.dart, with ENCORE_DART_LIB set.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:test/test.dart';

/// A 16-bit mono WAV file holding a 440 Hz tone.
Uint8List tone(int milliseconds, {int rate = 44100}) {
  final frames = rate * milliseconds ~/ 1000;
  final bytes = ByteData(44 + frames * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  bytes.setUint32(4, 36 + frames * 2, Endian.little);
  text(8, 'WAVEfmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, rate, Endian.little);
  bytes.setUint32(28, rate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  text(36, 'data');
  bytes.setUint32(40, frames * 2, Endian.little);
  for (var i = 0; i < frames; i++) {
    final v = (sin(2 * pi * 440 * i / rate) * 8000).round();
    bytes.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes.buffer.asUint8List();
}

StreamInfo downloaded(int id, File file) => StreamInfo(
      songId: id,
      url: file.uri.toString(),
      urlWithApiKey: file.uri.toString(),
      headers: const [],
      mayTranscode: false,
      local: true,
      cacheKey: 'test-$id',
    );

void main() {
  late Directory dir;
  setUpAll(() async {
    final path = Platform.environment['ENCORE_DART_LIB'];
    if (path == null || path.isEmpty) {
      throw StateError('Set ENCORE_DART_LIB to the built encore_dart library.');
    }
    // One test file runs per isolate, so the library is loaded here too.
    await RustLib.init(externalLibrary: ExternalLibrary.open(path));
    dir = Directory.systemTemp.createTempSync('encore-dart-audio');
  });
  tearDownAll(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold a file: the temporary folder keeps it.
    }
  });

  test('the engine says what it plays as it is', () {
    expect(audioDirectPlayContainers(), containsAll(['flac', 'mp3', 'm4a']));
    expect(audioDirectPlayContainers(), isNot(contains('opus')));
  });

  test('two songs play one after the other and report', () async {
    final first = File('${dir.path}/one.wav')..writeAsBytesSync(tone(600));
    final second = File('${dir.path}/two.wav')..writeAsBytesSync(tone(400));
    final player = AudioPlayer.create(output: AudioOutput.silent);
    final seen = <AudioEvent>[];
    final done = Completer<void>();
    var last = -1;
    final sub = player.events().listen((e) {
      seen.add(e);
      if (e.kind == AudioEventKind.ended && e.ticket == last) done.complete();
    });
    final a = player.load(
        id: 11, stream: downloaded(1, first), startMs: 0, play: true);
    last = player.setNext(id: 12, stream: downloaded(2, second), crossfadeMs: 0);
    await done.future.timeout(const Duration(seconds: 20));

    final order = [
      for (final e in seen)
        if (e.kind == AudioEventKind.started || e.kind == AudioEventKind.ended)
          '${e.kind.name} ${e.id}',
    ];
    expect(order, ['started 11', 'ended 11', 'started 12', 'ended 12']);
    final end = seen.firstWhere(
        (e) => e.kind == AudioEventKind.ended && e.ticket == a);
    expect(end.listenedMs, closeTo(600, 2));
    expect(player.status(), isNull);
    player.stopEvents();
    await sub.cancel();
    player.dispose();
  });

  test('a song that cannot be read says why, without its path', () async {
    final player = AudioPlayer.create(output: AudioOutput.silent);
    final failed = player
        .events()
        .firstWhere((e) => e.kind == AudioEventKind.failed);
    final gone = File('${dir.path}/gone.flac');
    final ticket = player.load(
        id: 5, stream: downloaded(5, gone), startMs: 0, play: true);
    final event = await failed.timeout(const Duration(seconds: 20));
    expect(event.ticket, ticket);
    expect(event.failure, AudioFailKind.file);
    expect(event.message, isNot(contains('gone')));
    player.stopEvents();
    player.dispose();
  });
}
