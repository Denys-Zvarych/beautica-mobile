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
// M681 D1 (amends M676 D1): every [GoogleSocialSignInService.authenticate]
// re-runs `initialize` with a fresh random nonce, so Play Services cannot hand
// back a cached ID token the backend already consumed (AUTH-100). `signOut` /
// `disconnect` join the latest `initialize` (or memoise a no-nonce one), so a
// `signOut` after an app restart works.

import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' show Random;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../../core/config/google_sign_in_config.dart';
import '../../../core/errors/failures.dart';
import '../domain/social_provider.dart';
import 'apple_name_cache.dart';
import 'apple_sign_in_adapter.dart';
import 'auth_repository_provider.dart';
import 'google_sign_in_adapter.dart';

part 'social_sign_in_service.g.dart';

/// Bytes of a one-time sign-in nonce (M681 D4).
const int kSocialNonceBytes = 32;

/// A one-time nonce: base64url of [kSocialNonceBytes] bytes from [random],
/// padding kept (44 chars). Never logged or stored.
String socialNonce(Random random) => base64UrlEncode(
  List<int>.generate(kSocialNonceBytes, (_) => random.nextInt(256)),
);

/// The outcome of [SocialSignInService.authenticate].
sealed class SocialAuthAttempt {
  const SocialAuthAttempt();
}

/// A fresh provider ID token. [token] is a credential: never logged.
final class SocialCredential extends SocialAuthAttempt {
  const SocialCredential({
    required this.provider,
    required this.token,
    this.authorizationCode,
    this.rawNonce,
    this.userIdentifier,
    this.givenName,
    this.familyName,
  });

  final SocialProvider provider;
  final String token;

  /// Apple only (M678 D2): the authorization code, the RAW nonce whose SHA-256
  /// went to Apple, and the name Apple returned on the first authorization.
  /// All credentials / PII: never logged. `null` for Google.
  final String? authorizationCode;
  final String? rawNonce;

  /// Apple only (M688 M-E12): keys the device name cache; never sent.
  final String? userIdentifier;
  final String? givenName;
  final String? familyName;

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

/// Any other failure. [code] is the plugin's code NAME, or a fixed app name
/// (`refused`, `developerError`, ...) — never plugin text.
final class SocialSignInFailed extends SocialAuthAttempt {
  const SocialSignInFailed(this.code, {this.failure});

  final String code;

  /// M688 (M-E7) — the typed failure to show instead of the generic one
  /// (provider switched off, offline); `null` = generic.
  final Failure? failure;
}

/// A provider's native sign-in.
abstract interface class SocialSignInService {
  /// Always interactive (the account picker); never a silent sign-in.
  Future<SocialAuthAttempt> authenticate();

  /// The step-up proof (AUTH-108): a fresh provider token that needs no server
  /// nonce. Same outcomes as [authenticate]; never writes the Apple name cache.
  Future<SocialAuthAttempt> authenticateForReauth();

  /// Clears the provider's device sign-in state so the next [authenticate]
  /// shows the picker (AUTH-112). Best effort: never throws.
  Future<void> signOut();

  /// Revokes the app's authorization for the signed-in account (account
  /// deletion, M677). Best effort: never throws.
  Future<void> disconnect();
}

/// Time limit of [disconnectBestEffort].
const Duration kSocialDisconnectTimeout = Duration(seconds: 5);

/// [SocialSignInService.disconnect] bounded by [kSocialDisconnectTimeout]; a
/// hang or a throw is logged (type only) and swallowed. Call it `unawaited`:
/// `disconnect()` itself starts synchronously (M688 M-P4).
Future<void> disconnectBestEffort(
  SocialSignInService Function() service,
) async {
  try {
    await service().disconnect().timeout(kSocialDisconnectTimeout);
  } on Object catch (e) {
    log('disconnect failed: ${e.runtimeType}', name: 'auth.social', level: 800);
  }
}

/// The user's own dismissal, as Google words it: Android 14+ «User cancelled
/// the selector», Credential Manager «activity is cancelled by the user.» and
/// «[16] Cancelled by user.» (M698 D1). Every other reason is a refusal.
final RegExp _kUserDismissal = RegExp(
  r'\bcancell?ed by (?:the )?user\b|\buser cancell?ed\b',
  caseSensitive: false,
);

/// The Google status at the head of the text, in both forms: `[16] text` and
/// `16: text`, behind one of the two known prefixes at most (M698 D6).
final RegExp _kGoogleStatus = RegExp(
  r'^(?:During get sign-in intent, failure response from one tap: '
  r'|No credential available: )?(?:\[(\d{1,5})\]|(\d{1,5}):)\s*',
);

/// The fixed Sentry message of status 10, GMS DEVELOPER_ERROR: a
/// misconfigured SHA-1 / client id (M688 M-E8).
const String kGoogleDeveloperErrorEvent = 'google_developer_error';

/// The fixed Sentry message of a refusal after the account pick (M698 D3).
const String kGoogleSignInRefusedEvent = 'google_sign_in_refused';

/// Reports one event with tags only (no PII). The Sentry `beforeSend` scrubber
/// and the user's opt-out apply to it like to every other event.
typedef SocialEventReporter =
    Future<void> Function(String message, Map<String, String> tags);

Future<void> _reportToSentry(String message, Map<String, String> tags) async {
  await Sentry.captureMessage(
    message,
    level: SentryLevel.error,
    withScope: (Scope scope) async {
      for (final MapEntry<String, String> t in tags.entries) {
        await scope.setTag(t.key, t.value);
      }
    },
  );
}

/// The Google implementation over a [GoogleSignInAdapter].
final class GoogleSocialSignInService implements SocialSignInService {
  GoogleSocialSignInService({
    required GoogleSignInAdapter adapter,
    required String serverClientId,
    String? clientId,
    bool requireClientId = false,
    Random? random,
    SocialEventReporter report = _reportToSentry,
  }) : _adapter = adapter,
       _report = report,
       _serverClientId = serverClientId,
       _clientId = clientId,
       _random = random ?? Random.secure(),
       _unconfigured =
           requireClientId && (clientId == null || clientId.isEmpty);

  final GoogleSignInAdapter _adapter;
  final String _serverClientId;
  final SocialEventReporter _report;

  /// The messages already sent: each goes out once per process (M698 D3).
  static final Set<String> _sentReports = <String>{};

  @visibleForTesting
  static void debugResetReports() => _sentReports.clear();

  /// Tags only: [code] is a status number or `none`, never plugin text.
  void _reportOnce(String message, String code) {
    if (!_sentReports.add(message)) return;
    unawaited(
      _report(message, <String, String>{
        'provider': 'google',
        'code': code,
      }).catchError((Object _) {}),
    );
  }

  /// Source of the per-sheet nonce (M681 D1).
  final Random _random;

  /// The iOS OAuth client id (M678, S-Q2); `null` on Android.
  final String? _clientId;

  /// S-Q2 guard: the platform needs an OAuth client id (iOS) and none is baked
  /// in. The adapter is then NEVER initialised: [authenticate] reports
  /// unavailable, [signOut] / [disconnect] do nothing.
  final bool _unconfigured;

  Future<void>? _initialized;

  /// The latest `initialize`, or a memoised no-nonce one (M676 D1) when no
  /// sheet has run yet. Used by [signOut] / [disconnect].
  Future<void> _ensureInitialized() => _dropOnError(
    _initialized ??= _adapter.initialize(
      serverClientId: _serverClientId,
      clientId: _clientId,
    ),
  );

  /// A failed initialisation is dropped so the next call may retry it.
  Future<void> _dropOnError(Future<void> init) =>
      init.onError<Object>((Object e, StackTrace s) {
        if (identical(_initialized, init)) _initialized = null;
        Error.throwWithStackTrace(e, s);
      });

  @override
  Future<SocialAuthAttempt> authenticate() async {
    if (_unconfigured) return const SocialSignInUnavailable();
    try {
      // M681 D1: a fresh nonce for every sheet. Stored in [_initialized]
      // before the await, so a concurrent signOut / disconnect joins it.
      final Future<void> init = _adapter.initialize(
        serverClientId: _serverClientId,
        clientId: _clientId,
        nonce: socialNonce(_random),
      );
      _initialized = init;
      await _dropOnError(init);
      final String? token = await _adapter.authenticate();
      // A null / blank idToken is a failure (D1).
      if (token == null || token.isEmpty) {
        return const SocialSignInFailed('noIdToken');
      }
      return SocialCredential(provider: SocialProvider.google, token: token);
    } on GoogleAdapterException catch (e) {
      return _map(e);
    } on Object catch (e) {
      // `initialize` failures and any platform error: a code NAME only.
      log(
        'Google authenticate failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      return SocialSignInFailed(e.runtimeType.toString());
    }
  }

  /// Google step-up is the same sheet as [authenticate] (fresh nonce included).
  @override
  Future<SocialAuthAttempt> authenticateForReauth() => authenticate();

  SocialAuthAttempt _map(GoogleAdapterException e) {
    // A breadcrumb with no PII: the code name only.
    log('Google sheet: ${e.code.name}', name: 'auth.social', level: 800);
    switch (e.code) {
      case GoogleAdapterErrorCode.canceled:
        // M698 D5: only Android reports a refusal as a cancel.
        if (defaultTargetPlatform != TargetPlatform.android) {
          return const SocialSignInCancelled();
        }
        return _classify(e);
      case GoogleAdapterErrorCode.providerConfigurationError:
        // No Credential Manager provider / unsupported / Play Services missing.
        return const SocialSignInUnavailable();
      case GoogleAdapterErrorCode.unknownError:
        return _classify(e);
      case GoogleAdapterErrorCode.interrupted:
      case GoogleAdapterErrorCode.clientConfigurationError:
      case GoogleAdapterErrorCode.uiUnavailable:
      case GoogleAdapterErrorCode.userMismatch:
        return SocialSignInFailed(e.code.name);
    }
  }

  /// M698 D1 — recognises the dismissal, not the refusal: an unknown `canceled`
  /// text is an error. The order of the checks is the rule.
  SocialAuthAttempt _classify(GoogleAdapterException e) {
    // The adapter always sends at least a space.
    final String text = e.detail.trim();
    final RegExpMatch? match = _kGoogleStatus.firstMatch(text);
    final String? status = match?.group(1) ?? match?.group(2);
    final String words = match == null ? text : text.substring(match.end);
    final bool canceled = e.code == GoogleAdapterErrorCode.canceled;

    if (status == '10') {
      _reportOnce(kGoogleDeveloperErrorEvent, '10');
      return const SocialSignInFailed('developerError');
    }
    if (_kUserDismissal.hasMatch(words) ||
        (status == '16' && words.isEmpty) ||
        (canceled && text.isEmpty)) {
      return const SocialSignInCancelled();
    }
    if (canceled || status == '16' || status == '28444') {
      _reportOnce(kGoogleSignInRefusedEvent, status ?? 'none');
      return const SocialSignInFailed('refused');
    }
    return SocialSignInFailed(e.code.name);
  }

  @override
  Future<void> signOut() => _best(_adapter.signOut, 'signOut');

  @override
  Future<void> disconnect() => _best(_adapter.disconnect, 'disconnect');

  Future<void> _best(Future<void> Function() op, String name) async {
    if (_unconfigured) return;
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

/// Phase 678 (D2, D3, D7) — the Apple implementation over an
/// [AppleSignInAdapter].
///
/// Flow: nonce from the server (a failure there is a generic error and Apple is
/// NOT called) → the native sheet with `sha256(raw)` → a credential carrying the
/// identity token, authorization code, RAW nonce and the name when Apple gave
/// one (cached for AUTH-E10). A cancel is silent. Never throws and never exposes
/// plugin text.
///
/// Apple has no device sign-out API (D7): [signOut] does nothing — AUTH-112 is
/// met by clearing the name cache (the ticket resolving, logout, [disconnect])
/// and by the app's own token wipe.
final class AppleSocialSignInService implements SocialSignInService {
  AppleSocialSignInService({
    required AppleSignInAdapter adapter,
    required Future<String> Function() fetchNonce,
    required AppleNameCache nameCache,
    Random? random,
  }) : _adapter = adapter,
       _fetchNonce = fetchNonce,
       _nameCache = nameCache,
       _random = random ?? Random.secure();

  final AppleSignInAdapter _adapter;
  final Future<String> Function() _fetchNonce;
  final AppleNameCache _nameCache;
  final Random _random;

  /// The lowercase-hex SHA-256 of [raw] — what Apple embeds in the identity
  /// token's `nonce` claim.
  static String hashNonce(String raw) =>
      sha256.convert(utf8.encode(raw)).toString();

  @override
  Future<SocialAuthAttempt> authenticate() async {
    final String raw;
    try {
      raw = await _fetchNonce();
    } on Object catch (e) {
      // The nonce is the gate: no nonce, no Apple sheet (D2).
      log(
        'Apple nonce failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      // M688 (M-E7) — the kill-switch and "offline" keep their own copy.
      final bool typed =
          e is NetworkFailure ||
          (e is SocialAuthFailure &&
              e.code == SocialAuthErrorCode.providerDisabled);
      return SocialSignInFailed('nonce', failure: typed ? e as Failure : null);
    }
    if (raw.isEmpty) return const SocialSignInFailed('nonce');
    return _run(raw);
  }

  /// AUTH-108 / MS-Q1: step-up uses a LOCAL 32-byte nonce (the backend checks
  /// no nonce for step-up). Never calls the nonce endpoint, so it works while
  /// Apple sign-in is off; never writes the name cache.
  @override
  Future<SocialAuthAttempt> authenticateForReauth() =>
      _run(_localNonce(), reauth: true);

  String _localNonce() => socialNonce(_random);

  Future<SocialAuthAttempt> _run(String raw, {bool reauth = false}) async {
    try {
      final AppleAdapterCredential cred = await _adapter.getCredential(
        hashedNonce: hashNonce(raw),
      );
      final String? token = cred.identityToken;
      if (token == null || token.isEmpty) {
        return const SocialSignInFailed('noIdToken');
      }
      // Step-up returns the identity token only. The name cache is written by
      // the sign-in flow, and only when the result is a sign-up ticket.
      return SocialCredential(
        provider: SocialProvider.apple,
        token: token,
        authorizationCode: reauth ? null : cred.authorizationCode,
        rawNonce: reauth ? null : raw,
        userIdentifier: reauth ? null : cred.userIdentifier,
        givenName: reauth ? null : cred.givenName,
        familyName: reauth ? null : cred.familyName,
      );
    } on AppleAdapterException catch (e) {
      log('Apple sheet: ${e.name}', name: 'auth.social', level: 800);
      return switch (e.code) {
        AppleAdapterErrorCode.canceled => const SocialSignInCancelled(),
        AppleAdapterErrorCode.notSupported => const SocialSignInUnavailable(),
        AppleAdapterErrorCode.failed => SocialSignInFailed(e.name),
      };
    } on Object catch (e) {
      log(
        'Apple authenticate failed: ${e.runtimeType}',
        name: 'auth.social',
        level: 900,
      );
      return SocialSignInFailed(e.runtimeType.toString());
    }
  }

  /// Apple has no device sign-out (D7).
  @override
  Future<void> signOut() async {}

  /// Account deletion (AUTH-112): drops the cached name.
  @override
  Future<void> disconnect() => _nameCache.clear();
}

/// The app's Google [SocialSignInService]. Kept alive: it owns the latest
/// `initialize`. Tests override THIS provider with a fake (D3).
@Riverpod(keepAlive: true)
SocialSignInService socialSignInService(Ref ref) => GoogleSocialSignInService(
  adapter: const PluginGoogleSignInAdapter(),
  serverClientId: googleServerClientId,
  clientId: defaultTargetPlatform == TargetPlatform.iOS
      ? googleIosClientId
      : null,
  requireClientId: defaultTargetPlatform == TargetPlatform.iOS,
);

/// The Apple service (M678). Tests override THIS provider with a fake.
@Riverpod(keepAlive: true)
SocialSignInService appleSocialSignInService(Ref ref) =>
    AppleSocialSignInService(
      adapter: const PluginAppleSignInAdapter(),
      fetchNonce: () => ref.read(authRepositoryProvider).appleNonce(),
      nameCache: ref.watch(appleNameCacheProvider),
    );

/// The service of [provider]. Google resolves through
/// [socialSignInServiceProvider] so a test override of it applies.
@Riverpod(keepAlive: true)
SocialSignInService socialServiceFor(Ref ref, SocialProvider provider) =>
    switch (provider) {
      SocialProvider.google => ref.watch(socialSignInServiceProvider),
      SocialProvider.apple => ref.watch(appleSocialSignInServiceProvider),
    };
