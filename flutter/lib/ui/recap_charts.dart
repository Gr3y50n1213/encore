// The recap's charts, as bars: the document's own numbers (docs/core/recap-engine.md),
// read aloud as one sentence.
import 'dart:math';

import '../theme/encore_theme.dart';
import 'material.dart';

/// Numbers to draw, each with the words under it.
@immutable
class RecapChart {
  const RecapChart(this.title, this.values, this.labels);

  final String title;
  final List<num> values;

  /// As many as the values; an empty one draws no words.
  final List<String> labels;

  static const _months = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
  static const _days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  /// A card's charts from its beat's data; none for the cards that have no series.
  static List<RecapChart> of(String id, Map<String, dynamic> data) {
    List<dynamic> list(String key) => data[key] is List ? data[key] as List : const [];
    num number(Object? v) => v is num ? v : 0;

    /// Twelve months from `{month, <key>}` entries.
    List<num> byMonth(String key) {
      final out = List<num>.filled(12, 0);
      for (final m in list('months').whereType<Map<String, dynamic>>()) {
        final month = m['month'];
        if (month is int && month >= 1 && month <= 12) out[month - 1] = number(m[key]);
      }
      return out;
    }

    List<num> counts(String key, int n) {
      final found = list(key);
      return [for (var i = 0; i < n; i++) i < found.length ? number(found[i]) : 0];
    }

    final charts = <RecapChart>[
      if (id == 'minutes') RecapChart('Minutes by month', byMonth('minutes'), _months),
      if (id == 'listeningClock' && list('grid').length == 168) ...[
        // The grid is the week by hours, Monday 00:00 first.
        RecapChart(
          'Plays by hour of the day',
          [for (var h = 0; h < 24; h++) [for (var d = 0; d < 7; d++) number(list('grid')[d * 24 + h])].fold<num>(0, (a, b) => a + b)],
          [for (var h = 0; h < 24; h++) h % 6 == 0 ? '$h' : ''],
        ),
      ],
      if (id == 'biggestDiscovery') RecapChart('Plays by month', counts('months', 12), _months),
      if (id == 'obsessionWeek') RecapChart('Plays by day that week', counts('days', 7), _days),
      if (id == 'moodArc') ...[
        RecapChart('Energy by month', byMonth('energy'), _months),
        RecapChart('Brightness by month', byMonth('valence'), _months),
      ],
    ];
    return [
      for (final c in charts)
        if (c.values.any((v) => v > 0)) c,
    ];
  }
}

class RecapBars extends StatelessWidget {
  const RecapBars({required this.chart, required this.colour, super.key});

  final RecapChart chart;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final top = chart.values.fold<num>(1, max);
    final said = [
      for (final (i, v) in chart.values.indexed)
        if (v > 0) '${i + 1}: ${v.round()}',
    ].join(', ');
    return Semantics(
      label: '${chart.title}. $said',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(chart.title, style: type.caption.copyWith(color: colour)),
          const SizedBox(height: 8),
          SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final v in chart.values)
                  Expanded(
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      height: v <= 0 ? 2 : max(4, 96 * v / top),
                      decoration: BoxDecoration(
                        color: colour.withValues(alpha: v == top ? 1 : 0.55),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              for (final label in chart.labels)
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    softWrap: false,
                    overflow: TextOverflow.visible,
                    style: type.caption.copyWith(color: colour),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
