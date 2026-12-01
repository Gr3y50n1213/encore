import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart' hide TimeOfDay;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../desktop/window_control.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'collection_pages.dart';
import 'components.dart';
import 'lyrics_view.dart';
import 'material.dart';
import 'mini_player.dart';
import 'press.dart';
import 'scrolling_text.dart';
import 'sleep_lyrics.dart';
import 'sleep_timer.dart';
import 'wavy_progress.dart';

/// Shows its controls when the pointer moves or a key is pressed, and hides them
/// again after a while.
class _Idle extends StatefulWidget {
  const _Idle({required this.after, required this.builder, this.shownAtFirst = false});

  final Duration after;
  final bool shownAtFirst;
  final Widget Function(BuildContext context, bool shown) builder;

  @override
  State<_Idle> createState() => _IdleState();
}

class _IdleState extends State<_Idle> {
  late bool _shown = widget.shownAtFirst;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    if (_shown) _wait();
  }

  void _wait() {
    _hide?.cancel();
    _hide = Timer(widget.after, () => setState(() => _shown = false));
  }

  void _poke() {
    _wait();
    if (!_shown) setState(() => _shown = true);
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The keys go on to the window's shortcuts; here they only wake the controls.
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && event.logicalKey != LogicalKeyboardKey.escape) _poke();
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: _shown ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (_) => _poke(),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _poke(),
          child: widget.builder(context, _shown),
        ),
      ),
    );
  }
}

/// A page that can only be left, so it leaves.
void _leave(BuildContext context) => context.canPop() ? context.pop() : context.go('/home');

class _Fade extends StatelessWidget {
  const _Fade({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !shown,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 450),
          child: child,
        ),
      );
}

/// Lyrics filling the window, and the screen with F11 (board 10, item 8): after 4 s
/// without a touch the controls fade and the lyrics have it all.
class LyricsScreen extends ConsumerStatefulWidget {
  const LyricsScreen({super.key});

  @override
  ConsumerState<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends ConsumerState<LyricsScreen> {
  late final WindowControl _window = ref.read(windowControlProvider);
  late final bool _wasFull = _window.fullScreen.value;

  @override
  void initState() {
    super.initState();
    _wasFull;
  }

  @override
  void dispose() {
    // The window as it was found.
    unawaited(_window.setFullScreen(_wasFull));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    return PlayerSelect<Song?>(
      player: player,
      select: (state) => state.current?.song,
      builder: (context, song) {
        final albumId = song?.albumId;
        final palette = albumId == null ? null : ref.watch(albumPaletteProvider(albumId)).value;
        final wash = palette == null || palette.stops.isEmpty ? scheme.primaryContainer : paletteColor(palette.stops.first);
        final field = Color.alphaBlend(wash.withValues(alpha: 0.32), scheme.surface);
        return Scaffold(
          key: const Key('lyrics-screen'),
          body: DecoratedBox(
            decoration: BoxDecoration(color: field),
            child: SafeArea(
              child: _Idle(
                after: const Duration(seconds: 4),
                shownAtFirst: true,
                builder: (context, shown) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          _Fade(
                            shown: shown,
                            child: IconButton(
                              tooltip: 'Close',
                              onPressed: () => _leave(context),
                              icon: const Icon(Icons.expand_more_rounded),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // The song stays named.
                          if (song != null) ...[
                            Artwork(of: ArtworkOf.song, id: song.id, size: 44, radius: 10),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PlayerSelect<bool>(
                                    player: player,
                                    select: (s) => s.playing,
                                    builder: (context, playing) => ScrollingText(
                                      song.title,
                                      running: playing,
                                      style: type.listRowTitle.copyWith(color: scheme.onSurface),
                                    ),
                                  ),
                                  ScrollingText(
                                    song.artist,
                                    scroll: false,
                                    style: type.caption.copyWith(color: scheme.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                          ] else
                            const Spacer(),
                          _Fade(
                            shown: shown,
                            child: ValueListenableBuilder<bool>(
                              valueListenable: _window.fullScreen,
                              builder: (context, full, _) => IconButton(
                                tooltip: full ? 'Leave full screen (F11)' : 'Full screen (F11)',
                                onPressed: () => unawaited(_window.toggleFullScreen()),
                                icon: Icon(full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: SizedBox(width: 960, child: LyricsView(large: true, edge: field)),
                      ),
                    ),
                    _Fade(shown: shown, child: _Transport(player: player)),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    return PlayerFaceBuilder(
      player: player,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              WavyProgress(player: player),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TransportArrow(previous: true, onPressed: player.previous, player: player),
                    const SizedBox(width: 8),
                    PlayButton.wide(playing: state.playing, loading: state.loading, onPressed: player.togglePlayPause),
                    const SizedBox(width: 8),
                    TransportArrow(previous: false, onPressed: player.next, player: player),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ Sleep mode

// Dim warm greys on black, never white, so the room stays dark (the Android app's).
const _black = Color(0xFF000000);
const _now = Color(0xFF8F8A80);
const _near = Color(0xFF3F3C37);
const _far = Color(0xFF24221F);
const _button = Color(0xFF1A1916);
const _play = Color(0xFF2A2824);
const _icon = Color(0xFF8A847A);

/// Sleep mode (mock-up 45): full screen and nearly black, the line being sung large
/// and centred with the ones before and after faint, no controls until the pointer
/// moves or a key is pressed, and the screen kept on only while music plays.
class SleepModeScreen extends ConsumerStatefulWidget {
  const SleepModeScreen({super.key});

  @override
  ConsumerState<SleepModeScreen> createState() => _SleepModeScreenState();
}

class _SleepModeScreenState extends ConsumerState<SleepModeScreen> {
  /// Wakes for the next line: the engine reports the position only now and then.
  Timer? _next;
  final _line = ValueNotifier<int>(-1);
  late final WindowControl _window = ref.read(windowControlProvider);
  late final PlayerController _player = ref.read(playerProvider);
  late final bool _wasFull = _window.fullScreen.value;

  @override
  void initState() {
    super.initState();
    _wasFull;
    unawaited(_window.setFullScreen(true));
    _player.state.addListener(_awake);
    _player.state.addListener(_sing);
    _awake();
    _sing();
  }

  /// The words of the song playing, when they follow it.
  SongLyrics? _words() {
    final id = _player.state.value.current?.song.id;
    final words = id == null ? null : ref.read(lyricsProvider(id)).value;
    return words != null && lyricsFollow(words) ? words : null;
  }

  /// The line being sung, and a timer for the one after while the song moves.
  void _sing() {
    _next?.cancel();
    if (!mounted) return;
    final words = _words();
    if (words == null) {
      _line.value = -1;
      return;
    }
    final at = _player.smoothPositionMs;
    final line = lyricIndex(words, at);
    _line.value = line;
    if (!_player.state.value.playing || line + 1 >= words.lines.length) return;
    final start = words.lines[line + 1].startMs;
    // Short of a report the position stops, so look again before long.
    if (start != null) _next = Timer(Duration(milliseconds: (start - lyricLeadMs - at).clamp(30, 1000)), _sing);
  }

  void _awake() => unawaited(_window.setAwake(_player.state.value.playing));

  @override
  void dispose() {
    _player.state.removeListener(_awake);
    _player.state.removeListener(_sing);
    _next?.cancel();
    _line.dispose();
    unawaited(_window.setAwake(false));
    unawaited(_window.setFullScreen(_wasFull));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    return Scaffold(
      key: const Key('sleep-mode'),
      backgroundColor: _black,
      body: Semantics(
        label: 'Sleep mode. Press a key or move the pointer for controls.',
        container: true,
        child: _Idle(
          after: const Duration(seconds: 5),
          builder: (context, shown) => LayoutBuilder(builder: (context, box) {
            // Sized from the window: wide or tall, the line stays whole.
            final big = min(box.maxWidth * 0.06, box.maxHeight * 0.09).clamp(24.0, 64.0);
            final still = MediaQuery.disableAnimationsOf(context);
            // Built again for a new song, or play and pause; not for every position
            // report. A new line only moves the lines.
            return PlayerSelect<(int?, bool)>(
              player: _player,
              select: (s) => (s.current?.song.id, s.playing),
              builder: (context, _) {
                final state = _player.state.value;
                final song = state.current?.song;
                final lyrics = song == null ? null : ref.watch(lyricsProvider(song.id)).value;
                final follows = lyrics != null && lyricsFollow(lyrics);
                // Words that arrive after the song starts are followed at once.
                if (follows) WidgetsBinding.instance.addPostFrameCallback((_) => _sing());
                return Stack(
                  children: [
                    Positioned.fill(
                      // The controls make room by sliding the words up, never by a jump.
                      child: AnimatedPadding(
                        duration: still ? Duration.zero : const Duration(milliseconds: 450),
                        curve: Curves.easeInOutCubic,
                        padding: EdgeInsets.fromLTRB(box.maxWidth * 0.1, 56, box.maxWidth * 0.1, shown ? 152 : 80),
                        child: AnimatedSwitcher(
                          // Between songs only: lines of one song glide.
                          duration: still ? Duration.zero : const Duration(milliseconds: 600),
                          child: KeyedSubtree(
                            key: ValueKey((song?.id, follows)),
                            child: follows
                                ? ValueListenableBuilder<int>(
                                    valueListenable: _line,
                                    builder: (context, line, _) => SleepLyrics(
                                      lines: [for (final l in lyrics.lines) l.text],
                                      // The timer may not have read a new song's words yet.
                                      current: min(line, lyrics.lines.length - 1),
                                      title: song!.title,
                                      size: big,
                                    ),
                                  )
                                : Center(
                                    child: SingleChildScrollView(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: song == null
                                            ? [Text('Nothing is playing', style: type.body.copyWith(color: _near, fontSize: big * 0.6))]
                                            // Without synced lyrics: the song, big and quiet.
                                            : [
                                                _title(type, song.title, big * 0.9, _now),
                                                _title(type, song.artist, big * 0.58, _near),
                                              ],
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    if (song != null && !shown)
                      Positioned(
                        left: 32,
                        right: 32,
                        bottom: 28,
                        child: Column(
                          children: [
                            Text(
                              '${song.title} · ${song.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.caption.copyWith(color: _far),
                            ),
                            if (follows && lyrics.provider != null)
                              Text('Lyrics from ${lyrics.provider}', style: type.caption.copyWith(color: _far)),
                          ],
                        ),
                      ),
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 32,
                      child: _Fade(shown: shown, child: _controls(context, state, type)),
                    ),
                  ],
                );
              },
            );
          }),
        ),
      ),
    );
  }

  Widget _title(EncoreType type, String text, double size, Color color) => Padding(
        padding: EdgeInsets.symmetric(vertical: size * 0.3),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: type.collectionTitle.copyWith(
            fontSize: size,
            height: 1.2,
            color: color,
            fontWeight: FontWeight.w700,
            fontVariations: const [FontVariation('wght', 700)],
          ),
        ),
      );

  Widget _controls(BuildContext context, PlaybackState state, EncoreType type) {
    Widget round(IconData icon, String label, VoidCallback onPressed, {Color color = _button, double size = 52}) =>
        // Play keeps its guard when it turns into Pause.
        Guarded(
          key: ValueKey(label == 'Pause' ? 'sleep-Play' : 'sleep-$label'),
          onPressed: onPressed,
          builder: (context, press) => IconButton(
            tooltip: label,
            onPressed: press,
            style: IconButton.styleFrom(backgroundColor: color, foregroundColor: _icon, fixedSize: Size(size, size)),
            icon: Icon(icon, size: size * 0.45),
          ),
        );
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        round(Icons.skip_previous_rounded, 'Previous song', _player.previous),
        round(
          state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          state.playing ? 'Pause' : 'Play',
          _player.togglePlayPause,
          color: _play,
          size: 64,
        ),
        round(Icons.skip_next_rounded, 'Next song', _player.next),
        ValueListenableBuilder<SleepTimer?>(
          valueListenable: _player.sleepTimer,
          builder: (context, timer, _) => TextButton.icon(
            style: TextButton.styleFrom(backgroundColor: _button, foregroundColor: _icon, minimumSize: const Size(0, 52)),
            onPressed: () => unawaited(showSleepTimer(context)),
            icon: const Icon(Icons.bedtime_rounded, size: 20),
            label: Text(timer == null ? 'Sleep timer' : sleepSummary(context, timer)),
          ),
        ),
        round(Icons.close_rounded, 'Leave Sleep mode', () => _leave(context)),
      ],
    );
  }
}
