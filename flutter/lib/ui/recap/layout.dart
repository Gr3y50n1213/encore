// How a recap screen takes its window: two panes in a wide one, one column in a
// narrow one, and everything a little larger on a large screen.
import 'dart:math';

import '../material.dart';

/// A window at least this wide, and wider than tall, gets two panes.
const wideFrom = 700.0;
const wideMax = 1120.0;
const columnMax = 600.0;
const paneGap = 48.0;

/// Under the top row, a single column with less than this keeps nothing fixed at its
/// foot: it all scrolls together.
const shortUnder = 470.0;

/// How much larger than designed everything is drawn: from 1 to 1.35 times, on a
/// window 600 or more both ways (the Android app's tablets).
double zoomFor(Size size) {
  if (size.shortestSide < 600) return 1;
  final room = size.width > size.height ? min(size.width / 960, size.height / 640) : min(size.width / 600, size.height / 900);
  return room.clamp(1.0, 1.35).toDouble();
}

/// [builder] with every length [zoomFor] times as large, told whether its window is
/// wide.
class Zoomed extends StatelessWidget {
  const Zoomed({required this.builder, super.key});

  final Widget Function(BuildContext context, bool wide) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final room = constraints.biggest;
        final zoom = zoomFor(room);
        final size = room / zoom;
        final wide = size.width >= wideFrom && size.width > size.height;
        final content = Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: min(size.width, wide ? wideMax : columnMax),
            height: size.height,
            child: Builder(builder: (context) => builder(context, wide)),
          ),
        );
        if (zoom <= 1.001) return content;
        return FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.fromSize(
            size: size,
            child: MediaQuery(data: MediaQuery.of(context).copyWith(size: size), child: content),
          ),
        );
      });
}

/// [child] centred in [height], scrolling when it is taller.
class CentredScroll extends StatelessWidget {
  const CentredScroll({required this.height, required this.children, super.key});

  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: max(0, height)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      );
}

/// The wide layout: the picture in one half, the words and buttons in the other.
class Panes extends StatelessWidget {
  const Panes({required this.artFirst, required this.art, required this.words, super.key});

  final bool artFirst;
  final Widget Function(double width, double height) art;
  final List<Widget> Function(double width, double height) words;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 24),
        child: LayoutBuilder(builder: (context, constraints) {
          final half = max(0.0, (constraints.maxWidth - paneGap) / 2);
          final height = constraints.maxHeight;
          final picture = SizedBox(width: half, height: height, child: Center(child: art(half, height)));
          final text = SizedBox(width: half, height: height, child: CentredScroll(height: height, children: words(half, height)));
          return Row(
            children: [
              artFirst ? picture : text,
              const SizedBox(width: paneGap),
              artFirst ? text : picture,
            ],
          );
        }),
      );
}

/// The buttons under the single column.
class Foot extends StatelessWidget {
  const Foot({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, child) in children.indexed) ...[if (i > 0) const SizedBox(height: 8), child],
              ],
            ),
          ),
        ),
      );
}

/// The single column: the middle gets the room left and scrolls only when its content
/// does not fit (large text, a small window); the buttons stay at the foot, unless
/// the window is so short that they scroll with the rest.
class Narrow extends StatelessWidget {
  const Narrow({required this.middle, this.foot, this.keepFoot = false, super.key});

  final Widget Function(double width, double height) middle;
  final Widget? foot;

  /// A foot small enough to stay put in a short window too.
  final bool keepFoot;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final short = constraints.maxHeight < shortUnder && !keepFoot;
        Widget scroll(double height, Widget? after) => SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(constraints: BoxConstraints(minHeight: height), child: middle(width, height)),
                  ?after,
                ],
              ),
            );
        if (short) return scroll(constraints.maxHeight, foot);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: LayoutBuilder(builder: (context, room) => scroll(room.maxHeight, null))),
            ?foot,
          ],
        );
      });
}
