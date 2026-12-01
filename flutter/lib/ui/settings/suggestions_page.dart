import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_controller.dart';
import '../../desktop/power.dart';
import '../components.dart' show songsCount;
import '../dialogs.dart';
import '../material.dart';
import 'common.dart';

/// Board 38: Made for you, how adventurous the picks are, how they do, and forgetting.
class SuggestionsPage extends ConsumerStatefulWidget {
  const SuggestionsPage({super.key});

  @override
  ConsumerState<SuggestionsPage> createState() => _SuggestionsPageState();
}

class _SuggestionsPageState extends ConsumerState<SuggestionsPage> {
  Encore get _core => ref.read(coreProvider);

  void _changed() {
    // Home and Mixes read their shelf again.
    ref.read(syncProvider.notifier).changed();
    if (mounted) setState(() {});
  }

  Future<void> _mixes(bool enabled, int hour) async {
    await run(ref, () => _core.setMixSettings(enabled: enabled, refreshHour: hour));
    _changed();
  }

  Future<void> _reset() async {
    final yes = await confirm(
      context,
      title: 'Reset what the app learned?',
      line: 'Likes, playlists, history and Not interested stay. No device can undo this.',
      yes: 'Reset',
      destructive: true,
    );
    if (!yes) return;
    await run(ref, _core.resetSuggestions, done: 'Suggestions reset');
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final mixes = tryRead(_core.mixSettings);
    final level = tryRead(_core.adventurousness);
    final stats = tryRead(_core.suggestionStats);
    final hidden = tryRead(_core.hiddenMixes) ?? const <HiddenMix>[];
    return SettingsPage(
      title: 'Mixes and suggestions',
      children: [
        if (mixes != null) ...[
          SettingsSwitch(
            'Made for you',
            line: 'Daily mixes. Off: only pinned mixes stay',
            value: mixes.enabled,
            onChanged: (on) => unawaited(_mixes(on, mixes.refreshHour)),
          ),
          SettingsChoice<int>(
            'New mixes from',
            value: mixes.refreshHour,
            choices: {for (var h = 0; h < 24; h++) h: '${h.toString().padLeft(2, '0')}:00'},
            onChanged: (h) => unawaited(_mixes(mixes.enabled, h)),
          ),
        ],
        if (level != null) ...[
          SettingsChoice<Adventurousness>(
            'Adventurousness',
            line: adventureLine(level),
            value: level,
            choices: const {
              Adventurousness.familiar: 'Familiar',
              Adventurousness.balanced: 'Balanced',
              Adventurousness.adventurous: 'Adventurous',
            },
            onChanged: (v) async {
              await run(ref, () => _core.setAdventurousness(level: v));
              _changed();
            },
          ),
        ],
        const _SoundRows(),
        if (hidden.isNotEmpty) ...[
          const SettingsGroup('Hidden mixes'),
          for (final m in hidden)
            SettingsRow(
              m.title,
              line: m.subtitle,
              trailing: TextButton(
                onPressed: () async {
                  await run(ref, () => _core.unhideMix(mixId: m.mixId), done: 'Back in today’s mixes');
                  _changed();
                },
                child: const Text('Show again'),
              ),
            ),
        ],
        SettingsRow('Not interested', icon: Icons.thumb_down_outlined, onTap: () => unawaited(context.push('/settings/not-interested'))),
        SettingsRow('Removed from library', icon: Icons.remove_circle_outline_rounded, onTap: () => unawaited(context.push('/settings/removed'))),
        if (stats != null && stats.shelves.isNotEmpty) ...[
          const SettingsGroup('How suggestions are doing, last 4 weeks'),
          for (final s in stats.shelves)
            SettingsRow(
              s.shelf,
              line: '${s.plays} plays · ${percent(s.finishedPer1000)} finished · ${percent(s.earlySkipsPer1000)} skipped early',
            ),
        ],
        const SettingsGroup('Start over'),
        SettingsRow('Reset suggestions', icon: Icons.restart_alt_rounded, destructive: true, onTap: () => unawaited(_reset())),
      ],
    );
  }
}

/// Sound analysis (Phase 10): off until asked, with how far it is and forgetting it.
class _SoundRows extends ConsumerStatefulWidget {
  const _SoundRows();

  @override
  ConsumerState<_SoundRows> createState() => _SoundRowsState();
}

class _SoundRowsState extends ConsumerState<_SoundRows> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sound = ref.read(soundProvider.notifier)..refresh();
      unawaited(sound.checkPower());
    });
  }

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete the sound analysis?',
      line: 'It is forgotten on this computer, on your other devices and on the companion server.',
      yes: 'Delete',
      destructive: true,
    );
    if (!yes || !mounted) return;
    await run(ref, () => ref.read(coreProvider).deleteSoundAnalysis(), done: 'Sound analysis deleted');
    if (mounted) ref.read(soundProvider.notifier).refresh();
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(soundProvider);
    if (status == null) return const SizedBox.shrink();
    final on = status.settings.enabled;
    final power = ref.watch(powerSeenProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSwitch(
          'Sound analysis',
          line: 'Works out what songs sound like, for moods in Search and even volume. '
              'Reads about 1 MB of each song, while the app is open, the computer is plugged in '
              'and battery saver is off',
          value: on,
          onChanged: (value) async => say(ref, await ref.read(soundProvider.notifier).setEnabled(value)),
        ),
        if (on || status.analysed > 0)
          SettingsRow(
            '${status.analysed} of ${songsCount(status.songs)} analysed',
            line: soundLine(status, power),
            icon: Icons.graphic_eq_rounded,
          ),
        if (status.analysed > 0)
          SettingsRow(
            'Delete sound analysis',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            onTap: () => unawaited(_delete()),
          ),
      ],
    );
  }
}

/// Why the analysis isn't running, or that it is.
String soundLine(SoundStatus status, [PowerNow? power]) {
  if (!status.settings.enabled) return 'Off';
  if (!status.modelLoaded) return 'This copy of the app has no sound model';
  if (status.running) return 'Working';
  if (power != null && status.analysed + status.unavailable < status.songs) {
    if (!power.pluggedIn) return 'Waiting for the charger';
    if (power.saver) return 'Paused: battery saver is on';
  }
  return switch (status.lastStop) {
    SoundStop.offline => 'Waiting for the network',
    SoundStop.serverBusy => "The server didn't send songs; it is tried again after the next sync",
    SoundStop.signInNeeded => 'Sign in again to carry on',
    _ => status.analysed >= status.songs ? 'All done' : 'Carries on after the next sync',
  };
}

String adventureLine(Adventurousness level) => switch (level) {
      Adventurousness.familiar => 'About 1 in 20 picks will be new to you',
      Adventurousness.balanced => 'About 1 in 10 picks will be new to you',
      Adventurousness.adventurous => 'About 1 in 5 picks will be new to you',
    };

/// A per-1,000 number as a percentage: 123 is 12.3%.
String percent(int per1000) => '${(per1000 / 10).toStringAsFixed(1)}%';

class NotInterestedPage extends ConsumerStatefulWidget {
  const NotInterestedPage({super.key});

  @override
  ConsumerState<NotInterestedPage> createState() => _NotInterestedPageState();
}

class _NotInterestedPageState extends ConsumerState<NotInterestedPage> {
  Future<void> _change(void Function() call) async {
    await run(ref, call);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final core = ref.watch(coreProvider);
    final items = tryRead(core.notInterestedList) ?? const <NotInterestedItem>[];
    return SettingsPage(
      title: 'Not interested',
      children: [
        if (items.isEmpty) const SettingsNote('Nothing here. Songs and artists you turn down are listed.'),
        for (final item in items)
          SettingsRow(
            item.label,
            line: reasonLine(item.reason),
            trailing: TextButton(
              onPressed: () => unawaited(_change(() => core.removeNotInterested(item: item))),
              child: const Text('Remove'),
            ),
          ),
        if (items.isNotEmpty)
          SettingsRow(
            'Clear list',
            destructive: true,
            onTap: () async {
              final yes = await confirm(
                context,
                title: 'Clear the Not interested list?',
                line: 'These songs and artists can be suggested again.',
                yes: 'Clear list',
              );
              if (yes) await _change(core.clearNotInterested);
            },
          ),
      ],
    );
  }
}

String reasonLine(NotInterestedReason r) => switch (r) {
      NotInterestedReason.notMyTaste => 'Not my taste',
      NotInterestedReason.heardTooMuch => 'Heard it too much',
      NotInterestedReason.wrongMoment => 'Wrong moment',
    };

/// Songs removed from the library: put back from here.
class RemovedPage extends ConsumerStatefulWidget {
  const RemovedPage({super.key});

  @override
  ConsumerState<RemovedPage> createState() => _RemovedPageState();
}

class _RemovedPageState extends ConsumerState<RemovedPage> {
  Future<void> _restore(List<String> keys) async {
    await run(ref, () => ref.read(coreProvider).restoreToLibrary(songKeys: keys), done: 'Put back');
    ref.read(syncProvider.notifier).changed();
    ref.read(likesProvider.notifier).bump();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final removed = tryRead(ref.watch(coreProvider).removedFromLibrary) ?? const <RemovedSong>[];
    return SettingsPage(
      title: 'Removed from library',
      children: [
        if (removed.isEmpty) const SettingsNote('Nothing was removed. Your server and its files are never changed.'),
        if (removed.length > 1)
          SettingsRow('Put all back', icon: Icons.restore_rounded, onTap: () => unawaited(_restore([for (final r in removed) r.songKey]))),
        for (final r in removed)
          SettingsRow(
            r.title,
            line: [r.artist, ?r.album].join(' · '),
            trailing: TextButton(onPressed: () => unawaited(_restore([r.songKey])), child: const Text('Put back')),
          ),
      ],
    );
  }
}
