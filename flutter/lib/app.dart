import 'dart:ui' show AppExitResponse;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/app_controller.dart';
import 'theme/encore_theme.dart';
import 'theme/size_class.dart';
import 'ui/collection_pages.dart';
import 'ui/connect_screen.dart';
import 'ui/drag.dart';
import 'ui/full_screen.dart';
import 'ui/home_screen.dart';
import 'ui/launch_screen.dart';
import 'ui/library_screen.dart';
import 'ui/material.dart';
import 'ui/mixes_screen.dart';
import 'ui/now_playing.dart';
import 'ui/playlist_pages.dart';
import 'ui/queue_view.dart';
import 'ui/search_screen.dart';
import 'ui/shell.dart';
import 'ui/shortcuts.dart';
import 'ui/toast.dart';
import 'ui/welcome_screen.dart';

/// The app's pages.
final routerProvider = Provider<GoRouter>((ref) {
  int id(GoRouterState state) => int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
  GoRoute page(String path, Widget Function(GoRouterState state) build) =>
      GoRoute(path: path, builder: (context, state) => build(state));
  final router = GoRouter(
    routes: [
      page('/', (_) => const LaunchScreen()),
      page('/welcome', (_) => const WelcomeScreen()),
      page('/connect', (state) => ConnectScreen(add: state.uri.queryParameters['add'] == '1')),
      page('/now-playing', (_) => const NowPlayingScreen()),
      page('/lyrics', (_) => const LyricsScreen()),
      page('/sleep', (_) => const SleepModeScreen()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.uri.path, child: child),
        routes: [
          page('/home', (_) => const HomeScreen()),
          page('/mixes', (_) => const MixesScreen()),
          page('/library', (_) => const LibraryScreen()),
          page('/search', (_) => const SearchScreen()),
          page('/queue', (_) => const QueuePage()),
          page('/album/:id', (s) => AlbumPage(albumId: id(s))),
          page('/artist/:id', (s) => ArtistPage(artistId: id(s))),
          page('/playlist/:id', (s) => PlaylistPage(playlistId: id(s))),
          page('/liked', (_) => const LikedPage()),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// The Encore theme (light or dark as the system says) over the router, with the type
/// scale following the window's width, the keyboard shortcuts, and the play closed
/// when the window is.
class EncoreApp extends ConsumerStatefulWidget {
  const EncoreApp({super.key});

  @override
  ConsumerState<EncoreApp> createState() => _EncoreAppState();
}

class _EncoreAppState extends ConsumerState<EncoreApp> {
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onExitRequested: () async {
      await ref.read(appProvider.notifier).close();
      return AppExitResponse.exit;
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      // The core's name for the app, once it has started (ADR core-0001).
      title: ref.watch(appProvider.select((s) => s.appName)),
      debugShowCheckedModeBanner: false,
      theme: encoreTheme(Brightness.light),
      darkTheme: encoreTheme(Brightness.dark),
      routerConfig: router,
      scaffoldMessengerKey: ref.watch(toastProvider).messenger,
      builder: (context, child) => EncoreTypeScope(
        type: SizeClass.of(context).wideType ? EncoreType.wide : EncoreType.compact,
        child: TouchWatch(child: AppShortcuts(router: router, child: child ?? const SizedBox.shrink())),
      ),
    );
  }
}
