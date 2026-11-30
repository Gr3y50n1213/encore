import 'package:encore_core/encore_core.dart';

/// Volume normalization from the library's ReplayGain values (ADR android-0012): the
/// album's gain when the song before or after it in the queue runs into it, otherwise
/// the song's own. A song with neither is left alone. The engine holds the gain to
/// -24 to +12 dB.
double? replayGainFor(QueueState? queue, QueueEntry entry) {
  final song = entry.song;
  return _inAlbumRun(queue, entry)
      ? song.albumGainDb ?? song.trackGainDb
      : song.trackGainDb ?? song.albumGainDb;
}

/// `b` follows `a` on their album, as the songs were cut (Android's gapless rule).
bool runsInto(Song a, Song b) {
  if (a.albumId == null || a.albumId != b.albumId) return false;
  final at = a.trackNumber;
  final bt = b.trackNumber;
  if (at == null || bt == null) return true;
  final ad = a.discNumber ?? 1;
  final bd = b.discNumber ?? 1;
  return (bd == ad && bt == at + 1) || (bd == ad + 1 && bt <= 1);
}

bool _inAlbumRun(QueueState? queue, QueueEntry entry) {
  if (queue == null || entry.song.albumGainDb == null) return false;
  final order = [
    if (queue.history.isNotEmpty) queue.history.last,
    ?queue.current,
    ...queue.upNext,
    ...queue.autoplay,
  ];
  final at = order.indexWhere((e) => e.uid == entry.uid);
  if (at < 0) return false;
  return (at > 0 && runsInto(order[at - 1].song, entry.song)) ||
      (at + 1 < order.length && runsInto(entry.song, order[at + 1].song));
}
