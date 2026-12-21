// Phase 676 (D1, D3, D10) — the ONE seam between the app and a provider's
// native sign-in sheet.
//
// [SocialSignInService] returns a [SocialAuthAttempt]: a [SocialCredential]
// (provider + ID token) or a typed non-credential — [SocialSignInCancelled],
// [SocialSignInUnavailable] (no Play Services / Credential Manager provider),
// [SocialSignInFailed]. It never throws and never exposes the plugin's
// exception text (D10).
//
// Tests replace the service ONLY by overriding [socialSignInServiceProvider]
// (D3) — production code has no test-mode check.
//
// D1: [GoogleSocialSignInService] memoises ONE `initialize` Future and every
// entry point (`authenticate`, `signOut`, `disconnect`) awaits it, so a
// `signOut` after an app restart works and a second `initialize` (which
// throws) never runs.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/config/google_sign_in_config.dart';
import '../domain/social_provider.dart';
import 'google_sign_in_adapter.dart';

part 'social_sign_in_service.g.dart';

/// The outcome of [SocialSignInService.authenticate].
sealed class SocialAuthAttempt {
  const SocialAuthAttempt();
}

/// A fresh provider ID token. [token] is a credential: never logged.
final class SocialCredential extends SocialAuthAttempt {
  const SocialCredential({required this.provider, required this.token});

  final SocialProvider provider;
  final String token;

  @override
  String toString() => 'SocialCredential(${provider.name})';
}

/// The user dismissed the sheet — silent (D10).
final class SocialSignInCancelled extends SocialAuthAttempt {
  const SocialSignInCancelled();
}

/// No Play Services / no Credential Manager provider on this device.
final class SocialSignInUnavailable extends SocialAuthAttempt {
  const SocialSignInUnavailable();
}

/// Any other failure. [code] is the plugin's code NAME only (no text).
final class SocialSignInFailed extends SocialAuthAttempt {
  const SocialSignInFailed(this.code);

  final String code;
}

/// A provider's native sign-in.
abstract interface class SocialSignInService {
  /// Always interactive (the account picker); never a silent sign-in.
  Future<SocialAuthAttempt> authenticate();

  /// Clears the provider's device sign-in state so the next [authenticate]
  /// shows the picker (AUTH-112). Best effort: never throws.
  Future<void> signOut();

  /// Revokes the app's authorization for the signed-in account (account
  /// deletion, M677). Best effort: never throws.
  Future<void> disconnect();
}

/// Credential Manager reports a dismissed sheet under some codes that the
/// plugin surfaces as `unknownError` (D10): 10, 16 and 28444.
final RegExp _kCredentialManagerCancel = RegExp(
  r'\b28444\b|\[(?:10|16)\]|\bcancel',
  caseSensitive: false,
);

/// The Google implementation over a [GoogleSignInAdapter].
final class GoogleSocialSignInService implements SocialSignInService {
  GoogleSocialSignInService({
    required GoogleSignInAdapter adapter,
    required String serverClientId,
  }) : _adapter = adapter,
       _serverClientId = serverClientId;

  final GoogleSignInAdapter _adapter;
  final String _serverClientId;

  Future<void>? _initialized;

  /// The single memoised `initialize` (D1). A failed initialisation is dropped
  /// so the next call may retry it.
  Future<void> _ensureInitialized() {
    final Future<void> existing = _initialized ??= _adapter.initialize(
      serverClientId: _serverClientId,
    );
    return existing.onError<Object>((Object e, StackTrace s) {
      if (identical(_initialized, existing)) _initialized = null;
      Error.throwWithStackTrace(e, s);
    });
  }

  @override
  Future<SocialAuthAttempt> authenticate() async {
    try {
      await _ensureInitialized();
      final String? token = await _adapter.authenticate();
      // A null / blank idToken is a failure (D1).
      if (token == null || token.isEmpty) {
        return const SocialSignInFailed('noIdToken');
      }
      return SocialCredential(provider: SocialProvider.google, token: token);
    } on GoogleAdapterException catch (e) {
      return _map(e);
    } on Object catch (e) {
      // `ensureInitialized` failures and any platform error: a code NAME only.
      log(
        'Google authenticate failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      return SocialSignInFailed(e.runtimeType.toString());
    }
  }

  SocialAuthAttempt _map(GoogleAdapterException e) {
    // A breadcrumb with no PII: the code name only.
    log('Google sheet: ${e.code.name}', name: 'auth.social', level: 800);
    switch (e.code) {
      case GoogleAdapterErrorCode.canceled:
        return const SocialSignInCancelled();
      case GoogleAdapterErrorCode.providerConfigurationError:
        // No Credential Manager provider / unsupported / Play Services missing.
        return const SocialSignInUnavailable();
      case GoogleAdapterErrorCode.unknownError:
        if (_kCredentialManagerCancel.hasMatch(e.detail)) {
          return const SocialSignInCancelled();
        }
        return SocialSignInFailed(e.code.name);
      case GoogleAdapterErrorCode.interrupted:
      case GoogleAdapterErrorCode.clientConfigurationError:
      case GoogleAdapterErrorCode.uiUnavailable:
      case GoogleAdapterErrorCode.userMismatch:
        return SocialSignInFailed(e.code.name);
    }
  }

  @override
  Future<void> signOut() => _best(_adapter.signOut, 'signOut');

  @override
  Future<void> disconnect() => _best(_adapter.disconnect, 'disconnect');

  Future<void> _best(Future<void> Function() op, String name) async {
    try {
      await _ensureInitialized();
      await op();
    } on Object catch (e) {
      if (kDebugMode) {
        log(
          'Google $name failed (ignored): ${e.runtimeType}',
          name: 'auth.social',
          level: 900,
        );
      }
    }
  }
}

/// The app's [SocialSignInService]. Kept alive: it owns the memoised
/// `initialize`. Tests override THIS provider with a fake (D3).
@Riverpod(keepAlive: true)
SocialSignInService socialSignInService(Ref ref) => GoogleSocialSignInService(
  adapter: const PluginGoogleSignInAdapter(),
  serverClientId: googleServerClientId,
);
