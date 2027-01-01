// Phase 1.5 — Sealed Failure hierarchy.
//
// Every repository catches `DioException` (or raw exceptions) and re-throws
// as one of these typed subclasses. Presenters and notifiers handle only
// `Failure` — they are never exposed to raw HTTP or Dio internals.
//
// Intentionally NOT freezed — sealed Dart classes keep the domain layer a
// pure-Dart library with no generated code dependency. Freezed is introduced
// for data-carrying entities in Phase 4+.
//
// `userMessage(BuildContext ctx)` returns a localized string via
// `AppLocalizations` for direct display in the UI. Notifiers must pass
// `context` through only when constructing the SnackBar/dialog — not stored
// inside the notifier itself (see flutter skill § Forbidden Patterns).

import 'package:beautica_mobile/core/app_version/store_link.dart'
    show isAppStorePlatform;
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/core/network/request_id_interceptor.dart'
    show requestIdOf;
import 'package:dio/dio.dart' show DioException;
import 'package:flutter/material.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/shared/time/clock_now.dart';

/// The longest cooldown, in seconds, this app is willing to render as a live
/// numeric countdown (10 minutes).
///
/// ONE threshold, two enforcement points — keep them reading the same constant:
///
///   * `ErrorMapperInterceptor._extractRetryAfterSecondsNullable` (core/network,
///     now static) returns `null` instead of a server value above this, so a
///     rogue or merely long `Retry-After` never reaches a widget as a number.
///     (`notificationsRetryAfterSeconds` is deliberately exempt — it clamps to
///     3600 for the poller — and `NotificationsRateLimitedFailure.userMessage`
///     enforces this ceiling at render time instead.)
///   * `OtpResendRow` (auth presentation) renders its non-numeric
///     "unavailable" label — and starts NO periodic timer — for a cooldown
///     above this, so «Надіслати знову (3600 с)» is unrepresentable.
///
/// Lives here (not in `core/network`) because it is a UX presentation
/// ceiling, not an HTTP concern — and both the network and presentation
/// layers already depend on `core/errors`, so this is the neutral home that
/// avoids a presentation → network layering inversion.
///
/// Was a function-local const until 2026-09-15; promoted so the second
/// enforcement point could not drift into a duplicate magic number.
const int kMaxUxCooldownSeconds = 600;

/// Base class for all domain-level failures.
///
/// Every public repository method either returns a value or throws a `Failure`
/// subclass. Callers should pattern-match (switch on) the sealed type to
/// handle each case explicitly.
sealed class Failure implements Exception {
  const Failure({this.cause});

  /// The underlying raw exception or error object, if available.
  ///
  /// Never displayed directly to the user — use [userMessage] instead. For
  /// logging, emit `failure.toString()` (PII-safe); NEVER log the cause or its
  /// response — a raw `DioException` body can carry names / phones.
  final Object? cause;

  /// Phase 410 (R.3 D5) — the backend correlation id of the request behind
  /// this failure (server echo, else the id this app sent), or `null` when the
  /// failure did not come from HTTP. Not PII; crash reports tag it as
  /// `request_id` so a phone crash finds its server log line.
  String? get requestId {
    final Object? c = cause;
    return c is DioException ? requestIdOf(c) : null;
  }

  /// Returns a localized, user-facing description of this failure.
  ///
  /// Requires a valid [BuildContext] with [AppLocalizations] configured.
  String userMessage(BuildContext ctx);

  /// PII-safe: [cause] is the raw `DioException` whose response body can carry
  /// names / phones, so it is NEVER interpolated. Only the runtime type and,
  /// when [cause] is a `DioException`, its type + HTTP status are emitted.
  @override
  String toString() {
    final Object? c = cause;
    if (c is DioException) {
      return '$runtimeType(cause: DioException[${c.type.name}, '
          'status: ${c.response?.statusCode}])';
    }
    return c == null
        ? '$runtimeType()'
        : '$runtimeType(cause: ${c.runtimeType})';
  }
}

/// Emitted when a request fails due to absent or broken network connectivity
/// (e.g. `DioExceptionType.connectionError`, `DioExceptionType.receiveTimeout`).
final class NetworkFailure extends Failure {
  const NetworkFailure({super.cause, this.mayHaveReachedServer = false});

  /// `true` only for [DioExceptionType.receiveTimeout] — the request body was
  /// fully SENT and the server may have processed it before the client gave
  /// up waiting for a response. `false` (the default) for every other
  /// transport failure (`connectionTimeout`, `connectionError`,
  /// `sendTimeout`): the request never completed, so a retry is genuinely
  /// safe and an offline user must keep seeing plain [errNetwork] copy, never
  /// "your account may already exist" (invite-accept post-success design,
  /// 2026-09-01). Set by [ErrorMapperInterceptor]; existing call sites are
  /// unaffected by the default.
  final bool mayHaveReachedServer;

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errNetwork;
}

/// The server answered 2xx but the client could not turn the response body
/// into a usable domain object (a malformed/unexpected envelope, or a null
/// field the mapper assumed was present).
///
/// The request DID take effect server-side — the 2xx already happened.
/// Never tell the user to retry a single-use operation (e.g. invite accept)
/// on this failure; [userMessage] intentionally reuses the generic
/// [errUnknown] copy because this failure is always paired with a more
/// specific recovery path by its caller (see `InviteHandoffFailure`) rather
/// than shown standalone.
final class ResponseUnusableFailure extends Failure {
  const ResponseUnusableFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errUnknown;
}

/// Why [InviteHandoffFailure] is routing the user to /login instead of
/// showing a retry affordance.
///
/// Each variant maps 1:1 to an ARB key via [InviteHandoffFailure.userMessage]
/// — see `lib/l10n/app_uk.arb` / `app_en.arb` (`inviteHandoff*` keys).
enum InviteHandoffReason {
  /// The 201 response body could not be parsed ([ResponseUnusableFailure]).
  /// The account was created server-side; only the client-side mapping
  /// failed.
  accountReady,

  /// The connection dropped after the request was fully sent
  /// ([NetworkFailure.mayHaveReachedServer]). The account may or may not
  /// have been created — the client genuinely cannot tell.
  accountMayBeReady,

  /// The backend rejected the invite token itself (already used, expired, or
  /// not found) — a 400 `BusinessException` with no populated field-error
  /// map.
  inviteNoLongerValid,

  /// The account already exists (409 — [EmailAlreadyRegisteredFailure] or a
  /// 409 without a recognised code). M521: invites go by phone (B520), so the
  /// copy names the number, never an email.
  phoneAlreadyRegistered,

  /// The inviting salon was deactivated — 409 `INVITE_SALON_INACTIVE`
  /// (AUTH-17, AUTH-E03). The invite can never be accepted.
  salonInactive,
}

/// Terminal, non-retryable outcome of an invite-accept (or equivalent
/// single-use) flow: the calling notifier maps a handful of specific
/// [Failure]s into this type so the screen can hand off to `/login` with the
/// right copy instead of offering a "try again" affordance that can never
/// succeed on a spent token.
///
/// See the invite-accept post-success failure design (2026-09-01) — the HTTP
/// 2xx is the point of no return; this failure exists only for the outcomes
/// where the client cannot confirm success but also must not suggest a
/// retry.
final class InviteHandoffFailure extends Failure {
  const InviteHandoffFailure({required this.reason, super.cause});

  /// Why the hand-off is happening — selects the ARB copy in [userMessage].
  final InviteHandoffReason reason;

  @override
  String userMessage(BuildContext ctx) => switch (reason) {
    InviteHandoffReason.accountReady => AppLocalizations.of(
      ctx,
    ).inviteHandoffAccountReady,
    InviteHandoffReason.accountMayBeReady => AppLocalizations.of(
      ctx,
    ).inviteHandoffAccountMayBeReady,
    InviteHandoffReason.inviteNoLongerValid => AppLocalizations.of(
      ctx,
    ).inviteHandoffNoLongerValid,
    InviteHandoffReason.phoneAlreadyRegistered => AppLocalizations.of(
      ctx,
    ).inviteHandoffPhoneAlreadyRegistered,
    InviteHandoffReason.salonInactive => AppLocalizations.of(
      ctx,
    ).inviteHandoffSalonInactive,
  };
}

/// Emitted when the TLS handshake was rejected by the app's PINNED trust
/// anchors — `DioExceptionType.badCertificate`.
///
/// Deliberately NOT a [NetworkFailure]. Pinning is fail-closed, so by the time
/// this is thrown nothing was transmitted and nothing was received — but
/// `dio_provider.dart`'s `_logRejectedCertificate` states the requirement
/// directly: a pin miss must not "blend into generic network failures".
/// [NetworkFailure]'s copy («перевірте з'єднання») invites exactly the wrong
/// response — retry, or hop onto another network — and under an active MITM
/// the other network IS the attack.
///
/// The two real causes are a rotated CA chain (ours to fix, in a release) and
/// an intercepting proxy (never fixed by retrying), so the copy offers no
/// connectivity advice and points at the app instead.
///
/// **Deterministic** — see `isTransientFailure`. An identical later attempt
/// meets the identical rejected chain, so it is never auto-retried.
///
/// Only `favorite_repository.dart` emits this today; the other ten repositories
/// still collapse `badCertificate` into [ServerFailure] and are a separate
/// sweep (the backlog row names them).
final class CertificateFailure extends Failure {
  const CertificateFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errCertificate;
}

/// Emitted when the server responds with HTTP 404 Not Found.
final class NotFoundFailure extends Failure {
  const NotFoundFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errNotFound;
}

/// Emitted when the server responds with HTTP 401 Unauthorized.
///
/// The auth interceptor handles 401 by attempting a token refresh first;
/// this failure is only thrown when the refresh itself also fails.
///
/// [emailNotVerified] is `true` when the backend 401/403 body contains the
/// `EMAIL_NOT_VERIFIED` sub-code (account exists but OTP has not been completed).
/// Check this typed field instead of probing [cause].toString() — that pattern
/// couples UI logic to the internal DioException representation (MEDIUM-2,
/// mobile-security 2026-05-24).
final class UnauthorizedFailure extends Failure {
  const UnauthorizedFailure({super.cause, this.emailNotVerified = false});

  /// `true` when the backend 401/403 body carries the `EMAIL_NOT_VERIFIED`
  /// sub-code.
  ///
  /// Set by [ErrorMapperInterceptor] when the 401/403 response contains that
  /// code.
  /// Used by [LoginScreen] to decide whether to navigate to the verification
  /// screen instead of showing a generic "wrong credentials" error.
  final bool emailNotVerified;

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errUnauthorized;
}

/// Emitted when the user supplies wrong email/password at the login endpoint.
///
/// Semantically distinct from [UnauthorizedFailure] (session expiry / token
/// revocation) — the user intentionally submitted a credential, and it was
/// rejected by the server.
///
/// Mapped by [HttpAuthRepository.login] when [ErrorMapperInterceptor] returns
/// an [UnauthorizedFailure] without [UnauthorizedFailure.emailNotVerified]:
/// a plain 401 on `/auth/login` always means wrong credentials, never a
/// session expiry (the user has no session yet at that point).
final class InvalidCredentialsFailure extends Failure {
  const InvalidCredentialsFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errInvalidCredentials;
}

/// Emitted when the server responds with HTTP 422 Unprocessable Entity.
///
/// [fieldErrors] maps field path (e.g. `"email"`) to a localized or
/// server-supplied message. Screens that show per-field inline errors
/// should switch on this subtype and read [fieldErrors].
final class ValidationFailure extends Failure {
  const ValidationFailure({
    required this.fieldErrors,
    this.serverMessage,
    this.code,
    this.partiallySaved = false,
    super.cause,
  });

  /// `true` when an earlier request of the same split write was already saved,
  /// so the caller must reload although this input was rejected (694 D6).
  final bool partiallySaved;

  /// The backend's structured `data.code` discriminator (e.g.
  /// `SCHEDULE_RANGE_END_TOO_FAR`) from the `{success:false, data:{code}}`
  /// envelope; `null` when the response carried none. Only the stable machine
  /// code — never the human message.
  final String? code;

  /// Server-supplied field error messages keyed by field name / JSON path.
  ///
  /// Never display raw values from this map directly in UI labels without
  /// sanitizing or truncating them — server strings are untrusted input.
  /// Use [userMessage] for a safe localized summary.
  final Map<String, String> fieldErrors;

  /// Top-level server `message` from the 400/422 envelope, if any.
  ///
  /// Captured so the UI can show a generic SnackBar even when [fieldErrors]
  /// is empty (no field could be highlighted inline). This is the durable
  /// guard against a backend contract that returns a 400 with no usable
  /// field map — without it the Save button could die silently with no
  /// feedback. Truncated/sanitized by [ErrorMapperInterceptor]; may be `null`
  /// or blank, in which case callers fall back to a localized string.
  final String? serverMessage;

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errValidation;
}

/// Emitted when the server responds with a 5xx status code.
///
/// [statusCode] is preserved for logging. May be `null` when the
/// exception is produced before an HTTP response is received.
final class ServerFailure extends Failure {
  const ServerFailure({this.statusCode, super.cause});

  /// The HTTP status code that triggered this failure, if available.
  final int? statusCode;

  /// The backend's structured `data.code` discriminator (e.g.
  /// `INVITE_SALON_INACTIVE`), read from the [cause] `DioException`'s
  /// `{success:false, data:{code}}` envelope; `null` when absent. Never the
  /// human `message` — only the stable machine code.
  String? get errorCode {
    final Object? c = cause;
    if (c is! DioException) return null;
    final Object? body = c.response?.data;
    if (body is! Map<String, dynamic>) return null;
    final Object? data = body['data'];
    if (data is! Map<String, dynamic>) return null;
    final Object? code = data['code'];
    return code is String ? code : null;
  }

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errServer;
}

/// Phase 762 (D11) — 503 on a dated discovery search: too many dated searches
/// are being computed. The results notifier repeats the search once itself, so
/// it is never retried automatically. Shown as a normal server error.
final class SearchBusyFailure extends Failure {
  const SearchBusyFailure({this.retryAfterSeconds, super.cause});

  /// The server's `Retry-After`, `null` when absent or unreadable.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errServer;
}

/// Catch-all for any failure not covered by the more specific subtypes.
///
/// Typically wraps a raw `Exception` or `Error` that escaped the repository
/// layer without being mapped. The repository should log `cause` before
/// re-throwing so there is always a full stack trace in the log output.
final class UnknownFailure extends Failure {
  const UnknownFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errUnknown;
}

/// The signed-in session is authenticated but MISSING a field the screen needs
/// to route or render — it was never fully hydrated from `GET /users/me`.
///
/// NOT a transport error: there is no request to re-issue and no server fault
/// to report. The one recovery is re-fetching the profile
/// ([AuthNotifier.refreshUser]), so every screen raising this MUST pair it with
/// an `onRetry` that does exactly that — a bare [UnknownFailure] here is a
/// dead end, which is precisely the bug this type replaced
/// (`salon_home_resolver_screen.dart`, a `SALON_ADMIN` whose `salonId` never
/// made it into the session).
final class SessionIncompleteFailure extends Failure {
  const SessionIncompleteFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errSessionIncomplete;
}

/// Typed error codes returned by `POST /auth/verify-email` (backend Phase 1.5).
///
/// The backend envelope `{success:false, data:{code:"..."}}` carries one of
/// these wire values. [ErrorMapperInterceptor] decodes the wire string into
/// this enum so the screen can render the right localized copy without
/// re-parsing the response body.
enum VerificationErrorCode {
  /// Wrong OTP digits — also returned when the email does not exist (the
  /// backend deliberately reuses the same code to prevent enumeration).
  invalidCode,

  /// OTP older than the 15-minute TTL.
  codeExpired,

  /// The account was verified by a previous successful call.
  alreadyVerified;

  /// Decodes the backend wire string into [VerificationErrorCode].
  ///
  /// Unknown values fall back to [invalidCode] so the user still sees a
  /// reasonable error message — the screen will surface "wrong code" rather
  /// than crash on an unrecognised future server enum.
  static VerificationErrorCode fromWire(String? wire) {
    switch (wire) {
      case 'INVALID_CODE':
        return VerificationErrorCode.invalidCode;
      case 'CODE_EXPIRED':
        return VerificationErrorCode.codeExpired;
      case 'ALREADY_VERIFIED':
        return VerificationErrorCode.alreadyVerified;
      default:
        return VerificationErrorCode.invalidCode;
    }
  }
}

/// Emitted when `POST /auth/verify-email` returns 400 with a typed
/// `data.code` error envelope (backend Phase 1.5).
///
/// [code] is one of the [VerificationErrorCode] variants and lets the
/// verification screen surface the exact UA copy for each case (wrong code,
/// expired code, already verified).
final class VerificationFailure extends Failure {
  const VerificationFailure({required this.code, super.cause});

  /// The typed error code returned by the backend.
  final VerificationErrorCode code;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    switch (code) {
      case VerificationErrorCode.invalidCode:
        return l10n.verificationErrInvalidCode;
      case VerificationErrorCode.codeExpired:
        return l10n.verificationErrCodeExpired;
      case VerificationErrorCode.alreadyVerified:
        return l10n.verificationErrAlreadyVerified;
    }
  }
}

/// Emitted when `POST /auth/resend-verification` returns 429 because the
/// per-account resend cooldown is still active (backend Phase 1.6).
///
/// [retryAfterSeconds] is the server-supplied number of seconds the client
/// must wait before retrying. May be 0 if the body is malformed.
///
/// `null` means the server value exceeded [kMaxUxCooldownSeconds] (10 min).
/// The UI must show a static "try later" message instead of a countdown when
/// this field is null.
final class ResendThrottledFailure extends Failure {
  const ResendThrottledFailure({required this.retryAfterSeconds, super.cause});

  /// Seconds until the next resend is allowed, or `null` when the server
  /// value exceeded the UX ceiling (10 min / 600 s).
  ///
  /// When `null`, show a static message instead of a countdown timer.
  /// When 0, no cooldown should be started — allow immediate retry.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) {
    final seconds = retryAfterSeconds;
    if (seconds == null) {
      return AppLocalizations.of(ctx).cooldownTryLater;
    }
    return AppLocalizations.of(ctx).verificationErrResendThrottled(seconds);
  }
}

/// Emitted when `POST /auth/register` (or its role-specific variant) returns
/// HTTP 409 with the typed `data.code == "EMAIL_ALREADY_REGISTERED"` envelope.
///
/// Backend default behaviour is to silently return 200 on a duplicate-email
/// registration (anti-enumeration). When the `app.security
/// .disclose-duplicate-registration` flag is true (currently `application-
/// local.yml` in dev), the backend instead returns 409 with this envelope:
/// ```json
/// {
///   "success": false,
///   "data": { "code": "EMAIL_ALREADY_REGISTERED" },
///   "message": "Email already registered"
/// }
/// ```
/// The mobile must surface a useful localized message + a "Sign In" CTA. The
/// server-supplied `message` field is intentionally NOT used — the mobile owns
/// the displayed copy (l10n) so it can stay in voice with the rest of the
/// auth surface.
///
/// Mapped by [ErrorMapperInterceptor]; re-thrown unchanged by the auth
/// repository so the register notifier / step screen can branch on it.
final class EmailAlreadyRegisteredFailure extends Failure {
  const EmailAlreadyRegisteredFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errEmailAlreadyRegistered;
}

/// M690 (D6, B689) — 409 `EMAIL_MANAGED_BY_PROVIDER`: a linked provider now
/// manages the notifications email, so it cannot be changed by hand. The
/// screens handle it (refresh, snack, leave); this copy is only a fallback.
final class EmailManagedByProviderFailure extends Failure {
  const EmailManagedByProviderFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errUnknown;
}

/// M515 (AUTH-41 / AUTH-54) — the typed `data.code` rejections of the
/// phone-first identity endpoints (registration phone OTP send / verify, the
/// ticket-carrying register calls) and of every App Check-guarded SMS send.
///
/// Mapped by [ErrorMapperInterceptor] from the backend's
/// `{success:false, data:{code}}` envelope (`IdentityException` /
/// `VerificationException`); the mobile owns the copy, the server `message`
/// is never shown. A 403 [PhoneIdentityErrorCode.appCheckFailed] is a plain
/// typed failure — it never enters the 401-only refresh / logout path.
final class PhoneIdentityFailure extends Failure {
  const PhoneIdentityFailure({
    required this.code,
    this.retryAfterSeconds,
    super.cause,
  });

  final PhoneIdentityErrorCode code;

  /// ADDITIVE (phone-first hardening M1, AUTH-D27 a): the server's
  /// `Retry-After` of a [PhoneIdentityErrorCode.rateLimited] 429 — positive
  /// seconds as sent, or `kMaxUxCooldownSeconds + 1` when the server value is
  /// over the UX ceiling. `null` for every other code and when the header /
  /// body value is absent, 0 or malformed (callers then use their own
  /// fallback cooldown).
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    return switch (code) {
      PhoneIdentityErrorCode.phoneNotUaMobile => l10n.errPhoneNotUaMobile,
      PhoneIdentityErrorCode.phoneAlreadyRegistered =>
        l10n.errPhoneAlreadyRegistered,
      PhoneIdentityErrorCode.invalidCode => l10n.errPhoneCodeInvalid,
      PhoneIdentityErrorCode.registrationTicketInvalid =>
        l10n.errRegistrationTicketInvalid,
      PhoneIdentityErrorCode.rateLimited => l10n.errPhoneCodeRateLimited,
      PhoneIdentityErrorCode.appCheckFailed =>
        isAppStorePlatform
            ? l10n.errAppCheckFailedAppStore
            : l10n.errAppCheckFailed,
      PhoneIdentityErrorCode.appCheckUnavailable => l10n.errAppCheckUnavailable,
      PhoneIdentityErrorCode.invitePhoneMismatch => l10n.errInvitePhoneMismatch,
      PhoneIdentityErrorCode.inviteSmsLimit => l10n.errInviteSmsLimit,
    };
  }
}

/// Phase 676 (D10) — every social sign-in failure (Google today, Apple in
/// M678): the typed backend `data.code` rejections of `/auth/social/*` and the
/// client-side outcomes of the provider's own sheet. The app owns the copy; the
/// server `message`, the plugin's exception text and any ID token / ticket are
/// NEVER shown or logged (D10).
///
/// A 401 [SocialAuthErrorCode.tokenInvalid] is returned by public routes only
/// (`kAuthPaths`), so it never reaches the refresh / forced-logout path.
final class SocialAuthFailure extends Failure {
  const SocialAuthFailure({
    required this.code,
    super.cause,
    this.maskedEmail,
    this.provider = SocialProvider.google,
  });

  /// M688 (M-E6) — the provider the copy names.
  final SocialProvider provider;

  /// The same failure naming [p].
  SocialAuthFailure withProvider(SocialProvider p) => SocialAuthFailure(
    code: code,
    cause: cause,
    maskedEmail: maskedEmail,
    provider: p,
  );

  final SocialAuthErrorCode code;

  /// [SocialAuthErrorCode.identityInUse] only: the provider account's MASKED
  /// email (display only) for the account-exists dialog (D-dev2b).
  final String? maskedEmail;

  /// `true` when the failure is a deliberate dismissal — shown nowhere.
  bool get isSilent => code == SocialAuthErrorCode.cancelled;

  @override
  String userMessage(BuildContext ctx) {
    final AppLocalizations l10n = AppLocalizations.of(ctx);
    final String name = switch (provider) {
      SocialProvider.google => l10n.socialProviderGoogle,
      SocialProvider.apple => l10n.socialProviderApple,
    };
    return switch (code) {
      SocialAuthErrorCode.deviceUnavailable => l10n.socialErrUnavailableDevice(
        name,
      ),
      SocialAuthErrorCode.providerDisabled => l10n.socialErrProviderDisabled(
        name,
      ),
      SocialAuthErrorCode.ticketInvalid => l10n.socialErrTicketExpired(name),
      SocialAuthErrorCode.passwordNotSet => l10n.socialPasswordNotSet(name),
      // Retry-later copy shared with the password-reset rate limit.
      SocialAuthErrorCode.rateLimited => l10n.authResetErrRateLimited,
      SocialAuthErrorCode.providerUnavailable => l10n.errServer,
      SocialAuthErrorCode.cancelled ||
      SocialAuthErrorCode.reauthInvalid ||
      SocialAuthErrorCode.identityNotFound ||
      SocialAuthErrorCode.tokenInvalid ||
      SocialAuthErrorCode.identityInUse ||
      SocialAuthErrorCode.identityAlreadyLinked ||
      // D6: the sign-in methods section reloads silently, with no copy.
      SocialAuthErrorCode.lastSignInMethod ||
      SocialAuthErrorCode.failed => l10n.socialErrFailed(name),
    };
  }
}

/// The codes [SocialAuthFailure] carries.
enum SocialAuthErrorCode {
  /// 401 `SOCIAL_TOKEN_INVALID` — the provider ID token failed verification.
  tokenInvalid,

  /// 400 `SOCIAL_TICKET_INVALID` — a used / expired / unknown / capped ticket.
  ticketInvalid,

  /// 403 `SOCIAL_PROVIDER_DISABLED` — the server kill-switch.
  providerDisabled,

  /// 503 `SOCIAL_PROVIDER_UNAVAILABLE` — the provider's keys are unreachable.
  providerUnavailable,

  /// 409 `PASSWORD_NOT_SET` — link-login into an account with no password
  /// (B687 D9, M688).
  passwordNotSet,

  /// 409 `IDENTITY_IN_USE` — the provider account is linked to another user.
  identityInUse,

  /// 409 `IDENTITY_ALREADY_LINKED` — the account already has this provider.
  identityAlreadyLinked,

  /// 429 on a `/auth/social/*` route.
  rateLimited,

  /// M677 (D4, AUTH-108) — 400 `REAUTH_INVALID`: the step-up Google token is
  /// invalid, expired or belongs to another Google account (a different `sub`).
  reauthInvalid,

  /// M677 (D6) — 409 `LAST_SIGN_IN_METHOD`: unlinking would leave the account
  /// with no way to sign in.
  lastSignInMethod,

  /// M677 (D8) — 404 `IDENTITY_NOT_FOUND`: the identity is no longer linked.
  identityNotFound,

  /// Client side: the user dismissed the provider's sheet (silent).
  cancelled,

  /// Client side: no Play Services / Credential Manager provider on the device.
  deviceUnavailable,

  /// Client side: any other provider-sheet failure, or an unusable response.
  failed,
}

/// M517 (AUTH-D19) — 400 `CURRENT_PASSWORD_INVALID` on the verify step of a
/// phone CHANGE or an email add / change (`/users/me/phone/otp/verify`,
/// `/users/me/email/verify`). Never 401, so it never enters the refresh /
/// logout path. The backend answers the SAME code while the per-account
/// lockout is active, so the wire cannot tell "wrong" from "locked" — the code
/// step tracks the lockout window itself (see `CurrentPasswordLockout`).
final class CurrentPasswordInvalidFailure extends Failure {
  const CurrentPasswordInvalidFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errCurrentPasswordInvalid;
}

/// M517 (AUTH-45, AUTH-D12) — 409 `PHONE_NOT_VERIFIED`: the server phone gate
/// refused a write because the account has no verified phone. The app answers
/// it by routing to the blocking add-phone step (see `ErrorMapperInterceptor`
/// `onPhoneNotVerified`); this copy only shows if a screen renders it first.
final class PhoneNotVerifiedFailure extends Failure {
  const PhoneNotVerifiedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errPhoneNotVerified;
}

/// The backend codes [PhoneIdentityFailure] carries.
enum PhoneIdentityErrorCode {
  /// 400 `PHONE_NOT_UA_MOBILE` (AUTH-D15).
  phoneNotUaMobile,

  /// 409 `PHONE_ALREADY_REGISTERED` (AUTH-42).
  phoneAlreadyRegistered,

  /// 400 `INVALID_CODE` on `/auth/register/phone/otp/verify`.
  invalidCode,

  /// 400 `REGISTRATION_TICKET_INVALID` — unknown, used or expired ticket.
  registrationTicketInvalid,

  /// 429 on `/auth/register/phone/otp/send`.
  rateLimited,

  /// 403 `APP_CHECK_FAILED` (AUTH-54).
  appCheckFailed,

  /// 503 `APP_CHECK_UNAVAILABLE` (AUTH-54).
  appCheckUnavailable,

  /// M521 (AUTH-52) — 400 `INVITE_PHONE_MISMATCH` on `/auth/invite/accept`:
  /// the ticket's phone is not the invited one; no account is created.
  invitePhoneMismatch,

  /// M521 (AUTH-52) — 429 `INVITE_SMS_LIMIT` on invite create (per-inviter /
  /// per-salon / per-phone SMS caps, or the 409-probe budget).
  inviteSmsLimit,
}

/// Emitted when a provider role ([UserRole.independentMaster] or
/// [UserRole.salonOwner]) reaches the post-OTP profile save step without a
/// `cityId` in the registration draft.
///
/// This means the Step 3 address wizard data was lost (e.g. the draft was
/// cleared by a navigation edge case) after the user already filled it. The
/// account has been verified, but the PATCH /independent-masters/me (or
/// POST /salons) cannot run without a city. Surface this failure to the user
/// so they can go back and re-enter their address rather than silently
/// producing a verified account with no location in the DB.
///
/// Not thrown for [UserRole.client] — clients are allowed to skip Step 3.
final class ProviderMissingCityFailure extends Failure {
  const ProviderMissingCityFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).verificationErrProviderMissingCity;
}

/// Typed error codes returned by `POST /auth/verify-password-reset-otp`
/// (backend Phase A3) when the submitted OTP is rejected.
///
/// The backend deliberately reuses the SAME generic shapes as
/// `POST /auth/verify-email` (`{success:false, data:{code:"..."}}`) for
/// invalid, expired, exhausted, and locked-account states — no oracle. There
/// is no `ALREADY_VERIFIED` equivalent here (a password-reset OTP has no
/// "already verified" state), so this is a smaller enum than
/// [VerificationErrorCode] rather than a reuse of it — reusing it would let
/// [VerificationFailure.userMessage] surface email-verification-specific copy
/// ("Цей акаунт вже підтверджено...") in a password-reset context.
enum PasswordResetOtpErrorCode {
  /// Wrong OTP digits — also returned when the code was already consumed or
  /// the account cannot be resolved (the backend reuses this code to prevent
  /// enumeration).
  invalidCode,

  /// OTP older than the TTL.
  codeExpired;

  /// Decodes the backend wire string into [PasswordResetOtpErrorCode].
  ///
  /// Unknown values fall back to [invalidCode] so the user still sees a
  /// reasonable error message instead of crashing on an unrecognised future
  /// server enum.
  static PasswordResetOtpErrorCode fromWire(String? wire) {
    switch (wire) {
      case 'CODE_EXPIRED':
        return PasswordResetOtpErrorCode.codeExpired;
      case 'INVALID_CODE':
      default:
        return PasswordResetOtpErrorCode.invalidCode;
    }
  }
}

/// Emitted when `POST /auth/verify-password-reset-otp` returns 400 with a
/// typed `data.code` error envelope (backend Phase A3).
///
/// [code] is one of the [PasswordResetOtpErrorCode] variants and lets the
/// password-reset OTP screen surface the exact UA copy for each case (wrong
/// code vs. expired code) without re-parsing the response body.
final class PasswordResetOtpFailure extends Failure {
  const PasswordResetOtpFailure({required this.code, super.cause});

  /// The typed error code returned by the backend.
  final PasswordResetOtpErrorCode code;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    switch (code) {
      case PasswordResetOtpErrorCode.invalidCode:
        return l10n.resetOtpErrInvalidCode;
      case PasswordResetOtpErrorCode.codeExpired:
        return l10n.resetOtpErrCodeExpired;
    }
  }
}

/// Emitted when `POST /auth/reset-password` returns the backend's generic
/// 400 for an invalid, used, or expired reset token (backend Phase 11.3).
///
/// The backend deliberately returns a single, byte-identical generic 400
/// envelope (`{success:false, data:null, message:"Invalid or expired reset
/// token"}`) for all three cases so the endpoint cannot be used as a
/// token-probing oracle. There are therefore NO field errors and NO sub-code
/// to distinguish them — the [ErrorMapperInterceptor] maps the 400 to a
/// [ValidationFailure] with empty `fieldErrors`, and
/// [HttpAuthRepository.confirmPasswordReset] re-throws it as this dedicated
/// failure so the reset screen can render its "link invalid or expired"
/// state with a recovery CTA.
final class ResetTokenInvalidFailure extends Failure {
  const ResetTokenInvalidFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).resetErrTokenInvalid;
}

/// Emitted when any step of the password-reset journey returns **429** because
/// the backend's per-IP `AuthRateLimitFilter` bucket is exhausted.
///
/// Covers all three endpoints of the same journey. Each has its OWN bucket in
/// `RateLimitConfig`, and the budgets are NOT uniform:
///
/// | Endpoint                          | Capacity      | `Retry-After` |
/// |-----------------------------------|---------------|---------------|
/// | `/auth/forgot-password`           | 3 per 60 min  | 3600          |
/// | `/auth/reset-password`            | 10 per 60 min | 3600          |
/// | `/auth/verify-password-reset-otp` | 10 per 15 min | 900           |
///
/// The filter runs BEFORE the controller, so the anti-enumeration generic-200
/// contract of forgot-password does not apply: the body is the filter's own
/// `{"error":"Too many requests"}` — no `message`, no `errors`, no
/// `data.code`.
///
/// Deliberately carries NO `retryAfterSeconds`. Every window above — 3600 s,
/// and 900 s for the OTP step — is beyond `ErrorMapperInterceptor`'s 600 s UX
/// ceiling, so the extracted value would be `null` on every single occurrence
/// and a countdown could never render. A field that is structurally always
/// `null` is worse than no field — it invites a countdown branch that is dead
/// code.
///
/// The copy must NOT invite an IMMEDIATE retry: at these budgets the very next
/// tap is guaranteed to fail. Nor may it name a window — the three differ by
/// 4×, and telling an OTP-throttled user to wait an hour strands a legitimate
/// reset.
final class PasswordResetRateLimitedFailure extends Failure {
  const PasswordResetRateLimitedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).authResetErrRateLimited;
}

/// Emitted when `POST /api/v1/service-categories/requests` returns **409**
/// because the requested category already exists or is already pending review.
///
/// Surfaced to the suggestion dialog so it can show a friendly "this category
/// already exists" message instead of a generic server error.
final class CategoryAlreadyExistsFailure extends Failure {
  const CategoryAlreadyExistsFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).categoryRequestErrExists;
}

/// Emitted when `POST /api/v1/service-categories/requests` returns **429**
/// because the per-IP category-request rate limit (5/hr) is exhausted.
///
/// Surfaced to the suggestion dialog so it can show a "too many requests, try
/// later" message instead of a generic server error.
final class CategoryRequestThrottledFailure extends Failure {
  const CategoryRequestThrottledFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).categoryRequestErrThrottled;
}

/// Emitted when `POST /api/v1/support/contact` returns **503 Service
/// Unavailable** because the support channel is not configured on the backend
/// (e.g. the support inbox / forwarding address is unset).
///
/// Distinct from [ServerFailure] so the contact screen can show a specific
/// "support is temporarily unavailable, try later" message rather than the
/// generic server-error copy.
final class SupportChannelUnavailableFailure extends Failure {
  const SupportChannelUnavailableFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).contactSupportErrUnavailable;
}

/// Emitted when `POST /api/v1/support/contact` returns **413 Payload Too
/// Large** because the combined attachment size exceeded the 5 MB envelope the
/// backend enforces at the transport layer.
///
/// The client mirrors this limit (see [SupportLimits]) so a well-behaved client
/// never reaches the server with an over-budget payload — but a 413 is mapped
/// here as a backstop so the user still gets the right "attachments too large"
/// message instead of a generic server error.
final class SupportAttachmentTooLargeFailure extends Failure {
  const SupportAttachmentTooLargeFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).contactSupportErrTotalTooBig;
}

/// Emitted when `POST /api/v1/independent-masters/me/services/bulk` returns
/// **503 Service Unavailable**: another bulk service-setup for the same master
/// was in flight and held the per-master advisory lock past the backend's 3 s
/// ceiling (`beautica-backend` c5e420f bounds the wait with
/// `set_config('lock_timeout','3s')` and translates Postgres `55P03` to a 503
/// rather than pinning a Hikari connection for the full 20 s).
///
/// **Retryable, and nothing was written.** The batch is all-or-nothing, so a
/// timed-out attempt committed no services — a retry cannot duplicate anything.
/// The response body is deliberately generic (`message` is not machine-readable
/// and `data` is null), so this is decoded by STATUS CODE alone.
///
/// There is no `Retry-After` header; the UI offers a manual retry affordance
/// rather than auto-backing-off, and its copy must never read as "your services
/// were saved" — they were not.
///
/// Distinct from a plain [ServerFailure] with `statusCode: 503`, which carries
/// only the generic "server error" copy and no retry semantics.
final class BulkSetupBusyFailure extends Failure {
  const BulkSetupBusyFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).serviceSetupErrBusy;
}

/// Emitted when a service-catalogue WRITE returns HTTP **429 Too Many
/// Requests** — the backend's per-master service-write rate limits (bulk setup
/// 10/min; the single-write routes — create / update / deactivate / category
/// request / type suggestion — 60/min) are exhausted. Both buckets send an
/// integer `Retry-After` header.
///
/// Reachable in ordinary use, not just under abuse: the bulk-setup 503 branch
/// hands the master an explicit «Повторити» action, so re-tapping into the
/// 10/min bulk bucket is behaviour the UI actively invites. Before this type
/// existed a 429 fell through to `ServerFailure(statusCode: 429)` and rendered
/// the generic "server error, try again" copy — advice that is both wrong (the
/// server is healthy) and useless (an immediate retry fails again).
///
/// [retryAfterSeconds] is parsed from the `Retry-After` header; `null` when the
/// header is absent, unparsable, or above the UX ceiling, in which case
/// [userMessage] drops the countdown and says "wait a moment" instead.
///
/// **Never auto-retried.** [isTransientFailure] classifies it `true` (a limiter
/// really does clear on its own), but [beauticaProviderRetry] blocks the whole
/// 429 family via [isThrottleFailure] BEFORE consulting transience — an
/// automatic backoff answers "you are sending too much" by sending more, and
/// burns the budget the master's next deliberate attempt needs. The screen
/// likewise withholds its manual retry action for this failure: an action whose
/// implicit promise is "this will work now" is false by construction while the
/// bucket is still closed.
final class ServiceRateLimitedFailure extends Failure {
  const ServiceRateLimitedFailure({this.retryAfterSeconds, super.cause});

  /// Seconds until the next write is allowed, from the `Retry-After` header.
  /// `null` when absent / unparsable / over the UX ceiling — the UI then shows
  /// the wait-a-moment variant instead of a countdown.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    final seconds = retryAfterSeconds;
    if (seconds == null || seconds <= 0) {
      return l10n.serviceErrRateLimitedNoWait;
    }
    return l10n.serviceErrRateLimited(seconds);
  }
}

/// Emitted when one of the SALON BOARD's four read routes returns HTTP **429**
/// because the shared per-user 60/min budget (backend PR #130) is exhausted:
///
///   GET /bookings/salon/{salonId}
///   GET /bookings/salon/{salonId}?partition=HISTORY   («Архів», salon scope)
///   GET /bookings/salon/{salonId}/booked-days
///   GET /salons/{salonId}/masters/effective-schedule
///
/// ## Why this type had to exist
///
/// Before it, a board 429 fell all the way through `ErrorMapperInterceptor`'s
/// status chain to the terminal [UnknownFailure]. That was not merely an
/// imprecise label: the interceptor runs LAST in the production chain and
/// re-rejects with a `DioException` whose `error` IS the mapped failure, and
/// every repository mapper opens with `if (e.error is Failure) return e.error
/// as Failure;` — so each repository's own `badResponse → ServerFailure(429)`
/// arm is structurally unreachable on the wired chain. The `Retry-After` the
/// backend sends reached [Failure.cause] and nowhere else, so no screen could
/// render a cooldown and every retry affordance re-fired straight back into a
/// live limiter. Pinned end-to-end by
/// `test/core/network/salon_board_429_contract_test.dart`, which drives the
/// REAL `dioProvider` rather than a fabricated `DioException`.
///
/// [retryAfterSeconds] is parsed by the interceptor's own
/// `_extractRetryAfterSecondsNullable` — the same header-then-body resolver and
/// the same [kMaxUxCooldownSeconds] ceiling every other throttle in this file
/// uses. `null` means absent / unparsable / above the ceiling, and
/// [userMessage] then drops the countdown.
///
/// **Never auto-retried.** [isTransientFailure] answers `true` (a limiter does
/// clear on its own), and [beauticaProviderRetry] still refuses it because
/// [isThrottleFailure] is consulted FIRST — the invariant
/// `salon_board_429_contract_test.dart`'s group 1 pins alongside "never logs
/// out" and "never refreshes the token".
final class SalonBoardRateLimitedFailure extends Failure {
  const SalonBoardRateLimitedFailure({this.retryAfterSeconds, super.cause});

  /// Seconds until the board's next read is allowed, from `Retry-After`.
  /// `null` when absent / unparsable / over the UX ceiling — the UI then shows
  /// the wait-a-moment variant instead of a countdown.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    final seconds = retryAfterSeconds;
    if (seconds == null || seconds <= 0) {
      return l10n.boardErrRateLimitedNoWait;
    }
    return l10n.boardErrRateLimited(seconds);
  }
}

/// Emitted when any in-app notification-feed route (`GET /notifications`,
/// `GET /notifications/unread-count`, `PATCH /notifications/{id}/read`,
/// `PATCH /notifications/read-all`) returns HTTP **429** — the four routes
/// share one per-user 60/min bucket (backend phase 334).
///
/// [retryAfterSeconds] comes from
/// `ErrorMapperInterceptor.notificationsRetryAfterSeconds`: any positive
/// server value clamped to [1, 3600] (so the poller honours a long wait);
/// `null` means absent / unparsable / <= 0. [userMessage] renders a countdown
/// only up to [kMaxUxCooldownSeconds]; beyond it (or `null`) the UI shows the
/// wait-a-moment variant.
///
/// **Never auto-retried** — listed in `isThrottleFailure`.
final class NotificationsRateLimitedFailure extends Failure {
  const NotificationsRateLimitedFailure({this.retryAfterSeconds, super.cause});

  /// Seconds until the next feed call is allowed, from `Retry-After`.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    final seconds = retryAfterSeconds;
    if (seconds == null || seconds <= 0 || seconds > kMaxUxCooldownSeconds) {
      return l10n.notificationsErrRateLimitedNoWait;
    }
    return l10n.notificationsErrRateLimited(seconds);
  }
}

/// Emitted when the Phase 346 settlement autocomplete
/// (`GET /api/v1/settlements`) returns HTTP **429** — the per-IP 240/min
/// `AuthRateLimitFilter` bucket on that unauthenticated endpoint is exhausted.
///
/// Before this type a 429 there fell through to the terminal [UnknownFailure]:
/// the sheet showed a generic error with an immediate Retry, and every 400 ms
/// keystroke fired another request straight into the closed limiter (security
/// audit #4).
///
/// [retryAfterSeconds] comes from the interceptor's shared header-then-body
/// resolver with the [kMaxUxCooldownSeconds] ceiling; `null` means absent /
/// unparsable / over the ceiling, and the sheet then waits
/// `kSettlementThrottleFallback` instead. The sheet uses it to hold every
/// request (and hide Retry) until it elapses. After that, text typed meanwhile
/// is applied once and an unchanged query waits for the user's Retry — hence
/// the countdown-free «спробуйте ще раз за мить» copy.
///
/// **Never auto-retried** — a member of the [isThrottleFailure] family, which
/// [beauticaProviderRetry] consults before transience.
final class SettlementSearchRateLimitedFailure extends Failure {
  const SettlementSearchRateLimitedFailure({
    this.retryAfterSeconds,
    super.cause,
  });

  /// Seconds until the next settlement search is allowed, or `null`.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).settlementSearchErrRateLimited;
}

/// Emitted when a booking write returns HTTP **409 Conflict** because the
/// requested slot is no longer available.
///
/// Two call sites (Phase 14.0):
///   - `POST /bookings` — another client booked the same slot first (or the
///     master's schedule changed) between the client fetching available slots
///     and submitting the request.
///   - `PATCH /bookings/{id}/reschedule` — the requested new slot is taken, or
///     the booking is no longer in a reschedulable state (server-side race).
///
/// Generic on purpose — unlike [ServiceDuplicateFailure] or
/// [EmailAlreadyRegisteredFailure], this is not tied to one specific write; the
/// booking repository re-maps the interceptor's default
/// `ServerFailure(statusCode: 409)` to this type by checking
/// `e.response?.statusCode == 409` BEFORE deferring to `e.error is Failure`
/// (see `HttpBookingRepository._mapBookingWriteException`, mirroring the
/// re-map-by-status-code precedent in `service_repository.dart`).
final class ConflictFailure extends Failure {
  const ConflictFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(ctx).errConflict;
}

/// Emitted when `POST /appointments` returns HTTP **409** with the typed
/// `data.code == "DUPLICATE_SERVICE"` envelope (backend
/// `feat/multi-service-appointments`): the multi-service visit payload carried
/// the SAME `masterServiceId` more than once (or a conflicting service pairing
/// the backend rejects).
///
/// The MO-3 selection UI dedupes the chosen services up-front (a service can be
/// selected only once — the catalogue selection is a `Set` keyed by id), so a
/// well-behaved client never reaches the server with a duplicate. This failure
/// is the backstop for a stale/edge payload, mapped BEFORE the generic 409 →
/// [ConflictFailure] fallback in
/// `HttpAppointmentRepository._mapAppointmentWriteException` — mirroring the
/// `CLIENT_BOOKING_CONFLICT` / `BOOKING_ALREADY_ELAPSED` hand-decode precedent.
final class DuplicateServiceFailure extends Failure {
  const DuplicateServiceFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrDuplicateService;
}

/// Emitted when a service-catalog WRITE (create / update / bulk-create) returns
/// HTTP **409** with the typed `data.code == "DUPLICATE_SERVICE"` envelope: the
/// master tried to add a service that is already in their menu (same service
/// type / definition), or a DB unique-index race caught a concurrent add.
///
/// Distinct from the appointment-path [DuplicateServiceFailure] — that one is a
/// booking payload naming the same `masterServiceId` twice ("a service can't be
/// added twice" to ONE visit), which reads wrong for the catalogue's "already in
/// your menu" case. This failure carries the two nullable diagnostic fields the
/// backend returns:
///   - [serviceName]: the clashing service's display name. **Null on the bulk
///     path** (the bulk envelope omits it) — render the plain message then.
///   - [existingServiceDefId]: the id of the already-present service definition.
///     **Null when the DB unique-index race caught it** (no row id to report).
///
/// Expected backend envelope:
/// ```json
/// {
///   "success": false,
///   "data": {
///     "code": "DUPLICATE_SERVICE",
///     "serviceName": "Манікюр класичний" | null,
///     "existingServiceDefId": "3f2a1c1e-…" | null
///   },
///   "message": "This service already exists"
/// }
/// ```
/// The server-supplied top-level `message` is intentionally NEVER shown (it is
/// untranslated internal English copy) — [userMessage] returns the Ukrainian
/// catalogue-specific copy regardless of which fields are present.
///
/// Decoded by `HttpServiceRepository._mapServiceWriteException` (create / update)
/// and `_mapBulkCreateException` (bulk) — checked BEFORE deferring to any
/// [Failure] the [ErrorMapperInterceptor] may already have attached (it maps a
/// non-auth 409 to a generic [ServerFailure]), mirroring the
/// `CategoryAlreadyExistsFailure` precedent.
final class ServiceDuplicateFailure extends Failure {
  const ServiceDuplicateFailure({
    this.serviceName,
    this.existingServiceDefId,
    super.cause,
  });

  /// The clashing service's display name, exactly as returned by the backend
  /// (an untranslated catalogue value). Null on the bulk path.
  final String? serviceName;

  /// The id of the already-present service definition. Null when a DB
  /// unique-index race caught the duplicate (no persisted row id to report).
  final String? existingServiceDefId;

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).serviceErrDuplicate;
}

/// Emitted when a salon-target service UNASSIGN
/// (`DELETE /salons/{s}/masters/{m}/services/{serviceDefId}`, backend phase
/// 307) returns HTTP **409**: the master still has future **CONFIRMED**
/// bookings for this service, so the backend refuses the unassign before any
/// write happens.
///
/// **This `409` is the SHIPPING contract, not a placeholder** — backend phase
/// 307 D4, verbatim: the user deferred phase 308 (cascade-cancel) on
/// 2026-09-08. There is no scheduled follow-up that replaces this refusal; the
/// caller cancels the blocking bookings first, or waits for them to elapse.
///
/// Carries **no fields** (mobile phase 316 D3, deliberate): the 409 body is a
/// plain English `String` built by Java concatenation —
/// `"Master has " + futureConfirmedCount + " future confirmed booking(s)..."`
/// (`ServiceCatalogService.java:295-297`) — with no error code and no
/// structured count. Parsing a number out of that string would couple
/// Ukrainian UI copy to the exact wording of a Java string literal (a backend
/// copy edit breaks the app silently) and would surface an English fragment on
/// any parse miss. If the backend later returns a structured count, adding a
/// field here is additive and the copy can be upgraded then.
///
/// Decoded by `HttpServiceRepository._mapUnassignException` — checked BEFORE
/// deferring to any [Failure] the [ErrorMapperInterceptor] may already have
/// attached (a non-auth 409 there maps to a generic [ServerFailure], which
/// carries no distinguishing copy).
///
/// The dedicated blocked-delete dialog that renders this failure's copy is
/// mobile phase 319 — no ARB key is added by this failure; [userMessage]
/// reuses the existing generic validation copy as a placeholder.
final class ServiceUnassignBlockedFailure extends Failure {
  const ServiceUnassignBlockedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errValidation;
}

/// Emitted when a booking WRITE (create/reschedule) returns HTTP **409** with
/// the typed `data.code == "CLIENT_BOOKING_CONFLICT"` envelope (backend
/// commit f95d8fd): the authenticated CLIENT already has a PENDING/CONFIRMED
/// booking — with ANY master or salon, not just the one being booked — whose
/// `[startsAt, endsAt)` window overlaps the requested slot.
///
/// Distinct from the generic [ConflictFailure] (the MASTER's slot is taken by
/// someone else) — here the CLIENT would be double-booking themselves. Carries
/// enough of the clashing booking to name it in the UI: [conflictingBookingId],
/// [serviceName], [masterName], [startsAt], [endsAt].
///
/// Expected backend envelope:
/// ```json
/// {
///   "success": false,
///   "data": {
///     "code": "CLIENT_BOOKING_CONFLICT",
///     "conflictingBookingId": "3f2a1c1e-…",
///     "serviceName": "Манікюр класичний",
///     "masterName": "Олена Коваль",
///     "startsAt": "2026-07-15T14:00:00+03:00",
///     "endsAt": "2026-07-15T15:30:00+03:00"
///   },
///   "message": "Client already has an overlapping booking"
/// }
/// ```
/// The server-supplied top-level `message` is intentionally NEVER shown (it is
/// untranslated, internal English copy) — [userMessage] composes its own
/// Ukrainian sentence from the typed fields via [formatBookingWindow], the SAME
/// shared formatter the booking confirm/success screens already use for the
/// "Час" row, so the window reads identically everywhere in the app (never a
/// raw ISO string).
///
/// Decoded by `HttpBookingRepository._mapBookingWriteException` — checked
/// BEFORE the generic 409 → [ConflictFailure] fallback (mirrors the
/// `EMAIL_ALREADY_REGISTERED` / `CategoryAlreadyExistsFailure` precedent: the
/// status-code branch runs before deferring to any [Failure] the interceptor
/// may already have attached).
final class ClientBookingConflictFailure extends Failure {
  const ClientBookingConflictFailure({
    this.conflictingBookingId,
    this.serviceName,
    this.masterName,
    required this.startsAt,
    required this.endsAt,
    this.providerView = false,
    super.cause,
  });

  /// ADDITIVE (2026-11-14): `true` when the failure is shown to a PROVIDER
  /// rescheduling a client's booking — the clash is the CLIENT's, not the
  /// viewer's, so [userMessage] switches to the third-person
  /// `bookingErrClientConflictProvider` copy. Defaults to `false`, so every
  /// existing producer (the repository mappers) keeps the client wording.
  final bool providerView;

  /// This same failure, re-addressed to a PROVIDER viewer (see
  /// [providerView]). Every other field is carried over unchanged; the
  /// provider copy reads only the window.
  ClientBookingConflictFailure asProviderView() => ClientBookingConflictFailure(
    conflictingBookingId: conflictingBookingId,
    serviceName: serviceName,
    masterName: masterName,
    startsAt: startsAt,
    endsAt: endsAt,
    providerView: true,
    cause: cause,
  );

  /// Id of the client's own PENDING/CONFIRMED booking that clashes with the
  /// requested slot. Not navigated to anywhere yet — kept typed (rather than
  /// discarded) as the natural extension point for a future "View booking"
  /// deep link from the conflict dialog.
  ///
  /// [conflictingBookingId], [serviceName] and [masterName] are NULLABLE
  /// (security HIGH, 2026-11-14): the backend omits all three for a
  /// PROVIDER-initiated request — they describe the client's booking with
  /// ANOTHER provider and must never reach this one. Only the window
  /// ([startsAt]/[endsAt]) is guaranteed.
  final String? conflictingBookingId;

  /// The clashing booking's service name, exactly as returned by the backend
  /// (an untranslated catalogue/user value, not an l10n key). `null` on a
  /// provider-initiated request — see [conflictingBookingId].
  final String? serviceName;

  /// The clashing booking's master (or salon-master) display name. `null` on
  /// a provider-initiated request — see [conflictingBookingId].
  final String? masterName;

  /// The clashing booking's window start.
  final DateTime startsAt;

  /// The clashing booking's window end.
  final DateTime endsAt;

  @override
  String userMessage(BuildContext ctx) {
    final l10n = AppLocalizations.of(ctx);
    final String window = formatBookingWindow(
      startsAt,
      endsAt,
      now: clockNow(ctx),
    );
    // PROVIDER copy is window-only BY CONSTRUCTION — it never reads
    // [serviceName]/[masterName], even when a stale backend still sends them.
    if (providerView) return l10n.bookingErrClientConflictProvider(window);
    final String? service = serviceName;
    final String? master = masterName;
    // Client voice needs both names; an envelope without them (only ever a
    // provider-initiated request) degrades to the generic conflict copy
    // rather than rendering empty slots.
    if (service == null || master == null) return l10n.errConflict;
    return l10n.bookingErrClientConflict(service, master, window);
  }
}

/// Emitted when `PATCH /bookings/{id}/reschedule` or `PATCH /bookings/{id}/cancel`
/// returns HTTP **409** with the typed `data.code == "BOOKING_ALREADY_ELAPSED"`
/// envelope (backend commit 952e441): the booking's `endsAt` is already before
/// the SERVER clock, so it can no longer be rescheduled or cancelled — the visit
/// window has passed.
///
/// The guard is SERVER-authoritative: a client device-clock rollback cannot
/// bypass it. The mobile UI already flips an elapsed CONFIRMED booking to
/// read-only (see `BookingDisplayX.isPast`), so this failure is the defensive
/// backstop for a stale screen or a rolled-back clock that let the tap through
/// anyway — the screen catches it, shows [userMessage], and refetches the
/// booking so it re-renders read-only.
///
/// Decoded by `HttpBookingRepository` (both the write mapper
/// `_mapBookingWriteException` for reschedule and the cancel mapper) — the
/// `data.code` check runs BEFORE the generic 409 → [ConflictFailure] /
/// [ClientBookingConflictFailure] fallbacks, mirroring the
/// `CLIENT_BOOKING_CONFLICT` precedent.
final class BookingAlreadyElapsedFailure extends Failure {
  const BookingAlreadyElapsedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrorAlreadyElapsed;
}

/// Phase 431 (backend PR #176) — a PROVIDER reschedule of a GUEST booking /
/// visit item returned HTTP **409** with `data.code ==
/// "RESCHEDULE_LIMIT_REACHED"`: the per-booking 24 h reschedule budget is
/// spent. Applies to `PATCH /bookings/{id}/reschedule` and
/// `PATCH /appointments/{id}/services/{bookingId}/reschedule`. The confirm
/// screen opens a blocking «Зверніться в підтримку» dialog instead of the
/// inline banner; the booking is unchanged. Not retryable — an identical
/// request meets the identical limit.
///
/// Decoded by [isRescheduleLimitReached], checked in both reschedule mappers
/// BEFORE the other 409 arms.
final class RescheduleLimitReachedFailure extends Failure {
  const RescheduleLimitReachedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrRescheduleLimitReached;
}

/// The backend's `data.code` for [RescheduleLimitReachedFailure].
const String kRescheduleLimitReachedCode = 'RESCHEDULE_LIMIT_REACHED';

/// `true` when [body] is the phase-431
/// `{ "data": { "code": "RESCHEDULE_LIMIT_REACHED" } }` envelope. Hand-decoded
/// like `BOOKING_UNAVAILABLE` — the code is not in the generated client.
bool isRescheduleLimitReached(Object? body) {
  if (body is! Map<String, dynamic>) return false;
  final Object? data = body['data'];
  if (data is! Map<String, dynamic>) return false;
  return data['code'] == kRescheduleLimitReachedCode;
}

/// Phase 425 (backend 398 D3) — a client booking create returned HTTP **409**
/// with `data.code == "BOOKING_UNAVAILABLE"`: the provider has blocked this
/// client. The body is deliberately neutral («Запис до цього майстра/салону
/// зараз недоступний») and never mentions a block; [serverMessage] is that
/// backend `message`, shown as-is (it picks master vs salon wording). Falls
/// back to the localized copy when absent. Not retryable — an identical
/// request meets the identical block.
///
/// Decoded by `HttpBookingRepository._mapBookingWriteException` and
/// `HttpAppointmentRepository._mapAppointmentWriteException` BEFORE every
/// other 409 arm; any other 409 keeps today's mapping.
final class BookingUnavailableFailure extends Failure {
  const BookingUnavailableFailure({this.serverMessage, super.cause});

  /// The backend's localized `message`, or `null`.
  final String? serverMessage;

  @override
  String userMessage(BuildContext ctx) {
    final String? message = serverMessage?.trim();
    if (message != null && message.isNotEmpty) return message;
    return AppLocalizations.of(ctx).bookingErrUnavailable;
  }
}

/// Phase 425 (backend 397) — `POST /api/v1/blocks` or
/// `DELETE /api/v1/blocks/{id}` returned HTTP **429**: the caller's per-user
/// block-write budget (shared by POST and DELETE) is exhausted. Shows its own
/// «Забагато змін блокувань» copy instead of the generic server error.
///
/// **Never auto-retried** — a member of the [isThrottleFailure] family.
final class ClientBlockRateLimitedFailure extends Failure {
  const ClientBlockRateLimitedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).clientBlockErrRateLimited;
}

/// Decodes a backend 398 `BOOKING_UNAVAILABLE` 409 body
/// (`{ "data": { "code": "BOOKING_UNAVAILABLE" }, "message": "…" }`) into a
/// [BookingUnavailableFailure], or `null` for any other body. Hand-decoded
/// like `CLIENT_BOOKING_CONFLICT` — the code is not in the generated client.
BookingUnavailableFailure? decodeBookingUnavailable(
  Object? body, {
  Object? cause,
}) {
  if (body is! Map<String, dynamic>) return null;
  final Object? data = body['data'];
  if (data is! Map<String, dynamic>) return null;
  if (data['code'] != 'BOOKING_UNAVAILABLE') return null;
  final Object? message = body['message'];
  return BookingUnavailableFailure(
    serverMessage: message is String ? message : null,
    cause: cause,
  );
}

/// Emitted when `PATCH /bookings/{id}/decline` returns HTTP **409**.
///
/// Historically the backend's Phase 27.1 `BookingTemporalGuard
/// .assertFutureForProviderCancel` guard rejected a decline once a booking's
/// `startsAt` was no longer strictly in the future — a since-reversed
/// decision (the backend now allows a provider to decline a CONFIRMED
/// booking at ANY time, elapsed or not, so a client no-show is recorded as a
/// decline with a free-text reason rather than a separate status). This
/// failure is kept as a defensive backstop only: some OTHER 409 shape on this
/// endpoint is still plausible (e.g. a concurrent status change), and this is
/// the generic "decline was rejected" fallback for it.
///
/// **Decode note — unlike [BookingAlreadyElapsedFailure]:** the backend's
/// `BookingTemporalGuard`-family guards throw a plain
/// `BusinessException(CONFLICT, "...")` with no typed `data.code` envelope
/// (see `GlobalExceptionHandler.handleBusiness`, which genericises every
/// CONFLICT body to `{"data": null}`), unlike the `BookingElapsedException` /
/// `BOOKING_ALREADY_ELAPSED` shape [BookingAlreadyElapsedFailure] decodes.
/// `HttpBookingRepository.declineBooking` therefore maps EVERY 409 from this
/// endpoint to this failure directly, by CALL SITE rather than by body
/// content — there is nothing else a decline 409 could mean.
///
/// The mobile UI now offers «Скасувати» (decline) on a CONFIRMED provider
/// booking regardless of [BookingDisplayX.hasStarted], so this failure is
/// not expected to fire in normal operation — the screen still catches it,
/// shows [userMessage], and refetches the booking so the footer re-renders
/// correctly, as defense-in-depth against an unforeseen server-side
/// rejection.
final class ProviderDeclineWindowClosedFailure extends Failure {
  const ProviderDeclineWindowClosedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrorProviderDeclineWindowClosed;
}

/// Emitted when `PATCH /bookings/{id}/complete` returns HTTP **409** — the
/// backend's Phase 27.1 `BookingTemporalGuard.assertElapsedForComplete`
/// guard: the booking's `startsAt` is still in the future (`now < startsAt`),
/// so a PROVIDER may not mark it COMPLETED yet.
///
/// Same decode note as [ProviderDeclineWindowClosedFailure] — the guard's
/// `BusinessException` carries no typed `data.code`, so
/// `HttpBookingRepository.completeBooking` maps every 409 from this endpoint
/// to this failure by call site. Defensive backstop for a stale screen /
/// rolled-back clock, mirroring that failure's doc.
final class ProviderCompleteNotStartedFailure extends Failure {
  const ProviderCompleteNotStartedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrorProviderCompleteNotStarted;
}

/// Emitted when `POST /bookings` or `PATCH /bookings/{id}/reschedule` returns
/// HTTP **429** — the per-user booking-write rate limit (5 requests / 10 s,
/// backend commit f95d8fd) is exhausted.
///
/// Decoded by `HttpBookingRepository._mapBookingWriteException` — checked
/// BEFORE deferring to any [Failure] the interceptor already attached (the
/// interceptor has no booking-specific 429 case and would otherwise surface an
/// [UnknownFailure]), mirroring the `CategoryRequestThrottledFailure`
/// precedent in `service_repository.dart`.
final class BookingRateLimitedFailure extends Failure {
  const BookingRateLimitedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrRateLimited;
}

/// Emitted when `POST /api/v1/masters/{masterId}/bookings` returns HTTP
/// **403 Forbidden** (backend Phase 22.4, amendment A6 —
/// `docs/backend-phases/phase-171-22.4-staff-booking-endpoint-and-authz.md`).
///
/// The backend's `@authz.canBookForMaster` predicate DELIBERATELY collapses
/// every "you may not book this master" reason into this ONE status:
///   - the caller is a salon owner/admin whose managed salon does not
///     contain [masterId]'s master;
///   - the caller is an `INDEPENDENT_MASTER` and [masterId] is not their own
///     profile;
///   - the caller is a `SALON_MASTER` (read-only calendar — never permitted);
///   - **`masterId` does not exist, or resolves to an inactive master** — a
///     probe defence: distinguishing "unknown master" from "not yours" via a
///     404 would let a caller enumerate valid master ids by status code
///     alone, so the backend answers 403 either way.
///
/// [userMessage] therefore NEVER says anything resembling "майстра не
/// знайдено" ("master not found") — that would leak exactly the distinction
/// the backend deliberately hides. Do not add a variant that does.
final class MasterBookingNotPermittedFailure extends Failure {
  const MasterBookingNotPermittedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).bookingErrMasterNotPermitted;
}

/// Emitted when `POST /api/v1/masters/{masterId}/bookings` returns HTTP
/// **409 Conflict** (mobile Phase 256 — backend Phase 258 D5).
///
/// The backend deliberately carries NO idempotency key on this write: a
/// resubmitted identical request plans the identical booking chain over the
/// identical `[firstStart, lastEnd)` span, so the whole-visit overlap check
/// plus the `no_overlapping_bookings` GIST EXCLUDE make a duplicate visit
/// **impossible to persist** — a resubmit 409s instead of creating a second
/// row. On THIS endpoint's create path, that means a 409 reads as "this
/// exact visit is already on the calendar" far more often than "someone else
/// just took the slot": the two cases share one status and one body (the app
/// cannot distinguish them), but the wizard's own submit path only ever
/// re-POSTs the SAME payload (a double-tap, or a retry after a timeout), so
/// [userMessage] is worded for the common case — "already created" — rather
/// than the generic slot-unavailable copy [ConflictFailure] carries. Either
/// way the message is RECOVERABLE: the confirm step's snack offers an
/// «Оновити» action that returns to `dateTime` and re-fetches, so a genuine
/// collision (the rarer case) self-corrects in one tap.
///
/// Mapped BEFORE the generic 409/422 → [ConflictFailure] fallback in
/// `HttpBookingRepository._mapMasterBookingWriteException` — a 422 on this
/// endpoint (outside working hours, day-off, past time, service not offered)
/// stays [ConflictFailure]; only the bare 409 status maps here.
final class MasterBookingDuplicateFailure extends Failure {
  const MasterBookingDuplicateFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errMasterBookingDuplicate;
}

/// Emitted when `POST /reviews` returns HTTP **409 Conflict** because the
/// authenticated client has ALREADY left a review for this booking (Phase
/// 14.6). The booking's server-computed `canReview` flag normally hides the
/// entry point, so this is the backstop for a stale screen or a stale
/// `/bookings/{id}/review` deep link opened after a review was already left.
///
/// Decoded by `HttpBookingRepository._mapReviewException` — the 409 status
/// check runs before deferring to any [Failure] the interceptor may have
/// attached (mirrors the re-map-by-status-code precedent in
/// `service_repository.dart`).
final class ReviewAlreadyExistsFailure extends Failure {
  const ReviewAlreadyExistsFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).reviewErrAlreadyReviewed;
}

/// Emitted when `POST /reviews` is rejected because the booking is not
/// reviewable by this client (Phase 14.6): HTTP **403** (the booking is not
/// owned by the authenticated client) or a **4xx** (e.g. the booking is not in
/// the `COMPLETED` state the backend requires). Both collapse to one friendly
/// "this booking can't be reviewed" message — the client never needs to
/// distinguish the two, and the `canReview` gate already prevents the happy
/// path from reaching either.
///
/// Decoded by `HttpBookingRepository._mapReviewException` before deferring to
/// the shared `_mapDioException`.
final class ReviewNotAllowedFailure extends Failure {
  const ReviewNotAllowedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).reviewErrNotAllowed;
}

/// Emitted when `POST /client-reviews` returns HTTP **409 Conflict** because
/// the authenticated PROVIDER has ALREADY left feedback about this booking's
/// client (track 7.x Wave B — «ВІДГУК ПРО КЛІЄНТА», backend `POST
/// /client-reviews`).
///
/// Unlike [ReviewAlreadyExistsFailure] (the CLIENT→MASTER direction), there is
/// currently NO server-computed canReview-equivalent flag on
/// `BookingDetailResponse` for the PROVIDER side — `BookingDetailScreen`
/// offers the «Залишити відгук про клієнта» entry CTA on every COMPLETED
/// provider booking, with no client-side way to know in advance whether
/// feedback was already left. This failure is therefore the ONLY signal of a
/// duplicate submit; `LeaveClientFeedbackScreen` surfaces it by swapping the
/// form for the same not-reviewable info state the CLIENT flow shows on a
/// stale deep link, rather than a silent no-op or a raw error.
///
/// Decoded by `HttpClientReviewRepository._mapClientReviewException` — the 409
/// status check runs before deferring to any [Failure] the interceptor may
/// have attached, mirroring the [ReviewAlreadyExistsFailure] precedent.
final class ClientReviewAlreadyExistsFailure extends Failure {
  const ClientReviewAlreadyExistsFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).clientReviewErrAlreadyReviewed;
}

/// Emitted when `POST /client-reviews` is rejected because the booking is not
/// eligible for provider feedback (track 7.x Wave B): HTTP **403** (not the
/// booking's provider), or any other **4xx** — e.g. the booking is not
/// COMPLETED, or it is a guest/LINK booking with no registered client account
/// to rate ([BookingDisplayX.isGuestBooking]). Both collapse into one friendly
/// message; the provider never needs to distinguish the two.
///
/// Decoded by `HttpClientReviewRepository._mapClientReviewException` before
/// deferring to the shared `_mapDioException`, mirroring
/// [ReviewNotAllowedFailure].
final class ClientReviewNotAllowedFailure extends Failure {
  const ClientReviewNotAllowedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).clientReviewErrNotAllowed;
}

/// Emitted when `PUT /masters/{id}/overrides/{date}` returns HTTP **429**
/// (2026-07-26 booking-conflict design). Two independent server-side buckets
/// share this status: the flat per-actor write-rate limit (50 requests/60s)
/// and the aggregate per-actor decline budget (1500 bookings/hour) — the
/// mobile client does not need to distinguish which one tripped, only show a
/// friendly throttle message with whatever `Retry-After` the server sent.
///
/// Decoded by `HttpScheduleRepository._logAndMapOverrideWrite` — the status
/// check runs BEFORE deferring to any [Failure] the [ErrorMapperInterceptor]
/// may have attached (that interceptor has no schedule-override-specific 429
/// case), mirroring the [BookingRateLimitedFailure] / [ResendThrottledFailure]
/// precedents.
final class ScheduleOverrideRateLimitedFailure extends Failure {
  const ScheduleOverrideRateLimitedFailure({
    required this.retryAfterSeconds,
    super.cause,
  });

  /// Seconds until the next write is allowed, parsed from the server's
  /// `Retry-After` header. `null` when the header was absent or unparsable —
  /// the UI then shows a static "try later" message instead of a countdown.
  final int? retryAfterSeconds;

  @override
  String userMessage(BuildContext ctx) {
    final seconds = retryAfterSeconds;
    if (seconds == null) {
      return AppLocalizations.of(ctx).cooldownTryLater;
    }
    return AppLocalizations.of(ctx).scheduleOverrideErrRateLimited(seconds);
  }
}

/// Emitted by [OverridesNotifier.putSpan] (`lib/features/schedule/presentation
/// /overrides_notifier.dart`) when a multi-day override span — expanded
/// client-side into one `PUT /overrides/{date}` per date — has one or more
/// per-date writes fail while the rest succeed.
///
/// Replaces an earlier stopgap that stuffed a hand-built, hardcoded-English
/// sentence (`'Failed to save override for: $iso'`) into
/// [ValidationFailure.serverMessage] — a field documented as carrying the
/// backend's own envelope text, not client-authored diagnostics, and never
/// safe to route to a generic/live-narrated surface untranslated
/// (mobile-security finding, 2026-08). [failedDates] keeps the same
/// information in structured, typed form: [userMessage] reports only the
/// COUNT (always safe, always localized), while the exact dates stay
/// available on the failure object for a future "retry failed dates" or
/// detail-list affordance — nothing is actually lost, just no longer smuggled
/// through a text field meant for something else.
final class OverrideSpanPartialFailure extends Failure {
  const OverrideSpanPartialFailure({required this.failedDates, super.cause});

  /// The dates whose per-date `PUT /overrides/{date}` write failed. Never
  /// empty — the notifier only throws this when at least one date failed.
  final List<DateTime> failedDates;

  @override
  String userMessage(BuildContext ctx) => AppLocalizations.of(
    ctx,
  ).scheduleOverrideSpanPartialFailure(failedDates.length);
}

/// Emitted when `DELETE /api/v1/users/me` returns HTTP **422** because the
/// authenticated CLIENT has more than 50 upcoming bookings — the backend
/// requires cancelling some first before the account can be deleted.
///
/// [serverMessage] carries the backend's own Ukrainian copy (already
/// extracted onto the interceptor's [ValidationFailure.serverMessage] and
/// truncated to 200 chars) — unlike most [ValidationFailure] call sites,
/// this ONE is shown verbatim by design: the backend authors real,
/// user-facing Ukrainian text for this specific business rule, not a
/// generic/technical validation message. Falls back to a localized generic
/// message only if the body was malformed and carried no usable text, so a
/// user never sees a dead end.
///
/// Decoded by `HttpUserRepository._mapDeleteAccountException` — the 422
/// status check runs BEFORE deferring to the [ValidationFailure] the
/// [ErrorMapperInterceptor] already attached, reading its [serverMessage]
/// straight through rather than re-parsing the response body.
final class AccountDeleteBookingLimitFailure extends Failure {
  const AccountDeleteBookingLimitFailure({this.serverMessage, super.cause});

  /// The backend's own Ukrainian message telling the client to cancel some
  /// upcoming bookings first. `null`/blank only on a malformed body.
  final String? serverMessage;

  @override
  String userMessage(BuildContext ctx) {
    final message = serverMessage?.trim();
    if (message != null && message.isNotEmpty) return message;
    return AppLocalizations.of(ctx).accountDeleteErrTooManyBookings;
  }
}

/// Emitted when `DELETE /api/v1/users/me` returns HTTP **429** — the
/// per-account delete-account rate limit (3 attempts/hour) is exhausted.
///
/// Decoded by `HttpUserRepository._mapDeleteAccountException` — checked
/// BEFORE deferring to any [Failure] the [ErrorMapperInterceptor] already
/// attached (that interceptor has no delete-account-specific 429 case and
/// would otherwise surface a generic [UnknownFailure]), mirroring the
/// [CategoryRequestThrottledFailure] / [BookingRateLimitedFailure]
/// precedents.
final class AccountDeleteRateLimitedFailure extends Failure {
  const AccountDeleteRateLimitedFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).accountDeleteErrRateLimited;
}

/// The typed `data.code` the backend (B488) puts on the 409 a SALON_OWNER
/// gets from `DELETE /api/v1/users/me` while any of their salons is active.
const String kOwnerHasActiveSalonsCode = 'OWNER_HAS_ACTIVE_SALONS';

/// Phase 489 — `DELETE /api/v1/users/me` returned HTTP **409** with
/// `data.code == "OWNER_HAS_ACTIVE_SALONS"`: the owner still has an active
/// salon (SUP-11). Decoded by `HttpUserRepository._mapDeleteAccountException`;
/// every other 409 on that endpoint keeps its previous mapping. The account
/// settings page reacts by reloading the owner's salon list, which hides the
/// «Видалити акаунт» row again. Deterministic — never retried.
final class AccountDeleteOwnerHasActiveSalonsFailure extends Failure {
  const AccountDeleteOwnerHasActiveSalonsFailure({super.cause});

  @override
  String userMessage(BuildContext ctx) =>
      AppLocalizations.of(ctx).errOwnerHasActiveSalons;
}

/// `true` when [body] is the `OWNER_HAS_ACTIVE_SALONS` 409 envelope
/// (`{ "data": { "code": "OWNER_HAS_ACTIVE_SALONS" }, … }`). Hand-decoded
/// like [decodeBookingUnavailable] — the code is not in the generated client.
bool isOwnerHasActiveSalonsBody(Object? body) {
  if (body is! Map<String, dynamic>) return false;
  final Object? data = body['data'];
  return data is Map<String, dynamic> &&
      data['code'] == kOwnerHasActiveSalonsCode;
}
