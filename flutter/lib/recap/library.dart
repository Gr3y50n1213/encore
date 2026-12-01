// What the library and the pictures give the recap's screens (the Android app's
// ui/recap/RecapData.kt). Works offline with what there is; what can't be found
// stays empty and the screen draws shapes there.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';

import '../core/artwork_store.dart';
import 'colours.dart';
import 'document.dart';
import 'pages.dart';

/// What the library knows about the recap's names. Empty until it has been asked.
@immutable
class RecapLibrary {
  const RecapLibrary({
    this.songs = const {},
    this.playlist = const [],
    this.artistId,
    this.artistSong,
    this.albumId,
    this.albumSongs = const [],
    this.albumSong,
    this.coverAlbums = const [],
    this.ready = false,
  });

  /// Every recap song the library still has, by its key.
  final Map<String, Song> songs;

  /// The Top Songs playlist's songs the library has, with their keys, in its order.
  final List<(String, Song)> playlist;
  final int? artistId;

  /// The key of the song the top artist's screen plays.
  final String? artistSong;
  final int? albumId;

  /// The top album's songs, for Play album.
  final List<Song> albumSongs;
  final String? albumSong;

  /// The albums whose covers fill the shapes, best loved first.
  final List<int> coverAlbums;
  final bool ready;
}

/// A picture on this computer, decoded no wider than [px].
@immutable
class RecapImage {
  const RecapImage(this.file, this.px);

  final File file;
  final int px;

  @override
  bool operator ==(Object other) => other is RecapImage && other.file.path == file.path && other.px == px;

  @override
  int get hashCode => Object.hash(file.path, px);
}

/// The pictures the screens draw. Each is left out until loaded, and when there is
/// none.
@immutable
class RecapPictures {
  const RecapPictures({
    this.artist,
    this.album,
    this.songs = const {},
    this.covers = const [],
    this.seeds = const {},
    this.ready = false,
  });

  /// The media server's photo of the top artist, or a cover of theirs.
  final RecapImage? artist;
  final RecapImage? album;

  /// Covers of the top songs, by song key.
  final Map<String, RecapImage> songs;

  /// Album covers for the welcome and the time listened.
  final List<RecapImage> covers;

  /// The colours each screen's own picture leads with.
  final Map<RecapRole, RecapSeed> seeds;

  /// Everything that can be loaded has been.
  final bool ready;

  RecapPictures copyWith({
    RecapImage? artist,
    RecapImage? album,
    Map<String, RecapImage>? songs,
    List<RecapImage>? covers,
    Map<RecapRole, RecapSeed>? seeds,
    bool? ready,
  }) =>
      RecapPictures(
        artist: artist ?? this.artist,
        album: album ?? this.album,
        songs: songs ?? this.songs,
        covers: covers ?? this.covers,
        seeds: seeds ?? this.seeds,
        ready: ready ?? this.ready,
      );
}

/// A recap with its screens and what the library gave for them.
@immutable
class RecapView {
  RecapView(
    this.recap, {
    List<RecapPage>? pages,
    this.library = const RecapLibrary(),
    this.pictures = const RecapPictures(),
  })  : pages = pages ?? RecapPages.of(recap),
        years = RecapTones.yearColours(recap.colours);

  final Recap recap;
  final List<RecapPage> pages;
  final RecapLibrary library;
  final RecapPictures pictures;
  final List<int> years;

  RecapView copyWith({RecapLibrary? library, RecapPictures? pictures}) =>
      RecapView(recap, pages: pages, library: library ?? this.library, pictures: pictures ?? this.pictures);

  RecapTones tones(RecapRole role) => RecapTones.forRole(role, years, pictures.seeds);

  T? page<T extends RecapPage>() => pages.whereType<T>().firstOrNull;
}

bool _same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

/// Whether [credit] ("A", or "A, B") names [artist] first.
bool _credits(String credit, String artist) =>
    _same(credit, artist) || credit.trim().toLowerCase().startsWith('${artist.trim().toLowerCase()}, ');

/// A question the core may refuse: then there is no answer.
T? _ask<T>(T Function() call) {
  try {
    return call();
  } on Object {
    return null;
  }
}

/// The window draws between two questions, however long the list is.
Future<void> _breathe() => Future<void>.delayed(Duration.zero);

const _atOnce = 20;
const _covers = 5;

/// Asks the library about [view]'s songs, artist and album, a few at a time.
Future<RecapLibrary> loadRecapLibrary(Encore core, RecapView view) async {
  final artist = view.page<ArtistPageData>()?.artist;
  final album = view.page<AlbumPageData>()?.album;
  final closer = view.page<PlaylistPageData>()?.closer;
  final top = view.page<SongsPageData>()?.top ?? const <SongEntry>[];
  // Best loved first: the top five, the longer list, then the playlist.
  final ranked = <String>{
    ...top.map((s) => s.key),
    ...view.recap.detailSongs.map((s) => s.key),
    ...?closer?.songKeys,
  }.where((k) => k.isNotEmpty).toList();
  final found = <String, Song>{};
  for (var at = 0; at < ranked.length; at += _atOnce) {
    await _breathe();
    final some = ranked.sublist(at, at + _atOnce < ranked.length ? at + _atOnce : ranked.length);
    for (final s in _ask(() => core.recapSongs(songKeys: some)) ?? const <RecapSong>[]) {
      final song = s.song;
      if (song != null) found[s.songKey] = song;
    }
  }
  final inOrder = [for (final k in ranked) if (found[k] case final song?) (k, song)];

  await _breathe();
  final artistId = artist == null
      ? null
      : _ask(() => core.search(query: artist.name).artists.where((a) => _same(a.name, artist.name)).firstOrNull?.id);
  final artistSong = artist == null
      ? null
      : inOrder
          .where((e) => _credits(e.$2.artist, artist.name) || _same(e.$2.albumArtist, artist.name))
          .firstOrNull
          ?.$1;
  int? albumId;
  if (album != null) {
    albumId = inOrder
        .where((e) {
          final title = e.$2.albumTitle;
          return title != null &&
              _same(title, album.name) &&
              (_credits(e.$2.artist, album.artist) || _same(e.$2.albumArtist, album.artist));
        })
        .firstOrNull
        ?.$2
        .albumId;
    albumId ??= _ask<int?>(() {
      final named = core.search(query: album.name).albums.where((a) => _same(a.title, album.name)).toList();
      final best = named.where((a) => _credits(a.artist, album.artist)).firstOrNull ?? named.firstOrNull;
      return best?.id.toInt();
    });
  }
  await _breathe();
  final id = albumId;
  final albumSongs = id == null ? const <Song>[] : _ask(() => core.album(albumId: id).songs) ?? const <Song>[];
  final albumSong = id == null ? null : inOrder.where((e) => e.$2.albumId == id).firstOrNull?.$1;

  final listed = <int>{};
  return RecapLibrary(
    songs: found,
    playlist: [
      for (final key in closer?.songKeys ?? const <String>[])
        if (found[key] case final song? when listed.add(song.id)) (key, song),
    ],
    artistId: artistId,
    artistSong: artistSong,
    albumId: albumId,
    albumSongs: albumSongs,
    albumSong: albumSong,
    coverAlbums: <int>{?albumId, ...inOrder.map((e) => e.$2.albumId).nonNulls}.take(_covers).toList(),
    ready: true,
  );
}

const _bigPx = 1080;
const _smallPx = 192;
const _coverPx = 600;
const _seedPx = 48;

/// A picture's leading colour, from a small copy of it; null when it can't be read.
Future<RecapSeed?> seedOf(File file) async {
  try {
    final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: _seedPx, targetHeight: _seedPx);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    frame.image.dispose();
    codec.dispose();
    if (data == null) return null;
    final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    // A see-through pixel (a logo on nothing) says nothing about the colour.
    return RecapSeed.of([
      for (var i = 0; i + 3 < bytes.length; i += 4)
        if (bytes[i + 3] > 200) RecapColour.rgb(bytes[i], bytes[i + 1], bytes[i + 2]),
    ]);
  } on Object {
    return null;
  }
}

/// Loads the screens' pictures through the app's cover store (the media server's
/// images, or a downloaded album's kept cover). [publish] is called as each arrives,
/// and the last time with `ready`.
Future<void> loadRecapPictures(
  ArtworkStore store,
  Encore core,
  RecapView view,
  void Function(RecapPictures) publish, {
  Future<RecapSeed?> Function(File) seed = seedOf,
}) async {
  final lib = view.library;
  final top = view.page<SongsPageData>()?.top ?? const <SongEntry>[];
  var pictures = const RecapPictures();
  void update(RecapPictures next) {
    pictures = next;
    publish(next);
  }

  Future<RecapImage?> load(ArtworkOf of, int? id, int px) async {
    if (id == null) return null;
    try {
      final file = await store.file(of, id, px);
      return file == null ? null : RecapImage(file, px);
    } on Object {
      return null;
    }
  }

  Future<void> colour(RecapRole role, RecapImage? image) async {
    if (image == null) return;
    final s = await seed(image.file);
    if (s != null) update(pictures.copyWith(seeds: {...pictures.seeds, role: s}));
  }

  Future<void> artistPicture() async {
    if (view.page<ArtistPageData>() == null) return;
    final artistId = lib.artistId;
    // The server's photo; with none, a cover of theirs.
    var image = await load(ArtworkOf.artist, artistId, _bigPx) ??
        await load(ArtworkOf.song, lib.songs[lib.artistSong]?.id, _bigPx);
    if (image == null && artistId != null) {
      final album = _ask(() => core.artist(artistId: artistId).albums.where((a) => a.hasArtwork).firstOrNull?.id);
      image = await load(ArtworkOf.album, album, _bigPx);
    }
    await colour(RecapRole.artist, image);
    if (image != null) update(pictures.copyWith(artist: image));
  }

  Future<void> firstSong() async {
    final first = top.firstOrNull;
    if (first == null) return;
    final image = await load(ArtworkOf.song, lib.songs[first.key]?.id, _bigPx);
    if (image == null) return;
    await colour(RecapRole.songs, image);
    await colour(RecapRole.playlist, image);
    update(pictures.copyWith(songs: {...pictures.songs, first.key: image}));
  }

  Future<void> otherSongs() async {
    for (final song in top.skip(1)) {
      final image = await load(ArtworkOf.song, lib.songs[song.key]?.id, _smallPx);
      if (image != null) update(pictures.copyWith(songs: {...pictures.songs, song.key: image}));
    }
  }

  Future<void> albumPicture() async {
    final image = await load(ArtworkOf.album, lib.albumId, _bigPx);
    if (image == null) return;
    await colour(RecapRole.album, image);
    update(pictures.copyWith(album: image));
  }

  Future<void> covers() async {
    final all = await Future.wait([for (final id in lib.coverAlbums) load(ArtworkOf.album, id, _coverPx)]);
    update(pictures.copyWith(covers: all.nonNulls.toList()));
  }

  await Future.wait([artistPicture(), firstSong(), otherSongs(), albumPicture(), covers()]);
  update(pictures.copyWith(ready: true));
}
