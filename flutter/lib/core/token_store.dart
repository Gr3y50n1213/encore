import 'package:encore_core/encore_core.dart';

/// The system's secret store, behind a seam so tests can stand in for it. Every call
/// may throw a sentence (a `String`) saying why the system couldn't.
abstract class SecretBackend {
  Future<void> store(String key, String secret);
  Future<String?> fetch(String key);
  Future<void> erase(String key);
}

/// Windows Credential Manager or the Linux Secret Service (`core/encore-desktop`).
class SystemSecretBackend implements SecretBackend {
  SystemSecretBackend(this.service);

  /// Names the app's entries apart from other programs'.
  final String service;
  late final SystemSecrets _secrets = SystemSecrets.create(service: service);

  @override
  Future<void> store(String key, String secret) => _secrets.store(key: key, secret: secret);

  @override
  Future<String?> fetch(String key) => _secrets.fetch(key: key);

  @override
  Future<void> erase(String key) => _secrets.erase(key: key);
}

/// Where sign-in tokens live (CORE-API, "Tokens never live in the core"): the app
/// keeps `SignedIn.token` under `SignedIn.credentialKey` in the system's secret store
/// and hands it back to `open_profile` at the next start.
///
/// Tokens are never written to a file of the app's and never logged. When the system
/// has no secret store (a Linux session without a keyring), they are held in memory
/// for this run only, and [problem] says so.
class TokenStore {
  TokenStore(this._system);

  static const unsaved =
      "Your sign-in couldn't be saved on this computer, so you'll sign in again next time.";

  final SecretBackend _system;
  final Map<String, String> _held = {};

  /// A sentence for the person after the secret store failed, else null.
  String? problem;

  Future<void> save(String key, String token) async {
    if (token.isEmpty) return delete(key);
    _held[key] = token;
    try {
      await _system.store(key, token);
      problem = null;
    } on Object catch (e) {
      problem = '$unsaved ${_why(e)}';
    }
  }

  Future<String?> read(String key) async {
    final held = _held[key];
    if (held != null) return held;
    try {
      final kept = await _system.fetch(key);
      if (kept != null) _held[key] = kept;
      return kept;
    } on Object catch (e) {
      problem = "Your saved sign-in couldn't be read. ${_why(e)}";
      return null;
    }
  }

  Future<void> delete(String key) async {
    _held.remove(key);
    try {
      await _system.erase(key);
    } on Object catch (e) {
      problem = "A saved sign-in couldn't be removed. ${_why(e)}";
    }
  }

  /// The tokens for a profile's credentials, ready for `open_profile`.
  Future<List<SourceToken>> tokensFor(ProfileSummary profile) async => [
        for (final c in profile.credentials)
          if (await read(c.key) case final token?) SourceToken(sourceId: c.sourceId, token: token),
      ];

  /// The system's sentence; it never holds a secret.
  static String _why(Object e) => e is String ? '$e.' : '';

  /// Never the tokens themselves.
  @override
  String toString() => 'TokenStore(${_held.length} held)';
}
