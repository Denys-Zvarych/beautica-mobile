// Phase 3.2 — HttpAuthRepository re-pointed to generated API classes.
//
// Replaces all raw _dio.post/get calls with type-safe generated API methods
// from [AuthControllerApi] and [UserControllerApi]. The domain-level Failure
// hierarchy, X-No-Retry headers, and _pendingRefresh Completer pattern are
// preserved verbatim from Phase 2.x.
//
// HIGH-1 (mobile-security 2026-05-24): refresh() and me() pass
// headers: {'X-No-Retry': 'true'} to the generated API methods so
// RefreshInterceptor cannot re-intercept a failed /auth/refresh 401 and
// issue a second refresh with the same expired token (double-refresh loop).
// The header is forwarded into Dio's Options.headers by the generated code.
//
// Backend response envelope for all endpoints:
//   { "success": bool, "data": T, "message": String }
// The generated deserialization unwraps the outer envelope; the payload is
// accessed via response.data!.data!.

import 'dart:async';
import 'dart:developer';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/api_enum_names.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../shared/utils/legal_versions.dart';
import '../domain/auth_tokens.dart';
import '../domain/invite_details.dart';
import '../domain/linked_identity.dart';
import '../domain/register_result.dart';
import '../domain/social_provider.dart';
import '../domain/social_sign_in_result.dart';
import '../domain/step_up.dart';
import '../domain/user.dart';
import '../domain/user_role.dart';
import 'auth_repository.dart';
import 'user_mapper.dart';

/// HTTP implementation of [AuthRepository] backed by generated API classes.
///
/// Inject via [authRepositoryProvider] — never construct directly.
final class HttpAuthRepository implements AuthRepository {
  HttpAuthRepository(
    this._authApi,
    this._userApi, {
    RegistrationPhoneControllerApi? registrationPhoneApi,
    UserContactControllerApi? userContactApi,
    SocialSignInApi? socialSignInApi,
    SignInMethodsApi? signInMethodsApi,
    Dio? dio,
    Dio? refreshDio,
  }) : _dio = dio,
       _refreshDio = refreshDio,
       _registrationPhoneApi = registrationPhoneApi,
       _userContactApi = userContactApi,
       _socialSignInApi = socialSignInApi,
       _signInMethodsApi = signInMethodsApi;

  final AuthControllerApi _authApi;
  final UserControllerApi _userApi;

  /// M688 (D4) — the authenticated client, for the one call the generated API
  /// cannot express yet (`POST /auth/logout` with a body). Optional for the same
  /// reason as [_registrationPhoneApi].
  final Dio? _dio;

  /// M688 (D7) — the pinned, interceptor-free client.
  final Dio? _refreshDio;

  /// M515 — `POST /auth/register/phone/otp/{send,verify}`. Optional so the
  /// existing constructions keep compiling; [authRepositoryProvider] always
  /// passes it.
  final RegistrationPhoneControllerApi? _registrationPhoneApi;

  /// M517 — `POST /users/me/phone/otp/*` + `/users/me/email/*`. Optional for
  /// the same reason as [_registrationPhoneApi].
  final UserContactControllerApi? _userContactApi;

  /// Phase 676 — `POST /auth/social/*`. Optional for the same reason as
  /// [_registrationPhoneApi]; [authRepositoryProvider] always passes it.
  final SocialSignInApi? _socialSignInApi;

  /// Phase 677 — `GET|POST /users/me/identities/**`. Optional for the same
  /// reason as [_registrationPhoneApi].
  final SignInMethodsApi? _signInMethodsApi;

  SignInMethodsApi get _methodsApi {
    final SignInMethodsApi? api = _signInMethodsApi;
    if (api == null) {
      throw const UnknownFailure(
        cause: 'HttpAuthRepository built without signInMethodsApi',
      );
    }
    return api;
  }

  SocialSignInApi get _socialApi {
    final SocialSignInApi? api = _socialSignInApi;
    if (api == null) {
      throw const UnknownFailure(
        cause: 'HttpAuthRepository built without socialSignInApi',
      );
    }
    return api;
  }

  UserContactControllerApi get _contactApi {
    final UserContactControllerApi? api = _userContactApi;
    if (api == null) {
      throw const UnknownFailure(
        cause: 'HttpAuthRepository built without userContactApi',
      );
    }
    return api;
  }

  RegistrationPhoneControllerApi get _phoneApi {
    final RegistrationPhoneControllerApi? api = _registrationPhoneApi;
    if (api == null) {
      throw const UnknownFailure(
        cause: 'HttpAuthRepository built without registrationPhoneApi',
      );
    }
    return api;
  }

  // ---------------------------------------------------------------------------
  // AuthRepository
  // ---------------------------------------------------------------------------

  @override
  Future<(User, AuthTokens)> login({
    required String identifier,
    required String password,
  }) async {
    try {
      // M515 (AUTH-08) — `identifier` (phone or email); the legacy `email`
      // field is not sent (the backend reads `identifier` first).
      final res = await _authApi.login(
        loginRequest: LoginRequest(
          (b) => b
            ..identifier = identifier
            ..password = password,
        ),
      );
      final dto = res.data!.data!;
      final tokens = AuthTokens(
        accessToken: dto.accessToken!,
        refreshToken: dto.refreshToken!,
      );
      final user = UserMapper.fromAuthResponse(dto);
      // A 401 on /auth/login means wrong credentials, not a session expiry.
      // The user has no session at this point — the server rejected the supplied
      // email/password. The remap to [InvalidCredentialsFailure] is done in the
      // DioException catch below; this path only executes on 2xx.
      return (user, tokens);
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'login failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      final failure = _mapDioException(e);
      // EMAIL_NOT_VERIFIED (emailNotVerified == true) is intentionally excluded
      // from this remap — that sub-code triggers the inline AuthBanner flow in
      // [LoginScreen], which must receive [UnauthorizedFailure] to branch
      // correctly on `e.emailNotVerified`.
      if (failure is UnauthorizedFailure && !failure.emailNotVerified) {
        throw InvalidCredentialsFailure(cause: failure.cause);
      }
      throw failure;
    }
  }

  @override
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
  }) async {
    // M515 (AUTH-41) — phone-first shape: the ticket carries the verified
    // phone, so neither `email` nor `phoneNumber` is sent.
    final bool phoneShape = registrationTicket != null;
    // Backend contract:
    //   INDEPENDENT_MASTER → POST /auth/register/independent-master
    //     Body: { email, password, firstName, lastName, phoneNumber }
    //     Note: no `role` field; backend derives it from the path.
    //
    //   CLIENT → POST /auth/register
    //     Body: { email, password, role, firstName, lastName, phoneNumber }
    //
    //   SALON_OWNER → POST /auth/register
    //     Body: { email, password, role, firstName, lastName, phoneNumber,
    //             businessName? }
    //     Note: `businessName` is REQUIRED when role == SALON_OWNER.
    //     Note: firstName/lastName are sent as empty strings for salon owners
    //           because the backend schema still requires the fields; the
    //           meaningful identity for a salon owner is businessName.
    //
    // The generated request models require phoneNumber (non-nullable). When
    // the caller provides no phone, an empty string is sent as the wire value —
    // this matches the existing raw-Dio behaviour (the field was conditional).
    // The backend validates and rejects blank phones only for certain roles.
    try {
      if (role == UserRole.independentMaster) {
        final trimmedPhone = phone?.trim() ?? '';
        final res = await _authApi.registerIndependentMaster(
          registerIndependentMasterRequest: RegisterIndependentMasterRequest(
            (b) => b
              ..email = phoneShape ? null : email
              ..password = password
              ..firstName = firstName
              ..lastName = lastName
              ..phoneNumber = phoneShape ? null : trimmedPhone
              ..registrationTicket = registrationTicket
              // Phase 443 — consent triple, all-or-nothing.
              ..termsAccepted = termsAccepted ? true : null
              ..termsVersion = termsAccepted ? kTermsVersion : null
              ..privacyPolicyVersion = termsAccepted
                  ? kPrivacyPolicyVersion
                  : null,
          ),
        );
        return _parseRegisterResultFromResponse(res.data?.data);
      } else {
        final trimmedPhone = phone?.trim() ?? '';
        final trimmedBusiness = businessName?.trim();
        final wireRole = switch (role) {
          UserRole.client => RegisterRequestRoleEnum.CLIENT,
          UserRole.salonOwner => RegisterRequestRoleEnum.SALON_OWNER,
          // Only CLIENT and SALON_OWNER can self-register via this path.
          _ => throw const UnknownFailure(
            cause: 'registerIndependentMaster: unsupported role for /register',
          ),
        };
        final res = await _authApi.register(
          registerRequest: RegisterRequest(
            (b) => b
              ..email = phoneShape ? null : email
              ..password = password
              ..role = wireRole
              ..firstName = firstName
              ..lastName = lastName
              ..phoneNumber = phoneShape ? null : trimmedPhone
              ..registrationTicket = registrationTicket
              ..businessName = trimmedBusiness
              // Phase 443 — consent triple, all-or-nothing.
              ..termsAccepted = termsAccepted ? true : null
              ..termsVersion = termsAccepted ? kTermsVersion : null
              ..privacyPolicyVersion = termsAccepted
                  ? kPrivacyPolicyVersion
                  : null,
          ),
        );
        return _parseRegisterResultFromResponse(res.data?.data);
      }
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'register failed (role=${role.toWire}): ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  @override
  Future<void> sendRegistrationCode({required String phone}) async {
    try {
      await _phoneApi.send1(
        registrationOtpSendRequest: RegistrationOtpSendRequest(
          (b) => b..phone = phone,
        ),
      );
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'sendRegistrationCode failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  @override
  Future<String> verifyRegistrationCode({
    required String phone,
    required String code,
    String? socialTicket,
  }) async {
    try {
      final res = await _phoneApi.verify1(
        registrationOtpVerifyRequest: RegistrationOtpVerifyRequest(
          (b) => b
            ..phone = phone
            ..code = code
            // Phase 676 (B672 D4b) — null for every password registration.
            ..socialTicket = socialTicket,
        ),
      );
      final String? ticket = res.data?.data?.registrationTicket;
      if (ticket == null || ticket.isEmpty) {
        throw const UnknownFailure(
          cause: 'verifyRegistrationCode: response without a ticket',
        );
      }
      return ticket;
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'verifyRegistrationCode failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  /// Pure HTTP (M688 D9): the refresh lock belongs to `refreshAndStore`.
  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    try {
      // HIGH-1 (mobile-security 2026-05-24): X-No-Retry prevents
      // RefreshInterceptor from re-intercepting a 401 response from
      // /auth/refresh and issuing a redundant second refresh with the
      // same already-expired token. The header is checked by
      // RefreshInterceptor.onError() before attempting any refresh.
      final res = await _authApi.refresh(
        refreshRequest: RefreshRequest((b) => b..refreshToken = refreshToken),
        headers: const {'X-No-Retry': 'true'},
      );
      final dto = res.data!.data!;
      return AuthTokens(
        accessToken: dto.accessToken!,
        refreshToken: dto.refreshToken!,
      );
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'refresh failed',
          name: 'auth.repository',
          level: 1000,
          error: '${e.type} ${e.response?.statusCode}',
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  @override
  Future<User> me() async {
    try {
      // MEDIUM fix (mobile-security): X-No-Retry prevents RefreshInterceptor
      // from intercepting a 401 on /users/me and issuing a second refresh when
      // me() is called right after obtaining a fresh access token (e.g. during
      // login or verifyEmail). Without this header a clock-skew / split-brain
      // 401 on /users/me would destroy the just-created session via logout().
      // The flag is unconditional, matching the pattern in refresh(), although
      // the token is not always fresh: a 401 reaches the caller as it is, and
      // `AuthNotifier.refreshUser(force: true)` handles it itself.
      final res = await _userApi.getMe(headers: const {'X-No-Retry': 'true'});
      return UserMapper.fromProfileDto(res.data!.data!);
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'me failed',
          name: 'auth.repository',
          level: 1000,
          error: '${e.type} ${e.response?.statusCode}',
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  @override
  Future<void> logout({required String refreshToken}) async {
    // M688 (D4, B687 D11) — the refresh token in the body is the credential;
    // [AuthInterceptor] adds the Bearer. Sent through [_dio] with a plain map
    // body (the generated client's `LogoutRequest` is not used here).
    // Best-effort: the caller wipes local storage whatever happens here.
    final Dio? dio = _dio;
    if (dio == null) return;
    try {
      await dio.post<void>(
        _logoutPath,
        data: <String, String>{'refreshToken': refreshToken},
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        log(
          'logout server call failed (tolerated): ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
        );
      }
    }
  }

  @override
  Future<void> revokeIssuedSession(AuthTokens pair) async {
    // M688 (D7) — fire-and-forget: EVERY error is caught here, since an escaped
    // one would carry `requestOptions` (Bearer + refresh token) to the zone
    // handler. Only the type (and status) is ever logged.
    try {
      final Dio? dio = _refreshDio;
      if (dio == null) return;
      await dio.post<void>(
        _logoutPath,
        data: <String, String>{'refreshToken': pair.refreshToken},
        options: Options(
          headers: <String, String>{
            'Authorization': 'Bearer ${pair.accessToken}',
          },
        ),
      );
    } catch (e) {
      final int? status = e is DioException ? e.response?.statusCode : null;
      log(
        'issued session not revoked: ${e.runtimeType} ${status ?? ''}',
        name: 'auth.repository',
        level: 900,
      );
    }
  }

  static const String _logoutPath = '/api/v1/auth/logout';

  // ---------------------------------------------------------------------------
  // OTP / email verification — backend Phase 1.5 + 1.6
  // ---------------------------------------------------------------------------

  /// Posts the 6-digit [otp] to `POST /api/v1/auth/verify-email`.
  ///
  /// Backend Phase 1.5 contract (locked):
  ///   Request:  `{"email": "...", "code": "123456"}`  — wire field is `code`,
  ///             not `otp`. The mobile param name stays `otp` to match the
  ///             HTML mockup vocabulary; only the body field is `code`.
  ///   Success:  `ApiResponse<AuthResponse>` flat envelope — identical shape
  ///             to /auth/login.
  @override
  Future<(User, AuthTokens)> verifyEmail({
    required String email,
    required String otp,
  }) async {
    try {
      final res = await _authApi.verifyEmail(
        verifyEmailRequest: VerifyEmailRequest(
          (b) => b
            ..email = email
            ..code = otp,
        ),
      );
      // 2xx received — the OTP is consumed and the user is verified
      // server-side. Any throw below is a CLIENT mapping defect, never a
      // failed verification (invite-accept post-success design, 2026-09-01).
      try {
        final dto = res.data!.data!;
        return (
          UserMapper.fromAuthResponse(dto),
          AuthTokens(
            accessToken: dto.accessToken!,
            refreshToken: dto.refreshToken!,
          ),
        );
      } catch (e, st) {
        if (kDebugMode) {
          log(
            'verifyEmail response unusable',
            name: 'auth.repository',
            level: 1000,
            error: e,
            stackTrace: st,
          );
        }
        throw ResponseUnusableFailure(cause: e);
      }
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'verifyEmail failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  /// Posts to `POST /api/v1/auth/resend-verification`.
  ///
  /// Backend Phase 1.6 contract (locked): returns void — the mobile layer
  /// does not need any field from the body.
  @override
  Future<void> resendVerificationCode({required String email}) async {
    try {
      await _authApi.resendVerification(
        resendVerificationRequest: ResendVerificationRequest(
          (b) => b..email = email,
        ),
      );
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'resendVerificationCode failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  // ---------------------------------------------------------------------------
  // Password reset — backend Phase 11.2 (request) + 11.3 (confirm)
  // ---------------------------------------------------------------------------

  /// Posts to `POST /auth/forgot-password`.
  ///
  /// Backend Phase 11.2 contract (locked): ALWAYS returns a generic 200
  /// regardless of whether the email is known — anti-enumeration.
  ///
  /// SECURITY: the request body (`{identifier}`) is redacted by
  /// [LoggingInterceptor] because `/auth/forgot-password` is in [kAuthPaths].
  ///
  /// M517 (AUTH-D18) — sends `identifier` (phone or email as typed), never
  /// the legacy `email` field.
  @override
  Future<void> requestPasswordReset(String identifier) async {
    try {
      await _authApi.forgotPassword(
        forgotPasswordRequest: ForgotPasswordRequest(
          (b) => b..identifier = identifier,
        ),
      );
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'requestPasswordReset failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  /// Posts to `POST /users/me/change-password/request-otp` (authenticated).
  ///
  /// Unlike [requestPasswordReset], the backend DOES surface the per-account
  /// resend cooldown as a 429 here (no anti-enumeration concern for an
  /// authenticated caller) — [ErrorMapperInterceptor] maps it to
  /// [ResendThrottledFailure].
  @override
  Future<void> requestChangePasswordOtp() async {
    try {
      await _userApi.requestChangePasswordOtp();
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'requestChangePasswordOtp failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  /// Posts to `POST /auth/verify-password-reset-otp`.
  ///
  /// Backend Phase A3 contract: success returns `{resetTicket}`; a 400 with a
  /// typed `data.code` (`INVALID_CODE` / `CODE_EXPIRED`) is mapped by
  /// [ErrorMapperInterceptor] to [PasswordResetOtpFailure], mirroring
  /// [verifyEmail]'s own typed-code handling.
  @override
  Future<String> verifyPasswordResetOtp({
    required String identifier,
    required String code,
  }) async {
    try {
      final res = await _authApi.verifyPasswordResetOtp(
        verifyPasswordResetOtpRequest: VerifyPasswordResetOtpRequest(
          (b) => b
            ..identifier = identifier
            ..code = code,
        ),
      );
      final ticket = res.data?.data?.resetTicket;
      if (ticket == null || ticket.isEmpty) {
        throw const UnknownFailure(
          cause: 'verifyPasswordResetOtp: missing resetTicket in response',
        );
      }
      return ticket;
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'verifyPasswordResetOtp failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  // ---------------------------------------------------------------------------
  // M517 — signed-in phone add / change + notifications email (B516)
  // ---------------------------------------------------------------------------

  @override
  Future<void> sendPhoneCode({required String phone}) => _contactCall(
    'sendPhoneCode',
    () => _contactApi.sendPhoneCode(
      registrationOtpSendRequest: RegistrationOtpSendRequest(
        (b) => b..phone = phone,
      ),
    ),
  );

  @override
  Future<void> verifyPhoneCode({
    required String phone,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
  }) => _contactCall(
    'verifyPhoneCode',
    () => _contactApi.verifyPhoneCode(
      phoneChangeVerifyRequest: PhoneChangeVerifyRequest(
        (b) => b
          ..phone = phone
          ..code = code
          ..currentPassword = currentPassword
          ..reauthToken = _stepUpReauth(
            reauthToken,
            reauthProvider,
          )?.toBuilder(),
      ),
    ),
  );

  @override
  Future<void> requestNotificationEmailCode({required String email}) =>
      _contactCall(
        'requestNotificationEmailCode',
        () => _contactApi.requestEmailCode(
          resendVerificationRequest: ResendVerificationRequest(
            (b) => b..email = email,
          ),
        ),
      );

  @override
  Future<void> verifyNotificationEmailCode({
    required String email,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
  }) => _contactCall(
    'verifyNotificationEmailCode',
    () => _contactApi.verifyEmailCode(
      notificationEmailVerifyRequest: NotificationEmailVerifyRequest(
        (b) => b
          ..email = email
          ..code = code
          ..currentPassword = currentPassword
          ..reauthToken = _stepUpReauth(
            reauthToken,
            reauthProvider,
          )?.toBuilder(),
      ),
    ),
  );

  /// The wire `reauthToken` for a provider step-up [token]; `null` when none.
  /// [provider] defaults to Google (the only step-up before M678); an Apple-only
  /// account steps up with Apple (AUTH-108).
  static ReauthTokenDto? _stepUpReauth(
    String? token,
    SocialProvider? provider,
  ) => token == null
      ? null
      : ReauthTokenDto(
          (b) => b
            ..provider = switch (provider ?? SocialProvider.google) {
              SocialProvider.google => ReauthTokenDtoProviderEnum.GOOGLE,
              SocialProvider.apple => ReauthTokenDtoProviderEnum.APPLE,
            }
            ..token = token,
        );

  /// One error funnel for the four contact calls: a [DioException] becomes
  /// its typed [Failure]; the log line names the call, never the body (it
  /// carries a phone / email / code / password).
  Future<void> _contactCall(
    String name,
    Future<Object?> Function() call,
  ) async {
    try {
      await call();
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          '$name failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  /// Posts to `POST /auth/reset-password`.
  ///
  /// Backend Phase 11.3 / A3 contract (locked): success → generic 200; no
  /// auto-login by design. 400 → mapped to [ResetTokenInvalidFailure] so
  /// the screen renders its "link invalid or expired" state.
  ///
  /// SECURITY: the request body carries the single-use reset ticket + the new
  /// password — both PII. `/auth/reset-password` is redacted by
  /// [LoggingInterceptor]; debug logs here are sanitised to Dio type + status.
  @override
  Future<void> confirmPasswordReset({
    required String resetTicket,
    required String newPassword,
  }) async {
    try {
      await _authApi.resetPassword(
        resetPasswordRequest: ResetPasswordRequest(
          (b) => b
            ..resetTicket = resetTicket
            ..newPassword = newPassword,
        ),
      );
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'confirmPasswordReset failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      final failure = _mapDioException(e);
      // The backend returns a generic 400 for invalid / used / expired
      // tickets. The interceptor surfaces that as a ValidationFailure;
      // re-map it to the dedicated invalid-ticket failure the screen renders
      // as its recovery state.
      if (failure is ValidationFailure) {
        throw ResetTokenInvalidFailure(cause: failure.cause);
      }
      throw failure;
    }
  }

  // ---------------------------------------------------------------------------
  // Invite flow — backend Phase 2.20
  // ---------------------------------------------------------------------------

  /// Validates an invite token against `GET /auth/invite/validate?token=<token>`.
  ///
  /// The generated API returns [ApiResponseInvitePreviewResponse] with
  /// [InvitePreviewResponse] as the payload. The role is a typed
  /// [InvitePreviewResponseRoleEnum] whose [name] is the wire string.
  @override
  Future<InviteDetails> validateInvite({required String token}) async {
    try {
      final res = await _authApi.validateInvite(token: token);
      final dto = res.data!.data!;
      final UserRole role;
      try {
        role = UserRole.fromWire(dto.role!.name);
      } catch (_) {
        throw const UnknownFailure(cause: 'invite validate: unknown role');
      }
      // B520 (AUTH-21) — masked phone + salon name; no email branch remains.
      return InviteDetails(
        phoneMasked: dto.phoneMasked ?? '',
        salonName: dto.salonName ?? '',
        role: role,
        expiresAt: dto.expiresAt!,
      );
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'validateInvite failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      final failure = _mapDioException(e);
      // 400 / 404 from the backend mean "invalid or expired invite" — normalise
      // both to ValidationFailure so notifier and screen handle one type only.
      if (failure is NotFoundFailure) {
        throw ValidationFailure(
          fieldErrors: const <String, String>{},
          cause: failure.cause,
        );
      }
      throw failure;
    }
  }

  /// Accepts an invite via `POST /auth/invite/accept`.
  ///
  /// SECURITY: the request body carries the single-use invite token plus
  /// the new password — both are PII. `/auth/invite/accept` is redacted by
  /// [LoggingInterceptor] (starts with `/auth/`). Debug logs are sanitised.
  @override
  Future<(User, AuthTokens)> acceptInvite({
    required String token,
    String? password,
    String? socialTicket,
    required String firstName,
    required String lastName,
    String? phoneNumber,
    bool termsAccepted = false,
    String? registrationTicket,
  }) async {
    try {
      final trimmedPhone = phoneNumber?.trim() ?? '';
      // M521 (B520) — the ticket proves the phone; the number is not resent.
      final bool phoneShape = registrationTicket != null;
      final res = await _authApi.acceptInvite(
        inviteAcceptRequest: InviteAcceptRequest(
          (b) => b
            ..token = token
            // Phase 676 (AUTH-104) — exactly one of password / socialTicket.
            ..password = password
            ..socialTicket = socialTicket
            ..firstName = firstName
            ..lastName = lastName
            ..phoneNumber = phoneShape ? null : trimmedPhone
            ..registrationTicket = registrationTicket
            // Phase 443 — consent triple, all-or-nothing.
            ..termsAccepted = termsAccepted ? true : null
            ..termsVersion = termsAccepted ? kTermsVersion : null
            ..privacyPolicyVersion = termsAccepted
                ? kPrivacyPolicyVersion
                : null,
        ),
      );
      // 2xx received — the invite token is consumed and the user row exists.
      // Any throw below is a CLIENT mapping defect, never a failed accept
      // (invite-accept post-success design, 2026-09-01): a raw TypeError here
      // must never be allowed to escape unmapped and read to the caller as
      // "nothing happened" when the server already committed.
      try {
        final dto = res.data!.data!;
        return (
          UserMapper.fromAuthResponse(dto),
          AuthTokens(
            accessToken: dto.accessToken!,
            refreshToken: dto.refreshToken!,
          ),
        );
      } catch (e, st) {
        if (kDebugMode) {
          log(
            'acceptInvite response unusable',
            name: 'auth.repository',
            level: 1000,
            error: e,
            stackTrace: st,
          );
        }
        throw ResponseUnusableFailure(cause: e);
      }
    } on DioException catch (e, st) {
      if (kDebugMode) {
        log(
          'acceptInvite failed: ${e.type} ${e.response?.statusCode}',
          name: 'auth.repository',
          level: 900,
          stackTrace: st,
        );
      }
      throw _mapDioException(e);
    }
  }

  // ---------------------------------------------------------------------------
  // Phase 676 — social sign-in
  // ---------------------------------------------------------------------------

  @override
  Future<SocialSignInResult> socialSignIn({
    required SocialProvider provider,
    required String idToken,
    String? authorizationCode,
    String? rawNonce,
    String? givenName,
    String? familyName,
  }) async {
    try {
      final Response<ApiResponseSocialSignInResponse> res = switch (provider) {
        SocialProvider.google => await _socialApi.socialGoogleSignIn(
          googleSignInRequest: GoogleSignInRequest((b) => b..idToken = idToken),
        ),
        SocialProvider.apple => await _socialApi.appleSignIn(
          appleSignInRequest: AppleSignInRequest(
            (b) => b
              ..identityToken = idToken
              ..authorizationCode = authorizationCode
              ..rawNonce = rawNonce
              ..givenName = _blankToNull(givenName)
              ..familyName = _blankToNull(familyName),
          ),
        ),
      };
      return _parseSocialSignIn(res.data?.data);
    } on DioException catch (e, st) {
      _logDio('socialSignIn', e, st);
      final Failure failure = _mapDioException(e);
      // M688 (M-E4) — a 401 that is not SOCIAL_TOKEN_INVALID (an inactive
      // account, AUTH-111) is a failed sign-in, never an expired session.
      if (failure is UnauthorizedFailure) {
        throw SocialAuthFailure(
          code: SocialAuthErrorCode.failed,
          provider: provider,
          cause: failure.cause,
        );
      }
      throw failure;
    }
  }

  @override
  Future<String> appleNonce() async {
    try {
      final res = await _socialApi.appleNonce();
      final String? nonce = res.data?.data?.nonce;
      if (nonce == null || nonce.isEmpty) {
        throw const ResponseUnusableFailure(cause: 'appleNonce: no nonce');
      }
      return nonce;
    } on DioException catch (e, st) {
      _logDio('appleNonce', e, st);
      throw _mapDioException(e);
    }
  }

  static String? _blankToNull(String? v) {
    final String t = (v ?? '').trim();
    return t.isEmpty ? null : t;
  }

  @override
  Future<(User, AuthTokens)> socialRegister({
    required String socialTicket,
    required String registrationTicket,
    required UserRole role,
    required String firstName,
    required String lastName,
    String? businessName,
    required bool termsAccepted,
  }) async {
    final SocialRegisterRequestRoleEnum wireRole = switch (role) {
      UserRole.client => SocialRegisterRequestRoleEnum.CLIENT,
      UserRole.salonOwner => SocialRegisterRequestRoleEnum.SALON_OWNER,
      UserRole.independentMaster =>
        SocialRegisterRequestRoleEnum.INDEPENDENT_MASTER,
      _ => throw const UnknownFailure(
        cause: 'socialRegister: unsupported role',
      ),
    };
    try {
      final res = await _socialApi.socialRegister(
        socialRegisterRequest: SocialRegisterRequest(
          (b) => b
            ..socialTicket = socialTicket
            ..registrationTicket = registrationTicket
            ..role = wireRole
            ..firstName = firstName.trim()
            ..lastName = lastName.trim()
            ..businessName = role == UserRole.salonOwner
                ? businessName?.trim()
                : null
            // Phase 443 / AUTH-26 — the consent triple, all-or-nothing.
            ..termsAccepted = termsAccepted ? true : null
            ..termsVersion = termsAccepted ? kTermsVersion : null
            ..privacyPolicyVersion = termsAccepted
                ? kPrivacyPolicyVersion
                : null,
        ),
      );
      return _authPair(res.data?.data);
    } on DioException catch (e, st) {
      _logDio('socialRegister', e, st);
      throw _mapDioException(e);
    }
  }

  @override
  Future<(User, AuthTokens)> socialLinkLogin({
    required String socialTicket,
    required String identifier,
    required String password,
  }) async {
    try {
      final res = await _socialApi.socialLinkLogin(
        socialLinkLoginRequest: SocialLinkLoginRequest(
          (b) => b
            ..socialTicket = socialTicket
            ..identifier = identifier
            ..password = password,
        ),
      );
      return _authPair(res.data?.data);
    } on DioException catch (e, st) {
      _logDio('socialLinkLogin', e, st);
      final Failure failure = _mapDioException(e);
      // A wrong password is a deterministic credential error, exactly as on
      // `/auth/login` (AUTH-102: "checked exactly like AUTH-08"). The 401 is on
      // a public route, so it never triggers refresh or a forced logout (D11).
      if (failure is UnauthorizedFailure && !failure.emailNotVerified) {
        throw InvalidCredentialsFailure(cause: failure.cause);
      }
      throw failure;
    }
  }

  // ---------------------------------------------------------------------------
  // Phase 677 — sign-in methods («Вхід і безпека»)
  // ---------------------------------------------------------------------------

  @override
  Future<List<LinkedIdentity>> identities() async {
    try {
      final res = await _methodsApi.listIdentities();
      return <LinkedIdentity>[
        for (final IdentityResponse dto
            in res.data?.data ?? <IdentityResponse>[])
          ?_identityOf(dto),
      ];
    } on DioException catch (e, st) {
      _logDio('identities', e, st);
      throw _mapDioException(e);
    }
  }

  @override
  Future<LinkedIdentity> linkGoogle({
    required String idToken,
    required StepUp stepUp,
  }) async {
    try {
      final res = await _methodsApi.linkGoogleIdentity(
        linkIdentityRequest: LinkIdentityRequest(
          (b) => b
            ..idToken = idToken
            ..currentPassword = stepUp is PasswordStepUp
                ? stepUp.password
                : null
            ..reauthToken = _reauthOf(stepUp)?.toBuilder(),
        ),
      );
      final IdentityResponse? dto = res.data?.data;
      final LinkedIdentity? identity = dto == null ? null : _identityOf(dto);
      if (identity == null) {
        throw const ResponseUnusableFailure(cause: 'linkGoogle: no identity');
      }
      return identity;
    } on DioException catch (e, st) {
      _logDio('linkGoogle', e, st);
      throw _mapDioException(e);
    }
  }

  @override
  Future<LinkedIdentity> linkApple({
    required String identityToken,
    required StepUp stepUp,
    String? authorizationCode,
    String? rawNonce,
  }) async {
    try {
      final res = await _methodsApi.linkAppleIdentity(
        linkAppleRequest: LinkAppleRequest(
          (b) => b
            ..identityToken = identityToken
            ..authorizationCode = authorizationCode
            ..rawNonce = rawNonce
            ..currentPassword = stepUp is PasswordStepUp
                ? stepUp.password
                : null
            ..reauthToken = _reauthOf(stepUp)?.toBuilder(),
        ),
      );
      final IdentityResponse? dto = res.data?.data;
      final LinkedIdentity? identity = dto == null ? null : _identityOf(dto);
      if (identity == null) {
        throw const ResponseUnusableFailure(cause: 'linkApple: no identity');
      }
      return identity;
    } on DioException catch (e, st) {
      _logDio('linkApple', e, st);
      throw _mapDioException(e);
    }
  }

  @override
  Future<AuthTokens> unlinkIdentity({
    required SocialProvider provider,
    required StepUp stepUp,
  }) async {
    try {
      final res = await _methodsApi.unlinkIdentity(
        // M688 (D9) — the caller holds the refresh lock: a 401 must come back
        // untouched, never wait on the lock this very call holds.
        headers: const {'X-No-Retry': 'true'},
        provider: provider.wire,
        unlinkIdentityRequest: UnlinkIdentityRequest(
          (b) => b
            ..currentPassword = stepUp is PasswordStepUp
                ? stepUp.password
                : null
            ..reauthToken = _reauthOf(stepUp)?.toBuilder(),
        ),
      );
      final AuthResponse? dto = res.data?.data;
      final String? access = dto?.accessToken;
      final String? refresh = dto?.refreshToken;
      if (access == null || refresh == null) {
        throw const ResponseUnusableFailure(
          cause: 'unlink: response without tokens',
        );
      }
      return AuthTokens(accessToken: access, refreshToken: refresh);
    } on DioException catch (e, st) {
      _logDio('unlinkIdentity', e, st);
      throw _mapDioException(e);
    }
  }

  static ReauthTokenDto? _reauthOf(StepUp stepUp) => switch (stepUp) {
    PasswordStepUp() => null,
    ReauthStepUp(:final SocialProvider provider, :final String token) =>
      ReauthTokenDto(
        (b) => b
          ..provider = switch (provider) {
            SocialProvider.google => ReauthTokenDtoProviderEnum.GOOGLE,
            SocialProvider.apple => ReauthTokenDtoProviderEnum.APPLE,
          }
          ..token = token,
      ),
  };

  /// `null` for a row whose provider this build does not know (never throws).
  static LinkedIdentity? _identityOf(IdentityResponse dto) {
    final SocialProvider? provider = SocialProvider.tryParse(
      knownEnumName(dto.provider),
    );
    if (provider == null) return null;
    return LinkedIdentity(
      provider: provider,
      maskedEmail: dto.email,
      linkedAt: dto.linkedAt,
      // M690 (D1) — only an explicit ADOPTED counts.
      emailOutcome: dto.emailOutcome == IdentityResponseEmailOutcomeEnum.ADOPTED
          ? EmailOutcome.adopted
          : EmailOutcome.unchanged,
    );
  }

  /// Splits `suggestedName` ("Олена Коваль") into first / last on the first
  /// space (B672 D12); either part may be empty.
  static (String, String) splitSuggestedName(String? suggestedName) {
    final String name = (suggestedName ?? '').trim();
    if (name.isEmpty) return ('', '');
    final int space = name.indexOf(RegExp(r'\s'));
    if (space == -1) return (name, '');
    return (name.substring(0, space), name.substring(space + 1).trim());
  }

  SocialSignInResult _parseSocialSignIn(SocialSignInResponse? data) {
    final SocialSignInResponseOutcomeEnum? outcome = data?.outcome;
    if (data == null || outcome == null) {
      throw const ResponseUnusableFailure(cause: 'socialSignIn: no outcome');
    }
    switch (outcome) {
      case SocialSignInResponseOutcomeEnum.SIGNED_IN:
        final (User user, AuthTokens tokens) = _authPair(data.auth);
        return SocialSignInResult.signedIn(user: user, tokens: tokens);
      case SocialSignInResponseOutcomeEnum.SIGNUP_REQUIRED:
        final String? ticket = data.socialTicket;
        if (ticket == null || ticket.isEmpty) {
          throw const ResponseUnusableFailure(
            cause: 'socialSignIn: signup without a ticket',
          );
        }
        final (String first, String last) = splitSuggestedName(
          data.suggestedName,
        );
        return SocialSignInResult.signupRequired(
          ticket: ticket,
          firstName: first,
          lastName: last,
          maskedEmail: data.maskedEmail ?? '',
        );
      case SocialSignInResponseOutcomeEnum.ACCOUNT_EXISTS:
        final String? ticket = data.socialTicket;
        if (ticket == null || ticket.isEmpty) {
          throw const ResponseUnusableFailure(
            cause: 'socialSignIn: exists without a ticket',
          );
        }
        return SocialSignInResult.accountExists(
          ticket: ticket,
          maskedEmail: data.maskedEmail ?? '',
        );
      default:
        // `unknown_default_open_api` (a newer server outcome this build does
        // not know): never guess — surface a generic failure.
        throw const ResponseUnusableFailure(
          cause: 'socialSignIn: unknown outcome',
        );
    }
  }

  /// Maps an [AuthResponse] to the session pair; a missing field is a client
  /// mapping defect, not a server failure.
  (User, AuthTokens) _authPair(AuthResponse? dto) {
    final String? access = dto?.accessToken;
    final String? refresh = dto?.refreshToken;
    if (dto == null || access == null || refresh == null) {
      throw const ResponseUnusableFailure(
        cause: 'social auth response without tokens',
      );
    }
    return (
      UserMapper.fromAuthResponse(dto),
      AuthTokens(accessToken: access, refreshToken: refresh),
    );
  }

  void _logDio(String op, DioException e, StackTrace st) {
    if (kDebugMode) {
      log(
        '$op failed: ${e.type} ${e.response?.statusCode}',
        name: 'auth.repository',
        level: 900,
        stackTrace: st,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Inspects a registration response payload and returns the appropriate
  /// [RegisterResult] variant.
  ///
  /// The backend returns two shapes:
  ///   Phone-first (B514, `registrationTicket` sent):
  ///     data = { message, email: null, auth: { accessToken, refreshToken,
  ///              userId, role, … } } → [AuthenticatedRegisterResult].
  ///   Legacy email:
  ///     data = { message, email } → [VerificationRequired].
  RegisterResult _parseRegisterResultFromResponse(RegistrationResponse? data) {
    final AuthResponse? auth = data?.auth;
    if (auth != null) {
      final String? access = auth.accessToken;
      final String? refresh = auth.refreshToken;
      if (access == null || refresh == null || auth.userId == null) {
        throw const UnknownFailure(
          cause: 'unexpected register response shape (auth without tokens)',
        );
      }
      return RegisterResult.authenticated(
        user: UserMapper.fromAuthResponse(auth),
        tokens: AuthTokens(accessToken: access, refreshToken: refresh),
      );
    }
    final String? email = data?.email;
    if (email != null && email.isNotEmpty) {
      return RegisterResult.verificationRequired(email: email);
    }
    throw const UnknownFailure(
      cause: 'unexpected register response shape (no auth, no email)',
    );
  }

  /// Maps a [DioException] to a typed [Failure].
  ///
  /// If [ErrorMapperInterceptor] has already attached a [Failure] as
  /// `e.error`, that value is re-thrown directly. Otherwise a catch-all
  /// [UnknownFailure] is returned. Raw [DioException] must never escape this
  /// class.
  Failure _mapDioException(DioException e) {
    if (e.error is Failure) return e.error as Failure;
    return UnknownFailure(cause: e);
  }
}
