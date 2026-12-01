// Every recap card in every design pack, with short names, long and non-Latin names,
// and right to left: nothing overflows or leaves its card. With ENCORE_SHOTS set (or on
// CI) each sheet of cards is saved as a picture.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:encore/ui/material.dart';
import 'package:encore/ui/recap_cards.dart';
import 'package:encore/ui/recap_look.dart';
import 'package:encore/ui/recap_pages.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The names a document is made of.
class _Names {
  const _Names(this.songs, this.artists, this.albums, this.genres, this.mine);

  final List<String> songs;
  final List<String> artists;
  final List<String> albums;
  final List<String> genres;
  final String mine;
}

const _short = _Names(
  ['Marigold', 'Paper Boats', 'Low Tide', 'Signal Fire', 'North Window'],
  ['The Examples', 'Marigold Ave', 'Quiet Harbour', 'Glass Orchard', 'Nine Lamps'],
  ['First Light', 'Harbour Maps', 'Soft Static', 'Orchard', 'Lamplight'],
  ['folk', 'ambient', 'indie rock', 'jazz'],
  'Sample',
);

const _long = _Names(
  [
    'An Extraordinarily Long Made-Up Song Title That Keeps Going Well Past the Edge (Remastered Anniversary Edition)',
    'Очень длинное выдуманное название песни о далёком северном море',
    'Μια πολύ μεγάλη φανταστική ονομασία τραγουδιού',
    'أغنية خيالية ذات عنوان طويل جدا لا ينتهي أبدا',
    'שיר דמיוני עם שם ארוך מאוד שלא נגמר',
  ],
  [
    'Donaudampfschifffahrtsgesellschaftskapitänsorchester',
    'Ансамбль Вымышленных Музыкантов Северного Побережья',
    'The Imaginary Philharmonic Society of Extremely Long Names',
    'فرقة الموسيقى الخيالية الكبرى',
    'תזמורת הדמיון הגדולה',
  ],
  [
    'Collected Unabridged Recordings of an Entirely Fictional Ensemble, Volume Twenty-Seven',
    'Полное собрание выдуманных записей',
    'Φανταστικές Ηχογραφήσεις',
    'تسجيلات خيالية',
    'הקלטות דמיוניות',
  ],
  ['progressive instrumental post-everything revival', 'авторская песня', 'ρεμπέτικο', 'طرب'],
  'A profile with a very long made-up display name',
);

String _document(String pack, _Names n) {
  Map<String, Object> song(int i) =>
      {'rank': i + 1, 'key': 'k$i', 'title': n.songs[i], 'artist': n.artists[i], 'plays': 1480 - 211 * i, 'listenedMs': 9000000};
  Map<String, Object> artist(int i) =>
      {'rank': i + 1, 'key': 'a$i', 'name': n.artists[i], 'plays': 2210 - 301 * i, 'listenedMs': 360000000};
  Map<String, Object> album(int i) => {...artist(i), 'name': n.albums[i], 'artist': n.artists[i]};
  final beats = <(String, String, Map<String, Object>)>[
    ('intro', '', {'year': 2026, 'yearLine': 'A year of ${n.songs[0]}.', 'albumKeys': ['a', 'b', 'c', 'd']}),
    (
      'minutes',
      'Most of it late at night, and more than the year before.',
      {
        'minutes': 148213,
        'days': 102,
        'hours': 22,
        'months': [for (var m = 1; m <= 12; m++) {'month': m, 'plays': m, 'minutes': 400 + (m * 977) % 3100}],
      }
    ),
    ('topSong', 'You played it more than anything else.', {'top': [for (var i = 0; i < 5; i++) song(i)]}),
    ('topArtist', '${n.artists[0]} led from January.', {'top': [for (var i = 0; i < 5; i++) artist(i)]}),
    ('topAlbum', 'It stayed on all year.', {'playThroughs': 37, 'top': [for (var i = 0; i < 5; i++) album(i)]}),
    (
      'yourSound',
      'Mostly ${n.genres[0]}, drifting towards ${n.genres[1]}.',
      {
        'top': [for (var i = 0; i < 4; i++) {'rank': i + 1, 'name': n.genres[i], 'plays': 40, 'permille': 410 - 90 * i}],
        'months': [for (var m = 0; m < 12; m++) [30 + m * 2, 40 - m, 20 + (m % 4) * 5, 12]],
      }
    ),
    (
      'personality',
      'You went back to the same songs more than most, and finished almost every one of them.',
      {
        'name': identical(n, _short) ? 'The Loyalist' : 'The Extraordinarily Committed Rediscoverer',
        'value': 640,
        'threshold': 500,
        'unit': 'permille',
        'metrics': [
          for (var i = 0; i < 3; i++)
            {'id': 'm$i', 'label': 'Share of plays that were repeats', 'value': 640 - i * 100, 'unit': 'permille'},
        ],
      }
    ),
    ('closer', 'Your songs, ready to keep.', {'title': 'Your Top Songs 2026', 'songKeys': ['k0'], 'count': 100, 'durationMs': 24060000}),
    (
      'listeningClock',
      'Fridays at ten in the evening were the busiest.',
      {'grid': [for (var i = 0; i < 168; i++) (i * 7 + i ~/ 24) % 11], 'peakWeekday': 4, 'peakHour': 22}
    ),
    (
      'biggestDiscovery',
      'New in March, and in your top five by June.',
      {'artist': artist(0), 'months': [0, 0, 4, 18, 40, 66, 51, 33, 29, 44, 38, 20]}
    ),
    ('comeback', 'After a long quiet spell they came back.', {'artist': artist(1), 'playsBefore': 214, 'gapDays': 193}),
    (
      'obsessionWeek',
      'One week in May belonged to ${n.artists[2]}.',
      {'artist': artist(2), 'days': [12, 30, 44, 61, 25, 9, 17], 'weekPlays': 198}
    ),
    ('longestStreak', 'Not one day missed.', {'days': 87, 'firstDay': '2026-03-02', 'lastDay': '2026-05-27'}),
    (
      'songOfEachSeason',
      'Four seasons, four songs.',
      {
        'seasons': [
          for (final (i, s) in ['winter', 'spring', 'summer', 'autumn'].indexed) {'id': s, 'song': song(i)},
        ],
      }
    ),
    ('mostReplayedDay', 'Again and again.', {'song': song(0), 'day': '2026-08-14', 'plays': 31}),
    (
      'moodArc',
      'Brighter in summer, calmer towards the end of the year.',
      {
        'months': [
          for (var m = 1; m <= 12; m++)
            if (m != 4) {'month': m, 'energy': 350 + (m * 137) % 400, 'valence': 300 + (m * 211) % 380},
        ],
      }
    ),
    ('mostSungLine', 'You kept going back.', {'song': song(0), 'lineIndex': 11, 'jumps': 46}),
    ('householdDeepCut', 'Almost nobody else at home knows it.', {'song': song(1), 'others': 5, 'listeners': 1}),
  ];
  return jsonEncode({
    'kind': 'full',
    'soFar': true,
    'countedThroughUtcMs': 1796000000000,
    'since': {'day': '2026-01-04'},
    'pack': {'id': pack, 'version': 1},
    'palette': {'lead': '#eb77b3', 'colours': ['#eb77b3', '#2fa7a0', '#f2c14e', '#0e3b5c']},
    'beats': [
      for (final (i, (id, text, data)) in beats.indexed)
        {'id': id, 'text': text, 'data': data, 'shapeSeed': i, 'seconds': 6, 'math': {'counts': <Object>[], 'rule': ''}},
    ],
  });
}

/// The fonts the cards are set in; false where the computer has no serif to stand in
/// for Editorial's, so sizes can't be judged.
Future<bool> _fonts() async {
  Future<bool> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var found = false;
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
      found = true;
    }
    if (found) await loader.load();
    return found;
  }

  const dejavu = '/usr/share/fonts/truetype/dejavu';
  await load('Inter', ['assets/fonts/InterVariable.ttf']);
  await load('DejaVu Sans', ['$dejavu/DejaVuSans.ttf', '$dejavu/DejaVuSans-Bold.ttf']);
  return load('Georgia', [
    '$dejavu/DejaVuSerif-Bold.ttf',
    '$dejavu/DejaVuSerif.ttf',
    'C:/Windows/Fonts/georgiab.ttf',
    'C:/Windows/Fonts/georgia.ttf',
  ]);
}

String get _shots {
  final given = Platform.environment['ENCORE_SHOTS'];
  if (given != null) return given;
  final workspace = Platform.environment['GITHUB_WORKSPACE'];
  return workspace == null ? '' : '$workspace/shots';
}

void main() {
  for (final pack in recapPacks) {
    for (final (variant, names, direction) in const [
      ('short', _short, TextDirection.ltr),
      ('long', _long, TextDirection.ltr),
      ('rtl', _long, TextDirection.rtl),
    ]) {
      testWidgets('$pack cards fit: $variant', (tester) async {
        final judged = (await tester.runAsync(_fonts))!;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(6 * 280 + 10, 3 * 530 + 10);
        addTearDown(tester.view.reset);
        final recap = Recap.parse(_document(pack, names));
        final look = RecapLook(recap.pack, recap.colours);
        final sheet = GlobalKey();
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (context, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: Directionality(
              textDirection: direction,
              child: RepaintBoundary(
                key: sheet,
                child: Material(
                  color: const Color(0xFF808080),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final (i, card) in recap.cards.indexed)
                          RepaintBoundary(
                            child: RecapBeatCard(
                              card: card,
                              recap: recap,
                              look: look,
                              what: '2026',
                              number: i,
                              count: recap.cards.length,
                              profileName: names.mine,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final folder = _shots;
        if (folder.isNotEmpty) {
          await tester.runAsync(() async {
            final boundary = sheet.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final image = await boundary.toImage();
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            image.dispose();
            Directory(folder).createSync(recursive: true);
            File('$folder/${Platform.operatingSystem}-recap-cards-$pack-$variant.png')
                .writeAsBytesSync(data!.buffer.asUint8List());
          });
        }

        for (final card in recap.cards) {
          final found = find.byKey(Key('recap-${card.id}'));
          expect(found, findsOneWidget);
          final bounds = tester.getRect(found).inflate(1);
          for (final element in find.descendant(of: found, matching: find.byType(RichText)).evaluate()) {
            final box = element.renderObject! as RenderBox;
            final rect = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
            final words = (element.widget as RichText).text.toPlainText();
            expect(bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight), isTrue,
                reason: '${card.id}: "$words" at $rect leaves $bounds');
          }
          // A card with more than fits shrinks as a whole: never by much.
          final body = find.descendant(of: found, matching: find.byType(IntrinsicHeight));
          final box = tester.renderObject<RenderBox>(body);
          final shown = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
          if (judged) expect(shown.width / box.size.width, greaterThan(0.8), reason: '${card.id} is shrunk to fit');
        }
      });
    }
  }
}
