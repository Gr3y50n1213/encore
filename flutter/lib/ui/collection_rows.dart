import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import 'components.dart';
import 'drag.dart';
import 'material.dart';
import 'menus.dart';

/// An album, artist or playlist as a row: it opens, has its menu (right click and the
/// button), is dragged as its songs, and takes or refuses a drop (board 43).
class _CollectionRow extends ConsumerWidget {
  const _CollectionRow({
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.onTap,
    required this.place,
    required this.art,
    required this.songs,
    required this.menu,
    super.key,
  });

  final String title;
  final String subtitle;
  final Widget leading;
  final VoidCallback onTap;

  /// Where a drop onto it goes; null when it is no target.
  final DropPlace? place;
  final ({ArtworkOf of, int id}) art;
  final List<Song> Function(Encore core) songs;
  final List<MenuAction> Function(BuildContext context, WidgetRef ref) menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    List<MenuAction> actions(BuildContext context) => menu(context, ref);
    final row = DragSource(
      load: () {
        final core = ref.read(coreProvider);
        return DragLoad(songs: () => songs(core), label: title, art: art);
      },
      child: ContextMenuRegion(
        actions: actions,
        child: EncoreRow(
          title: title,
          subtitle: subtitle,
          leading: leading,
          trailing: MoreButton(tooltip: 'More for $title', actions: actions),
          onTap: onTap,
        ),
      ),
    );
    final target = place;
    return target == null ? row : DropZone(place: target, child: row);
  }
}

Widget albumRow(AlbumSummary a, VoidCallback onTap, {String? subtitle, Key? key}) => _CollectionRow(
      key: key,
      title: a.title,
      subtitle: subtitle ?? a.artist,
      leading: Artwork(of: ArtworkOf.album, id: a.id, size: 48, radius: 8, hasArtwork: a.hasArtwork),
      onTap: onTap,
      place: DropPlace.album(a.id, a.title),
      art: (of: ArtworkOf.album, id: a.id),
      songs: (core) => albumSongs(core, a.id),
      menu: (context, ref) => albumActions(context, ref, a),
    );

Widget artistRow(ArtistSummary a, VoidCallback onTap, {String? subtitle}) => _CollectionRow(
      title: a.name,
      subtitle: subtitle ?? (a.albumCount == 1 ? '1 album' : '${a.albumCount} albums'),
      leading: Artwork(of: ArtworkOf.artist, id: a.id, size: 48, round: true),
      onTap: onTap,
      place: null,
      art: (of: ArtworkOf.artist, id: a.id),
      songs: (core) => artistSongs(core, a.id),
      menu: (context, ref) => artistActions(context, ref, a.id, a.name),
    );

Widget playlistRow(PlaylistSummary p, VoidCallback onTap, {String? subtitle}) => _CollectionRow(
      title: p.name,
      subtitle: subtitle ?? '${songsCount(p.songCount)} · ${formatLength(p.durationMs)}',
      leading: Artwork(of: ArtworkOf.playlist, id: p.id, size: 48, radius: 8),
      onTap: onTap,
      place: DropPlace.playlist(p.id, p.name),
      art: (of: ArtworkOf.playlist, id: p.id),
      songs: (core) => playlistSongs(core, p.id),
      menu: (context, ref) => playlistActions(context, ref, p),
    );
