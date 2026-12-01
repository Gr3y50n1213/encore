import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/downloads.dart';
import '../library/actions.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'box_select.dart';
import 'collection_rows.dart';
import 'components.dart';
import 'downloads_page.dart' show itemWords;
import 'drag.dart';
import 'material.dart';
import 'mix_page.dart' show mixPath;
import 'playlist_pages.dart';
import 'settings/common.dart' show tryRead;
import 'song_list.dart';

/// Board 06's shelves, in the Android app's order.
enum Shelf { albums, playlists, artists, songs, genres, downloaded }

const _shelfLabels = {
  Shelf.albums: 'Albums',
  Shelf.playlists: 'Playlists',
  Shelf.artists: 'Artists',
  Shelf.songs: 'Songs',
  Shelf.genres: 'Genres',
  Shelf.downloaded: 'Downloaded',
};

/// Board 06's sort menu, limited to the orders the core offers.
enum SortChoice {
  recentlyAdded('Recently added', AlbumSort.recentlyAdded, SongSort.recentlyAdded),
  title('Title', AlbumSort.title, SongSort.title),
  artist('Artist', AlbumSort.artist, SongSort.artist),
  year('Year', AlbumSort.year, null),
  album('Album', null, SongSort.album),
  mostPlayed('Most played', AlbumSort.mostPlayed, SongSort.mostPlayed),
  fewestSkips('Fewest skips', AlbumSort.fewestSkips, SongSort.fewestSkips);

  const SortChoice(this.label, this.albums, this.songs);

  final String label;
  final AlbumSort? albums;
  final SongSort? songs;
}

/// The shelf, sort and grid-or-list, kept for the session (and across resizes).
class LibraryPrefs {
  const LibraryPrefs({this.shelf = Shelf.albums, this.albumSort = SortChoice.recentlyAdded, this.songSort = SortChoice.recentlyAdded, this.grid = true});

  final Shelf shelf;
  final SortChoice albumSort;
  final SortChoice songSort;
  final bool grid;

  LibraryPrefs copyWith({Shelf? shelf, SortChoice? albumSort, SortChoice? songSort, bool? grid}) => LibraryPrefs(
        shelf: shelf ?? this.shelf,
        albumSort: albumSort ?? this.albumSort,
        songSort: songSort ?? this.songSort,
        grid: grid ?? this.grid,
      );
}

class LibraryPrefsController extends Notifier<LibraryPrefs> {
  @override
  LibraryPrefs build() => const LibraryPrefs();

  void set(LibraryPrefs prefs) => state = prefs;
}

final libraryPrefsProvider = NotifierProvider<LibraryPrefsController, LibraryPrefs>(LibraryPrefsController.new);

/// Board 06.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(libraryPrefsProvider);
    final set = ref.read(libraryPrefsProvider.notifier).set;
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final generation = ref.watch(syncProvider.select((s) => s.generation));
    final compact = SizeClass.of(context) == SizeClass.compact;
    final sortable = prefs.shelf == Shelf.albums || prefs.shelf == Shelf.songs;
    final sort = prefs.shelf == Shelf.songs ? prefs.songSort : prefs.albumSort;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTitleRow(title: 'Library', showProfile: compact),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2, vertical: EncoreSpace.grid),
          // Item 1: the shelves as one connected group.
          child: Align(
            alignment: Alignment.centerLeft,
            child: ChoiceGroup<Shelf>(
              options: [for (final s in Shelf.values) (s, _shelfLabels[s]!)],
              selected: prefs.shelf,
              onSelect: (s) => set(prefs.copyWith(shelf: s)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(EncoreSpace.grid, 0, EncoreSpace.grid * 2, EncoreSpace.grid),
          child: Row(
            children: [
              // Item 2: the order is its own menu, named by what it is.
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: sortable
                      ? PopupMenuButton<SortChoice>(
                  tooltip: 'Sort',
                  initialValue: sort,
                  onSelected: (c) => set(prefs.shelf == Shelf.songs ? prefs.copyWith(songSort: c) : prefs.copyWith(albumSort: c)),
                  itemBuilder: (context) => [
                    for (final c in SortChoice.values)
                      if (prefs.shelf == Shelf.songs ? c.songs != null : c.albums != null)
                        CheckedPopupMenuItem(value: c, checked: c == sort, child: Text(c.label)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            sort.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.expand_more_rounded, size: 18, color: scheme.onSurfaceVariant),
                      ],
                    ),
                  ),
                )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          child: Text(_shelfLabels[prefs.shelf]!, style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
                        ),
                ),
              ),
              // Item 3: grid or list, a compact connected pair.
              if (prefs.shelf == Shelf.albums)
                ChoiceGroup<bool>(
                  height: 36,
                  options: const [(true, 'Grid'), (false, 'List')],
                  selected: prefs.grid,
                  onSelect: (g) => set(prefs.copyWith(grid: g)),
                ),
            ],
          ),
        ),
        const SyncRow(),
        Expanded(
          child: switch (prefs.shelf) {
            Shelf.albums => AlbumsView(key: ValueKey('albums-${prefs.albumSort}-${prefs.grid}-$generation'), sort: prefs.albumSort.albums!, grid: prefs.grid),
            Shelf.playlists => _PlaylistsView(key: ValueKey('playlists-$generation-${ref.watch(playlistsProvider)}')),
            Shelf.artists => _ArtistsView(key: ValueKey('artists-$generation')),
            Shelf.genres => _GenresView(key: ValueKey('genres-$generation')),
            Shelf.downloaded => _DownloadedView(onBrowse: () => set(prefs.copyWith(shelf: Shelf.albums))),
            Shelf.songs => _SongsView(
                key: ValueKey('songs-${prefs.songSort}-$generation'),
                sort: prefs.songSort.songs!,
                // A click on a column's name picks the order, as the Sort menu does.
                onSort: (column) => set(prefs.copyWith(
                      songSort: switch (column) {
                        SongColumn.title when prefs.songSort != SortChoice.title => SortChoice.title,
                        SongColumn.album when prefs.songSort != SortChoice.album => SortChoice.album,
                        _ => SortChoice.recentlyAdded,
                      },
                    )),
              ),
          },
        ),
      ],
    );
  }
}

/// The empty shelves (board 20), in the Android app's words.
Widget _empty(String what) => EmptyState(
      'Nothing here yet',
      what == 'playlists' ? 'Playlists from your server appear here.' : '${what[0].toUpperCase()}${what.substring(1)} appear once your library has synced.',
    );

/// Albums as a grid of covers or a list, paged from `albums(sort, offset, limit)`.
class AlbumsView extends ConsumerStatefulWidget {
  const AlbumsView({required this.sort, required this.grid, super.key});

  final AlbumSort sort;
  final bool grid;

  @override
  ConsumerState<AlbumsView> createState() => _AlbumsViewState();
}

class _AlbumsViewState extends ConsumerState<AlbumsView> {
  late final Paged<AlbumSummary> _albums;

  @override
  void initState() {
    super.initState();
    final core = ref.read(coreProvider);
    _albums = Paged((offset, limit) => core.albums(sort: widget.sort, offset: offset, limit: limit));
    _albums.ensure(0);
  }

  void _more(int index) {
    if (index >= _albums.items.length - 20 && !_albums.done) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _albums.ensure(_albums.items.length)) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _albums.items;
    if (items.isEmpty) return _empty('albums');
    if (!widget.grid) {
      return ListView.builder(
        itemCount: items.length,
        itemBuilder: (context, i) {
          _more(i);
          final a = items[i];
          return albumRow(a, () => context.push('/album/${a.id}'));
        },
      );
    }
    return LayoutBuilder(builder: (context, c) {
      final g = EncoreSpace.grid;
      final columns = ((c.maxWidth - g * 4) / 180).floor().clamp(2, 12);
      final tile = (c.maxWidth - g * 4 - (columns - 1) * g * 2) / columns;
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(g * 2, 0, g * 2, g * 2),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: g * 2,
          mainAxisSpacing: g,
          mainAxisExtent: tile + 48,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) {
          _more(i);
          final a = items[i];
          return AlbumTile(album: a, size: tile, onTap: () => context.push('/album/${a.id}'));
        },
      );
    });
  }
}

class _ArtistsView extends ConsumerStatefulWidget {
  const _ArtistsView({super.key});

  @override
  ConsumerState<_ArtistsView> createState() => _ArtistsViewState();
}

class _ArtistsViewState extends ConsumerState<_ArtistsView> {
  late final Paged<ArtistSummary> _artists;

  @override
  void initState() {
    super.initState();
    final core = ref.read(coreProvider);
    _artists = Paged((offset, limit) => core.artists(offset: offset, limit: limit))..ensure(0);
  }

  @override
  Widget build(BuildContext context) {
    final items = _artists.items;
    if (items.isEmpty) return _empty('artists');
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (context, i) {
        if (i >= items.length - 20 && !_artists.done) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _artists.ensure(items.length)) setState(() {});
          });
        }
        final a = items[i];
        return artistRow(a, () => context.push('/artist/${a.id}'));
      },
    );
  }
}

/// A genre's page: its name goes in the query, as it may hold any character.
String genrePath(String name) => Uri(path: '/genre', queryParameters: {'name': name}).toString();

class _GenresView extends ConsumerWidget {
  const _GenresView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    final genres = tryRead(core.genres) ?? const <GenreSummary>[];
    if (genres.isEmpty) {
      return const EmptyState('Nothing here yet', 'Genres appear when your songs are tagged with them.');
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: genres.length,
      itemBuilder: (context, i) {
        final genre = genres[i];
        return EncoreRow(
          title: genre.name,
          subtitle: songsCount(genre.songCount),
          leading: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(8)),
            child: Icon(Icons.library_music_outlined, color: scheme.onSecondaryContainer),
          ),
          onTap: () => unawaited(context.push(genrePath(genre.name))),
        );
      },
    );
  }
}

/// What is saved on this computer, the newest first; managing it is on Downloads.
class _DownloadedView extends ConsumerWidget {
  const _DownloadedView({required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read again as downloads come and go.
    ref.watch(downloadsProvider);
    final core = ref.watch(coreProvider);
    final items = [...?tryRead(core.downloadsOverview)?.items]..sort((a, b) => b.addedUtcMs.compareTo(a.addedUtcMs));
    if (items.isEmpty) {
      return ListView(
        children: [
          EmptyState(
            'Nothing downloaded yet',
            'Download an album or playlist to play it without a connection.',
            action: FilledButton.tonal(onPressed: onBrowse, child: const Text('Browse albums')),
          ),
        ],
      );
    }
    final player = ref.watch(playerProvider);
    Widget rowFor(DownloadedItem item) {
      final target = item.target;
      final song = target.kind == DownloadKind.song ? tryRead(() => core.song(songId: target.id)) : null;
      final VoidCallback open = switch (target.kind) {
        DownloadKind.album => () => unawaited(context.push('/album/${target.id}')),
        DownloadKind.playlist => () => unawaited(context.push('/playlist/${target.id}')),
        DownloadKind.mix when target.mixId != null => () => unawaited(context.push(mixPath(target.mixId!))),
        DownloadKind.likedSongs => () => unawaited(context.push('/liked')),
        DownloadKind.song when song != null => () => player.playSongs([song], 0, StartedFrom.other),
        _ => () => unawaited(context.push('/downloads')),
      };
      return EncoreRow(
        key: ValueKey('saved-${target.kind.name}-${target.id}-${target.mixId}'),
        title: item.title,
        subtitle: itemWords(item),
        leading: switch (target.kind) {
          DownloadKind.album => Artwork(of: ArtworkOf.album, id: target.id, size: 48, radius: 8),
          DownloadKind.playlist => Artwork(of: ArtworkOf.playlist, id: target.id, size: 48, radius: 8),
          DownloadKind.song => Artwork(of: ArtworkOf.song, id: target.id, size: 48, radius: 8),
          DownloadKind.likedSongs => const LikedCover(size: 48),
          _ => const Icon(Icons.download_done_rounded, size: 32),
        },
        onTap: open,
      );
    }

    return ListView(
      key: const Key('downloaded-shelf'),
      children: [
        for (final item in items) rowFor(item),
        EncoreRow(
          title: 'Manage downloads',
          leading: const SizedBox(width: 48, child: Icon(Icons.tune_rounded)),
          onTap: () => unawaited(context.push('/downloads')),
        ),
      ],
    );
  }
}

class _PlaylistsView extends ConsumerStatefulWidget {
  const _PlaylistsView({super.key});

  @override
  ConsumerState<_PlaylistsView> createState() => _PlaylistsViewState();
}

class _PlaylistsViewState extends ConsumerState<_PlaylistsView> {
  late final Paged<PlaylistSummary> _lists;

  @override
  void initState() {
    super.initState();
    final core = ref.read(coreProvider);
    _lists = Paged((offset, limit) => core.playlists(offset: offset, limit: limit))..ensure(0);
  }

  @override
  Widget build(BuildContext context) {
    final items = _lists.items;
    final liked = DropZone(
      place: DropPlace.liked,
      child: EncoreRow(
        title: 'Liked Songs',
        subtitle: "Every song you've liked",
        leading: const LikedCover(size: 48),
        onTap: () => context.push('/liked'),
      ),
    );
    return ListView.builder(
      itemCount: items.length + 1 + (items.isEmpty ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == 0) return liked;
        if (items.isEmpty) return _empty('playlists');
        final i = index - 1;
        if (i >= items.length - 20 && !_lists.done) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _lists.ensure(items.length)) setState(() {});
          });
        }
        final p = items[i];
        return playlistRow(p, () => context.push('/playlist/${p.id}'));
      },
    );
  }
}

class _SongsView extends ConsumerStatefulWidget {
  const _SongsView({required this.sort, required this.onSort, super.key});

  final SongSort sort;
  final void Function(SongColumn column) onSort;

  @override
  ConsumerState<_SongsView> createState() => _SongsViewState();
}

class _SongsViewState extends ConsumerState<_SongsView> {
  late final Paged<Song> _songs;

  @override
  void initState() {
    super.initState();
    final core = ref.read(coreProvider);
    _songs = Paged((offset, limit) => core.songs(sort: widget.sort, offset: offset, limit: limit))..ensure(0);
  }

  void _more() {
    if (!_songs.done && _songs.ensure(_songs.items.length)) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final items = _songs.items;
    if (items.isEmpty) return _empty('songs');
    return SongScroll(
      slivers: [
        SongList(
          rows: [for (final s in items) ListedSong(s.id, s)],
          // The songs loaded so far play from this one, as on Android.
          onPlay: (songs, i) => player.playSongs(songs, i, StartedFrom.songs),
          numbered: false,
          sortable: const {SongColumn.number, SongColumn.title, SongColumn.album},
          sorting: switch (widget.sort) {
            SongSort.title => (column: SongColumn.title, ascending: true),
            SongSort.album => (column: SongColumn.album, ascending: true),
            _ => null,
          },
          onSort: widget.onSort,
          onNearEnd: _more,
        ),
      ],
    );
  }
}
