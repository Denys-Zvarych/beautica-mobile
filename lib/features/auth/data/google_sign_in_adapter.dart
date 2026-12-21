// Phase 676 (D1, D3) — the thin seam over the `google_sign_in` 7.x singleton.
//
// Everything the plugin does is behind [GoogleSignInAdapter] so
// [GoogleSocialSignInService] is unit-testable with a fake adapter and only
// THIS file imports the plugin. If the plugin's API shifts, only this wrapper
// adapts (D1).
//
// Never calls `attemptLightweightAuthentication` (no silent auto-sign-in on a
// shared device) — D1.

import 'package:google_sign_in/google_sign_in.dart';

/// The plugin's failure codes the service maps (D10). A closed mirror of
/// `GoogleSignInExceptionCode` so the service never imports the plugin.
enum GoogleAdapterErrorCode {
  canceled,
  interrupted,
  clientConfigurationError,
  providerConfigurationError,
  uiUnavailable,
  userMismatch,
  unknownError,
}

/// A failed adapter call. [detail] is the plugin's description / details text:
/// used ONLY to recognise Credential Manager cancel codes, never shown or
/// logged.
final class GoogleAdapterException implements Exception {
  const GoogleAdapterException(this.code, {this.detail = ''});

  final GoogleAdapterErrorCode code;
  final String detail;

  @override
  String toString() => 'GoogleAdapterException(${code.name})';
}

/// The operations the service needs from the Google plugin.
abstract interface class GoogleSignInAdapter {
  /// `GoogleSignIn.initialize` — must run exactly once per process (a second
  /// call throws), which [GoogleSocialSignInService] guarantees.
  Future<void> initialize({required String serverClientId});

  /// Interactive account picker. Returns the account's ID token (`null` when
  /// the plugin supplied none). Throws [GoogleAdapterException].
  Future<String?> authenticate();

  Future<void> signOut();

  Future<void> disconnect();
}

/// Production adapter over [GoogleSignIn.instance].
final class PluginGoogleSignInAdapter implements GoogleSignInAdapter {
  const PluginGoogleSignInAdapter();

  @override
  Future<void> initialize({required String serverClientId}) =>
      GoogleSignIn.instance.initialize(serverClientId: serverClientId);

  @override
  Future<String?> authenticate() async {
    try {
      final GoogleSignInAccount account = await GoogleSignIn.instance
          .authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      throw GoogleAdapterException(
        _map(e.code),
        detail: '${e.description ?? ''} ${e.details ?? ''}',
      );
    }
  }

  @override
  Future<void> signOut() => GoogleSignIn.instance.signOut();

  @override
  Future<void> disconnect() => GoogleSignIn.instance.disconnect();

  static GoogleAdapterErrorCode _map(GoogleSignInExceptionCode code) =>
      switch (code) {
        GoogleSignInExceptionCode.canceled => GoogleAdapterErrorCode.canceled,
        GoogleSignInExceptionCode.interrupted =>
          GoogleAdapterErrorCode.interrupted,
        GoogleSignInExceptionCode.clientConfigurationError =>
          GoogleAdapterErrorCode.clientConfigurationError,
        GoogleSignInExceptionCode.providerConfigurationError =>
          GoogleAdapterErrorCode.providerConfigurationError,
        GoogleSignInExceptionCode.uiUnavailable =>
          GoogleAdapterErrorCode.uiUnavailable,
        GoogleSignInExceptionCode.userMismatch =>
          GoogleAdapterErrorCode.userMismatch,
        GoogleSignInExceptionCode.unknownError =>
          GoogleAdapterErrorCode.unknownError,
      };
}
