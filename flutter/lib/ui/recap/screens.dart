// The recap's screens (the Android app's ui/recap/RecapScreens.kt), laid out for a
// window.
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';

import '../../player/recap_snippet.dart';
import '../../recap/colours.dart';
import '../../recap/document.dart';
import '../../recap/library.dart';
import '../../recap/pages.dart';
import '../material.dart';
import 'layout.dart';
import 'parts.dart';
import 'share.dart';

/// What the story is doing, for a screen to draw.
@immutable
class RecapStatus {
  const RecapStatus({
    this.still = false,
    this.accessible = false,
    this.soundOn = true,
    this.hearing,
    this.sound = SnippetState.silent,
    this.paused = false,
    this.chromeHidden = false,
    this.startOver = false,
    this.saving = false,
    this.saved = false,
  });

  /// Motion is off: nothing moves by itself.
  final bool still;

  /// A screen reader is in use: buttons step through the screens.
  final bool accessible;
  final bool soundOn;

  /// The song this screen's sound is on.
  final String? hearing;
  final SnippetState sound;
  final bool paused;

  /// The mouse held down: the top controls hide.
  final bool chromeHidden;

  /// Resumed part way: "Start over" is offered.
  final bool startOver;
  final bool saving;
  final bool saved;

  bool playing(String? key) => key != null && key == hearing && soundOn && !paused && sound == SnippetState.playing;

  /// Why a chosen song is quiet; null when it isn't.
  String? note(String? key) {
    if (!soundOn) return 'Sound off';
    if (key == null || key != hearing) return null;
    return switch (sound) { SnippetState.offline => 'Offline', SnippetState.gone => 'Not in your library now', _ => null };
  }
}

/// What a screen's buttons do.
class RecapActions {
  const RecapActions({
    required this.next,
    required this.previous,
    required this.restart,
    required this.close,
    required this.toggleSound,
    required this.hear,
    required this.playAlbum,
    required this.playPlaylist,
    required this.playFrom,
    required this.savePlaylist,
    required this.savePicture,
    required this.toPlaylist,
  });

  final VoidCallback next;
  final VoidCallback previous;
  final VoidCallback restart;
  final VoidCallback close;
  final VoidCallback toggleSound;

  /// A song was chosen to hear: play its snippet, or pause it.
  final void Function(String key) hear;
  final VoidCallback playAlbum;
  final void Function({required bool shuffle}) playPlaylist;
  final void Function(int at) playFrom;
  final VoidCallback savePlaylist;

  /// Saves a share picture; [capture] draws it as a PNG.
  /// [clear] says how high from the window's foot a message must sit to cover none
  /// of the screen's controls.
  final Future<void> Function(
    SharePictureKind kind,
    Future<Uint8List?> Function() capture,
    double Function() clear,
  ) savePicture;
  final VoidCallback toPlaylist;
}

/// What every screen gets.
class _Screen {
  const _Screen(this.view, this.status, this.actions, this.snippet);

  final RecapView view;
  final RecapStatus status;
  final RecapActions actions;
  final ValueListenable<double> snippet;
}

/// Which colours a screen takes.
RecapRole recapRoleOf(RecapPage page) => switch (page) {
      WelcomePage() => RecapRole.welcome,
      ArtistPageData() => RecapRole.artist,
      SongsPageData() => RecapRole.songs,
      AlbumPageData() => RecapRole.album,
      MinutesPageData() => RecapRole.minutes,
      SharePageData() => RecapRole.share,
      PlaylistPageData() => RecapRole.playlist,
    };

/// One screen of the recap, whole: its colours, the progress bar, the top row and the
/// screen itself. Screens cross-fade.
class RecapScreen extends StatelessWidget {
  const RecapScreen({
    required this.view,
    required this.index,
    required this.status,
    required this.actions,
    required this.frame,
    required this.snippet,
    super.key,
  });

  final RecapView view;
  final int index;
  final RecapStatus status;
  final RecapActions actions;

  /// The current screen's time, for the progress bar.
  final ValueListenable<StoryFrame> frame;

  /// How far through its 12 s the sound is.
  final ValueListenable<double> snippet;

  @override
  Widget build(BuildContext context) {
    final at = index.clamp(0, view.pages.length - 1).toInt();
    final page = view.pages[at];
    return AnimatedSwitcher(
      duration: status.still ? Duration.zero : const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(animation), child: child),
      ),
      layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: KeyedSubtree(
        key: ValueKey(at),
        child: RecapSkin(
          tones: view.tones(recapRoleOf(page)),
          child: Builder(
            builder: (context) => Material(
              key: Key('recap-${recapRoleOf(page).name}'),
              color: Theme.of(context).colorScheme.surface,
              child: Zoomed(builder: (context, wide) => _body(context, page, at, wide)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, RecapPage page, int at, bool wide) {
    final scheme = Theme.of(context).colorScheme;
    final segments = RecapPages.segments(view.pages);
    final s = _Screen(view, status, actions, snippet);
    Widget chrome(Widget child) => Opacity(opacity: status.chromeHidden ? 0 : 1, child: child);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (page.seconds != null && segments.length > 1)
          chrome(Padding(
            padding: EdgeInsets.fromLTRB(wide ? 40 : 20, 10, wide ? 40 : 20, 0),
            child: Semantics(
              container: true,
              label: 'Screen ${max(0, segments.indexOf(at)) + 1} of ${segments.length}',
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const Key('recap-segments'),
                  size: const Size(double.infinity, 14),
                  painter: SegmentsPainter(
                    count: segments.length,
                    current: max(0, segments.indexOf(at)),
                    frame: at == index ? frame : null,
                    accent: scheme.primary,
                    track: scheme.outline,
                  ),
                ),
              ),
            ),
          ))
        else
          const SizedBox(height: 24),
        chrome(_TopRow(s, page, wide)),
        Expanded(
          child: switch (page) {
            WelcomePage() => _Welcome(s, wide),
            ArtistPageData() => _Artist(s, page, wide),
            SongsPageData() => _Songs(s, page, wide),
            AlbumPageData() => _Album(s, page, wide),
            MinutesPageData() => _Minutes(s, page, wide),
            SharePageData() => ShareScreen(view: view, page: page, actions: actions, wide: wide),
            PlaylistPageData() => _Playlist(s, page, wide),
          },
        ),
      ],
    );
  }
}

/// The screen's title, then Start over, the sound button and Close.
class _TopRow extends StatelessWidget {
  const _TopRow(this.s, this.page, this.wide);

  final _Screen s;
  final RecapPage page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = switch (page) {
      ArtistPageData() => 'Your top artist',
      final SongsPageData p => RecapWords.songsTitle(p),
      AlbumPageData() => 'Your top album',
      SharePageData() => RecapWords.shareTitle(s.view.recap),
      _ => null,
    };
    final large = page is SongsPageData || page is SharePageData;
    final sound = page is ArtistPageData || page is SongsPageData || page is AlbumPageData;
    Widget button(String tip, IconData icon, VoidCallback onPressed) =>
        IconButton(tooltip: tip, onPressed: onPressed, icon: Icon(icon, color: scheme.onSurfaceVariant));
    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 40 : 28, 8, wide ? 28 : 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Expanded(
              child: title == null
                  ? const SizedBox.shrink()
                  : Headline(
                      title,
                      large ? 34 : 20,
                      color: large ? scheme.onSurface : scheme.primary,
                      maxLines: 2,
                      smallest: large ? 24 : 17,
                      preferOneLine: true,
                      heading: true,
                    ),
            ),
            if (s.status.startOver)
              TextButton(
                onPressed: s.actions.restart,
                style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant, minimumSize: const Size(48, 48)),
                child: Text('Start over', style: recapStyle(14, 700, scheme.onSurfaceVariant)),
              ),
            if (s.status.accessible) ...[
              button('Previous screen', Icons.skip_previous_rounded, s.actions.previous),
              button('Next screen', Icons.skip_next_rounded, s.actions.next),
            ],
            if (sound)
              button(
                s.status.soundOn ? 'Sound on' : 'Sound off',
                s.status.soundOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                s.actions.toggleSound,
              ),
            button('Close your ${s.view.recap.label}', Icons.close_rounded, s.actions.close),
          ],
        ),
      ),
    );
  }
}

class _Next extends StatelessWidget {
  const _Next(this.onPressed, {this.soft = true});

  final VoidCallback onPressed;
  final bool soft;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RecapPill(
      'Next',
      onPressed,
      container: soft ? scheme.primaryContainer : scheme.primary,
      content: soft ? scheme.onPrimaryContainer : scheme.onPrimary,
      height: 52,
    );
  }
}

/// How much more room large text takes, where heights are worked out.
double _growth(BuildContext context) => max(1, MediaQuery.textScalerOf(context).scale(100) / 100);

// ------------------------------------------------------------ 1, welcome

class _Welcome extends StatelessWidget {
  const _Welcome(this.s, this.wide);

  final _Screen s;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final recap = s.view.recap;
    final note = RecapWords.welcomeNote(recap, RecapFormat.countedThrough(recap));
    Widget words(double mark) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Headline(RecapWords.mark(recap), mark, color: scheme.onSurfaceVariant, oneLine: true),
            const SizedBox(height: 2),
            Headline(RecapWords.welcomeTitle(recap), 30, heading: true),
            if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Words(note, 15, 600)),
          ],
        );
    final play = RecapPill(RecapWords.welcomeButton(recap), s.actions.next, icon: Icons.play_arrow_rounded, height: 64);
    final collage = _Collage(s.view, s.status.still);
    if (wide) {
      return Panes(
        artFirst: false,
        art: (width, height) => collage,
        words: (_, _) => [words(128)],
        foot: (_, _) => Align(alignment: Alignment.centerLeft, child: play),
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      // In a short window the mark and the shapes make room, so the way in shows.
      final short = constraints.maxHeight < shortUnder;
      return Narrow(
        middle: (width, height) => ArtGivesWay(
          height: height,
          smallest: short ? 84 : 150,
          largest: 560,
          wordsAtFoot: true,
          art: LayoutBuilder(builder: (context, room) => SizedBox(height: room.maxHeight, child: collage)),
          words: Padding(padding: const EdgeInsets.symmetric(horizontal: 28), child: words(short ? 80 : 128)),
        ),
        foot: Padding(
          padding: EdgeInsets.fromLTRB(28, short ? 10 : 16, 28, short ? 14 : 24),
          child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: play),
        ),
      );
    });
  }
}

/// The covers the welcome and the time listened are made of, as many as there are.
List<RecapImage> collageImages(RecapView view) {
  final p = view.pictures;
  final seen = <String>{};
  return [...p.covers, ?p.album, ...p.songs.values, ?p.artist].where((i) => seen.add(i.file.path)).toList();
}

/// The welcome's four shapes: a turning cookie, a circle, a rounded square and a
/// tall pill.
class _Collage extends StatelessWidget {
  const _Collage(this.view, this.still);

  final RecapView view;
  final bool still;

  static const _width = 390.0;
  static const _height = 420.0;

  @override
  Widget build(BuildContext context) {
    final images = collageImages(view);
    return ExcludeSemantics(
      child: LayoutBuilder(builder: (context, constraints) {
        final scale = min(constraints.maxWidth / _width, constraints.maxHeight / _height);
        Widget at(int i, Rect r, ShapeBorder shape, int? bob) => Positioned(
              left: r.left * scale,
              top: r.top * scale,
              width: r.width * scale,
              height: r.height * scale,
              child: Entrance(
                still: still,
                after: 90 * i,
                child: Drift(
                  still: still,
                  bob: bob,
                  child: RecapPicture(i < images.length ? images[i] : null, shape: shape, variant: i),
                ),
              ),
            );
        return Center(
          child: SizedBox(
            width: _width * scale,
            height: _height * scale,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                at(0, const Rect.fromLTWH(-30, 0, 218, 218), RecapShapes.cookie, null),
                at(1, const Rect.fromLTWH(196, 22, 170, 170), RecapShapes.round, 5000),
                at(2, const Rect.fromLTWH(36, 238, 150, 150), RecapShapes.soft(40 * scale), 6000),
                at(3, const Rect.fromLTWH(206, 218, 150, 200), RecapShapes.round, 4500),
              ],
            ),
          ),
        );
      }),
    );
  }
}

// ------------------------------------------------------------ 2, top artist

class _Artist extends StatelessWidget {
  const _Artist(this.s, this.page, this.wide);

  final _Screen s;
  final ArtistPageData page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final key = s.view.library.artistSong;
    final song = s.view.library.songs[key];
    Widget picture(double size) => SizedBox.square(
          dimension: max(100, size),
          child: Entrance(
            still: s.status.still,
            from: 0.7,
            child: RecapPicture(s.view.pictures.artist, shape: RecapShapes.cookie, label: 'Picture of your top artist'),
          ),
        );
    final chips = RecapWords.artistChips(page.artist);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Headline(page.artist.name, 64, smallest: 26, preferOneLine: true, heading: true),
        const SizedBox(height: 12),
        Entrance(
          still: s.status.still,
          after: 160,
          child: Wrap(spacing: 8, runSpacing: 8, children: [for (final (i, c) in chips.indexed) RecapChip(c, i)]),
        ),
      ],
    );
    final card = key != null && song != null
        ? Entrance(still: s.status.still, after: 260, child: _SnippetCard(s, key, song))
        : null;
    final next = _Next(s.actions.next);
    if (wide) {
      return Panes(
        artFirst: true,
        art: (width, height) => picture(min(width, height)),
        words: (_, _) => [
          words,
          if (card != null) ...[const SizedBox(height: 32), Center(child: card)],
        ],
        foot: (_, _) => Center(child: next),
        gap: card == null ? 32 : 12,
      );
    }
    return WhenShort(builder: (context, short) => Narrow(
      middle: (width, height) => ArtGivesWay(
        height: height,
        smallest: 178,
        largest: 508,
        art: LayoutBuilder(
          builder: (context, room) => Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 24),
            child: Center(heightFactor: 1, child: picture(min(room.maxHeight - 28, width - 48))),
          ),
        ),
        words: Padding(padding: const EdgeInsets.fromLTRB(28, 0, 28, 4), child: words),
      ),
      extra: short && card != null
          ? Padding(padding: const EdgeInsets.fromLTRB(24, 4, 24, 8), child: Center(child: card))
          : null,
      foot: Foot(children: [if (!short) ?card, next]),
    ));
  }
}

/// The song playing under the top artist: its cover, its name, the wavy line and
/// Pause.
class _SnippetCard extends StatelessWidget {
  const _SnippetCard(this.s, this.songKey, this.song);

  final _Screen s;
  final String songKey;
  final Song song;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final playing = s.status.playing(songKey);
    final note = s.status.note(songKey);
    return Material(
      key: const Key('recap-snippet'),
      color: scheme.secondaryContainer,
      borderRadius: BorderRadius.circular(32),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            RecapCover(pictures: s.view.pictures, songKey: songKey, song: song, size: 60, radius: 18, variant: 1),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Headline(song.title, 16, maxLines: 2, smallest: 12),
                  const SizedBox(height: 4),
                  if (note != null)
                    Words(note, 13, 600)
                  else
                    ExcludeSemantics(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: const Size(double.infinity, 10),
                          painter: SnippetWavePainter(
                            progress: s.snippet,
                            playing: playing,
                            still: s.status.still,
                            accent: scheme.primary,
                            track: scheme.outline,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            SquirclePlay(playing: playing, title: song.title, size: 60, radius: 20, onPressed: () => s.actions.hear(songKey)),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ 3, your songs

class _Songs extends StatelessWidget {
  const _Songs(this.s, this.page, this.wide);

  final _Screen s;
  final SongsPageData page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = page.top.first;
    final hero = Stack(
      fit: StackFit.expand,
      children: [
        Entrance(
          still: s.status.still,
          child: RecapPicture(s.view.pictures.songs[first.key], shape: RecapShapes.soft(44), label: 'Cover of your number one song'),
        ),
        Positioned(
          left: 20,
          top: 20,
          child: Semantics(
            container: true,
            label: 'Number 1',
            excludeSemantics: true,
            child: Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              // A shadow keeps the badge apart from a white cover.
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3))],
              ),
              child: Text('1', style: recapStyle(24, 900, scheme.onPrimary, height: 1), textScaler: TextScaler.noScaling),
            ),
          ),
        ),
      ],
    );
    final play = Entrance(
      still: s.status.still,
      after: 160,
      from: 0.4,
      child: SquirclePlay(
        playing: s.status.playing(first.key),
        title: first.title,
        size: 80,
        radius: 28,
        onPressed: () => s.actions.hear(first.key),
      ),
    );
    Widget name(double left) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: EdgeInsets.fromLTRB(left, 14, 108, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Headline(first.title, 28, smallest: 20, preferOneLine: true),
                const SizedBox(height: 2),
                Words(s.status.note(first.key) ?? RecapWords.songLine(first), 15, 600, direction: TextDirection.ltr),
              ],
            ),
          ),
        );
    final rest = page.top.skip(1).toList();
    final rows = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, song) in rest.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 3),
            child: Entrance(
              still: s.status.still,
              after: 120 + 60 * i,
              from: 0.96,
              child: _SongRow(s, song, place: i + 2, first: i == 0, last: i == rest.length - 1),
            ),
          ),
      ],
    );
    if (wide) {
      return Panes(
        artFirst: true,
        art: (width, height) {
          final across = max(min(width, 300.0), min(width, height - 110 * _growth(context)));
          return SizedBox(
            width: across,
            child: RecapScroll(
              builder: (controller) => SingleChildScrollView(
                controller: controller,
                child: ArtGivesWay(
                  height: height,
                  smallest: 150,
                  largest: across,
                  fill: false,
                  art: LayoutBuilder(builder: (context, room) => SizedBox(height: room.maxHeight, child: hero)),
                  words: name(4),
                  overlay: play,
                  overlayInset: 12,
                  overlayDrop: 38,
                ),
              ),
            ),
          );
        },
        words: (_, _) => [rows],
        foot: (_, _) => Center(child: _Next(s.actions.next)),
        gap: 24,
      );
    }
    return Narrow(
      middle: (width, height) => ArtGivesWay(
        height: height,
        smallest: 150,
        largest: min(width - 48, 420),
        art: LayoutBuilder(
          builder: (context, room) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 0),
            child: SizedBox(height: room.maxHeight - 6, child: hero),
          ),
        ),
        words: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            name(28),
            const SizedBox(height: 16),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: rows),
            const SizedBox(height: 4),
          ],
        ),
        overlay: play,
        overlayInset: 36,
        overlayDrop: 38,
      ),
      foot: Foot(children: [_Next(s.actions.next)]),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow(this.s, this.song, {required this.place, required this.first, required this.last});

  final _Screen s;
  final SongEntry song;
  final int place;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = s.status.hearing == song.key;
    return RecapRow(
      key: ValueKey('recap-song-$place'),
      first: first,
      last: last,
      height: 64,
      selected: chosen,
      onTap: () => s.actions.hear(song.key),
      child: Row(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 22),
            child: Text('$place', textAlign: TextAlign.center, style: recapStyle(18, 900, scheme.onSurface)),
          ),
          const SizedBox(width: 14),
          RecapCover(
            pictures: s.view.pictures,
            songKey: song.key,
            song: s.view.library.songs[song.key],
            size: 48,
            radius: 16,
            variant: place - 1,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Words(song.title, 16, 800, color: scheme.onSurface),
                Words((chosen ? s.status.note(song.key) : null) ?? song.artist, 13, 500),
              ],
            ),
          ),
          if (s.status.playing(song.key)) Icon(Icons.pause_rounded, color: scheme.primary, size: 24, semanticLabel: 'Playing'),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ 4, top album

class _Album extends StatelessWidget {
  const _Album(this.s, this.page, this.wide);

  final _Screen s;
  final AlbumPageData page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (number, under) = RecapWords.albumBadge(page);
    Widget art(double size) => SizedBox.square(
          dimension: max(120, size),
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              Entrance(
                still: s.status.still,
                child: RecapPicture(s.view.pictures.album, shape: RecapShapes.soft(56), label: 'Cover of your top album'),
              ),
              Positioned(
                right: -16,
                bottom: -40,
                width: 96,
                height: 96,
                child: Entrance(
                  still: s.status.still,
                  after: 220,
                  from: 0.2,
                  child: Semantics(
                    container: true,
                    label: RecapWords.albumBadgeSays(page),
                    excludeSemantics: true,
                    child: Container(
                      key: const Key('recap-badge'),
                      decoration: ShapeDecoration(color: scheme.tertiary, shape: RecapShapes.badge),
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: 72,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Headline(number, 28, color: scheme.onTertiary, oneLine: true, centred: true, fixed: true),
                            if (under != null)
                              Text(under, style: recapStyle(12, 800, scheme.onTertiary), textScaler: TextScaler.noScaling),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Headline(page.album.name, 52, smallest: 26, preferOneLine: true, heading: true),
        const SizedBox(height: 8),
        Words(RecapWords.albumLine(page), 18, 600, direction: TextDirection.ltr),
      ],
    );
    final library = s.view.library;
    Widget buttons(bool oneRow) => RecapGroup(oneRow: oneRow, [
          if (!library.ready || library.albumSongs.isNotEmpty)
            GroupButton(
              label: 'Play album',
              container: scheme.primary,
              content: scheme.onPrimary,
              weight: 2.05,
              onPressed: library.albumSongs.isEmpty ? null : s.actions.playAlbum,
            ),
          GroupButton(label: 'Next', container: scheme.primaryContainer, content: scheme.onPrimaryContainer, onPressed: s.actions.next),
        ]);
    if (wide) {
      return Panes(
        artFirst: true,
        art: (width, height) => art(min(width - 24, height - 48)),
        words: (_, _) => [words],
        foot: (_, height) => buttons(recapShort(context, height)),
      );
    }
    return WhenShort(builder: (context, short) => Narrow(
      middle: (width, height) => ArtGivesWay(
        height: height,
        smallest: 214,
        largest: 544,
        // The badge hangs below the cover, into the space under it.
        art: LayoutBuilder(
          builder: (context, room) => Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 52),
            child: Center(heightFactor: 1, child: art(min(room.maxHeight - 60, width - 48))),
          ),
        ),
        words: Padding(padding: const EdgeInsets.fromLTRB(28, 0, 28, 4), child: words),
      ),
      foot: Foot(children: [buttons(short)]),
    ));
  }
}

// ------------------------------------------------------------ 5, time listened

class _Minutes extends StatelessWidget {
  const _Minutes(this.s, this.page, this.wide);

  final _Screen s;
  final MinutesPageData page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = RecapWords.minutesLine(page);
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Entrance(
          still: s.status.still,
          from: 0.7,
          child: Headline(RecapFormat.count(page.minutes), 116, color: scheme.primary, oneLine: true),
        ),
        Headline(RecapWords.minutesLabel(page.minutes), 36, maxLines: 2, heading: true),
        if (line != null) Padding(padding: const EdgeInsets.only(top: 8), child: Words(line, 18, 600)),
      ],
    );
    final next = _Next(s.actions.next, soft: false);
    final mosaic = RecapMosaic(view: s.view, still: s.status.still);
    if (wide) {
      return Panes(
        artFirst: false,
        art: (width, height) => SizedBox(height: max(0, min(height - 24, width * 0.86)), child: mosaic),
        words: (_, _) => [words],
        foot: (_, _) => Align(alignment: Alignment.centerLeft, child: next),
      );
    }
    return Narrow(
      middle: (width, height) => ArtGivesWay(
        height: height,
        smallest: 188,
        largest: 408,
        artFirst: false,
        art: LayoutBuilder(
          builder: (context, room) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SizedBox(height: room.maxHeight - 8, child: mosaic),
          ),
        ),
        words: Padding(padding: const EdgeInsets.fromLTRB(28, 16, 28, 28), child: words),
      ),
      foot: Foot(children: [next]),
    );
  }
}

/// Covers in large shapes: a circle beside a rounded square, over a square beside a
/// long pill. With fewer covers, fewer and larger shapes; with none, four
/// stand-ins.
class RecapMosaic extends StatelessWidget {
  const RecapMosaic({required this.view, required this.still, this.gap = 12, super.key});

  final RecapView view;
  final bool still;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final images = collageImages(view);
    final count = images.isEmpty ? 4 : min(images.length, 4);
    Widget piece(int i, ShapeBorder shape, int flex) => Expanded(
          flex: flex,
          child: Entrance(
            still: still,
            after: 100 + 80 * i,
            child: SizedBox.expand(child: RecapPicture(i < images.length ? images[i] : null, shape: shape, variant: i)),
          ),
        );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 190,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                piece(0, count == 1 ? RecapShapes.cookie : RecapShapes.round, 190),
                if (count >= 2) ...[SizedBox(width: gap), piece(1, RecapShapes.soft(44), 140)],
              ],
            ),
          ),
          if (count >= 3) ...[
            SizedBox(height: gap),
            Expanded(
              flex: 120,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (count >= 4) ...[piece(2, RecapShapes.soft(36), 120), SizedBox(width: gap)],
                  piece(count - 1, RecapShapes.round, 210),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ 7, the playlist

class _Playlist extends StatelessWidget {
  const _Playlist(this.s, this.page, this.wide);

  final _Screen s;
  final PlaylistPageData page;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tracks = s.view.library.playlist;
    final recap = s.view.recap;
    Widget art(double size) => Entrance(
          still: s.status.still,
          from: 0.7,
          child: ExcludeSemantics(
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: scheme.primary, shape: RecapShapes.cookie),
              child: SizedBox(
                width: size * 0.7,
                child: Headline(RecapWords.mark(recap), size * 0.42, color: scheme.onPrimary, oneLine: true, centred: true, fixed: true),
              ),
            ),
          ),
        );
    final title = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Headline(RecapWords.playlistTitle(recap, page.closer), 26, smallest: 20, centred: true, heading: true),
          const SizedBox(height: 2),
          Words(RecapWords.playlistLine(page.closer), 14, 600, align: TextAlign.center),
        ],
      ),
    );
    final can = tracks.isNotEmpty;
    Widget buttons(bool oneRow) => RecapGroup(oneRow: oneRow, [
      GroupButton(
        label: 'Play',
        container: scheme.primary,
        content: scheme.onPrimary,
        weight: 2.4,
        onPressed: can ? () => s.actions.playPlaylist(shuffle: false) : null,
      ),
      GroupButton(
        icon: Icons.shuffle_rounded,
        tooltip: 'Shuffle',
        container: scheme.secondaryContainer,
        content: scheme.onSecondaryContainer,
        onPressed: can ? () => s.actions.playPlaylist(shuffle: true) : null,
      ),
      GroupButton(
        icon: s.status.saved ? Icons.check_rounded : Icons.add_rounded,
        tooltip: s.status.saved ? 'Saved to your library' : 'Save to library',
        container: scheme.secondaryContainer,
        content: scheme.onSecondaryContainer,
        onPressed: s.status.saving || s.status.saved || !can ? null : s.actions.savePlaylist,
      ),
    ]);
    final again = RecapPill(
      'Watch again',
      s.actions.restart,
      container: scheme.primaryContainer,
      content: scheme.onPrimaryContainer,
      height: 48,
      minWidth: 184,
    );
    Widget row(BuildContext context, int i) {
      final (key, song) = tracks[i];
      return Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: RecapRow(
          key: ValueKey('recap-track-$i'),
          first: i == 0,
          last: i == tracks.length - 1,
          onTap: () => s.actions.playFrom(i),
          child: Row(
            children: [
              RecapCover(pictures: s.view.pictures, songKey: key, song: song, size: 48, radius: 14, variant: i),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Words(song.title, 16, 800, color: scheme.onSurface),
                    Words(song.artist, 13, 500),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(builder: (context, constraints) {
                final across = min(constraints.maxWidth * 0.8, 320.0);
                final short = recapShort(context, constraints.maxHeight);
                // The art and the title scroll if they must; Play stays under them.
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: LayoutBuilder(
                        builder: (context, above) => RecapScroll(
                          builder: (controller) => SingleChildScrollView(
                            controller: controller,
                            child: ArtGivesWay(
                              height: above.maxHeight,
                              smallest: short ? 100 : 134,
                              largest: across + 14,
                              fill: false,
                              art: LayoutBuilder(
                                builder: (context, room) => Padding(
                                  padding: const EdgeInsets.only(bottom: 14),
                                  child: Center(heightFactor: 1, child: art(max(80, min(room.maxHeight - 14, across)))),
                                ),
                              ),
                              words: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  title,
                                  if (short) ...[const SizedBox(height: 14), Center(child: again)],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    buttons(short),
                    if (!short) ...[const SizedBox(height: 14), Center(child: again)],
                    const SizedBox(height: 16),
                  ],
                );
              }),
            ),
            const SizedBox(width: paneGap),
            Expanded(
              child: RecapScroll(
                builder: (controller) => ListView.builder(
                  controller: controller,
                  padding: const EdgeInsets.only(top: 8, bottom: 24),
                  itemCount: tracks.length,
                  itemBuilder: row,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return LayoutBuilder(builder: (context, constraints) {
      final height = constraints.maxHeight;
      final size = max(150.0, min(min(constraints.maxWidth - 78, height * 0.44), 340.0));
      final growth = _growth(context);
      // Whether Play would be below the fold under the art: then it takes the foot,
      // and "Watch again" follows the songs.
      final pinned = size + 100 + 80 * growth + (growth < 1.4 ? 64 : 172) + 48 * growth + 24 > height;
      final list = RecapScroll(
        builder: (controller) => CustomScrollView(
          controller: controller,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    Center(child: art(size)),
                    const SizedBox(height: 14),
                    title,
                    const SizedBox(height: 20),
                    if (!pinned) ...[
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: buttons(false)),
                      const SizedBox(height: 20),
                    ],
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(itemCount: tracks.length, itemBuilder: row),
            ),
            if (pinned) SliverToBoxAdapter(child: Foot(children: [again])),
          ],
        ),
      );
      return Column(
        children: [
          Expanded(child: list),
          Foot(children: [if (pinned) SizedBox(width: double.infinity, child: buttons(true)) else again]),
        ],
      );
    });
  }
}
