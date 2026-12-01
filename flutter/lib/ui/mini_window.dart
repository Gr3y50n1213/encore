import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../desktop/window_control.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'material.dart';
import 'player_pane.dart';
import 'press.dart';
import 'scrolling_text.dart';
import 'wavy_progress.dart';

/// The mini player (board 30, item 9): the whole window made small and kept on top,
/// with the cover, the names, the wavy line and the transport. The pin keeps it above
/// other windows, the other button brings the app back, and it remembers its place.
/// Dragging any part that isn't a button moves it.
class MiniWindow extends ConsumerStatefulWidget {
  const MiniWindow({super.key});

  /// The window's size in the runners.
  static const size = Size(360, 136);

  @override
  ConsumerState<MiniWindow> createState() => _MiniWindowState();
}

class _MiniWindowState extends ConsumerState<MiniWindow> {
  late final WindowControl _window = ref.read(windowControlProvider);
  late bool _onTop = ref.read(preferencesProvider).miniOnTop;

  @override
  void initState() {
    super.initState();
    // After this frame: the pages around are being built.
    scheduleMicrotask(() => unawaited(_window.setMini(true, onTop: _onTop)));
  }

  @override
  void dispose() {
    // However the page is left, the window comes back.
    final window = _window;
    scheduleMicrotask(() => unawaited(window.setMini(false)));
    super.dispose();
  }

  void _restore() => context.canPop() ? context.pop() : context.go('/home');

  void _pin() {
    setState(() => _onTop = !_onTop);
    ref.read(preferencesProvider).miniOnTop = _onTop;
    unawaited(_window.setOnTop(_onTop));
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    Widget small(IconData icon, String label, VoidCallback onPressed, {bool on = false}) => IconButton(
          tooltip: label,
          onPressed: onPressed,
          isSelected: on,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          iconSize: 20,
          icon: Icon(icon, color: on ? scheme.primary : scheme.onSurfaceVariant),
        );
    return Scaffold(
      key: const Key('mini-window'),
      backgroundColor: scheme.surfaceContainerHigh,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => unawaited(_window.startDrag()),
        child: PlayerFaceBuilder(
          player: player,
          builder: (context, state) {
            final song = state.current?.song;
            return LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (box.maxWidth >= 300)
                    SizedBox(
                      width: box.maxHeight.clamp(0.0, 140.0),
                      child: song == null
                          ? ColoredBox(color: scheme.surfaceContainerHighest)
                          : Center(
                              child: Artwork(of: ArtworkOf.song, id: song.id, size: box.maxHeight.clamp(0.0, 140.0), radius: 0),
                            ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 6, 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ScrollingText(
                                      song?.title ?? 'Nothing is playing',
                                      key: const Key('mini-title'),
                                      running: state.playing,
                                      style: type.playerBarTitle.copyWith(color: scheme.onSurface),
                                    ),
                                    ScrollingText(
                                      state.problem ?? song?.artist ?? '',
                                      scroll: false,
                                      style: type.playerBarSubtitle.copyWith(
                                        color: state.problem != null ? scheme.error : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              small(
                                _onTop ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                                _onTop ? "Don't keep on top" : 'Keep on top',
                                _pin,
                                on: _onTop,
                              ),
                              small(Icons.open_in_full_rounded, 'Back to the app', _restore),
                            ],
                          ),
                          WavyProgress(player: player, height: 18),
                          Row(
                            children: [
                              Guarded(
                                onPressed: player.previous,
                                builder: (context, press) =>
                                    small(Icons.skip_previous_rounded, 'Previous song', press),
                              ),
                              const SizedBox(width: 4),
                              PlayButton(
                                playing: state.playing,
                                loading: state.loading,
                                size: 36,
                                onPressed: player.togglePlayPause,
                              ),
                              const SizedBox(width: 4),
                              Guarded(
                                onPressed: player.next,
                                builder: (context, press) => small(Icons.skip_next_rounded, 'Next song', press),
                              ),
                              const Spacer(),
                              if (song != null) LikeButton(song: song),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
