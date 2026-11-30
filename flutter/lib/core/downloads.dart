import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;

import '../ui/toast.dart';
import 'app_controller.dart';

/// Says whether this computer has a network. Null: it is never asked (widget tests),
/// and the app counts as online.
typedef NetworkProbe = Future<bool> Function();

/// A default route, or one to a media server of the open profile (`network_reachable`:
/// virtual adapters have neither, and nothing is sent to find out).
final networkProbeProvider = Provider<NetworkProbe?>(
  (ref) => () async {
    try {
      final servers = ref.read(coreSlotProvider)?.servers() ?? const <ServerRow>[];
      return await ref.read(coreBridgeProvider).online([for (final s in servers) s.baseUrl]);
    } on Object {
      return true;
    }
  },
);

@immutable
class DownloadsUi {
  const DownloadsUi({
    this.marks,
    this.progress,
    this.online = true,
    this.stop,
    this.savedIds = const {},
    this.pendingIds = const {},
    this.failedIds = const {},
  });

  final DownloadMarks? marks;

  /// The marks' song IDs, for a quick look from every row.
  final Set<int> savedIds;
  final Set<int> pendingIds;
  final Set<int> failedIds;

  /// The transfer under way.
  final DownloadProgress? progress;
  final bool online;

  /// Why the last run ended.
  final DownloadStop? stop;

  bool saved(int songId) => savedIds.contains(songId);
  bool pending(int songId) => pendingIds.contains(songId);
  bool failed(int songId) => failedIds.contains(songId);

  /// The row of a downloaded album, playlist, mix or song.
  DownloadedItem? item(DownloadTarget target) => marks?.items.where((i) => i.target == target).firstOrNull;

  DownloadsUi copyWith({
    DownloadMarks? marks,
    DownloadProgress? progress,
    bool clearProgress = false,
    bool? online,
    DownloadStop? stop,
  }) =>
      DownloadsUi(
        marks: marks ?? this.marks,
        progress: clearProgress ? null : (progress ?? this.progress),
        online: online ?? this.online,
        stop: stop ?? this.stop,
        savedIds: marks == null ? savedIds : _ids(marks.savedSongIds),
        pendingIds: marks == null ? pendingIds : _ids(marks.pendingSongIds),
        failedIds: marks == null ? failedIds : _ids(marks.failedSongIds),
      );

  static Set<int> _ids(Int64List list) => {for (final id in list) id.toInt()};
}

/// Downloads and offline (CORE-API "Downloads and offline"): the core decides what to
/// keep and fetches it; the app tells it about the network and runs the job while the
/// window is open.
class DownloadsController extends Notifier<DownloadsUi> {
  static const checkEvery = Duration(seconds: 20);

  Timer? _poll;
  bool _running = false;
  bool _told = false;

  @override
  DownloadsUi build() {
    ref.onDispose(() => _poll?.cancel());
    return const DownloadsUi();
  }

  Encore? get _core => ref.read(coreSlotProvider);

  /// A profile opened: tidy, read the marks and carry on with what waits.
  Future<void> profileOpened() async {
    final core = _core;
    if (core == null) return;
    _quietly(core.removeUnplayedDownloads);
    _quietly(core.refreshSmartDownloads);
    _told = false;
    if (ref.read(networkProbeProvider) != null) {
      _poll ??= Timer.periodic(checkEvery, (_) => unawaited(checkNetwork()));
    }
    await checkNetwork();
  }

  void profileClosed() {
    _quietly(() => _core?.stopDownloads());
    state = DownloadsUi(online: state.online);
  }

  Future<void> checkNetwork() async {
    final probe = ref.read(networkProbeProvider);
    final online = probe == null ? true : await probe();
    final core = _core;
    if (core == null) return;
    final changed = online != state.online;
    if (changed || !_told) {
      _told = true;
      _quietly(() => core.setConnectivity(online: online, network: Network.wifi, cachedKeys: const []));
      state = state.copyWith(online: online);
      // Offline, the lists keep only what can play.
      if (changed) ref.read(syncProvider.notifier).changed();
    }
    refresh();
    await run();
  }

  void refresh() {
    final core = _core;
    if (core == null) return;
    _quietly(() => state = state.copyWith(marks: core.downloadMarks()));
  }

  void progress(DownloadProgress? p) {
    if (p != null) state = state.copyWith(progress: p);
  }

  /// Fetches what waits, one run at a time.
  Future<void> run() async {
    final core = _core;
    if (core == null || _running || !state.online || (state.marks?.pendingSongIds.isEmpty ?? true)) return;
    _running = true;
    try {
      // The core keeps some room free, and stops before a song that doesn't fit (0:
      // the system didn't say, and only the storage limit holds).
      final free = await _freeSpace();
      final done = await core.runDownloads(network: Network.wifi, freeBytes: BigInt.from(free));
      if (done.stop == DownloadStop.lowSpace && state.stop != DownloadStop.lowSpace) {
        ref.read(toastProvider).show('This computer is low on space, so downloads are waiting');
      }
      state = state.copyWith(stop: done.stop, clearProgress: true);
    } on ApiError {
      state = state.copyWith(clearProgress: true);
    } finally {
      _running = false;
    }
    refresh();
  }

  Future<int> _freeSpace() async {
    try {
      return await ref.read(coreBridgeProvider).freeSpace();
    } on Object {
      return 0;
    }
  }

  /// Runs a core call; its sentence comes back when refused.
  String? _change(void Function(Encore core) call) {
    final core = _core;
    if (core == null) return null;
    try {
      call(core);
    } on ApiError catch (e) {
      return e.message;
    }
    refresh();
    unawaited(run());
    return null;
  }

  String? add(DownloadTarget target) => _change((c) => c.download(target: target));
  String? remove(DownloadTarget target) => _change((c) => c.removeDownload(target: target));
  String? pause(DownloadTarget target, bool paused) =>
      _change((c) => c.pauseDownload(target: target, paused: paused));
  String? retry() => _change((c) => c.retryFailedDownloads());
  String? removeAll() => _change((c) => c.removeAllDownloads());
  String? setSettings(DownloadSettings settings) => _change((c) => c.setDownloadSettings(settings: settings));

  static void _quietly(Object? Function() call) {
    try {
      call();
    } on ApiError {
      // No profile, or Guest.
    }
  }
}

final downloadsProvider = NotifierProvider<DownloadsController, DownloadsUi>(DownloadsController.new);
