// The recap's screens (the approved year recap, ADR android-0020 as the Android app
// builds it) and their few words: the Android app's recap/RecapPages.kt, with the
// story's rules and number formats from recap/RecapRules.kt. A screen is made only
// when the document has its data, so a short or monthly recap shows the ones it
// supports. The order is fixed, whatever order the document's beats come in.
import 'package:encore_core/encore_tokens.dart';
import 'package:flutter/foundation.dart';

import 'document.dart';

sealed class RecapPage {
  const RecapPage({this.seconds});

  /// Seconds before the story moves on by itself; null: it waits for the listener.
  final int? seconds;
}

class WelcomePage extends RecapPage {
  const WelcomePage();
}

class ArtistPageData extends RecapPage {
  const ArtistPageData(this.artist, int seconds) : super(seconds: seconds);

  final ArtistEntry artist;
}

class SongsPageData extends RecapPage {
  const SongsPageData(this.top, this.snippetStartMs, int seconds) : super(seconds: seconds);

  /// The first five songs at most.
  final List<SongEntry> top;

  /// Where the first one's sound starts.
  final int? snippetStartMs;
}

class AlbumPageData extends RecapPage {
  const AlbumPageData(this.album, this.playThroughs, int seconds) : super(seconds: seconds);

  final AlbumEntry album;
  final int? playThroughs;
}

class MinutesPageData extends RecapPage {
  const MinutesPageData(this.minutes, this.peakHour, this.peakPart, int seconds) : super(seconds: seconds);

  final int minutes;
  final int? peakHour;
  final String? peakPart;
}

/// Pictures made from the screens before it, to save.
class SharePageData extends RecapPage {
  const SharePageData(this.pictures);

  final List<SharePictureKind> pictures;
}

class PlaylistPageData extends RecapPage {
  const PlaylistPageData(this.closer);

  final CloserData closer;
}

enum SharePictureKind { artist, songs, album, minutes }

abstract final class RecapPages {
  static const topSongs = 5;

  /// [recap]'s screens; empty when it has nothing a screen shows.
  static List<RecapPage> of(Recap recap) {
    if (recap.kind == 'none') return const [];
    ArtistPageData? artist;
    SongsPageData? songs;
    AlbumPageData? album;
    MinutesPageData? minutes;
    PlaylistPageData? playlist;
    final clock = recap.beats.map((b) => b.data).whereType<ClockData>().firstOrNull;
    for (final beat in recap.beats) {
      final seconds = beat.seconds;
      switch (beat.data) {
        case TopArtistData(:final top):
          artist = ArtistPageData(top.first, seconds);
        case TopSongData(:final top, :final snippetStartMs):
          songs = SongsPageData(top.take(topSongs).toList(), snippetStartMs, seconds);
        case TopAlbumData(:final top, :final playThroughs):
          album = AlbumPageData(top.first, playThroughs, seconds);
        case MinutesData(minutes: final n, :final peakPart):
          if (n > 0) minutes = MinutesPageData(n, clock?.peakHour, peakPart, seconds);
        case final CloserData closer:
          if (closer.songKeys.isNotEmpty) playlist = PlaylistPageData(closer);
        case ClockData():
          break;
      }
    }
    final middle = <RecapPage>[?artist, ?songs, ?album, ?minutes];
    if (middle.isEmpty && playlist == null) return const [];
    final pictures = [
      if (artist != null) SharePictureKind.artist,
      if (songs != null) SharePictureKind.songs,
      if (album != null) SharePictureKind.album,
      if (minutes != null) SharePictureKind.minutes,
    ];
    return [
      const WelcomePage(),
      ...middle,
      if (pictures.isNotEmpty) SharePageData(pictures),
      ?playlist,
    ];
  }

  /// The progress bar's segments, as page indexes: the timed screens, then Share,
  /// where the story arrives. The bar shows on the timed screens.
  static List<int> segments(List<RecapPage> pages) => [
        for (final (i, p) in pages.indexed)
          if (p.seconds != null || p is SharePageData) i,
      ];

  /// The page from which the story counts as finished.
  static int finishedFrom(List<RecapPage> pages) {
    final at = pages.indexWhere((p) => p is SharePageData || p is PlaylistPageData);
    return at >= 0 ? at : pages.length - 1;
  }
}

/// The screens' words. The app's words are English.
abstract final class RecapWords {
  /// The big mark: "’26", or a month's short name.
  static String mark(Recap recap) => recap.month == null
      ? '’${(recap.year % 100).toString().padLeft(2, '0')}'
      : monthName(recap.month!).substring(0, 3);

  static String welcomeTitle(Recap recap) =>
      recap.month == null ? 'Your year in music' : 'Your ${monthName(recap.month!)} in music';

  static String welcomeButton(Recap recap) => recap.month == null ? 'Play my year' : 'Play my month';

  /// What the numbers cover, only when it is not the whole span. [counted] is "Nov 30".
  static String? welcomeNote(Recap recap, String counted) {
    final since = recap.sinceDay;
    final note = [
      if (recap.soFar) 'So far, to $counted',
      if (since != null) 'Since ${RecapFormat.day(since)}',
    ].join(' · ');
    return note.isEmpty ? null : note;
  }

  static String _plural(int n, String one) => '${RecapFormat.count(n)} ${n == 1 ? one : '${one}s'}';

  static String plays(int n) => _plural(n, 'play');

  /// "38 hours" (to the nearest), or "41 minutes" under an hour.
  static String listened(int ms) =>
      ms >= 3600000 ? _plural(RecapFormat.hours(ms), 'hour') : _plural(ms ~/ 60000, 'minute');

  static List<String> artistChips(ArtistEntry artist) =>
      [if (artist.listenedMs >= 60000) listened(artist.listenedMs), plays(artist.plays)];

  static String songsTitle(SongsPageData page) => page.top.length == 1 ? 'Your top song' : 'Your songs';

  /// A name set apart (FSI, PDI), so a right-to-left one does not turn the line around.
  static String apart(String name) => name.trim().isEmpty ? '' : '\u2068$name\u2069';

  static String songLine(SongEntry song) =>
      [apart(song.artist), plays(song.plays)].where((s) => s.isNotEmpty).join(' · ');

  /// The cookie badge on the top album: the number and, under a play count, what it
  /// counts.
  static (String, String?) albumBadge(AlbumPageData page) {
    final through = page.playThroughs ?? 0;
    return through > 0
        ? ('${RecapFormat.count(through)}×', null)
        : (RecapFormat.count(page.album.plays), page.album.plays == 1 ? 'play' : 'plays');
  }

  static String albumBadgeSays(AlbumPageData page) {
    final through = page.playThroughs ?? 0;
    return through > 0 ? 'Played start to finish ${_times(through)}' : plays(page.album.plays);
  }

  static String _times(int n) => n == 1 ? 'once' : '${RecapFormat.count(n)} times';

  static String albumLine(AlbumPageData page) {
    final through = page.playThroughs ?? 0;
    final second = through > 0 ? 'front to back, ${_times(through)}' : listened(page.album.listenedMs);
    return [apart(page.album.artist), second].where((s) => s.isNotEmpty).join(' · ');
  }

  static String minutesLabel(int minutes) => minutes == 1 ? 'minute of music' : 'minutes of music';

  /// "15 whole days, mostly around 10 pm"; null when there is neither.
  static String? minutesLine(MinutesPageData page) {
    final days = page.minutes ~/ (24 * 60);
    final span = days > 0
        ? (days == 1 ? '1 whole day' : '${RecapFormat.count(days)} whole days')
        : (page.minutes >= 60 ? _plural(page.minutes ~/ 60, 'hour') : null);
    final hour = page.peakHour;
    final peak = hour != null
        ? 'mostly around ${RecapFormat.hour(hour)}'
        : switch (page.peakPart) {
            'morning' => 'mostly in the morning',
            'afternoon' => 'mostly in the afternoon',
            'evening' => 'mostly in the evening',
            'lateNight' => 'mostly late at night',
            _ => null,
          };
    final line = [?span, ?peak].join(', ');
    return line.isEmpty ? null : '${line[0].toUpperCase()}${line.substring(1)}';
  }

  static String shareTitle(Recap recap) =>
      recap.month == null ? 'Share your year' : 'Share your ${monthName(recap.month!)}';

  static String playlistButton(Recap recap) => 'Your ${mark(recap)} playlist';

  static String playlistTitle(Recap recap, CloserData closer) =>
      closer.title.trim().isEmpty ? 'Your Top Songs ${recap.label}' : closer.title;

  /// "100 songs · 6 h 55 min"; the length only when every song's is known.
  static String playlistLine(CloserData closer) {
    final count = closer.count > 0 ? closer.count : closer.songKeys.length;
    String? length;
    if (closer.durationMs > 0 && closer.durationKnown >= count) {
      final minutes = closer.durationMs ~/ 60000;
      length = minutes >= 60 ? '${minutes ~/ 60} h ${minutes % 60} min' : '$minutes min';
    }
    return [_plural(count, 'song'), ?length].join(' · ');
  }

  /// The first line of a share picture: "My top artist · ’26".
  static String pictureLabel(Recap recap, SharePictureKind kind) {
    final what = switch (kind) {
      SharePictureKind.artist => 'My top artist',
      SharePictureKind.songs => 'My top songs',
      SharePictureKind.album => 'My top album',
      SharePictureKind.minutes => 'My time with music',
    };
    return '$what · ${mark(recap)}';
  }

  static String pictureSays(SharePictureKind kind) => switch (kind) {
        SharePictureKind.artist => 'Your top artist picture',
        SharePictureKind.songs => 'Your top songs picture',
        SharePictureKind.album => 'Your top album picture',
        SharePictureKind.minutes => 'Your time listened picture',
      };
}

/// Numbers and dates as the screens write them.
abstract final class RecapFormat {
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// "4,466".
  static String count(int n) {
    final digits = n.abs().toString();
    final out = StringBuffer(n < 0 ? '-' : '');
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return '$out';
  }

  static String hour(int h) {
    if (h <= 0 || h >= 24) return '12 am';
    if (h < 12) return '$h am';
    return h == 12 ? '12 pm' : '${h - 12} pm';
  }

  static String _month(int m) => m >= 1 && m <= 12 ? _months[m - 1] : '';

  /// "2026-03-02" as "Mar 2"; anything else as it is.
  static String day(String iso) {
    final parts = RegExp(r'^\d{4}-(\d{2})-(\d{2})$').firstMatch(iso);
    if (parts == null) return iso;
    final month = int.parse(parts.group(1)!);
    final day = int.parse(parts.group(2)!);
    return month < 1 || month > 12 || day < 1 || day > 31 ? iso : '${_month(month)} $day';
  }

  /// Milliseconds as whole hours, rounded.
  static int hours(int ms) => (ms + 1800000) ~/ 3600000;

  /// The local day the counting reached, never past 31 December of the recap year.
  static String countedThrough(Recap recap) {
    final last = DateTime(recap.year, 12, 31, 23, 59, 59);
    var day = recap.countedThroughUtcMs > 0 ? DateTime.fromMillisecondsSinceEpoch(recap.countedThroughUtcMs) : last;
    if (day.isAfter(last)) day = last;
    return '${_month(day.month)} ${day.day}';
  }
}

enum RecapTap { back, forward }

/// The story's rules (board 39, items 4 and 6), the numbers from design/tokens.json
/// `recap`.
abstract final class RecapRules {
  /// The left 35 % goes back, the rest forward; mirrored right to left.
  static RecapTap tapZone(double x, double width, {bool rtl = false}) {
    final fromStart = rtl ? width - x : x;
    return width > 0 && fromStart < width * EncoreTokens.recap.taps.backZonePercent / 100
        ? RecapTap.back
        : RecapTap.forward;
  }

  /// The first click within 300 ms of a screen appearing is ignored.
  static Duration get firstTapIgnored => Duration(milliseconds: EncoreTokens.recap.taps.firstTapIgnoredMs);

  /// A press no longer than this is a click, not a hold.
  static Duration get tapMax => Duration(milliseconds: EncoreTokens.motion.timing.tapMaxMs);

  /// Held this long, the top row hides.
  static const holdHides = Duration(milliseconds: 250);

  /// How long a screen stays: the beat's own seconds, kept between 6 and 9.
  static int cardMillis(int seconds) {
    final story = EncoreTokens.recap.story;
    final most = story.listCardSeconds > story.cardSeconds.max ? story.listCardSeconds : story.cardSeconds.max;
    return seconds.clamp(story.cardSeconds.min, most).toInt() * 1000;
  }

  /// Closing keeps the place for 30 days. A finished story, or one left longer ago,
  /// starts again at the first screen.
  static int resumeIndex(int saved, int savedAtMs, int nowMs, {required bool finished, required int count}) {
    if (count <= 0 || finished || saved <= 0) return 0;
    final age = nowMs - savedAtMs;
    if (age < 0 || age > EncoreTokens.recap.taps.resumeWithinDays * Duration.millisecondsPerDay) return 0;
    return saved.clamp(0, count - 1).toInt();
  }
}

/// Which song a screen plays, and where the document says to start it (null: where
/// the core says).
@immutable
class SnippetAsk {
  const SnippetAsk(this.songKey, [this.startMs]);

  final String songKey;
  final int? startMs;

  @override
  bool operator ==(Object other) => other is SnippetAsk && other.songKey == songKey && other.startMs == startMs;

  @override
  int get hashCode => Object.hash(songKey, startMs);
}

/// The song a screen plays by itself (board 39, item 5): the first of "Your songs",
/// and a song of the top artist and of the top album when one is known. The other
/// screens are quiet.
SnippetAsk? snippetFor(RecapPage page, {String? artistSong, String? albumSong}) => switch (page) {
      ArtistPageData() => artistSong == null ? null : SnippetAsk(artistSong),
      SongsPageData(:final top, :final snippetStartMs) => SnippetAsk(top.first.key, snippetStartMs),
      AlbumPageData() => albumSong == null ? null : SnippetAsk(albumSong),
      _ => null,
    };
