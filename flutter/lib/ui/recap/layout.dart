// How a recap screen takes its window: two panes in a wide one, one column in a
// narrow one, and everything a little larger on a large screen.
import 'dart:math';

import '../material.dart';

/// A window at least this wide, and wider than tall, gets two panes.
const wideFrom = 700.0;
const wideMax = 1120.0;
const columnMax = 600.0;
const paneGap = 48.0;

/// Under the top row, a screen with less room than this keeps only its main button
/// fixed at its foot (more room is needed with large text).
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

/// A scroll view of the recap whose cut is plain to see: the cut edge fades out
/// and the scroll bar stays while there is more to scroll to.
class RecapScroll extends StatefulWidget {
  const RecapScroll({required this.builder, super.key});

  /// The scroll view, which takes the [ScrollController].
  final Widget Function(ScrollController controller) builder;

  static const fade = 32.0;

  @override
  State<RecapScroll> createState() => _RecapScrollState();
}

class _RecapScrollState extends State<RecapScroll> {
  final _controller = ScrollController();
  bool _above = false;
  bool _below = false;

  bool _read(ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical) return false;
    final above = metrics.extentBefore > 0.5;
    final below = metrics.extentAfter > 0.5;
    if (mounted && (above != _above || below != _below)) {
      setState(() {
        _above = above;
        _below = below;
      });
    }
    return false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _read(n.metrics, n.depth),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _read(n.metrics, n.depth),
          child: Scrollbar(
            controller: _controller,
            thumbVisibility: _above || _below,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) {
                  final edge = bounds.height <= 0 ? 0.0 : (RecapScroll.fade / bounds.height).clamp(0.0, 0.5).toDouble();
                  return LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      _above ? Colors.transparent : Colors.black,
                      Colors.black,
                      Colors.black,
                      _below ? Colors.transparent : Colors.black,
                    ],
                    stops: [0, edge, 1 - edge, 1],
                  ).createShader(bounds);
                },
                child: widget.builder(_controller),
              ),
            ),
          ),
        ),
      );
}

/// The wide layout: the picture in one half, the words and buttons in the other.
/// The [words] scroll when they are taller than the window; the [foot] under them
/// stays.
class Panes extends StatelessWidget {
  const Panes({required this.artFirst, required this.art, required this.words, required this.foot, this.gap = 32, super.key});

  final bool artFirst;
  final Widget Function(double width, double height) art;
  final List<Widget> Function(double width, double height) words;
  final Widget Function(double width, double height) foot;

  /// Between the words and the foot.
  final double gap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(40, 0, 40, 24),
        child: LayoutBuilder(builder: (context, constraints) {
          final half = max(0.0, (constraints.maxWidth - paneGap) / 2);
          final height = constraints.maxHeight;
          final picture = SizedBox(width: half, height: height, child: Center(child: art(half, height)));
          final text = SizedBox(
            width: half,
            height: height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: RecapScroll(
                    builder: (controller) => SingleChildScrollView(
                      controller: controller,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: words(half, height),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: gap),
                foot(half, height),
              ],
            ),
          );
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

/// Whether [height] is short for the text's size: then a screen keeps only its main
/// button at its foot, and the rest scrolls.
bool recapShort(BuildContext context, double height) {
  final growth = max(1.0, MediaQuery.textScalerOf(context).scale(100) / 100);
  return height < shortUnder + 170 * (growth - 1);
}

/// [builder] told whether its room is [recapShort].
class WhenShort extends StatelessWidget {
  const WhenShort({required this.builder, super.key});

  final Widget Function(BuildContext context, bool short) builder;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) => builder(context, recapShort(context, constraints.maxHeight)));
}

/// The single column: the middle gets the room left and scrolls only when its content
/// does not fit (large text, a small window); the main button stays at the foot,
/// always whole.
class Narrow extends StatelessWidget {
  const Narrow({required this.middle, required this.foot, this.extra, super.key});

  final Widget Function(double width, double height) middle;
  final Widget foot;

  /// Scrolls after the middle: what a short window has no room for at the foot.
  final Widget? extra;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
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
                        ConstrainedBox(constraints: BoxConstraints(minHeight: room.maxHeight), child: middle(width, room.maxHeight)),
                        ?extra,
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
