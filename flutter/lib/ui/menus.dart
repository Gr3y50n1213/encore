import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/downloads.dart';
import '../library/actions.dart';
import '../library/share.dart';
import '../theme/encore_theme.dart';
import 'dialogs.dart';
import 'material.dart';

/// One line of a menu (board 13). Destructive ones sit apart, in red, last.
class MenuAction {
  const MenuAction(this.label, this.run, {this.destructive = false, this.shortcut, this.icon});

  final String label;
  final VoidCallback run;
  final bool destructive;
  final String? shortcut;
  final IconData? icon;
}

/// Smart shuffle's mark, everywhere it is offered (the Android app's spark).
const smartShuffleIcon = Icons.auto_awesome_rounded;

typedef MenuBuilder = List<MenuAction> Function(BuildContext context);

List<PopupMenuEntry<MenuAction>> _entries(BuildContext context, List<MenuAction> actions) {
  final scheme = Theme.of(context).colorScheme;
  final entries = <PopupMenuEntry<MenuAction>>[];
  var apart = false;
  for (final a in actions) {
    if (a.destructive && !apart) {
      apart = true;
      if (entries.isNotEmpty) entries.add(const PopupMenuDivider());
    }
    entries.add(PopupMenuItem(
      value: a,
      height: 40,
      child: Row(
        children: [
          if (a.icon case final icon?) ...[
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              a.label,
              overflow: TextOverflow.ellipsis,
              style: a.destructive ? TextStyle(color: scheme.error) : null,
            ),
          ),
          if (a.shortcut != null)
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Text(a.shortcut!, style: EncoreType.of(context).caption.copyWith(color: scheme.onSurfaceVariant)),
            ),
        ],
      ),
    ));
  }
  return entries;
}

/// The menu at a point of the window, flipped to stay on it.
Future<void> showActions(BuildContext context, Offset globalPosition, List<MenuAction> actions) async {
  if (actions.isEmpty) return;
  final overlay = Overlay.of(context, rootOverlay: true).context.findRenderObject()! as RenderBox;
  final at = overlay.globalToLocal(globalPosition);
  final chosen = await showMenu<MenuAction>(
    context: context,
    useRootNavigator: true,
    position: RelativeRect.fromLTRB(at.dx, at.dy, overlay.size.width - at.dx, overlay.size.height - at.dy),
    items: _entries(context, actions),
  );
  chosen?.run();
}

/// A right click anywhere on `child`, or the Menu key or Shift+F10 while it has the
/// keyboard, opens its menu. `onEnter` takes Enter from the child's own click.
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({required this.actions, required this.child, this.onEnter, super.key});

  final MenuBuilder actions;
  final Widget child;
  final VoidCallback? onEnter;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        final menu = key == LogicalKeyboardKey.contextMenu ||
            (key == LogicalKeyboardKey.f10 && HardwareKeyboard.instance.isShiftPressed);
        if (menu) {
          final box = node.context?.findRenderObject() as RenderBox?;
          if (box == null) return KeyEventResult.ignored;
          unawaited(showActions(context, box.localToGlobal(box.size.center(Offset.zero)), actions(context)));
          return KeyEventResult.handled;
        }
        final enter = key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter;
        // Enter on the row itself, not on a button inside it.
        if (enter && onEnter != null) {
          onEnter!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (details) => unawaited(showActions(context, details.globalPosition, actions(context))),
        child: child,
      ),
    );
  }
}

/// The button that opens the same menu.
class MoreButton extends StatelessWidget {
  const MoreButton({required this.tooltip, required this.actions, this.size = 20, this.color, this.icon, super.key});

  final String tooltip;
  final MenuBuilder actions;
  final double size;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<MenuAction>(
      tooltip: tooltip,
      useRootNavigator: true,
      icon: Icon(icon ?? Icons.more_vert_rounded, size: size, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
      onSelected: (a) => a.run(),
      itemBuilder: (_) => _entries(context, actions(context)),
    );
  }
}

/// What a page already shows of a song, and the lines it adds (board 13).
class SongPlace {
  const SongPlace({
    this.albumId,
    this.artist,
    this.chosenByApp = false,
    this.extras = const [],
    this.mixId,
  });

  /// The mix page the song is on: "Not in this mix" there.
  final String? mixId;

  /// The album page the song is on: no "Go to album" there.
  final int? albumId;

  /// The artist page the song is on.
  final String? artist;
  final bool chosenByApp;

  /// "Remove from playlist", "Remove from queue".
  final List<MenuAction> extras;
}

/// Everything a menu needs that outlives the row it opened from.
class _Doing {
  _Doing(BuildContext context, WidgetRef ref)
      : host = Navigator.of(context, rootNavigator: true).context,
        router = GoRouter.of(context),
        actions = ref.read(actionsProvider),
        core = ref.read(coreProvider);

  final BuildContext host;
  final GoRouter router;
  final LibraryActions actions;
  final Encore core;

  /// A page on top; from a full-screen player, that closes first.
  void open(String path) {
    final top = router.routerDelegate.currentConfiguration;
    final full = top.isNotEmpty && const ['/now-playing', '/lyrics', '/sleep'].contains(top.last.matchedLocation);
    if (full && router.canPop()) router.pop();
    unawaited(router.push(path));
  }
}

/// The artist's page, found by name (songs and albums carry no artist ID).
int? artistIdFor(Encore core, String name) {
  try {
    return core.search(query: name).artists.where((a) => a.name == name).firstOrNull?.id;
  } on ApiError {
    return null;
  }
}

/// A song's menu, or a selection's: the same lines apply to every selected song, with
/// the count in the labels.
List<MenuAction> songActions(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs, {
  SongPlace place = const SongPlace(),
}) {
  if (songs.isEmpty) return place.extras;
  final doing = _Doing(context, ref);
  final actions = doing.actions;
  final one = songs.length == 1 ? songs.single : null;
  final count = one == null ? ' ${songs.length} songs' : '';
  final liked = songs.every((s) => actions.isLiked(s.id));
  final last = actions.lastPlaylist();
  final albumId = one?.albumId;
  final mixId = place.mixId;
  final downloads = ref.read(downloadsProvider.notifier);
  final marks = ref.read(downloadsProvider);
  final targets = [for (final s in songs) DownloadTarget(kind: DownloadKind.song, id: s.id)];
  final kept = targets.every((t) => marks.item(t) != null);
  final artistId = one == null || one.artist == place.artist ? null : artistIdFor(doing.core, one.artist);
  return [
    MenuAction(one == null ? 'Play$count next' : 'Play next', () => actions.playNext(songs)),
    MenuAction(one == null ? 'Add$count to queue' : 'Add to queue', () => actions.addToQueue(songs)),
    if (last != null)
      MenuAction('Add to ${last.name}', () => actions.drop(doing.host, DropPlace.playlist(last.id, last.name), songs)),
    MenuAction(
      last == null ? 'Add to playlist…' : 'Add to another playlist…',
      () => showAddToPlaylist(doing.host, songs),
    ),
    MenuAction(liked ? 'Unlike$count' : 'Like$count', () => actions.setLiked(songs, !liked)),
    if (one != null) MenuAction('Start radio', () => actions.startRadio(RadioSeed.song, one.id, one.title)),
    if (albumId != null && albumId != place.albumId) MenuAction('Go to album', () => doing.open('/album/$albumId')),
    if (artistId != null) MenuAction('Go to artist', () => doing.open('/artist/$artistId')),
    MenuAction('Share$count', () => actions.share(shareSongsText(songs))),
    if (one != null && place.chosenByApp) MenuAction('Why this song', () => showWhyThisSong(doing.host, one)),
    MenuAction(
      kept ? 'Remove download$count' : 'Download$count',
      () => actions.download(targets, remove: kept, downloads: downloads),
    ),
    if (one != null && mixId != null) MenuAction('Not in this mix', () => actions.notInMix(mixId, one)),
    ...place.extras.where((a) => !a.destructive),
    ...place.extras.where((a) => a.destructive),
    if (one != null) MenuAction('Not interested', () => showNotInterested(doing.host, one), destructive: true),
    MenuAction(
      'Remove from library',
      () => actions.removeFromLibrary(doing.host, songs, one?.title ?? '${songs.length} songs'),
      destructive: true,
    ),
  ];
}

/// An album's, an artist's or a playlist's songs.
List<Song> albumSongs(Encore core, int id) => _read(() => core.album(albumId: id).songs);

List<Song> artistSongs(Encore core, int id) => _read(() => core.artistSongs(artistId: id, offset: 0, limit: 500));

List<Song> playlistSongs(Encore core, int id) =>
    _read(() => [for (final e in core.playlist(playlistId: id).entries) ?e.song]);

List<Song> _read(List<Song> Function() read) {
  try {
    return read();
  } on ApiError {
    return const [];
  }
}

List<MenuAction> _collection(
  _Doing doing,
  WidgetRef ref, {
  required List<Song> Function() songs,
  required RadioSeed seed,
  required int id,
  required String name,
  required StartedFrom from,
}) {
  final actions = doing.actions;
  final player = ref.read(playerProvider);
  void play({bool shuffle = false}) => player.playSongs(songs(), 0, from, contextId: '$id', shuffle: shuffle);
  return [
    MenuAction('Play', play),
    MenuAction('Shuffle', () => play(shuffle: true)),
    MenuAction('Play next', () => actions.playNext(songs())),
    MenuAction('Add to queue', () => actions.addToQueue(songs())),
    MenuAction('Add to playlist…', () => showAddToPlaylist(doing.host, songs())),
    MenuAction('Start radio', () => actions.startRadio(seed, id, name)),
    if (from != StartedFrom.artist)
      _downloadLine(
        ref,
        actions,
        DownloadTarget(kind: from == StartedFrom.album ? DownloadKind.album : DownloadKind.playlist, id: id),
      ),
  ];
}

MenuAction _downloadLine(WidgetRef ref, LibraryActions actions, DownloadTarget target) {
  final downloads = ref.read(downloadsProvider.notifier);
  final kept = ref.read(downloadsProvider).item(target) != null;
  return MenuAction(
    kept ? 'Remove download' : 'Download',
    () => actions.download([target], remove: kept, downloads: downloads),
  );
}

List<MenuAction> albumActions(BuildContext context, WidgetRef ref, AlbumSummary album, {bool onPage = false}) {
  final doing = _Doing(context, ref);
  List<Song> songs() => albumSongs(doing.core, album.id);
  final artistId = artistIdFor(doing.core, album.artist);
  return [
    ..._collection(doing, ref,
        songs: songs, seed: RadioSeed.album, id: album.id, name: album.title, from: StartedFrom.album),
    MenuAction('Share', () => doing.actions.share(shareAlbumText(album.title, album.artist, album.year))),
    if (!onPage) MenuAction('Go to album', () => doing.open('/album/${album.id}')),
    if (artistId != null) MenuAction('Go to artist', () => doing.open('/artist/$artistId')),
    MenuAction(
      'Remove from library',
      () => doing.actions.removeFromLibrary(doing.host, songs(), album.title),
      destructive: true,
    ),
  ];
}

List<MenuAction> artistActions(BuildContext context, WidgetRef ref, int id, String name, {bool onPage = false}) {
  final doing = _Doing(context, ref);
  List<Song> songs() => artistSongs(doing.core, id);
  return [
    ..._collection(doing, ref,
        songs: songs, seed: RadioSeed.artist, id: id, name: name, from: StartedFrom.artist),
    MenuAction('Share', () => doing.actions.share(name)),
    if (!onPage) MenuAction('Go to artist', () => doing.open('/artist/$id')),
    MenuAction(
      'Not interested',
      () => doing.actions.notInterestedArtist(name, NotInterestedReason.notMyTaste),
      destructive: true,
    ),
    MenuAction(
      'Remove from library',
      () => doing.actions.removeFromLibrary(doing.host, songs(), name),
      destructive: true,
    ),
  ];
}

List<MenuAction> playlistActions(BuildContext context, WidgetRef ref, PlaylistSummary list, {bool onPage = false}) {
  final doing = _Doing(context, ref);
  List<Song> songs() => playlistSongs(doing.core, list.id);
  return [
    ..._collection(doing, ref,
        songs: songs, seed: RadioSeed.playlist, id: list.id, name: list.name, from: StartedFrom.playlist),
    MenuAction('Share', () => doing.actions.share(shareListText(list.name, songs()))),
    if (!onPage) MenuAction('Open playlist', () => doing.open('/playlist/${list.id}')),
    MenuAction('Rename playlist', () => doing.actions.askRename(doing.host, list)),
    MenuAction(
      'Delete playlist',
      () async {
        final gone = await doing.actions.deletePlaylist(doing.host, list);
        // Its own page has nothing left to show.
        if (gone && onPage) doing.router.go('/library');
      },
      destructive: true,
    ),
  ];
}
