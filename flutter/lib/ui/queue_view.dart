import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'material.dart';

/// The queue (boards 11 and 42): history, the song playing, Up next (drag to
/// reorder, remove) and Autoplay. It fills the Queue page, the pane beside a large
/// window and the side of Now Playing.
class QueueView extends ConsumerWidget {
  const QueueView({this.onBack, super.key});

  /// Shown as a back button when the queue is a page of its own.
  final VoidCallback? onBack;

  /// History shows the last few songs.
  static const historyShown = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    return ValueListenableBuilder<PlaybackState>(
      valueListenable: player.state,
      builder: (context, state, _) => _body(context, player, state),
    );
  }

  Widget _body(BuildContext context, PlayerController player, PlaybackState state) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final queue = state.queue;
    final current = queue?.current;
    final history = queue?.history ?? const <QueueEntry>[];
    final shown = history.length > historyShown ? history.sublist(history.length - historyShown) : history;
    final upNext = queue?.upNext ?? const <QueueEntry>[];
    final autoplay = queue?.autoplay ?? const <QueueEntry>[];

    Widget label(String text, {Widget? trailing}) => SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(text, style: type.groupLabel.copyWith(color: scheme.onSurfaceVariant)),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        );

    Widget line(String text) => SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(text, style: type.body.copyWith(color: scheme.onSurfaceVariant)),
          ),
        );

    return CustomScrollView(
      key: const Key('queue'),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(onBack == null ? 20 : 8, 16, 12, 0),
            child: Row(
              children: [
                if (onBack != null)
                  IconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('Queue', style: type.sectionHeader.copyWith(color: scheme.onSurface)),
                  ),
                ),
                if (queue?.canUndo ?? false) TextButton(onPressed: player.undo, child: const Text('Undo')),
              ],
            ),
          ),
        ),
        if (current == null) line('Nothing is playing. Pick something from your library.'),
        if (shown.isNotEmpty) ...[
          label('History'),
          SliverList.list(
            children: [
              for (final e in shown)
                _QueueRow(key: ValueKey('history-${e.uid}'), entry: e, dim: true, onTap: () => player.replay(e.uid)),
            ],
          ),
        ],
        if (current != null) ...[
          label('Now playing'),
          SliverToBoxAdapter(child: _QueueRow(entry: current, playing: true, onTap: player.togglePlayPause)),
          label(
            'Up next',
            trailing: upNext.isEmpty ? null : TextButton(onPressed: player.clearUpNext, child: const Text('Clear')),
          ),
          if (upNext.isEmpty) line("Nothing queued. Autoplay continues with songs you'll like."),
          SliverReorderableList(
            itemCount: upNext.length,
            onReorderItem: (from, to) => player.move(upNext[from].uid, to),
            itemBuilder: (context, i) {
              final e = upNext[i];
              return Material(
                key: ValueKey('next-${e.uid}'),
                type: MaterialType.transparency,
                child: _QueueRow(
                  entry: e,
                  onTap: () => player.jumpTo(e.uid),
                  trailing: [
                    IconButton(
                      tooltip: 'Remove ${e.song.title}',
                      onPressed: () => player.remove(e.uid),
                      icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
                    ),
                    ReorderableDragStartListener(
                      index: i,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            Icons.drag_handle_rounded,
                            size: 20,
                            color: scheme.onSurfaceVariant,
                            semanticLabel: 'Drag to move ${e.song.title}',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          label(
            'Autoplay',
            trailing: Switch(
              value: queue?.autoplayEnabled ?? false,
              onChanged: player.setAutoplay,
            ),
          ),
          if ((queue?.autoplayEnabled ?? false) && autoplay.isNotEmpty)
            SliverList.list(
              children: [
                for (final e in autoplay)
                  _QueueRow(
                    key: ValueKey('auto-${e.uid}'),
                    entry: e,
                    onTap: () => player.jumpTo(e.uid),
                    trailing: [
                      IconButton(
                        tooltip: 'Add ${e.song.title} to Up next',
                        onPressed: () => player.move(e.uid, upNext.length),
                        icon: Icon(Icons.playlist_add_rounded, size: 20, color: scheme.onSurfaceVariant),
                      ),
                      IconButton(
                        tooltip: 'Remove ${e.song.title}',
                        onPressed: () => player.remove(e.uid),
                        icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
              ],
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    required this.entry,
    required this.onTap,
    this.trailing = const [],
    this.playing = false,
    this.dim = false,
    super.key,
  });

  final QueueEntry entry;
  final VoidCallback onTap;
  final List<Widget> trailing;
  final bool playing;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final song = entry.song;
    return Opacity(
      opacity: dim ? 0.7 : 1,
      child: EncoreRow(
        title: song.title,
        subtitle: song.artist,
        selected: playing,
        onTap: onTap,
        leading: Artwork(of: ArtworkOf.song, id: song.id, size: 40, radius: 8),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(formatTime(song.durationMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
            ...trailing,
          ],
        ),
      ),
    );
  }
}

/// The queue as a page (windows without the pane).
class QueuePage extends StatelessWidget {
  const QueuePage({super.key});

  @override
  Widget build(BuildContext context) {
    return QueueView(onBack: () => context.canPop() ? context.pop() : context.go('/home'));
  }
}
