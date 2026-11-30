import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'library_screen.dart';
import 'material.dart';
import 'shortcuts.dart';

/// The query, kept while the window resizes or the tab changes.
class SearchQuery extends Notifier<String> {
  @override
  String build() => '';

  void set(String q) => state = q;
}

final searchQueryProvider = NotifierProvider<SearchQuery, String>(SearchQuery.new);

/// Board 07: results as you type (`search`, synchronous, under 50 ms), recent
/// searches and Browse when the field is empty.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _field = TextEditingController(text: ref.read(searchQueryProvider));
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(String q) {
    ref.read(searchQueryProvider.notifier).set(q);
  }

  @override
  Widget build(BuildContext context) {
    final core = ref.watch(coreProvider);
    final query = ref.watch(searchQueryProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    ref.listen(searchAskedProvider, (_, _) => _focus.requestFocus());
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final compact = SizeClass.of(context) == SizeClass.compact;
    final q = query.trim();
    SearchResults? results;
    if (q.isNotEmpty) {
      try {
        results = core.search(query: q);
      } on ApiError {
        results = null;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageTitleRow(title: 'Search', showProfile: compact),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
          child: TextField(
            key: const Key('search-field'),
            controller: _field,
            focusNode: _focus,
            onChanged: _set,
            onSubmitted: (v) {
              // The return key saves the search (CORE-API add_recent_search).
              if (v.trim().isEmpty) return;
              try {
                core.addRecentSearch(query: v.trim());
              } on ApiError {
                // Guest mode and the like keep nothing.
              }
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Songs, albums, artists, lyrics',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      onPressed: () {
                        _field.clear();
                        _set('');
                        _focus.requestFocus();
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: scheme.surfaceContainerHigh,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
            ),
          ),
        ),
        SizedBox(height: EncoreSpace.grid),
        Expanded(
          child: q.isEmpty
              ? _Start(onPick: (s) {
                  _field.text = s;
                  _set(s);
                })
              : (results == null || _isEmpty(results))
                  ? ListView(children: [EmptyState('Nothing matches “$q”', 'Check the spelling, or try fewer words.')])
                  : _Results(results: results, type: type, scheme: scheme),
        ),
      ],
    );
  }

  static bool _isEmpty(SearchResults r) =>
      r.top == null && r.songs.isEmpty && r.albums.isEmpty && r.artists.isEmpty && r.playlists.isEmpty && r.lyrics.isEmpty;
}

/// The empty field: recent searches, then Browse.
class _Start extends ConsumerStatefulWidget {
  const _Start({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  ConsumerState<_Start> createState() => _StartState();
}

class _StartState extends ConsumerState<_Start> {
  @override
  Widget build(BuildContext context) {
    final core = ref.watch(coreProvider);
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    List<String> recent;
    try {
      recent = core.recentSearches();
    } on ApiError {
      recent = const [];
    }
    void library(Shelf shelf) {
      final prefs = ref.read(libraryPrefsProvider);
      ref.read(libraryPrefsProvider.notifier).set(prefs.copyWith(shelf: shelf, albumSort: SortChoice.recentlyAdded));
      context.go('/library');
    }

    final browse = <(String, Color, Color, VoidCallback)>[
      ('Shuffle all', scheme.primaryContainer, scheme.onPrimaryContainer, () {
        try {
          final songs = core.songs(sort: SongSort.title, offset: 0, limit: 500);
          player.playSongs(songs, 0, StartedFrom.songs, shuffle: true);
        } on ApiError {
          // Nothing synced yet.
        }
      }),
      ('Recently added', scheme.secondaryContainer, scheme.onSecondaryContainer, () => library(Shelf.albums)),
      ('Playlists', scheme.secondaryContainer, scheme.onSecondaryContainer, () => library(Shelf.playlists)),
      ('Artists', scheme.tertiaryContainer, scheme.onTertiaryContainer, () => library(Shelf.artists)),
    ];
    return ListView(
      children: [
        if (recent.isNotEmpty) ...[
          Row(
            children: [
              const Expanded(child: SectionTitle('Recent searches')),
              Padding(
                padding: EdgeInsets.only(right: EncoreSpace.grid, top: EncoreSpace.grid * 2),
                child: TextButton(
                  onPressed: () {
                    core.clearRecentSearches();
                    setState(() {});
                  },
                  child: const Text('Clear all'),
                ),
              ),
            ],
          ),
          for (final r in recent)
            EncoreRow(
              title: r,
              leading: Icon(Icons.history_rounded, color: scheme.onSurfaceVariant),
              onTap: () => widget.onPick(r),
              trailing: TextButton(
                onPressed: () {
                  core.removeRecentSearch(query: r);
                  setState(() {});
                },
                child: Text('Remove', style: type.caption),
              ),
            ),
        ],
        const SectionTitle('Browse'),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
          child: Wrap(
            spacing: EncoreSpace.grid,
            runSpacing: EncoreSpace.grid,
            children: [
              for (final (label, background, foreground, onTap) in browse)
                SizedBox(
                  width: 200,
                  height: 88,
                  child: Material(
                    color: background,
                    borderRadius: BorderRadius.circular(EncoreSpace.card),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onTap,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Text(label, style: type.sectionHeader.copyWith(color: foreground)),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.results, required this.type, required this.scheme});

  final SearchResults results;
  final EncoreType type;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final top = results.top;
    void playSong(Song song, List<Song> list) {
      final i = list.indexWhere((s) => s.id == song.id);
      player.playSongs(list, i < 0 ? 0 : i, StartedFrom.search);
    }

    return ValueListenableBuilder<PlaybackState>(
      valueListenable: player.state,
      builder: (context, state, _) {
        final playingId = state.current?.song.id;
        return ListView(
          padding: EdgeInsets.only(bottom: EncoreSpace.grid * 2),
          children: [
            if (top != null) ...[
              const SectionTitle('Top result'),
              switch (top.kind) {
                ResultKind.song when top.song != null =>
                  SongRow(song: top.song!, playing: top.song!.id == playingId, onTap: () => playSong(top.song!, results.songs.isEmpty ? [top.song!] : results.songs)),
                ResultKind.album when top.album != null => EncoreRow(
                    title: top.album!.title,
                    subtitle: 'Album · ${top.album!.artist}',
                    leading: Artwork(of: ArtworkOf.album, id: top.album!.id, size: 48, radius: 8, hasArtwork: top.album!.hasArtwork),
                    onTap: () => context.push('/album/${top.album!.id}'),
                  ),
                ResultKind.artist when top.artist != null => EncoreRow(
                    title: top.artist!.name,
                    subtitle: 'Artist',
                    leading: Artwork(of: ArtworkOf.artist, id: top.artist!.id, size: 48, round: true),
                    onTap: () => context.push('/artist/${top.artist!.id}'),
                  ),
                ResultKind.playlist when top.playlist != null => EncoreRow(
                    title: top.playlist!.name,
                    subtitle: 'Playlist',
                    leading: Artwork(of: ArtworkOf.playlist, id: top.playlist!.id, size: 48, radius: 8),
                    onTap: () => context.push('/playlist/${top.playlist!.id}'),
                  ),
                _ => const SizedBox.shrink(),
              },
            ],
            if (results.songs.isNotEmpty || results.lyrics.isNotEmpty) ...[
              const SectionTitle('Songs'),
              for (final s in results.songs) SongRow(song: s, playing: s.id == playingId, onTap: () => playSong(s, results.songs)),
              // Songs found by a line of their lyrics, the line under the title.
              for (final m in results.lyrics)
                SongRow(song: m.song, playing: m.song.id == playingId, subtitle: '“${m.line}”', onTap: () => playSong(m.song, [m.song])),
            ],
            if (results.albums.isNotEmpty) ...[
              const SectionTitle('Albums'),
              for (final a in results.albums)
                EncoreRow(
                  title: a.title,
                  subtitle: a.artist,
                  leading: Artwork(of: ArtworkOf.album, id: a.id, size: 48, radius: 8, hasArtwork: a.hasArtwork),
                  onTap: () => context.push('/album/${a.id}'),
                ),
            ],
            if (results.artists.isNotEmpty) ...[
              const SectionTitle('Artists'),
              for (final a in results.artists)
                EncoreRow(
                  title: a.name,
                  subtitle: a.albumCount == 1 ? '1 album' : '${a.albumCount} albums',
                  leading: Artwork(of: ArtworkOf.artist, id: a.id, size: 48, round: true),
                  onTap: () => context.push('/artist/${a.id}'),
                ),
            ],
            if (results.playlists.isNotEmpty) ...[
              const SectionTitle('Playlists'),
              for (final p in results.playlists)
                EncoreRow(
                  title: p.name,
                  subtitle: songsCount(p.songCount),
                  leading: Artwork(of: ArtworkOf.playlist, id: p.id, size: 48, radius: 8),
                  onTap: () => context.push('/playlist/${p.id}'),
                ),
            ],
          ],
        );
      },
    );
  }
}
