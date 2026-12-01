import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/downloads.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'collection_rows.dart';
import 'components.dart';
import 'library_screen.dart';
import 'material.dart';
import 'mix_page.dart' show mixPath;
import 'player_pane.dart';
import 'settings/common.dart' show tryRead;
import 'shortcuts.dart';

/// The query, kept while the window resizes or the tab changes.
class SearchQuery extends Notifier<String> {
  @override
  String build() => '';

  void set(String q) => state = q;
}

final searchQueryProvider = NotifierProvider<SearchQuery, String>(SearchQuery.new);

/// Board 07's scopes: everything, or what plays without a connection.
class SearchDownloaded extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool only) => state = only;
}

final searchDownloadedProvider = NotifierProvider<SearchDownloaded, bool>(SearchDownloaded.new);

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
    final downloaded = ref.watch(searchDownloadedProvider);
    if (downloaded) ref.watch(downloadsProvider);
    SearchResults? results;
    if (q.isNotEmpty) {
      try {
        results = downloaded ? core.searchDownloaded(query: q) : core.search(query: q);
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
        Padding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ChoiceGroup<bool>(
              key: const Key('search-scope'),
              height: 36,
              options: const [(false, 'All'), (true, 'Downloaded')],
              selected: downloaded,
              onSelect: ref.read(searchDownloadedProvider.notifier).set,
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
                  ? ListView(children: [
                      downloaded
                          // Board 20, item 6: every source, when only downloads were searched.
                          ? EmptyState(
                              'Nothing downloaded matches “$q”',
                              'Downloads are only part of your library.',
                              action: FilledButton.tonal(
                                onPressed: () => ref.read(searchDownloadedProvider.notifier).set(false),
                                child: const Text('Search all'),
                              ),
                            )
                          : EmptyState('Nothing matches “$q”', 'Check the spelling, or try fewer words.'),
                    ])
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
    // From how the songs sound (sound analysis); empty until enough are analysed.
    ref.watch(soundProvider.select((s) => (s?.analysed ?? 0) ~/ 50));
    final moods = tryRead(core.moods) ?? const <MoodTile>[];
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
        if (moods.isNotEmpty) ...[
          const SectionTitle('Browse by mood'),
          Padding(
            padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 2, 0, EncoreSpace.grid * 2, EncoreSpace.grid),
            child: Text(
              'Made from how your songs sound, not from their tags.',
              style: type.body.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 2, 0, EncoreSpace.grid * 2, EncoreSpace.grid * 2),
            child: Wrap(
              spacing: EncoreSpace.grid,
              runSpacing: EncoreSpace.grid,
              children: [
                for (final (i, m) in moods.indexed)
                  _MoodTile(
                    m,
                    colours: [
                      (scheme.primaryContainer, scheme.onPrimaryContainer),
                      (scheme.secondaryContainer, scheme.onSecondaryContainer),
                      (scheme.tertiaryContainer, scheme.onTertiaryContainer),
                      (scheme.surfaceContainerHighest, scheme.onSurface),
                    ][i % 4],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// A mood opens its mix.
class _MoodTile extends StatelessWidget {
  const _MoodTile(this.mood, {required this.colours});

  final MoodTile mood;
  final (Color, Color) colours;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final (background, foreground) = colours;
    return SizedBox(
      width: 200,
      height: 96,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(EncoreSpace.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(context.push(mixPath(mood.mixId))),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  mood.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.listRowTitle.copyWith(color: foreground),
                ),
                Text(songsCount(mood.songCount), style: type.caption.copyWith(color: foreground)),
              ],
            ),
          ),
        ),
      ),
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

    return PlayerSelect<int?>(
      player: player,
      select: (state) => state.current?.song.id,
      builder: (context, playingId) {
        return ListView(
          padding: EdgeInsets.only(bottom: EncoreSpace.grid * 2),
          children: [
            if (top != null) ...[
              const SectionTitle('Top result'),
              switch (top.kind) {
                ResultKind.song when top.song != null =>
                  SongRow(song: top.song!, playing: top.song!.id == playingId, onTap: () => playSong(top.song!, results.songs.isEmpty ? [top.song!] : results.songs)),
                ResultKind.album when top.album != null => albumRow(
                    top.album!,
                    () => context.push('/album/${top.album!.id}'),
                    subtitle: 'Album · ${top.album!.artist}',
                  ),
                ResultKind.artist when top.artist != null =>
                  artistRow(top.artist!, () => context.push('/artist/${top.artist!.id}'), subtitle: 'Artist'),
                ResultKind.playlist when top.playlist != null =>
                  playlistRow(top.playlist!, () => context.push('/playlist/${top.playlist!.id}'), subtitle: 'Playlist'),
                _ => const SizedBox.shrink(),
              },
            ],
            if (results.songs.isNotEmpty || results.lyrics.isNotEmpty) ...[
              const SectionTitle('Songs'),
              for (final s in results.songs) SongRow(song: s, playing: s.id == playingId, onTap: () => playSong(s, results.songs)),
              // Songs found by a line of their lyrics, the line under the title.
              for (final m in results.lyrics)
                SongRow(
                  song: m.song,
                  playing: m.song.id == playingId,
                  subtitle: '“${m.line}”',
                  // It opens the lyrics at the line that was found.
                  onTap: () {
                    player.playSongs([m.song], 0, StartedFrom.search, startMs: m.startMs ?? 0);
                    ref.read(paneTabProvider.notifier).show(PaneTab.lyrics);
                    unawaited(context.push('/now-playing'));
                  },
                ),
            ],
            if (results.albums.isNotEmpty) ...[
              const SectionTitle('Albums'),
              for (final a in results.albums)
                albumRow(a, () => context.push('/album/${a.id}')),
            ],
            if (results.artists.isNotEmpty) ...[
              const SectionTitle('Artists'),
              for (final a in results.artists)
                artistRow(a, () => context.push('/artist/${a.id}')),
            ],
            if (results.playlists.isNotEmpty) ...[
              const SectionTitle('Playlists'),
              for (final p in results.playlists)
                playlistRow(p, () => context.push('/playlist/${p.id}'), subtitle: songsCount(p.songCount)),
            ],
          ],
        );
      },
    );
  }
}
