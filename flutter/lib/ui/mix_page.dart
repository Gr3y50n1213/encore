import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/downloads.dart';
import '../library/actions.dart';
import '../library/share.dart';
import '../theme/encore_theme.dart';
import 'box_select.dart';
import 'collection_pages.dart';
import 'components.dart';
import 'dialogs.dart';
import 'home_screen.dart';
import 'material.dart';
import 'menus.dart';
import 'song_list.dart';
import 'toast.dart';

/// The songs of a mix, or nothing when it is gone.
List<Song> mixSongs(Encore core, String mixId) {
  try {
    return [for (final s in core.mix(mixId: mixId).songs) s.song];
  } on ApiError {
    return const [];
  }
}

/// A mix's menu (boards 15 and 23). What changes a mix is this computer's, and the
/// shelves read themselves again.
List<MenuAction> mixActions(BuildContext context, WidgetRef ref, MixSummary mix, {bool onPage = false}) {
  final host = Navigator.of(context, rootNavigator: true).context;
  final router = GoRouter.of(context);
  final core = ref.read(coreProvider);
  final player = ref.read(playerProvider);
  final actions = ref.read(actionsProvider);
  final toast = ref.read(toastProvider);
  final sync = ref.read(syncProvider.notifier);
  final playlists = ref.read(playlistsProvider.notifier);
  final downloads = ref.read(downloadsProvider.notifier);
  final target = DownloadTarget(kind: DownloadKind.mix, id: 0, mixId: mix.mixId);
  final downloaded = ref.read(downloadsProvider).item(target) != null;
  final capsule = mix.kind == MixKind.capsule;
  List<Song> songs() => mixSongs(core, mix.mixId);

  bool change(void Function() call, [String? done]) {
    try {
      call();
    } on ApiError catch (e) {
      toast.show(e.message);
      return false;
    }
    sync.changed();
    if (done != null) toast.show(done);
    return true;
  }

  return [
    MenuAction('Play', () => player.playMix(mix.mixId)),
    MenuAction('Shuffle', () => player.playSongs(songs(), 0, StartedFrom.mix, contextId: mix.mixId, shuffle: true)),
    MenuAction('Smart shuffle', () => player.smartShuffle(songs(), StartedFrom.mix, contextId: mix.mixId), icon: smartShuffleIcon),
    MenuAction('Play next', () => actions.playNext(songs())),
    MenuAction('Add to queue', () => actions.addToQueue(songs())),
    if (!onPage) MenuAction('Open mix', () => unawaited(router.push(mixPath(mix.mixId)))),
    MenuAction('Share', () => actions.share(shareListText(mix.title, songs()))),
    MenuAction(
      downloaded ? 'Remove download' : 'Download',
      () {
        if (!downloaded && !ref.read(downloadsProvider).online) {
          toast.show("Download when you're back online");
          return;
        }
        final problem = downloaded ? downloads.remove(target) : downloads.add(target);
        toast.show(problem ?? (downloaded ? 'Download removed' : 'Downloading ${mix.title}'));
      },
    ),
    MenuAction(
      mix.pinned ? 'Unpin' : 'Pin',
      () => change(() => core.pinMix(mixId: mix.mixId, pinned: !mix.pinned), mix.pinned ? 'Unpinned' : 'Pinned'),
    ),
    MenuAction('Rename mix', () async {
      final name = await askName(host, title: 'Rename mix', start: mix.title, yes: 'Rename');
      if (name != null) change(() => core.renameMix(mixId: mix.mixId, title: name));
    }),
    if (!capsule)
      MenuAction('Regenerate this mix', () => change(() => core.refreshMix(mixId: mix.mixId), 'New songs in this mix')),
    MenuAction('Save as playlist', () {
      if (change(() => core.saveMixAsPlaylist(mixId: mix.mixId), 'Saved as a playlist')) playlists.bump();
    }),
    if (!capsule)
      MenuAction(
        'Hide this mix',
        () {
          if (change(() => core.hideMix(mixId: mix.mixId), 'Hidden from today’s mixes') && onPage) router.go('/mixes');
        },
        destructive: true,
      ),
  ];
}

String mixPath(String mixId) => '/mix/${Uri.encodeComponent(mixId)}';

/// Board 15: a mix, why each song is in it, and what to do with it.
class MixDetailPage extends ConsumerWidget {
  const MixDetailPage({required this.mixId, super.key});

  final String mixId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final core = ref.watch(coreProvider);
    ref.watch(syncProvider.select((s) => s.generation));
    final MixPage page;
    try {
      page = core.mix(mixId: mixId);
    } on ApiError {
      return const MissingPage("This mix isn't here any more", 'A new set of mixes replaced it.');
    }
    final mix = page.summary;
    final songs = [for (final s in page.songs) s.song];
    final player = ref.watch(playerProvider);
    final length = songs.fold(0, (ms, s) => ms + s.durationMs);
    final fresh = page.songs.where((s) => s.newToYou).length;
    void play(List<Song> shown, int i, {bool shuffle = false}) =>
        player.playSongs(shown, i, StartedFrom.mix, contextId: mix.mixId, shuffle: shuffle);
    final size = collectionCoverSize(context);
    return SongScroll(
      storageKey: PageStorageKey('mix-$mixId'),
      slivers: [
        SliverToBoxAdapter(
            child: CollectionHeader(
          tint: CollectionTint.of(context, null),
          cover: Mosaic(songIds: [for (final id in mix.coverSongIds) id.toInt()], size: size),
          more: (context) => mixActions(context, ref, mix, onPage: true),
          title: mix.title,
          subtitle: mix.subtitle,
          meta: [
            songsCount(songs.length),
            formatLength(length),
            if (fresh > 0) '$fresh new to you',
            if (mix.pinned) 'Pinned',
          ].join(' · '),
          onPlay: songs.isEmpty ? null : () => play(songs, 0),
          onShuffle: songs.isEmpty ? null : () => play(songs, 0, shuffle: true),
        )),
        SliverToBoxAdapter(child: Padding(
          padding: EdgeInsets.symmetric(horizontal: EncoreSpace.grid * 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: songs.isEmpty
                  ? null
                  : () => player.smartShuffle(songs, StartedFrom.mix, contextId: mix.mixId),
              icon: const Icon(smartShuffleIcon),
              label: const Text('Smart shuffle'),
            ),
          ),
        )),
        SongList(
          rows: [for (final s in songs) ListedSong(s.id, s)],
          onPlay: play,
          numbered: false,
          place: SongPlace(chosenByApp: true, mixId: mix.mixId),
        ),
      ],
    );
  }
}
