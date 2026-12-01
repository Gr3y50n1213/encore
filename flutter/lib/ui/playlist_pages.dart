import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'box_select.dart';
import 'collection_pages.dart';
import 'components.dart';
import 'dialogs.dart';
import 'drag.dart';
import 'home_screen.dart' show Mosaic;
import 'material.dart';
import 'menus.dart';
import 'song_list.dart';

/// A playlist (board 43): its rows drag to reorder, drops land between them, and its
/// menu renames and deletes it.
class PlaylistPage extends ConsumerWidget {
  const PlaylistPage({required this.playlistId, super.key});

  final int playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    ref.watch(playlistsProvider);
    final PlaylistDetail detail;
    try {
      detail = core.playlist(playlistId: playlistId);
    } on ApiError {
      return const MissingPage("This playlist isn't in your library", 'It may have been removed from the server.');
    }
    final list = detail.playlist;
    final palette = ref.watch(playlistPaletteProvider(playlistId)).value;
    final player = ref.watch(playerProvider);
    final actions = ref.watch(actionsProvider);
    final rows = [
      for (final e in detail.entries)
        if (e.song case final song?) ListedSong(e.position, song, position: e.position),
    ];
    final songs = [for (final r in rows) r.song];
    void play(List<Song> shown, int i, {bool shuffle = false}) =>
        player.playSongs(shown, i, StartedFrom.playlist, contextId: '$playlistId', shuffle: shuffle);
    List<MenuAction> menu(BuildContext context) => playlistActions(context, ref, list, onPage: true);
    return DropZone(
      place: DropPlace.playlist(list.id, list.name),
      radius: EncoreSpace.pane,
      // Its own rows reorder between rows; elsewhere on the page there is nothing to do.
      accepts: (load) => load.fromPlaylist != list.id,
      child: SongScroll(
        storageKey: PageStorageKey('playlist-$playlistId'),
        slivers: [
            SliverToBoxAdapter(child: CollectionHeader(
              tint: CollectionTint.of(context, palette),
              cover: DragSource(
                load: () => playlistLoad(ref, list),
                child: ContextMenuRegion(
                  actions: menu,
                  child: Artwork(of: ArtworkOf.playlist, id: playlistId, size: collectionCoverSize(context), radius: 20),
                ),
              ),
              title: list.name,
              more: menu,
              meta: '${songsCount(list.songCount)} · ${formatLength(list.durationMs)}',
              onPlay: songs.isEmpty ? null : () => play(songs, 0),
              onShuffle: songs.isEmpty ? null : () => play(songs, 0, shuffle: true),
            )),
            if (detail.entries.isEmpty)
              const SliverToBoxAdapter(
                child: EmptyState('This playlist is empty', "Drag songs here, or use a song's menu, Add to playlist."),
              )
            else
              SongList(
                rows: rows,
                onPlay: play,
                numbered: false,
                playlist: list,
                missing: {
                  for (final e in detail.entries)
                    if (e.song == null)
                      e.position: _Gone(
                        key: ValueKey('gone-${e.position}'),
                        onRemove: () => actions.removeFromPlaylist(list.id, [e.position], list.name),
                      ),
                },
              ),
        ],
      ),
    );
  }
}

/// An entry whose song left the library stays listed (board 20).
class _Gone extends StatelessWidget {
  const _Gone({required this.onRemove, super.key});

  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: SizeClass.of(context) == SizeClass.compact ? 8 : 24),
      child: Row(
        children: [
          const SizedBox(width: 8),
          Icon(Icons.music_off_rounded, size: 18, color: scheme.outline),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              "A song that's no longer in your library",
              style: EncoreType.of(context).body.copyWith(color: scheme.outline),
            ),
          ),
          IconButton(
            tooltip: 'Remove from playlist',
            onPressed: onRemove,
            icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Liked Songs: every song that was liked, the newest first, each once.
class LikedPage extends ConsumerWidget {
  const LikedPage({super.key});

  static const _page = 500;
  static const _most = 5000;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    ref.watch(likesProvider);
    final songs = <Song>[];
    try {
      while (songs.length < _most) {
        final page = core.likedSongs(offset: songs.length, limit: _page);
        songs.addAll(page);
        if (page.length < _page) break;
      }
    } on ApiError catch (e) {
      return MissingPage("Liked Songs couldn't be read", e.message);
    }
    final player = ref.watch(playerProvider);
    final actions = ref.watch(actionsProvider);
    final scheme = Theme.of(context).colorScheme;
    void play(List<Song> shown, int i, {bool shuffle = false}) =>
        player.playSongs(shown, i, StartedFrom.playlist, contextId: 'liked', shuffle: shuffle);
    final size = collectionCoverSize(context);
    return DropZone(
      place: DropPlace.liked,
      radius: EncoreSpace.pane,
      child: SongScroll(
        storageKey: const PageStorageKey('liked'),
        slivers: [
            SliverToBoxAdapter(child: CollectionHeader(
              tint: CollectionTint(scheme.primaryContainer, scheme.onPrimaryContainer, scheme.onPrimaryContainer),
              cover: LikedCover(size: size, radius: 20),
              title: 'Liked Songs',
              more: songs.isEmpty
                  ? null
                  : (context) {
                      final host = Navigator.of(context, rootNavigator: true).context;
                      return [
                        MenuAction('Play next', () => actions.playNext(songs)),
                        MenuAction('Add to queue', () => actions.addToQueue(songs)),
                        MenuAction('Add to playlist…', () => showAddToPlaylist(host, songs)),
                      ];
                    },
              meta: '${songsCount(songs.length)} · ${formatLength(songs.fold(0, (sum, s) => sum + s.durationMs))}',
              onPlay: songs.isEmpty ? null : () => play(songs, 0),
              onShuffle: songs.isEmpty ? null : () => play(songs, 0, shuffle: true),
            )),
            if (songs.isEmpty)
              const SliverToBoxAdapter(child: EmptyState('No liked songs yet', 'The heart on a song adds it here.'))
            else
              SongList(rows: [for (final s in songs) ListedSong(s.id, s)], onPlay: play, numbered: false),
        ],
      ),
    );
  }
}

/// A genre's songs (Library, Genres), as on Android.
class GenrePage extends ConsumerWidget {
  const GenrePage({required this.name, super.key});

  final String name;

  static const _most = 5000;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    final List<Song> songs;
    try {
      songs = core.genreSongs(genre: name, offset: 0, limit: _most);
    } on ApiError catch (e) {
      return MissingPage("This genre couldn't be read", e.message);
    }
    if (songs.isEmpty) {
      return const MissingPage('No songs in this genre', 'They may have been removed from the server.');
    }
    final player = ref.watch(playerProvider);
    final actions = ref.watch(actionsProvider);
    void play(List<Song> shown, int i, {bool shuffle = false}) =>
        player.playSongs(shown, i, StartedFrom.genre, contextId: name, shuffle: shuffle);
    // One cover for each of the first four albums.
    final albums = <int?>{};
    final covers = [
      for (final s in songs)
        if (albums.length < 4 && albums.add(s.albumId)) s.id,
    ];
    return SongScroll(
      storageKey: PageStorageKey('genre-$name'),
      slivers: [
        SliverToBoxAdapter(
          child: CollectionHeader(
            tint: CollectionTint.of(context, null),
            cover: Mosaic(songIds: covers, size: collectionCoverSize(context), radius: 20),
            title: name,
            more: (context) {
              final host = Navigator.of(context, rootNavigator: true).context;
              return [
                MenuAction('Play next', () => actions.playNext(songs)),
                MenuAction('Add to queue', () => actions.addToQueue(songs)),
                MenuAction('Add to playlist…', () => showAddToPlaylist(host, songs)),
              ];
            },
            meta: '${songsCount(songs.length)} · ${formatLength(songs.fold(0, (sum, s) => sum + s.durationMs))}',
            onPlay: () => play(songs, 0),
            onShuffle: () => play(songs, 0, shuffle: true),
          ),
        ),
        SongList(rows: [for (final s in songs) ListedSong(s.id, s)], onPlay: play, numbered: false),
      ],
    );
  }
}

/// Liked Songs' cover: a heart.
class LikedCover extends StatelessWidget {
  const LikedCover({required this.size, this.radius = 8, super.key});

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(radius)),
      child: Icon(Icons.favorite_rounded, size: size * 0.45, color: scheme.onPrimary),
    );
  }
}
