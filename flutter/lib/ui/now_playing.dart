import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../desktop/window_control.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'collection_pages.dart';
import 'components.dart';
import 'devices.dart';
import 'lyrics_view.dart';
import 'material.dart';
import 'menus.dart';
import 'mini_player.dart';
import 'player_pane.dart';
import 'queue_view.dart';
import 'scrolling_text.dart';
import 'sleep_timer.dart';
import 'wavy_progress.dart';

/// Now Playing: the cover on a field of its own colour, the song, its progress, the
/// transport and the volume. From 1000 px Up next or the lyrics sit beside it; on a
/// narrower window the lyrics take the cover's place.
class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  static const queueBeside = 1000.0;

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  bool _showPane = true;

  void _close() => context.canPop() ? context.pop() : context.go('/home');

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final scheme = Theme.of(context).colorScheme;
    return PlayerFaceBuilder(
      player: player,
      builder: (context, state) {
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
                final tab = ref.watch(paneTabProvider);
                final lyricsHere = !wide && tab == PaneTab.lyrics && song != null;
                final main = Column(
                  children: [
                    _bar(context, player, state, wide),
                    Expanded(
                      child: song == null
                          ? const Center(child: EmptyState('Nothing is playing', 'Pick something from your library.'))
                          : _Player(player: player, state: state, song: song, lyrics: lyricsHere),
                    ),
                  ],
                );
                if (!wide || !_showPane) return main;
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
                      child: const Material(type: MaterialType.transparency, child: PlayerPane()),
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
    final tab = ref.watch(paneTabProvider);
    final tabs = ref.read(paneTabProvider.notifier);
    final song = state.current?.song;
    void pane(PaneTab wanted) {
      if (wide) {
        // The same button again puts the pane away.
        setState(() => _showPane = !(_showPane && tab == wanted));
        tabs.show(wanted);
      } else if (wanted == PaneTab.lyrics) {
        tabs.show(tab == PaneTab.lyrics ? PaneTab.upNext : PaneTab.lyrics);
      } else {
        unawaited(showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          isScrollControlled: true,
          builder: (context) => const FractionallySizedBox(heightFactor: 0.85, child: QueueView()),
        ));
      }
    }

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          IconButton(tooltip: 'Close', onPressed: _close, icon: const Icon(Icons.expand_more_rounded)),
          // Board 30, item 7: beside Close, the way to the mini player.
          if (ref.watch(windowControlProvider).features.value.mini)
            IconButton(
              tooltip: 'Mini player (Ctrl+Shift+M)',
              onPressed: () => unawaited(context.push('/mini')),
              icon: const Icon(Icons.picture_in_picture_alt_rounded),
            ),
          const Spacer(),
          const PlayOnButton(),
          IconButton(
            tooltip: 'Lyrics',
            isSelected: tab == PaneTab.lyrics && (!wide || _showPane),
            onPressed: () => pane(PaneTab.lyrics),
            icon: const Icon(Icons.lyrics_outlined),
            selectedIcon: const Icon(Icons.lyrics_rounded),
          ),
          if (!wide && tab == PaneTab.lyrics)
            IconButton(
              tooltip: 'Full-screen lyrics',
              onPressed: () => unawaited(context.push('/lyrics')),
              icon: const Icon(Icons.open_in_full_rounded),
            ),
          IconButton(
            tooltip: 'Queue',
            isSelected: wide && _showPane && tab == PaneTab.upNext,
            onPressed: () => pane(PaneTab.upNext),
            icon: const Icon(Icons.queue_music_rounded),
          ),
          ValueListenableBuilder<SleepTimer?>(
            valueListenable: player.sleepTimer,
            builder: (context, timer, _) => IconButton(
              tooltip: timer == null ? 'Sleep timer' : sleepSummary(context, timer),
              isSelected: timer != null,
              onPressed: () => unawaited(showSleepTimer(context)),
              icon: const Icon(Icons.bedtime_outlined),
              selectedIcon: timer == null
                  ? const Icon(Icons.bedtime_rounded)
                  : SleepIcon(timer: timer, icon: Icons.bedtime_rounded),
            ),
          ),
          MoreButton(
            tooltip: 'More',
            size: 24,
            actions: (context) => [
              MenuAction('Sleep mode', () => unawaited(context.push('/sleep'))),
              MenuAction('Full-screen lyrics', () => unawaited(context.push('/lyrics'))),
              if (state.queue?.upNext.isNotEmpty ?? false)
                MenuAction('Smart shuffle Up Next', player.smartShuffleUpNext),
              MenuAction(
                state.normalise
                    ? 'Turn volume normalization off, from the next song'
                    : 'Turn volume normalization on, from the next song',
                () => player.setNormalise(!player.state.value.normalise),
              ),
              if (song != null)
                ...songActions(
                  context,
                  ref,
                  [song],
                  place: SongPlace(chosenByApp: state.current?.chosenBy == ChosenBy.app),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player({required this.player, required this.state, required this.song, this.lyrics = false});

  /// The lyrics in the cover's place (narrow windows).
  final bool lyrics;

  final PlayerController player;
  final PlaybackState state;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final queue = state.queue;
    final repeat = queue?.repeat ?? RepeatMode.off;
    if (lyrics) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Artwork(of: ArtworkOf.song, id: song.id, size: 44, radius: 10),
                const SizedBox(width: 12),
                Expanded(
                  child: ScrollingText(
                    '${song.title} · ${song.artist}',
                    running: state.playing,
                    style: type.listRowTitle.copyWith(color: scheme.onSurface),
                  ),
                ),
                LikeButton(song: song),
              ],
            ),
          ),
          const Expanded(child: LyricsView()),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Column(
              children: [
                WavyProgress(player: player),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TransportArrow(previous: true, onPressed: player.previous),
                      const SizedBox(width: 8),
                      PlayButton(playing: state.playing, loading: state.loading, size: 56, onPressed: player.togglePlayPause),
                      const SizedBox(width: 8),
                      TransportArrow(previous: false, onPressed: player.next),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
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
                  // The names have lines of their own, as wide as the column: nothing
                  // moves with what they say.
                  ScrollingText(
                    song.title,
                    key: const Key('now-title'),
                    centre: true,
                    running: state.playing,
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
                      // What went wrong takes the artist's line, so nothing moves.
                      child: Semantics(
                        liveRegion: state.problem != null,
                        child: ScrollingText(
                          state.problem ?? [song.artist, if (song.albumTitle case final a?) a].join(' · '),
                          key: const Key('now-artist'),
                          centre: true,
                          scroll: false,
                          style: type.sectionHeader.copyWith(
                            color: state.problem != null ? scheme.error : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  WavyProgress(player: player),
                  Row(
                    children: [
                      PlayerTime(player: player, fixed: false),
                      const Spacer(),
                      PlayerTime(player: player, length: true, fixed: false),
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
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LikeButton(song: song),
                        VolumeControl(player: player, state: state, width: 200),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
