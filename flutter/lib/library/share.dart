// Boards 08, 13 and 15: Share. What is shared is plain words about the music (title,
// artist, album), as in the Android app: never a server address, a link into the
// library or a token. A computer has no share sheet here, so the words are copied.
import 'package:encore_core/encore_core.dart';

const _listed = 20;

String shareSongText(String title, String artist, String? album) => [
      artist.trim().isEmpty ? title : '$title by $artist',
      if (album != null && album.trim().isNotEmpty) 'From the album $album',
    ].join('\n');

/// One song, or a selection as a list.
String shareSongsText(List<Song> songs) => songs.length == 1
    ? shareSongText(songs.single.title, songs.single.artist, songs.single.albumTitle)
    : shareListText('${songs.length} songs', songs);

String shareAlbumText(String title, String artist, int? year) {
  final name = artist.trim().isEmpty ? title : '$title by $artist';
  return year == null ? name : '$name ($year)';
}

/// A mix or list: its name, then up to [limit] songs.
String shareListText(String title, List<Song> songs, {int limit = _listed}) {
  final lines = [
    for (final s in songs.take(limit)) s.artist.trim().isEmpty ? s.title : '${s.title} by ${s.artist}',
  ];
  final rest = songs.length - lines.length;
  return [title, ...lines, if (rest > 0) 'and $rest more'].join('\n');
}
