// Phase 2.3 — AuthRepository interface.
//
// Abstract contract for the auth data layer. The concrete implementation
// ([HttpAuthRepository]) is hidden behind this interface so that tests can
// swap in a fake without depending on Dio or the real backend.
//
// The only allowed imports are domain models — no Flutter, no Dio, no
// platform packages. This keeps the interface a pure-Dart declaration.

import '../domain/auth_tokens.dart';
import '../domain/invite_details.dart';
import '../domain/linked_identity.dart';
import '../domain/register_result.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/step_up.dart';
import '../domain/user.dart';
import '../domain/user_role.dart';

/// Contract for all authentication and session-related API interactions.
///
/// Every method either resolves with the requested value or throws a [Failure]
/// subclass from `core/errors/failures.dart`. Raw exceptions (e.g.
/// [DioException]) must never escape — they are caught inside the
/// implementation.
abstract interface class AuthRepository {
  /// Authenticates a user with [identifier] and [password].
  ///
  /// M515 (AUTH-08 / AUTH-46) — [identifier] is an email, or a phone the
  /// caller already normalised to `+380…` (`identifier_classifier.dart`).
  ///
  /// Returns a tuple of the authenticated [User] and the issued [AuthTokens]
  /// on success.
  ///
  /// Throws:
  /// - [UnauthorizedFailure] — wrong credentials (401).
  /// - [ValidationFailure] — malformed request body (422).
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<(User, AuthTokens)> login({
    required String identifier,
    required String password,
  });

  /// Registers a new account with the given [role].
  ///
  /// The backend determines which roles are eligible for self-registration and
  /// returns a 400 for invite-only roles (e.g. [UserRole.salonAdmin],
  /// [UserRole.salonMaster]). The client does not enforce this guard — the
  /// error surfaces via the existing [ValidationFailure] / [ServerFailure]
  /// snackbar flow.
  ///
  /// Returns a [RegisterResult] union — the backend may respond with EITHER:
  /// - [VerificationRequired] — current default. The account is created but
  ///   the user must verify their email via OTP before a session is issued.
  ///   The repository returns the registered email so the UI can navigate to
  ///   the verification screen.
  /// - [AuthenticatedRegisterResult] — legacy / future auto-login path. The
  ///   account is created AND a session is issued immediately; the caller
  ///   persists the refresh token and transitions straight to home.
  ///
  /// [termsAccepted] (phase 443) — when `true` the request carries the full
  /// consent triple (`termsAccepted: true` + `kTermsVersion` +
  /// `kPrivacyPolicyVersion`); when `false` none of the three is sent. A
  /// partial set is never sent (backend 442 D4 rejects it).
  ///
  /// Throws:
  /// - [ValidationFailure] — email already in use, password too weak, etc.
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error, including a 200 with
  ///   an unrecognised response shape.
  ///
  /// M515 (AUTH-41 / AUTH-D11) — phone-first shape: pass the
  /// [registrationTicket] from [verifyRegistrationCode] and no [email]; the
  /// backend stores the ticket's verified phone and answers with a session,
  /// so the result is [AuthenticatedRegisterResult]. The legacy email shape
  /// ([email], no ticket) is kept for the existing tests / old fixtures.
  Future<RegisterResult> registerIndependentMaster({
    String? email,
    required String password,
    required String firstName,
    required String lastName,
    UserRole role = UserRole.independentMaster,
    String? businessName,
    String? address,
    String? phone,
    bool termsAccepted = false,
    String? registrationTicket,
  });

  /// M515 (AUTH-41) — sends the registration SMS code to [phone] (already
  /// normalised to `+380…`). Carries an App Check token (AUTH-54).
  ///
  /// The backend answers 200 for every Ukrainian mobile number, registered or
  /// not (no account oracle).
  ///
  /// Throws:
  /// - [PhoneIdentityFailure] — `PHONE_NOT_UA_MOBILE`, 429, `APP_CHECK_FAILED`,
  ///   `APP_CHECK_UNAVAILABLE`.
  /// - [NetworkFailure] / [ServerFailure] / [UnknownFailure].
  Future<void> sendRegistrationCode({required String phone});

  /// M515 (AUTH-41) — verifies the SMS [code] sent to [phone] and returns the
  /// single-use, 15-minute registration ticket for [registerIndependentMaster].
  ///
  /// Throws:
  /// - [PhoneIdentityFailure] — `INVALID_CODE` (wrong / expired code) or 409
  ///   `PHONE_ALREADY_REGISTERED` (the code proved the phone, and a verified
  ///   account already holds it).
  /// - [NetworkFailure] / [ServerFailure] / [UnknownFailure].
  ///
  /// Phase 676 (B672 D4b) — pass [socialTicket] (a live `SIGNUP` ticket) in the
  /// Google sign-up flow: when the phone is already verified on an account the
  /// 409 still comes back unchanged, and the server promotes the ticket to an
  /// `ACCOUNT_EXISTS` ticket bound to that account (AUTH-E08).
  Future<String> verifyRegistrationCode({
    required String phone,
    required String code,
    String? socialTicket,
  });

  /// Exchanges a valid [refreshToken] for a fresh token pair.
  ///
  /// Throws:
  /// - [UnauthorizedFailure] — the refresh token is expired or revoked.
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<AuthTokens> refresh(String refreshToken);

  /// Returns the profile of the currently authenticated user.
  ///
  /// Requires a valid access token to be attached by [AuthInterceptor].
  ///
  /// Throws:
  /// - [UnauthorizedFailure] — no valid session.
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<User> me();

  /// Sends [refreshToken] to `POST /auth/logout` so the backend revokes that
  /// device's session (M688 D4). Best effort: never throws on a server error.
  ///
  /// Callers (i.e. [AuthNotifier.logout]) must NOT depend on this completing
  /// before wiping local state.
  Future<void> logout({required String refreshToken});

  /// M688 (D7) — ends a session this app received but will not use (an invite
  /// accept that answered `SIGNED_IN`). Never throws; the pair is never stored.
  Future<void> revokeIssuedSession(AuthTokens pair);

  /// Verifies the email address by submitting the [otp] code that was sent to
  /// [email].
  ///
  /// On success the backend issues a full session (Phase 1.5 contract): the
  /// returned tuple carries both the authenticated [User] and the freshly
  /// minted [AuthTokens]. The caller persists the refresh token and flips
  /// the auth state to [Authenticated].
  ///
  /// Throws:
  /// - [VerificationFailure] — typed `INVALID_CODE` / `CODE_EXPIRED` /
  ///   `ALREADY_VERIFIED` from the backend.
  /// - [ValidationFailure] — fallback for generic 400 without a typed code.
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<(User, AuthTokens)> verifyEmail({
    required String email,
    required String otp,
  });

  /// Re-sends the email verification code to [email].
  ///
  /// Throws:
  /// - [ResendThrottledFailure] — backend 429 with `retryAfterSeconds` payload.
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<void> resendVerificationCode({required String email});

  /// Requests a password-reset OTP for [email] (backend Phase A3 — replaces
  /// the old emailed reset-link flow with a 6-digit code).
  ///
  /// `POST /auth/forgot-password` ALWAYS returns a generic 200 regardless of
  /// whether the account exists (anti-enumeration). This method therefore
  /// resolves with no value on the happy path; the UI shows the same generic
  /// confirmation either way. A real failure (network / 5xx / malformed)
  /// still surfaces so the screen can offer a retry.
  ///
  /// Also used to RESEND the OTP — the forgot-password OTP screen's resend
  /// action calls this again with the same [identifier].
  ///
  /// M517 (AUTH-D18) — [identifier] is a phone or an email exactly as typed
  /// (sent as `identifier`); the backend picks the channel (email first) and
  /// never names it.
  ///
  /// Throws:
  /// - [NetworkFailure] — connectivity issues.
  /// - [ServerFailure] — 5xx.
  /// - [ValidationFailure] — 400 bean-validation (e.g. blank/invalid email),
  ///   though the client validates the email locally first.
  /// - [UnknownFailure] — any other unexpected error.
  Future<void> requestPasswordReset(String identifier);

  /// Requests a password-reset OTP for the AUTHENTICATED caller (backend
  /// Phase A3 — the "change password from settings" entry point).
  ///
  /// `POST /users/me/change-password/request-otp`. No request body — the
  /// backend resolves the target account from the caller's JWT, never from a
  /// client-supplied email, so there is no anti-enumeration need here (unlike
  /// [requestPasswordReset]). Also used to RESEND the OTP from the settings
  /// change-password screen.
  ///
  /// Throws:
  /// - [ResendThrottledFailure] — backend 429 with `retryAfterSeconds`
  ///   (unlike [requestPasswordReset], this authenticated entry point DOES
  ///   surface the per-account resend cooldown as a 429).
  /// - [NetworkFailure] — connectivity issues.
  /// - [ServerFailure] — 5xx.
  /// - [UnknownFailure] — any other unexpected error.
  Future<void> requestChangePasswordOtp();

  /// Verifies the 6-digit [code] sent for [identifier] (the phone or email
  /// given to forgot-password, or the account email on the settings path —
  /// sent as `identifier`, M517) by [requestPasswordReset]
  /// or [requestChangePasswordOtp], and returns the single-use reset ticket
  /// the caller must submit to [confirmPasswordReset] (backend Phase A3).
  ///
  /// `POST /auth/verify-password-reset-otp`. Invalid, expired, exhausted, and
  /// locked-account states all surface as the same generic [PasswordResetOtpFailure]
  /// shapes used by [AuthRepository.verifyEmail] (no oracle).
  ///
  /// Throws:
  /// - [PasswordResetOtpFailure] — typed `INVALID_CODE` / `CODE_EXPIRED`.
  /// - [ValidationFailure] — fallback for a generic 400 without a typed code.
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<String> verifyPasswordResetOtp({
    required String identifier,
    required String code,
  });

  /// M517 (AUTH-44) — sends an SMS code to the new [phone] for a first add or
  /// a change (`POST /users/me/phone/otp/send`, App Check header). Throws
  /// [PhoneIdentityFailure] (non-UA mobile, 429, App Check) and the usual
  /// transport failures.
  Future<void> sendPhoneCode({required String phone});

  /// M517 (AUTH-44, AUTH-D19) — confirms [phone] with [code]
  /// (`POST /users/me/phone/otp/verify`). [currentPassword] is required for a
  /// CHANGE and omitted (`null`) for a first add. Throws
  /// [CurrentPasswordInvalidFailure], [PhoneIdentityFailure] (`INVALID_CODE`,
  /// 409 `PHONE_ALREADY_REGISTERED`, non-UA mobile).
  ///
  /// M677 (D5, AUTH-108) — a no-password account sends a fresh Google
  /// [reauthToken] instead of [currentPassword] (never both).
  Future<void> verifyPhoneCode({
    required String phone,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
  });

  /// M517 (AUTH-50) — emails a code to the new notifications [email]
  /// (`POST /users/me/email/request-code`). Throws [ResendThrottledFailure]
  /// inside the 60 s cooldown.
  Future<void> requestNotificationEmailCode({required String email});

  /// M517 (AUTH-50, AUTH-D19) — confirms the notifications [email] with
  /// [code] and the [currentPassword] (add and change both need it). Throws
  /// [CurrentPasswordInvalidFailure], [VerificationFailure] (`INVALID_CODE` /
  /// `CODE_EXPIRED`), [EmailAlreadyRegisteredFailure].
  ///
  /// M677 (D5, AUTH-108) — exactly one of [currentPassword] / [reauthToken]
  /// (a no-password account sends a fresh Google token).
  Future<void> verifyNotificationEmailCode({
    required String email,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
  });

  /// Confirms a password reset with the single-use [resetTicket] minted by
  /// [verifyPasswordResetOtp] and the user's chosen [newPassword] (backend
  /// Phase 11.3 / A3).
  ///
  /// `POST /auth/reset-password`. On success the backend updates the password
  /// and revokes all sessions but does NOT issue a session — the caller routes
  /// to the login screen (no auto-login by design).
  ///
  /// Throws:
  /// - [ResetTokenInvalidFailure] — the backend's generic 400 for an invalid,
  ///   used, or expired ticket. The screen renders its invalid-link state.
  /// - [NetworkFailure] — connectivity issues.
  /// - [ServerFailure] — 5xx.
  /// - [UnknownFailure] — any other unexpected error.
  Future<void> confirmPasswordReset({
    required String resetTicket,
    required String newPassword,
  });

  /// Validates an invite token and returns the pre-filled [InviteDetails].
  ///
  /// `GET /auth/invite/validate?token=<token>`. Called immediately on screen
  /// arrival to pre-populate the read-only invite preview (masked phone, salon,
  /// role, expiry) before the invitee confirms the phone (M521).
  ///
  /// Throws:
  /// - [ValidationFailure] — the token is invalid or expired (400/404).
  /// - [NetworkFailure] — connectivity issues.
  /// - [UnknownFailure] — any other unexpected error.
  Future<InviteDetails> validateInvite({required String token});

  /// Accepts an invite by completing account setup with [password], [firstName],
  /// [lastName] and optional [phoneNumber].
  ///
  /// M521 (B520, AUTH-52) — a phone invite needs [registrationTicket] (from
  /// [verifyRegistrationCode]) proving the INVITED phone; when it is sent,
  /// [phoneNumber] is not. 400 `INVITE_PHONE_MISMATCH` →
  /// [PhoneIdentityFailure] ([PhoneIdentityErrorCode.invitePhoneMismatch]).
  ///
  /// [termsAccepted] (phase 443) — same all-or-nothing consent triple as
  /// [registerIndependentMaster].
  ///
  /// `POST /auth/invite/accept`. On success the backend creates the account and
  /// issues a full session (identical shape to `/auth/login`). The caller
  /// persists the refresh token and transitions to [Authenticated].
  ///
  /// Throws:
  /// - [ValidationFailure] — password too weak, duplicate email, expired token, etc.
  /// - [NetworkFailure] — connectivity issues.
  /// - [ServerFailure] — 5xx.
  /// - [UnknownFailure] — any other unexpected error.
  ///
  /// Phase 676 (B672 AUTH-104) — exactly one of [password] / [socialTicket]: a
  /// `SIGNUP` social ticket replaces the password for a Google invite accept.
  Future<(User, AuthTokens)> acceptInvite({
    required String token,
    String? password,
    String? socialTicket,
    required String firstName,
    required String lastName,
    String? phoneNumber,
    bool termsAccepted = false,
    String? registrationTicket,
  });
  // ── Phase 676 — social sign-in ────────────────────────────────────────────

  /// `POST /auth/social/{provider}` with a provider [idToken]. Public route.
  ///
  /// Returns the three-way [SocialSignInResult]. Throws [SocialAuthFailure]
  /// (`tokenInvalid`, `providerDisabled`, `providerUnavailable`, `rateLimited`),
  /// the password-login inactive-account failure, [NetworkFailure] or
  /// [UnknownFailure]. A used ID token is never resent by the caller (D6).
  ///
  /// M678 (D2) — for Apple, [idToken] is the identity token and the optional
  /// [authorizationCode], [rawNonce] and the first-authorization name go with it
  /// (`POST /auth/social/apple`). Ignored for Google.
  Future<SocialSignInResult> socialSignIn({
    required SocialProvider provider,
    required String idToken,
    String? authorizationCode,
    String? rawNonce,
    String? givenName,
    String? familyName,
  });

  /// M678 (D2) — `POST /auth/social/apple/nonce`: the RAW nonce. Its SHA-256 goes
  /// to Apple; the raw value comes back with the identity token. Public route.
  /// Throws a typed [Failure] (the caller shows the generic error and does not
  /// open Apple's sheet).
  Future<String> appleNonce();

  /// `POST /auth/social/register` — completes a social sign-up with the
  /// [socialTicket] (from `SIGNUP_REQUIRED`) and the phone-proof
  /// [registrationTicket]. Consent is the full triple (AUTH-26).
  ///
  /// Throws [SocialAuthFailure] (`ticketInvalid`, `providerDisabled`,
  /// `identityInUse`), [PhoneIdentityFailure] (registration ticket, 409 phone),
  /// [ValidationFailure], [NetworkFailure].
  Future<(User, AuthTokens)> socialRegister({
    required String socialTicket,
    required String registrationTicket,
    required UserRole role,
    required String firstName,
    required String lastName,
    String? businessName,
    required bool termsAccepted,
  });

  /// `POST /auth/social/link-login` — a password login that links the
  /// provider to the account [socialTicket] is bound to. A wrong password is
  /// [InvalidCredentialsFailure] (the ticket stays usable, at most 5 attempts).
  Future<(User, AuthTokens)> socialLinkLogin({
    required String socialTicket,
    required String identifier,
    required String password,
  });

  // ── Phase 677 — sign-in methods («Вхід і безпека») ─────────────────────────

  /// `GET /users/me/identities` — the linked providers, listed even when the
  /// provider is switched off (AUTH-119).
  Future<List<LinkedIdentity>> identities();

  /// `POST /users/me/identities/google` with a FRESH Google [idToken] and the
  /// step-up [stepUp]. Throws [SocialAuthFailure] (`tokenInvalid`,
  /// `reauthInvalid`, `providerDisabled`, `providerUnavailable`,
  /// `identityInUse`, `identityAlreadyLinked`, `rateLimited`) or
  /// [CurrentPasswordInvalidFailure].
  Future<LinkedIdentity> linkGoogle({
    required String idToken,
    required StepUp stepUp,
  });

  /// M678 (AUTH-105, AUTH-108) — `POST /users/me/identities/apple` with a FRESH
  /// Apple [identityToken] (+ [authorizationCode], [rawNonce]) and the step-up
  /// [stepUp]. iPhone only (AUTH-D33): the app never calls it on Android. Same
  /// failures as [linkGoogle].
  Future<LinkedIdentity> linkApple({
    required String identityToken,
    required StepUp stepUp,
    String? authorizationCode,
    String? rawNonce,
  });

  /// `POST /users/me/identities/{provider}/unlink`. The backend ends EVERY
  /// session of the account and returns a fresh pair for this device, which
  /// the caller must store before anything else. Throws [SocialAuthFailure]
  /// (`reauthInvalid`, `lastSignInMethod`, `identityNotFound`, `rateLimited`)
  /// or [CurrentPasswordInvalidFailure].
  Future<AuthTokens> unlinkIdentity({
    required SocialProvider provider,
    required StepUp stepUp,
  });
}
