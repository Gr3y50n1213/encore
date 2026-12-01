import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'window_control.dart';

/// What the computer's power is like now, for work that waits for the mains.
@immutable
class PowerNow {
  const PowerNow({this.pluggedIn = true, this.saver = false});

  /// On the mains, or a computer with no battery.
  final bool pluggedIn;

  /// Battery saver (Linux: the power saver profile) is on.
  final bool saver;

  bool get allows => pluggedIn && !saver;

  @override
  bool operator ==(Object other) => other is PowerNow && other.pluggedIn == pluggedIn && other.saver == saver;

  @override
  int get hashCode => Object.hash(pluggedIn, saver);
}

typedef PowerProbe = Future<PowerNow> Function();

/// Windows: the runner answers both (`GetSystemPowerStatus`). Linux: the mains from
/// /sys/class/power_supply, the power saver profile from the runner. Null: it is never
/// asked (widget tests), and the computer counts as plugged in.
final powerProbeProvider = Provider<PowerProbe?>((ref) {
  final window = ref.watch(windowControlProvider);
  return () async {
    final told = await window.power();
    final plugged = Platform.isLinux
        ? linuxPluggedIn(Directory('/sys/class/power_supply'))
        : told?['pluggedIn'] != false;
    return PowerNow(pluggedIn: plugged, saver: told?['saver'] == true);
  };
});

/// Whether Linux's power supplies say this computer is on the mains. With no battery
/// of its own (a mouse's or a headset's doesn't count), or nothing to read, it is.
bool linuxPluggedIn(Directory supplies) {
  String read(String supply, String name) {
    try {
      return File('$supply/$name').readAsStringSync().trim();
    } on IOException {
      return '';
    }
  }

  var battery = false, charging = false, discharging = false;
  var charger = false, mainsOn = false, otherOn = false;
  final List<FileSystemEntity> found;
  try {
    found = supplies.listSync();
  } on IOException {
    return true;
  }
  for (final entry in found) {
    final supply = entry.path;
    if (read(supply, 'scope') == 'Device') continue;
    final type = read(supply, 'type');
    if (type == 'Battery') {
      if (read(supply, 'present') == '0') continue;
      battery = true;
      final status = read(supply, 'status');
      discharging |= status == 'Discharging';
      charging |= status == 'Charging' || status == 'Full' || status == 'Not charging';
    } else if (type == 'Mains' || type == 'Wireless' || type.startsWith('USB')) {
      final online = read(supply, 'online');
      if (online.isEmpty) continue;
      charger = true;
      if (online == '0') continue;
      if (type == 'Mains') {
        mainsOn = true;
      } else {
        otherOn = true;
      }
    }
  }
  if (!battery || mainsOn) return true;
  // A USB port can say it is online while it only gives power away.
  if (discharging) return false;
  if (otherOn) return true;
  return !charger && charging;
}
