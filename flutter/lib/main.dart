import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'desktop/desktop_links.dart';
import 'desktop/window_control.dart';
import 'ui/material.dart';

Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  // What the window can do is asked before the first frame, so the title bar is on it.
  final window = WindowControl();
  await window.start();
  runApp(ProviderScope(
    overrides: [
      windowControlProvider.overrideWithValue(window),
      startCommandProvider.overrideWithValue(commandIn(arguments)),
    ],
    child: const EncoreApp(),
  ));
}
