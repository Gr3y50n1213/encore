import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'box_select.dart';
import 'components.dart';
import 'drag.dart';
import 'material.dart';
import 'menus.dart';
import 'settings/common.dart' show tryRead;
import 'song_list.dart';

/// An album's colours (`album_palette`), made once per cover.
final albumPaletteProvider = FutureProvider.autoDispose.family<ArtworkPalette?, int>(
  (ref, id) => ref.watch(coreProvider).albumPalette(albumId: id),
);

final playlistPaletteProvider = FutureProvider.autoDispose.family<ArtworkPalette?, int>(
  (ref, id) => ref.watch(coreProvider).playlistPalette(playlistId: id),
);

List<ListedSong> _listed(List<Song> songs) => [for (final s in songs) ListedSong(s.id, s)];

/// Board 04, album and playlist pages: the cover sits on one tint taken from the
/// palette, fading to the page. No palette: the profile accent's tonal surface.
class CollectionTint {
  const CollectionTint(this.field, this.content, this.secondary);

  final Color field;
  final Color content;
  final Color secondary;

  static CollectionTint of(BuildContext context, ArtworkPalette? palette) {
    final scheme = Theme.of(context).colorScheme;
    if (palette == null || palette.stops.isEmpty) {
      return CollectionTint(scheme.surfaceContainerHigh, scheme.onSurface, scheme.onSurfaceVariant);
    }
    final text = paletteColor(palette.text);
    return CollectionTint(paletteColor(palette.stops.first), text, text.withValues(alpha: 0.78));
  }
}

/// The header every collection page shares: back, cover, title, a line, Play and
/// Shuffle as a connected pair (board 08).
class CollectionHeader extends StatelessWidget {
  const CollectionHeader({
    required this.tint,
    required this.cover,
    required this.title,
    this.subtitle,
    this.onSubtitle,
    required this.meta,
    this.onPlay,
    this.onShuffle,
    this.more,
    super.key,
  });

  /// The collection's menu, across from Back.
  final MenuBuilder? more;
  final CollectionTint tint;
  final Widget cover;
  final String title;
  final String? subtitle;
  final VoidCallback? onSubtitle;
  final String meta;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final wide = SizeClass.of(context) != SizeClass.compact;
    final g = EncoreSpace.grid;
    final texts = Column(
      crossAxisAlignment: wide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(title, textAlign: wide ? TextAlign.start : TextAlign.center, style: type.collectionTitle.copyWith(color: tint.content)),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          InkWell(
            onTap: onSubtitle,
            borderRadius: BorderRadius.circular(8),
            child: Text(subtitle!, style: type.sectionHeader.copyWith(color: tint.content)),
          ),
        ],
        const SizedBox(height: 4),
        Text(meta, style: type.body.copyWith(color: tint.secondary)),
        SizedBox(height: g * 2),
        // Side by side, or one under the other where there isn't room.
        Wrap(
          spacing: 2,
          runSpacing: 4,
          alignment: wide ? WrapAlignment.start : WrapAlignment.center,
          children: [
            FilledButton.icon(
              style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary).copyWith(
                shape: const WidgetStatePropertyAll(
                  RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(left: Radius.circular(24), right: Radius.circular(10))),
                ),
              ),
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Play'),
            ),
            FilledButton.icon(
              style: encoreButtonStyle(background: scheme.secondaryContainer, foreground: scheme.onSecondaryContainer).copyWith(
                shape: const WidgetStatePropertyAll(
                  RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(left: Radius.circular(10), right: Radius.circular(24))),
                ),
              ),
              onPressed: onShuffle,
              icon: const Icon(Icons.shuffle_rounded),
              label: const Text('Shuffle'),
            ),
          ],
        ),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tint.field, Color.lerp(tint.field, scheme.surface, 0.55)!],
        ),
        borderRadius: wide ? BorderRadius.circular(EncoreSpace.pane) : null,
      ),
      margin: wide ? EdgeInsets.fromLTRB(g * 2, g * 2, g * 2, g) : null,
      padding: EdgeInsets.fromLTRB(g * 2, g, g * 3, g * 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => context.canPop() ? context.pop() : context.go('/library'),
                icon: Icon(Icons.arrow_back_rounded, color: tint.content),
              ),
              const Spacer(),
              if (more != null) MoreButton(tooltip: 'More for $title', actions: more!, color: tint.content, size: 24),
            ],
          ),
          SizedBox(height: g),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [cover, SizedBox(width: g * 3), Expanded(child: texts)],
            )
          else
            Center(child: Column(children: [cover, SizedBox(height: g * 2), texts])),
        ],
      ),
    );
  }
}

double collectionCoverSize(BuildContext context) => switch (SizeClass.of(context)) {
      SizeClass.compact => 220,
      SizeClass.medium => 180,
      _ => 220,
    };

/// Board 08.
class AlbumPage extends ConsumerWidget {
  const AlbumPage({required this.albumId, super.key});

  final int albumId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    final AlbumDetail detail;
    try {
      detail = core.album(albumId: albumId);
    } on ApiError {
      return const MissingPage("This album isn't in your library", 'It may have been removed from the server.');
    }
    final album = detail.album;
    final palette = ref.watch(albumPaletteProvider(albumId)).value;
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final artistId = artistIdFor(core, album.artist);
    void play(List<Song> songs, int i, {bool shuffle = false}) =>
        player.playSongs(songs, i, StartedFrom.album, contextId: '${album.id}', shuffle: shuffle);
    return SongScroll(
      storageKey: PageStorageKey('album-$albumId'),
      slivers: [
        SliverToBoxAdapter(
            child: CollectionHeader(
          tint: CollectionTint.of(context, palette),
          cover: DropZone(
            // Albums refuse drops and say why.
            place: DropPlace.album(album.id, album.title),
            radius: 20,
            child: DragSource(
              load: () => DragLoad(songs: () => detail.songs, label: album.title, art: (of: ArtworkOf.album, id: album.id)),
              child: ContextMenuRegion(
                actions: (context) => albumActions(context, ref, album, onPage: true),
                child: Artwork(of: ArtworkOf.album, id: album.id, size: collectionCoverSize(context), radius: 20, hasArtwork: album.hasArtwork),
              ),
            ),
          ),
          more: (context) => albumActions(context, ref, album, onPage: true),
          title: album.title,
          subtitle: album.artist,
          onSubtitle: artistId == null ? null : () => context.push('/artist/$artistId'),
          meta: [if (album.year != null) '${album.year}', songsCount(album.songCount), formatLength(album.durationMs)].join(' · '),
          onPlay: detail.songs.isEmpty ? null : () => play(detail.songs, 0),
          onShuffle: detail.songs.isEmpty ? null : () => play(detail.songs, 0, shuffle: true),
        )),
        // States: a partial album.
        if (detail.songs.length < album.songCount)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
              child: Text(
                '${detail.songs.length} of ${album.songCount} songs in your library',
                style: type.caption.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        SongList(rows: _listed(detail.songs), onPlay: play, discs: true, place: SongPlace(albumId: album.id)),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 3, EncoreSpace.grid * 2, EncoreSpace.grid * 3, 0),
            child: Text(
              [if (album.year != null) 'Released ${album.year}', '${songsCount(album.songCount)}, ${formatLength(album.durationMs)}'].join('\n'),
              style: type.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
      ],
    );
  }
}

/// The artist page (as on Android): what you play most of theirs, their albums newest
/// first, their songs, and artists like them.
class ArtistPage extends ConsumerWidget {
  const ArtistPage({required this.artistId, super.key});

  final int artistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    final ArtistDetail detail;
    final List<Song> songs;
    try {
      detail = core.artist(artistId: artistId);
      songs = core.artistSongs(artistId: artistId, offset: 0, limit: 200);
    } on ApiError {
      return const MissingPage("This artist isn't in your library", 'They may have been removed from the server.');
    }
    // Most played here, then in other apps, then newest (`artist_top_songs`).
    final top = tryRead(() => core.artistTopSongs(artistId: artistId, limit: _topSongs)) ?? const <Song>[];
    final similar =
        tryRead(() => core.similarArtists(artistId: artistId, limit: _similar)) ?? const <ArtistSummary>[];
    final player = ref.watch(playerProvider);
    final n = detail.albums.length;
    void play(List<Song> shown, int i, {bool shuffle = false}) =>
        player.playSongs(shown, i, StartedFrom.artist, contextId: '$artistId', shuffle: shuffle);
    return SongScroll(
      storageKey: PageStorageKey('artist-$artistId'),
      slivers: [
        SliverToBoxAdapter(
            child: CollectionHeader(
          tint: CollectionTint.of(context, null),
          cover: Artwork(of: ArtworkOf.artist, id: artistId, size: collectionCoverSize(context) * 0.8, round: true),
          title: detail.artist.name,
          more: (context) => artistActions(context, ref, artistId, detail.artist.name, onPage: true),
          meta: n == 1 ? '1 album' : '$n albums',
          onPlay: songs.isEmpty ? null : () => play(songs, 0),
          onShuffle: songs.isEmpty ? null : () => play(songs, 0, shuffle: true),
        )),
        if (top.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Top songs')),
          SliverToBoxAdapter(
            child: Column(
              key: const Key('artist-top'),
              children: [
                for (final (i, s) in top.indexed)
                  EncoreRow(
                    key: ValueKey('top-${s.id}'),
                    title: s.title,
                    subtitle: s.albumTitle,
                    leading: Artwork(of: ArtworkOf.song, id: s.id, size: 44, radius: 8),
                    trailing: MoreButton(
                      tooltip: 'More for ${s.title}',
                      actions: (context) => songActions(context, ref, [s], place: SongPlace(artist: detail.artist.name)),
                    ),
                    onTap: () => play(top, i),
                  ),
              ],
            ),
          ),
        ],
        if (detail.albums.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Albums')),
          SliverToBoxAdapter(child: SizedBox(
            height: MediaTile.rowHeight(context, 160),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
              itemCount: detail.albums.length,
              separatorBuilder: (_, _) => SizedBox(width: EncoreSpace.grid * 1.5),
              itemBuilder: (context, i) {
                final a = detail.albums[i];
                return AlbumTile(album: a, onTap: () => context.push('/album/${a.id}'));
              },
            ),
          )),
        ],
        if (songs.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Songs')),
          SongList(rows: _listed(songs), onPlay: play, numbered: false, place: SongPlace(artist: detail.artist.name)),
        ],
        if (similar.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionTitle('Similar artists')),
          SliverToBoxAdapter(child: _ArtistShelf(similar)),
        ],
      ],
    );
  }

  static const _topSongs = 5;
  static const _similar = 12;
}

/// A row of round portraits, each opening its artist.
class _ArtistShelf extends StatelessWidget {
  const _ArtistShelf(this.artists);

  final List<ArtistSummary> artists;

  static const _art = 104.0;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      key: const Key('similar-artists'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final a in artists)
            Padding(
              padding: EdgeInsets.only(right: EncoreSpace.grid * 2),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => unawaited(context.push('/artist/${a.id}')),
                child: SizedBox(
                  width: _art,
                  child: Column(
                    children: [
                      Artwork(of: ArtworkOf.artist, id: a.id, size: _art, round: true),
                      const SizedBox(height: 8),
                      Text(
                        a.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: type.caption.copyWith(color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MissingPage extends StatelessWidget {
  const MissingPage(this.title, this.line, {super.key});

  final String title;
  final String line;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: IconButton(
            tooltip: 'Back',
            onPressed: () => context.canPop() ? context.pop() : context.go('/library'),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
        ),
        Expanded(child: Center(child: EmptyState(title, line))),
      ],
    );
  }
}
