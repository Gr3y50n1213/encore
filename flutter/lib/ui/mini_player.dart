import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../library/actions.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import '../theme/size_class.dart';
import 'components.dart';
import 'devices.dart';
import 'drag.dart';
import 'material.dart';
import 'player_pane.dart';
import 'sleep_timer.dart';

/// The player bar (board 30, item 5): a tonal bar over the panes with the cover,
/// the title, the transport, shuffle and repeat, and the wavy progress line. Under
/// 600 px it is the phone's mini player: cover, title, play and next.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    return ValueListenableBuilder<PlaybackState>(
      valueListenable: player.state,
      builder: (context, state, _) {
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
    final type = EncoreType.of(context);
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
                Expanded(
                  child: OpenNowPlaying(
                    song: song,
                    child: Row(
                      children: [
                        Artwork(of: ArtworkOf.song, id: song.id, size: 44, radius: 10),
                        const SizedBox(width: 10),
                        Expanded(child: _Titles(song: song, type: type, scheme: scheme, problem: state.problem)),
                      ],
                    ),
                  ),
                ),
                const PlayOnButton(),
                PlayButton(playing: state.playing, loading: state.loading, size: 44, onPressed: player.togglePlayPause),
                IconButton(tooltip: 'Next song',onPressed: () => player.next(), icon: const Icon(Icons.skip_next_rounded)),
              ],
            ),
            const SizedBox(height: 4),
            WavyProgress(state: state, onSeek: player.seek, height: 12),
          ],
        ),
      ),
    );
  }
}

class _WideBar extends StatelessWidget {
  const _WideBar({required this.player, required this.state, required this.song});

  final PlayerController player;
  final PlaybackState state;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final queue = state.queue;
    final repeat = queue?.repeat ?? RepeatMode.off;
    return LayoutBuilder(builder: (context, constraints) {
      // Narrow bars (the Medium class) keep the transport and the line; the times,
      // shuffle and repeat come back from about 760 px.
      final roomy = constraints.maxWidth >= 760;
      return Container(
        key: const Key('mini-player'),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(EncoreSpace.pane)),
        child: Row(
          children: [
            Flexible(
              flex: 2,
              child: OpenNowPlaying(
                song: song,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Artwork(of: ArtworkOf.song, id: song.id, size: 52, radius: 12),
                    const SizedBox(width: 12),
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: _Titles(song: song, type: type, scheme: scheme, problem: state.problem),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            TransportArrow(previous: true, onPressed: () => player.previous()),
            const SizedBox(width: 8),
            PlayButton(playing: state.playing, loading: state.loading, onPressed: player.togglePlayPause),
            const SizedBox(width: 8),
            TransportArrow(previous: false, onPressed: () => player.next()),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  if (roomy) ...[
                    Text(formatTime(state.positionMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(width: 8),
                  ],
                  Expanded(child: WavyProgress(state: state, onSeek: player.seek)),
                  if (roomy) ...[
                    const SizedBox(width: 8),
                    Text(formatTime(state.durationMs), style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
            if (roomy) ...[
              const SizedBox(width: 8),
              ModeToggle(
                tooltip: 'Shuffle',
                on: queue?.shuffle ?? false,
                icon: Icons.shuffle_rounded,
                onPressed: () => player.setShuffle(!(queue?.shuffle ?? false)),
              ),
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
            if (roomy) ...[
              LikeButton(song: song),
              Consumer(
                builder: (context, ref, _) => IconButton(
                  tooltip: 'Lyrics',
                  onPressed: () {
                    ref.read(paneTabProvider.notifier).show(PaneTab.lyrics);
                    // A large window has the pane beside the page.
                    if (SizeClass.of(context) != SizeClass.large) unawaited(context.push('/now-playing'));
                  },
                  icon: const Icon(Icons.lyrics_outlined),
                ),
              ),
            ],
            ValueListenableBuilder<SleepTimer?>(
              valueListenable: player.sleepTimer,
              builder: (context, timer, _) => timer == null
                  ? const SizedBox.shrink()
                  : IconButton(
                      key: const Key('sleep-chip'),
                      tooltip: sleepSummary(context, timer),
                      onPressed: () => unawaited(showSleepTimer(context)),
                      icon: const Icon(Icons.bedtime_rounded),
                    ),
            ),
            if (constraints.maxWidth >= 1000) VolumeControl(player: player, state: state, width: 120),
            const PlayOnButton(),
            if (SizeClass.of(context) != SizeClass.large)
              IconButton(
                tooltip: 'Queue',
                onPressed: () => unawaited(context.push('/queue')),
                icon: const Icon(Icons.queue_music_rounded),
              ),
          ],
        ),
      );
    });
  }
}

class _Titles extends StatelessWidget {
  const _Titles({required this.song, required this.type, required this.scheme, this.problem});

  final Song song;
  final EncoreType type;
  final ColorScheme scheme;
  final String? problem;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.playerBarTitle.copyWith(color: scheme.onSurface)),
        Text(
          problem ?? song.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type.playerBarSubtitle.copyWith(color: problem != null ? scheme.error : scheme.onSurfaceVariant),
        ),
      ],
    );
  }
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
      child: Tooltip(
        message: 'Now playing',
        child: InkWell(
          key: const Key('open-now-playing'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => unawaited(context.push('/now-playing')),
          child: child,
        ),
      ),
    );
  }
}

/// The volume: a button that mutes and unmutes, and a slider.
class VolumeControl extends StatefulWidget {
  const VolumeControl({required this.player, required this.state, this.width = 160, super.key});

  final PlayerController player;
  final PlaybackState state;
  final double width;

  @override
  State<VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<VolumeControl> {
  double _before = 1;

  @override
  Widget build(BuildContext context) {
    final volume = widget.state.volume;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: volume == 0 ? 'Unmute' : 'Mute',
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
        SizedBox(
          width: widget.width,
          child: Slider(
            value: volume,
            onChanged: widget.player.setVolume,
            semanticFormatterCallback: (v) => 'Volume ${(v * 100).round()} percent',
          ),
        ),
      ],
    );
  }
}

/// Previous and Next, shaped by their arrow (section 22): the end the arrow points
/// to is fully round, the end beside Play is 10 px, tightening to 4 px when pressed.
/// Desktop size 68 by 52.
class TransportArrow extends StatefulWidget {
  const TransportArrow({required this.previous, required this.onPressed, super.key});

  final bool previous;
  final VoidCallback onPressed;

  @override
  State<TransportArrow> createState() => TransportArrowState();
}

class TransportArrowState extends State<TransportArrow> {
  bool _pressed = false;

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
    return Tooltip(
      message: label,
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
              onTap: widget.onPressed,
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
  }
}

/// Shuffle and repeat follow the play button's rule: round when off, a rounded
/// square when on.
class ModeToggle extends StatelessWidget {
  const ModeToggle({required this.tooltip, required this.on, required this.icon, required this.onPressed, super.key});

  final String tooltip;
  final bool on;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = 44.0;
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
                child: Icon(icon, size: 22, color: on ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The wavy progress line: the played part waves while playing, the rest is flat.
/// Reduce motion stops the wave. A click seeks; a drag shows where.
class WavyProgress extends StatefulWidget {
  const WavyProgress({required this.state, required this.onSeek, this.height = 24, super.key});

  final PlaybackState state;
  final ValueChanged<int> onSeek;
  final double height;

  @override
  State<WavyProgress> createState() => _WavyProgressState();
}

class _WavyProgressState extends State<WavyProgress> with SingleTickerProviderStateMixin {
  late final AnimationController _phase = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  double? _dragging;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(WavyProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final wave = widget.state.playing && !MediaQuery.disableAnimationsOf(context);
    if (wave && !_phase.isAnimating) {
      _phase.repeat();
    } else if (!wave && _phase.isAnimating) {
      _phase.stop();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  double get _fraction {
    final d = widget.state.durationMs;
    if (d <= 0) return 0;
    return (widget.state.positionMs / d).clamp(0.0, 1.0);
  }

  void _seekTo(double x, double width) {
    final f = (x / width).clamp(0.0, 1.0);
    widget.onSeek((widget.state.durationMs * f).round());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wave = widget.state.playing && !MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Semantics(
        slider: true,
        label: 'Song position',
        value: formatTime(widget.state.positionMs),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _seekTo(d.localPosition.dx, width),
            onHorizontalDragUpdate: (d) => setState(() => _dragging = (d.localPosition.dx / width).clamp(0.0, 1.0)),
            onHorizontalDragEnd: (_) {
              final f = _dragging;
              setState(() => _dragging = null);
              if (f != null) _seekTo(f * width, width);
            },
            child: SizedBox(
              height: widget.height,
              width: width,
              child: CustomPaint(
                painter: _WavePainter(
                  phase: _phase,
                  fraction: _dragging ?? _fraction,
                  wave: wave,
                  played: scheme.primary,
                  rest: scheme.outlineVariant,
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({required this.phase, required this.fraction, required this.wave, required this.played, required this.rest})
      : super(repaint: phase);

  final Animation<double> phase;
  final double fraction;
  final bool wave;
  final Color played;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final split = size.width * fraction;
    final stroke = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    // The rest of the song: flat.
    if (split < size.width - 2) {
      canvas.drawLine(Offset(min(split + 6, size.width), y), Offset(size.width, y), stroke..color = rest);
    }
    if (split <= 0) return;
    final amplitude = wave ? min(3.0, size.height / 4) : 0.0;
    const wavelength = 28.0;
    final shift = phase.value * wavelength;
    final path = Path()..moveTo(0, y);
    for (double x = 0; x <= split; x += 1) {
      path.lineTo(x, y + amplitude * sin((x - shift) / wavelength * 2 * pi));
    }
    canvas.drawPath(path, stroke..color = played);
    // The handle: a short upright bar at the play position.
    canvas.drawLine(Offset(split, y - 7), Offset(split, y + 7), stroke..color = played);
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.fraction != fraction || old.wave != wave || old.played != played || old.rest != rest;
}
