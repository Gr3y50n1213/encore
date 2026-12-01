import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'drag.dart';
import 'material.dart';
import 'menus.dart';
import 'new_rows.dart';

/// The queue (boards 11, 42 and 43): history, the song playing, Up next and
/// Autoplay. Rows drag to reorder, songs dropped between them go there, and the top
/// strip plays next. It fills the Queue page, the pane beside a large window and the
/// side of Now Playing.
class QueueView extends ConsumerWidget {
  const QueueView({this.onBack, super.key});

  /// Shown as a back button when the queue is a page of its own.
  final VoidCallback? onBack;

  /// History shows the last few songs.
  static const historyShown = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    return PlayerSelect<QueueState?>(
      player: player,
      select: (state) => state.queue,
      builder: (context, queue) => _body(context, ref, player, queue),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, PlayerController player, QueueState? queue) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dragging = ref.watch(draggingProvider);
    final actions = ref.watch(actionsProvider);
    final current = queue?.current;
    final history = queue?.history ?? const <QueueEntry>[];
    final shown = history.length > historyShown ? history.sublist(history.length - historyShown) : history;
    final upNext = queue?.upNext ?? const <QueueEntry>[];
    final autoplay = queue?.autoplay ?? const <QueueEntry>[];

    /// A drop between Up next's rows, before row `line`.
    void into(BuildContext context, DragLoad load, int line) {
      final end = Dragging.toEnd;
      final uid = load.queueUid;
      if (uid != null) {
        final from = upNext.indexWhere((e) => e.uid == uid);
        var to = end ? upNext.length : line;
        // The place once it has been taken out.
        if (from >= 0 && from < to) to--;
        if (from != to) player.move(uid, to);
        return;
      }
      actions.drop(
        Navigator.of(context, rootNavigator: true).context,
        DropPlace.upNext,
        load.read,
        position: end ? upNext.length : line,
      );
    }

    String words(DragLoad load, int line, int? after) {
      if (Dragging.toEnd) return 'Add to the end';
      if (upNext.any((e) => e.uid == load.queueUid)) return '';
      return after == null ? 'Insert first' : 'Insert after ${upNext[after].song.title}\nAlt: add to end instead';
    }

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

    return DropZone(
      // Anywhere else on the queue adds to the end.
      place: DropPlace.upNext,
      accepts: (load) => load.queueUid == null,
      child: Column(
        children: [
          ValueListenableBuilder<DragLoad?>(
            valueListenable: dragging.load,
            // An entry of Up next moves along it, and a strip above would shift the
            // rows under the pointer.
            builder: (context, load, _) =>
                load == null || load.current || current == null || upNext.any((e) => e.uid == load.queueUid)
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: DropZone(
                      place: DropPlace.playNext,
                      child: Container(
                        key: const Key('play-next-strip'),
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(16)),
                        child: Text('Play next', style: type.buttonLabel.copyWith(color: scheme.onPrimaryContainer)),
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: DragScroll(
              builder: (controller) => GapList(
                count: upNext.length,
                lifts: (load) => {
                  for (var i = 0; i < upNext.length; i++)
                    if (upNext[i].uid == load.queueUid) i,
                },
                toEnd: () => Dragging.toEnd,
                child: CustomScrollView(
                  key: const Key('queue'),
                  controller: controller,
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
                            if (queue != null)
                              MergeSemantics(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Autoplay', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                                    const SizedBox(width: 4),
                                    Switch(
                                      key: const Key('autoplay'),
                                      value: queue.autoplayEnabled,
                                      onChanged: player.setAutoplay,
                                    ),
                                  ],
                                ),
                              ),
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
                      // Built as they come into view: Up next can hold hundreds.
                      SliverList.builder(
                        itemCount: upNext.length,
                        itemBuilder: (context, i) => GapSlot(
                          key: ValueKey('next-${upNext[i].uid}'),
                          index: i,
                          tip: words,
                          onDrop: (load, at) => into(context, load, at),
                          child: FlashRow(
                            place: NewRows.queue,
                            songId: upNext[i].song.id,
                            child: _QueueRow(
                              entry: upNext[i],
                              moves: true,
                              onTap: () => player.jumpTo(upNext[i].uid),
                              onRemove: () => player.remove(upNext[i].uid),
                              trailing: [
                                IconButton(
                                  tooltip: 'Remove ${upNext[i].song.title}',
                                  onPressed: () => player.remove(upNext[i].uid),
                                  icon: Icon(Icons.close_rounded, size: 18, color: scheme.onSurfaceVariant),
                                ),
                                MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      size: 20,
                                      color: scheme.onSurfaceVariant,
                                      semanticLabel: 'Drag to move ${upNext[i].song.title}',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: GapTail(index: upNext.length, tip: words, onDrop: (load, at) => into(context, load, at)),
                      ),
                      label('Autoplay'),
                      if (!(queue?.autoplayEnabled ?? false)) line('Off. The music stops after Up next.'),
                      if ((queue?.autoplayEnabled ?? false) && autoplay.isNotEmpty)
                        SliverList.list(
                          children: [
                            for (final e in autoplay)
                              _QueueRow(
                                key: ValueKey('auto-${e.uid}'),
                                entry: e,
                                moves: true,
                                onTap: () => player.jumpTo(e.uid),
                                onRemove: () => player.remove(e.uid),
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
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A queue row: its menu on a right click, dragged to a playlist or along Up next,
/// and Delete removes it.
class _QueueRow extends ConsumerWidget {
  const _QueueRow({
    required this.entry,
    required this.onTap,
    this.onRemove,
    this.moves = false,
    this.trailing = const [],
    this.playing = false,
    this.dim = false,
    super.key,
  });

  final QueueEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  /// A drag along the queue moves the entry itself.
  final bool moves;
  final List<Widget> trailing;
  final bool playing;
  final bool dim;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final song = entry.song;
    final byApp = entry.chosenBy == ChosenBy.app;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.delete && onRemove != null) {
          onRemove!();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: DragSource(
        row: true,
        load: () => DragLoad(
          songs: () => [song],
          label: song.title,
          subtitle: song.artist,
          art: (of: ArtworkOf.song, id: song.id),
          queueUid: moves ? entry.uid : null,
        ),
        child: ContextMenuRegion(
          actions: (context) => songActions(
            context,
            ref,
            [song],
            place: SongPlace(
              chosenByApp: byApp,
              extras: [if (onRemove != null) MenuAction('Remove from queue', onRemove!)],
            ),
          ),
          child: Opacity(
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
                  if (byApp) ...[
                    Icon(Icons.auto_awesome_rounded, size: 14, color: scheme.primary, semanticLabel: 'Picked for you'),
                    const SizedBox(width: 6),
                  ],
                  Text(formatTime(song.durationMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                  ...trailing,
                ],
              ),
            ),
          ),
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
