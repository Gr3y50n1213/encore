import 'dart:ui' show AppExitResponse;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/app_controller.dart';
import 'desktop/desktop_links.dart';
import 'desktop/window_control.dart';
import 'theme/encore_theme.dart';
import 'theme/size_class.dart';
import 'ui/collection_pages.dart';
import 'ui/connect_screen.dart';
import 'ui/downloads_page.dart';
import 'ui/focus_ring.dart';
import 'ui/full_screen.dart';
import 'ui/home_screen.dart';
import 'ui/launch_screen.dart';
import 'ui/library_screen.dart';
import 'ui/material.dart';
import 'ui/mini_window.dart';
import 'ui/mix_page.dart';
import 'ui/mixes_screen.dart';
import 'ui/now_playing.dart';
import 'ui/playlist_pages.dart';
import 'ui/queue_view.dart';
import 'ui/recap_pages.dart';
import 'ui/search_screen.dart';
import 'ui/settings/audio_pages.dart';
import 'ui/settings/privacy_page.dart';
import 'ui/settings/profiles_page.dart';
import 'ui/settings/servers_page.dart';
import 'ui/settings/settings_pages.dart';
import 'ui/settings/suggestions_page.dart';
import 'ui/shell.dart';
import 'ui/shortcuts.dart';
import 'ui/title_bar.dart';
import 'ui/toast.dart';
import 'ui/welcome_screen.dart';

/// "Show animations" off in the system's settings stops the app's motion too, where
/// Flutter doesn't hear of it by itself (Windows). Appearance can overrule either
/// way.
class _SystemMotion extends ConsumerWidget {
  const _SystemMotion({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(windowControlProvider);
    final chosen = ref.watch(motionProvider);
    final media = MediaQuery.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: window.animationsOff,
      child: child,
      builder: (context, off, child) {
        final still = switch (chosen) {
          'on' => false,
          'off' => true,
          _ => off || media.disableAnimations,
        };
        // The same widget either way, so nothing below starts over.
        return MediaQuery(data: media.copyWith(disableAnimations: still), child: child!);
      },
    );
  }
}

/// The app's pages.
final routerProvider = Provider<GoRouter>((ref) {
  int id(GoRouterState state) => int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
  GoRoute page(String path, Widget Function(GoRouterState state) build) =>
      GoRoute(path: path, builder: (context, state) => build(state));
  final router = GoRouter(
    routes: [
      page('/', (_) => const LaunchScreen()),
      page('/welcome', (_) => const WelcomeScreen()),
      page('/profiles', (_) => const ProfilesPage(picker: true)),
      page(
        '/recap/story',
        (state) => RecapStory(
          // Another recap is another story, from its own start.
          key: ValueKey(state.uri.query),
          year: int.tryParse(state.uri.queryParameters['year'] ?? '') ?? DateTime.now().year,
          month: int.tryParse(state.uri.queryParameters['month'] ?? ''),
        ),
      ),
      page('/connect', (state) => ConnectScreen(add: state.uri.queryParameters['add'] == '1')),
      page('/now-playing', (_) => const NowPlayingScreen()),
      page('/lyrics', (_) => const LyricsScreen()),
      page('/sleep', (_) => const SleepModeScreen()),
      page('/mini', (_) => const MiniWindow()),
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
          page('/genre', (s) => GenrePage(name: s.uri.queryParameters['name'] ?? '')),
          page('/mix/:id', (s) => MixDetailPage(mixId: s.pathParameters['id'] ?? '')),
          page('/downloads', (_) => const DownloadsPage()),
          page('/recap', (_) => const RecapListPage()),
          page('/settings', (_) => const SettingsHome()),
          page('/settings/profiles', (_) => const ProfilesPage()),
          page('/settings/servers', (_) => const ServersPage()),
          page('/settings/playback', (_) => const PlaybackPage()),
          page('/settings/equalizer', (_) => const EqualizerPage()),
          page('/settings/suggestions', (_) => const SuggestionsPage()),
          page('/settings/not-interested', (_) => const NotInterestedPage()),
          page('/settings/removed', (_) => const RemovedPage()),
          page('/settings/privacy', (_) => const PrivacyPage()),
          page('/settings/appearance', (_) => const AppearancePage()),
          page('/settings/about', (_) => const AboutPage()),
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
      themeMode: ref.watch(themeModeProvider),
      routerConfig: router,
      scaffoldMessengerKey: ref.watch(toastProvider).messenger,
      builder: (context, child) => EncoreTypeScope(
        type: SizeClass.of(context).wideType ? EncoreType.wide : EncoreType.compact,
        child: _SystemMotion(
          child: AppShortcuts(
            router: router,
            child: FocusRing(
              child: DesktopLinks(
                router: router,
                child: WindowFrame(router: router, child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
