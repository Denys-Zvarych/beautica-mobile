// M681 — a fake `google_sign_in` platform, shared by the adapter test and the
// fresh-token E2E flow. It models the Credential Manager token cache: the ID
// token depends only on the LAST `init` nonce, and `signOut` / `disconnect`
// never change it.
import 'dart:async';

import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class FakeGoogleSignInPlatform extends GoogleSignInPlatform
    with MockPlatformInterfaceMixin {
  /// Every `init`, recorded when it STARTS (before any hold).
  final List<InitParameters> inits = <InitParameters>[];
  int signOutCalls = 0;
  int disconnectCalls = 0;
  int authenticateCalls = 0;

  /// When set, `authenticate` throws it (a sheet that fails).
  Object? authenticateError;

  final List<Completer<void>> _holds = <Completer<void>>[];
  Object? _nextInitError;

  /// Gates the next `init` until the returned completer completes (or fails it
  /// with `completeError`).
  Completer<void> holdNextInit() {
    final Completer<void> c = Completer<void>();
    _holds.add(c);
    return c;
  }

  void failNextInit(Object error) => _nextInitError = error;

  @override
  Future<void> init(InitParameters params) {
    inits.add(params);
    final Object? error = _nextInitError;
    _nextInitError = null;
    final Completer<void>? hold = _holds.isEmpty ? null : _holds.removeAt(0);
    if (error != null) return Future<void>.error(error);
    return hold?.future ?? Future<void>.value();
  }

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    authenticateCalls++;
    final Object? error = authenticateError;
    if (error != null) throw error;
    final String? nonce = inits.isEmpty ? null : inits.last.nonce;
    return AuthenticationResults(
      user: const GoogleSignInUserData(email: 'fake@example.com', id: 'sub-1'),
      authenticationTokens: AuthenticationTokenData(
        idToken: nonce == null ? 'tok-cached' : 'tok-$nonce',
      ),
    );
  }

  @override
  Future<void> signOut(SignOutParams params) async => signOutCalls++;

  @override
  Future<void> disconnect(DisconnectParams params) async => disconnectCalls++;

  @override
  Future<AuthenticationResults?>? attemptLightweightAuthentication(
    AttemptLightweightAuthenticationParameters params,
  ) => null;

  @override
  bool authorizationRequiresUserInteraction() => false;

  @override
  Future<ClientAuthorizationTokenData?> clientAuthorizationTokensForScopes(
    ClientAuthorizationTokensForScopesParameters params,
  ) async => null;

  @override
  Future<ServerAuthorizationTokenData?> serverAuthorizationTokensForScopes(
    ServerAuthorizationTokensForScopesParameters params,
  ) async => null;
}
