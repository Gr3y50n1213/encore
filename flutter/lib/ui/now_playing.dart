import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'collection_pages.dart';
import 'components.dart';
import 'material.dart';
import 'mini_player.dart';
import 'queue_view.dart';

/// Now Playing: the cover on a field of its own colour, the song, its progress, the
/// transport and the volume. From 1000 px the queue sits beside it.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  static const queueBeside = 1000.0;

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  bool _showQueue = true;

  void _close() => context.canPop() ? context.pop() : context.go('/home');

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<PlaybackState>(
      valueListenable: player.state,
      builder: (context, state, _) {
        final song = state.current?.song;
        final albumId = song?.albumId;
        final palette = albumId == null ? null : ref.watch(albumPaletteProvider(albumId)).value;
        // A wash of the album's colour over the surface, so the text keeps its
        // contrast in both themes.
        final wash = palette == null || palette.stops.isEmpty
            ? scheme.primaryContainer
            : paletteColor(palette.stops.first);
        final top = Color.alphaBlend(wash.withValues(alpha: 0.42), scheme.surface);
        return Scaffold(
          key: const Key('now-playing'),
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [top, scheme.surface],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(builder: (context, c) {
                final wide = c.maxWidth >= NowPlayingScreen.queueBeside;
                final main = Column(
                  children: [
                    _bar(context, player, state, wide),
                    Expanded(
                      child: song == null
                          ? const Center(child: EmptyState('Nothing is playing', 'Pick something from your library.'))
                          : _Player(player: player, state: state, song: song),
                    ),
                  ],
                );
                if (!wide || !_showQueue) return main;
                return Row(
                  children: [
                    Expanded(child: main),
                    Container(
                      width: 380,
                      margin: const EdgeInsets.all(12),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(EncoreSpace.pane),
                      ),
                      child: const Material(type: MaterialType.transparency, child: QueueView()),
                    ),
                  ],
                );
              }),
            ),
          ),
        );
      },
    );
  }

  Widget _bar(BuildContext context, PlayerController player, PlaybackState state, bool wide) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          IconButton(tooltip: 'Close', onPressed: _close, icon: const Icon(Icons.expand_more_rounded)),
          const Spacer(),
          IconButton(
            tooltip: 'Queue',
            isSelected: wide && _showQueue,
            onPressed: () {
              if (wide) {
                setState(() => _showQueue = !_showQueue);
              } else {
                unawaited(showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  builder: (context) => const FractionallySizedBox(heightFactor: 0.85, child: QueueView()),
                ));
              }
            },
            icon: const Icon(Icons.queue_music_rounded),
          ),
          PopupMenuButton<bool>(
            tooltip: 'Sound',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (_) => player.setNormalise(!player.state.value.normalise),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: true,
                checked: state.normalise,
                child: const Text('Volume normalization, from the next song'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player({required this.player, required this.state, required this.song});

  final PlayerController player;
  final PlaybackState state;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final queue = state.queue;
    final repeat = queue?.repeat ?? RepeatMode.off;
    return LayoutBuilder(builder: (context, c) {
      // The cover takes what the controls below it leave.
      final art = max(96.0, min(min(c.maxWidth - 48, c.maxHeight - 300), 520.0));
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: max(0, c.maxHeight - 16)),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Artwork(of: ArtworkOf.song, id: song.id, size: art, radius: 28),
                  const SizedBox(height: 24),
                  Text(
                    song.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: type.collectionTitle.copyWith(color: scheme.onSurface),
                  ),
                  const SizedBox(height: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: song.albumId == null
                        ? null
                        : () {
                            final router = GoRouter.of(context);
                            router.pop();
                            unawaited(router.push('/album/${song.albumId}'));
                          },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      child: Text(
                        [song.artist, if (song.albumTitle case final a?) a].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: type.sectionHeader.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  if (state.problem case final problem?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(problem, textAlign: TextAlign.center, style: type.body.copyWith(color: scheme.error)),
                      ),
                    ),
                  const SizedBox(height: 16),
                  WavyProgress(state: state, onSeek: player.seek),
                  Row(
                    children: [
                      Text(formatTime(state.positionMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                      const Spacer(),
                      Text(formatTime(state.durationMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ModeToggle(
                          tooltip: 'Shuffle',
                          on: queue?.shuffle ?? false,
                          icon: Icons.shuffle_rounded,
                          onPressed: () => player.setShuffle(!(queue?.shuffle ?? false)),
                        ),
                        const SizedBox(width: 12),
                        TransportArrow(previous: true, onPressed: player.previous),
                        const SizedBox(width: 8),
                        PlayButton(
                          playing: state.playing,
                          loading: state.loading,
                          size: 72,
                          onPressed: player.togglePlayPause,
                        ),
                        const SizedBox(width: 8),
                        TransportArrow(previous: false, onPressed: player.next),
                        const SizedBox(width: 12),
                        ModeToggle(
                          tooltip: switch (repeat) {
                            RepeatMode.off => 'Repeat',
                            RepeatMode.all => 'Repeat all',
                            RepeatMode.one => 'Repeat one',
                          },
                          on: repeat != RepeatMode.off,
                          icon: repeat == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                          onPressed: player.cycleRepeat,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  VolumeControl(player: player, state: state, width: 200),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
