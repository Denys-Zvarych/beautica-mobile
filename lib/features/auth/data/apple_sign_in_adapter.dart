// Phase 678 (D1, D2) — the thin seam over the `sign_in_with_apple` plugin.
//
// Everything the plugin does is behind [AppleSignInAdapter] so
// [AppleSocialSignInService] is unit-testable with a fake adapter and only THIS
// file imports the plugin. Native iOS flow only: no `WebAuthenticationOptions`,
// no Services ID (AUTH-D33). On Android the plugin is never reached — the Apple
// button is hidden there once Apple is enabled and disabled before that.

import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// The plugin's failure codes the service maps. A closed mirror of
/// `AuthorizationErrorCode` so the service never imports the plugin.
enum AppleAdapterErrorCode { canceled, notSupported, failed }

/// A failed adapter call. Carries only a code NAME: the plugin's message may
/// carry account detail and is never kept.
final class AppleAdapterException implements Exception {
  const AppleAdapterException(this.code, {this.name = ''});

  final AppleAdapterErrorCode code;

  /// The plugin's code name (for a breadcrumb), never its message.
  final String name;

  @override
  String toString() => 'AppleAdapterException(${code.name})';
}

/// What the service reads from Apple's credential. [identityToken] and
/// [authorizationCode] are credentials: never logged.
final class AppleAdapterCredential {
  const AppleAdapterCredential({
    this.identityToken,
    this.authorizationCode,
    this.userIdentifier,
    this.givenName,
    this.familyName,
  });

  final String? identityToken;
  final String? authorizationCode;

  /// Apple's stable user id: keys the device name cache (M688 M-E12). PII:
  /// never logged, never stored raw.
  final String? userIdentifier;

  /// Present only on the FIRST authorization of this Apple ID for the app.
  final String? givenName;
  final String? familyName;

  @override
  String toString() => 'AppleAdapterCredential(<redacted>)';
}

/// The operation the service needs from the Apple plugin.
abstract interface class AppleSignInAdapter {
  /// The native sheet with scopes email + fullName and [hashedNonce] (the
  /// lowercase-hex SHA-256 of the raw nonce). Throws [AppleAdapterException].
  Future<AppleAdapterCredential> getCredential({required String hashedNonce});
}

/// Production adapter over [SignInWithApple].
final class PluginAppleSignInAdapter implements AppleSignInAdapter {
  const PluginAppleSignInAdapter();

  @override
  Future<AppleAdapterCredential> getCredential({
    required String hashedNonce,
  }) async {
    try {
      final AuthorizationCredentialAppleID c =
          await SignInWithApple.getAppleIDCredential(
            scopes: const <AppleIDAuthorizationScopes>[
              AppleIDAuthorizationScopes.email,
              AppleIDAuthorizationScopes.fullName,
            ],
            nonce: hashedNonce,
          );
      return AppleAdapterCredential(
        identityToken: c.identityToken,
        authorizationCode: c.authorizationCode,
        userIdentifier: c.userIdentifier,
        givenName: c.givenName,
        familyName: c.familyName,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      throw AppleAdapterException(
        e.code == AuthorizationErrorCode.canceled
            ? AppleAdapterErrorCode.canceled
            : AppleAdapterErrorCode.failed,
        name: e.code.name,
      );
    } on SignInWithAppleNotSupportedException {
      throw const AppleAdapterException(
        AppleAdapterErrorCode.notSupported,
        name: 'notSupported',
      );
    }
  }
}
