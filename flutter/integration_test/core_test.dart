// The built app on a real system: the library from the bundle (or ENCORE_DART_LIB) loads,
// the first screen shows the core's words, and the audio engine plays through it with no
// sound device. CI runs it on Windows and Linux.
import 'dart:io';
import 'dart:typed_data';

import 'package:encore/app.dart';
import 'package:encore/core/app_controller.dart';
import 'package:encore/ui/material.dart';
import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Half a second of silence as a 16-bit mono WAV file.
Uint8List _silence() {
  const frames = 22050;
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
  bytes.setUint32(24, 44100, Endian.little);
  bytes.setUint32(28, 88200, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  text(36, 'data');
  bytes.setUint32(40, frames * 2, Endian.little);
  return bytes.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the app starts the core and plays through the engine', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const EncoreApp()),
    );
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (container.read(appProvider).phase != StartPhase.starting) break;
    }
    final app = container.read(appProvider);
    expect(app.phase, StartPhase.ready, reason: app.problem);
    await tester.pump();
    expect(find.text(hello(name: '')), findsOneWidget);
    expect(find.text(appName()), findsOneWidget);

    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('encore-app-test');
      final file = File('${dir.path}${Platform.pathSeparator}silence.wav')
        ..writeAsBytesSync(_silence());
      final player = AudioPlayer.create(output: AudioOutput.silent);
      final ended = player.events().firstWhere((e) => e.kind == AudioEventKind.ended);
      final ticket = player.load(
        id: 1,
        stream: StreamInfo(
          songId: 1,
          url: file.uri.toString(),
          urlWithApiKey: file.uri.toString(),
          headers: const [],
          mayTranscode: false,
          local: true,
          cacheKey: 'test',
        ),
        startMs: 0,
        play: true,
      );
      final event = await ended.timeout(const Duration(seconds: 20));
      expect(event.ticket, ticket);
      player.stopEvents();
      player.dispose();
    });
  });
}
