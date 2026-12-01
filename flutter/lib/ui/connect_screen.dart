import 'dart:async';

import 'package:encore_core/encore_core.dart';
import 'package:encore_core/encore_tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/app_controller.dart';
import '../theme/encore_theme.dart';
import 'components.dart';
import 'material.dart';
import 'press.dart';

enum ServerType { jellyfin, emby, navidrome, plex }

sealed class _Check {
  const _Check();
}

class _Idle extends _Check {
  const _Idle();
}

class _Checking extends _Check {
  const _Checking();
}

class _Found extends _Check {
  const _Found(this.server);
  final ServerCheck server;
}

class _Untrusted extends _Check {
  const _Untrusted(this.address, this.sha256);
  final String address;
  final String sha256;
}

class _Failed extends _Check {
  const _Failed(this.message);
  final String message;
}

/// Board 21, Connect your server, with the Android app's words: the server type as a
/// connected group, the address checked as you type, then a password or Quick Connect.
///
/// All four kinds of media server sign in here: Jellyfin (password or Quick
/// Connect), Emby and Subsonic servers such as Navidrome (password), and Plex
/// (a code approved on plex.tv). A certificate the computer doesn't trust is shown
/// with its fingerprint and trusted only when the person says so.
class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({this.add = false, super.key});

  /// The server joins the open profile (`add_server`), instead of signing in to a
  /// profile of its own.
  final bool add;

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  static const _checkAfter = Duration(milliseconds: 600);
  static const _buttonHeight = 52.0;

  final _address = TextEditingController();
  final _username = TextEditingController();
  // Item 1: the password is never saved, not even in state that outlives the screen.
  final _password = TextEditingController();
  bool _showPassword = false;
  _Check _check = const _Idle();
  ServerType _chosen = ServerType.jellyfin;
  bool _signingIn = false;
  String? _signInError;

  /// Goes up with each wrong password: the two fields shake.
  int _refused = 0;
  ({String code, DateTime expiresAt})? _quick;

  /// Signing in with Plex: the code to approve, then the account's servers.
  ({PlexLinkStart link, DateTime expiresAt})? _plex;
  List<PlexServerChoice>? _plexServers;
  Timer? _debounce;
  Timer? _clock;
  int _generation = 0;
  Encore? _core;

  @override
  void initState() {
    super.initState();
    _core = ref.read(appProvider).core;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _clock?.cancel();
    if (_quick != null) _core?.quickConnectCancel();
    if (_plex != null || _plexServers != null) _core?.plexLinkCancel();
    _address.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  ServerCheck? get _found => switch (_check) {
        _Found(:final server) => server,
        _ => null,
      };

  ServerType get _shown => switch (_found?.kind) {
        ServerKind.jellyfin => ServerType.jellyfin,
        ServerKind.emby => ServerType.emby,
        ServerKind.subsonic => ServerType.navidrome,
        ServerKind.plex => ServerType.plex,
        null => _chosen,
      };

  // Item 3: checks once typing stops for 600 ms.
  void _addressChanged(String value) {
    _debounce?.cancel();
    final typed = value.trim();
    if (typed.isEmpty) {
      setState(() => _check = const _Idle());
      return;
    }
    _debounce = Timer(_checkAfter, () => _runCheck(typed));
  }

  Future<void> _runCheck(String typed) async {
    final core = _core;
    if (core == null) return;
    final generation = ++_generation;
    setState(() => _check = const _Checking());
    _Check result;
    try {
      result = _Found(await core.checkAddress(address: typed));
    } on ApiError catch (e) {
      result = e.kind == ErrorKind.certificateUntrusted && e.sha256 != null
          ? _Untrusted(typed, e.sha256!)
          : _Failed(e.message);
    }
    if (!mounted || generation != _generation) return;
    setState(() => _check = result);
    if (result is _Untrusted) await _askTrust(result);
  }

  /// The fingerprint, and the question, once.
  Future<bool> _confirmTrust(String sha256) async {
    final trust = await showDialog<bool>(
      context: context,
      builder: (context) {
        final type = EncoreType.of(context);
        return AlertDialog(
          title: const Text('Trust this certificate?'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'The server uses a certificate this computer does not trust, such as a self-signed one. '
                  'Only trust it if this fingerprint matches the one your server shows.',
                ),
                const SizedBox(height: 12),
                SelectableText(sha256, style: type.caption.copyWith(fontFamily: 'monospace')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text("Don't trust")),
            TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Trust')),
          ],
        );
      },
    );
    return trust == true;
  }

  Future<void> _askTrust(_Untrusted u) async {
    final trust = await _confirmTrust(u.sha256);
    if (!mounted) return;
    if (!trust) {
      setState(() => _check = const _Failed("This server's certificate is not trusted."));
      return;
    }
    _core?.trustCertificate(address: u.address, sha256: u.sha256);
    await _runCheck(u.address);
  }

  Future<void> _signIn() async {
    final server = _found;
    final core = _core;
    if (server == null || core == null || _signingIn || _username.text.trim().isEmpty) return;
    setState(() {
      _signingIn = true;
      _signInError = null;
    });
    try {
      final username = _username.text.trim();
      final signed = widget.add
          ? await core.addServer(baseUrl: server.baseUrl, username: username, password: _password.text)
          : await core.signIn(baseUrl: server.baseUrl, username: username, password: _password.text);
      _password.clear();
      await _done(signed);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.kind == ErrorKind.wrongCredentials) {
          _password.clear();
          _refused++;
        }
        _signInError = e.message;
      });
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _startQuickConnect() async {
    final server = _found;
    final core = _core;
    if (server == null || core == null) return;
    setState(() => _signInError = null);
    try {
      final start = await core.quickConnectStart(baseUrl: server.baseUrl);
      if (!mounted) return;
      setState(() => _quick = (code: start.code, expiresAt: DateTime.now().add(Duration(seconds: start.expiresInSeconds))));
      _tick();
      final signed = widget.add ? await core.addServerQuickConnectWait() : await core.quickConnectWait();
      _stopQuick();
      await _done(signed);
    } on ApiError catch (e) {
      _stopQuick();
      if (!mounted) return;
      if (e.kind != ErrorKind.quickConnectCancelled) setState(() => _signInError = e.message);
    }
  }

  void _stopQuick() {
    _clock?.cancel();
    _clock = null;
    if (mounted) setState(() => _quick = null);
  }

  void _cancelQuick() {
    _core?.quickConnectCancel();
    _stopQuick();
  }

  /// Counts the code's time down once a second.
  void _tick() {
    _clock?.cancel();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _startPlex() async {
    final core = _core;
    if (core == null || _signingIn) return;
    setState(() {
      _signInError = null;
      _plexServers = null;
    });
    try {
      final link = await core.plexLinkStart();
      if (!mounted) return;
      setState(() => _plex = (link: link, expiresAt: DateTime.now().add(Duration(seconds: link.expiresInSeconds))));
      _tick();
      final servers = await core.plexLinkWait();
      if (!mounted) return;
      _clock?.cancel();
      setState(() {
        _plex = null;
        _plexServers = servers;
      });
      // The server at the typed address, when it is one of the account's.
      final found = _found;
      final match = servers.where((s) => found?.kind == ServerKind.plex && s.serverId == found?.serverId);
      if (match.isNotEmpty) await _choosePlex(match.first.serverId);
    } on ApiError catch (e) {
      _clock?.cancel();
      if (!mounted) return;
      setState(() {
        _plex = null;
        if (e.kind != ErrorKind.quickConnectCancelled) _signInError = e.message;
      });
    }
  }

  Future<void> _choosePlex(String serverId) async {
    final core = _core;
    if (core == null || _signingIn) return;
    setState(() {
      _signingIn = true;
      _signInError = null;
    });
    try {
      final signed = widget.add
          ? await core.addServerPlex(serverId: serverId)
          : await core.plexSignIn(serverId: serverId);
      await _done(signed);
    } on ApiError catch (e) {
      if (!mounted) return;
      // A certificate to trust belongs to the address that was typed.
      final typed = _address.text.trim();
      final sha256 = e.sha256;
      if (e.kind == ErrorKind.certificateUntrusted && sha256 != null && typed.isNotEmpty) {
        if (await _confirmTrust(sha256) && mounted) {
          core.trustCertificate(address: typed, sha256: sha256);
          setState(() => _signingIn = false);
          await _choosePlex(serverId);
          return;
        }
      }
      if (mounted) setState(() => _signInError = e.message);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  void _cancelPlex() {
    _core?.plexLinkCancel();
    _clock?.cancel();
    setState(() {
      _plex = null;
      _plexServers = null;
    });
  }

  Future<void> _done(SignedIn signed) async {
    if (!mounted) return;
    // Nothing is left to cancel.
    _plex = null;
    _plexServers = null;
    _quick = null;
    final router = GoRouter.of(context);
    await ref.read(appProvider.notifier).signedIn(signed);
    router.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fern = EncoreTokens.color.accents.fern;
    final found = _found;
    final shown = _shown;
    final plex = shown == ServerType.plex;
    final quickConnect = (found == null && shown == ServerType.jellyfin) || found?.kind == ServerKind.jellyfin;
    final g = EncoreSpace.grid;

    InputDecoration field(String label, IconData icon, {String? hint, Widget? suffix}) => InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: Icon(icon),
          suffixIcon: suffix,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        );

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: g * 3, vertical: g * 2),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton.filledTonal(
                        tooltip: 'Back',
                        onPressed: () => context.canPop() ? context.pop() : context.go(widget.add ? '/home' : '/welcome'),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    ],
                  ),
                  SizedBox(height: g * 3),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: ShapeDecoration(color: scheme.primaryContainer, shape: const StarBorder(points: 9, innerRadiusRatio: 0.84, pointRounding: 0.5, valleyRounding: 0.5)),
                      child: Icon(Icons.dns_rounded, color: scheme.onPrimaryContainer, size: 32),
                    ),
                  ),
                  SizedBox(height: g * 2),
                  Text(
                    widget.add ? 'Add a server' : 'Connect your server',
                    style: type.onboardingTitle.copyWith(color: scheme.onSurface),
                  ),
                  SizedBox(height: g),
                  Text(
                    'Your music stays on your server. This app only plays it.',
                    style: type.body.copyWith(fontSize: 15, height: 21 / 15, color: scheme.onSurfaceVariant),
                  ),
                  SizedBox(height: g * 3),
                  // Item 2: the server type as a connected group; the address decides
                  // which, and the group follows what was found.
                  ChoiceGroup<ServerType>(
                    options: const [
                      (ServerType.jellyfin, 'Jellyfin'),
                      (ServerType.emby, 'Emby'),
                      (ServerType.navidrome, 'Navidrome'),
                      (ServerType.plex, 'Plex'),
                    ],
                    selected: shown,
                    onSelect: (t) => setState(() {
                      _chosen = t;
                      _signInError = null;
                    }),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: g, left: 4),
                    child: Text(
                      'Navidrome includes gonic, Airsonic and other Subsonic servers.',
                      style: type.caption.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  SizedBox(height: g * 3),
                  TextField(
                    key: const Key('address'),
                    controller: _address,
                    onChanged: _addressChanged,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    decoration: field('Server address', Icons.dns_rounded, hint: 'https://music.example.home'),
                  ),
                  Padding(
                    padding: EdgeInsets.only(top: g, left: 4),
                    child: Semantics(
                      liveRegion: true,
                      child: switch (_check) {
                        _Idle() => const SizedBox.shrink(),
                        _Checking() => Text('Checking…', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                        _Found(:final server) => Text(
                            _foundLine(server),
                            style: type.caption.copyWith(
                              color: server.plainHttpOnLocalNetwork
                                  ? scheme.onSurfaceVariant
                                  : tokenColor(dark ? fern.dark.primary : fern.light.primary),
                            ),
                          ),
                        _Untrusted() => Text("This server's certificate is not trusted yet.", style: type.caption.copyWith(color: scheme.error)),
                        _Failed(:final message) => Text(message, style: type.caption.copyWith(color: scheme.error)),
                      },
                    ),
                  ),
                  SizedBox(height: g * 2),
                  if (plex)
                    _plexStep(type, scheme)
                  else ...[
                    // Item 4: credentials. Nothing but the token is kept.
                    Shake(
                      refusals: _refused,
                      child: Column(
                        key: const Key('credentials'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _username,
                            autocorrect: false,
                            autofillHints: const [AutofillHints.username],
                            textInputAction: TextInputAction.next,
                            onChanged: (_) => setState(() {}),
                            decoration: field('Username', Icons.person_rounded),
                          ),
                          SizedBox(height: g * 2),
                          TextField(
                            controller: _password,
                            obscureText: !_showPassword,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => unawaited(_signIn()),
                            decoration: field(
                              'Password',
                              Icons.lock_rounded,
                              suffix: IconButton(
                                tooltip: _showPassword ? 'Hide password' : 'Show password',
                                onPressed: () => setState(() => _showPassword = !_showPassword),
                                icon: Icon(_showPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_signInError != null)
                      Padding(
                        padding: EdgeInsets.only(top: g),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(_signInError!, style: type.caption.copyWith(color: scheme.error)),
                        ),
                      ),
                    SizedBox(height: g * 2),
                    // Item 5: a spinner inside the button, disabled while it works.
                    FilledButton(
                      style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary, height: _buttonHeight),
                      onPressed: found != null && _username.text.trim().isNotEmpty && !_signingIn && _quick == null ? _signIn : null,
                      child: _signingIn
                          ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.onPrimary))
                          : Text('Sign in', style: type.sectionHeader.copyWith(fontSize: 16)),
                    ),
                    // Quick Connect is Jellyfin's only: Emby and Subsonic servers have none.
                    if (quickConnect) ...[
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: g * 2),
                        child: Row(
                          children: [
                            const Expanded(child: Divider()),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: g),
                              child: Text('or', style: type.caption.copyWith(color: scheme.onSurfaceVariant)),
                            ),
                            const Expanded(child: Divider()),
                          ],
                        ),
                      ),
                      if (_quick case final quick?)
                        _QuickConnectCode(code: quick.code, expiresAt: quick.expiresAt, onCancel: _cancelQuick)
                      else
                        FilledButton.icon(
                          key: const Key('quick-connect'),
                          style: encoreButtonStyle(
                            background: scheme.secondaryContainer,
                            foreground: scheme.onSecondaryContainer,
                            height: _buttonHeight,
                          ),
                          onPressed: found != null && !_signingIn ? _startQuickConnect : null,
                          icon: const Icon(Icons.devices_rounded, size: 20),
                          label: Text('Use Quick Connect', style: type.sectionHeader.copyWith(fontSize: 16)),
                        ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _plexStep(EncoreType type, ColorScheme scheme) {
    final g = EncoreSpace.grid;
    final servers = _plexServers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_signInError != null)
          Padding(
            padding: EdgeInsets.only(bottom: g),
            child: Semantics(
              liveRegion: true,
              child: Text(_signInError!, style: type.caption.copyWith(color: scheme.error)),
            ),
          ),
        if (_plex case final plex?)
          _PlexCode(
            link: plex.link,
            expiresAt: plex.expiresAt,
            onOpen: () => unawaited(ref.read(urlOpenerProvider)(plex.link.authUrl)),
            onCancel: _cancelPlex,
          )
        else if (servers != null) ...[
          Text('Choose a server', style: type.sectionHeader.copyWith(color: scheme.onSurface)),
          SizedBox(height: g),
          for (final s in servers)
            ListTile(
              enabled: !_signingIn,
              leading: const Icon(Icons.dns_rounded),
              title: Text(s.name, style: type.listRowTitle),
              subtitle: Text(
                s.owned ? 'Yours · ${s.version}' : "A friend's · ${s.version}",
                style: type.caption.copyWith(color: scheme.onSurfaceVariant),
              ),
              onTap: () => unawaited(_choosePlex(s.serverId)),
            ),
          if (_signingIn) const Center(child: CircularProgressIndicator()),
          TextButton(onPressed: _signingIn ? null : _cancelPlex, child: const Text('Cancel')),
        ] else ...[
          Text(
            'Plex signs you in on plex.tv with a short code. Only that step reaches plex.tv.',
            style: type.body.copyWith(color: scheme.onSurfaceVariant),
          ),
          SizedBox(height: g * 2),
          FilledButton(
            key: const Key('plex-sign-in'),
            style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary, height: _buttonHeight),
            onPressed: _signingIn ? null : () => unawaited(_startPlex()),
            child: Text('Sign in with Plex', style: type.sectionHeader.copyWith(fontSize: 16)),
          ),
        ],
      ],
    );
  }

  static String _foundLine(ServerCheck s) {
    // Item 3: the server type and version that answered.
    final what = switch (s.kind) {
      ServerKind.subsonic => s.name,
      ServerKind.emby => 'Emby',
      ServerKind.plex => 'Plex Media Server',
      ServerKind.jellyfin => 'Jellyfin',
    };
    return s.plainHttpOnLocalNetwork
        ? 'Found $what ${s.version} on your home network. The connection is not encrypted.'
        : 'Found $what ${s.version}. Connection is secure.';
  }
}

/// Item 6: the 6-character code, approved on another device.
class _QuickConnectCode extends StatelessWidget {
  const _QuickConnectCode({required this.code, required this.expiresAt, required this.onCancel});

  final String code;
  final DateTime expiresAt;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final left = expiresAt.difference(DateTime.now()).inSeconds.clamp(0, 1 << 31);
    final on = scheme.onSecondaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(EncoreSpace.card)),
      child: Padding(
        padding: EdgeInsets.all(EncoreSpace.grid * 3),
        child: Column(
          children: [
            SizedBox(width: 32, height: 32, child: CircularProgressIndicator(strokeWidth: 3, color: on)),
            SizedBox(height: EncoreSpace.grid),
            // Spaced so it reads off easily onto the other device.
            SelectableText(code, style: type.displayTitle.copyWith(letterSpacing: 6, color: on)),
            SizedBox(height: EncoreSpace.grid),
            Text('Waiting for approval · ${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}', style: type.body.copyWith(color: on)),
            Padding(
              padding: EdgeInsets.only(top: EncoreSpace.grid),
              child: Text(
                'Approve this code from Quick Connect on a device already signed in to Jellyfin.',
                textAlign: TextAlign.center,
                style: type.caption.copyWith(color: on),
              ),
            ),
            TextButton(onPressed: onCancel, child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }
}

/// The code to enter on plex.tv/link, or the same page opened with it filled in.
class _PlexCode extends StatelessWidget {
  const _PlexCode({required this.link, required this.expiresAt, required this.onOpen, required this.onCancel});

  final PlexLinkStart link;
  final DateTime expiresAt;
  final VoidCallback onOpen;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final type = EncoreType.of(context);
    final scheme = Theme.of(context).colorScheme;
    final left = expiresAt.difference(DateTime.now()).inSeconds.clamp(0, 1 << 31);
    final on = scheme.onSecondaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(EncoreSpace.card)),
      child: Padding(
        padding: EdgeInsets.all(EncoreSpace.grid * 3),
        child: Column(
          children: [
            Text('Enter this code at ${link.linkUrl}', textAlign: TextAlign.center, style: type.body.copyWith(color: on)),
            SizedBox(height: EncoreSpace.grid),
            SelectableText(link.code, style: type.displayTitle.copyWith(letterSpacing: 6, color: on)),
            SizedBox(height: EncoreSpace.grid),
            Text(
              'Waiting for approval · ${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
              style: type.body.copyWith(color: on),
            ),
            SizedBox(height: EncoreSpace.grid * 2),
            FilledButton.icon(
              style: encoreButtonStyle(background: scheme.primary, foreground: scheme.onPrimary),
              onPressed: onOpen,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Open in browser'),
            ),
            TextButton(onPressed: onCancel, child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }
}
