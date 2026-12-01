// The recap's charts, in each pack's shapes (the Android app's ui/recap/RecapCharts.kt):
// the document's own numbers (docs/core/recap-engine.md), read aloud as one sentence.
import 'dart:math';

import 'material.dart';
import 'recap_look.dart';

/// What a chart is of, which decides its shape.
enum ChartKind {
  /// Months or days: bars, Tide's swell, Glass's bubbles or Bloom's pills.
  bars,

  /// The 168 hours of a week: Editorial's grid, Tide's ring, Bloom's petals or
  /// Glass's lens ring.
  clock,

  /// The genres' monthly shares, stacked as a stream.
  stream,

  /// The mood arc: two lines by month, gaps where a month has too little.
  lines,

  /// A mark for each of a number of days.
  ledger,

  /// A share as a ring (Bloom: a blob).
  ring,
}

/// Numbers to draw, each with the words under it.
@immutable
class RecapChart {
  const RecapChart(
    this.title,
    this.values,
    this.labels, {
    this.kind = ChartKind.bars,
    this.second = const [],
    this.layers = const [],
    this.peak,
    this.share = 0,
  });

  final ChartKind kind;
  final String title;

  /// Below 0 in [ChartKind.lines] means no value that month.
  final List<num> values;

  /// As many as the values; an empty one draws no words.
  final List<String> labels;

  /// The mood arc's second line.
  final List<num> second;

  /// The stream's months, each with its genres' amounts.
  final List<List<num>> layers;

  /// The bar or hour that stands out.
  final int? peak;

  /// A ring's share, 0 to 1.
  final double share;

  static const _months = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
  static const _days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  static int? _highest(List<num> values) {
    var best = -1;
    for (var i = 0; i < values.length; i++) {
      if (best < 0 || values[i] > values[best]) best = i;
    }
    return best < 0 || values[best] <= 0 ? null : best;
  }

  /// A card's charts from its beat's data; none for the cards that have no series.
  static List<RecapChart> of(String id, Map<String, dynamic> data) {
    List<dynamic> list(String key) => data[key] is List ? data[key] as List : const [];
    num number(Object? v) => v is num ? v : 0;

    /// Twelve months from `{month, <key>}` entries.
    List<num> byMonth(String key, [num none = 0]) {
      final out = List<num>.filled(12, none);
      for (final m in list('months').whereType<Map<String, dynamic>>()) {
        final month = m['month'];
        final value = m[key];
        if (month is int && month >= 1 && month <= 12 && value is num) out[month - 1] = value;
      }
      return out;
    }

    List<num> counts(String key, int n) {
      final found = list(key);
      return [for (var i = 0; i < n; i++) i < found.length ? number(found[i]) : 0];
    }

    RecapChart bars(String title, List<num> values, List<String> labels) =>
        RecapChart(title, values, labels, peak: _highest(values));

    final charts = <RecapChart>[];
    switch (id) {
      case 'minutes':
        charts.add(bars('Minutes by month', byMonth('minutes'), _months));
      case 'listeningClock' when list('grid').length == 168:
        // The grid is the week by hours, Monday 00:00 first.
        final grid = [for (final v in list('grid')) number(v)];
        final day = data['peakWeekday'];
        final hour = data['peakHour'];
        charts.add(RecapChart(
          'Plays by day and hour',
          grid,
          const [],
          kind: ChartKind.clock,
          peak: day is int && hour is int ? day * 24 + hour : _highest(grid),
        ));
      case 'biggestDiscovery':
        charts.add(bars('Plays by month', counts('months', 12), _months));
      case 'obsessionWeek':
        charts.add(bars('Plays by day that week', counts('days', 7), _days));
      case 'yourSound':
        final months = [
          for (final row in list('months'))
            if (row is List) [for (final v in row) number(v)],
        ];
        if (months.isNotEmpty) {
          charts.add(RecapChart(
            'Genres through the year',
            [for (final row in months) row.fold<num>(0, (a, b) => a + b)],
            months.length == 12 ? _months : const [],
            kind: ChartKind.stream,
            layers: months,
          ));
        }
      case 'moodArc':
        charts.add(RecapChart(
          'Energy and brightness by month',
          byMonth('energy', -1),
          _months,
          kind: ChartKind.lines,
          second: byMonth('valence', -1),
        ));
      case 'longestStreak':
        final days = number(data['days']);
        if (days > 0) charts.add(RecapChart('Days in a row', [days], const [], kind: ChartKind.ledger));
      case 'personality':
        final value = number(data['value']);
        final threshold = max<num>(1, number(data['threshold']) * 2);
        final share = data['unit'] == 'permille' ? value / 1000 : value / threshold;
        if (value > 0) {
          charts.add(RecapChart('Your share', [value], const [], kind: ChartKind.ring, share: share.clamp(0.0, 1.0).toDouble()));
        }
    }
    return [
      for (final c in charts)
        if (c.values.any((v) => v > 0)) c,
    ];
  }

  /// The whole chart in words.
  String get said {
    switch (kind) {
      case ChartKind.ring:
        return '$title. ${(share * 100).round()} percent';
      case ChartKind.ledger:
        return '$title. ${values.first.round()}';
      case ChartKind.clock:
        final at = peak;
        if (at == null) return title;
        const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        return '$title. Most on ${days[(at ~/ 24) % 7]} at ${at % 24}:00';
      case ChartKind.bars || ChartKind.stream || ChartKind.lines:
        return '$title. ${[
          for (final (i, v) in values.indexed)
            if (v > 0) '${i + 1}: ${v.round()}',
        ].join(', ')}';
    }
  }
}

/// A chart in its pack's shapes, growing in over half a second unless animations
/// are off.
class RecapBars extends StatelessWidget {
  const RecapBars({
    required this.chart,
    required this.look,
    required this.ground,
    this.height = 110,
    this.width,
    this.lettered = true,
    this.valued = false,
    this.colours,
    this.cell = 12,
    this.cap = 120,
    super.key,
  });

  final double height;
  final double? width;

  /// The letters under the chart, and each bar's number over it.
  final bool lettered;
  final bool valued;

  /// The stream's colours, in place of the ground's.
  final List<Color>? colours;

  /// A ledger's mark size and the most marks it draws.
  final double cell;
  final int cap;

  final RecapChart chart;
  final RecapLook look;
  final Ground ground;

  @override
  Widget build(BuildContext context) {
    final words = look.body(ground, 11).copyWith(color: ground.text.withValues(alpha: 0.75));
    final still = MediaQuery.disableAnimationsOf(context);
    final labels = chart.kind == ChartKind.clock && look.pack == RecapPack.editorial
        ? const ['0', '6', '12', '18', '24']
        : chart.labels;
    return Semantics(
      label: chart.said,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (valued) ...[
            Row(
              children: [
                for (final v in chart.values)
                  Expanded(
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text('${v.round()}', style: words.copyWith(fontSize: 9))),
                  ),
              ],
            ),
            const SizedBox(height: 2),
          ],
          SizedBox(
            height: height,
            width: width,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: still ? 1 : 0, end: 1),
              duration: still ? Duration.zero : const Duration(milliseconds: 500),
              curve: Curves.easeOutCubic,
              builder: (context, grown, _) => CustomPaint(
                painter: ChartPainter(
                  chart,
                  look.pack,
                  ground,
                  grown,
                  mirrored: Directionality.of(context) == TextDirection.rtl,
                  colours: colours,
                  cell: cell,
                  cap: cap,
                ),
              ),
            ),
          ),
          if (lettered && labels.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final label in labels)
                  if (chart.kind == ChartKind.clock)
                    Text(label, style: words)
                  else
                    Expanded(
                      child: Text(label, textAlign: TextAlign.center, softWrap: false, overflow: TextOverflow.visible, style: words),
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class ChartPainter extends CustomPainter {
  ChartPainter(this.chart, this.pack, this.ground, this.grown,
      {this.mirrored = false, this.colours, this.cell = 12, this.cap = 120});

  final List<Color>? colours;
  final double cell;
  final int cap;

  /// Right to left: the art runs the way the words under it do.
  final bool mirrored;

  final RecapChart chart;
  final RecapPack pack;
  final Ground ground;

  /// 0 to 1 as the shapes ease in.
  final double grown;

  Paint _fill(Color c) => Paint()..color = c;

  Paint _line(Color c, double width) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  /// A smooth line through the points (midpoint curves).
  static Path smooth(List<Offset> points) {
    final path = Path();
    if (points.isEmpty) return path;
    path.moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1];
      final mid = (a + points[i]) / 2;
      path.quadraticBezierTo(a.dx, a.dy, mid.dx, mid.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);
    return path;
  }

  /// On Editorial's spot ground the marks are ink.
  Color get _mark => ground.kind == GroundKind.spot ? ground.text : ground.accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (mirrored) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    switch (chart.kind) {
      case ChartKind.bars:
        _bars(canvas, size);
      case ChartKind.clock:
        pack == RecapPack.editorial ? _grid(canvas, size) : _dial(canvas, size);
      case ChartKind.stream:
        _stream(canvas, size);
      case ChartKind.lines:
        _arc(canvas, size);
      case ChartKind.ledger:
        _ledger(canvas, size);
      case ChartKind.ring:
        _ring(canvas, size);
    }
  }

  double get _top => max(1, chart.values.fold<num>(1, max)).toDouble();

  void _bars(Canvas canvas, Size size) {
    final n = chart.values.length;
    if (n == 0) return;
    const gap = 5.0;
    final width = (size.width - gap * (n - 1)) / n;
    if (pack == RecapPack.tide) {
      // The months as one smooth body of water.
      final step = n > 1 ? size.width / (n - 1) : size.width;
      final points = [
        for (var i = 0; i < n; i++) Offset(i * step, size.height - size.height * 0.9 * chart.values[i] / _top * grown),
      ];
      final water = smooth(points)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas
        ..drawPath(
          water,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [ground.accent, ground.accent.withValues(alpha: 0.35)],
            ).createShader(Offset.zero & size),
        )
        ..drawPath(smooth(points), _line(ground.text.withValues(alpha: 0.8), 1.5));
      return;
    }
    for (var i = 0; i < n; i++) {
      final share = chart.values[i] / _top;
      final x = i * (width + gap);
      final standsOut = i == chart.peak;
      final colour = standsOut ? _mark : ground.text.withValues(alpha: 0.7);
      if (pack == RecapPack.glass) {
        final r = max(1.5, sqrt(share) * min(width, size.height) * 0.62) * grown;
        final at = Offset(x + width / 2, size.height - r);
        canvas
          ..drawCircle(at, r, _fill(colour.withValues(alpha: standsOut ? 0.85 : 0.4)))
          ..drawCircle(at, r, _line(colour, 1));
        continue;
      }
      final bar = Rect.fromLTWH(x, size.height - max(2, size.height * share * grown), width, max(2, size.height * share * grown));
      if (pack == RecapPack.bloom) {
        final field = standsOut ? ground.text : ground.shapes[i % ground.shapes.length];
        canvas.drawRRect(RRect.fromRectAndRadius(bar, Radius.circular(width / 2)), _fill(field));
      } else {
        canvas.drawRect(bar, _fill(colour));
      }
    }
    if (pack == RecapPack.editorial) {
      canvas.drawLine(Offset(0, size.height), Offset(size.width, size.height), _line(ground.text, 1));
    }
  }

  void _grid(Canvas canvas, Size size) {
    final cell = Size((size.width - 23 * 1.5) / 24, (size.height - 6 * 1.5) / 7);
    for (var day = 0; day < 7; day++) {
      for (var hour = 0; hour < 24; hour++) {
        final at = day * 24 + hour;
        final box = Offset(hour * (cell.width + 1.5), day * (cell.height + 1.5)) & cell;
        if (at == chart.peak) {
          canvas
            ..drawRect(box, _fill(_mark.withValues(alpha: grown)))
            ..drawRect(box.inflate(2.5), _line(_mark.withValues(alpha: grown), 1));
        } else {
          canvas.drawRect(box, _fill(ground.text.withValues(alpha: (0.12 + 0.84 * chart.values[at] / _top) * grown)));
        }
      }
    }
  }

  /// The hours of the day around a dial, midnight at the top.
  void _dial(Canvas canvas, Size size) {
    final hours = [
      for (var h = 0; h < 24; h++) [for (var d = 0; d < 7; d++) chart.values[d * 24 + h]].fold<num>(0, (a, b) => a + b),
    ];
    final top = max<num>(1, hours.fold<num>(1, max));
    final peak = (chart.peak ?? 0) % 24;
    final centre = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    double angle(int h) => h / 24 * 2 * pi - pi / 2;
    Offset around(int h, double r) => centre + Offset(cos(angle(h)), sin(angle(h))) * r;
    switch (pack) {
      case RecapPack.tide:
        final inner = outer * 0.25;
        double reach(int h) => inner + (outer * 0.88 - inner) * hours[h] / top * grown;
        final points = [for (var h = 0; h < 24; h++) around(h, reach(h))];
        final ring = smooth([...points, points.first])..close();
        canvas
          ..drawCircle(centre, outer * 0.92, _line(Colors.white.withValues(alpha: 0.18), 1))
          ..drawPath(
            ring,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [ground.accent, ground.shapes.first],
              ).createShader(Offset.zero & size),
          )
          ..drawCircle(around(peak, reach(peak)), 4, _fill(Colors.white));
      case RecapPack.bloom:
        for (var h = 0; h < 24; h++) {
          // The petals open one after another.
          final open = ((grown * 30 - h) / 6).clamp(0.0, 1.0);
          final length = outer * (0.25 + 0.75 * hours[h] / top) * open;
          if (length <= 0) continue;
          canvas
            ..save()
            ..translate(centre.dx, centre.dy)
            ..rotate(h * pi / 12)
            ..drawOval(
              Rect.fromLTWH(-outer * 0.07, -length, outer * 0.14, length),
              _fill(h == peak ? ground.text : ground.shapes[h % ground.shapes.length]),
            )
            ..restore();
        }
        canvas.drawCircle(centre, outer * 0.13, _fill(Colors.white));
      case RecapPack.glass || RecapPack.editorial:
        final from = outer * 0.58;
        for (var h = 0; h < 24; h++) {
          final length = outer * 0.38 * (0.2 + 0.8 * hours[h] / top) * grown;
          final colour = h == peak ? ground.accent : Colors.white.withValues(alpha: 0.35 + 0.65 * hours[h] / top);
          canvas.drawLine(around(h, from), around(h, from + length), _line(colour, 7));
        }
    }
  }

  void _stream(Canvas canvas, Size size) {
    final months = chart.layers;
    final genres = months.fold(0, (n, row) => max(n, row.length));
    if (genres == 0) return;
    final step = months.length > 1 ? size.width / (months.length - 1) : size.width;
    final own = this.colours;
    final colours = own ?? [_mark, ...ground.shapes, ground.text.withValues(alpha: 0.5)];
    var below = List<double>.filled(months.length, size.height);
    // Bottom up: each genre stacked on the last.
    for (var k = 0; k < genres; k++) {
      final above = [
        for (var i = 0; i < months.length; i++)
          below[i] -
              size.height *
                  ((k < months[i].length ? months[i][k] : 0) / max<num>(1, months[i].fold<num>(0, (a, b) => a + b))) *
                  grown,
      ];
      final path = smooth([for (var i = 0; i < months.length; i++) Offset(i * step, above[i])]);
      for (var i = months.length - 1; i >= 0; i--) {
        path.lineTo(i * step, below[i]);
      }
      path.close();
      canvas.drawPath(path, _fill(colours[k % colours.length].withValues(alpha: own != null ? 1 : max(0.35, 1 - 0.12 * k))));
      below = above;
    }
  }

  void _arc(Canvas canvas, Size size) {
    final all = [...chart.values, ...chart.second].where((v) => v >= 0).toList();
    if (all.isEmpty) return;
    final low = max<num>(0, all.reduce(min) - 50);
    final high = min<num>(1000, all.reduce(max) + 50);
    final span = max<num>(high - low, 1);
    final n = max(chart.values.length, chart.second.length);
    final step = n > 1 ? size.width / (n - 1) : size.width;
    void line(List<num> values, Color colour, double width) {
      var run = <Offset>[];
      void end() {
        if (run.length > 1) {
          canvas.drawPath(smooth(run), _line(colour, width));
        } else if (run.length == 1) {
          canvas.drawCircle(run.first, width, _fill(colour));
        }
        run = <Offset>[];
      }

      for (var i = 0; i < values.length; i++) {
        if (values[i] < 0) {
          end();
          continue;
        }
        final y = size.height - size.height * (values[i] - low) / span;
        run.add(Offset(i * step, size.height + (y - size.height) * grown));
      }
      end();
    }

    line(chart.second, ground.text.withValues(alpha: 0.55), 2);
    line(chart.values, _mark, 3.5);
  }

  void _ledger(Canvas canvas, Size size) {
    final gap = cell * 0.35;
    final across = max(1, ((size.width + gap) / (cell + gap)).floor());
    final shown = (min(chart.values.first, cap) * grown).floor();
    final colour = pack == RecapPack.editorial ? ground.text : _mark;
    for (var i = 0; i < shown; i++) {
      final box = Rect.fromLTWH((i % across) * (cell + gap), (i ~/ across) * (cell + gap), cell, cell);
      if (box.bottom > size.height + 0.5) break;
      if (pack == RecapPack.editorial) {
        canvas.drawRect(box, _fill(colour));
      } else {
        canvas.drawCircle(box.center, cell / 2, _fill(colour));
      }
    }
  }

  void _ring(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    if (pack == RecapPack.bloom) {
      // A living blob.
      final random = Random(7);
      final points = [
        for (var i = 0; i < 8; i++)
          centre + Offset(cos(i * pi / 4), sin(i * pi / 4)) * (r * (0.86 + 0.14 * random.nextDouble()) * max(0.2, chart.share.toDouble() * grown + 0.3).clamp(0.0, 1.0)),
      ];
      canvas.drawPath(smooth([...points, points.first])..close(), _fill(ground.shapes.first));
      return;
    }
    final stroke = r * 0.22;
    final box = Rect.fromCircle(center: centre, radius: r - stroke / 2);
    canvas
      ..drawArc(box, 0, 2 * pi, false, _line(ground.text.withValues(alpha: 0.15), stroke)..strokeCap = StrokeCap.butt)
      ..drawArc(box, -pi / 2, 2 * pi * chart.share * grown, false, _line(_mark, stroke)..strokeCap = StrokeCap.butt);
  }

  @override
  bool shouldRepaint(ChartPainter old) =>
      old.grown != grown ||
      old.chart != chart ||
      old.pack != pack ||
      old.mirrored != mirrored ||
      old.ground.top != ground.top;
}
