import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../core/downloads.dart';
import '../player/player_controller.dart';
import '../ui/home_screen.dart' show homeProvider;
import '../ui/material.dart';
import 'window_control.dart';

/// A command the app was started with (a Jump List line clicked while it was
/// closed), done once a profile is open.
final startCommandProvider = Provider<String?>((ref) => null);

/// "--command=next" among the arguments.
String? commandIn(List<String> arguments) {
  for (final a in arguments) {
    if (a.startsWith('--command=')) return a.substring('--command='.length);
  }
  return null;
}

/// How far a timed sleep timer has run, 0 to 1; null for the other kinds.
double? sleepProgress(SleepTimer timer, int nowUtcMs) {
  final whole = timer.endsAtUtcMs - timer.setUtcMs;
  if (timer.mode != SleepTimerMode.minutes || whole <= 0) return null;
  return ((nowUtcMs - timer.setUtcMs) / whole).clamp(0.0, 1.0);
}

/// Ties the app to the places the system gives it outside its window (section 20):
/// the buttons under the taskbar picture, progress on the taskbar button for a
/// library sync, downloads and the sleep timer, the Jump List with the pinned mixes,
/// the notification area's menu, and the commands they all send.
class DesktopLinks extends ConsumerStatefulWidget {
  const DesktopLinks({required this.router, required this.child, super.key});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<DesktopLinks> createState() => _DesktopLinksState();
}

class _DesktopLinksState extends ConsumerState<DesktopLinks> {
  late final WindowControl _window = ref.read(windowControlProvider);
  StreamSubscription<String>? _commands;
  ProviderSubscription<AsyncValue<Home>>? _home;
  PlayerController? _player;
  Timer? _sleepTicks;
  String? _waiting;
  (bool, bool, String)? _told;
  double? _progress;
  List<MixSummary> _mixes = const [];

  @override
  void initState() {
    super.initState();
    _waiting = ref.read(startCommandProvider);
    _commands = _window.commands.listen(_do);
    unawaited(_start());
    ref.listenManual(appProvider.select((s) => s.profileId), (_, id) => _profile(id), fireImmediately: false);
  }

  Future<void> _start() async {
    await _window.start();
    if (!mounted) return;
    if (_window.features.value.tray) {
      unawaited(_window.setTray(ref.read(preferencesProvider).trayIcon));
    }
    if (_window.features.value.taskbar) {
      ref.listenManual(syncProvider, (_, _) => _showProgress());
      ref.listenManual(downloadsProvider.select((d) => d.progress), (_, _) => _showProgress());
    }
    _profile(ref.read(appProvider).profileId);
  }

  void _profile(String? id) {
    if (!mounted) return;
    final features = _window.features.value;
    _home?.close();
    _home = null;
    _mixes = const [];
    if (id == null) {
      _detach();
      if (features.taskbar) _jumpList();
      return;
    }
    _attach();
    if (features.taskbar) {
      _jumpList();
      _home = ref.listenManual(homeProvider, (_, home) {
        final mixes = home.value?.madeForYou.mixes;
        if (mixes == null) return;
        _mixes = mixes;
        _jumpList();
      }, fireImmediately: true);
    }
    final waiting = _waiting;
    if (waiting != null) {
      _waiting = null;
      scheduleMicrotask(() => _do(waiting));
    }
  }

  void _attach() {
    final player = ref.read(playerProvider);
    if (!identical(player, _player)) {
      _detach();
      _player = player
        ..state.addListener(_playing)
        ..sleepTimer.addListener(_sleeping);
    }
    // Told again: what the runner can show may only just be known.
    _told = null;
    _playing();
    _sleeping();
  }

  void _detach() {
    _player
      ?..state.removeListener(_playing)
      ..sleepTimer.removeListener(_sleeping);
    _player = null;
    _sleepTicks?.cancel();
    _sleepTicks = null;
    _told = null;
    if (_window.features.value.taskbar || _window.features.value.tray) {
      unawaited(_window.setPlayback(song: false, playing: false, title: ''));
    }
  }

  void _playing() {
    final features = _window.features.value;
    if (!features.taskbar && !features.tray) return;
    final state = _player!.state.value;
    final song = state.current?.song;
    final now = (song != null, state.playing, song == null ? '' : '${song.title} · ${song.artist}');
    if (now == _told) return;
    _told = now;
    unawaited(_window.setPlayback(song: now.$1, playing: now.$2, title: now.$3));
  }

  void _sleeping() {
    if (!_window.features.value.taskbar) return;
    final timed = _player?.sleepTimer.value?.mode == SleepTimerMode.minutes;
    if (timed) {
      _sleepTicks ??= Timer.periodic(const Duration(seconds: 5), (_) => _showProgress());
    } else {
      _sleepTicks?.cancel();
      _sleepTicks = null;
    }
    _showProgress();
  }

  /// One bar for what is timed: the sync first, then downloads, then the timer.
  void _showProgress() {
    if (!mounted) return;
    final sync = ref.read(syncProvider);
    final download = ref.read(downloadsProvider).progress;
    final timer = _player?.sleepTimer.value;
    final value = sync.running && sync.total > 0
        ? (sync.done / sync.total).clamp(0.0, 1.0)
        : download != null && download.songsTotal > 0
            ? (download.songsDone / download.songsTotal).clamp(0.0, 1.0)
            : timer == null
                ? null
                : sleepProgress(timer, DateTime.now().millisecondsSinceEpoch);
    if (value == _progress) return;
    _progress = value;
    unawaited(_window.setProgress(value));
  }

  /// The pinned mixes, then the three tasks every profile has. Another profile's
  /// mixes never stay.
  void _jumpList() {
    unawaited(_window.setJumpList([
      for (final m in _mixes)
        if (m.pinned) (title: m.title, command: 'mix:${m.mixId}'),
      (title: 'Play or pause', command: 'playpause'),
      (title: 'Next song', command: 'next'),
      (title: 'Start a mix', command: 'mix'),
    ]));
  }

  void _do(String command) {
    if (!mounted) return;
    if (command == 'quit') {
      unawaited(_window.close());
      return;
    }
    if (ref.read(appProvider).profileId == null) {
      // Done when a profile opens.
      _waiting = command;
      return;
    }
    final player = ref.read(playerProvider);
    switch (command) {
      case 'playpause':
        player.togglePlayPause();
      case 'next':
        player.next();
      case 'previous':
        player.previous();
      case 'settings':
        unawaited(widget.router.push('/settings'));
      case 'mix':
        unawaited(_startMix(player));
      case _ when command.startsWith('mix:'):
        player.playMix(command.substring(4));
    }
  }

  Future<void> _startMix(PlayerController player) async {
    try {
      final home = await ref.read(coreProvider).home();
      final mix = home.madeForYou.mixes.firstOrNull;
      if (mix != null && mounted) player.playMix(mix.mixId);
    } on ApiError {
      // No mixes to start.
    }
  }

  @override
  void dispose() {
    unawaited(_commands?.cancel());
    _sleepTicks?.cancel();
    _player
      ?..state.removeListener(_playing)
      ..sleepTimer.removeListener(_sleeping);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
