import 'dart:convert';
import 'dart:io';

/// What this computer remembers of its own: the volume, volume normalization, the
/// equalizer and crossfade, the pane's width and the playlists added to last.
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

  /// The equalizer (ADR windows-0010): the computer's, not a profile's, as it describes its
  /// speakers and headphones. Off by default; the preset by the Android app's names.
  bool get eqOn => _values['eqOn'] == true;

  set eqOn(bool on) => _put('eqOn', on);

  String? get eqPreset => _values['eqPreset'] is String ? _values['eqPreset'] as String : null;

  set eqPreset(String? id) => _put('eqPreset', id ?? 'flat');

  /// Custom's ten bands in dB; null when none were saved (or they are damaged).
  List<double>? get eqCustom {
    final v = _values['eqCustom'];
    if (v is! List || v.length != 10 || !v.every((x) => x is num)) return null;
    return [for (final x in v.cast<num>()) x.toDouble()];
  }

  set eqCustom(List<double>? gains) => _put('eqCustom', gains ?? const <double>[]);

  double get eqPreamp {
    final v = _values['eqPreamp'];
    return v is num ? v.toDouble() : 0;
  }

  set eqPreamp(double db) => _put('eqPreamp', db);

  /// Crossfade: off by default, 6 seconds when turned on.
  bool get crossfadeOn => _values['crossfadeOn'] == true;

  set crossfadeOn(bool on) => _put('crossfadeOn', on);

  int get crossfadeSeconds {
    final v = _values['crossfadeSeconds'];
    return v is int ? v : 6;
  }

  set crossfadeSeconds(int seconds) => _put('crossfadeSeconds', seconds);

  /// The recap's Sound button, remembered on this computer (it doesn't sync).
  bool get recapSound => _values['recapSound'] != false;

  set recapSound(bool on) => _put('recapSound', on);

  /// The plays a year's recap had when a profile last opened its story here; null
  /// before it ever did.
  int? recapPlays(String profile, int year) {
    final v = _values['recapPlays $profile $year'];
    return v is int ? v : null;
  }

  void setRecapPlays(String profile, int year, int plays) => _put('recapPlays $profile $year', plays);

  /// "system", "light" or "dark".
  String get theme => _values['theme'] is String ? _values['theme'] as String : 'system';

  set theme(String v) => _put('theme', v);

  /// The playlists the profile added to last, newest first.
  List<int> recentPlaylists(String profile) {
    final v = _values['recentPlaylists $profile'];
    return v is List ? v.whereType<int>().toList() : const [];
  }

  void setRecentPlaylists(String profile, List<int> ids) => _put('recentPlaylists $profile', ids);

  /// The lyrics view's choices, kept on this computer as on Android.
  bool get lyricsByDefault => _values['lyricsByDefault'] == true;

  set lyricsByDefault(bool on) => _put('lyricsByDefault', on);

  bool get lyricsWords => _values['lyricsWords'] != false;

  set lyricsWords(bool on) => _put('lyricsWords', on);

  bool get lyricsTranslation => _values['lyricsTranslation'] != false;

  set lyricsTranslation(bool on) => _put('lyricsTranslation', on);

  bool get lyricsRomanization => _values['lyricsRomanization'] != false;

  set lyricsRomanization(bool on) => _put('lyricsRomanization', on);

  /// "small", "standard" or "large".
  String get lyricsSize => switch (_values['lyricsSize']) { 'small' => 'small', 'large' => 'large', _ => 'standard' };

  set lyricsSize(String v) => _put('lyricsSize', v);

  /// The time after the progress line counts down what is left, not the length.
  bool get timeLeft => _values['timeLeft'] == true;

  set timeLeft(bool on) => _put('timeLeft', on);

  /// Motion in the app: "system" (as the computer says), "on" or "off".
  String get motion => switch (_values['motion']) { 'on' => 'on', 'off' => 'off', _ => 'system' };

  set motion(String v) => _put('motion', v);

  /// The song table's widths for title, artist and album, as shares of what they
  /// have together.
  List<double> get columnShares {
    final v = _values['columnShares'];
    if (v is List && v.length == 3 && v.every((x) => x is num && x > 0)) {
      return [for (final x in v.cast<num>()) x.toDouble()];
    }
    return const [0.4, 0.3, 0.3];
  }

  set columnShares(List<double> v) => _put('columnShares', v);

  /// Whether a profile on this computer may be unlocked with Windows Hello.
  bool windowsHello(String profile) => _values['hello $profile'] == true;

  void setWindowsHello(String profile, bool on) => _put('hello $profile', on);

  /// The mini player stays above other windows.
  bool get miniOnTop => _values['miniOnTop'] != false;

  set miniOnTop(bool on) => _put('miniOnTop', on);

  /// An icon with a menu in the notification area (off unless asked for).
  bool get trayIcon => _values['trayIcon'] == true;

  set trayIcon(bool on) => _put('trayIcon', on);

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
