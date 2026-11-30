import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/hemisphere.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'home_screen.dart';
import 'material.dart';
import 'menus.dart';
import 'mix_page.dart';
import 'toast.dart';

/// Board 23, the Mixes tab: today's mixes as a grid, or how far learning has got.
class MixesScreen extends ConsumerWidget {
  const MixesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final compact = SizeClass.of(context) == SizeClass.compact;
    final title = PageTitleRow(title: 'Mixes', showProfile: compact);
    return switch (home) {
      AsyncData(:final value) when value.madeForYou.mixes.isEmpty =>
        ListView(children: [title, _Learning(shelf: value.madeForYou), const _Capsules()]),
      AsyncData(:final value) => _Grid(title: title, shelf: value.madeForYou),
      AsyncError(:final error) => ListView(
          children: [title, EmptyState("Mixes couldn't load", error is ApiError ? error.message : 'Try again in a moment.')],
        ),
      _ => ListView(children: [title, const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))]),
    };
  }
}

/// Time capsules: past seasons and years (plan section 7).
class _Capsules extends ConsumerWidget {
  const _Capsules();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncProvider.select((s) => s.generation));
    var capsules = const <MixSummary>[];
    try {
      capsules = ref.watch(coreProvider).timeCapsules(southern: southernHere);
    } on ApiError {
      capsules = const [];
    }
    if (capsules.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Time capsules'),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [for (final m in capsules) _MixTile(mix: m, size: 180)],
          ),
        ),
      ],
    );
  }
}

/// A mix: its tile opens it, its button plays it, a right click gives its menu.
class _MixTile extends ConsumerWidget {
  const _MixTile({required this.mix, required this.size});

  final MixSummary mix;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    return ContextMenuRegion(
      actions: (context) => mixActions(context, ref, mix),
      child: SizedBox(
        width: size,
        child: Stack(
          children: [
            MediaTile(
              title: mix.title,
              subtitle: mix.subtitle,
              size: size,
              onTap: () => unawaited(context.push(mixPath(mix.mixId))),
              art: Mosaic(songIds: [for (final id in mix.coverSongIds) id.toInt()], size: size),
            ),
            Positioned(
              right: 8,
              top: size - 56,
              child: IconButton.filled(
                tooltip: 'Play ${mix.title}',
                onPressed: () => player.playMix(mix.mixId),
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({required this.title, required this.shelf});

  final Widget title;
  final MixShelf shelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final count = shelf.mixes.length;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: title),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 2, 0, EncoreSpace.grid * 2, EncoreSpace.grid * 2),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${count == 1 ? 'One new mix' : '$count new mixes'} today, made on ${shelf.fromCompanion ? 'your server' : 'this device'}',
                  style: type.body.copyWith(color: scheme.onSurfaceVariant),
                ),
                if (shelf.state == MixState.outOfDate) Text('Out of date', style: type.body.copyWith(color: scheme.error)),
                TextButton.icon(
                  onPressed: () async {
                    final sync = ref.read(syncProvider.notifier);
                    final toast = ref.read(toastProvider);
                    try {
                      await ref.read(coreProvider).regenerateMixes();
                      sync.changed();
                    } on ApiError catch (e) {
                      toast.show(e.message);
                    }
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Regenerate'),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.78,
            ),
            delegate: SliverChildBuilderDelegate(
              childCount: count,
              (context, i) => LayoutBuilder(
                builder: (context, c) => _MixTile(mix: shelf.mixes[i], size: c.maxWidth),
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: _Capsules()),
      ],
    );
  }
}

/// Board 15, "Not enough history": the plays so far and a way to start.
class _Learning extends ConsumerWidget {
  const _Learning({required this.shelf});

  final MixShelf shelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final core = ref.watch(coreProvider);
    final player = ref.watch(playerProvider);
    final needed = shelf.playsNeeded == 0 ? 1 : shelf.playsNeeded;
    return Padding(
      padding: EdgeInsets.all(EncoreSpace.grid * 4),
      child: Column(
        children: [
          SizedBox(height: EncoreSpace.grid * 4),
          Text(
            'Encore is learning your taste',
            textAlign: TextAlign.center,
            style: type.collectionTitle.copyWith(fontSize: 24, color: scheme.onSurface),
          ),
          SizedBox(height: EncoreSpace.grid),
          Text(
            "Keep listening and your mixes will appear here. They're made on this computer, from what you play.",
            textAlign: TextAlign.center,
            style: type.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          SizedBox(height: EncoreSpace.grid * 3),
          SizedBox(
            width: 320,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: (shelf.playsSoFar / needed).clamp(0.0, 1.0), minHeight: 6),
            ),
          ),
          SizedBox(height: EncoreSpace.grid),
          Text('${shelf.playsSoFar} of ${shelf.playsNeeded} plays', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
          SizedBox(height: EncoreSpace.grid * 3),
          FilledButton(
            style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary),
            onPressed: () {
              // Shuffle the whole library, as Android's "Play something" does.
              try {
                final songs = core.songs(sort: SongSort.title, offset: 0, limit: 500);
                player.playSongs(songs, 0, StartedFrom.songs, shuffle: true);
              } on ApiError {
                // Nothing synced yet: the button has nothing to play.
              }
            },
            child: Text('Play something', style: type.sectionHeader.copyWith(fontSize: 16)),
          ),
        ],
      ),
    );
  }
}
