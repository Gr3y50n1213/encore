import 'dart:convert';
import 'dart:io';

/// What this computer remembers of its own: the volume and volume normalization.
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
