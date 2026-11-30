import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'home_screen.dart';
import 'material.dart';

/// Board 23, the Mixes tab: today's mixes as a grid, or how far learning has got.
class MixesScreen extends ConsumerWidget {
  const MixesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final compact = SizeClass.of(context) == SizeClass.compact;
    final title = PageTitleRow(title: 'Mixes', showProfile: compact);
    return switch (home) {
      AsyncData(:final value) when value.madeForYou.mixes.isEmpty => ListView(children: [title, _Learning(shelf: value.madeForYou)]),
      AsyncData(:final value) => _Grid(title: title, shelf: value.madeForYou),
      AsyncError(:final error) => ListView(
          children: [title, EmptyState("Mixes couldn't load", error is ApiError ? error.message : 'Try again in a moment.')],
        ),
      _ => ListView(children: [title, const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))]),
    };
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
    final player = ref.watch(playerProvider);
    final count = shelf.mixes.length;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: title),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 2, 0, EncoreSpace.grid * 2, EncoreSpace.grid * 2),
            child: Text(
              '${count == 1 ? 'One new mix' : '$count new mixes'} today, made on ${shelf.fromCompanion ? 'your server' : 'this device'}',
              style: type.body.copyWith(color: scheme.onSurfaceVariant),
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
              (context, i) {
                final m = shelf.mixes[i];
                return LayoutBuilder(builder: (context, c) {
                  return Stack(
                    children: [
                      MediaTile(
                        title: m.title,
                        subtitle: m.subtitle,
                        size: c.maxWidth,
                        // The mix page comes with stage D5.
                        onTap: () => player.playMix(m.mixId),
                        art: Mosaic(songIds: [for (final id in m.coverSongIds) id.toInt()], size: c.maxWidth),
                      ),
                      Positioned(
                        right: 8,
                        top: c.maxWidth - 56,
                        child: IconButton.filled(
                          tooltip: 'Play ${m.title}',
                          onPressed: () => player.playMix(m.mixId),
                          icon: const Icon(Icons.play_arrow_rounded),
                        ),
                      ),
                    ],
                  );
                });
              },
            ),
          ),
        ),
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
