import 'dart:async';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../player/player_controller.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'lyric_picture.dart';
import 'material.dart';
import 'seen.dart';

/// A song's lyrics (`lyrics`), kept by the core, so offline once fetched.
final lyricsProvider = FutureProvider.autoDispose.family<SongLyrics?, int>(
  (ref, id) {
    // A library sync may bring new ones.
    ref.watch(syncProvider.select((s) => s.generation));
    return ref.watch(coreProvider).lyrics(songId: id);
  },
  retry: (_, _) => null,
);

/// What the lyrics view shows (board 17, Lyrics), kept on this computer.
@immutable
class LyricsLook {
  const LyricsLook({this.words = true, this.translation = true, this.romanization = true, this.size = 'standard'});

  /// Word-by-word highlighting, where the lyrics time each word.
  final bool words;
  final bool translation;
  final bool romanization;

  /// "small", "standard" or "large".
  final String size;

  double get scale => switch (size) { 'small' => 0.85, 'large' => 1.2, _ => 1 };

  LyricsLook copyWith({bool? words, bool? translation, bool? romanization, String? size}) => LyricsLook(
        words: words ?? this.words,
        translation: translation ?? this.translation,
        romanization: romanization ?? this.romanization,
        size: size ?? this.size,
      );

  @override
  bool operator ==(Object other) =>
      other is LyricsLook &&
      other.words == words &&
      other.translation == translation &&
      other.romanization == romanization &&
      other.size == size;

  @override
  int get hashCode => Object.hash(words, translation, romanization, size);
}

class LyricsLooks extends Notifier<LyricsLook> {
  @override
  LyricsLook build() {
    final kept = ref.read(preferencesProvider);
    return LyricsLook(
      words: kept.lyricsWords,
      translation: kept.lyricsTranslation,
      romanization: kept.lyricsRomanization,
      size: kept.lyricsSize,
    );
  }

  void set(LyricsLook look) {
    ref.read(preferencesProvider)
      ..lyricsWords = look.words
      ..lyricsTranslation = look.translation
      ..lyricsRomanization = look.romanization
      ..lyricsSize = look.size;
    state = look;
  }
}

final lyricsLookProvider = NotifierProvider<LyricsLooks, LyricsLook>(LyricsLooks.new);

/// A line lights a moment before it is sung (the Android app's lead).
const lyricLeadMs = 150;

/// The line being sung at `positionMs`, or -1 before the first.
int lyricIndex(SongLyrics lyrics, int positionMs) =>
    lyrics.lines.lastIndexWhere((l) => l.startMs != null && l.startMs! <= positionMs + lyricLeadMs);

/// Whether the lines follow the song.
bool lyricsFollow(SongLyrics lyrics) =>
    !lyrics.instrumental && lyrics.syncLevel != LyricsSync.unsynced && lyrics.lines.isNotEmpty;

/// How far a word is filled at `positionMs`, 0 to 1.
double wordFill(int startMs, int endMs, int positionMs) {
  if (positionMs <= startMs) return 0;
  if (positionMs >= endMs || endMs <= startMs) return 1;
  return (positionMs - startMs) / (endMs - startMs);
}

/// The silence being played at `positionMs`, or null.
LyricGap? gapAt(SongLyrics lyrics, int positionMs) {
  for (final g in lyrics.gaps) {
    if (positionMs >= g.startMs && positionMs < g.endMs - lyricLeadMs) return g;
  }
  return null;
}

/// Board 10: the lyrics of the song playing.
class LyricsView extends ConsumerWidget {
  const LyricsView({this.large = false, this.edge, super.key});

  /// The full-window size.
  final bool large;

  /// The solid colour behind the lines, when they should fade into it at the top
  /// and bottom rather than be cut there.
  final Color? edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final look = ref.watch(lyricsLookProvider);
    return PlayerSelect<Song?>(
      player: player,
      select: (state) => state.current?.song,
      builder: (context, song) {
        if (song == null) {
          return const Center(child: EmptyState('Nothing is playing', 'Pick something from your library.'));
        }
        final lyrics = ref.watch(lyricsProvider(song.id));
        return lyrics.when(
          loading: () => const _Loading(),
          error: (e, _) => Center(
            child: EmptyState(
              "The lyrics couldn't be read",
              e is ApiError ? e.message : 'Try again.',
              action: TextButton(onPressed: () => ref.invalidate(lyricsProvider(song.id)), child: const Text('Try again')),
            ),
          ),
          data: (l) {
            if (l == null || (l.lines.isEmpty && !l.instrumental)) return _None(song: song);
            if (l.instrumental) return _Instrumental(title: song.title);
            return LyricPicks(
              key: ValueKey('picks-${song.id}'),
              song: song,
              lines: [for (final line in l.lines) line.text],
              builder: (context, picked, hold, toggle) => !lyricsFollow(l)
                  ? _Plain(lyrics: l, look: look, large: large, edge: edge, picked: picked, hold: hold, toggle: toggle)
                  : _Synced(
                      key: ValueKey(song.id),
                      player: player,
                      lyrics: l,
                      look: look,
                      large: large,
                      edge: edge,
                      picked: picked,
                      hold: hold,
                      toggle: toggle,
                    ),
            );
          },
        );
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Loading lyrics',
      child: Padding(
        key: const Key('lyrics-loading'),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final w in const [0.7, 0.5, 0.8, 0.6, 0.4])
              Flexible(
                child: FractionallySizedBox(
                  widthFactor: w,
                  child: Container(
                    height: 20,
                    margin: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(color: scheme.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _None extends ConsumerStatefulWidget {
  const _None({required this.song});

  final Song song;

  @override
  ConsumerState<_None> createState() => _NoneState();
}

class _NoneState extends ConsumerState<_None> {
  bool _searching = false;
  String? _said;

  bool get _online {
    try {
      return ref.read(coreProvider).onlineLyrics().state == OnlineLyricsState.ready;
    } on ApiError {
      return false;
    }
  }

  Future<void> _search() async {
    setState(() => _searching = true);
    String? said;
    try {
      final found = await ref.read(coreProvider).refreshLyrics(songId: widget.song.id);
      if (found == null) said = 'Still no lyrics found';
    } on ApiError catch (e) {
      said = e.message;
    }
    if (!mounted) return;
    setState(() {
      _searching = false;
      _said = said;
    });
    if (said == null) ref.invalidate(lyricsProvider(widget.song.id));
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: EmptyState(
        'No lyrics for this song',
        _said ?? widget.song.title,
        action: _online
            ? TextButton(onPressed: _searching ? null : _search, child: Text(_searching ? 'Searching' : 'Search again'))
            : null,
      ),
    );
  }
}

class _Instrumental extends StatelessWidget {
  const _Instrumental({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LyricDots(fill: 1),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: type.sectionHeader.copyWith(color: scheme.onSurface)),
          Text('Instrumental', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Unsynced: a plain scroll, no highlight, and a "Not synced" tag.
class _Plain extends StatelessWidget {
  const _Plain({
    required this.lyrics,
    required this.look,
    required this.large,
    required this.edge,
    required this.picked,
    required this.hold,
    required this.toggle,
  });

  final SongLyrics lyrics;
  final LyricsLook look;
  final bool large;
  final Color? edge;
  final Set<int>? picked;
  final void Function(int) hold;
  final void Function(int) toggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    final style = _lineStyle(context, large).copyWith(color: scheme.onSurface, fontSize: (large ? 28 : 20) * look.scale);
    return _Edges(
      edge,
      ListView(
        key: const Key('lyrics'),
        padding: const EdgeInsets.all(24),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
              child: Text('Not synced', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
            ),
          ),
          const SizedBox(height: 12),
          for (final (i, l) in lyrics.lines.indexed)
            Material(
              color: (picked?.contains(i) ?? false) ? scheme.secondaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onLongPress: () => hold(i),
                onSecondaryTap: () => hold(i),
                onTap: picked == null ? null : () => toggle(i),
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4), child: Text(l.text, style: style)),
              ),
            ),
          if (lyrics.provider case final p?) _From(p),
        ],
      ),
    );
  }
}

/// Lines fading out at the top and bottom: two still gradients of the background's
/// own colour painted over them. A mask over the lines themselves would need an
/// off-screen layer redrawn on every frame.
class _Edges extends StatelessWidget {
  const _Edges(this.colour, this.child);

  static const _top = 40.0;
  static const _bottom = 72.0;

  final Color? colour;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = colour;
    if (c == null) return child;
    Widget fade(Alignment from, Alignment to) => IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(begin: from, end: to, colors: [c, c.withValues(alpha: 0)])),
          ),
        );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(top: 0, left: 0, right: 0, height: _top, child: fade(Alignment.topCenter, Alignment.bottomCenter)),
        Positioned(bottom: 0, left: 0, right: 0, height: _bottom, child: fade(Alignment.bottomCenter, Alignment.topCenter)),
      ],
    );
  }
}

class _From extends StatelessWidget {
  const _From(this.provider);

  final String provider;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24),
        child: Text(
          'Lyrics from $provider',
          style: EncoreType.of(context).caption.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
}

TextStyle _lineStyle(BuildContext context, bool large, [double scale = 1]) =>
    EncoreType.of(context).collectionTitle.copyWith(
      fontSize: (large ? 40 : 26) * scale,
      height: 1.25,
      fontWeight: FontWeight.w700,
      fontVariations: const [FontVariation('wght', 700)],
    );

/// Three dots that fill one by one through a silence.
class LyricDots extends StatelessWidget {
  const LyricDots({required this.fill, this.color, super.key});

  /// 0 to 1 through the silence.
  final double fill;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurface;
    return Semantics(
      label: 'Instrumental break',
      child: Row(
        key: const Key('lyric-dots'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.withValues(alpha: 0.25 + 0.75 * (fill * 3 - i).clamp(0.0, 1.0)),
              ),
            ),
        ],
      ),
    );
  }
}

class _Synced extends StatefulWidget {
  const _Synced({
    required this.player,
    required this.lyrics,
    required this.look,
    required this.large,
    required this.edge,
    required this.picked,
    required this.hold,
    required this.toggle,
    super.key,
  });

  final PlayerController player;
  final SongLyrics lyrics;
  final LyricsLook look;
  final bool large;
  final Color? edge;

  /// The lines picked for a picture, or null.
  final Set<int>? picked;
  final void Function(int) hold;
  final void Function(int) toggle;

  @override
  State<_Synced> createState() => _SyncedState();
}

class _SyncedState extends State<_Synced> with Seen {
  /// Scrolling by hand pauses the following this long (board 30, item 7).
  static const _byHand = Duration(seconds: 4);

  /// The "Back to" pill (board 10, item 7).
  static const _pill = Duration(seconds: 4);

  /// The sung line sits this far down the view.
  static const _from = 0.3;

  /// While a word or a gap's dots fill, about 30 times a second; between them only
  /// often enough to catch the next line. Only what listens is drawn again.
  static const _filling = Duration(milliseconds: 33);
  static const _waiting = Duration(milliseconds: 100);

  Timer? _clock;
  Duration? _every;
  late final ValueNotifier<int> _position = ValueNotifier(widget.player.smoothPositionMs);
  late final List<GlobalKey> _keys = [for (final _ in widget.lyrics.lines) GlobalKey()];
  final _scroll = ScrollController();
  int _current = -1;
  LyricGap? _gap;
  final _dots = GlobalKey();
  Timer? _handTimer;
  Timer? _backTimer;
  int? _back;

  @override
  void initState() {
    super.initState();
    _current = lyricIndex(widget.lyrics, _position.value);
    _gap = gapAt(widget.lyrics, _position.value);
    widget.player.state.addListener(_changed);
    _run();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  /// A clock only while the song moves and the lyrics can be seen.
  void _run() {
    final moving = seen && widget.player.state.value.playing;
    final line = _current < 0 || _current >= widget.lyrics.lines.length ? null : widget.lyrics.lines[_current];
    final fills = _gap != null ||
        (widget.look.words && line != null && (line.words.isNotEmpty || line.background.isNotEmpty));
    final every = !moving ? null : (fills ? _filling : _waiting);
    if (every == _every) return;
    _every = every;
    _clock?.cancel();
    _clock = every == null ? null : Timer.periodic(every, (_) => _tick());
  }

  @override
  void didUpdateWidget(_Synced old) {
    super.didUpdateWidget(old);
    if (old.look != widget.look) _run();
  }

  @override
  void seenChanged() {
    _run();
    // Back on screen: where the song is now.
    if (seen) WidgetsBinding.instance.addPostFrameCallback((_) => _tick());
  }

  void _changed() {
    _run();
    _tick();
  }

  void _tick() {
    if (!mounted) return;
    final at = widget.player.smoothPositionMs;
    _position.value = at;
    final line = lyricIndex(widget.lyrics, at);
    final gap = gapAt(widget.lyrics, at);
    if (line == _current && gap == _gap) return;
    final moved = line != _current;
    _closeUp(gap, line);
    setState(() {
      _current = line;
      _gap = gap;
    });
    _run();
    if (moved) WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  /// Dots leaving from above the sung line would lift every line below them by their
  /// height at once, so the view scrolls back by as much and nothing seems to move.
  void _closeUp(LyricGap? next, int line) {
    final was = _gap;
    if (was == null || next == was || !_scroll.hasClients || (was.afterLine ?? -1) >= line) return;
    final height = _dots.currentContext?.size?.height;
    if (height == null) return;
    _scroll.position.correctBy(-min(height, _scroll.position.pixels));
  }

  void _follow({bool jump = false}) {
    // The words stay put while lines are being picked.
    if (!mounted || widget.picked != null || (_handTimer?.isActive ?? false) || _keys.isEmpty) return;
    final context = _keys[_current < 0 ? 0 : _current].currentContext;
    if (context == null) return;
    unawaited(Scrollable.ensureVisible(
      context,
      alignment: _from,
      duration: jump || MediaQuery.disableAnimationsOf(this.context) ? Duration.zero : const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
    ));
  }

  void _scrolledByHand() {
    _handTimer?.cancel();
    _handTimer = Timer(_byHand, _follow);
  }

  void _seek(int index, int startMs) {
    final was = widget.player.state.value.positionMs;
    widget.player.tapLyricLine(index, startMs);
    _handTimer?.cancel();
    _backTimer?.cancel();
    _backTimer = Timer(_pill, () => setState(() => _back = null));
    setState(() => _back = was);
    _tick();
  }

  void _goBack() {
    final to = _back;
    if (to == null) return;
    _backTimer?.cancel();
    widget.player.seek(to);
    setState(() => _back = null);
    _tick();
  }

  @override
  void dispose() {
    widget.player.state.removeListener(_changed);
    _clock?.cancel();
    _handTimer?.cancel();
    _backTimer?.cancel();
    _position.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final gap = _gap;
    Widget dots(LyricGap g) => Padding(
          key: _dots,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ValueListenableBuilder<int>(
              valueListenable: _position,
              builder: (context, at, _) => LyricDots(fill: wordFill(g.startMs, g.endMs, at)),
            ),
          ),
        );
    return Stack(
      children: [
        _Edges(widget.edge, LayoutBuilder(builder: (context, box) {
          return ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: NotificationListener<UserScrollNotification>(
            onNotification: (n) {
              if (n.direction != ScrollDirection.idle) _scrolledByHand();
              return false;
            },
            child: SingleChildScrollView(
              key: const Key('lyrics'),
              // The lines move by themselves: no bar beside them.
              controller: _scroll,
              padding: EdgeInsets.only(
                left: 12,
                right: 12,
                top: box.maxHeight * _from,
                bottom: box.maxHeight * (1 - _from),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (gap != null && gap.afterLine == null) dots(gap),
                  for (var i = 0; i < lyrics.lines.length; i++) ...[
                    _Line(
                      key: _keys[i],
                      line: lyrics.lines[i],
                      state: i == _current && gap == null
                          ? _LineState.now
                          : i <= _current
                              ? _LineState.past
                              : _LineState.next,
                      position: _position,
                      large: widget.large,
                      look: widget.look,
                      // Past lines near the sung one are soft; the rest are far off.
                      blurred: widget.picked == null && i < _current && i >= _current - _Line.softened,
                      picked: widget.picked?.contains(i) ?? false,
                      onHold: () => widget.hold(i),
                      onTap: widget.picked != null
                          ? () => widget.toggle(i)
                          : lyrics.lines[i].startMs == null
                              ? null
                              : () => _seek(i, lyrics.lines[i].startMs!),
                    ),
                    if (gap != null && gap.afterLine == i) dots(gap),
                  ],
                  if (lyrics.provider case final p?) _From(p),
                ],
              ),
            ),
            ),
          );
        })),
        if (_back case final back?)
          Positioned(
            bottom: 12,
            left: 0,
            right: 0,
            child: Center(
              child: FilledButton.tonalIcon(
                key: const Key('lyrics-back'),
                onPressed: _goBack,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: Text('Back to ${formatTime(back)}'),
              ),
            ),
          ),
      ],
    );
  }
}

enum _LineState { past, now, next }

class _Line extends StatelessWidget {
  const _Line({
    required this.line,
    required this.state,
    required this.position,
    required this.large,
    required this.look,
    required this.onTap,
    required this.onHold,
    this.blurred = false,
    this.picked = false,
    super.key,
  });

  /// How many past lines are drawn soft (board 10, item 2).
  static const softened = 5;
  static const _blur = 1.2;

  /// A line brightens or dims as the lines move.
  static const _light = Duration(milliseconds: 450);

  final LyricLine line;
  final _LineState state;
  final ValueNotifier<int> position;
  final bool large;
  final LyricsLook look;
  final VoidCallback? onTap;
  final VoidCallback onHold;
  final bool blurred;
  final bool picked;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(
          end: switch (state) { _LineState.now => 1.0, _LineState.past => 0.4, _LineState.next => 0.55 },
        ),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _light,
        builder: (context, light, _) => _lit(context, light),
      );

  Widget _lit(BuildContext context, double light) {
    final scheme = Theme.of(context).colorScheme;
    final style = _lineStyle(context, large, look.scale);
    final now = state == _LineState.now;
    final opposite = line.side == LyricSide.opposite;
    final align = opposite ? TextAlign.end : TextAlign.start;
    final color = scheme.onSurface.withValues(alpha: light);
    // A soft line is painted through a blur of the glyphs themselves, which costs
    // far less than blurring a layer.
    TextStyle quiet(TextStyle s) => blurred
        ? s.copyWith(
            foreground: Paint()
              ..color = color
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, _blur),
          )
        : s.copyWith(color: color);
    final small = quiet(style.copyWith(fontSize: style.fontSize! * 0.6));
    Widget words(List<LyricWord> list, String text, TextStyle style) {
      if (!now || list.isEmpty || !look.words) {
        return Text(text, textAlign: align, style: quiet(style));
      }
      return Wrap(
        alignment: opposite ? WrapAlignment.end : WrapAlignment.start,
        children: [
          for (final w in list) _Word(word: w, style: style.copyWith(color: color), position: position),
        ],
      );
    }

    return Semantics(
      button: onTap != null,
      selected: now,
      child: Material(
        color: picked ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          onLongPress: onHold,
          onSecondaryTap: onHold,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: opposite ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                AnimatedScale(
                  duration: const Duration(milliseconds: 250),
                  alignment: opposite ? Alignment.centerRight : Alignment.centerLeft,
                  scale: now ? 1 : 0.96,
                  child: words(line.words, line.text, style),
                ),
                // Background voices: smaller and dimmer, while the line is sung.
                if (now)
                  for (final b in line.background)
                    Opacity(opacity: 0.7, child: words(b.words, b.text, style.copyWith(fontSize: style.fontSize! * 0.65))),
                if (line.pronunciation case final p? when look.romanization) Text(p, textAlign: align, style: small),
                if (line.translation case final t? when look.translation) Text(t, textAlign: align, style: small),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A word that fills from left to right across its own sung time, with a soft edge.
class _Word extends StatelessWidget {
  const _Word({required this.word, required this.style, required this.position});

  final LyricWord word;
  final TextStyle style;
  final ValueNotifier<int> position;

  @override
  Widget build(BuildContext context) {
    // The space after a word is part of its box, so syllables of one word touch.
    final text = Text(word.spaceAfter ? '${word.text} ' : word.text, style: style);
    final full = style.color!;
    final dim = full.withValues(alpha: full.a * 0.35);
    return ValueListenableBuilder<int>(
      valueListenable: position,
      child: text,
      builder: (context, at, child) {
        final f = wordFill(word.startMs, word.endMs, at);
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: [full, full, dim, dim],
            stops: [0, (f * 1.1 - 0.1).clamp(0.0, 1.0), (f * 1.1).clamp(0.0, 1.0), 1],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}
