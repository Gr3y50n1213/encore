import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_controller.dart';
import '../core/handoff.dart';
import '../theme/encore_theme.dart';
import 'dialogs.dart';
import 'material.dart';
import 'menus.dart';
import 'settings/common.dart';
import 'settings/servers_page.dart' show platformIcon;

/// "Play on" (board 12, item 5): shown when a companion server is connected.
class PlayOnButton extends ConsumerWidget {
  const PlayOnButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(handoffProvider.select((h) => h.devices?.state));
    // Without a companion there is nothing to play on.
    if (state == null || state == OutputState.noCompanion || state == OutputState.notAvailable) {
      return const SizedBox.shrink();
    }
    final controlling = ref.watch(handoffProvider.select((h) => h.controlled != null));
    return IconButton(
      key: const Key('play-on'),
      tooltip: 'Play on',
      isSelected: controlling,
      onPressed: () => unawaited(showPlayOn(context)),
      icon: const Icon(Icons.devices_rounded),
    );
  }
}

Future<void> showPlayOn(BuildContext context) =>
    showDialog<void>(context: context, builder: (context) => const _PlayOn());

class _PlayOn extends ConsumerStatefulWidget {
  const _PlayOn();

  @override
  ConsumerState<_PlayOn> createState() => _PlayOnState();
}

class _PlayOnState extends ConsumerState<_PlayOn> {
  @override
  void initState() {
    super.initState();
    scheduleMicrotask(() {
      if (mounted) ref.read(handoffProvider.notifier).refresh();
    });
  }

  Future<void> _rename(OutputDevice d) async {
    final name = await askName(context, title: 'Rename device', start: d.name, yes: 'Rename');
    if (name != null) await ref.read(handoffProvider.notifier).rename(d.deviceId, name);
  }

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(handoffProvider.select((h) => h.devices));
    final handoff = ref.read(handoffProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Play on'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (devices?.state == OutputState.noOtherDevices)
                const SettingsNote('Sign in on another device to hand off music.'),
              if (devices?.state == OutputState.unreachable) ...[
                SettingsNote(devices?.reason ?? "The companion server can't be reached.", error: true),
                TextButton(onPressed: handoff.refresh, child: const Text('Try again')),
              ],
              for (final d in devices?.devices ?? const <OutputDevice>[])
                Opacity(
                  opacity: d.state == DeviceState.offline ? 0.5 : 1,
                  child: SettingsRow(
                    d.thisDevice ? 'This computer' : d.name,
                    key: ValueKey('output-${d.deviceId}'),
                    line: deviceLine(d),
                    icon: platformIcon(d.platform),
                    onTap: d.state == DeviceState.offline
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            if (!d.thisDevice) {
                              unawaited(handoff.handOff(d.deviceId));
                              return;
                            }
                            // "This computer" while another plays: bring the music here.
                            final playing = devices?.devices
                                .where((o) => !o.thisDevice && o.state == DeviceState.playing)
                                .firstOrNull;
                            if (playing != null) {
                              unawaited(handoff.pull(playing.deviceId));
                            } else {
                              handoff.stopControl();
                            }
                          },
                    trailing: d.thisDevice
                        ? null
                        : MoreButton(
                            tooltip: 'Manage ${d.name}',
                            color: scheme.onSurfaceVariant,
                            actions: (_) => [
                              if (d.state != DeviceState.offline)
                                MenuAction('Control only', () {
                                  Navigator.of(context).pop();
                                  handoff.control(d.deviceId);
                                }),
                              MenuAction('Rename', () => unawaited(_rename(d))),
                            ],
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    );
  }
}

String deviceLine(OutputDevice d) {
  final song = d.song;
  return switch (d.state) {
    DeviceState.offline => 'Offline',
    DeviceState.idle => 'Idle',
    DeviceState.playing || DeviceState.paused => [
        d.state == DeviceState.playing ? 'Playing' : 'Paused',
        if (d.privateListening) 'Private listening' else if (song != null) '${song.title}, ${song.artist}',
      ].join(' · '),
  };
}

/// Over the player bar: "Continue from …", and "Playing on …" with its controls.
class HandoffBars extends ConsumerWidget {
  const HandoffBars({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = ref.watch(handoffProvider);
    final handoff = ref.read(handoffProvider.notifier);
    final offer = ui.offer;
    final controlled = ui.controlled;
    if (offer == null && controlled == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final type = EncoreType.of(context);
    Widget bar(Key key, String title, String line, List<Widget> buttons) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          child: Material(
            key: key,
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(24),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.listRowTitle.copyWith(color: scheme.onSecondaryContainer)),
                        Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: type.caption.copyWith(color: scheme.onSecondaryContainer)),
                      ],
                    ),
                  ),
                  ...buttons,
                ],
              ),
            ),
          ),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (offer != null)
          bar(const Key('continue-banner'), 'Continue from ${offer.name}', deviceLine(offer), [
            TextButton(onPressed: () => unawaited(handoff.pull(offer.deviceId)), child: const Text('Continue')),
            IconButton(tooltip: 'Dismiss', onPressed: handoff.dismissOffer, icon: const Icon(Icons.close_rounded)),
          ]),
        if (controlled != null)
          bar(const Key('remote-bar'), 'Playing on ${controlled.name}', deviceLine(controlled), [
            IconButton(
              tooltip: 'Previous on ${controlled.name}',
              onPressed: () => handoff.send(RemoteCommandKind.previous),
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton(
              tooltip: controlled.state == DeviceState.playing ? 'Pause ${controlled.name}' : 'Play on ${controlled.name}',
              onPressed: () => handoff.send(
                controlled.state == DeviceState.playing ? RemoteCommandKind.pause : RemoteCommandKind.play,
              ),
              icon: Icon(controlled.state == DeviceState.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
            IconButton(
              tooltip: 'Next on ${controlled.name}',
              onPressed: () => handoff.send(RemoteCommandKind.next),
              icon: const Icon(Icons.skip_next_rounded),
            ),
            IconButton(
              tooltip: 'Its queue and volume',
              onPressed: () => unawaited(showDialog<void>(context: context, builder: (_) => const _RemoteQueueDialog())),
              icon: const Icon(Icons.queue_music_rounded),
            ),
            IconButton(
              tooltip: 'Move the music here',
              onPressed: () => unawaited(handoff.pull(controlled.deviceId)),
              icon: const Icon(Icons.computer_rounded),
            ),
            IconButton(tooltip: 'Stop controlling', onPressed: handoff.stopControl, icon: const Icon(Icons.close_rounded)),
          ]),
      ],
    );
  }
}

/// The playing device's queue (`remote_queue`) and its volume.
class _RemoteQueueDialog extends ConsumerStatefulWidget {
  const _RemoteQueueDialog();

  @override
  ConsumerState<_RemoteQueueDialog> createState() => _RemoteQueueDialogState();
}

class _RemoteQueueDialogState extends ConsumerState<_RemoteQueueDialog> {
  RemoteQueue? _queue;
  String? _problem;
  double? _volume;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final device = ref.read(handoffProvider).controlled;
    if (device == null) return;
    try {
      final queue = await ref.read(coreProvider).remoteQueue(deviceId: device.deviceId);
      if (mounted) setState(() => _queue = queue);
    } on ApiError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final device = ref.watch(handoffProvider.select((h) => h.controlled));
    final handoff = ref.read(handoffProvider.notifier);
    final queue = _queue;
    Widget row(RemoteQueueItem item, {bool current = false}) => SettingsRow(
          item.song.title,
          line: item.song.artist,
          icon: current ? Icons.graphic_eq_rounded : null,
          onTap: current
              ? null
              : () {
                  handoff.send(RemoteCommandKind.jumpTo, uid: item.uid);
                  Navigator.of(context).pop();
                },
          trailing: current
              ? null
              : IconButton(
                  tooltip: 'Remove ${item.song.title}',
                  onPressed: () {
                    handoff.send(RemoteCommandKind.remove, uid: item.uid);
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
        );
    return AlertDialog(
      title: Text(device?.name ?? 'Queue'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (device != null)
                Row(
                  children: [
                    const Icon(Icons.volume_up_rounded),
                    Expanded(
                      child: Slider(
                        label: 'Volume',
                        value: (_volume ?? device.volume).clamp(0.0, 1.0),
                        onChanged: (v) => setState(() => _volume = v),
                        onChangeEnd: (v) => handoff.send(RemoteCommandKind.setVolume, level: v),
                      ),
                    ),
                  ],
                ),
              if (_problem != null) SettingsNote(_problem!, error: true),
              if (queue == null && _problem == null) const LinearProgressIndicator(),
              if (queue != null) ...[
                if (queue.current case final current?) row(current, current: true),
                if (queue.upNext.isNotEmpty) const SettingsGroup('Up Next'),
                for (final item in queue.upNext) row(item),
                if (queue.autoplay.isNotEmpty) const SettingsGroup('Autoplay'),
                for (final item in queue.autoplay) row(item),
              ],
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
    );
  }
}
