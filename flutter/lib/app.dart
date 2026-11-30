import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/app_controller.dart';
import 'theme/encore_theme.dart';
import 'theme/size_class.dart';
import 'ui/launch_screen.dart';
import 'ui/material.dart';

/// The app's pages. D3 adds Welcome, Connect, Home, Library and Search here.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const LaunchScreen()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// The Encore theme (light or dark as the system says) over the router, with the type
/// scale following the window's width.
class EncoreApp extends ConsumerWidget {
  const EncoreApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      // The core's name for the app, once it has started (ADR core-0001).
      title: ref.watch(appProvider.select((s) => s.appName)),
      debugShowCheckedModeBanner: false,
      theme: encoreTheme(Brightness.light),
      darkTheme: encoreTheme(Brightness.dark),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => EncoreTypeScope(
        type: SizeClass.of(context).wideType ? EncoreType.wide : EncoreType.compact,
        child: child ?? const SizedBox.shrink(),
      ),
    );
  }
}
