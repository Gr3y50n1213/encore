import 'dart:io';
import 'dart:math';

import 'package:encore_core/encore_core.dart';
import 'package:encore_core/encore_core.dart' as phase1 show appName, coreVersion, hello;
import 'package:encore_core/encore_core.dart' as desktop show freeSpace, networkReachable;
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

/// The one seam between the app and the native core, so widget tests can run
/// without the library and the rest of the app never touches `RustLib` itself.
abstract class CoreBridge {
  /// Loads the native library (`encore_dart.dll` or `libencore_dart.so`).
  Future<void> load();

  /// Phase 1's proof that the path works: a sentence written by the core.
  String greeting();

  /// The core's version (`core_version`).
  String version();

  /// The product name the core gives (`app_name`).
  String appName();

  /// Starts the core over this installation's data folder.
  Encore open();

  /// The app's own folder, for what is kept beside the core's data.
  Directory folder();

  /// The bytes free on the disk with the app's folder, where downloads go; 0 when the
  /// system doesn't say.
  Future<int> freeSpace();

  /// Whether this computer has a way to the internet or to one of these servers.
  /// Nothing is sent: the system's routing table is asked.
  Future<bool> online(List<String> servers);
}

/// The real core, built by CI next to the app (docs/core/CORE-API.md, "How every
/// platform gets the core": `encore_dart.dll` on Windows, `libencore_dart.so` on Linux).
class NativeCoreBridge implements CoreBridge {
  /// `data` replaces the system's folder for the app (tests).
  NativeCoreBridge({this.data});

  final Directory? data;

  @override
  Directory folder() => data ?? dataDirectory();

  @override
  Future<int> freeSpace() => desktop.freeSpace(path: folder().path);

  @override
  Future<bool> online(List<String> servers) => desktop.networkReachable(servers: servers);

  @override
  Future<void> load() async {
    final path = coreLibraryPath();
    await RustLib.init(externalLibrary: ExternalLibrary.open(path));
  }

  @override
  String greeting() => phase1.hello(name: '');

  @override
  String version() => phase1.coreVersion();

  @override
  String appName() => phase1.appName();

  @override
  Encore open() {
    final dir = folder()..createSync(recursive: true);
    return Encore.create(
      config: CoreConfig(
        dataDir: dir.path,
        deviceId: deviceId(dir),
        // Never the computer's own name: it can name a person, and it travels to the
        // companion server. The device list says which kind of computer it is.
        deviceName: Platform.isWindows ? 'Windows computer' : 'Linux computer',
        platform: Platform.isWindows ? 'windows' : 'linux',
      ),
    );
  }
}

/// The library's file name on this system.
String coreLibraryName() => Platform.isWindows ? 'encore_dart.dll' : 'libencore_dart.so';

/// Where the core's library is: `ENCORE_DART_LIB` when set (tests and CI, as in
/// core.yml), else beside the app as the bundle installs it (Windows: next to
/// encore.exe; Linux: the bundle's lib/ folder), else the core's own build folder
/// for `flutter run` from flutter/.
String coreLibraryPath({Map<String, String>? environment, String? executable}) {
  final env = environment ?? Platform.environment;
  final fromEnv = env['ENCORE_DART_LIB'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final exeDir = File(executable ?? Platform.resolvedExecutable).parent.path;
  final name = coreLibraryName();
  final candidates = <String>[
    Platform.isWindows ? '$exeDir${Platform.pathSeparator}$name' : '$exeDir/lib/$name',
    for (final profile in ['release', 'debug']) '../core/target/$profile/$name',
  ];
  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  // Let the loader name the first place, so the error says where it looked.
  return candidates.first;
}

/// The app's own folder (CORE-API: Windows `%APPDATA%`, Linux `$XDG_DATA_HOME`).
Directory dataDirectory({Map<String, String>? environment}) {
  final env = environment ?? Platform.environment;
  if (Platform.isWindows) {
    final appData = env['APPDATA'];
    if (appData != null && appData.isNotEmpty) return Directory('$appData\\Encore');
    return Directory('${env['USERPROFILE'] ?? '.'}\\AppData\\Roaming\\Encore');
  }
  final xdg = env['XDG_DATA_HOME'];
  if (xdg != null && xdg.isNotEmpty) return Directory('$xdg/encore');
  return Directory('${env['HOME'] ?? '.'}/.local/share/encore');
}

/// A random ID made once per installation and kept in the data folder
/// (CORE-API, "Starting up": `device_id` is stable per installation). Not a secret.
String deviceId(Directory dir) {
  final file = File('${dir.path}${Platform.pathSeparator}device-id');
  if (file.existsSync()) {
    final kept = file.readAsStringSync().trim();
    if (kept.isNotEmpty) return kept;
  }
  final random = Random.secure();
  final id = List<int>.generate(16, (_) => random.nextInt(256))
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  file.writeAsStringSync(id);
  return id;
}
