import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'material.dart';
import 'mini_player.dart';
import 'queue_view.dart';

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
/// 1200 the Up next pane docked beside the page. The player bar floats under the
/// page. Resizing re-flows live; the song and the queue live in the core, so they
/// never restart.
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
    final page = Column(
      children: [
        const _Notice(),
        Expanded(child: widget.child),
        const MiniPlayer(),
      ],
    );
    final body = switch (size) {
      SizeClass.compact => page,
      SizeClass.medium => Row(children: [_Rail(tab: _tab, onTab: _go), Expanded(child: page)]),
      SizeClass.expanded => Row(children: [_ExpandedRail(tab: _tab, onTab: _go), Expanded(child: page)]),
      SizeClass.large => Row(
          children: [
            _ExpandedRail(tab: _tab, onTab: _go),
            Expanded(child: page),
            const _UpNextPane(),
          ],
        ),
    };
    return Scaffold(
      key: Key('shell-${size.name}'),
      backgroundColor: scheme.surface,
      body: SafeArea(child: body),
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
    final playlists = (() {
      try {
        return core.playlists(offset: 0, limit: 8);
      } on ApiError {
        return const <PlaylistSummary>[];
      }
    })();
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
            child: Text(ref.watch(appProvider.select((s) => s.appName)), style: type.sectionHeader.copyWith(color: scheme.onSurface)),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final t in NavTab.values)
                  item(t.label, icon: t == tab ? t.selectedIcon : t.icon, selected: t == tab, onTap: () => onTab(t)),
                if (playlists.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                    child: Text('Playlists', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                  for (final p in playlists) item(p.name, onTap: () => unawaited(context.push('/playlist/${p.id}'))),
                ],
              ],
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Large windows (1200 and wider): the supporting pane with the queue (board 30,
/// item 5).
class _UpNextPane extends StatelessWidget {
  const _UpNextPane();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('up-next-pane'),
      width: 360,
      margin: const EdgeInsets.fromLTRB(0, 12, 12, 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(EncoreSpace.pane)),
      child: const Material(type: MaterialType.transparency, child: QueueView()),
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
