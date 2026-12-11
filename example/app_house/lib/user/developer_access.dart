import 'dart:async';

import 'package:vmodal_sdk_flutter/vmodal_sdk_flutter.dart';

import 'auth_adapter.dart';
import 'vmodal_credential.dart';

/// Library selector used by the developer sign-in.
const developerLibraryScope = 'house_styles_demo';

/// Development-only sign-in for running the example with a VModal API key,
/// without a Firebase project or a credential issuer.
///
/// The key typed on the sign-in screen stands in for both: [signInWithKey]
/// signs in one local [AppUser], and [acquire] wraps the key in a version-1
/// envelope for [developerLibraryScope] after `auth.me()` confirms it. The key
/// is held in memory only and is cleared on sign-out. Production apps replace
/// this class with a real [FirebaseAuthAdapter] and a [VmodalCredentialSource]
/// backed by a trusted issuer, as described in the README.
class DeveloperAccess implements FirebaseAuthAdapter, VmodalCredentialSource {
  DeveloperAccess({
    SdkConfig? config,
    this.transportFactory,
    DateTime Function()? clock,
  }) : config = config ?? SdkConfig(timeout: const Duration(seconds: 30)),
       clock = clock ?? DateTime.now {
    // Like a real auth adapter, report the initial signed-out state once.
    scheduleMicrotask(() {
      if (!_announced) _emit(null);
    });
  }

  static const developer = AppUser('developer', label: 'Developer key');
  static const lifetime = Duration(hours: 1);

  final SdkConfig config;
  final VmodalTransport Function(SdkConfig)? transportFactory;
  final DateTime Function() clock;
  final StreamController<AppUser?> _changes = StreamController.broadcast(
    sync: true,
  );
  String? _key;
  bool _announced = false;

  /// Why the last key was not accepted. Never contains the key.
  String message = '';

  bool get hasKey => _key != null;

  @override
  Stream<AppUser?> get users => _changes.stream;

  /// Starts a developer session. An empty key is ignored.
  void signInWithKey(String key) {
    final clean = key.trim();
    if (clean.isEmpty) return;
    _key = clean;
    message = '';
    _emit(developer);
  }

  void _emit(AppUser? user) {
    _announced = true;
    if (!_changes.isClosed) _changes.add(user);
  }

  @override
  Future<void> signIn(String email, String password) async {
    throw StateError('Email sign-in needs a Firebase adapter.');
  }

  @override
  Future<void> signOut() async {
    _key = null;
    _emit(null);
  }

  @override
  Future<String?> idToken(AppUser user) async => null;

  @override
  Future<VmodalCredential> acquire(
    AppUser user,
    String? firebaseIdToken,
  ) async {
    final key = _key;
    if (key == null || user.uid != developer.uid) {
      throw const FirebaseIdentityExpired();
    }
    final MutableApiKeyProvider keys;
    try {
      keys = MutableApiKeyProvider(key);
    } on ValidationException {
      _reject('This is not a valid API key. Check for missing characters.');
      throw const FirebaseIdentityExpired();
    }
    final client = VmodalClient(
      config: SdkConfig(
        baseUrl: config.baseUrl,
        timeout: config.timeout,
        maxRetries: config.maxRetries,
        apiKeyProvider: keys,
      ),
      transport: transportFactory?.call(config),
    );
    final String principal;
    try {
      principal = (await client.auth.me()).userId?.trim() ?? '';
    } on SdkException catch (error) {
      if (error is AuthException ||
          error.statusCode == 401 ||
          error.statusCode == 403) {
        _reject('The API key was not accepted. Check the key and beta access.');
        throw const FirebaseIdentityExpired();
      }
      if (error is MalformedResponse) {
        message = 'The search service sent an unexpected reply.';
        throw const CredentialContractError();
      }
      // The beta gateway has answered an unknown key with 503
      // `issuer_unavailable`, so a server error may still mean a wrong key.
      message = error.statusCode == 0
          ? 'The search service could not be reached. Check the connection '
                'and retry.'
          : 'The search service could not check this key '
                '(HTTP ${error.statusCode}). Check the key, or retry later.';
      throw const CredentialTransient();
    } on TimeoutException {
      message = 'The search service did not answer in time. Retry.';
      throw const CredentialTransient();
    } finally {
      keys.close();
      await client.close();
    }
    if (principal.isEmpty) {
      message = 'The search service did not return an account for this key.';
      throw const CredentialContractError();
    }
    if (_key != key) throw const FirebaseIdentityExpired();
    message = '';
    final now = clock().toUtc();
    return VmodalCredential(
      contractVersion: 1,
      sessionId: 'developer-${now.microsecondsSinceEpoch}',
      issuedAt: now,
      apiToken: key,
      expiresAt: now.add(lifetime),
      firebaseUid: user.uid,
      vmodalUserId: principal,
      scopeId: developerLibraryScope,
      allowed: true,
      permissions: const {'library:read', 'library:write'},
      collectionWide: true,
    );
  }

  void _reject(String reason) {
    _key = null;
    message = reason;
  }

  @override
  Future<void> close() => _changes.close();
}
