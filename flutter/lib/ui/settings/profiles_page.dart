import 'dart:async';
import 'dart:io';

import 'package:encore_core/encore_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_controller.dart';
import '../../desktop/window_control.dart';
import '../avatar.dart';
import '../dialogs.dart';
import '../material.dart';
import '../menus.dart';
import '../toast.dart';
import 'common.dart';

/// Board 14: the profiles on this computer, switching between them, PINs and Guest.
/// It is also the picker shown when no profile is open (`picker`).
class ProfilesPage extends ConsumerStatefulWidget {
  const ProfilesPage({this.picker = false, super.key});

  final bool picker;

  @override
  ConsumerState<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends ConsumerState<ProfilesPage> {
  bool _busy = false;

  AppController get _app => ref.read(appProvider.notifier);

  void _reload() {
    if (mounted) setState(() {});
  }

  Future<void> _switch(ProfileSummary p) async {
    final router = GoRouter.of(context);
    final open = ref.read(appProvider).profileId;
    if (p.profileId == open) return;
    var keep = false;
    if (open != null && ref.read(playerProvider).state.value.playing) {
      final choice = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Switch to ${p.displayName}'),
          content: const Text('Music is playing. Keep it playing for them, or switch to their own queue?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Keep playing')),
            FilledButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Their queue')),
          ],
        ),
      );
      if (choice == null) return;
      keep = choice;
    }
    String? pin;
    var verified = false;
    if (p.locked) {
      if (!mounted) return;
      final window = ref.read(windowControlProvider);
      if (window.features.value.hello && ref.read(preferencesProvider).windowsHello(p.profileId)) {
        verified = await window.hello('Open ${p.displayName} in Encore');
        if (!mounted) return;
      }
      // Hello cancelled or not passed: the PIN, as always.
      if (!verified) {
        pin = await askText(context, title: '${p.displayName} is locked', label: 'PIN', yes: 'Unlock', secret: true);
        if (pin == null) return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = true);
    final problem = await _app.switchTo(p.profileId, pin: pin, verified: verified, keepPlaying: keep);
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) {
      say(ref, problem);
    } else {
      router.go('/home');
    }
  }

  Future<void> _rename(ProfileSummary p) async {
    final name = await askName(context, title: 'Rename profile', start: p.displayName, yes: 'Rename');
    if (name == null) return;
    await run(ref, () => ref.read(coreProvider).renameProfile(profileId: p.profileId, name: name));
    _reload();
  }

  Future<void> _setPin(ProfileSummary p) async {
    final pin = await askText(
      context,
      title: 'Set a PIN',
      label: '4 to 6 digits',
      line: 'The PIN locks the profile on this computer. It does not encrypt anything.',
      yes: 'Set PIN',
      secret: true,
    );
    if (pin == null) return;
    await run(ref, () => ref.read(coreProvider).setProfilePin(profileId: p.profileId, pin: pin), done: 'PIN set');
    _reload();
  }

  Future<void> _removePin(ProfileSummary p) async {
    final removed = await run(ref, () => ref.read(coreProvider).removeProfilePin(profileId: p.profileId), done: 'PIN removed');
    // A new PIN starts without Hello.
    if (removed) ref.read(preferencesProvider).setWindowsHello(p.profileId, false);
    _reload();
  }

  /// Lets Windows Hello stand in for the open profile's PIN on this computer.
  Future<void> _hello(ProfileSummary p) async {
    final prefs = ref.read(preferencesProvider);
    if (prefs.windowsHello(p.profileId)) {
      prefs.setWindowsHello(p.profileId, false);
      ref.read(toastProvider).show('Windows Hello no longer opens this profile');
      _reload();
      return;
    }
    final yes = await confirm(
      context,
      title: 'Use Windows Hello for ${p.displayName}?',
      line: 'Anyone who can pass Windows Hello on this Windows account, with a face, a finger or the Windows PIN, '
          'can then open this profile. Its own PIN keeps working.',
      yes: 'Use Windows Hello',
    );
    if (!yes || !mounted) return;
    final passed = await ref.read(windowControlProvider).hello('Use Windows Hello for ${p.displayName} in Encore');
    if (!mounted) return;
    if (passed) prefs.setWindowsHello(p.profileId, true);
    ref.read(toastProvider).show(passed ? 'Windows Hello opens this profile now' : "Windows Hello didn't confirm it was you");
    _reload();
  }

  /// A picture from a file on this computer: its middle square is kept (board 14).
  Future<void> _picture(ProfileSummary p) async {
    final window = ref.read(windowControlProvider);
    final typed = window.features.value.chooser
        ? await window.chooseFile(
            'Picture for ${p.displayName}',
            kind: 'Pictures',
            extensions: const ['png', 'jpg', 'jpeg', 'webp'],
          )
        : await askText(
            context,
            title: 'Picture for ${p.displayName}',
            label: "The picture file's full path",
            line: 'A PNG, JPEG or WebP. Its middle square is used, and it stays on this computer.',
            yes: 'Use it',
          );
    if (typed == null || !mounted) return;
    // "Copy as path" puts quotes round it.
    final path = typed.trim().replaceAll(RegExp(r'^"|"$'), '');
    final List<int> bytes;
    try {
      bytes = await File(path).readAsBytes();
    } on FileSystemException {
      ref.read(toastProvider).show("That file couldn't be read");
      return;
    }
    final square = await squarePicture(bytes);
    if (square == null) {
      ref.read(toastProvider).show("That file isn't a picture");
      return;
    }
    final folder = await Directory.systemTemp.createTemp('encore-picture');
    try {
      final file = File('${folder.path}${Platform.pathSeparator}picture.png');
      await file.writeAsBytes(square, flush: true);
      await _setPicture(p, file.path);
    } finally {
      await folder.delete(recursive: true);
    }
  }

  Future<void> _setPicture(ProfileSummary p, String? path) async {
    await run(ref, () => ref.read(coreProvider).setProfileAvatar(profileId: p.profileId, imagePath: path));
    ref.read(profilePictureProvider.notifier).bump();
    _reload();
  }

  Future<void> _move(List<ProfileSummary> all, int index, int by) async {
    final ids = [for (final p in all) p.profileId];
    final id = ids.removeAt(index);
    ids.insert((index + by).clamp(0, ids.length), id);
    await run(ref, () => ref.read(coreProvider).reorderProfiles(profileIds: ids));
    _reload();
  }

  Future<void> _signOut(ProfileSummary p) async {
    final yes = await confirm(
      context,
      title: 'Sign out ${p.displayName}?',
      line: 'Its servers are told and its sign-ins removed. The library and history stay on this computer.',
      yes: 'Sign out',
    );
    if (!yes || !mounted) return;
    final router = GoRouter.of(context);
    final wasOpen = ref.read(appProvider).profileId == p.profileId;
    say(ref, await _app.signOutProfile(p));
    if (wasOpen && ref.read(appProvider).profileId == null) {
      router.go('/profiles');
    } else {
      _reload();
    }
  }

  Future<void> _remove(ProfileSummary p) async {
    final yes = await confirm(
      context,
      title: 'Remove ${p.displayName} from this computer?',
      line: "This computer's copy is deleted: library, downloads and history. Nothing on your servers changes.",
      yes: 'Remove',
      destructive: true,
    );
    if (!yes || !mounted) return;
    final router = GoRouter.of(context);
    final wasOpen = ref.read(appProvider).profileId == p.profileId;
    say(ref, await _app.removeProfile(p));
    if (ref.read(coreProvider).profiles().isEmpty) {
      router.go('/welcome');
    } else if (wasOpen && ref.read(appProvider).profileId == null) {
      router.go('/profiles');
    } else {
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final core = ref.watch(coreProvider);
    final open = ref.watch(appProvider.select((s) => s.profileId));
    ref.watch(listeningProvider);
    final profiles = tryRead(core.profiles) ?? const <ProfileSummary>[];
    final guest = open != null && (tryRead(core.listeningState)?.guest ?? false);
    final scheme = Theme.of(context).colorScheme;
    final page = SettingsPage(
      title: widget.picker ? "Who's listening?" : 'Profiles',
      back: !widget.picker || open != null,
      children: [
        if (_busy) const LinearProgressIndicator(),
        for (final (i, p) in profiles.indexed)
          SettingsRow(
            p.displayName,
            key: ValueKey('profile-${p.profileId}'),
            line: [
              if (p.profileId == open) 'Open now',
              if (p.locked) 'Locked with a PIN',
              if (p.needsSignIn) 'Sign in again',
            ].join(' · '),
            leading: ProfileAvatar(profile: p),
            onTap: _busy || p.profileId == open ? null : () => unawaited(_switch(p)),
            trailing: MoreButton(
              tooltip: 'Manage ${p.displayName}',
              actions: (context) => [
                if (p.profileId != open) MenuAction('Switch to this profile', () => unawaited(_switch(p))),
                MenuAction('Rename', () => unawaited(_rename(p))),
                MenuAction('Change picture', () => unawaited(_picture(p))),
                // One chosen here is a file; the server's own can't be removed.
                if (p.avatarUrl?.startsWith('file:') ?? false)
                  MenuAction('Remove picture', () => unawaited(_setPicture(p, null))),
                // A PIN is set or removed only on the open profile.
                if (p.profileId == open && !p.locked) MenuAction('Set a PIN', () => unawaited(_setPin(p))),
                if (p.profileId == open && p.locked) MenuAction('Change PIN', () => unawaited(_setPin(p))),
                if (p.profileId == open && p.locked) MenuAction('Remove PIN', () => unawaited(_removePin(p))),
                if (p.profileId == open && p.locked && ref.read(windowControlProvider).features.value.hello)
                  MenuAction(
                    ref.read(preferencesProvider).windowsHello(p.profileId) ? 'Stop using Windows Hello' : 'Use Windows Hello',
                    () => unawaited(_hello(p)),
                  ),
                if (i > 0) MenuAction('Move up', () => unawaited(_move(profiles, i, -1))),
                if (i < profiles.length - 1) MenuAction('Move down', () => unawaited(_move(profiles, i, 1))),
                MenuAction('Sign out', () => unawaited(_signOut(p))),
                MenuAction('Remove from this computer', () => unawaited(_remove(p)), destructive: true),
              ],
            ),
          ),
        SettingsRow(
          'Add a profile',
          line: 'Sign in with another account',
          icon: Icons.person_add_rounded,
          onTap: () => unawaited(context.push('/connect')),
        ),
        if (open != null && !widget.picker) ...[
          const SettingsGroup('Guest'),
          SettingsSwitch(
            'Guest mode',
            line: 'Nothing is saved, recommended or synced',
            value: guest,
            onChanged: (on) async {
              say(ref, await _app.setGuest(on));
              _reload();
            },
          ),
          if (guest) const SettingsNote('Guest, nothing is saved'),
        ],
      ],
    );
    return widget.picker ? Scaffold(backgroundColor: scheme.surface, body: SafeArea(child: page)) : page;
  }
}
