// Phase 676 (D1, D3) — the thin seam over the `google_sign_in` 7.x singleton.
//
// Everything the plugin does is behind [GoogleSignInAdapter] so
// [GoogleSocialSignInService] is unit-testable with a fake adapter and only
// THIS file imports the plugin. If the plugin's API shifts, only this wrapper
// adapts (D1).
//
// Never calls `attemptLightweightAuthentication` (no silent auto-sign-in on a
// shared device) — D1.

import 'package:flutter/foundation.dart' show visibleForTesting;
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
  /// `GoogleSignIn.initialize`. A repeat call overwrites the configuration in
  /// 7.2 (M681 D3 pin); a no-[nonce] call is memoised, a [nonce] call re-inits,
  /// chained after any in-flight init.
  ///
  /// [clientId] is the iOS OAuth client id (M678, S-Q2); `null` on Android.
  /// [nonce] is the per-sheet freshness value (M681 D1): never stored, never
  /// logged.
  Future<void> initialize({
    required String serverClientId,
    String? clientId,
    String? nonce,
  });

  /// Interactive account picker. Returns the account's ID token (`null` when
  /// the plugin supplied none). Throws [GoogleAdapterException].
  Future<String?> authenticate();

  Future<void> signOut();

  Future<void> disconnect();
}

/// Production adapter over [GoogleSignIn.instance].
final class PluginGoogleSignInAdapter implements GoogleSignInAdapter {
  const PluginGoogleSignInAdapter();

  /// The LATEST platform init (the chain head). Written synchronously, before
  /// any `await`, so a concurrent caller always sees it. A repeat platform
  /// `init` overwrites the configuration in 7.2 (M681 D3 pin): a no-nonce call
  /// is memoised (the iOS reinstall guard's container-free `signOut`, M678
  /// S-Q2, and the provider-owned service both reach it), a nonce call re-inits,
  /// chained after any in-flight init.
  static Future<void>? _initialized;

  /// Drops the process-wide chain head so tests do not leak it into each other.
  @visibleForTesting
  static void resetForTesting() => _initialized = null;

  @override
  Future<void> initialize({
    required String serverClientId,
    String? clientId,
    String? nonce,
  }) {
    Future<void> platformInit() => GoogleSignIn.instance.initialize(
      serverClientId: serverClientId,
      clientId: (clientId == null || clientId.isEmpty) ? null : clientId,
      nonce: nonce,
    );
    final Future<void> head;
    if (nonce == null) {
      head = _initialized ??= platformInit();
    } else {
      // Wait for any in-flight init (its error is its own caller's), then init,
      // so the nonce init is the LAST platform init before the sheet.
      final Future<void> previous = _initialized ?? Future<void>.value();
      head = _initialized = previous
          .catchError((Object _) {})
          .then((_) => platformInit());
    }
    return head.onError<Object>((Object e, StackTrace s) {
      // A late failure never clears a newer chain head.
      if (identical(_initialized, head)) _initialized = null;
      Error.throwWithStackTrace(e, s);
    });
  }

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
