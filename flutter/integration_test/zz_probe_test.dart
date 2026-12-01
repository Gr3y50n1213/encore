// Temporary: finds out where the hard edge in colour washes on the build server
// comes from. Not to be merged.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _out = String.fromEnvironment('PROBE_OUT');
const _label = String.fromEnvironment('PROBE_LABEL');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('washes', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    const top = Color(0xFFE9ADA8), bottom = Color(0xFFFCF7FD);
    const field = Color(0xFFCF4530), foot = Color(0xFFE8A8A4);
    Widget wash(List<Color> colors, {BorderRadius? radius}) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
          ),
        );
    final cases = <String, Widget>{
      'page-two': wash([top, bottom]),
      'page-three': wash([top, Color.lerp(top, bottom, .5)!, bottom]),
      'header-two': Stack(children: [
        Positioned(left: 256, top: 16, width: 668, height: 300, child: wash([field, foot], radius: BorderRadius.circular(24))),
      ]),
      'header-square': Stack(children: [
        Positioned(left: 256, top: 16, width: 668, height: 300, child: wash([field, foot])),
      ]),
    };
    for (final MapEntry(key: name, value: child) in cases.entries) {
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: ColoredBox(color: bottom, child: SizedBox.expand(child: child))));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final raw = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      _report('$_label $name toImage', image.height, (y) {
        final at = (y * image.width + 600) * 4;
        return [raw.getUint8(at), raw.getUint8(at + 1), raw.getUint8(at + 2)];
      });
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('$_out/$_label-$name-toimage.png').writeAsBytesSync(png.buffer.asUint8List());
      // The window itself, as the X server holds it.
      if (Platform.isLinux) {
        await tester.runAsync(() async {
          final shot = await Process.run('import', ['-window', 'root', '$_out/$_label-$name-window.png']);
          final column = await Process.run(
              'convert', ['$_out/$_label-$name-window.png', '-crop', '1x1000+600+0', '+repage', '-depth', '8', 'rgb:-'],
              stdoutEncoding: null);
          final bytes = column.stdout as List<int>;
          debugPrint('PROBE window capture exit ${shot.exitCode} ${column.exitCode}');
          _report('$_label $name window', bytes.length ~/ 3, (y) => bytes.sublist(y * 3, y * 3 + 3));
        });
      }
    }
  });
}

/// Every row of a column where the colour jumps.
void _report(String what, int rows, List<int> Function(int y) at) {
  final jumps = <String>[];
  for (var y = 1; y < rows; y++) {
    final a = at(y - 1), b = at(y);
    if ([0, 1, 2].any((i) => (a[i] - b[i]).abs() > 5)) jumps.add('y=$y $a>$b');
  }
  debugPrint('PROBE $what: ${jumps.length} jumps ${jumps.take(8).join('; ')}');
}
