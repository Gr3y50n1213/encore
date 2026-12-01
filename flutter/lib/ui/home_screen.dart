import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'material.dart';
import 'menus.dart';
import 'mix_page.dart';
import 'recap_pages.dart' show RecapEntry;

/// Home's data (`home()`), read again after every library sync.
final homeProvider = FutureProvider.autoDispose<Home>((ref) {
  ref.watch(syncProvider.select((s) => s.generation));
  return ref.watch(coreProvider).home();
});

/// "Good morning" and so on, by the computer's clock.
String greeting([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  if (h >= 5 && h <= 11) return 'Good morning';
  if (h >= 12 && h <= 16) return 'Good afternoon';
  if (h >= 17 && h <= 21) return 'Good evening';
  return 'Good night';
}

/// Board 05.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final compact = SizeClass.of(context) == SizeClass.compact;
    return ListView(
      key: const PageStorageKey('home'),
      padding: EdgeInsets.only(bottom: EncoreSpace.grid * 2),
      children: [
        PageTitleRow(title: greeting(), showProfile: compact),
        const SyncRow(),
        // The year's recap, in its season.
        const RecapEntry(),
        ...switch (home) {
          AsyncData(:final value) => _content(context, ref, value),
          AsyncError(:final error) => [
              EmptyState("Home couldn't load", error is ApiError ? error.message : 'Try again in a moment.'),
            ],
          _ => [const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
        },
      ],
    );
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, Home home) {
    void open(Song s) {
      if (s.albumId != null) context.push('/album/${s.albumId}');
    }

    Widget shelf(String title, List<Song> songs, {double tile = 152}) {
      if (songs.isEmpty) return const SizedBox.shrink();
      // One tile per album: the shelves list songs, the tiles open albums.
      final seen = <int>{};
      final tiles = [for (final s in songs) if (s.albumId == null || seen.add(s.albumId!)) s];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(title),
          SizedBox(
            height: MediaTile.rowHeight(context, tile),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
              itemCount: tiles.length,
              separatorBuilder: (_, _) => SizedBox(width: EncoreSpace.grid * 1.5),
              itemBuilder: (context, i) {
                final s = tiles[i];
                return MediaTile(
                  title: s.albumTitle ?? s.title,
                  subtitle: s.albumArtist.isNotEmpty ? s.albumArtist : s.artist,
                  size: tile,
                  onTap: () => open(s),
                  art: Artwork(of: ArtworkOf.song, id: s.id, size: tile, radius: 16),
                );
              },
            ),
          ),
        ],
      );
    }

    final nothing = home.recentlyPlayed.isEmpty && home.recentlyAdded.isEmpty && home.mostPlayed.isEmpty;
    return [
      // Item 2: Made for you, with every shelf state (CORE-API "Mix states").
      const SectionTitle('Made for you'),
      MadeForYou(shelf: home.madeForYou),
      // Items 3 and 4: tiles open, never play.
      shelf('Recently played', home.recentlyPlayed),
      shelf('Rediscover', home.rediscover, tile: 184),
      shelf('Deep cuts', home.deepCuts),
      shelf('Recently added', home.recentlyAdded),
      shelf('Most played', home.mostPlayed),
      if (nothing) const EmptyState('Play something to train your mixes', 'Your library is in the Library tab.'),
    ];
  }
}

/// The Made for you shelf: the mixes, or the notice for the state they are in.
class MadeForYou extends ConsumerWidget {
  const MadeForYou({required this.shelf, super.key});

  final MixShelf shelf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (shelf.state) {
      case MixState.notEnoughPlays when shelf.mixes.isEmpty:
        return _Notice('Encore is learning your taste', '${shelf.playsSoFar} of ${shelf.playsNeeded} plays. Mixes appear as you listen.');
      case MixState.learningOff:
        return const _Notice('Learning is off', 'Turn on Learn from my listening in Privacy and data for mixes.');
      case MixState.private:
        return const _Notice('Private listening', 'Mixes come back when Private listening or Guest ends.');
      default:
        break;
    }
    const tile = 160.0;
    return SizedBox(
      height: MediaTile.rowHeight(context, tile),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
        itemCount: shelf.mixes.length,
        separatorBuilder: (_, _) => SizedBox(width: EncoreSpace.grid),
        itemBuilder: (context, i) {
          final m = shelf.mixes[i];
          return ContextMenuRegion(
            actions: (context) => mixActions(context, ref, m),
            child: MediaTile(
            title: m.title,
            subtitle: m.subtitle,
            size: tile,
            onTap: () => unawaited(context.push(mixPath(m.mixId))),
            art: Mosaic(songIds: [for (final id in m.coverSongIds) id.toInt()], size: tile),
          ));
        },
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.title, this.line);

  final String title;
  final String line;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
      child: DecoratedBox(
        decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(EncoreSpace.card)),
        child: Padding(
          padding: EdgeInsets.all(EncoreSpace.grid * 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: type.sectionHeader.copyWith(color: scheme.onSurface)),
              const SizedBox(height: 4),
              Text(line, style: type.body.copyWith(fontSize: 14, height: 20 / 14, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A 2 by 2 mosaic of songs' covers: a mix's (`cover_song_ids`) or a playlist's
/// (`playlist_cover`).
class Mosaic extends StatelessWidget {
  const Mosaic({required this.songIds, required this.size, this.radius, super.key});

  final List<int> songIds;
  final double size;
  /// The corners; a card's when not said.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final radius = this.radius ?? EncoreSpace.card;
    final ids = songIds.take(4).toList();
    if (ids.length < 4) {
      return ids.isEmpty
          ? Artwork(of: ArtworkOf.song, id: 0, size: size, radius: radius, hasArtwork: false)
          : Artwork(of: ArtworkOf.song, id: ids.first, size: size, radius: radius);
    }
    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: Wrap(
          children: [for (final id in ids) Artwork(of: ArtworkOf.song, id: id, size: half, radius: 0)],
        ),
      ),
    );
  }
}
