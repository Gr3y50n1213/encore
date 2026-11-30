import 'dart:async';
import 'dart:io';

import 'package:encore_core/encore_core.dart';

/// Covers as files on this computer. The core fetches them (with the server's trusted
/// certificate, counted in "What this app connects to"), and they are kept in the
/// app's own folder, so they show again at once and the system's media controls can
/// be given a file, never an address that carries a token.
class ArtworkStore {
  ArtworkStore(this._core, this._folder);

  final Encore _core;
  final Directory _folder;

  /// One request at a time for one picture.
  final Map<String, Future<File?>> _pending = {};

  /// Requests in flight are held back, so a long list doesn't open hundreds at once.
  static const _atOnce = 6;
  int _busy = 0;
  final List<Completer<void>> _waiting = [];

  /// The picture of `of` `id` at `size` pixels, or null when there is none.
  Future<File?> file(ArtworkOf of, int id, int size) {
    final profile = _core.currentProfile();
    if (profile == null) return Future.value();
    final name = '$profile/${of.name}-$id-$size';
    return _pending[name] ??= _get(name, of, id, size).whenComplete(() {
      // A block, so the removed future isn't waited for (it is this one).
      _pending.remove(name);
    });
  }

  Future<File?> _get(String name, ArtworkOf of, int id, int size) async {
    try {
      final request = _core.artwork(of: of, id: id, sizePx: size);
      final address = Uri.parse(request.url);
      // A downloaded cover, or a picture of the device's own.
      if (address.scheme == 'file') return File.fromUri(address);
      final kept = File('${_folder.path}/$name');
      if (await kept.exists()) return kept;
      await _turn();
      try {
        final bytes = await _core.fetchImage(url: request.url, headers: request.headers);
        if (bytes.isEmpty) return null;
        await kept.parent.create(recursive: true);
        final part = File('${kept.path}.part');
        await part.writeAsBytes(bytes, flush: true);
        return await part.rename(kept.path);
      } finally {
        _done();
      }
    } on ApiError {
      return null;
    } on IOException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _turn() async {
    while (_busy >= _atOnce) {
      final free = Completer<void>();
      _waiting.add(free);
      await free.future;
    }
    _busy++;
  }

  void _done() {
    _busy--;
    if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
  }
}
