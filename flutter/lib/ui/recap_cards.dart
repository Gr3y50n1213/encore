// The story's cards, each beat in its own layout per design pack, as the Android app
// draws them (ui/recap/RecapCards.kt). A card is laid out at a fixed design size and
// scaled to the window. Long names shrink and then end in "..."; a card with more than
// fits shrinks as a whole, so nothing is clipped.
import 'dart:math';

import 'package:flutter/rendering.dart';

import 'material.dart';
import 'recap_charts.dart';
import 'recap_look.dart';
import 'recap_pages.dart';

/// A card's design size; Android's cards are 270 wide too.
const recapCardSize = Size(270, 520);

const _inset = 22.0;
const _wide = 270.0 - 2 * _inset;

/// Everything one card needs to draw itself.
@immutable
class _Env {
  const _Env(this.card, this.look, this.ground);

  final RecapCard card;
  final RecapLook look;
  final Ground ground;

  RecapPack get pack => look.pack;
  bool get editorial => pack == RecapPack.editorial;
  int motif(int i) => (card.seed + i) % 4;

  /// The mark colour: ink on Editorial's spot ground.
  Color get mark => ground.kind == GroundKind.spot ? ground.text : ground.accent;

  static TextStyle _inter(double size, int weight, Color color, {double spacing = 0, double? height}) => TextStyle(
        fontFamily: 'Inter',
        fontFamilyFallback: const ['DejaVu Sans'],
        fontSize: size,
        height: height,
        letterSpacing: spacing * size,
        fontWeight: FontWeight.values[weight ~/ 100 - 1],
        fontVariations: [FontVariation('wght', weight.toDouble())],
        fontFeatures: const [FontFeature.tabularFigures()],
        color: color,
      );

  TextStyle label(Color color) => look.capitals ? _inter(8.5, 600, color, spacing: 0.14) : _inter(11, 600, color, spacing: 0.02);

  TextStyle body(Color color, [double? size]) => switch (pack) {
        RecapPack.editorial => _inter(size ?? 12, 400, color, height: 1.4),
        RecapPack.glass => _inter(size ?? 11.5, 400, color, height: 1.4),
        _ => _inter(size ?? 13, 500, color, height: 1.4),
      };

  TextStyle row(Color color, {double? size, int? weight}) => switch (pack) {
        RecapPack.editorial => _inter(size ?? 11, weight ?? 600, color),
        RecapPack.glass => _inter(size ?? 12, weight ?? 500, color),
        _ => _inter(size ?? 12.5, weight ?? 600, color),
      };

  TextStyle display(Color color, double size, {bool italic = false, double? height}) {
    if (editorial) {
      return TextStyle(
        fontFamily: 'Georgia',
        fontFamilyFallback: const ['DejaVu Serif', 'DejaVu Sans', 'serif'],
        fontSize: size,
        height: height ?? (italic ? 1.08 : 0.95),
        letterSpacing: size * (italic ? -0.01 : -0.04),
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        fontWeight: italic ? FontWeight.w400 : FontWeight.w700,
        color: color,
      );
    }
    final glass = pack == RecapPack.glass;
    return _inter(
      size,
      glass ? 700 : 800,
      color,
      spacing: glass ? -0.02 : (italic ? -0.03 : -0.045),
      height: height ?? (glass ? (italic ? 1.1 : 1.0) : (italic ? 1.05 : 0.96)),
    );
  }
}

// ------------------------------------------------------------ reading the document

Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};
List<Map<String, dynamic>> _maps(Object? v) => v is List ? [for (final e in v) _map(e)] : const [];
String _str(Object? v) => v is String ? v : '';
int _int(Object? v) => v is num ? v.round() : 0;

/// "4,466".
String recapCount(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

String _plural(int n, String one) => '${recapCount(n)} ${n == 1 ? one : '${one}s'}';
String _plays(int n) => _plural(n, 'play');
int _hours(int ms) => (ms + 1800000) ~/ 3600000;
int _percent(int permille) => (permille + 5) ~/ 10;
String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String _hour(int h) => h <= 0 || h >= 24
    ? '12 am'
    : h < 12
        ? '$h am'
        : h == 12
            ? '12 pm'
            : '${h - 12} pm';

/// "2026-03-02" as "Mar 2"; anything else as it is.
String recapDay(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : '${monthNames[d.month - 1].substring(0, 3)} ${d.day}';
}

/// A name's size by its length, so a long name still fits its card.
double _nameSize(String name, double big) {
  final n = name.runes.length;
  final f = n <= 8
      ? 1.0
      : n <= 12
          ? 0.8
          : n <= 18
              ? 0.62
              : n <= 28
                  ? 0.48
                  : 0.38;
  return max(big * f, 15);
}

// ------------------------------------------------------------ shared pieces

/// Big words, made smaller until no word is cut in two and they fit their lines; what
/// still doesn't fit ends in "...".
class _Display extends StatelessWidget {
  const _Display(this.text, this.style, {this.maxLines = 3, this.width = _wide});

  final String text;
  final TextStyle style;
  final int maxLines;
  final double width;

  /// Scripts that may break between any two characters.
  static final _anywhere = RegExp(r'[฀-໿က-႟ក-៿぀-ヿ㐀-鿿가-힯]');

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final size = style.fontSize!;
    final painter = TextPainter(textDirection: direction);
    var scale = 1.0;
    var tried = style;
    // As small as the size goes so that a long word stays whole: still readable.
    final floor = max(0.35, min(1.0, 15 / size));
    final words = [for (final w in text.split(RegExp(r'[\s\-]+'))) if (w.isNotEmpty && !_anywhere.hasMatch(w)) w];
    while (true) {
      var split = false;
      for (final word in words) {
        painter
          ..text = TextSpan(text: word, style: tried)
          ..maxLines = 1
          ..layout();
        // A word too long even at its smallest breaks, at a size that reads.
        if (painter.width > width && painter.width / scale * floor <= width) {
          split = true;
          break;
        }
      }
      painter
        ..text = TextSpan(text: text, style: tried)
        ..maxLines = maxLines
        ..layout(maxWidth: width);
      final over = painter.didExceedMaxLines && size * scale * 0.94 >= 15;
      if (!(split && scale > floor) && !(over && scale > 0.75)) break;
      scale *= 0.94;
      tried = style.copyWith(fontSize: size * scale, letterSpacing: (style.letterSpacing ?? 0) * scale);
    }
    painter.dispose();
    return Text(text, style: tried, maxLines: maxLines, softWrap: maxLines > 1, overflow: TextOverflow.ellipsis);
  }
}

/// A picture that gives way: as tall as the words below leave it, between [min] and [max].
class _GivesWay extends SingleChildRenderObjectWidget {
  const _GivesWay({required this.min, required this.max, required super.child});

  final double min;
  final double max;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGivesWay(min, max);

  @override
  void updateRenderObject(BuildContext context, _RenderGivesWay renderObject) => renderObject
    ..low = min
    ..high = max
    ..markNeedsLayout();
}

class _RenderGivesWay extends RenderProxyBox {
  _RenderGivesWay(this.low, this.high);

  double low;
  double high;

  @override
  double computeMinIntrinsicHeight(double width) => low;

  @override
  double computeMaxIntrinsicHeight(double width) => low;

  @override
  void performLayout() {
    final height = constraints.maxHeight.clamp(low, high);
    child!.layout(BoxConstraints.tightFor(width: constraints.maxWidth, height: height));
    size = constraints.constrain(Size(constraints.maxWidth, height));
  }
}

/// [picture] (drawn at its largest, scaled down as needed), [words] under it and [foot]
/// at the bottom of the card.
List<Widget> _pictureGivesWay({
  required double min,
  required double max,
  required Widget picture,
  AlignmentGeometry align = Alignment.center,
  List<Widget> words = const [],
  List<Widget> foot = const [],
}) =>
    [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: _GivesWay(min: min, max: max, child: FittedBox(fit: BoxFit.scaleDown, alignment: align, child: picture)),
            ),
            ...words,
          ],
        ),
      ),
      ...foot,
    ];

Widget _label(_Env e, String text, {Color? color, double alpha = 1, TextAlign? align}) => Text(
      e.look.capitals ? text.toUpperCase() : text,
      style: e.label((color ?? e.ground.text).withValues(alpha: alpha)),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
    );

Widget _body(_Env e, String text, {double? size, double alpha = 1, int maxLines = 6}) => text.trim().isEmpty
    ? const SizedBox.shrink()
    : Text(text, style: e.body(e.ground.text.withValues(alpha: alpha), size), maxLines: maxLines, overflow: TextOverflow.ellipsis);

Widget _gap(double h) => SizedBox(height: h);

Widget _cover(_Env e, int motif, double size) => RecapCover(look: e.look, ground: e.ground, motif: motif, size: size);

/// A cover without Editorial's block behind it.
Widget _plainCover(_Env e, int motif, double size) => RecapCover(
      look: e.look,
      ground: e.ground,
      motif: motif,
      // Tide's ring adds to it all round.
      size: e.pack == RecapPack.tide ? size - 2 * min(8, size * 0.08) : size,
      block: false,
    );

/// The frame the lists sit in: a frosted cream card in Bloom and a lens in Glass.
Widget _panel(_Env e, Widget child) {
  if (e.pack != RecapPack.bloom && e.pack != RecapPack.glass) return child;
  final glass = e.pack == RecapPack.glass;
  return Container(
    padding: glass ? const EdgeInsets.symmetric(horizontal: 16, vertical: 12) : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: glass ? Colors.white.withValues(alpha: RecapLook.lensWhite) : e.ground.top.withValues(alpha: 0.82),
      borderRadius: BorderRadius.circular(glass ? 24 : 22),
      border: glass ? Border.all(color: Colors.white.withValues(alpha: 0.38)) : null,
    ),
    child: child,
  );
}

/// A list's row, ruled on top in Editorial.
Widget _ruled(_Env e, Widget child, {double pad = 5, double alpha = 0.4}) => Container(
      padding: EdgeInsets.symmetric(vertical: pad),
      decoration: e.editorial
          ? BoxDecoration(border: Border(top: BorderSide(color: e.ground.text.withValues(alpha: alpha))))
          : null,
      child: child,
    );

Widget _valueRow(_Env e, String name, String value, {Widget? lead}) => Row(
      children: [
        ?lead,
        Expanded(child: Text(name, style: e.row(e.ground.text), maxLines: 1, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 8),
        Text(value, style: e.row(e.ground.text.withValues(alpha: 0.85), weight: 400)),
      ],
    );

/// The rest of a top five ("2  Marigold Ave  1,511").
Widget _topRows(_Env e, List<Map<String, dynamic>> rest, {String name = 'name'}) => rest.isEmpty
    ? const SizedBox.shrink()
    : _panel(
        e,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, r) in rest.take(4).indexed)
              _ruled(
                e,
                _valueRow(
                  e,
                  _str(r[name]),
                  recapCount(_int(r['plays'])),
                  lead: SizedBox(
                    width: 14,
                    child: Text('${r['rank'] ?? i + 2}', style: e.row(e.ground.text.withValues(alpha: 0.65), size: 9, weight: 400)),
                  ),
                ),
              ),
          ],
        ),
      );

Widget _chart(_Env e, RecapChart chart, {required double height, bool letters = true, bool values = false, double? width, List<Color>? colours, double cell = 12, int cap = 120}) =>
    RecapBars(
      chart: chart,
      look: e.look,
      ground: e.ground,
      height: height,
      width: width,
      lettered: letters,
      valued: values,
      colours: colours,
      cell: cell,
      cap: cap,
    );

/// A big number over its italic line.
List<Widget> _bigNumber(_Env e, int n, String line, {int lines = 1}) => [
      _Display(recapCount(n), e.display(e.ground.accentText, 96), maxLines: 1),
      _Display(line, e.display(e.ground.text, 22, italic: true), maxLines: lines),
    ];

/// A cover beside a song's name and artist.
Widget _songBlock(_Env e, Map<String, dynamic> song) {
  final title = _str(song['title']);
  return Row(
    children: [
      _cover(e, e.motif(0), 70),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // The cover takes at most 80 (Editorial's block) and the gap 16.
            _Display(title, e.display(e.ground.text, _nameSize(title, 24)), width: _wide - 102),
            _gap(4),
            _body(e, _str(song['artist']), alpha: 0.85, maxLines: 3),
          ],
        ),
      ),
    ],
  );
}

String _sectionTitle(_Env e) {
  final id = e.card.id;
  if (e.pack == RecapPack.tide || e.pack == RecapPack.bloom) {
    final other = const {
      'topSong': 'Your top song',
      'topArtist': 'Your top artist',
      'topAlbum': 'Your top album',
      'listeningClock': 'Your busiest hour',
    }[id];
    if (other != null) return other;
  }
  return const {
        'minutes': 'Minutes',
        'topSong': 'Top song',
        'topArtist': 'Top artist',
        'topAlbum': 'Top album',
        'yourSound': 'Your sound',
        'personality': 'Your listening personality',
        'closer': 'Yours to keep',
        'listeningClock': 'Listening clock',
        'biggestDiscovery': 'Biggest discovery',
        'comeback': 'Comeback',
        'obsessionWeek': 'Obsession week',
        'longestStreak': 'Longest streak',
        'songOfEachSeason': 'Song of each season',
        'mostReplayedDay': 'Most replayed day',
        'moodArc': 'Mood arc',
        'mostSungLine': 'Most-sung line',
        'householdDeepCut': 'Household deep cut',
      }[id] ??
      'Your year';
}

// ------------------------------------------------------------ the card

/// One card: its section header, the beat's own layout and the counted-through line.
class RecapBeatCard extends StatelessWidget {
  const RecapBeatCard({
    required this.card,
    required this.recap,
    required this.look,
    required this.what,
    this.number = 1,
    this.count = 1,
    this.monthly = false,
    this.profileName = '',
    super.key,
  });

  final RecapCard card;
  final Recap recap;
  final RecapLook look;

  /// "2026", or "November 2026".
  final String what;

  /// "No. 01": the cards after the intro, counted from one.
  final int number;
  final int count;
  final bool monthly;
  final String profileName;

  @override
  Widget build(BuildContext context) {
    final e = _Env(card, look, look.ground(RecapLook.groundFor(card.id, card.layout)));
    final foot = [if (recap.soFar) 'So far', ?recap.counted, ?recap.since].join(' · ');
    final said = [
      what,
      card.title,
      ?card.headline,
      card.text,
      ...card.lines,
      for (final c in card.charts) c.said,
      foot,
    ].where((s) => s.isNotEmpty).join('. ');
    return MediaQuery.withNoTextScaling(
      child: SizedBox.fromSize(
        size: recapCardSize,
        child: ClipRRect(
          key: Key('recap-${card.id}'),
          borderRadius: BorderRadius.circular(26),
          child: RecapGround(
            look: look,
            beat: card.id,
            layout: card.layout,
            seed: card.seed,
            child: DefaultTextStyle(
              style: e.body(e.ground.text),
              child: Semantics(
                container: true,
                label: said,
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(_inset, 26, _inset, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, space) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: _wide,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(minHeight: space.maxHeight),
                                child: IntrinsicHeight(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [..._header(e), ..._beat(e)],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      _gap(10),
                      if (look.fallback) ...[_label(e, 'Shown in a simpler look on this device', alpha: 0.85), _gap(4)],
                      _label(e, foot, alpha: 0.8),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _header(_Env e) {
    if (card.id == 'intro') return const [];
    final title = _sectionTitle(e);
    return [
      if (e.editorial)
        Container(
          padding: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: e.ground.text))),
          child: Row(
            children: [
              _label(e, 'No. ${number.toString().padLeft(2, '0')}'),
              const SizedBox(width: 8),
              Expanded(child: _label(e, title, align: TextAlign.end)),
            ],
          ),
        )
      else
        _label(e, title, alpha: 0.9),
      _gap(16),
    ];
  }

  /// The beat's own layout; a document without the numbers it needs gets the plain one.
  List<Widget> _beat(_Env e) {
    final d = card.data;
    final top = _maps(d['top']);
    final song = _map(d['song']);
    final artist = _str(_map(d['artist'])['name']);
    final chart = card.charts.firstOrNull;
    return switch (card.id) {
      'intro' => _intro(e, d),
      'minutes' when d['minutes'] is num => _minutes(e, d, chart),
      'topSong' when top.isNotEmpty => _topSong(e, top),
      'topArtist' when top.isNotEmpty => _topArtist(e, top),
      'topAlbum' when top.isNotEmpty => _topAlbum(e, d, top),
      'yourSound' when chart != null || top.isNotEmpty => _sound(e, top, chart),
      'listeningClock' when chart != null => _clock(e, d, chart),
      'biggestDiscovery' when artist.isNotEmpty => _discovery(e, artist, chart),
      'comeback' when artist.isNotEmpty => _comeback(e, d, artist),
      'obsessionWeek' when chart != null => _obsession(e, d, chart),
      'longestStreak' when d['days'] is num => _streak(e, d, chart),
      'songOfEachSeason' when _maps(d['seasons']).isNotEmpty => _seasons(e, _maps(d['seasons'])),
      'mostReplayedDay' when song.isNotEmpty => _replayed(e, d, song),
      'householdDeepCut' when song.isNotEmpty => _deepCut(e, d, song),
      'moodArc' when chart != null => _mood(e, chart),
      'mostSungLine' when song.isNotEmpty => _sung(e, d, song),
      'personality' when _str(d['name']).isNotEmpty => _personality(e, d, chart),
      'closer' => _closer(e, d),
      _ => _plain(e),
    };
  }

  List<Widget> _plain(_Env e) => [
        if (card.headline case final headline?) _Display(headline, e.display(e.ground.text, _nameSize(headline, 56)), maxLines: 4),
        _gap(14),
        _body(e, card.text),
        const Spacer(),
        for (final line in card.lines.take(6)) _ruled(e, _body(e, line, maxLines: 2)),
      ];

  List<Widget> _intro(_Env e, Map<String, dynamic> d) {
    final year = '${d['year'] ?? what}';
    final line = _str(d['yearLine']);
    final covers = (d['albumKeys'] is List ? (d['albumKeys'] as List).length : 0).clamp(1, 4);
    final seconds = recap.cards.fold(0, (a, c) => a + c.seconds);
    return [
      _gap(28),
      _label(e, recap.soFar ? 'Your ${monthly ? 'month' : 'year'} so far' : 'Your ${monthly ? 'month' : 'year'} in music'),
      _gap(8),
      _Display(monthly ? what : year, e.display(e.ground.text, e.editorial ? 104 : 80), maxLines: 1),
      if (line.isNotEmpty && line != year) ...[
        _gap(16),
        _Display(line, e.display(e.ground.text, 27, italic: true, height: 1.08), maxLines: 4),
      ],
      const Spacer(),
      _gap(12),
      Row(
        children: [
          for (var i = 0; i < covers; i++) ...[if (i > 0) const SizedBox(width: 8), _plainCover(e, e.motif(i), 50)],
        ],
      ),
      _gap(18),
      Container(
        padding: const EdgeInsets.only(top: 8),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: e.ground.text))),
        child: Row(
          children: [
            Expanded(child: _label(e, profileName.isEmpty ? 'Your $what' : profileName)),
            const SizedBox(width: 8),
            _label(e, [_plural(count, 'card'), if (seconds > 0) 'about $seconds s'].join(' · ')),
          ],
        ),
      ),
    ];
  }

  List<Widget> _minutes(_Env e, Map<String, dynamic> d, RecapChart? chart) {
    final days = _int(d['days']);
    final hours = _int(d['hours']);
    return [
      _Display(recapCount(_int(d['minutes'])), e.display(e.ground.text, 62), maxLines: 1),
      _gap(8),
      _Display(recap.soFar ? 'minutes so far.' : 'minutes with your music.', e.display(e.ground.text, 20, italic: true)),
      if (days > 0 || hours > 0) ...[
        _gap(8),
        _label(e, [if (days > 0) _plural(days, 'day'), if (hours > 0) _plural(hours, 'hour')].join(' · '), alpha: 0.8),
      ],
      const Spacer(),
      _gap(12),
      if (chart != null) _chart(e, chart, height: 80),
      _gap(18),
      _body(e, card.text),
    ];
  }

  List<Widget> _topSong(_Env e, List<Map<String, dynamic>> top) {
    final one = top.first;
    final title = _str(one['title']);
    final rest = _topRows(e, top.sublist(1), name: 'title');
    if (e.editorial) {
      return [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cover(e, e.motif(0), 90),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(e, _plays(_int(one['plays'])), color: e.ground.accentText),
                  _gap(6),
                  _Display(title, e.display(e.ground.text, 25, height: 1), maxLines: 4, width: _wide - 113),
                  _gap(6),
                  _body(e, _str(one['artist']), size: 11, alpha: 0.85, maxLines: 3),
                ],
              ),
            ),
          ],
        ),
        _gap(22),
        rest,
        const Spacer(),
        _gap(8),
        _body(e, card.text),
      ];
    }
    return _pictureGivesWay(
      min: 64,
      max: 140,
      picture: _cover(e, e.motif(0), 124),
      words: [
        _gap(20),
        _Display(title, e.display(e.ground.text, _nameSize(title, 40)), maxLines: 2),
        _gap(6),
        _body(e, '${_str(one['artist'])} · ${_plays(_int(one['plays']))}', alpha: 0.9, maxLines: 2),
        _gap(18),
        rest,
      ],
      foot: [_gap(8), _body(e, card.text)],
    );
  }

  List<Widget> _topArtist(_Env e, List<Map<String, dynamic>> top) {
    final one = top.first;
    final name = _str(one['name']);
    final stats = '${_plays(_int(one['plays']))} · ${_hours(_int(one['listenedMs']))} hours';
    switch (e.pack) {
      case RecapPack.editorial:
        return [
          _Display(name, e.display(e.ground.text, _nameSize(name, 76), height: 0.92)),
          const Spacer(),
          _gap(12),
          _label(e, stats),
          _gap(10),
          _topRows(e, top.sublist(1)),
        ];
      case RecapPack.glass:
        const spots = [Offset(146, 86), Offset(8, 178), Offset(82, 184), Offset(154, 176)];
        final plays = max(1, _int(one['plays']));
        return _pictureGivesWay(
          min: 150,
          max: 250,
          picture: SizedBox(
            width: _wide,
            height: 254,
            child: Stack(
              children: [
                PositionedDirectional(start: 6, top: 6, child: _bubble(e, '', 170, cover: true)),
                for (final (i, a) in top.skip(1).take(4).indexed)
                  PositionedDirectional(
                    start: spots[i].dx,
                    top: spots[i].dy,
                    child: _bubble(e, _str(a['name']).split(' ').first, (70 * sqrt(_int(a['plays']) / plays)).clamp(34.0, 70.0)),
                  ),
              ],
            ),
          ),
          foot: [
            _panel(
              e,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _label(e, 'Top artist', alpha: 0.9),
                  _gap(3),
                  _Display(name, e.display(e.ground.text, 26), maxLines: 2, width: _wide - 34),
                  _gap(2),
                  _body(e, stats, alpha: 0.9),
                ],
              ),
            ),
          ],
        );
      case RecapPack.tide || RecapPack.bloom:
        final big = e.pack == RecapPack.bloom ? 150.0 : 124.0;
        return _pictureGivesWay(
          min: 64,
          max: big + 16,
          picture: _cover(e, e.motif(0), big),
          words: [
            _gap(8),
            _Display(name, e.display(e.ground.text, _nameSize(name, 46)), maxLines: 2),
            _gap(6),
            _body(e, stats, alpha: 0.9),
            _gap(12),
            _topRows(e, top.skip(1).take(3).toList()),
          ],
        );
    }
  }

  /// Glass: a bubble, sized by plays, with a name or the top artist's cover inside.
  Widget _bubble(_Env e, String name, double size, {bool cover = false}) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        padding: cover ? null : const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
          gradient: RadialGradient(
            colors: [Colors.white.withValues(alpha: 0.4), Colors.white.withValues(alpha: 0.12), Colors.white.withValues(alpha: 0.06)],
          ),
        ),
        child: cover
            ? _cover(e, e.motif(0), size - 2)
            : Text(name, style: e.row(Colors.white, size: 9, weight: 700), maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  List<Widget> _topAlbum(_Env e, Map<String, dynamic> d, List<Map<String, dynamic>> top) {
    final one = top.first;
    final name = _str(one['name']);
    final through = _int(d['playThroughs']);
    return _pictureGivesWay(
      min: 64,
      max: 146,
      align: e.editorial ? AlignmentDirectional.centerStart : Alignment.center,
      picture: _cover(e, e.motif(1), 124),
      words: [
        _gap(18),
        _Display(name, e.display(e.ground.text, _nameSize(name, 36)), maxLines: 2),
        _gap(6),
        _body(e, _str(one['artist']), size: 11, maxLines: 3),
        _gap(14),
        if (through > 0)
          Row(
            children: [
              SizedBox(
                width: 130,
                child: _chart(e, RecapChart('Played through', [through], const [], kind: ChartKind.ledger), height: 32, cap: 40),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _body(e, 'Played start to finish ${recapCount(through)} ${through == 1 ? 'time' : 'times'}.', size: 11),
              ),
            ],
          )
        else
          _label(e, '${_plays(_int(one['plays']))} · ${_hours(_int(one['listenedMs']))} hours'),
      ],
      foot: [_gap(8), _topRows(e, top.sublist(1))],
    );
  }

  List<Widget> _sound(_Env e, List<Map<String, dynamic>> top, RecapChart? chart) {
    final g = e.ground;
    final colours = switch (e.pack) {
      // Glass's shapes are its background glows: the chart draws them lifted off the dark.
      RecapPack.glass => [for (final c in g.shapes) Color.lerp(c, Colors.white, 0.55)!],
      RecapPack.editorial => [
          g.text,
          g.kind == GroundKind.spot ? g.shapes[1] : g.accent,
          Color.lerp(g.top, g.text, 0.55)!,
          Color.lerp(g.top, g.text, 0.3)!,
        ],
      _ => [...g.shapes, g.accent],
    };
    return [
      _Display(card.text, e.display(g.text, 24, italic: true, height: 1.05), maxLines: 5),
      const Spacer(),
      _gap(10),
      if (chart != null) ...[
        _chart(e, chart, height: 130, letters: false, colours: colours),
        _gap(4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [_label(e, 'Jan', alpha: 0.8), _label(e, 'Dec', alpha: 0.8)],
        ),
        _gap(10),
      ],
      for (final (i, genre) in top.take(4).indexed)
        _ruled(
          e,
          alpha: 0.3,
          pad: 4,
          _valueRow(
            e,
            _capital(_str(genre['name'])),
            '${_percent(_int(genre['permille']))}%',
            lead: Container(width: 8, height: 8, margin: const EdgeInsetsDirectional.only(end: 8), color: colours[i % colours.length]),
          ),
        ),
    ];
  }

  List<Widget> _clock(_Env e, Map<String, dynamic> d, RecapChart chart) {
    final at = chart.peak ?? 0;
    // The mark keeps "10 pm" in that order in a right-to-left layout.
    final hour = '‎${_hour(d['peakHour'] is num ? _int(d['peakHour']) : at % 24)}';
    final day = _weekdays[(d['peakWeekday'] is num ? _int(d['peakWeekday']) : at ~/ 24) % 7];
    if (e.editorial) {
      return [
        _Display(hour, e.display(e.ground.accentText, 66), maxLines: 1),
        _gap(4),
        _Display(card.text, e.display(e.ground.text, 19, italic: true, height: 1.1), maxLines: 4),
        const Spacer(),
        _gap(12),
        _chart(e, chart, height: 84),
        _gap(12),
        _label(e, '↗ $day, $hour', color: e.ground.accentText),
        const Spacer(),
        _gap(8),
        _label(e, 'Rows are Monday to Sunday', alpha: 0.85),
      ];
    }
    final glass = e.pack == RecapPack.glass;
    return [
      if (!glass) _Display(hour, e.display(e.ground.accentText, 56), maxLines: 1),
      _gap(6),
      _body(e, card.text),
      const Spacer(),
      _gap(8),
      Center(
        child: SizedBox.square(
          dimension: 196,
          child: Stack(
            alignment: Alignment.center,
            children: [
              _chart(e, chart, height: 196, width: 196, letters: false),
              if (glass) Text(hour, style: e.display(e.ground.text, 22)),
            ],
          ),
        ),
      ),
      const Spacer(),
      _gap(8),
      _label(e, '$day, $hour', alpha: 0.9),
    ];
  }

  List<Widget> _discovery(_Env e, String artist, RecapChart? chart) => [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Display(artist, e.display(e.ground.text, _nameSize(artist, 50), height: 0.95), width: _wide - 80),
            ),
            const SizedBox(width: 10),
            _plainCover(e, e.motif(2), 70),
          ],
        ),
        _gap(18),
        _body(e, card.text),
        const Spacer(),
        _gap(12),
        if (chart != null) _chart(e, chart, height: 92),
      ];

  List<Widget> _comeback(_Env e, Map<String, dynamic> d, String artist) => [
        _label(e, 'Welcome back', alpha: 0.85),
        _gap(6),
        _Display(artist, e.display(e.ground.text, _nameSize(artist, 50), height: 0.95)),
        _gap(18),
        _body(e, card.text),
        const Spacer(),
        _gap(12),
        // Before, the time away, and this year: two solid runs with a dashed gap.
        Builder(
          builder: (context) => CustomPaint(
            size: const Size(_wide, 28),
            painter: _GapPainter(e.ground.text, e.mark, Directionality.of(context) == TextDirection.rtl),
          ),
        ),
        _gap(6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _label(e, '${_plays(_int(d['playsBefore']))} before')),
            const SizedBox(width: 6),
            Expanded(child: _label(e, '${_plural(_int(d['gapDays']), 'day')} away', align: TextAlign.center)),
            const SizedBox(width: 6),
            Expanded(
              child: _label(e, '${recapCount(_int(_map(d['artist'])['plays']))} this ${monthly ? 'month' : 'year'}', align: TextAlign.end),
            ),
          ],
        ),
      ];

  List<Widget> _obsession(_Env e, Map<String, dynamic> d, RecapChart chart) => [
        _Display(card.text, e.display(e.ground.text, 33, height: 1), maxLines: 5),
        const Spacer(),
        _gap(12),
        _chart(e, chart, height: e.pack == RecapPack.glass ? 56 : 140, values: true),
        _gap(12),
        _label(e, '${_plays(_int(d['weekPlays']))} in seven days'),
      ];

  List<Widget> _streak(_Env e, Map<String, dynamic> d, RecapChart? chart) => [
        ..._bigNumber(e, _int(d['days']), _int(d['days']) == 1 ? 'day in a row.' : 'days in a row.'),
        if (d['firstDay'] is String && d['lastDay'] is String) ...[
          _gap(8),
          _label(e, '${recapDay(_str(d['firstDay']))} to ${recapDay(_str(d['lastDay']))}', alpha: 0.85),
        ],
        const Spacer(),
        _gap(12),
        if (chart != null) _chart(e, chart, height: 110, cell: 9),
        _gap(12),
        _body(e, card.text),
      ];

  List<Widget> _seasons(_Env e, List<Map<String, dynamic>> seasons) {
    final inner = _wide -
        switch (e.pack) {
          RecapPack.bloom => 28,
          RecapPack.glass => 34,
          _ => 0,
        };
    return [
      _Display(card.text, e.display(e.ground.text, 22, italic: true, height: 1.05), maxLines: 4),
      const Spacer(),
      _gap(10),
      _panel(
        e,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, s) in seasons.take(4).indexed)
              _ruled(
                e,
                pad: 7,
                Row(
                  children: [
                    SizedBox.square(dimension: 44, child: FittedBox(child: _plainCover(e, e.motif(i), 40))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label(e, _capital(_str(s['id'] ?? s['season'])), alpha: 0.85),
                          _Display(_str(_map(s['song'])['title']), e.display(e.ground.text, 16), maxLines: 1, width: inner - 56),
                          _body(e, _str(_map(s['song'])['artist']), size: 10.5, alpha: 0.85, maxLines: 1),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _replayed(_Env e, Map<String, dynamic> d, Map<String, dynamic> song) {
    final plays = _int(d['plays'] ?? song['plays']);
    return [
      ..._bigNumber(e, plays, plays == 1 ? 'time in one day.' : 'times in one day.'),
      if (d['day'] is String) ...[_gap(8), _label(e, recapDay(_str(d['day'])), alpha: 0.85)],
      const Spacer(),
      _gap(12),
      _songBlock(e, song),
      _gap(16),
      _body(e, card.text),
    ];
  }

  List<Widget> _deepCut(_Env e, Map<String, dynamic> d, Map<String, dynamic> song) => [
        ..._bigNumber(e, _int(d['listeners']), 'of ${recapCount(_int(d['others']))} others at home played it.', lines: 2),
        const Spacer(),
        _gap(12),
        _songBlock(e, song),
        _gap(16),
        _body(e, card.text),
      ];

  List<Widget> _mood(_Env e, RecapChart chart) {
    final second = e.ground.text.withValues(alpha: e.pack == RecapPack.glass ? 0.75 : 0.55);
    Widget key(Color colour, double height, String name) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 14, height: height, color: colour),
            const SizedBox(width: 6),
            _label(e, name),
          ],
        );
    return [
      _Display(card.text, e.display(e.ground.text, 24, italic: true, height: 1.05), maxLines: 4),
      const Spacer(),
      _gap(12),
      _chart(e, chart, height: 130),
      _gap(10),
      Row(children: [key(e.mark, 3, 'Energy'), const SizedBox(width: 16), key(second, 2, 'Brightness')]),
      _gap(8),
      _body(e, 'It describes the music, not you.', alpha: 0.85),
    ];
  }

  List<Widget> _sung(_Env e, Map<String, dynamic> d, Map<String, dynamic> song) => [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: CustomPaint(size: const Size(56, 44), painter: _QuotePainter(e.ground.accentText)),
        ),
        _gap(10),
        _Display('${recapCount(_int(d['jumps']))} ${_int(d['jumps']) == 1 ? 'time' : 'times'}', e.display(e.ground.text, 60), maxLines: 1),
        _gap(6),
        _Display(
          'back to line ${_int(d['lineIndex']) + 1} of ${_str(song['title'])}.',
          e.display(e.ground.text, 22, italic: true, height: 1.08),
          maxLines: 4,
        ),
        const Spacer(),
        _gap(12),
        _label(e, _str(song['artist']), alpha: 0.85),
        _gap(8),
        _body(e, card.text),
      ];

  List<Widget> _personality(_Env e, Map<String, dynamic> d, RecapChart? chart) {
    final bloom = e.pack == RecapPack.bloom;
    final ring = bloom ? 120.0 : 96.0;
    String value(Object? v, Object? unit) => unit == 'permille' ? '${_percent(_int(v))}%' : recapCount(_int(v));
    final metrics = _maps(d['metrics']).take(3).toList();
    return [
      _label(e, 'You are'),
      _gap(4),
      _Display(_str(d['name']), e.display(e.ground.text, e.editorial ? 46 : 40, italic: e.editorial, height: 1)),
      const Spacer(),
      _gap(12),
      if (chart != null)
        Row(
          children: [
            SizedBox.square(
              dimension: ring,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _chart(e, chart, height: ring, width: ring, letters: false),
                  SizedBox(
                    width: ring * 0.66,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(value(d['value'], d['unit']), style: e.display(e.ground.text, bloom ? 28 : 20)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: _body(e, card.text, size: 11.5, maxLines: 8)),
          ],
        )
      else
        _body(e, card.text),
      const Spacer(),
      _gap(12),
      if (metrics.isNotEmpty)
        _panel(
          e,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in metrics) _ruled(e, alpha: 0.27, _valueRow(e, _str(m['label']), value(m['value'], m['unit']))),
            ],
          ),
        ),
    ];
  }

  List<Widget> _closer(_Env e, Map<String, dynamic> d) {
    final title = _str(d['title']);
    final songs = d['count'] is num ? _int(d['count']) : card.songKeys.length;
    final minutes = _int(d['durationMs']) ~/ 60000;
    return [
      _Display(title.isEmpty ? 'Your Top Songs $what' : title, e.display(e.ground.text, 30, height: 1)),
      _gap(16),
      ..._pictureGivesWay(
        min: 130,
        max: 240,
        picture: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < 2; r++) ...[
              if (r > 0) _gap(16),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _plainCover(e, e.motif(r * 2), 100),
                  const SizedBox(width: 20),
                  _plainCover(e, e.motif(r * 2 + 1), 100),
                ],
              ),
            ],
          ],
        ),
      ),
      _gap(8),
      _body(e, card.text),
      if (songs > 0) ...[
        _gap(8),
        _body(
          e,
          [_plural(songs, 'song'), if (minutes > 0) minutes >= 60 ? '${minutes ~/ 60} h ${minutes % 60} m' : '$minutes m'].join(' · '),
          size: 11,
          alpha: 0.85,
        ),
      ],
    ];
  }
}

/// The comeback's line: before, a dashed gap, and this year.
class _GapPainter extends CustomPainter {
  _GapPainter(this.line, this.accent, this.mirrored);

  final Color line;
  final Color accent;
  final bool mirrored;

  @override
  void paint(Canvas canvas, Size size) {
    if (mirrored) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final y = size.height / 2;
    final third = size.width / 3;
    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..strokeWidth = w;
    canvas.drawLine(Offset(0, y), Offset(third * 0.9, y), stroke(line, 6));
    for (var x = third; x < third * 2; x += 8) {
      canvas.drawLine(Offset(x, y), Offset(min(x + 4, third * 2), y), stroke(line.withValues(alpha: 0.5), 2));
    }
    canvas.drawLine(Offset(third * 2.1, y), Offset(size.width, y), stroke(accent, 6));
  }

  @override
  bool shouldRepaint(_GapPainter old) => old.line != line || old.accent != accent || old.mirrored != mirrored;
}

/// A big opening quote mark, drawn so it needs no font.
class _QuotePainter extends CustomPainter {
  _QuotePainter(this.colour);

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = colour;
    final r = size.height * 0.28;
    for (var k = 0; k < 2; k++) {
      final cx = r + k * size.width * 0.5;
      canvas.drawCircle(Offset(cx, size.height - r), r, fill);
      final tail = Path()
        ..moveTo(cx - r, size.height - r)
        ..quadraticBezierTo(cx - r, r * 0.6, cx + r * 0.9, 0)
        ..lineTo(cx + r * 0.9, r * 0.5)
        ..quadraticBezierTo(cx, r, cx + r * 0.2, size.height - r * 1.6)
        ..close();
      canvas.drawPath(tail, fill);
    }
  }

  @override
  bool shouldRepaint(_QuotePainter old) => old.colour != colour;
}
