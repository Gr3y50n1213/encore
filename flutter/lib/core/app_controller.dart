import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bridge.dart';

/// The native core, or a fake in widget tests.
final coreBridgeProvider = Provider<CoreBridge>((ref) => NativeCoreBridge());

enum StartPhase { starting, ready, failed }

@immutable
class AppState {
  const AppState({
    this.phase = StartPhase.starting,
    this.appName = '',
    this.greeting = '',
    this.coreVersion = '',
    this.problem = '',
    this.core,
  });

  final StartPhase phase;

  /// The name, the sentence and the version are the core's own words.
  final String appName;
  final String greeting;
  final String coreVersion;

  /// Why the core could not start.
  final String problem;

  /// The started core. D3 opens the profile on it and listens to its events.
  final Encore? core;
}

/// Starts the core once.
class AppController extends Notifier<AppState> {
  bool _starting = false;

  @override
  AppState build() => const AppState();

  Future<void> start() async {
    if (_starting || state.phase == StartPhase.ready) return;
    _starting = true;
    final bridge = ref.read(coreBridgeProvider);
    try {
      await bridge.load();
      final core = bridge.open();
      state = AppState(
        phase: StartPhase.ready,
        appName: bridge.appName(),
        greeting: bridge.greeting(),
        coreVersion: bridge.version(),
        core: core,
      );
    } on Object catch (e) {
      state = AppState(
        phase: StartPhase.failed,
        problem: e is ApiError ? e.message : "The app's core could not start. $e",
      );
    } finally {
      _starting = false;
    }
  }
}

final appProvider = NotifierProvider<AppController, AppState>(AppController.new);
