// The recap data document the core's `recap` call returns (schema 1,
// docs/core/recap-engine.md), as far as the screens draw it (the Android app's
// recap/RecapModel.kt). Unknown fields and beats are ignored, and a beat with a
// missing field is left out instead of drawing a wrong number.
import 'dart:convert';

class SongEntry {
  const SongEntry({required this.key, required this.title, required this.artist, this.plays = 0, this.listenedMs = 0});

  final String key;
  final String title;
  final String artist;
  final int plays;
  final int listenedMs;
}

class ArtistEntry {
  const ArtistEntry({required this.name, this.plays = 0, this.listenedMs = 0});

  final String name;
  final int plays;
  final int listenedMs;
}

class AlbumEntry {
  const AlbumEntry({required this.name, required this.artist, this.plays = 0, this.listenedMs = 0});

  final String name;
  final String artist;
  final int plays;
  final int listenedMs;
}

/// The numbers of one beat the screens use.
sealed class BeatData {
  const BeatData();
}

class TopArtistData extends BeatData {
  const TopArtistData(this.top);

  final List<ArtistEntry> top;
}

class TopSongData extends BeatData {
  const TopSongData(this.top, this.snippetStartMs);

  final List<SongEntry> top;
  final int? snippetStartMs;
}

class TopAlbumData extends BeatData {
  const TopAlbumData(this.top, this.playThroughs);

  final List<AlbumEntry> top;
  final int? playThroughs;
}

class MinutesData extends BeatData {
  const MinutesData(this.minutes, this.peakPart);

  final int minutes;
  final String? peakPart;
}

class ClockData extends BeatData {
  const ClockData(this.peakHour);

  final int peakHour;
}

/// The Top Songs playlist.
class CloserData extends BeatData {
  const CloserData({
    required this.songKeys,
    this.title = '',
    this.count = 0,
    this.durationMs = 0,
    this.durationKnown = 0,
  });

  final String title;
  final List<String> songKeys;
  final int count;
  final int durationMs;
  final int durationKnown;
}

class Beat {
  const Beat(this.seconds, this.data);

  /// How long the beat's screen stays.
  final int seconds;
  final BeatData data;
}

class Recap {
  const Recap({
    required this.year,
    required this.kind,
    this.month,
    this.noneReason,
    this.plays = 0,
    this.soFar = false,
    this.sinceDay,
    this.countedThroughUtcMs = 0,
    this.colours = const [],
    this.beats = const [],
    this.detailSongs = const [],
  });

  final int year;

  /// 1 to 12 in a monthly recap; null for a year's.
  final int? month;

  /// "none", "short" or "full".
  final String kind;
  final String? noneReason;
  /// All the plays counted.
  final int plays;
  final bool soFar;

  /// "2026-08-03": the day the history starts, when it was cleared.
  final String? sinceDay;
  final int countedThroughUtcMs;

  /// The year's colours, lead first ("#rrggbb").
  final List<String> colours;
  final List<Beat> beats;

  /// The longer list of top songs the document keeps beside its beats.
  final List<SongEntry> detailSongs;

  /// What it is a recap of, for "Your ...": "2026", or "November".
  String get label => month == null ? '$year' : monthName(month!);

  /// Reads the core's JSON; [year] and [month] are what was asked for, used when the
  /// document does not say. Throws [FormatException] when it is not a document.
  static Recap parse(String json, {required int year, int? month}) {
    final doc = jsonDecode(json);
    if (doc is! Map<String, dynamic>) throw const FormatException('Not a recap document');
    final beats = <Beat>[];
    for (final b in _list(doc['beats'])) {
      final beat = _map(b);
      final data = _data(_map(beat['data']), beat['id']);
      if (data != null) beats.add(Beat(_int(beat['seconds']) ?? 0, data));
    }
    var kind = doc['kind'];
    if (kind != 'none' && kind != 'short' && kind != 'full') kind = _list(doc['beats']).isEmpty ? 'none' : 'full';
    final said = _int(doc['month']);
    return Recap(
      year: _int(doc['year']) ?? year,
      month: said != null && said >= 1 && said <= 12 ? said : month,
      kind: kind as String,
      noneReason: _text(doc['noneReason']),
      plays: _int(_map(doc['totals'])['plays']) ?? 0,
      soFar: doc['soFar'] == true,
      sinceDay: _text(_map(doc['since'])['day']),
      countedThroughUtcMs: _int(doc['countedThroughUtcMs']) ?? 0,
      colours: [for (final c in _list(_map(doc['palette'])['colours'])) '$c'],
      beats: beats,
      detailSongs: [for (final s in _list(_map(doc['detail'])['topSongs'])) ?_song(_map(s))],
    );
  }

  static BeatData? _data(Map<String, dynamic> d, Object? id) {
    final top = _list(d['top']);
    switch (d['type'] ?? id) {
      case 'topArtist':
        final artists = [for (final a in top) ?_artist(_map(a))];
        return artists.isEmpty ? null : TopArtistData(artists);
      case 'topSong':
        final songs = [for (final s in top) ?_song(_map(s))];
        return songs.isEmpty ? null : TopSongData(songs, _int(d['snippetStartMs']));
      case 'topAlbum':
        final albums = [for (final a in top) ?_album(_map(a))];
        return albums.isEmpty ? null : TopAlbumData(albums, _int(d['playThroughs']));
      case 'minutes':
        final minutes = _int(d['minutes']);
        return minutes == null ? null : MinutesData(minutes, _text(d['peakPart']));
      case 'listeningClock':
        final hour = _int(d['peakHour']);
        return hour == null ? null : ClockData(hour);
      case 'closer':
        return CloserData(
          title: _text(d['title']) ?? '',
          songKeys: [for (final k in _list(d['songKeys'])) '$k'],
          count: _int(d['count']) ?? 0,
          durationMs: _int(d['durationMs']) ?? 0,
          durationKnown: _int(d['durationKnown']) ?? 0,
        );
      default:
        return null;
    }
  }

  static SongEntry? _song(Map<String, dynamic> s) {
    final title = _text(s['title']);
    if (title == null || title.trim().isEmpty) return null;
    return SongEntry(
      key: _text(s['key']) ?? '',
      title: title,
      artist: _text(s['artist']) ?? '',
      plays: _int(s['plays']) ?? 0,
      listenedMs: _int(s['listenedMs']) ?? 0,
    );
  }

  static ArtistEntry? _artist(Map<String, dynamic> a) {
    final name = _text(a['name']);
    if (name == null || name.trim().isEmpty) return null;
    return ArtistEntry(name: name, plays: _int(a['plays']) ?? 0, listenedMs: _int(a['listenedMs']) ?? 0);
  }

  static AlbumEntry? _album(Map<String, dynamic> a) {
    final name = _text(a['name']);
    if (name == null || name.trim().isEmpty) return null;
    return AlbumEntry(
      name: name,
      artist: _text(a['artist']) ?? '',
      plays: _int(a['plays']) ?? 0,
      listenedMs: _int(a['listenedMs']) ?? 0,
    );
  }

  static Map<String, dynamic> _map(Object? v) => v is Map<String, dynamic> ? v : const {};
  static List<dynamic> _list(Object? v) => v is List ? v : const [];
  static int? _int(Object? v) => v is num ? v.toInt() : null;
  static String? _text(Object? v) => v is String ? v : null;
}

const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

String monthName(int month) => monthNames[(month - 1).clamp(0, 11)];
