// Share (the Android app's ui/recap/RecapShare.kt): the 9:16 pictures made from the
// screens, in a carousel, saved to a file this computer's person chooses. Nothing is
// sent anywhere.
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_controller.dart';
import '../../recap/colours.dart';
import '../../recap/library.dart';
import '../../recap/pages.dart';
import '../material.dart';
import 'layout.dart';
import 'parts.dart';
import 'screens.dart';

/// The pictures are designed at 270 by 480 and saved at 1080 by 1920 pixels (9:16).
const pictureSize = Size(270, 480);
const pictureScale = 4.0;

/// A carousel card to the side is a pill this wide.
const _peek = 40.0;
const _apart = 8.0;

RecapRole pictureRole(SharePictureKind kind) => switch (kind) {
      SharePictureKind.artist => RecapRole.artist,
      SharePictureKind.songs => RecapRole.songs,
      SharePictureKind.album => RecapRole.album,
      SharePictureKind.minutes => RecapRole.minutes,
    };

class ShareScreen extends ConsumerStatefulWidget {
  const ShareScreen({required this.view, required this.page, required this.actions, required this.wide, super.key});

  final RecapView view;
  final SharePageData page;
  final RecapActions actions;
  final bool wide;

  @override
  ConsumerState<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends ConsumerState<ShareScreen> with SingleTickerProviderStateMixin {
  /// Which card is in the middle, between two while it moves.
  late final AnimationController _at =
      AnimationController.unbounded(vsync: this, duration: const Duration(milliseconds: 350));
  int _chosen = 0;
  final _boundaries = {for (final kind in SharePictureKind.values) kind: GlobalKey()};
  final _dots = GlobalKey();

  /// From the window's foot to above the dots, the highest of the controls down
  /// there; never past the window's middle (a short window scrolls).
  double _clearOfDots() {
    if (!mounted) return 0;
    final box = _dots.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return 0;
    final view = View.of(context);
    final height = view.physicalSize.height / view.devicePixelRatio;
    return (height - box.localToGlobal(Offset.zero).dy).clamp(0.0, height * 0.55).toDouble();
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  void _show(int i) {
    final to = i.clamp(0, widget.page.pictures.length - 1).toInt();
    setState(() => _chosen = to);
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = to.toDouble();
    } else {
      _at.animateTo(to.toDouble(), curve: Curves.easeOutCubic);
    }
  }

  /// The picture as a PNG, drawn at its full size whatever the card's is on screen.
  Future<Uint8List?> _capture(SharePictureKind kind) async {
    if (!mounted) return null;
    final p = widget.view.pictures;
    final first = widget.view.page<SongsPageData>()?.top.first.key;
    final needed = switch (kind) {
      SharePictureKind.artist => [?p.artist],
      SharePictureKind.songs => [?p.songs[first]],
      SharePictureKind.album => [?p.album],
      SharePictureKind.minutes => collageImages(widget.view).take(4).toList(),
    };
    for (final image in needed) {
      if (!mounted) return null;
      await precacheImage(recapProvider(image), context, onError: (_, _) {});
    }
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _boundaries[kind]?.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: pictureScale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = ref.watch(appProvider.select((s) => s.appName));
    final pictures = widget.page.pictures;
    final hasPlaylist = widget.view.page<PlaylistPageData>() != null;
    final growth = max(1.0, MediaQuery.textScalerOf(context).scale(100) / 100);

    Widget save(bool oneRow) => RecapGroup(oneRow: oneRow, [
          GroupButton(
            label: 'Save',
            container: scheme.primary,
            content: scheme.onPrimary,
            onPressed: widget.view.pictures.ready
                ? () {
                    final kind = pictures[_chosen.clamp(0, pictures.length - 1).toInt()];
                    widget.actions.savePicture(kind, () => _capture(kind), _clearOfDots);
                  }
                : null,
          ),
        ]);
    final words = hasPlaylist ? RecapWords.playlistButton(widget.view.recap) : 'Watch again';
    final onward = TextButton(
      onPressed: hasPlaylist ? widget.actions.toPlaylist : widget.actions.restart,
      style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant, minimumSize: const Size(48, 48)),
      child: Text(words, textAlign: TextAlign.center, style: recapStyle(15, 800, scheme.onSurfaceVariant)),
    );
    final beside = widget.wide && growth < 1.4;
    final onwardTall = max(48.0, 24 * growth + 16);
    final footTall = RecapGroup.height * (growth < 1.4 ? 1 : min(growth, 1.6)) + onwardTall + 32;

    return LayoutBuilder(builder: (context, constraints) {
      // Save is always whole at the foot. In a short window the way onward leaves
      // the foot for the room above, which scrolls when it must.
      final short = !beside && constraints.maxHeight - footTall < 190;
      final Widget foot = beside
          ? Padding(
              padding: const EdgeInsets.fromLTRB(40, 12, 40, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [SizedBox(width: 320, child: save(false)), const SizedBox(width: 24), Flexible(child: onward)],
              ),
            )
          : Foot(children: [SizedBox(width: double.infinity, child: save(short)), if (!short) onward]);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, room) => RecapScroll(
                builder: (controller) => SingleChildScrollView(
                  controller: controller,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: max(180.0, room.maxHeight - (short ? onwardTall : 0)),
                        child: _carousel(context, brand),
                      ),
                      if (short) Center(child: onward),
                    ],
                  ),
                ),
              ),
            ),
          ),
          foot,
        ],
      );
    });
  }

  Widget _carousel(BuildContext context, String brand) {
    final scheme = Theme.of(context).colorScheme;
    final pictures = widget.page.pictures;
    return LayoutBuilder(builder: (context, constraints) {
      final room = max(120.0, constraints.maxHeight - 44);
      final width = min(min(room * pictureSize.aspectRatio, constraints.maxWidth * 0.68), 360.0);
      final height = width / pictureSize.aspectRatio;
      final middle = (constraints.maxWidth - width) / 2;
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GestureDetector(
            onHorizontalDragUpdate: (d) => _at.value =
                (_at.value - d.delta.dx / (width + _apart)).clamp(-0.3, pictures.length - 0.7).toDouble(),
            onHorizontalDragEnd: (_) => _show(_at.value.round()),
            child: SizedBox(
              width: constraints.maxWidth,
              height: height,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  for (final (i, kind) in pictures.indexed)
                    _Card(
                      key: ValueKey(kind),
                      at: _at,
                      index: i,
                      middle: middle,
                      width: width,
                      height: height,
                      pill: widget.view.tones(pictureRole(kind)).containerHigh,
                      label: RecapWords.pictureSays(kind),
                      onTap: () => _show(i),
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: RepaintBoundary(
                          key: _boundaries[kind],
                          child: SharePicture(view: widget.view, kind: kind, brand: brand),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            key: _dots,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, kind) in pictures.indexed)
                Semantics(
                  button: true,
                  selected: i == _chosen,
                  label: RecapWords.pictureSays(kind),
                  child: InkWell(
                    key: Key('recap-dot-${kind.name}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _show(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        width: i == _chosen ? 28 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _chosen ? scheme.primary : scheme.outline,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    });
  }
}

/// One card of the carousel: whole in the middle; to the side, only a narrow pill of
/// the edge nearest the middle, in the picture's own colour.
class _Card extends StatelessWidget {
  const _Card({
    required this.at,
    required this.index,
    required this.middle,
    required this.width,
    required this.height,
    required this.pill,
    required this.label,
    required this.onTap,
    required this.child,
    super.key,
  });

  final Animation<double> at;
  final int index;
  final double middle;
  final double width;
  final double height;
  final Color pill;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: at,
        child: child,
        builder: (context, child) {
          final offset = index - at.value;
          final away = offset.abs().clamp(0.0, 1.0).toDouble();
          // Only the cards next to the middle one show.
          final shows = (2 - offset.abs()).clamp(0.0, 1.0).toDouble();
          // The first step from the middle is a whole card wide; every step past it
          // only a pill, so the pills stay beside their neighbours while the cards move.
          final near = offset.clamp(-1.0, 1.0).toDouble();
          return Positioned(
            left: middle + near * (width + _apart) + (offset - near) * (_peek + _apart),
            top: 0,
            width: width,
            height: height,
            child: IgnorePointer(
              ignoring: shows == 0,
              child: Opacity(
                opacity: shows,
                child: ClipRRect(
                  clipper: _Peek(away, keepsLeft: offset > 0),
                  child: Semantics(
                    label: label,
                    button: away > 0.5,
                    excludeSemantics: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onTap,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          child!,
                          if (away > 0) IgnorePointer(child: ColoredBox(color: pill.withValues(alpha: away))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
}

class _Peek extends CustomClipper<RRect> {
  const _Peek(this.away, {required this.keepsLeft});

  final double away;
  final bool keepsLeft;

  @override
  RRect getClip(Size size) {
    final width = min(size.width, size.width + (_peek - size.width) * away);
    final left = keepsLeft ? 0.0 : size.width - width;
    return RRect.fromRectAndRadius(Rect.fromLTWH(left, 0, width, size.height), Radius.circular(40 - 20 * away));
  }

  @override
  bool shouldReclip(_Peek old) => old.away != away || old.keepsLeft != keepsLeft;
}

/// One share picture, at its design size. Its words keep that size whatever the text
/// setting.
class SharePicture extends StatelessWidget {
  const SharePicture({required this.view, required this.kind, required this.brand, super.key});

  final RecapView view;
  final SharePictureKind kind;

  /// The app's name, at the foot.
  final String brand;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
        size: pictureSize,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
          child: RecapSkin(
            tones: view.tones(pictureRole(kind)),
            child: Builder(builder: _picture),
          ),
        ),
      );

  Widget _picture(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = RecapWords.pictureLabel(view.recap, kind);
    final first = _Line(label, 13, 800, scheme.tertiary, gap: 0);
    final last = _Line(brand, 12, 900, scheme.primary, gap: 14);
    switch (kind) {
      case SharePictureKind.artist:
        final page = view.page<ArtistPageData>();
        if (page == null) return const SizedBox.shrink();
        return _ArtAndWords(art: RecapPicture(view.pictures.artist), lines: [
          first,
          _Line(page.artist.name, 34, 900, scheme.onSurface, big: true),
          _Line('${RecapWords.listened(page.artist.listenedMs)} together', 14, 600, scheme.onSurfaceVariant),
          last,
        ]);
      case SharePictureKind.songs:
        final page = view.page<SongsPageData>();
        if (page == null) return const SizedBox.shrink();
        return _ArtAndWords(art: RecapPicture(view.pictures.songs[page.top.first.key]), lines: [
          first,
          for (final (i, song) in page.top.indexed) ...[
            _Line(song.title, 14, 800, scheme.onSurface, number: '${i + 1}', numberColour: scheme.primary, gap: i == 0 ? 8 : 6),
            _Line(song.artist, 11, 500, scheme.onSurfaceVariant, number: '', gap: 0),
          ],
          last,
        ]);
      case SharePictureKind.album:
        final page = view.page<AlbumPageData>();
        if (page == null) return const SizedBox.shrink();
        return _ArtAndWords(art: RecapPicture(view.pictures.album), lines: [
          first,
          _Line(page.album.name, 30, 900, scheme.onSurface, big: true),
          _Line(page.album.artist, 14, 700, scheme.onSurface),
          _Line(RecapWords.albumBadgeSays(page), 13, 600, scheme.onSurfaceVariant),
          last,
        ]);
      case SharePictureKind.minutes:
        final page = view.page<MinutesPageData>();
        if (page == null) return const SizedBox.shrink();
        return ColoredBox(
          color: scheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(label, style: recapStyle(13, 800, scheme.tertiary)),
                const SizedBox(height: 10),
                Headline(RecapFormat.count(page.minutes), 72, color: scheme.primary, oneLine: true, fixed: true),
                Headline(RecapWords.minutesLabel(page.minutes), 24, maxLines: 2, fixed: true),
                const SizedBox(height: 18),
                Expanded(child: RecapMosaic(view: view, still: true, gap: 8)),
                const SizedBox(height: 18),
                Text(brand, style: recapStyle(12, 900, scheme.primary)),
              ],
            ),
          ),
        );
    }
  }
}

/// One line of a picture's words.
class _Line {
  const _Line(this.text, this.size, this.weight, this.colour, {this.gap = 4, this.number, this.numberColour, this.big = false});

  final String text;
  final double size;
  final int weight;
  final Color colour;

  /// Space above it.
  final double gap;

  /// A place in a list ('' for the line under it): the words start after it.
  final String? number;
  final Color? numberColour;
  final bool big;

  static const numberWidth = 18.0;

  TextStyle style(double scale) {
    final s = max(6.0, size * scale);
    return recapStyle(s, weight, colour,
        height: big ? 1.06 : (tightScript(text) ? 1.3 : 1.45), spacing: big && tightScript(text) ? -0.015 * s : 0);
  }
}

/// Art above, words below; the art gives way as far as the words need, and long names
/// make the words smaller instead of being cut off.
class _ArtAndWords extends StatelessWidget {
  const _ArtAndWords({required this.art, required this.lines});

  final Widget art;
  final List<_Line> lines;

  static const _scales = [1.0, 0.86, 0.74, 0.63, 0.54, 0.46, 0.4];
  static const _pad = EdgeInsets.symmetric(horizontal: 22, vertical: 18);

  /// The most of the picture the words take.
  static const _most = 0.76;

  double _fit() {
    final painter = TextPainter(textDirection: TextDirection.ltr);
    var chosen = _scales.last;
    for (final scale in _scales) {
      var height = _pad.vertical;
      var whole = true;
      for (final line in lines) {
        final width = pictureSize.width - _pad.horizontal - (line.number == null ? 0 : _Line.numberWidth);
        painter
          ..text = TextSpan(text: line.text, style: line.style(scale))
          ..textDirection = directionOf(line.text)
          ..layout(maxWidth: width);
        height += line.gap * scale + painter.height;
        if (line.big) {
          final first = painter.getLineBoundary(const TextPosition(offset: 0)).end;
          if (painter.computeLineMetrics().length > 2 || (first < line.text.length && breaksAWord(line.text, [first, line.text.length]))) {
            whole = false;
          }
        }
      }
      if (whole && height <= pictureSize.height * _most) {
        chosen = scale;
        break;
      }
    }
    painter.dispose();
    // A name too long even at the smallest sizes wraps over more lines.
    return chosen;
  }

  Widget _words(double scale) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            Padding(
              padding: EdgeInsets.only(top: line.gap * scale),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (line.number case final number?)
                    SizedBox(
                      width: _Line.numberWidth,
                      child: Text(number, style: recapStyle(max(6.0, 14 * scale), 900, line.numberColour ?? line.colour)),
                    ),
                  Expanded(
                    child: Text(line.text, textAlign: TextAlign.left, textDirection: directionOf(line.text), style: line.style(scale)),
                  ),
                ],
              ),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scale = _fit();
    return ColoredBox(
      color: scheme.surfaceContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: art),
          // Whatever the names, the words stay inside the picture: the last resort
          // is to draw them all a little smaller.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: pictureSize.height * 0.86),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topLeft,
              child: SizedBox(width: pictureSize.width, child: Padding(padding: _pad, child: _words(scale))),
            ),
          ),
        ],
      ),
    );
  }
}
