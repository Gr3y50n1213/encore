import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_controller.dart';
import '../../core/handoff.dart';
import '../components.dart';
import '../dialogs.dart';
import '../material.dart';
import '../menus.dart';
import '../seen.dart';
import 'common.dart';

/// Board 18: the media servers of the profile.
class ServersPage extends ConsumerStatefulWidget {
  const ServersPage({super.key});

  @override
  ConsumerState<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends ConsumerState<ServersPage> {
  /// What "Check" found, by server.
  final Map<int, String> _health = {};

  Encore get _core => ref.read(coreProvider);

  void _reload() {
    if (mounted) setState(() {});
  }

  Future<void> _check(ServerRow s) async {
    setState(() => _health[s.sourceId] = 'Checking…');
    await run(ref, () async {
      final health = await _core.checkServer(sourceId: s.sourceId);
      _health[s.sourceId] = health.ok ? 'Reachable' : (health.reason ?? "Couldn't be reached");
    });
    _reload();
  }

  Future<void> _rename(ServerRow s) async {
    final name = await askName(context, title: 'Rename server', start: s.name, yes: 'Rename');
    if (name == null) return;
    await run(ref, () => _core.renameServer(sourceId: s.sourceId, name: name));
    ref.read(syncProvider.notifier).changed();
    _reload();
  }

  Future<void> _libraries(ServerRow s) async {
    await showDialog<void>(context: context, builder: (context) => _Libraries(server: s));
    _reload();
  }

  Future<void> _signOut(ServerRow s) async {
    say(ref, await ref.read(appProvider.notifier).signOut(s.sourceId));
    _reload();
  }

  Future<void> _remove(ServerRow s) async {
    final yes = await confirm(
      context,
      title: 'Remove ${s.name}?',
      line: "Its songs leave this computer's library. Nothing on the server changes, and your history stays.",
      yes: 'Remove',
      destructive: true,
    );
    if (!yes) return;
    await run(ref, () => _core.removeServer(sourceId: s.sourceId));
    ref.read(syncProvider.notifier).changed();
    _reload();
  }

  Future<void> _signInTv() async {
    final code = await askText(
      context,
      title: 'Sign in a TV',
      label: 'Code',
      line: 'Type the Quick Connect code the other device shows. Jellyfin only.',
      yes: 'Approve',
    );
    if (code == null) return;
    await run(ref, () => _core.quickConnectAuthorize(code: code), done: 'Approved');
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(syncProvider.select((s) => s.generation));
    final syncing = ref.watch(syncProvider.select((s) => s.running));
    final servers = tryRead(_core.servers) ?? const <ServerRow>[];
    final problems = {for (final p in tryRead(_core.serverProblems) ?? const <ServerProblem>[]) p.sourceId: p.reason};
    return SettingsPage(
      title: 'Servers',
      children: [
        const SyncRow(),
        for (final s in servers)
          SettingsRow(
            s.name,
            key: ValueKey('server-${s.sourceId}'),
            icon: Icons.dns_rounded,
            line: [
              if (s.signedIn) '${s.userName} · ${songsCount(s.songCount)}' else 'Signed out. Sign in again to play from it',
              if (s.lastSyncUtcMs case final at?) 'Synced ${ago(at)}',
              ?(_health[s.sourceId] ?? problems[s.sourceId]),
            ].join('\n'),
            trailing: MoreButton(
              tooltip: 'Manage ${s.name}',
              actions: (context) => [
                MenuAction('Check connection', () => unawaited(_check(s))),
                if (!s.signedIn) MenuAction('Sign in again', () => unawaited(context.push('/connect?add=1'))),
                MenuAction('Choose libraries', () => unawaited(_libraries(s))),
                MenuAction('Rename', () => unawaited(_rename(s))),
                if (s.signedIn) MenuAction('Sign out', () => unawaited(_signOut(s))),
                MenuAction('Remove server', () => unawaited(_remove(s)), destructive: true),
              ],
            ),
          ),
        SettingsRow('Add server', icon: Icons.add_rounded, onTap: () => unawaited(context.push('/connect?add=1'))),
        SettingsRow(
          'Sync library',
          icon: Icons.sync_rounded,
          onTap: syncing ? null : () => unawaited(ref.read(syncProvider.notifier).run()),
        ),
        SettingsRow('Sign in a TV', icon: Icons.tv_rounded, onTap: () => unawaited(_signInTv())),
        const SettingsGroup('Encore companion server'),
        const CompanionSection(),
      ],
    );
  }
}

/// Which of a server's music libraries are mirrored.
class _Libraries extends ConsumerStatefulWidget {
  const _Libraries({required this.server});

  final ServerRow server;

  @override
  ConsumerState<_Libraries> createState() => _LibrariesState();
}

class _LibrariesState extends ConsumerState<_Libraries> {
  List<MediaLibrary>? _all;
  final Set<String> _chosen = {};
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final all = await ref.read(coreProvider).mediaLibraries(sourceId: widget.server.sourceId);
      if (!mounted) return;
      setState(() {
        _all = all;
        _chosen.addAll([for (final l in all) if (l.included) l.id]);
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    final ok = await run(
      ref,
      () => ref.read(coreProvider).setIncludedLibraries(sourceId: widget.server.sourceId, ids: _chosen.toList()),
    );
    if (!ok) return;
    unawaited(ref.read(syncProvider.notifier).run());
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return AlertDialog(
      title: const Text('Choose what to include'),
      content: SizedBox(
        width: 400,
        child: _problem != null
            ? Text(_problem!)
            : all == null
                ? const LinearProgressIndicator()
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final l in all)
                          CheckboxListTile(
                            title: Text(l.name),
                            subtitle: l.songCount == null ? null : Text(songsCount(l.songCount!)),
                            value: _chosen.contains(l.id),
                            onChanged: (on) => setState(() => on == true ? _chosen.add(l.id) : _chosen.remove(l.id)),
                          ),
                      ],
                    ),
                  ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: all == null || _chosen.isEmpty ? null : _save, child: const Text('Save')),
      ],
    );
  }
}

/// Boards 18 and 19: finding, connecting and managing the companion server and the
/// devices signed in to it.
class CompanionSection extends ConsumerStatefulWidget {
  const CompanionSection({super.key});

  @override
  ConsumerState<CompanionSection> createState() => _CompanionSectionState();
}

class _CompanionSectionState extends ConsumerState<CompanionSection> with Seen {
  static const _search = 3000;

  /// How often the Devices list is read again while the page shows.
  static const _again = Duration(seconds: 20);

  Timer? _refresh;
  bool _reading = false;

  @override
  void seenChanged() {
    if (!seen) {
      _refresh?.cancel();
      _refresh = null;
    } else if (_refresh == null) {
      _refresh = Timer.periodic(_again, (_) => unawaited(_reread()));
      // Back on the page: what it shows may be old.
      if (_devices != null) scheduleMicrotask(() => unawaited(_reread()));
    }
  }

  /// The Devices list again, quietly: no progress line, and a failure keeps the
  /// list that shows.
  Future<void> _reread() async {
    if (!mounted || _busy || _reading) return;
    final status = tryRead(_core.syncStatus);
    if (status == null || status.state == SyncState.notConnected) return;
    _reading = true;
    try {
      final devices = await _core.companionDevices();
      if (mounted) setState(() => _devices = devices);
    } on ApiError {
      // Unreachable for now; the row above says so.
    } finally {
      _reading = false;
    }
  }

  final _address = TextEditingController();
  List<FoundCompanion>? _found;
  List<CompanionDevice>? _devices;
  bool _busy = false;
  bool _asked = false;
  String? _problem;

  Encore get _core => ref.read(coreProvider);

  @override
  void dispose() {
    _refresh?.cancel();
    _address.dispose();
    super.dispose();
  }

  Future<void> _work(Future<void> Function() call) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await call();
    } on ApiError catch (e) {
      _problem = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _find() => _work(() async => _found = await _core.discoverCompanions(timeoutMs: _search));

  Future<void> _connect(String url) {
    if (url.trim().isEmpty) return Future.value();
    return _work(() async {
      await _core.connectCompanion(url: url.trim());
      _asked = false;
      ref.read(companionProvider.notifier).bump();
      ref.read(handoffProvider.notifier).refresh();
    });
  }

  Future<void> _loadDevices() => _work(() async => _devices = await _core.companionDevices());

  Future<void> _disconnect() async {
    final yes = await confirm(
      context,
      title: 'Disconnect the companion server?',
      line: 'Syncing stops and this computer is signed out there. Everything stays here.',
      yes: 'Disconnect',
    );
    if (!yes || !mounted) return;
    await _work(() async {
      final problem = await ref.read(appProvider.notifier).disconnectCompanion();
      _problem = problem;
      _devices = null;
    });
  }

  Future<void> _renameDevice(CompanionDevice d) async {
    final name = await askName(context, title: 'Rename device', start: d.name, yes: 'Rename');
    if (name == null) return;
    await _work(() => _core.renameDevice(deviceId: d.deviceId, name: name));
    await _loadDevices();
  }

  Future<void> _revoke(CompanionDevice d) async {
    final yes = await confirm(
      context,
      title: 'Sign out ${d.name}?',
      line: "It stops syncing at once and can't sign itself back in until you forget it.",
      yes: 'Sign out',
      destructive: true,
    );
    if (!yes) return;
    await _work(() => _core.revokeDevice(deviceId: d.deviceId));
    await _loadDevices();
  }

  Future<void> _forget(CompanionDevice d) async {
    await _work(() => _core.forgetDevice(deviceId: d.deviceId));
    await _loadDevices();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(companionProvider);
    // A change to the sync or to the devices (`DevicesChanged`): the list again.
    ref.listen(companionProvider, (_, _) => unawaited(_reread()));
    ref.listen(handoffProvider.select((h) => h.devices), (_, _) => unawaited(_reread()));
    final status = tryRead(_core.syncStatus);
    if (status == null) return const SettingsNote('Open a profile to connect a companion server.');
    final connected = status.state != SyncState.notConnected;
    if (connected && !_asked) {
      _asked = true;
      scheduleMicrotask(() {
        if (mounted) unawaited(_loadDevices());
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_problem != null) SettingsNote(_problem!, error: true),
        if (!connected) ...[
          const SettingsNote(
            'Optional. It syncs your likes, history and mixes between your devices and lets one take over from another.',
          ),
          SettingsRow('Find on my network', icon: Icons.wifi_find_rounded, onTap: _busy ? null : () => unawaited(_find())),
          if (_found case final found?) ...[
            if (found.isEmpty) const SettingsNote('No companion server answered. You can still type its address.'),
            for (final c in found)
              SettingsRow(
                c.name,
                line: '${c.url} · version ${c.version}',
                icon: Icons.cloud_rounded,
                trailing: TextButton(onPressed: _busy ? null : () => unawaited(_connect(c.url)), child: const Text('Connect')),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('companion-address'),
                    controller: _address,
                    decoration: const InputDecoration(labelText: 'Companion server address', hintText: 'encore:8097'),
                    onSubmitted: (v) => unawaited(_connect(v)),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _busy ? null : () => unawaited(_connect(_address.text)),
                  child: const Text('Connect'),
                ),
              ],
            ),
          ),
        ] else ...[
          SettingsRow(
            syncWords(status),
            line: [
              ?status.serverUrl,
              if (status.pending > 0) '${status.pending} waiting to sync',
              if (status.lastSyncedUtcMs case final at?) 'Last synced ${ago(at)}',
              ?status.reason,
            ].join('\n'),
            icon: Icons.cloud_rounded,
          ),
          if (status.state == SyncState.signedOut)
            SettingsRow('Connect again', icon: Icons.login_rounded, onTap: () => unawaited(_connect(status.serverUrl ?? ''))),
          SettingsRow(
            'Sync now',
            icon: Icons.sync_rounded,
            onTap: _busy
                ? null
                : () => unawaited(_work(() async {
                      await _core.syncNow();
                      ref.read(companionProvider.notifier).bump();
                    })),
          ),
          const SettingsGroup('Devices'),
          for (final d in _devices ?? const <CompanionDevice>[])
            SettingsRow(
              d.name,
              key: ValueKey('device-${d.deviceId}'),
              line: [
                if (d.thisDevice) 'This computer',
                platformWords(d.platform),
                if (d.signedOut) 'Signed out' else 'Seen ${ago(d.lastSeenUtcMs)}',
              ].join(' · '),
              icon: platformIcon(d.platform),
              trailing: MoreButton(
                tooltip: 'Manage ${d.name}',
                actions: (context) => [
                  MenuAction('Rename', () => unawaited(_renameDevice(d))),
                  if (d.signedOut) MenuAction('Forget, so it can sign in again', () => unawaited(_forget(d))),
                  if (!d.signedOut && !d.thisDevice)
                    MenuAction('Sign out', () => unawaited(_revoke(d)), destructive: true),
                ],
              ),
            ),
          SettingsRow('Disconnect', icon: Icons.cloud_off_rounded, destructive: true, onTap: () => unawaited(_disconnect())),
        ],
      ],
    );
  }
}

String syncWords(SyncStatus s) => switch (s.state) {
      SyncState.notConnected => 'Not connected',
      SyncState.idle => 'Connected',
      SyncState.syncing => 'Syncing',
      SyncState.offline => 'Offline',
      SyncState.signedOut => 'Signed out',
    };

String platformWords(String platform) => switch (platform) {
      'windows' => 'Windows',
      'linux' => 'Linux',
      'android' => 'Android',
      'ios' => 'iPhone or iPad',
      'macos' => 'Mac',
      _ => platform,
    };

IconData platformIcon(String platform) => switch (platform) {
      'android' || 'ios' => Icons.phone_android_rounded,
      'windows' || 'linux' || 'macos' => Icons.computer_rounded,
      'wear' || 'watchos' => Icons.watch_rounded,
      _ => Icons.devices_rounded,
    };
