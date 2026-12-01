import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/handoff.dart';
import '../desktop/window_control.dart';
import '../library/actions.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'devices.dart';
import 'drag.dart';
import 'material.dart';
import 'menus.dart';
import 'player_pane.dart';
import 'press.dart';
import 'scrolling_text.dart';
import 'sleep_timer.dart';
import 'wavy_progress.dart';

/// The player bar (board 30, item 5): a tonal bar over the panes with the cover and
/// title, the transport with shuffle and repeat over the wavy progress line and its
/// times, and lyrics, queue and volume. Its three parts have widths that come from the
/// window alone, so nothing moves when the song's name does. A narrower bar puts the
/// line under the rest; under 600 px it is the phone's mini player.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  /// From this width (inside the bar's padding) the bar has its three parts;
  /// narrower, the names and the line would be cramped between them.
  static const threeParts = 800.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    return PlayerFaceBuilder(
      player: player,
      builder: (context, state) {
        final entry = state.current;
        if (entry == null) return const SizedBox.shrink();
        final compact = SizeClass.of(context) == SizeClass.compact;
        // A drop on the player bar plays next: it never replaces what is playing.
        return DropZone(
          place: DropPlace.playNext,
          radius: EncoreSpace.pane,
          accepts: (load) => !load.current,
          child: compact ? _CompactBar(player: player, state: state, song: entry.song) : _WideBar(player: player, state: state, song: entry.song),
        );
      },
    );
  }
}

class _CompactBar extends StatelessWidget {
  const _CompactBar({required this.player, required this.state, required this.song});

  final PlayerController player;
  final PlaybackState state;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      label: '${song.title}, ${song.artist}',
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Next song'): () => player.next(),
        const CustomSemanticsAction(label: 'Previous song'): () => player.previous(),
      },
      child: Container(
        key: const Key('mini-player'),
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(child: _NowSong(song: song, state: state, cover: 44)),
                const SizedBox(width: 8),
                const PlayOnButton(),
                PlayButton(playing: state.playing, loading: state.loading, size: 44, onPressed: player.togglePlayPause),
                Guarded(
                  onPressed: () => player.next(),
                  builder: (context, press) =>
                      IconButton(tooltip: 'Next song', onPressed: press, icon: const Icon(Icons.skip_next_rounded)),
                ),
              ],
            ),
            const SizedBox(height: 2),
            WavyProgress(player: player, height: 18),
          ],
        ),
      ),
    );
  }
}

/// The cover and names of the song playing, in the width they are given.
class _NowSong extends StatelessWidget {
  const _NowSong({required this.song, required this.state, this.cover = 56});

  final Song song;
  final PlaybackState state;
  final double cover;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final problem = state.problem;
    return OpenNowPlaying(
      song: song,
      child: Row(
        children: [
          Tooltip(
            message: 'Now playing',
            child: Artwork(of: ArtworkOf.song, id: song.id, size: cover, radius: 12),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              key: const Key('bar-names'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ScrollingText(
                  song.title,
                  key: const Key('bar-title'),
                  running: state.playing,
                  style: type.playerBarTitle.copyWith(color: scheme.onSurface),
                ),
                // One moving line is enough: the artist is cut off, whole in a tooltip.
                ScrollingText(
                  problem ?? song.artist,
                  key: const Key('bar-artist'),
                  scroll: false,
                  style: type.playerBarSubtitle.copyWith(color: problem != null ? scheme.error : scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WideBar extends ConsumerWidget {
  const _WideBar({required this.player, required this.state, required this.song});

  final PlayerController player;
  final PlaybackState state;
  final Song song;

  static const _button = 48.0;
  static const _slider = 64.0;

  Widget _shuffle([double size = 44]) => ShuffleToggle(player: player, queue: state.queue, size: size);

  Widget _repeat([double size = 44]) {
    final repeat = state.queue?.repeat ?? RepeatMode.off;
    return ModeToggle(
      size: size,
      tooltip: switch (repeat) {
        RepeatMode.off => 'Repeat',
        RepeatMode.all => 'Repeat all',
        RepeatMode.one => 'Repeat one',
      },
      on: repeat != RepeatMode.off,
      icon: repeat == RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
      onPressed: player.cycleRepeat,
    );
  }

  Widget _transport({required bool modes, required bool shaped}) {
    Widget arrow(bool previous) {
      void go() => previous ? player.previous() : player.next();
      if (shaped) return TransportArrow(previous: previous, onPressed: go, player: player);
      return HoldToScan(
        player: player,
        forward: !previous,
        child: Tooltip(
          message: previous ? 'Previous song' : 'Next song',
          // A hold scans; the words show under the pointer.
          triggerMode: TooltipTriggerMode.manual,
          child: Guarded(
            onPressed: go,
            builder: (context, press) => IconButton(
              onPressed: press,
              icon: Icon(previous ? Icons.skip_previous_rounded : Icons.skip_next_rounded),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (modes) ...[_shuffle(), const SizedBox(width: 4)],
        arrow(true),
        SizedBox(width: shaped ? 8 : 2),
        PlayButton(playing: state.playing, loading: state.loading, size: 48, onPressed: player.togglePlayPause),
        SizedBox(width: shaped ? 8 : 2),
        arrow(false),
        if (modes) ...[const SizedBox(width: 4), _repeat()],
      ],
    );
  }

  /// The times round the line, and with `modes` shuffle and repeat at its ends.
  Widget _line({bool modes = false}) => Row(
        children: [
          if (modes) ...[_shuffle(32), const SizedBox(width: 6)],
          PlayerTime(player: player, align: TextAlign.end),
          const SizedBox(width: 6),
          Expanded(child: WavyProgress(player: player, height: 20)),
          const SizedBox(width: 6),
          PlayerTime(player: player, length: true),
          if (modes) ...[const SizedBox(width: 6), _repeat(32)],
        ],
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final size = SizeClass.of(context);
    final playOn = ref.watch(handoffProvider.select((h) {
      final s = h.devices?.state;
      return s != null && s != OutputState.noCompanion && s != OutputState.notAvailable;
    }));
    return ValueListenableBuilder<SleepTimer?>(
      valueListenable: player.sleepTimer,
      builder: (context, timer, _) => LayoutBuilder(builder: (context, constraints) {
        // Inside the bar's margin and padding.
        final inner = constraints.maxWidth - 48;
        final wide = inner >= MiniPlayer.threeParts;
        final side = (inner * 0.27).clamp(180.0, 300.0).toDouble();

        // The buttons on the right, the ones that matter most first, as many as fit.
        // With two rows, what the names (190 at least) and the transport leave.
        final shaped = wide || inner >= 560;
        var room = wide ? side : max(2 * _button, inner - 190 - 8 - (shaped ? 204 : 148) - 4);
        bool fits(bool wanted) {
          if (!wanted || room < _button) return false;
          room -= _button;
          return true;
        }

        final sleep = fits(timer != null);
        final devices = fits(playOn);
        final queue = fits(size != SizeClass.large);
        final volume = fits(true);
        final like = fits(true);
        final lyrics = fits(true);
        final small = fits(ref.watch(windowControlProvider).features.value.mini);
        final slider = volume && room >= _slider ? min(room, 120.0) : 0.0;

        final buttons = Row(
          mainAxisAlignment: MainAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (like) LikeButton(song: song),
            if (lyrics)
              IconButton(
                tooltip: 'Lyrics',
                onPressed: () {
                  ref.read(paneTabProvider.notifier).show(PaneTab.lyrics);
                  // A large window has the pane beside the page.
                  if (size != SizeClass.large) unawaited(context.push('/now-playing'));
                },
                icon: const Icon(Icons.lyrics_outlined),
              ),
            if (queue)
              IconButton(
                tooltip: 'Queue',
                onPressed: () => unawaited(context.push('/queue')),
                icon: const Icon(Icons.queue_music_rounded),
              ),
            if (sleep && timer != null) SleepChip(timer: timer, onPressed: () => unawaited(showSleepTimer(context))),
            if (devices) const PlayOnButton(),
            if (volume) VolumeControl(player: player, state: state, width: slider),
            if (small)
              IconButton(
                tooltip: 'Mini player (Ctrl+Shift+M)',
                onPressed: () => unawaited(context.push('/mini')),
                icon: const Icon(Icons.picture_in_picture_alt_rounded),
              ),
          ],
        );

        return Container(
          key: const Key('mini-player'),
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(EncoreSpace.pane)),
          child: wide
              ? Row(
                  children: [
                    SizedBox(width: side, child: _NowSong(song: song, state: state)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // The transport with both modes is 308 wide.
                          _transport(modes: inner - 2 * side - 16 >= 308, shaped: true),
                          _line(),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(width: side, child: Align(alignment: Alignment.centerRight, child: buttons)),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(child: _NowSong(song: song, state: state, cover: 48)),
                        const SizedBox(width: 8),
                        _transport(modes: false, shaped: shaped),
                        const SizedBox(width: 4),
                        buttons,
                      ],
                    ),
                    const SizedBox(height: 2),
                    // Shuffle and repeat sit at the ends of the line.
                    _line(modes: inner >= 480),
                  ],
                ),
        );
      }),
    );
  }
}

/// The running sleep timer: a moon with the minutes left on it.
class SleepChip extends StatelessWidget {
  const SleepChip({required this.timer, required this.onPressed, super.key});

  final SleepTimer timer;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
        key: const Key('sleep-chip'),
        tooltip: sleepSummary(context, timer),
        onPressed: onPressed,
        icon: SleepIcon(timer: timer, icon: Icons.bedtime_rounded),
      );
}

/// The cover and titles: a click opens Now Playing.
class OpenNowPlaying extends StatelessWidget {
  const OpenNowPlaying({required this.child, required this.song, super.key});

  final Widget child;

  /// Dragging the cover and title drags the song playing.
  final Song song;

  @override
  Widget build(BuildContext context) {
    return DragSource(
      load: () => DragLoad(
        songs: () => [song],
        label: song.title,
        art: (of: ArtworkOf.song, id: song.id),
        current: true,
      ),
      child: InkWell(
        key: const Key('open-now-playing'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => unawaited(context.push('/now-playing')),
        child: child,
      ),
    );
  }
}

/// The volume: a button that mutes and unmutes, and a slider when there is room
/// for one. Scrolling over either changes it by 5 % (board 30, item 5).
class VolumeControl extends StatefulWidget {
  const VolumeControl({required this.player, required this.state, this.width = 160, super.key});

  final PlayerController player;
  final PlaybackState state;

  /// The slider's width; 0 leaves the button alone.
  final double width;

  static const step = 0.05;

  @override
  State<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<VolumeControl> {
  double _before = 1;

  void _scrolled(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    // The page under the pointer doesn't scroll with it.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final to = widget.player.state.value.volume + (dy < 0 ? VolumeControl.step : -VolumeControl.step);
      widget.player.setVolume((to * 100).round() / 100);
    });
  }

  @override
  Widget build(BuildContext context) {
    final volume = widget.state.volume;
    final mute = volume == 0 ? 'Unmute' : 'Mute';
    return Listener(
      onPointerSignal: _scrolled,
      child: Row(
        key: const Key('volume'),
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: widget.width > 0 ? mute : '$mute (volume ${(volume * 100).round()} %, scroll to change)',
            onPressed: () {
              if (volume > 0) _before = volume;
              widget.player.setVolume(volume > 0 ? 0 : _before);
            },
            icon: Icon(
              volume == 0
                  ? Icons.volume_off_rounded
                  : volume < 0.5
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded,
            ),
          ),
          if (widget.width > 0)
            SizedBox(
              width: widget.width,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(overlayShape: const RoundSliderOverlayShape(overlayRadius: 14)),
                child: Slider(
                  value: volume,
                  onChanged: widget.player.setVolume,
                  semanticFormatterCallback: (v) => 'Volume ${(v * 100).round()} percent',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Previous and Next, shaped by their arrow (section 22): the end the arrow points
/// to is fully round, the end beside Play is 10 px, tightening to 4 px when pressed.
/// Desktop size 68 by 52. With `player`, holding one scans through the song.
class TransportArrow extends StatefulWidget {
  const TransportArrow({required this.previous, required this.onPressed, this.player, super.key});

  final bool previous;
  final VoidCallback onPressed;
  final PlayerController? player;

  @override
  State<TransportArrow> createState() => TransportArrowState();
}

class TransportArrowState extends State<TransportArrow> {
  bool _pressed = false;
  final _guard = PressGuard();

  @override
  void dispose() {
    _guard.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const h = 52.0;
    final inner = Radius.circular(_pressed ? 4 : EncoreSpace.facing);
    const outer = Radius.circular(h / 2);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final roundLeft = widget.previous != rtl;
    final radius = BorderRadius.horizontal(left: roundLeft ? outer : inner, right: roundLeft ? inner : outer);
    final label = widget.previous ? 'Previous song' : 'Next song';
    final button = Tooltip(
      message: label,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 68,
          height: h,
          decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: radius),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: RoundedRectangleBorder(borderRadius: radius),
              onTap: () => _guard.press(widget.onPressed),
              onHighlightChanged: (v) => setState(() => _pressed = v),
              child: Icon(
                widget.previous ? Icons.skip_previous_rounded : Icons.skip_next_rounded,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
        ),
      ),
    );
    final player = widget.player;
    return player == null ? button : HoldToScan(player: player, forward: !widget.previous, child: button);
  }
}

/// One button for off, shuffle and Smart shuffle, in turn.
class ShuffleToggle extends StatelessWidget {
  const ShuffleToggle({required this.player, required this.queue, this.size = 44, super.key});

  final PlayerController player;
  final QueueState? queue;
  final double size;

  @override
  Widget build(BuildContext context) {
    final smart = queue?.smartShuffle ?? false;
    final on = queue?.shuffle ?? false;
    return ModeToggle(
      size: size,
      tooltip: smart
          ? 'Smart shuffle on'
          : on
              ? 'Shuffle on'
              : 'Shuffle off',
      on: on,
      icon: smart ? smartShuffleIcon : Icons.shuffle_rounded,
      onPressed: player.cycleShuffle,
    );
  }
}

/// Shuffle and repeat follow the play button's rule: round when off, a rounded
/// square when on.
class ModeToggle extends StatelessWidget {
  const ModeToggle({
    required this.tooltip,
    required this.on,
    required this.icon,
    required this.onPressed,
    this.size = 44,
    super.key,
  });

  final double size;

  final String tooltip;
  final bool on;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(on ? size * 0.33 : size / 2);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        label: tooltip,
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: size,
            height: size,
            decoration: BoxDecoration(color: on ? scheme.secondaryContainer : Colors.transparent, borderRadius: radius),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: RoundedRectangleBorder(borderRadius: radius),
                onTap: onPressed,
                child: Icon(icon, size: size / 2, color: on ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

