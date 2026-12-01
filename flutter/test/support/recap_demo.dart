// A made-up year for the recap's tests and pictures: invented artists, songs and an
// album, as the core would give them. Nothing here is real.
import 'dart:convert';

import 'package:encore_core/encore_core.dart';

import 'fakes.dart';

/// Added to every name to try the longest.
const recapLong = ' and the Exceedingly Long Name That Goes On Past Every Edge Without Stopping';

const _songs = [
  ('Small Weather', 'Mara Quill', 1),
  ('Low Water', 'The Tin Lanterns', 2),
  ('Night Greenhouse', 'The Tin Lanterns', 3),
  ('Salt and Wire', 'Mara Quill', 4),
  ('A Map of the Evening', 'Mara Quill', 1),
  ('Pibruth Tuvren', 'The Tin Lanterns', 5),
  ('Glass Orchard', 'Odile Ferrant', 2),
  ('Second Harbour', 'Mara Quill', 1),
  ('Paper Birds', 'Odile Ferrant', 3),
  ('Slow Signal', 'The Tin Lanterns', 4),
  ('Marigold Stair', 'Odile Ferrant', 5),
  ('The Long Way Home', 'Mara Quill', 1),
];

const _albums = {1: 'Paper Harbour', 2: 'Tidewater Rooms', 3: 'Greenhouse', 4: 'Wire and Salt', 5: 'Lantern Season'};

/// The year's songs; [names] other titles and artists for the first five.
class RecapDemo {
  RecapDemo({this.suffix = '', this.names = const []});

  final String suffix;
  final List<(String, String)> names;

  String _title(int i) => '${i < names.length ? names[i].$1 : _songs[i].$1}$suffix';
  String _artist(int i) => '${i < names.length ? names[i].$2 : _songs[i].$2}$suffix';
  String get album => 'Paper Harbour$suffix';

  late final List<Song> songs = [
    for (var i = 0; i < _songs.length; i++)
      Song(
        id: i + 1,
        sourceId: 1,
        title: _title(i),
        artist: _artist(i),
        albumArtist: _artist(i),
        albumId: _songs[i].$3,
        albumTitle: _songs[i].$3 == 1 ? album : '${_albums[_songs[i].$3]}$suffix',
        durationMs: 200000,
        hasLyrics: false,
      ),
  ];

  /// Gives [core] the year: the library, and the document.
  void into(FakeCore core, {int? month}) {
    core.songsList
      ..clear()
      ..addAll(songs);
    core.foundArtists = [ArtistSummary(id: 1, name: _artist(0), albumCount: 1)];
    core.recapLibrary = {for (var i = 0; i < songs.length; i++) 'k${i + 1}': songs[i]};
    core.recapJson = document(month: month);
  }

  Map<String, Object> _entry(int i) => {
        'rank': i + 1,
        'key': 'k${i + 1}',
        'title': _title(i),
        'artist': _artist(i),
        'plays': 82 - i * 9,
        'listenedMs': (82 - i * 9) * 200000,
      };

  /// The core's document: a year, or with [month] a short month.
  String document({int? month, bool soFar = false}) {
    Map<String, Object> beat(String type, int seconds, Map<String, Object> data) =>
        {'id': type, 'seconds': seconds, 'data': {'type': type, ...data}};
    final beats = [
      if (month == null)
        beat('topArtist', 7, {
          'top': [
            {'rank': 1, 'name': _artist(0), 'plays': 248, 'listenedMs': 13 * 3600000},
          ],
        }),
      beat('topSong', 9, {'top': [for (var i = 0; i < 5; i++) _entry(i)], 'snippetStartMs': 5000}),
      if (month == null)
        beat('topAlbum', 7, {
          'top': [
            {'rank': 1, 'name': album, 'artist': _artist(0), 'plays': 160, 'listenedMs': 9 * 3600000},
          ],
          'playThroughs': 14,
        }),
      beat('minutes', 7, {'minutes': month == null ? 4466 : 312, 'peakPart': 'lateNight'}),
      if (month == null)
        beat('closer', 7, {
          'title': 'Your Top Songs 2026$suffix',
          'songKeys': [for (var i = 1; i <= songs.length; i++) 'k$i'],
          'count': songs.length,
          'durationMs': songs.length * 200000,
          'durationKnown': songs.length,
        }),
    ];
    return jsonEncode({
      'schema': 1,
      'year': 2026,
      'month': ?month,
      'kind': month == null ? 'full' : 'short',
      'soFar': soFar,
      'countedThroughUtcMs': DateTime(2026, month ?? 12, 20, 12).millisecondsSinceEpoch,
      'palette': {'colours': ['#c4466f', '#1f8aa8', '#d2a22f']},
      'beats': beats,
    });
  }
}
