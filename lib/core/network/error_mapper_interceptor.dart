// Phase 2.2 — Error mapper interceptor.
//
// Converts Dio-level exceptions into typed [Failure] subclasses from
// `core/errors/failures.dart`. After this interceptor, callers in the
// repository layer only ever receive typed [Failure]s — never raw
// [DioException]s.
//
// Mapping rules:
//   any DioException carrying a 2xx response
//                                         → ResponseUnusableFailure
//   connectionTimeout | connectionError | sendTimeout
//                                         → NetworkFailure(mayHaveReachedServer: false)
//   receiveTimeout    → NetworkFailure(mayHaveReachedServer: true)
//   HTTP 429 on a salon-board read route
//                                         → SalonBoardRateLimitedFailure
//   HTTP 429 on /notifications*
//                                         → NotificationsRateLimitedFailure
//   HTTP 401          → UnauthorizedFailure
//   HTTP 404          → NotFoundFailure
//   HTTP 409          → ServerFailure(statusCode: 409)
//   HTTP 400          → ValidationFailure (field errors extracted from body)
//   HTTP 500–599      → ServerFailure(statusCode: ...)
//   anything else     → UnknownFailure(cause: err)
//
// The interceptor re-rejects with a new [DioException] wrapping the [Failure]
// as its `error` field. Repositories extract it with:
//   `(e.error is Failure) ? e.error as Failure : UnknownFailure(cause: e)`

import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../errors/failures.dart';

/// The one [DioException] → [Failure] mapping, pure: used by
/// [ErrorMapperInterceptor] and by callers on an interceptor-free Dio.
Failure mapDioError(DioException err) => ErrorMapperInterceptor._mapError(err);

/// Dio interceptor that maps [DioException] → typed [Failure].
///
/// Must be the last interceptor in the chain (after LoggingInterceptor,
/// before nothing) so that logging sees the raw error before it is wrapped.
final class ErrorMapperInterceptor extends Interceptor {
  /// [onPhoneNotVerified] — M517 (AUTH-D12): called once per 409
  /// `PHONE_NOT_VERIFIED` (the server phone gate refused a write). The app
  /// wires it to a session refresh so the router shows the blocking add-phone
  /// step over whatever screen is open. `null` (every test stack) = no hook.
  ErrorMapperInterceptor({this.onPhoneNotVerified});

  final void Function()? onPhoneNotVerified;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final failure = mapDioError(err);
    if (failure is PhoneNotVerifiedFailure) onPhoneNotVerified?.call();

    // A deliberate cancellation is not worth a WARNING line (security L1) —
    // see the same skip in `LoggingInterceptor.onError`.
    if (kDebugMode && err.type != DioExceptionType.cancel) {
      log(
        'Mapped ${err.type} / ${err.response?.statusCode} → ${failure.runtimeType}',
        name: 'network.error',
        level: 900, // WARNING
        // Sanitized: raw DioException is intentionally NOT passed — its
        // toString() can include response.data which for /auth/verify-email
        // carries OTP + email (mobile-security MS-LOG-01).
        error: '${err.type} ${err.response?.statusCode}',
      );
    }

    handler.reject(
      DioException(
        requestOptions: err.requestOptions,
        response: err.response,
        type: err.type,
        error: failure,
        message: err.message,
        stackTrace: err.stackTrace,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mapping logic
  // ---------------------------------------------------------------------------

  static Failure _mapError(DioException err) {
    // Invite-accept post-success design (2026-09-01): a 2xx response
    // attached to a DioException means Dio's response transformer (or a
    // downstream mapper) threw AFTER the server already answered success —
    // typically surfaced as DioExceptionType.unknown. The request DID take
    // effect; only the client-side parse failed. Must be checked before the
    // transport-error switch below and before the status-code chain so it
    // wins over both.
    final sc = err.response?.statusCode;
    if (sc != null && sc >= 200 && sc < 300) {
      return ResponseUnusableFailure(cause: err);
    }

    // Network-level errors (no HTTP response).
    switch (err.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.sendTimeout:
        // The request never completed — retry is genuinely safe, and an
        // offline user must keep seeing plain errNetwork copy, never "your
        // account may exist" (invite-accept post-success design, 2026-09-01).
        return NetworkFailure(cause: err);
      case DioExceptionType.receiveTimeout:
        // The request body was fully SENT before the client gave up waiting
        // for a response — the server may have processed it.
        return NetworkFailure(cause: err, mayHaveReachedServer: true);
      default:
        break;
    }

    // HTTP response errors.
    final statusCode = err.response?.statusCode;
    final path = err.requestOptions.path;
    if (statusCode != null) {
      // The envelope's `data.code`, read ONCE for every arm below.
      final String? dataCode = _dataCode(err);
      // M515 (AUTH-41 / AUTH-54) — phone-first identity + App Check codes.
      // Checked FIRST so a typed `data.code` wins over the generic 400 / 403 /
      // 409 / 429 / 503 arms below. A 403 APP_CHECK_FAILED is a typed failure
      // like any other: RefreshInterceptor acts on 401 only, so it never
      // refreshes or logs out on it.
      final PhoneIdentityFailure? identity = _phoneIdentityFailure(
        err,
        statusCode,
        path,
        dataCode,
      );
      if (identity != null) return identity;

      // Phase 676 (D10) — social sign-in: keyed on the body code (any path) so
      // the 401 SOCIAL_TOKEN_INVALID never degrades to a generic
      // UnauthorizedFailure, plus a bare 429 on a `/auth/social/*` route.
      final SocialAuthFailure? social = _socialAuthFailure(
        err,
        statusCode,
        path,
        dataCode,
      );
      if (social != null) return social;

      // M517 (AUTH-D19 / AUTH-45) — keyed on the body code (any path): a
      // wrong current password on the phone-change / email verify step, and
      // the server phone gate. Checked before the generic 400 / 409 arms.
      if (statusCode == 400 && dataCode == 'CURRENT_PASSWORD_INVALID') {
        return CurrentPasswordInvalidFailure(cause: err);
      }
      if (statusCode == 409 && dataCode == 'PHONE_NOT_VERIFIED') {
        return PhoneNotVerifiedFailure(cause: err);
      }

      // Phase 2.11 — verify-email typed errors (backend Phase 1.5).
      // The backend returns 400 with envelope {success:false, data:{code:"..."}}
      // for INVALID_CODE / CODE_EXPIRED / ALREADY_VERIFIED. Surface as a
      // VerificationFailure so the screen can render the right UA copy.
      // Must be checked BEFORE the generic 400/422 → ValidationFailure branch
      // so the typed-code envelope wins over the field-errors fallback.
      // Suffix match (not equality) so the mapping is immune to any
      // AppConfig.baseUrl `/api/v1` prefix drift or generated-path change —
      // an exact-literal match silently misses and degrades the typed
      // VerificationFailure to a generic ValidationFailure (silent-submit bug).
      // M517 (AUTH-50) — the notifications-email verify step reuses the
      // same `INVALID_CODE` / `CODE_EXPIRED` envelope.
      if (statusCode == 400 &&
          (path.endsWith('/auth/verify-email') ||
              path.endsWith(_kNotificationEmailVerifyPath))) {
        final code = _extractVerificationCode(err);
        if (code != null) {
          return VerificationFailure(code: code, cause: err);
        }
      }

      // Phase 2.11 — resend-verification 429 throttle (backend Phase 1.6).
      // Envelope: {success:false, message:"...", data:{retryAfterSeconds:42}}.
      // Suffix match (see verify-email above) — immune to baseUrl prefix drift.
      if (statusCode == 429 &&
          (path.endsWith('/auth/resend-verification') ||
              path.endsWith(_kNotificationEmailRequestPath))) {
        return ResendThrottledFailure(
          retryAfterSeconds: _extractRetryAfterSecondsNullable(err),
          cause: err,
        );
      }

      // Backend Phase A3 — verify-password-reset-otp typed errors. The
      // backend deliberately reuses the same generic 400 shape as
      // /auth/verify-email ({success:false, data:{code:"..."}}) for invalid /
      // expired / exhausted / locked-account states — no oracle. Surface as
      // a dedicated PasswordResetOtpFailure (NOT VerificationFailure) so the
      // password-reset OTP screen never shows email-verification-specific
      // copy ("account already verified") in this context.
      if (statusCode == 400 &&
          path.endsWith('/auth/verify-password-reset-otp')) {
        final code = _extractPasswordResetOtpCode(err);
        if (code != null) {
          return PasswordResetOtpFailure(code: code, cause: err);
        }
      }

      // Backend Phase A3 — authenticated change-password OTP resend cooldown.
      // This authenticated entry point throws the same
      // ResendThrottledException shape as /auth/resend-verification:
      // {success:false, message:"...", data:{retryAfterSeconds:N}}, i.e. a
      // per-ACCOUNT cooldown raised by the controller.
      //
      // Contrast with the password-reset branch below, which is a different
      // mechanism entirely (per-IP servlet filter, no envelope) — see there.
      if (statusCode == 429 &&
          path.endsWith('/users/me/change-password/request-otp')) {
        return ResendThrottledFailure(
          retryAfterSeconds: _extractRetryAfterSecondsNullable(err),
          cause: err,
        );
      }

      // Password-reset journey 429 — per-IP `AuthRateLimitFilter`
      // (`RateLimitConfig.java`). The three endpoints below have SEPARATE
      // buckets, and the budgets are NOT uniform:
      //
      //   /auth/forgot-password            3 per 60 min, Retry-After 3600
      //   /auth/reset-password            10 per 60 min, Retry-After 3600
      //   /auth/verify-password-reset-otp 10 per 15 min, Retry-After  900
      //
      // (Do not paraphrase this as "3/hour on all three" — that was the
      // original comment, it was wrong for two of the three, and copy is
      // deliberately window-agnostic because of it.)
      //
      // CORRECTION (this was previously believed not to happen, and that
      // belief is why this branch did not exist): /auth/forgot-password's
      // anti-enumeration contract — always a generic 200 — is a property of
      // the CONTROLLER. The rate-limit filter sits in front of it and never
      // reaches the controller, so it DOES answer 429, with
      // `Retry-After: 3600` and the filter's own bare body
      // `{"error":"Too many requests"}` — no `message`, no `errors`, no
      // `data.code`. Without this branch the response fell all the way to the
      // terminal UnknownFailure and the user was told «Спробуйте ще раз»,
      // which at 3/hour is the one action that cannot work.
      //
      // All three steps of the journey are covered: the buckets are separate
      // but the hole was identical, and gating only the first step leaves the
      // user hitting the same wall two taps later.
      //
      // Note the failure carries no retry-after: every window above (3600 s,
      // and 900 s for the OTP step) is beyond
      // [_extractRetryAfterSecondsNullable]'s 600 s UX ceiling, so the value
      // would be `null` every time (see PasswordResetRateLimitedFailure).
      //
      // Suffix match (see verify-email above) — immune to baseUrl prefix drift.
      if (statusCode == 429 &&
          (path.endsWith('/auth/forgot-password') ||
              path.endsWith('/auth/reset-password') ||
              path.endsWith('/auth/verify-password-reset-otp'))) {
        return PasswordResetRateLimitedFailure(cause: err);
      }

      // Backend PR #130 — the SALON BOARD's shared per-user 60/min read
      // budget. Four routes, ONE budget, one typed failure:
      //
      //   GET /bookings/salon/{salonId}                       (the day board)
      //   GET /bookings/salon/{salonId}?partition=HISTORY     («Архів»)
      //   GET /bookings/salon/{salonId}/booked-days           (the rail dots)
      //   GET /salons/{salonId}/masters/effective-schedule    (working hours)
      //
      // WHY THE MAPPING MUST LIVE HERE AND NOT IN THE REPOSITORIES. Both
      // repositories already carry a `badResponse → ServerFailure(429)` arm,
      // and it is UNREACHABLE on the wired chain: this interceptor runs LAST
      // (`dio_provider.dart`) and re-rejects with a DioException whose `error`
      // IS the mapped Failure, while every repository mapper opens with
      // `if (e.error is Failure) return e.error as Failure;`. Measured through
      // the real `dioProvider`, not read statically — see
      // `test/core/network/salon_board_429_contract_test.dart`, which is what
      // settled two audits that disagreed about it.
      //
      // CONTAINS, not `endsWith` — unlike every path test above this one, the
      // matched segment is followed by a path PARAMETER (and, for booked-days,
      // a further literal), so a suffix match cannot express it. Both patterns
      // are anchored on a leading slash and a literal the app owns, so they
      // stay immune to `AppConfig.baseUrl` prefix drift exactly as the suffix
      // matches above do.
      //
      // The WRITE routes under `/bookings/...` are deliberately NOT matched:
      // they keep their own typed 429 ([BookingRateLimitedFailure]) mapped by
      // the booking repository, and widening this branch to swallow them would
      // change what a create/cancel surfaces.
      // Phase 346 — the settlement autocomplete's per-IP 240/min bucket
      // (`AuthRateLimitFilter`, backend phase 326). Path-scoped like every
      // other throttle in this chain rather than a blanket 429 mapping: each
      // backend bucket has its own window and each surface its own copy, so a
      // catch-all would hand a booking write or a password reset the wrong
      // message. Exact suffix — the route has no sub-paths and its term
      // travels as a query parameter, which `requestOptions.path` excludes.
      if (statusCode == 429 && path.endsWith('/api/v1/settlements')) {
        return SettlementSearchRateLimitedFailure(
          retryAfterSeconds: _extractRetryAfterSecondsNullable(err),
          cause: err,
        );
      }

      if (statusCode == 429 &&
          (path.contains('/bookings/salon/') ||
              path.contains('/masters/effective-schedule'))) {
        return SalonBoardRateLimitedFailure(
          // The SAME resolver every other throttle here uses — header first,
          // `data.retryAfterSeconds` second, [kMaxUxCooldownSeconds] ceiling.
          // Deliberately NOT a second parser: `HttpScheduleRepository` and
          // `ServiceRepository` each have a private copy of this logic, and a
          // third would be a third thing to drift.
          retryAfterSeconds: _extractRetryAfterSecondsNullable(err),
          cause: err,
        );
      }

      // Phase 359 — the in-app notification feed's shared per-user 60/min
      // bucket (backend phase 334) covers all four routes, so ANY 429 under
      // `/notifications` maps here. CONTAINS (not endsWith): `/{id}/read`
      // carries a path parameter. Same shared Retry-After resolver as above.
      if (statusCode == 429 && path.contains('/api/v1/notifications')) {
        return NotificationsRateLimitedFailure(
          retryAfterSeconds: notificationsRetryAfterSeconds(err),
          cause: err,
        );
      }

      if (statusCode == 401) {
        // MEDIUM-2 (mobile-security 2026-05-24): decode the EMAIL_NOT_VERIFIED
        // sub-code (401/403 — see the 403 block below) into a typed field so
        // login_screen.dart can branch on `e.emailNotVerified` instead of
        // probing `e.cause?.toString()`.
        final bool emailNotVerified = _extractEmailNotVerified(err);
        return UnauthorizedFailure(
          cause: err,
          emailNotVerified: emailNotVerified,
        );
      }
      // The backend login endpoint answers an unverified account with
      // HTTP 403 {success:false, data:{code:"EMAIL_NOT_VERIFIED", email}}
      // (backend commit 129423df, pinned by backend tests). Map that one
      // body code to the same typed failure as the 401 variant; every other
      // 403 still falls through to `UnknownFailure`.
      //
      // Scoped to the login path and to the structured `data.code` only (no
      // `message.contains` fallback): `UnauthorizedFailure` drives
      // `retryOnceOnUnauthorized`'s refresh-and-retry, so an unscoped mapping
      // would let any endpoint's 403 trigger a token refresh.
      if (statusCode == 403 &&
          path.endsWith('/auth/login') &&
          _hasEmailNotVerifiedDataCode(err)) {
        return UnauthorizedFailure(cause: err, emailNotVerified: true);
      }
      if (statusCode == 404) return NotFoundFailure(cause: err);
      // HTTP 409 Conflict — the backend returns 409 with
      // {success:false, data:{code:"EMAIL_ALREADY_REGISTERED"}} on duplicate
      // registration in every profile (prod included). Surface as the
      // dedicated typed failure so the step-3 submit handler can render an
      // inline error + Sign In CTA without probing strings. This mapping is NOT path-gated — it keys purely on
      // the body code — so it also covers backend Phase 287's
      // `POST /auth/invite` / `POST /salons/{id}/invite`, which return the
      // SAME {code:"EMAIL_ALREADY_REGISTERED"} envelope when the invited
      // email already has an account; `InviteStaffScreen` (mobile Phase 303)
      // branches on this same typed failure to render its own inline error.
      // Other 409 shapes (resource-conflict, future codes) still fall
      // through to a generic `ServerFailure(statusCode: 409)`.
      //
      // That fallthrough is NOT retryable, despite `ServerFailure` being the
      // type 5xx also maps to. `beauticaProviderRetry`
      // (`lib/core/errors/failure_retry_policy.dart`) classifies a
      // `ServerFailure` by its `statusCode`, not by its type, and retries only
      // 500–599 — so a 409 surfaces `AsyncError` on the first attempt. A
      // conflict is a deterministic statement about current server state;
      // re-issuing the identical request cannot resolve it. Keep the two files
      // in step: widening what a bare 409 maps to here changes retry
      // behaviour there.
      if (statusCode == 409) {
        if (_isEmailAlreadyRegistered(err)) {
          return EmailAlreadyRegisteredFailure(cause: err);
        }
        // M690 (D6, B689).
        if (dataCode == 'EMAIL_MANAGED_BY_PROVIDER') {
          return EmailManagedByProviderFailure(cause: err);
        }
        return ServerFailure(statusCode: statusCode, cause: err);
      }
      if (statusCode == 400 || statusCode == 422) {
        return ValidationFailure(
          fieldErrors: _extractFieldErrors(err),
          serverMessage: _extractServerMessage(err),
          code: dataCode,
          cause: err,
        );
      }
      if (statusCode >= 500 && statusCode <= 599) {
        return ServerFailure(statusCode: statusCode, cause: err);
      }
    }

    return UnknownFailure(cause: err);
  }

  /// Phase 676 — maps the social sign-in envelope `{success:false,
  /// data:{code}}` (and a bare 429 on `/auth/social/*`) to a
  /// [SocialAuthFailure], or `null` when the response is not one of them.
  static SocialAuthFailure? _socialAuthFailure(
    DioException err,
    int statusCode,
    String path,
    String? code,
  ) {
    final SocialAuthErrorCode? mapped = switch ((statusCode, code)) {
      (401, 'SOCIAL_TOKEN_INVALID') ||
      (400, 'SOCIAL_TOKEN_INVALID') => SocialAuthErrorCode.tokenInvalid,
      (400, 'SOCIAL_TICKET_INVALID') => SocialAuthErrorCode.ticketInvalid,
      (403, 'SOCIAL_PROVIDER_DISABLED') => SocialAuthErrorCode.providerDisabled,
      (503, 'SOCIAL_PROVIDER_UNAVAILABLE') =>
        SocialAuthErrorCode.providerUnavailable,
      (409, 'PASSWORD_NOT_SET') => SocialAuthErrorCode.passwordNotSet,
      (409, 'IDENTITY_IN_USE') => SocialAuthErrorCode.identityInUse,
      (409, 'IDENTITY_ALREADY_LINKED') =>
        SocialAuthErrorCode.identityAlreadyLinked,
      // M677 — sign-in method management (`/users/me/identities/**`).
      (400, 'REAUTH_INVALID') => SocialAuthErrorCode.reauthInvalid,
      (409, 'LAST_SIGN_IN_METHOD') => SocialAuthErrorCode.lastSignInMethod,
      (404, 'IDENTITY_NOT_FOUND') => SocialAuthErrorCode.identityNotFound,
      (429, _) when path.contains('/auth/social/') =>
        SocialAuthErrorCode.rateLimited,
      _ => null,
    };
    return mapped == null ? null : SocialAuthFailure(code: mapped, cause: err);
  }

  /// M515 — maps the phone-first identity / App Check envelope
  /// `{success:false, data:{code}}` to a [PhoneIdentityFailure], or `null` when
  /// the response is not one of them. The App Check and identity codes are
  /// keyed on the body code + status (any path); `INVALID_CODE` and a bare 429
  /// are scoped to the registration phone-OTP paths, whose siblings
  /// (`/auth/verify-email`, the reset OTP) keep their own typed failures.
  static PhoneIdentityFailure? _phoneIdentityFailure(
    DioException err,
    int statusCode,
    String path,
    String? code,
  ) {
    final PhoneIdentityErrorCode? mapped = switch ((statusCode, code)) {
      (403, 'APP_CHECK_FAILED') => PhoneIdentityErrorCode.appCheckFailed,
      (503, 'APP_CHECK_UNAVAILABLE') =>
        PhoneIdentityErrorCode.appCheckUnavailable,
      (400, 'PHONE_NOT_UA_MOBILE') => PhoneIdentityErrorCode.phoneNotUaMobile,
      (409, 'PHONE_ALREADY_REGISTERED') =>
        PhoneIdentityErrorCode.phoneAlreadyRegistered,
      (400, 'REGISTRATION_TICKET_INVALID') =>
        PhoneIdentityErrorCode.registrationTicketInvalid,
      // M521 (B520, AUTH-52) — keyed on the body code (any path), like the
      // identity codes above: both are unique to the phone-invite endpoints.
      (400, 'INVITE_PHONE_MISMATCH') =>
        PhoneIdentityErrorCode.invitePhoneMismatch,
      (429, 'INVITE_SMS_LIMIT') => PhoneIdentityErrorCode.inviteSmsLimit,
      (400, 'INVALID_CODE')
          when path.endsWith(_kRegisterPhoneVerifyPath) ||
              path.endsWith(_kUserPhoneVerifyPath) =>
        PhoneIdentityErrorCode.invalidCode,
      (429, _)
          when path.endsWith(_kRegisterPhoneSendPath) ||
              path.endsWith(_kUserPhoneSendPath) =>
        PhoneIdentityErrorCode.rateLimited,
      _ => null,
    };
    return mapped == null
        ? null
        : PhoneIdentityFailure(
            code: mapped,
            retryAfterSeconds: mapped == PhoneIdentityErrorCode.rateLimited
                ? _phoneRetryAfterSeconds(err)
                : null,
            cause: err,
          );
  }

  /// The `Retry-After` of a phone-send 429 for [PhoneIdentityFailure]:
  /// positive seconds as sent; `null` when absent, 0 or malformed (the
  /// shared extractor's `0`), so the resend step falls back to its own
  /// cooldown; `kMaxUxCooldownSeconds + 1` when the server value is over the
  /// UX ceiling (the extractor's `null`), so the step shows «unavailable»
  /// instead of a countdown. The shared extractor itself is unchanged.
  static int? _phoneRetryAfterSeconds(DioException err) {
    final int? seconds = _extractRetryAfterSecondsNullable(err);
    if (seconds == null) return kMaxUxCooldownSeconds + 1;
    return seconds > 0 ? seconds : null;
  }

  static const String _kRegisterPhoneSendPath = '/auth/register/phone/otp/send';

  /// M517 (B516) — the signed-in phone add / change endpoints.
  static const String _kUserPhoneSendPath = '/users/me/phone/otp/send';
  static const String _kUserPhoneVerifyPath = '/users/me/phone/otp/verify';

  /// M517 (B516) — the notifications-email endpoints.
  static const String _kNotificationEmailRequestPath =
      '/users/me/email/request-code';
  static const String _kNotificationEmailVerifyPath = '/users/me/email/verify';
  static const String _kRegisterPhoneVerifyPath =
      '/auth/register/phone/otp/verify';

  /// `data.code` of the error envelope, or `null` for any other shape.
  static String? _dataCode(DioException err) {
    final Object? body = err.response?.data;
    if (body is! Map<String, dynamic>) return null;
    final Object? data = body['data'];
    if (data is! Map<String, dynamic>) return null;
    final Object? code = data['code'];
    return code is String ? code : null;
  }

  /// Returns `true` when the 409 response body contains the
  /// `EMAIL_ALREADY_REGISTERED` sub-code.
  ///
  /// Expected backend envelope shape (all profiles, prod included):
  /// ```json
  /// {
  ///   "success": false,
  ///   "data": { "code": "EMAIL_ALREADY_REGISTERED" },
  ///   "message": "Email already registered"
  /// }
  /// ```
  /// Returns `false` for any other 409 shape so the caller falls through to
  /// the generic [ServerFailure] mapping (other resource-conflict variants
  /// continue to surface their existing retryable behaviour).
  static bool _isEmailAlreadyRegistered(DioException err) {
    try {
      final body = err.response?.data;
      if (body is Map<String, dynamic>) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          return data['code'] == 'EMAIL_ALREADY_REGISTERED';
        }
      }
    } catch (_) {
      // Swallow parse errors — fall back to false (generic ServerFailure).
    }
    return false;
  }

  /// Returns `true` when the 401/403 response body contains the
  /// `EMAIL_NOT_VERIFIED` sub-code (i.e. the account exists but OTP has not
  /// been completed).
  ///
  /// Expected backend envelope shape:
  /// ```json
  /// { "success": false, "data": { "code": "EMAIL_NOT_VERIFIED" } }
  /// ```
  /// Returns `false` on any other 401/403 shape (wrong credentials, expired
  /// token, malformed body) so that the fallback handling applies (generic
  /// unauthorized for 401, `UnknownFailure` for 403).
  static bool _extractEmailNotVerified(DioException err) {
    try {
      final body = err.response?.data;
      if (body is Map<String, dynamic>) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          return data['code'] == 'EMAIL_NOT_VERIFIED';
        }
        // Backend may also put the code at top-level message or errors.
        final message = body['message'];
        if (message is String) {
          return message.contains('EMAIL_NOT_VERIFIED');
        }
      }
    } catch (_) {
      // Swallow parse errors — fall back to false.
    }
    return false;
  }

  /// Strict variant of [_extractEmailNotVerified] for the 403 login branch:
  /// `true` only when the body carries `data.code == "EMAIL_NOT_VERIFIED"`.
  /// No top-level `message` fallback.
  static bool _hasEmailNotVerifiedDataCode(DioException err) {
    final body = err.response?.data;
    if (body is! Map<String, dynamic>) return false;
    final data = body['data'];
    return data is Map<String, dynamic> && data['code'] == 'EMAIL_NOT_VERIFIED';
  }

  /// Extracts the typed `data.code` string from the verify-email envelope
  /// and decodes it into a [VerificationErrorCode].
  ///
  /// Returns `null` if the body is not a `{data:{code:String}}` shape — in
  /// that case the caller falls through to the generic ValidationFailure
  /// mapping (so genuinely-malformed responses still surface as 400 errors
  /// instead of swallowing the typed-code branch).
  static VerificationErrorCode? _extractVerificationCode(DioException err) {
    try {
      final body = err.response?.data;
      if (body is Map<String, dynamic>) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          final code = data['code'];
          if (code is String && code.isNotEmpty) {
            return VerificationErrorCode.fromWire(code);
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to parse verify-email code from response: $e',
          name: 'network.error',
          level: 900,
        );
      }
    }
    return null;
  }

  /// Extracts the typed `data.code` string from the verify-password-reset-otp
  /// envelope and decodes it into a [PasswordResetOtpErrorCode].
  ///
  /// Returns `null` if the body is not a `{data:{code:String}}` shape — in
  /// that case the caller falls through to the generic ValidationFailure
  /// mapping (so genuinely-malformed responses still surface as 400 errors
  /// instead of swallowing the typed-code branch).
  static PasswordResetOtpErrorCode? _extractPasswordResetOtpCode(
    DioException err,
  ) {
    try {
      final body = err.response?.data;
      if (body is Map<String, dynamic>) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          final code = data['code'];
          if (code is String && code.isNotEmpty) {
            return PasswordResetOtpErrorCode.fromWire(code);
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to parse verify-password-reset-otp code from response: $e',
          name: 'network.error',
          level: 900,
        );
      }
    }
    return null;
  }

  /// [NotificationsRateLimitedFailure.retryAfterSeconds] for a 429: the
  /// server's `Retry-After` header (then `data.retryAfterSeconds`) for any
  /// positive numeric value, clamped to [1, 3600]. `null` = absent,
  /// unparsable or <= 0 (never `0`, so a poller applies its own default
  /// backoff). Deliberately NOT capped at [kMaxUxCooldownSeconds]: a poller
  /// must honour a long server-requested wait rather than retry sooner.
  /// Public so the notification repository maps a 429 identically.
  static int? notificationsRetryAfterSeconds(DioException err) {
    int? raw;
    try {
      final headerRaw = err.response?.headers.value('retry-after');
      if (headerRaw != null) raw = int.tryParse(headerRaw.trim());
      if (raw == null) {
        final body = err.response?.data;
        if (body is Map<String, dynamic>) {
          final data = body['data'];
          if (data is Map<String, dynamic>) {
            final v = data['retryAfterSeconds'];
            if (v is num) raw = v.toInt();
          }
        }
      }
    } catch (_) {
      return null;
    }
    if (raw == null || raw <= 0) return null;
    return raw.clamp(1, 3600);
  }

  /// Extracts the resend-cooldown seconds from the 429 response.
  ///
  /// Resolution order (first non-null result wins):
  ///   1. `Retry-After` HTTP response header (RFC 7231 — authoritative).
  ///   2. `data.retryAfterSeconds` in the JSON body envelope (backend Phase 1.6
  ///      secondary field; present alongside the header for clients that can't
  ///      read raw headers through a Dio response).
  ///
  /// Falls back to `0` when both sources are absent or malformed — the screen
  /// still shows the throttle banner and the user can manually retry.
  ///
  /// Two-tier clamping (Batch-2 A4 / UX fix):
  ///   - Security clamp: [0, 2^31] prevents integer overflow from a rogue server.
  ///   - UX clamp: values above [kMaxUxCooldownSeconds] (600 s / 10 min) return
  ///     `null` so the UI shows a static "Спробуйте пізніше" message instead of
  ///     a multi-year countdown. A rogue or misconfigured backend sending
  ///     `Retry-After: 999999999` will therefore never display a countdown.
  ///
  /// Returns `null` when the server value exceeds [kMaxUxCooldownSeconds].
  /// Returns `0` when both sources are absent or malformed.
  static int? _extractRetryAfterSecondsNullable(DioException err) {
    const int kMaxCooldown = 1 << 31; // overflow guard (MASVS-PLATFORM)

    // 1. Retry-After header (RFC 7231 §7.1.3 — integer seconds form only;
    //    HTTP-date form is intentionally not parsed here since the backend
    //    always emits an integer).
    try {
      final headerRaw = err.response?.headers.value('retry-after');
      if (headerRaw != null) {
        final parsed = int.tryParse(headerRaw.trim());
        if (parsed != null && parsed >= 0) {
          final clamped = parsed.clamp(0, kMaxCooldown);
          return clamped > kMaxUxCooldownSeconds ? null : clamped;
        }
      }
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to parse Retry-After header: $e',
          name: 'network.error',
          level: 900,
        );
      }
    }

    // 2. JSON body fallback: {data: {retryAfterSeconds: N}}.
    try {
      final body = err.response?.data;
      if (body is Map<String, dynamic>) {
        final data = body['data'];
        if (data is Map<String, dynamic>) {
          final raw = data['retryAfterSeconds'];
          if (raw is int) {
            final clamped = raw.clamp(0, kMaxCooldown);
            return clamped > kMaxUxCooldownSeconds ? null : clamped;
          }
          if (raw is num) {
            final clamped = raw.toInt().clamp(0, kMaxCooldown);
            return clamped > kMaxUxCooldownSeconds ? null : clamped;
          }
        }
      }
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to parse retry-after-seconds from response body: $e',
          name: 'network.error',
          level: 900,
        );
      }
    }

    return 0;
  }

  /// Safely extracts field-level error messages from the response body.
  ///
  /// Expected backend shape (Spring `MethodArgumentNotValidException`):
  /// ```json
  /// { "errors": { "email": "must not be blank", "name": "size must be ≥ 2" } }
  /// ```
  /// Only the `"errors"` key at the top level is consulted. Any other shape
  /// returns an empty map — callers must handle the empty-map case gracefully.
  ///
  /// Each value is truncated to 200 characters before storage to prevent
  /// unbounded server strings reaching UI labels (SECURITY M1).
  ///
  /// Returns an empty map if:
  ///   - the response body is absent or not a JSON object
  ///   - the body does not contain an `"errors"` key
  ///   - the `"errors"` value is not a map
  ///   - any parse exception is thrown
  static Map<String, String> _extractFieldErrors(DioException err) {
    try {
      final data = err.response?.data;
      if (data is Map<String, dynamic>) {
        final errors = data['errors'];
        if (errors is Map) {
          return errors.map((key, value) {
            final raw = value.toString();
            final capped = raw.length > 200 ? raw.substring(0, 200) : raw;
            return MapEntry(key.toString(), capped);
          });
        }
      }
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to parse field errors from response: $e',
          name: 'network.error',
          level: 900,
        );
      }
    }
    return const {};
  }

  /// Safely extracts the top-level `message` string from a 400/422 envelope.
  ///
  /// Expected backend shape:
  /// ```json
  /// { "success": false, "message": "Validation failed", "errors": { ... } }
  /// ```
  /// Captured onto [ValidationFailure.serverMessage] so the UI can show a
  /// generic SnackBar even when the `errors` field map is empty — the durable
  /// guard against a contract that returns a 400 with no usable field map.
  ///
  /// Truncated to 200 characters (SECURITY M1: untrusted server strings must
  /// not reach UI labels unbounded). Returns `null` when the body is absent,
  /// not a JSON object, has no string `message`, or the message is blank.
  static String? _extractServerMessage(DioException err) {
    try {
      final data = err.response?.data;
      if (data is Map<String, dynamic>) {
        final message = data['message'];
        if (message is String && message.trim().isNotEmpty) {
          final trimmed = message.trim();
          return trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;
        }
      }
    } catch (e) {
      if (kDebugMode) {
        log(
          'Failed to parse server message from response: $e',
          name: 'network.error',
          level: 900,
        );
      }
    }
    return null;
  }
}
