// Where a share picture goes: the file the person chooses in the system's own "save
// as" box, or the Pictures folder where there is none. Nothing is sent anywhere.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/folders.dart';
import '../desktop/window_control.dart';

/// A picture that was saved: where, and whether the person chose the place.
typedef SavedPicture = ({String path, bool chosen});

class RecapSaver {
  const RecapSaver(this._window, this._folders);

  final WindowControl _window;
  final UserFolders _folders;

  /// Saves [png], suggested as [name] (ending ".png"). Null when the person closed
  /// the box. Throws [IOException] when it can't be written.
  Future<SavedPicture?> save(String name, Uint8List png) async {
    if (_window.features.value.chooser) {
      var path = await _window.saveFile('Save picture', name: name, kind: 'PNG pictures', extension: 'png');
      if (path == null) return null;
      // A name typed without its ending gets one, never over another file the box
      // did not ask about.
      if (!path.toLowerCase().endsWith('.png')) path = _free('$path.png');
      await File(path).writeAsBytes(png, flush: true);
      return (path: path, chosen: true);
    }
    final folder = _folders.pictures();
    await folder.create(recursive: true);
    final path = _free('${folder.path}${Platform.pathSeparator}$name');
    await File(path).writeAsBytes(png, flush: true);
    return (path: path, chosen: false);
  }

  /// [path], or the first "name (2).png" like it that no file has.
  static String _free(String path) {
    var at = path;
    final dot = path.lastIndexOf('.');
    for (var n = 2; File(at).existsSync(); n++) {
      at = '${path.substring(0, dot)} ($n)${path.substring(dot)}';
    }
    return at;
  }
}

final recapSaverProvider = Provider<RecapSaver>(
  (ref) => RecapSaver(ref.watch(windowControlProvider), ref.watch(foldersProvider)),
);
