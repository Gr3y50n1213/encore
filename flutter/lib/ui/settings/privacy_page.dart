import 'dart:async';
import 'dart:io';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_controller.dart';
import '../../core/folders.dart';
import '../../desktop/window_control.dart';
import '../dialogs.dart';
import '../material.dart';
import '../toast.dart';
import 'common.dart';

/// Board 19: what is learned, what is hidden, what leaves this computer, and taking
/// it all away.
class PrivacyPage extends ConsumerStatefulWidget {
  const PrivacyPage({super.key});

  @override
  ConsumerState<PrivacyPage> createState() => _PrivacyPageState();
}

class _PrivacyPageState extends ConsumerState<PrivacyPage> {
  HouseholdLearning? _household;
  bool _busy = false;

  Encore get _core => ref.read(coreProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_loadHousehold());
  }

  void _reload() {
    if (mounted) setState(() {});
  }

  Future<void> _loadHousehold() async {
    try {
      final h = await ref.read(coreProvider).householdLearning();
      if (mounted) setState(() => _household = h);
    } on ApiError {
      // No companion server: the switch isn't shown.
    }
  }

  Future<void> _change(FutureOr<void> Function() call) async {
    await run(ref, call);
    ref.read(listeningProvider.notifier).bump();
    _reload();
  }

  Future<void> _explicit(ExplicitFilter filter, bool on) async {
    String? pin;
    if (!on && filter.pinNeededToTurnOff) {
      pin = await askText(context, title: 'Show explicit songs', label: 'PIN', yes: 'Show them', secret: true);
      if (pin == null) return;
    }
    await _change(() => _core.setHideExplicit(hide_: on, pin: pin));
    ref.read(syncProvider.notifier).changed();
    ref.read(playerProvider).refreshQueue();
  }

  Future<void> _setHousehold(bool on) => _change(() async => _household = await _core.setHouseholdLearning(on_: on));

  /// A file of this profile in the Documents folder; the toast says where.
  Future<void> _save(ProfileSummary p, {required bool backup}) async {
    final toast = ref.read(toastProvider);
    setState(() => _busy = true);
    await run(ref, () async {
      final folder = ref.read(foldersProvider).documents();
      await folder.create(recursive: true);
      final now = DateTime.now();
      final stamp = '${now.year}${_two(now.month)}${_two(now.day)}-${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';
      final path = '${folder.path}${Platform.pathSeparator}'
          '${backup ? 'encore-backup-$stamp.sqlite' : 'encore-export-$stamp.json'}';
      if (backup) {
        await _core.backupProfile(profileId: p.profileId, destPath: path);
      } else {
        await _core.exportProfile(profileId: p.profileId, destPath: path);
      }
      toast.show('Saved to $path', duration: const Duration(seconds: 12));
    });
    if (mounted) setState(() => _busy = false);
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  Future<void> _restore(ProfileSummary p) async {
    const replaces = "It replaces this profile's library, history and settings on this computer. The one it replaces is kept beside it.";
    final window = ref.read(windowControlProvider);
    final String? path;
    if (window.features.value.chooser) {
      // Asked first: choosing the file is not yet a yes.
      final yes = await confirm(context, title: 'Restore from a backup', line: replaces, yes: 'Choose the file');
      if (!yes || !mounted) return;
      path = await window.chooseFile('Restore from a backup', kind: 'Encore backups', extensions: const ['*']);
    } else {
      path = await askText(
        context,
        title: 'Restore from a backup',
        label: 'Path of the backup file',
        line: replaces,
        yes: 'Restore',
      );
    }
    if (path == null || !mounted) return;
    final problem = await ref.read(appProvider.notifier).restore(p, path);
    ref.read(toastProvider).show(problem ?? 'Restored');
    _reload();
  }

  Future<void> _clearHistory() async {
    var recapsToo = false;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, set) => AlertDialog(
          title: const Text('Clear listening history?'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  "Every play and lyric tap so far is deleted here, on your companion server and on every device. This can't be undone.",
                ),
                CheckboxListTile(
                  title: const Text('Delete past recaps'),
                  value: recapsToo,
                  onChanged: (v) => set(() => recapsToo = v ?? false),
                ),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Clear history')),
          ],
        ),
      ),
    );
    if (yes != true) return;
    var plays = 0;
    final ok = await run(ref, () {
      plays = _core.clearListeningHistory();
      if (recapsToo) _core.deletePastRecaps();
    });
    if (!ok) return;
    ref.read(toastProvider).show(plays == 1 ? '1 play deleted' : '$plays plays deleted');
    ref.read(syncProvider.notifier).changed();
    _reload();
  }

  Future<void> _deleteEverywhere(ProfileSummary p) async {
    final typed = await askText(
      context,
      title: 'Delete ${p.displayName} everywhere?',
      label: 'Type ${p.displayName}',
      line: "The profile is deleted on your companion server and on this computer. Your media server and music aren't touched.",
      yes: 'Delete everywhere',
    );
    if (typed == null || !mounted) return;
    final router = GoRouter.of(context);
    final problem = await ref.read(appProvider.notifier).deleteEverywhere(p, typed);
    if (problem != null) {
      say(ref, problem);
      return;
    }
    router.go(ref.read(coreProvider).profiles().isEmpty ? '/welcome' : '/profiles');
  }

  Future<void> _connections() {
    final contacted = tryRead(_core.connections) ?? const <ContactedAddress>[];
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('What this app connects to'),
        content: SizedBox(
          width: 440,
          child: contacted.isEmpty
              ? const Text('Nothing in the last 7 days.')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final c in contacted)
                        SettingsRow(c.address, line: '${c.count} requests · last ${ago(c.lastUtcMs)}'),
                    ],
                  ),
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(listeningProvider);
    ref.watch(appProvider.select((s) => s.profileId));
    final listening = tryRead(_core.listeningState);
    final filter = tryRead(_core.explicitFilter);
    final syncListening = tryRead(_core.syncListening);
    final sync = tryRead(_core.syncStatus);
    final connected = sync != null && sync.state != SyncState.notConnected;
    final profile = tryRead(_core.profiles)?.where((p) => p.active).firstOrNull;
    final pending = tryRead(_core.pendingProfileDeletes) ?? const <PendingDelete>[];
    final household = _household;
    return SettingsPage(
      title: 'Privacy and data',
      children: [
        if (_busy) const LinearProgressIndicator(),
        const SettingsGroup('Listening'),
        if (listening != null) ...[
          SettingsSwitch(
            'Learn from my listening',
            line: 'For mixes and suggestions. Off: nothing is learned',
            value: listening.learning,
            onChanged: listening.guest ? null : (on) => unawaited(_change(() => _core.setLearning(on_: on))),
          ),
          SettingsSwitch(
            'Private listening',
            line: 'What you play now is not kept or shown to your other devices',
            value: listening.privateListening,
            onChanged: listening.guest ? null : (on) => unawaited(_change(() => _core.setPrivateListening(on_: on))),
          ),
          if (listening.guest) const SettingsNote('Guest, nothing is saved'),
        ],
        if (syncListening != null)
          SettingsSwitch(
            'Sync listening to my server',
            line: 'Off: what you play from now on stays on this computer',
            value: syncListening,
            onChanged: (on) => unawaited(_change(() => _core.setSyncListening(on_: on))),
          ),
        if (household != null && household.available) ...[
          SettingsSwitch(
            'Household learning',
            line: household.privacy,
            value: household.enabled,
            onChanged: (on) => unawaited(_setHousehold(on)),
          ),
        ],
        if (filter != null) ...[
          const SettingsGroup('Explicit songs'),
          SettingsSwitch(
            'Hide explicit songs',
            line: '${filter.markedSongs} songs are marked explicit',
            value: filter.hideExplicit,
            onChanged: (on) => unawaited(_explicit(filter, on)),
          ),
          for (final s in filter.sources)
            if (s.note case final note?) SettingsNote(note),
        ],
        const SettingsGroup('Your data'),
        SettingsRow('What this app connects to', icon: Icons.language_rounded, onTap: () => unawaited(_connections())),
        if (profile != null) ...[
          SettingsRow(
            'Export my data',
            line: 'One file with your plays, likes and playlists. No sign-ins',
            icon: Icons.file_download_outlined,
            onTap: _busy ? null : () => unawaited(_save(profile, backup: false)),
          ),
          SettingsRow(
            'Back up this profile',
            line: "A copy of the profile's database. No sign-ins",
            icon: Icons.save_outlined,
            onTap: _busy ? null : () => unawaited(_save(profile, backup: true)),
          ),
          SettingsRow('Restore from a backup', icon: Icons.restore_rounded, onTap: () => unawaited(_restore(profile))),
          SettingsRow(
            'Clear listening history',
            icon: Icons.delete_sweep_outlined,
            destructive: true,
            onTap: () => unawaited(_clearHistory()),
          ),
          if (connected)
            SettingsRow(
              'Delete profile everywhere',
              icon: Icons.delete_forever_outlined,
              destructive: true,
              onTap: () => unawaited(_deleteEverywhere(profile)),
            ),
        ],
        if (pending.isNotEmpty) const SettingsGroup('Waiting to finish on server'),
        for (final p in pending)
          SettingsRow(
            p.displayName,
            line: [
              p.serverUrl,
              if (p.state == PendingDeleteState.signInNeeded)
                'Connect the account to this server again, or delete it from another device'
              else
                ?p.reason,
            ].join('\n'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: () async {
                    await ref.read(appProvider.notifier).finishPendingDeletes();
                    _reload();
                  },
                  child: const Text('Try again'),
                ),
                TextButton(
                  onPressed: () async {
                    final yes = await confirm(
                      context,
                      title: 'Stop waiting?',
                      line: "The profile's data stays on that server.",
                      yes: 'Stop waiting',
                    );
                    if (!yes) return;
                    say(ref, await ref.read(appProvider.notifier).cancelPendingDelete(p));
                    _reload();
                  },
                  child: const Text('Stop waiting'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
