import 'package:encore_core/encore_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;

import '../core/app_controller.dart';
import '../core/downloads.dart';
import '../core/handoff.dart';
import '../player/player_controller.dart';
import '../ui/dialogs.dart';
import '../ui/material.dart';
import '../ui/new_rows.dart';
import '../ui/toast.dart';

Int64List _ids(List<Song> songs) => Int64List.fromList([for (final s in songs) s.id]);

String songsWords(int n) => n == 1 ? '1 song' : '$n songs';

/// Where songs go (board 43), and what it is called.
class DropPlace {
  const DropPlace(this.kind, {this.id, this.name = ''});

  const DropPlace.playlist(int this.id, this.name) : kind = DropTargetKind.playlist;
  static const newPlaylist = DropPlace(DropTargetKind.newPlaylist, name: 'New playlist');
  static const liked = DropPlace(DropTargetKind.likedSongs, name: 'Liked Songs');
  static const upNext = DropPlace(DropTargetKind.upNext, name: 'Up Next');
  static const playNext = DropPlace(DropTargetKind.playNext, name: 'Play next');
  static DropPlace album(int id, String name) => DropPlace(DropTargetKind.album, id: id, name: name);

  final DropTargetKind kind;
  final int? id;
  final String name;

  DropTarget get target => DropTarget(kind: kind, id: id);
  bool get isQueue => kind == DropTargetKind.upNext || kind == DropTargetKind.playNext;
}

/// The rows a move takes the songs out of.
typedef RemoveFrom = ({int playlistId, List<int> positions});

/// What every song row, tile, menu and drop does, done once through the core, with
/// the toast that says so (boards 11, 13 and 43; the Android app's `AppActions`).
class LibraryActions {
  LibraryActions(this._ref);

  final Ref _ref;

  Encore get _core => _ref.read(coreProvider);
  PlayerController get _player => _ref.read(playerProvider);
  Toaster get _toast => _ref.read(toastProvider);

  /// The last edit, for Ctrl+Z while its time lasts.
  ({List<String> ids, int until})? _last;

  /// Runs a core call; its refusal is shown and false comes back.
  bool _try(void Function() call) {
    try {
      call();
      return true;
    } on ApiError catch (e) {
      _toast.show(e.message);
      return false;
    }
  }

  /// Something changed in the library's lists: what shows them reads again.
  void _changed() {
    _ref.read(likesProvider.notifier).bump();
    _ref.read(playlistsProvider.notifier).bump();
    _player.refreshQueue();
  }

  /// Keeps an edit for Undo and returns the toast's button.
  List<ToastAction> _undoable(List<EditResult> results) {
    final ids = [for (final r in results) ?r.editId];
    if (ids.isEmpty) return const [];
    final until = results.map((r) => r.undoUntilUtcMs ?? 0).reduce((a, b) => a > b ? a : b);
    _last = (ids: ids, until: until);
    return [ToastAction('Undo', () => _undo(ids))];
  }

  void _undo(List<String> ids) {
    // The last done is the first taken back.
    for (final id in ids.reversed) {
      if (!_try(() => _core.undo(editId: id))) break;
    }
    if (_last?.ids.first == ids.first) _last = null;
    _changed();
  }

  /// Ctrl+Z: the last drop or playlist edit, within its 10 seconds.
  void undoLast() {
    final last = _last;
    if (last == null || DateTime.now().millisecondsSinceEpoch > last.until) {
      _toast.show('Nothing to undo');
      return;
    }
    _undo(last.ids);
    _toast.show('Undone');
  }

  // ------------------------------------------------------------ the queue

  void playNext(List<Song> songs) {
    if (_remotely(RemoteCommandKind.playNext, songs, 'Playing next')) return;
    _queued('Playing next', _player.playNext(songs));
  }

  void addToQueue(List<Song> songs) {
    if (_remotely(RemoteCommandKind.addToUpNext, songs, 'Added to Up Next')) return;
    _queued('Added to Up Next', _player.addToQueue(songs));
  }

  /// While another device is controlled, the queue meant is that device's.
  bool _remotely(RemoteCommandKind kind, List<Song> songs, String done) {
    final name = _ref.read(handoffProvider).controlled?.name;
    if (name == null) return false;
    _ref.read(handoffProvider.notifier).send(kind, songIds: [for (final s in songs) s.id]);
    _toast.show('$done on $name');
    return true;
  }

  // ------------------------------------------------------------ downloads and mixes

  /// Copies the words to share (library/share.dart).
  Future<void> share(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      _toast.show('Copied, ready to paste');
    } on PlatformException {
      _toast.show("It couldn't be copied");
    }
  }

  void download(List<DownloadTarget> targets, {required bool remove, required DownloadsController downloads}) {
    // Board 13: offline, a new download says why not.
    if (!remove && !_ref.read(downloadsProvider).online) {
      _toast.show("Download when you're back online");
      return;
    }
    for (final t in targets) {
      final problem = remove ? downloads.remove(t) : downloads.add(t);
      if (problem != null) {
        _toast.show(problem);
        return;
      }
    }
    _toast.show(remove ? 'Download removed' : 'Downloading');
  }

  void notInMix(String mixId, Song song) {
    if (!_try(() => _core.notInThisMix(mixId: mixId, songId: song.id))) return;
    _ref.read(syncProvider.notifier).changed();
    _toast.show('Removed from this mix');
  }

  void _queued(String message, bool done) {
    if (done) {
      _toast.show(message, actions: [ToastAction('Undo', _player.undo)]);
    } else {
      _toast.show(_player.state.value.problem ?? "That didn't work");
    }
  }

  void startRadio(RadioSeed seed, int id, String title) {
    if (_player.startRadio(seed, id)) {
      _toast.show('Started $title radio');
    } else {
      _toast.show(_player.state.value.problem ?? "The radio didn't start");
    }
  }

  // ------------------------------------------------------------ likes

  bool isLiked(int songId) {
    try {
      return _core.areLiked(songIds: Int64List.fromList([songId])).firstOrNull ?? false;
    } on ApiError {
      return false;
    }
  }

  void setLiked(List<Song> songs, bool liked) {
    if (songs.isEmpty) return;
    EditResult? result;
    if (!_try(() => result = liked ? _core.like(songIds: _ids(songs)) : _core.unlike(songIds: _ids(songs)))) return;
    _changed();
    final undo = _undoable([result!]);
    // One heart says so by itself; several get a line.
    if (songs.length > 1) {
      _toast.show(
        liked ? 'Liked ${songsWords(songs.length)}' : 'Removed ${songsWords(songs.length)} from Liked Songs',
        actions: undo,
      );
    }
  }

  void toggleLiked(Song song) => setLiked([song], !isLiked(song.id));

  // ------------------------------------------------------------ playlists

  DropPreview? preview(DropPlace place, List<Song> songs) {
    try {
      return _core.dropPreview(target: place.target, songIds: _ids(songs));
    } on ApiError {
      return null;
    }
  }

  /// Songs to a place, as one drop or its menu twin: refusals say why, more than 100
  /// ask first, duplicates are skipped and offered again, and everything can be
  /// undone. `moveFrom` takes them out of the playlist they came from (Shift).
  Future<bool> drop(
    BuildContext context,
    DropPlace place,
    List<Song> songs, {
    int? position,
    RemoveFrom? moveFrom,
  }) async {
    final DropPreview preview;
    try {
      preview = _core.dropPreview(target: place.target, songIds: _ids(songs));
    } on ApiError catch (e) {
      _toast.show(e.message);
      return false;
    }
    if (preview.refusal != null) {
      _toast.show(preview.refusalReason ?? 'Nothing to add');
      return false;
    }
    if (preview.needsConfirm) {
      if (!context.mounted) return false;
      final sure = await confirm(
        context,
        title: 'Add ${preview.count} songs?',
        line: 'That is a lot to look through afterwards. ${moveFrom == null ? 'Add to' : 'Move to'} ${place.name}?',
        yes: moveFrom == null ? 'Add' : 'Move',
      );
      if (!sure) return false;
    }
    return _add(context.mounted ? context : null, place, songs, preview, position: position, moveFrom: moveFrom);
  }

  Future<bool> _add(
    BuildContext? context,
    DropPlace place,
    List<Song> songs,
    DropPreview preview, {
    int? position,
    RemoveFrom? moveFrom,
    bool allowDuplicates = false,
  }) async {
    final results = <EditResult>[];
    if (!_try(() => results.add(_core.addTo(
          target: place.target,
          songIds: _ids(songs),
          position: position,
          allowDuplicates: allowDuplicates,
        )))) {
      return false;
    }
    final r = results.first;
    // The rows this makes flash once where they land.
    final where = place.isQueue
        ? NewRows.queue
        : place.id != null && place.kind == DropTargetKind.playlist
            ? NewRows.playlist(place.id!)
            : null;
    if (where != null && r.added > 0) _ref.read(newRowsProvider).mark(where, [for (final s in songs) s.id]);
    // A move is the add, then the removal; one that couldn't be added stays put.
    if (moveFrom != null && r.added + r.alreadyThere > 0) {
      _try(() => results.add(_core.removeFromPlaylist(
            playlistId: moveFrom.playlistId,
            positions: moveFrom.positions,
          )));
    }
    _changed();
    final id = place.id;
    if (place.kind == DropTargetKind.playlist && id != null) _used(id);
    final undo = place.isQueue && r.editId == null && r.added > 0
        ? [ToastAction('Undo', _player.undo)]
        : _undoable(results);
    final there = r.alreadyThere > 0 ? ' · ${r.alreadyThere} already there' : '';
    final again = r.alreadyThere > 0 && place.kind == DropTargetKind.playlist && !allowDuplicates
        ? [
            ToastAction('Add anyway', () {
              _add(null, place, songs, preview, position: position, allowDuplicates: true);
            }),
          ]
        : const <ToastAction>[];
    final added = r.added;
    final message = switch (place.kind) {
      DropTargetKind.upNext => 'Added to Up Next',
      DropTargetKind.playNext => 'Playing next',
      DropTargetKind.likedSongs => added == 0 ? 'Already liked' : 'Liked ${songsWords(added)}$there',
      DropTargetKind.newPlaylist => 'Made a playlist with ${songsWords(added)}$there',
      _ => added == 0
          ? songs.length == 1
              ? 'Already in ${place.name}'
              : 'All already in ${place.name}'
          : '${moveFrom == null ? 'Added' : 'Moved'} ${songsWords(added)} to ${place.name}$there',
    };
    _toast.show(message, actions: [...again, ...undo]);
    // A new playlist opens with its name ready to change (board 43).
    final made = r.playlistId;
    if (place.kind == DropTargetKind.newPlaylist && made != null) {
      _used(made);
      if (context != null && context.mounted) {
        final name = await askName(context, title: 'Name the playlist', start: preview.suggestedName ?? '', yes: 'Save');
        if (name != null) rename(made, name, quiet: true);
      }
    }
    return true;
  }

  /// A new playlist with this name, holding the songs. Its ID, or null.
  int? createPlaylist(String name, List<Song> songs) {
    EditResult? result;
    if (!_try(() => result = _core.addTo(
          target: DropPlace.newPlaylist.target,
          songIds: _ids(songs),
          allowDuplicates: false,
        ))) {
      return null;
    }
    final id = result!.playlistId;
    if (id != null) {
      if (name.trim().isNotEmpty) _try(() => _core.renamePlaylist(playlistId: id, name: name.trim()));
      _used(id);
    }
    _changed();
    return id;
  }

  void removeFromPlaylist(int playlistId, List<int> positions, String name) {
    EditResult? result;
    if (!_try(() => result = _core.removeFromPlaylist(playlistId: playlistId, positions: positions))) {
      return;
    }
    _changed();
    _toast.show(
      'Removed ${songsWords(positions.length)} from $name',
      actions: _undoable([result!]),
    );
  }

  /// `to` is the row's place once it has been taken out.
  void moveInPlaylist(int playlistId, int from, int to) {
    if (from == to) return;
    EditResult? result;
    if (!_try(() => result = _core.moveInPlaylist(playlistId: playlistId, fromPosition: from, toPosition: to))) return;
    _changed();
    _undoable([result!]);
  }

  /// Several rows of a playlist moved together to the line before row `before`,
  /// keeping their order.
  void moveRows(int playlistId, List<int> positions, int before) {
    final rows = [...positions]..sort();
    final results = <EditResult>[];
    // Where each row is now, as the earlier moves have shifted it.
    final above = rows.where((p) => p < before).toList();
    final below = rows.where((p) => p >= before).toList();
    // Rows above the line, the lowest first: each lands just before the one moved last.
    var line = before;
    for (final p in above.reversed) {
      line--;
      if (p != line &&
          !_try(() => results.add(_core.moveInPlaylist(playlistId: playlistId, fromPosition: p, toPosition: line)))) {
        break;
      }
    }
    // Rows below the line, the highest first in the list: each takes the next place.
    var next = before;
    for (final p in below) {
      if (p != next &&
          !_try(() => results.add(_core.moveInPlaylist(playlistId: playlistId, fromPosition: p, toPosition: next)))) {
        break;
      }
      next++;
    }
    if (results.isEmpty) return;
    _changed();
    _undoable(results);
  }

  void rename(int playlistId, String name, {bool quiet = false}) {
    final wanted = name.trim();
    if (wanted.isEmpty) return;
    EditResult? result;
    if (!_try(() => result = _core.renamePlaylist(playlistId: playlistId, name: wanted))) return;
    _changed();
    if (!quiet) _toast.show('Renamed to $wanted', actions: _undoable([result!]));
  }

  Future<void> askRename(BuildContext context, PlaylistSummary playlist) async {
    final name = await askName(context, title: 'Rename playlist', start: playlist.name, yes: 'Rename');
    if (name != null && name.trim() != playlist.name) rename(playlist.id, name);
  }

  /// After a confirm: there is no Undo. True when it went.
  Future<bool> deletePlaylist(BuildContext context, PlaylistSummary playlist) async {
    final sure = await confirm(
      context,
      title: 'Delete “${playlist.name}”?',
      line: "It's removed from your server and every device. The songs stay in your library.",
      yes: 'Delete',
      destructive: true,
    );
    if (!sure || !_try(() => _core.deletePlaylist(playlistId: playlist.id))) return false;
    _forget(playlist.id);
    _changed();
    _toast.show('Deleted ${playlist.name}');
    return true;
  }

  // The playlists this profile added to most recently, newest first.
  static const _remembered = 3;

  String get _profile => _core.currentProfile() ?? '';

  List<int> recentPlaylists() => _ref.read(preferencesProvider).recentPlaylists(_profile);

  void _used(int id) {
    final list = [id, ...recentPlaylists().where((p) => p != id)].take(_remembered).toList();
    _ref.read(preferencesProvider).setRecentPlaylists(_profile, list);
  }

  void _forget(int id) => _ref
      .read(preferencesProvider)
      .setRecentPlaylists(_profile, recentPlaylists().where((p) => p != id).toList());

  /// The last playlist added to, if it is still there.
  PlaylistSummary? lastPlaylist() {
    final recent = recentPlaylists();
    if (recent.isEmpty) return null;
    try {
      final all = {for (final p in _core.playlists(offset: 0, limit: 500)) p.id: p};
      return recent.map((id) => all[id]).nonNulls.firstOrNull;
    } on ApiError {
      return null;
    }
  }

  // ------------------------------------------------------------ smart picks

  /// One song, or its whole artist when `wholeArtist`; Undo for 5 s.
  void notInterested(Song song, NotInterestedReason reason, {bool wholeArtist = false}) {
    NotInterestedItem? item;
    if (!_try(() => item = wholeArtist
        ? _core.notInterestedArtist(artist: song.artist, reason: reason)
        : _core.notInterestedSong(songId: song.id, reason: reason))) {
      return;
    }
    _toast.show(
      "Won't suggest this again",
      duration: const Duration(seconds: 5),
      actions: [ToastAction('Undo', () => _try(() => _core.removeNotInterested(item: item!)))],
    );
  }

  void notInterestedArtist(String artist, NotInterestedReason reason) {
    NotInterestedItem? item;
    if (!_try(() => item = _core.notInterestedArtist(artist: artist, reason: reason))) return;
    _toast.show(
      "Won't suggest this again",
      duration: const Duration(seconds: 5),
      actions: [ToastAction('Undo', () => _try(() => _core.removeNotInterested(item: item!)))],
    );
  }

  /// More like this or Fewer like this. True when the core took it.
  bool feedback(Song song, {required bool more}) {
    final done = _try(() => more ? _core.moreLikeThis(songId: song.id) : _core.fewerLikeThis(songId: song.id));
    if (done) _toast.show(more ? "You'll hear more like this" : "You'll hear less like this");
    return done;
  }

  // ------------------------------------------------------------ the library

  /// After its confirm (ADR core-0033): the songs leave this profile's lists on
  /// every device; the files on the server are never touched.
  Future<bool> removeFromLibrary(BuildContext context, List<Song> songs, String label) async {
    if (songs.isEmpty) return false;
    final sure = await confirm(
      context,
      title: 'Remove $label from your library?',
      line: 'Hidden for this profile on all its devices. The files on your server are untouched.',
      yes: 'Remove',
      destructive: true,
    );
    if (!sure || !_try(() => _core.removeFromLibrary(songIds: _ids(songs)))) return false;
    _ref.read(syncProvider.notifier).changed();
    _changed();
    _toast.show('Removed $label from your library');
    return true;
  }
}

final actionsProvider = Provider<LibraryActions>(LibraryActions.new);
