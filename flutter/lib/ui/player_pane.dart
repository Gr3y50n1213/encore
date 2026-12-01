import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import 'components.dart';
import 'lyrics_view.dart';
import 'material.dart';
import 'queue_view.dart';

/// What the pane beside a page or beside Now Playing shows.
enum PaneTab { upNext, lyrics }

class PaneTabs extends Notifier<PaneTab> {
  @override
  PaneTab build() => ref.read(preferencesProvider).lyricsByDefault ? PaneTab.lyrics : PaneTab.upNext;

  void show(PaneTab tab) => state = tab;
}

final paneTabProvider = NotifierProvider<PaneTabs, PaneTab>(PaneTabs.new);

/// Up next or Lyrics (board 30, item 6).
class PlayerPane extends ConsumerWidget {
  const PlayerPane({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(paneTabProvider);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ChoiceGroup<PaneTab>(
                    options: const [(PaneTab.upNext, 'Up next'), (PaneTab.lyrics, 'Lyrics')],
                    selected: tab,
                    onSelect: ref.read(paneTabProvider.notifier).show,
                    height: 36,
                  ),
                ),
              ),
              if (tab == PaneTab.lyrics)
                IconButton(
                  tooltip: 'Full-screen lyrics',
                  onPressed: () => unawaited(context.push('/lyrics')),
                  icon: const Icon(Icons.open_in_full_rounded, size: 20),
                ),
            ],
          ),
        ),
        Expanded(child: tab == PaneTab.upNext ? const QueueView() : const LyricsView()),
      ],
    );
  }
}

/// The heart: filled for a song in Liked Songs.
class LikeButton extends ConsumerWidget {
  const LikeButton({required this.song, super.key});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(likesProvider);
    ref.watch(coreProvider);
    final actions = ref.watch(actionsProvider);
    final liked = actions.isLiked(song.id);
    return IconButton(
      tooltip: liked ? 'Unlike' : 'Like',
      isSelected: liked,
      onPressed: () => actions.setLiked([song], !liked),
      icon: Icon(
        liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: liked ? Theme.of(context).colorScheme.primary : null,
      ),
    );
  }
}
