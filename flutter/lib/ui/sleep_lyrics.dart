import 'dart:math';

import '../theme/encore_theme.dart';
import 'material.dart';

/// Sleep mode's lyrics as one strip that glides (the Android app's): the sung line
/// large in the middle, the lines before and after small and faint. When the line
/// changes each moves up to its new place, growing, shrinking, brightening and dimming
/// on the way. Frames are drawn only while it moves, and no layer is made for them:
/// the colour itself fades. A seek over several lines cuts instead of racing through.
class SleepLyrics extends StatefulWidget {
  const SleepLyrics({required this.lines, required this.current, required this.title, required this.size, super.key});

  final List<String> lines;

  /// The line being sung, or -1 before the first, when the song's title stands there.
  final int current;
  final String title;

  /// The sung line's font size.
  final double size;

  static const glide = Duration(milliseconds: 700);

  /// More lines than this at once is a seek.
  static const _jump = 2;

  @override
  State<SleepLyrics> createState() => _SleepLyricsState();
}

class _SleepLyricsState extends State<SleepLyrics> with SingleTickerProviderStateMixin {
  /// Where the strip is, in lines: whole at rest, between two while it glides.
  late final AnimationController _at;

  @override
  void initState() {
    super.initState();
    _at = AnimationController.unbounded(vsync: this, value: widget.current.toDouble());
  }

  @override
  void didUpdateWidget(SleepLyrics old) {
    super.didUpdateWidget(old);
    if (old.current == widget.current) return;
    final to = widget.current.toDouble();
    // Hidden, or with motion off, the lines are simply in their new places.
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled ||
        (to - _at.value).abs() > SleepLyrics._jump) {
      _at.value = to;
    } else {
      _at.animateTo(to, duration: SleepLyrics.glide, curve: Curves.easeInOutCubic);
    }
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  /// The sung line full size, its neighbours small, the rest smaller still.
  static double _scale(int role) => switch (role) { 0 => 1, 1 => 0.58, -1 => 0.55, _ => 0.46 };

  /// Dim warm greys on black; two lines away is already black, so lines come and go
  /// unseen.
  static Color _colour(int role) => switch (role.abs()) {
        0 => const Color(0xFF8F8A80),
        1 => const Color(0xFF3F3C37),
        _ => const Color(0xFF000000),
      };

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    return LayoutBuilder(
      builder: (context, box) => ClipRect(
        child: AnimatedBuilder(
          animation: _at,
          builder: (context, _) {
            final p = _at.value;
            final low = p.floor();
            final part = p - low;
            double between(double Function(int sung) of) => of(low) + (of(low + 1) - of(low)) * part;
            final shown = [
              for (var i = max(-1, low - 2); i <= min(widget.lines.length - 1, low + 3); i++) i,
            ];
            return CustomMultiChildLayout(
              delegate: _Strip(
                shown: shown,
                low: low,
                part: part,
                gap: widget.size * 0.45,
              ),
              children: [
                for (final i in shown)
                  LayoutId(
                    key: ValueKey(i),
                    id: i,
                    child: ExcludeSemantics(
                      excluding: (i - widget.current).abs() > 1,
                      child: Transform.scale(
                        scale: between((sung) => _scale(i - sung)),
                        // A line too long for a short window shrinks until it fits.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: box.maxWidth,
                            child: Text(
                              i < 0 ? widget.title : widget.lines[i],
                              key: i == widget.current ? const Key('sleep-line') : null,
                              textAlign: TextAlign.center,
                              style: type.collectionTitle.copyWith(
                                fontSize: widget.size,
                                height: 1.2,
                                color: Color.lerp(_colour(i - low), _colour(i - low - 1), part),
                                fontWeight: FontWeight.w700,
                                fontVariations: const [FontVariation('wght', 700)],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Stacks the lines round the middle: where each would be with line `low` sung and
/// with the next one sung, and `part` of the way between.
class _Strip extends MultiChildLayoutDelegate {
  _Strip({required this.shown, required this.low, required this.part, required this.gap});

  final List<int> shown;
  final int low;
  final double part;
  final double gap;

  /// The most of the height one line may take.
  static const _most = 0.7;

  @override
  void performLayout(Size size) {
    final sizes = {
      for (final i in shown)
        if (hasChild(i))
          i: layoutChild(i, BoxConstraints(maxWidth: size.width, maxHeight: size.height * _most)),
    };
    double height(int i, int sung) => (sizes[i]?.height ?? 0) * _SleepLyricsState._scale(i - sung);
    // How far below the middle line `i` is when line `sung` is in it.
    double below(int i, int sung) {
      if (i == sung) return 0;
      final way = i > sung ? 1 : -1;
      var at = height(sung, sung) / 2;
      for (var n = sung + way; n != i; n += way) {
        at += gap + height(n, sung);
      }
      return way * (at + gap + height(i, sung) / 2);
    }

    for (final entry in sizes.entries) {
      final a = below(entry.key, low);
      final y = a + (below(entry.key, low + 1) - a) * part;
      positionChild(
        entry.key,
        Offset((size.width - entry.value.width) / 2, size.height / 2 + y - entry.value.height / 2),
      );
    }
  }

  @override
  bool shouldRelayout(_Strip old) => true;
}
