import 'dart:convert';
import 'dart:io';

/// What this computer remembers of its own: the volume, volume normalization, the
/// pane's width and the playlists added to last.
/// Nothing private, so a small file in the app's folder.
class Preferences {
  Preferences._(this._file, this._values);

  /// In memory only (tests).
  Preferences.inMemory() : this._(null, {});

  static Preferences open(Directory folder) {
    final file = File('${folder.path}/preferences.json');
    try {
      if (file.existsSync()) {
        final read = jsonDecode(file.readAsStringSync());
        if (read is Map<String, dynamic>) return Preferences._(file, read);
      }
    } on Object {
      // A damaged file: the defaults, and it is written over.
    }
    return Preferences._(file, {});
  }

  final File? _file;
  final Map<String, dynamic> _values;

  double get volume {
    final v = _values['volume'];
    return v is num ? v.toDouble().clamp(0.0, 1.0) : 1;
  }

  set volume(double v) => _put('volume', v);

  bool get normalise => _values['normalise'] == true;

  set normalise(bool on) => _put('normalise', on);

  /// The recap's Sound button, remembered on this computer (it doesn't sync).
  bool get recapSound => _values['recapSound'] != false;

  set recapSound(bool on) => _put('recapSound', on);

  /// "system", "light" or "dark".
  String get theme => _values['theme'] is String ? _values['theme'] as String : 'system';

  set theme(String v) => _put('theme', v);

  /// The playlists the profile added to last, newest first.
  List<int> recentPlaylists(String profile) {
    final v = _values['recentPlaylists $profile'];
    return v is List ? v.whereType<int>().toList() : const [];
  }

  void setRecentPlaylists(String profile, List<int> ids) => _put('recentPlaylists $profile', ids);

  /// The width of the pane docked beside the page in a large window.
  double get paneWidth {
    final v = _values['paneWidth'];
    return v is num ? v.toDouble() : 320;
  }

  set paneWidth(double v) => _put('paneWidth', v);

  void _put(String key, Object value) {
    if (_values[key] == value) return;
    _values[key] = value;
    try {
      _file?.parent.createSync(recursive: true);
      _file?.writeAsStringSync(jsonEncode(_values));
    } on IOException {
      // Remembering is best effort.
    }
  }
}
