import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../desktop/window_control.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'devices.dart';
import 'downloads_page.dart' show OfflineBanner;
import 'drag.dart';
import 'home_screen.dart' show Mosaic, homeProvider;
import 'material.dart';
import 'menus.dart';
import 'mini_player.dart';
import 'mix_page.dart' show mixActions, mixPath;
import 'player_pane.dart';
import 'settings/common.dart' show say, tryRead;
import 'toast.dart';

/// The four destinations, in the Android app's order.
enum NavTab {
  home('Home', '/home', Icons.home_outlined, Icons.home_rounded),
  mixes('Mixes', '/mixes', Icons.auto_awesome_outlined, Icons.auto_awesome_rounded),
  library('Library', '/library', Icons.library_music_outlined, Icons.library_music_rounded),
  search('Search', '/search', Icons.search_rounded, Icons.search_rounded);

  const NavTab(this.label, this.path, this.icon, this.selectedIcon);

  final String label;
  final String path;
  final IconData icon;
  final IconData selectedIcon;

  static NavTab? forPath(String path) {
    for (final t in NavTab.values) {
      if (path == t.path || path.startsWith('${t.path}/')) return t;
    }
    return null;
  }
}

/// The window's frame (board 30, item 2): the bottom bar under 600 px, the 80 px
/// rail to 839, the 240 px rail with Playlists and the profile from 840, and from
/// 1200 the Up next and Lyrics pane docked beside the page, its edge dragged to size
/// it. The player bar floats under the page. Resizing re-flows live; the song and the
/// queue live in the core, so they never restart. While something is dragged in a
/// window without the wide rail, holding it at the left edge brings the playlists up.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.location, required this.child, super.key});

  final String location;
  final Widget child;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  NavTab _tab = NavTab.home;

  @override
  void initState() {
    super.initState();
    _tab = NavTab.forPath(widget.location) ?? NavTab.home;
  }

  @override
  void didUpdateWidget(AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Album, artist and playlist pages keep the tab they were opened from.
    final t = NavTab.forPath(widget.location);
    if (t != null) _tab = t;
  }

  void _go(NavTab t) => context.go(t.path);

  @override
  Widget build(BuildContext context) {
    final size = SizeClass.of(context);
    final scheme = Theme.of(context).colorScheme;
    // Each part keeps its own picture, so a frame of the moving line or a gliding name
    // doesn't draw the page and the rail again.
    final page = Column(
      children: [
        const _Notice(),
        const _GuestBanner(),
        const OfflineBanner(),
        Expanded(child: RepaintBoundary(child: widget.child)),
        // A toast floats above these, whatever their height is just now.
        HeightReport(
          onHeight: (height) => ref.read(toastProvider).under = height,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [HandoffBars(), RepaintBoundary(child: MiniPlayer())],
          ),
        ),
      ],
    );
    final body = switch (size) {
      SizeClass.compact => page,
      SizeClass.medium => Row(children: [RepaintBoundary(child: _Rail(tab: _tab, onTab: _go)), Expanded(child: page)]),
      SizeClass.expanded =>
        Row(children: [RepaintBoundary(child: _ExpandedRail(tab: _tab, onTab: _go)), Expanded(child: page)]),
      SizeClass.large => Row(
          children: [
            RepaintBoundary(child: _ExpandedRail(tab: _tab, onTab: _go)),
            Expanded(child: page),
            const RepaintBoundary(child: _SidePane()),
          ],
        ),
    };
    return Scaffold(
      key: Key('shell-${size.name}'),
      backgroundColor: scheme.surface,
      // Always the same tree, so a resize never rebuilds the page from nothing.
      body: SafeArea(child: _DragPlaylists(enabled: !size.hasExpandedRail, child: body)),
      bottomNavigationBar: size == SizeClass.compact
          ? NavigationBar(
              key: const Key('bottom-bar'),
              selectedIndex: _tab.index,
              onDestinationSelected: (i) => _go(NavTab.values[i]),
              destinations: [
                for (final t in NavTab.values)
                  NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selectedIcon), label: t.label),
              ],
            )
          : null,
    );
  }
}

/// The 80 px rail (Medium): the four destinations, each an icon in a tonal pill
/// with its label under it, and the profile at the foot.
class _Rail extends StatelessWidget {
  const _Rail({required this.tab, required this.onTab});

  final NavTab tab;
  final ValueChanged<NavTab> onTab;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: const Key('nav-rail'),
      width: EncoreSpace.rail,
      child: Column(
        children: [
          const SizedBox(height: 16),
          for (final t in NavTab.values)
            Semantics(
              button: true,
              selected: t == tab,
              label: t.label,
              excludeSemantics: true,
              child: InkWell(
                onTap: () => onTab(t),
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: EncoreSpace.rail,
                  height: 64,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 56,
                        height: 32,
                        decoration: BoxDecoration(
                          color: t == tab ? scheme.secondaryContainer : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Icon(
                          t == tab ? t.selectedIcon : t.icon,
                          color: t == tab ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        t.label,
                        style: (t == tab ? type.navLabelSelected : type.navLabel).copyWith(color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          const Spacer(),
          const Padding(padding: EdgeInsets.only(bottom: 16), child: ProfileButton()),
        ],
      ),
    );
  }
}

/// Board 29 and 30, item 2: the expanded rail (240 px): the destinations as round
/// tonal pills, then Playlists, and the profile at the foot.
class _ExpandedRail extends ConsumerWidget {
  const _ExpandedRail({required this.tab, required this.onTab});

  final NavTab tab;
  final ValueChanged<NavTab> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    final profile = (() {
      try {
        return core.profiles().where((p) => p.active).firstOrNull;
      } on ApiError {
        return null;
      }
    })();
    Widget item(String label, {IconData? icon, bool selected = false, required VoidCallback onTap, TextStyle? style}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected ? scheme.secondaryContainer : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  if (icon != null) ...[
                    Icon(icon, color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (style ?? type.railLabel).copyWith(color: selected ? scheme.onSecondaryContainer : scheme.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const Key('nav-rail-expanded'),
      width: EncoreSpace.expandedRail,
      color: scheme.surface,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Where the app draws its title bar, that names it already.
          ValueListenableBuilder<WindowFeatures>(
            valueListenable: ref.watch(windowControlProvider).features,
            builder: (context, features, name) => features.frame ? const SizedBox(height: 8) : name!,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              child: Text(ref.watch(appProvider.select((s) => s.appName)), style: type.sectionHeader.copyWith(color: scheme.onSurface)),
            ),
          ),
          Expanded(
            child: DragScroll(
              builder: (controller) => ListView(
                controller: controller,
                children: [
                  for (final t in NavTab.values)
                    item(t.label, icon: t == tab ? t.selectedIcon : t.icon, selected: t == tab, onTap: () => onTab(t)),
                  const _PinnedMixes(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                    child: Text('Playlists', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                  const _PlaylistTargets(),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                const ProfileButton(),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    profile?.displayName ?? 'Profile',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.listRowTitle.copyWith(color: scheme.onSurface),
                  ),
                ),
                IconButton(
                  tooltip: 'Settings',
                  onPressed: () => unawaited(context.push('/settings')),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Board 30, item 2: the pinned mixes in the wide rail. A click opens one, a right
/// click gives its menu.
class _PinnedMixes extends ConsumerWidget {
  const _PinnedMixes();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final mixes = ref.watch(homeProvider).value?.madeForYou.mixes.where((m) => m.pinned).toList() ?? const <MixSummary>[];
    if (mixes.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const Key('rail-pinned'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
          child: Text('Pinned', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
        ),
        for (final m in mixes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: ContextMenuRegion(
              actions: (context) => mixActions(context, ref, m),
              child: Material(
                color: Colors.transparent,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => unawaited(context.push(mixPath(m.mixId))),
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        Mosaic(songIds: [for (final id in m.coverSongIds) id.toInt()], size: 28),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            m.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.railLabel.copyWith(color: scheme.onSurface),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Large windows (1200 and wider): the supporting pane with Up next and the lyrics
/// (board 30, item 5), as wide as it was last dragged.
class _SidePane extends ConsumerStatefulWidget {
  const _SidePane();

  static const narrowest = 280.0;
  static const widest = 560.0;

  /// The page keeps at least this beside the rail and the pane.
  static const pageKeeps = 520.0;

  @override
  ConsumerState<_SidePane> createState() => _SidePaneState();
}

class _SidePaneState extends ConsumerState<_SidePane> {
  late double _width = ref.read(preferencesProvider).paneWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final room = MediaQuery.sizeOf(context).width - EncoreSpace.expandedRail - _SidePane.pageKeeps;
    final most = room.clamp(_SidePane.narrowest, _SidePane.widest);
    final width = _width.clamp(_SidePane.narrowest, most);
    return Row(
      children: [
        Semantics(
          label: 'Pane width',
          slider: true,
          value: '${width.round()}',
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              key: const Key('pane-divider'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => _width = width,
              onHorizontalDragUpdate: (d) =>
                  setState(() => _width = (_width - d.delta.dx).clamp(_SidePane.narrowest, most)),
              onHorizontalDragEnd: (_) => ref.read(preferencesProvider).paneWidth = _width,
              child: const SizedBox(width: 8, height: double.infinity),
            ),
          ),
        ),
        Container(
          key: const Key('up-next-pane'),
          width: width,
          margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(EncoreSpace.pane)),
          child: const Material(type: MaterialType.transparency, child: PlayerPane()),
        ),
      ],
    );
  }
}

/// Liked Songs, the playlists and a new one: each opens, and takes a drop (board 43).
class _PlaylistTargets extends ConsumerWidget {
  const _PlaylistTargets();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    ref.watch(playlistsProvider);
    var playlists = const <PlaylistSummary>[];
    try {
      playlists = core.playlists(offset: 0, limit: 200);
    } on ApiError {
      playlists = const [];
    }
    Widget row(String label, {IconData? icon, required VoidCallback onTap}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Material(
            color: Colors.transparent,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    if (icon != null) ...[Icon(icon, size: 20, color: scheme.onSurfaceVariant), const SizedBox(width: 12)],
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.railLabel.copyWith(color: scheme.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropZone(
          key: const Key('rail-liked'),
          place: DropPlace.liked,
          radius: 22,
          child: row('Liked Songs', icon: Icons.favorite_rounded, onTap: () => unawaited(context.push('/liked'))),
        ),
        for (final p in playlists)
          DropZone(
            key: ValueKey('rail-${p.id}'),
            place: DropPlace.playlist(p.id, p.name),
            radius: 22,
            accepts: (load) => load.fromPlaylist != p.id,
            child: DragSource(
              load: () => playlistLoad(ref, p),
              child: ContextMenuRegion(
                actions: (context) => playlistActions(context, ref, p),
                child: row(p.name, onTap: () => unawaited(context.push('/playlist/${p.id}'))),
              ),
            ),
          ),
        DropZone(
          key: const Key('rail-new-playlist'),
          place: DropPlace.newPlaylist,
          radius: 22,
          child: row(
            'New playlist',
            icon: Icons.add_rounded,
            onTap: () => ref.read(toastProvider).show('Drag songs here, or use a song’s menu, Add to playlist'),
          ),
        ),
      ],
    );
  }
}

/// The narrow window: a drag held at the left edge for 600 ms opens the playlists
/// over the page, and they close after the drop.
class _DragPlaylists extends ConsumerStatefulWidget {
  const _DragPlaylists({required this.enabled, required this.child});

  /// A window without the wide rail's playlists.
  final bool enabled;
  final Widget child;

  @override
  ConsumerState<_DragPlaylists> createState() => _DragPlaylistsState();
}

class _DragPlaylistsState extends ConsumerState<_DragPlaylists> {
  static const _edge = 24.0;
  static const _hold = Duration(milliseconds: 600);

  late final Dragging _dragging = ref.read(draggingProvider);
  Timer? _opening;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _dragging.at.addListener(_moved);
    _dragging.load.addListener(_moved);
  }

  void _moved() {
    if (!_dragging.active) {
      _opening?.cancel();
      _opening = null;
      if (_open) setState(() => _open = false);
      return;
    }
    if (_open || !widget.enabled) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final at = box.globalToLocal(_dragging.at.value);
    if (at.dx < _edge) {
      _opening ??= Timer(_hold, () {
        if (mounted && _dragging.active) setState(() => _open = true);
      });
    } else {
      _opening?.cancel();
      _opening = null;
    }
  }

  @override
  void dispose() {
    _dragging.at.removeListener(_moved);
    _dragging.load.removeListener(_moved);
    _opening?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (_open && widget.enabled)
          Positioned(
            key: const Key('drag-playlists'),
            left: 0,
            top: 0,
            bottom: 0,
            width: EncoreSpace.expandedRail,
            child: Material(
              elevation: 6,
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.horizontal(right: Radius.circular(EncoreSpace.pane)),
              child: DragScroll(
                builder: (controller) => ListView(
                  controller: controller,
                  padding: const EdgeInsets.all(12),
                  children: const [_PlaylistTargets()],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Guest (board 14, item 5): over every page, that nothing is saved, and the way out.
class _GuestBanner extends ConsumerWidget {
  const _GuestBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(listeningProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    if (tryRead(ref.watch(coreProvider).guestSession) == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('guest-banner'),
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Icon(Icons.person_outline_rounded, size: 18, color: scheme.onTertiaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Guest, nothing is saved',
                style: EncoreType.of(context).body.copyWith(color: scheme.onTertiaryContainer),
              ),
            ),
            TextButton(
              onPressed: () async => say(ref, await ref.read(appProvider.notifier).setGuest(false)),
              child: Text('End Guest', style: TextStyle(color: scheme.onTertiaryContainer)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something about the sign-in worth saying: it stays until dismissed.
class _Notice extends ConsumerWidget {
  const _Notice();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ref.watch(appProvider.select((s) => s.notice));
    if (notice == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(notice, style: EncoreType.of(context).body.copyWith(color: scheme.onErrorContainer)),
              ),
            ),
            TextButton(
              onPressed: () => ref.read(appProvider.notifier).dismissNotice(),
              child: Text('Dismiss', style: TextStyle(color: scheme.onErrorContainer)),
            ),
          ],
        ),
      ),
    );
  }
}
