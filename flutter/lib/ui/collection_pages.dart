import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'material.dart';

/// An album's colours (`album_palette`), made once per cover.
final albumPaletteProvider = FutureProvider.autoDispose.family<ArtworkPalette?, int>(
  (ref, id) => ref.watch(coreProvider).albumPalette(albumId: id),
);

final playlistPaletteProvider = FutureProvider.autoDispose.family<ArtworkPalette?, int>(
  (ref, id) => ref.watch(coreProvider).playlistPalette(playlistId: id),
);

/// Board 04, album and playlist pages: the cover sits on one tint taken from the
/// palette, fading to the page. No palette: the profile accent's tonal surface.
class _Tint {
  const _Tint(this.field, this.content, this.secondary);

  final Color field;
  final Color content;
  final Color secondary;

  static _Tint of(BuildContext context, ArtworkPalette? palette) {
    final scheme = Theme.of(context).colorScheme;
    if (palette == null || palette.stops.isEmpty) {
      return _Tint(scheme.surfaceContainerHigh, scheme.onSurface, scheme.onSurfaceVariant);
    }
    final text = paletteColor(palette.text);
    return _Tint(paletteColor(palette.stops.first), text, text.withValues(alpha: 0.78));
  }
}

/// The header every collection page shares: back, cover, title, a line, Play and
/// Shuffle as a connected pair (board 08).
class _Header extends StatelessWidget {
  const _Header({
    required this.tint,
    required this.cover,
    required this.title,
    this.subtitle,
    this.onSubtitle,
    required this.meta,
    this.onPlay,
    this.onShuffle,
  });

  final _Tint tint;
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
        Row(
          mainAxisSize: MainAxisSize.min,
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
            const SizedBox(width: 2),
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
          IconButton(
            tooltip: 'Back',
            onPressed: () => context.canPop() ? context.pop() : context.go('/library'),
            icon: Icon(Icons.arrow_back_rounded, color: tint.content),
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

/// A song list for a page: a table on wide windows (number, title, artist, time)
/// and rows on narrow ones (board 30, item 3).
class _SongList extends ConsumerWidget {
  const _SongList({required this.songs, required this.onPlay, this.numbered = true, this.discs = false});

  final List<Song> songs;
  final void Function(int index) onPlay;
  final bool numbered;
  final bool discs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final wide = SizeClass.of(context) != SizeClass.compact;
    final manyDiscs = discs && songs.map((s) => s.discNumber ?? 1).toSet().length > 1;
    return ValueListenableBuilder<PlaybackState>(
      valueListenable: player.state,
      builder: (context, state, _) {
        final children = <Widget>[];
        if (wide) {
          children.add(Padding(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 4),
            child: DefaultTextStyle(
              style: type.tableHeader.copyWith(color: scheme.onSurfaceVariant),
              child: const Row(
                children: [
                  SizedBox(width: 40, child: Text('#')),
                  Expanded(flex: 4, child: Text('Title')),
                  Expanded(flex: 3, child: Text('Artist')),
                  SizedBox(width: 56, child: Text('Time', textAlign: TextAlign.end)),
                  SizedBox(width: 48),
                ],
              ),
            ),
          ));
        }
        int? disc;
        for (var i = 0; i < songs.length; i++) {
          final s = songs[i];
          if (manyDiscs && s.discNumber != disc) {
            disc = s.discNumber;
            children.add(Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Semantics(header: true, child: Text('Disc ${disc ?? 1}', style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant))),
            ));
          }
          final playing = state.current?.song.id == s.id;
          final number = numbered ? (s.trackNumber ?? i + 1) : i + 1;
          children.add(wide
              ? SongContextMenu(song: s, child: _TableRow(song: s, number: number, playing: playing, onTap: () => onPlay(i)))
              : SongRow(song: s, number: numbered ? number : null, playing: playing, onTap: () => onPlay(i)));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      },
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.song, required this.number, required this.playing, required this.onTap});

  final Song song;
  final int number;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final on = playing ? scheme.onSecondaryContainer : scheme.onSurface;
    final soft = playing ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: playing ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 0, 2),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  child: playing
                      ? Icon(Icons.graphic_eq_rounded, size: 18, color: scheme.primary)
                      : Text('$number', style: type.body.copyWith(color: soft)),
                ),
                Expanded(flex: 4, child: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.songRowTitle.copyWith(color: on))),
                Expanded(flex: 3, child: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.body.copyWith(color: soft))),
                SizedBox(width: 56, child: Text(formatTime(song.durationMs), textAlign: TextAlign.end, style: type.body.copyWith(color: soft))),
                SongMenuButton(song: song),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

double _coverSize(BuildContext context) => switch (SizeClass.of(context)) {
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
      return const _Missing("This album isn't in your library", 'It may have been removed from the server.');
    }
    final album = detail.album;
    final palette = ref.watch(albumPaletteProvider(albumId)).value;
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final artistId = _artistIdFor(core, album.artist);
    void play(int i, {bool shuffle = false}) =>
        player.playSongs(detail.songs, i, StartedFrom.album, contextId: '${album.id}', shuffle: shuffle);
    return ListView(
      key: PageStorageKey('album-$albumId'),
      padding: EdgeInsets.only(bottom: EncoreSpace.grid * 2),
      children: [
        _Header(
          tint: _Tint.of(context, palette),
          cover: Artwork(of: ArtworkOf.album, id: album.id, size: _coverSize(context), radius: 20, hasArtwork: album.hasArtwork),
          title: album.title,
          subtitle: album.artist,
          onSubtitle: artistId == null ? null : () => context.push('/artist/$artistId'),
          meta: [if (album.year != null) '${album.year}', songsCount(album.songCount), formatLength(album.durationMs)].join(' · '),
          onPlay: detail.songs.isEmpty ? null : () => play(0),
          onShuffle: detail.songs.isEmpty ? null : () => play(0, shuffle: true),
        ),
        // States: a partial album.
        if (detail.songs.length < album.songCount)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
            child: Text(
              '${detail.songs.length} of ${album.songCount} songs in your library',
              style: type.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        _SongList(songs: detail.songs, onPlay: play, discs: true),
        Padding(
          padding: EdgeInsets.fromLTRB(EncoreSpace.grid * 3, EncoreSpace.grid * 2, EncoreSpace.grid * 3, 0),
          child: Text(
            [if (album.year != null) 'Released ${album.year}', '${songsCount(album.songCount)}, ${formatLength(album.durationMs)}'].join('\n'),
            style: type.caption.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  /// The album's artist page, found by name (the album summary carries no artist ID).
  static int? _artistIdFor(Encore core, String name) {
    try {
      final hit = core.search(query: name).artists.where((a) => a.name == name).firstOrNull;
      return hit?.id;
    } on ApiError {
      return null;
    }
  }
}

/// The artist page: albums newest first, then their songs.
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
      return const _Missing("This artist isn't in your library", 'They may have been removed from the server.');
    }
    final player = ref.watch(playerProvider);
    final n = detail.albums.length;
    void play(int i, {bool shuffle = false}) => player.playSongs(songs, i, StartedFrom.artist, contextId: '$artistId', shuffle: shuffle);
    return ListView(
      key: PageStorageKey('artist-$artistId'),
      padding: EdgeInsets.only(bottom: EncoreSpace.grid * 2),
      children: [
        _Header(
          tint: _Tint.of(context, null),
          cover: Artwork(of: ArtworkOf.artist, id: artistId, size: _coverSize(context) * 0.8, round: true),
          title: detail.artist.name,
          meta: n == 1 ? '1 album' : '$n albums',
          onPlay: songs.isEmpty ? null : () => play(0),
          onShuffle: songs.isEmpty ? null : () => play(0, shuffle: true),
        ),
        if (detail.albums.isNotEmpty) ...[
          const SectionTitle('Albums'),
          SizedBox(
            height: 160 + 52,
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
          ),
        ],
        if (songs.isNotEmpty) ...[
          const SectionTitle('Songs'),
          _SongList(songs: songs, onPlay: play, numbered: false),
        ],
      ],
    );
  }
}

/// A playlist, from the expanded rail or the Playlists shelf.
class PlaylistPage extends ConsumerWidget {
  const PlaylistPage({required this.playlistId, super.key});

  final int playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    final PlaylistDetail detail;
    try {
      detail = core.playlist(playlistId: playlistId);
    } on ApiError {
      return const _Missing("This playlist isn't in your library", 'It may have been removed from the server.');
    }
    final palette = ref.watch(playlistPaletteProvider(playlistId)).value;
    final player = ref.watch(playerProvider);
    // An entry whose song left the library stays listed on Android (board 20); here
    // it is left out until the row for it is drawn in stage D4.
    final songs = [for (final e in detail.entries) ?e.song];
    void play(int i, {bool shuffle = false}) =>
        player.playSongs(songs, i, StartedFrom.playlist, contextId: '$playlistId', shuffle: shuffle);
    return ListView(
      key: PageStorageKey('playlist-$playlistId'),
      padding: EdgeInsets.only(bottom: EncoreSpace.grid * 2),
      children: [
        _Header(
          tint: _Tint.of(context, palette),
          cover: Artwork(of: ArtworkOf.playlist, id: playlistId, size: _coverSize(context), radius: 20),
          title: detail.playlist.name,
          meta: '${songsCount(detail.playlist.songCount)} · ${formatLength(detail.playlist.durationMs)}',
          onPlay: songs.isEmpty ? null : () => play(0),
          onShuffle: songs.isEmpty ? null : () => play(0, shuffle: true),
        ),
        if (detail.entries.isEmpty)
          const EmptyState('This playlist is empty', 'Add songs from their menu, Add to Playlist.')
        else
          _SongList(songs: songs, onPlay: play, numbered: false),
      ],
    );
  }
}

class _Missing extends StatelessWidget {
  const _Missing(this.title, this.line);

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
