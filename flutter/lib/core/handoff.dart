import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show Int64List;

import '../ui/toast.dart';
import 'app_controller.dart';

@immutable
class HandoffUi {
  const HandoffUi({this.devices, this.offer, this.controlled});

  /// The "Play on" list.
  final OutputDevices? devices;

  /// "Continue from …": a device that is playing, offered once.
  final OutputDevice? offer;

  /// The device being controlled from here ("Playing on …").
  final OutputDevice? controlled;
}

/// Handoff and remote control (CORE-API "Handoff and remote control").
class HandoffController extends Notifier<HandoffUi> {
  /// How long the Continue banner stays.
  static const offerStays = Duration(seconds: 8);

  Timer? _fade;

  @override
  HandoffUi build() {
    ref.onDispose(() => _fade?.cancel());
    return const HandoffUi();
  }

  Encore get _core => ref.read(coreProvider);
  Toaster get _toast => ref.read(toastProvider);

  void _set({
    OutputDevices? devices,
    OutputDevice? offer,
    OutputDevice? controlled,
    bool noOffer = false,
    bool noControl = false,
  }) =>
      state = HandoffUi(
        devices: devices ?? state.devices,
        offer: noOffer ? null : (offer ?? state.offer),
        controlled: noControl ? null : (controlled ?? state.controlled),
      );

  void refresh() {
    try {
      _set(devices: _core.outputDevices());
    } on ApiError {
      // No profile.
    }
  }

  void profileClosed() {
    _fade?.cancel();
    state = const HandoffUi();
  }

  void onEvent(CoreEvent e) {
    switch (e.kind) {
      case EventKind.devicesChanged:
        final devices = e.outputDevices;
        if (devices != null) {
          _set(devices: devices);
        } else {
          refresh();
        }
      case EventKind.continueAvailable:
        final device = e.device;
        if (device == null) return;
        _set(offer: device);
        _fade?.cancel();
        _fade = Timer(offerStays, dismissOffer);
      case EventKind.handoffIncoming:
        final handoff = e.handoff;
        if (handoff == null) return;
        // The music is here now.
        stopControl();
        _noOffer();
        ref.read(playerProvider).takeOver(handoff);
      case EventKind.handoffConfirmed:
        ref.read(playerProvider).pause();
        final name = e.handoff?.deviceName;
        if (name != null) _toast.show('Playing on $name');
      case EventKind.handoffFailed:
        _toast.show(e.handoff?.reason ?? "The other device didn't take the music");
      case EventKind.remoteCommand:
        final command = e.remoteCommand;
        if (command != null) ref.read(playerProvider).obey(command);
      case EventKind.remoteState:
        final device = e.device;
        if (device != null && device.deviceId == state.controlled?.deviceId) _set(controlled: device);
      default:
        break;
    }
  }

  void _noOffer() {
    _fade?.cancel();
    if (state.offer != null) _set(noOffer: true);
  }

  void dismissOffer() {
    final offer = state.offer;
    if (offer == null) return;
    _noOffer();
    try {
      _core.dismissContinue(deviceId: offer.deviceId);
    } on ApiError {
      // The banner is gone either way.
    }
  }

  Future<void> _attempt(Future<void> Function() call) async {
    try {
      await call();
    } on ApiError catch (e) {
      _toast.show(e.message);
    }
  }

  /// "Continue" on the banner, or taking the music back to this computer.
  Future<void> pull(String deviceId) {
    stopControl();
    _noOffer();
    return _attempt(() => _core.pullFrom(deviceId: deviceId));
  }

  Future<void> handOff(String deviceId) {
    stopControl();
    return _attempt(() => _core.handOffTo(deviceId: deviceId));
  }

  /// "Control only": the music stays there.
  void control(String deviceId) {
    try {
      final device = _core.controlOnly(deviceId: deviceId);
      if (device != null) _set(controlled: device);
    } on ApiError catch (e) {
      _toast.show(e.message);
    }
  }

  void stopControl() {
    if (state.controlled == null) return;
    _set(noControl: true);
    try {
      _core.stopRemoteControl();
    } on ApiError {
      // Gone with the profile.
    }
  }

  /// Sends a command to the controlled device; false when none is controlled.
  bool send(
    RemoteCommandKind kind, {
    int? positionMs,
    double? level,
    List<int> songIds = const [],
    int? uid,
  }) {
    final device = state.controlled;
    if (device == null) return false;
    unawaited(_attempt(() => _core.remoteCommand(
          deviceId: device.deviceId,
          command: RemoteCommand(
            kind: kind,
            positionMs: positionMs,
            level: level,
            songIds: Int64List.fromList(songIds),
            uid: uid,
            swipe: false,
          ),
        )));
    return true;
  }

  Future<void> rename(String deviceId, String name) async {
    await _attempt(() => _core.renameDevice(deviceId: deviceId, name: name));
    refresh();
  }
}

final handoffProvider = NotifierProvider<HandoffController, HandoffUi>(HandoffController.new);
