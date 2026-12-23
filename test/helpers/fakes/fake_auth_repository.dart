import 'dart:async';
// Fake [AuthRepository] for widget and unit tests.
//
// Captures calls to login/register so tests can assert which arguments were
// passed. Configure responses via the settable fields below.
// Default behaviour: throws [UnimplementedError] for any un-configured method.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/invite_details.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/register_result.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/domain/step_up.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';

/// In-memory [AuthRepository] implementation for tests.
///
/// Assign [loginResult], [registerResult], etc. before the action under test.
/// Use [loginCalls] etc. to assert which arguments were passed.
final class FakeAuthRepository implements AuthRepository {
  // ---------------------------------------------------------------------------
  // Configurable responses
  // ---------------------------------------------------------------------------

  /// Return value for the next [login] call. May be a [Failure] to throw.
  Object? loginResult;

  /// Return value for the next [registerIndependentMaster] call.
  Object? registerResult;

  /// Return value for the next [refresh] call.
  Object? refreshResult;

  /// Number of [refresh] calls.
  int refreshCallCount = 0;

  /// Return value for the next [me] call.
  Object? meResult;

  /// The first N [me] calls throw a [NetworkFailure], then [meResult] applies.
  int meFailuresBeforeResult = 0;

  /// When non-null, [me] awaits this future before inspecting [meResult].
  ///
  /// Set to a non-completing Future (e.g. `Completer<void>().future`) to park
  /// `AuthNotifier.build()` inside its cold-start `repo.me()` await, holding
  /// `authProvider` in [AsyncLoading] with `coldStartAccessToken` populated —
  /// the window `interceptor_chain_test.dart` drives the stale-bearer replay
  /// regression through. Mirrors [resendDelay] / [requestPasswordResetDelay].
  Future<void>? meDelay;

  /// Whether [logout] should throw.
  bool logoutThrows = false;

  /// When non-null, [logout] awaits a FRESHLY-CONSTRUCTED
  /// `Future.delayed(logoutDelayDuration)` before returning / throwing.
  ///
  /// Deliberately a [Duration], NOT a pre-built [Future] (unlike [meDelay] /
  /// [resendDelay], which use `Completer<void>().future` — a Completer never
  /// fires on its own, so eager construction is harmless). A pre-built
  /// `Future.delayed(...)` starts its timer at CONSTRUCTION time. Under
  /// `testWidgets`' FakeAsync zone, any `tester.pump(duration)` calls between
  /// building the fake and the code path that actually awaits the future
  /// advance the same fake clock — so a delay built long before `logout()`
  /// runs can already have fired by the time it is awaited, silently turning
  /// an intended "slow logout" repro into a no-op. Building the `Future.delayed`
  /// lazily inside [logout] (below) starts the timer exactly when the call
  /// happens, matching real device latency.
  Duration? logoutDelayDuration;

  /// Return value for the next [verifyEmail] call.
  ///
  /// Accepted values:
  ///   - `null`               → success with default user + tokens.
  ///   - `(User, AuthTokens)` → success with these specific values.
  ///   - `Failure`            → thrown to simulate a backend error
  ///                            (e.g. [VerificationFailure] with INVALID_CODE).
  Object? verifyEmailResult;

  /// Return value for the next [resendVerificationCode] call.
  ///
  /// Accepted values:
  ///   - `null`     → success (no return value).
  ///   - `Failure`  → thrown to simulate a backend error
  ///                  (e.g. [ResendThrottledFailure]).
  Object? resendVerificationResult;

  /// When non-null, [resendVerificationCode] awaits this future before
  /// inspecting [resendVerificationResult]. Set to a non-completing Future
  /// (e.g. `Completer<void>().future`) to block the call indefinitely in
  /// tests that need to inspect the optimistic intermediate UI state.
  Future<void>? resendDelay;

  /// Return value for the next [requestPasswordReset] call.
  ///
  /// Accepted values:
  ///   - `null`     → generic success (no return value).
  ///   - `Failure`  → thrown to simulate a transport / server error.
  Object? requestPasswordResetResult;

  /// Return value for the next [requestChangePasswordOtp] call.
  ///
  /// Accepted values:
  ///   - `null`     → generic success (no return value).
  ///   - `Failure`  → thrown to simulate a backend error
  ///                  (e.g. [ResendThrottledFailure]).
  Object? requestChangePasswordOtpResult;

  /// When non-null, [requestChangePasswordOtp] awaits this future before
  /// inspecting [requestChangePasswordOtpResult]. Set to a non-completing
  /// Future (e.g. `Completer<void>().future`) to block the call indefinitely
  /// in tests that need to inspect the optimistic intermediate (loading) UI
  /// state — e.g. the `SettingsRow(loading: ...)` spinner.
  Future<void>? requestChangePasswordOtpDelay;

  /// Return value for the next [verifyPasswordResetOtp] call.
  ///
  /// Accepted values:
  ///   - `null`     → success with a default reset ticket.
  ///   - `String`   → success with this specific reset ticket.
  ///   - `Failure`  → thrown to simulate a backend error
  ///                  (e.g. [PasswordResetOtpFailure]).
  Object? verifyPasswordResetOtpResult;

  /// Return value for the next [confirmPasswordReset] call.
  ///
  /// Accepted values:
  ///   - `null`     → success (no return value).
  ///   - `Failure`  → thrown to simulate a backend error
  ///                  (e.g. [ResetTokenInvalidFailure]).
  Object? confirmPasswordResetResult;

  /// When non-null, [confirmPasswordReset] awaits this future before
  /// inspecting [confirmPasswordResetResult]. Set to a non-completing Future
  /// (e.g. `Completer<void>().future`) to block the call indefinitely in
  /// tests that need to inspect the optimistic intermediate (loading) state.
  Future<void>? confirmPasswordResetDelay;

  /// When non-null, [requestPasswordReset] awaits this future before
  /// inspecting [requestPasswordResetResult]. Set to a non-completing Future
  /// (e.g. `Completer<void>().future`) to block the call indefinitely in
  /// tests that need to inspect the optimistic intermediate (loading) state.
  Future<void>? requestPasswordResetDelay;

  /// Return value for the next [validateInvite] call.
  ///
  /// Accepted values:
  ///   - `null`          → success with [_defaultInvite].
  ///   - [InviteDetails] → success with these specific values.
  ///   - [Failure]       → thrown to simulate an invalid/expired token.
  Object? validateInviteResult;

  /// Return value for the next [acceptInvite] call.
  ///
  /// Accepted values:
  ///   - `null`               → success with default user + tokens.
  ///   - `(User, AuthTokens)` → success with these specific values.
  ///   - [Failure]            → thrown to simulate a backend error.
  Object? acceptInviteResult;

  // ---------------------------------------------------------------------------
  // Captured calls (for assertion in tests)
  // ---------------------------------------------------------------------------

  final List<({String email, String password})> loginCalls = [];
  final List<
    ({
      String email,
      String password,
      String firstName,
      String lastName,
      UserRole role,
      String? businessName,
      String? address,
      String? phone,
      String? registrationTicket,
    })
  >
  registerCalls = [];

  /// M515 — captured `sendRegistrationCode` phones.
  final List<String> sendRegistrationCodeCalls = [];

  /// M515 — a [Failure] to throw from `sendRegistrationCode`; `null` = OK.
  Failure? sendRegistrationCodeFailure;

  /// M515 — captured `verifyRegistrationCode` calls.
  final List<({String phone, String code})> verifyRegistrationCodeCalls = [];

  /// M515 — `verifyRegistrationCode` result: a [Failure] to throw, else the
  /// ticket string (default `ticket-1`).
  Object verifyRegistrationCodeResult = 'ticket-1';
  int logoutCallCount = 0;

  /// Captured call count for [me] (cold-start profile load + [refreshUser]).
  int meCallCount = 0;

  /// Captured arguments for each [verifyEmail] call.
  /// Tests can assert `verifyEmailCalls.first.email` / `.otp`.
  final List<({String email, String otp})> verifyEmailCalls = [];

  /// Captured arguments for each [resendVerificationCode] call.
  /// Tests can assert `resendCalls.first.email` (backlog row 164).
  final List<({String email})> resendCalls = [];

  /// Captured arguments for each [requestPasswordReset] call. The field is
  /// still named `email` (pre-M517 tests read it); since M517 it holds the
  /// phone-or-email identifier as typed.
  final List<({String email})> requestPasswordResetCalls = [];

  /// Captured call count for [requestChangePasswordOtp].
  int requestChangePasswordOtpCallCount = 0;

  /// Captured arguments for each [verifyPasswordResetOtp] call (`email` holds
  /// the M517 identifier — see [requestPasswordResetCalls]).
  final List<({String email, String code})> verifyPasswordResetOtpCalls = [];

  /// M517 — captured `sendPhoneCode` phones; [sendPhoneCodeFailure] is thrown
  /// when set.
  final List<String> sendPhoneCodeCalls = [];
  Failure? sendPhoneCodeFailure;

  /// M517 — captured `verifyPhoneCode` calls; [verifyPhoneCodeFailure] is
  /// thrown when set (else the verify succeeds and, when
  /// [userAfterPhoneVerify] is set, [me] returns it from then on).
  final List<
    ({String phone, String code, String? currentPassword, String? reauthToken})
  >
  verifyPhoneCodeCalls = [];
  Failure? verifyPhoneCodeFailure;
  User? userAfterPhoneVerify;

  /// M517 — captured notifications-email calls + their failures.
  final List<String> requestNotificationEmailCodeCalls = [];
  Failure? requestNotificationEmailCodeFailure;
  final List<
    ({String email, String code, String? currentPassword, String? reauthToken})
  >
  verifyNotificationEmailCodeCalls = [];
  Failure? verifyNotificationEmailCodeFailure;
  User? userAfterEmailVerify;

  /// Captured arguments for each [confirmPasswordReset] call.
  final List<({String resetTicket, String newPassword})>
  confirmPasswordResetCalls = [];

  /// Captured [token] values for each [validateInvite] call.
  final List<String> validateInviteCalls = [];

  /// Captured arguments for each [acceptInvite] call.
  final List<
    ({
      String token,
      String? password,
      String firstName,
      String lastName,
      String? phoneNumber,
    })
  >
  acceptInviteCalls = [];

  /// Phase 443 — `termsAccepted` captured per [registerIndependentMaster] call
  /// (index-aligned with [registerCalls]).
  final List<bool> registerTermsAcceptedCalls = [];

  /// Phase 443 — `termsAccepted` captured per [acceptInvite] call
  /// (index-aligned with [acceptInviteCalls]).
  final List<bool> acceptInviteTermsAcceptedCalls = [];

  /// Phase 676 — `socialTicket` captured per [verifyRegistrationCode] call.
  final List<String?> verifyRegistrationCodeSocialTickets = [];

  /// Phase 676 — `socialTicket` captured per [acceptInvite] call.
  final List<String?> acceptInviteSocialTickets = [];

  /// Phase 676 — result of the next [socialSignIn]: a [SocialSignInResult], or
  /// a [Failure] to throw.
  Object? socialSignInResult;

  /// Phase 676 — captured `(provider, idToken)` per [socialSignIn] call.
  final List<({SocialProvider provider, String idToken})> socialSignInCalls =
      [];

  /// Phase 676 — result of the next [socialRegister] / [socialLinkLogin]: a
  /// `(User, AuthTokens)` or a [Failure] to throw.
  Object? socialRegisterResult;
  Object? socialLinkLoginResult;

  /// M691 — when non-null, [socialRegister] awaits it before answering.
  Future<void>? socialRegisterHold;

  /// M691 — runs while [verifyRegistrationCode] is "on the wire".
  void Function()? onVerifyRegistrationCode;

  /// Phase 676 — captured arguments of [socialRegister] / [socialLinkLogin].
  final List<Map<String, Object?>> socialRegisterCalls = [];
  final List<Map<String, Object?>> socialLinkLoginCalls = [];

  /// Phase 677 — the linked identities [identities] returns (mutated by
  /// [linkGoogle] / [unlinkIdentity]), or a [Failure] in [identitiesResult].
  List<LinkedIdentity> identitiesList = <LinkedIdentity>[];
  Object? identitiesResult;
  int identitiesCalls = 0;

  /// Called at the start of every [identities] call (order assertions).
  void Function()? onIdentities;

  /// When set, [identities] waits for it (an unresolved read).
  Completer<void>? identitiesHold;

  /// Phase 677 — result of the next [linkGoogle] / [unlinkIdentity]: a
  /// [Failure] to throw (null = success).
  Failure? linkGoogleFailure;

  /// M690 — `emailOutcome` the next link answers, the masked identity email it
  /// carries, and the `me()` result after a successful link / unlink (`null` =
  /// [meResult] untouched).
  EmailOutcome linkEmailOutcome = EmailOutcome.unchanged;
  String? linkGoogleMaskedEmail = 'o***@gmail.com';
  String? linkAppleMaskedEmail = 'x@privaterelay.appleid.com';
  User? meAfterLink;
  User? meAfterUnlink;
  Failure? unlinkFailure;

  /// When non-null, [unlinkIdentity] awaits it first (a submit held in flight).
  Future<void>? unlinkDelay;
  AuthTokens unlinkTokens = const AuthTokens(
    accessToken: 'unlink-access',
    refreshToken: 'unlink-refresh',
  );
  final List<({String idToken, StepUp stepUp})> linkGoogleCalls = [];
  final List<({SocialProvider provider, StepUp stepUp})> unlinkCalls = [];

  /// M521 — `registrationTicket` captured per [acceptInvite] call
  /// (index-aligned with [acceptInviteCalls]).
  final List<String?> acceptInviteTicketCalls = [];

  // ---------------------------------------------------------------------------
  // AuthRepository
  // ---------------------------------------------------------------------------

  static final _defaultInvite = InviteDetails(
    phoneMasked: '+380 •• ••• •• 45',
    salonName: 'Salon Lumière',
    role: UserRole.salonMaster,
    expiresAt: DateTime.now().add(const Duration(hours: 48)),
  );

  static const _defaultUser = User(
    id: 'u1',
    email: 'test@example.com',
    role: UserRole.independentMaster,
    firstName: 'Test',
    lastName: 'User',
  );

  static const _defaultTokens = AuthTokens(
    accessToken: 'access-token',
    refreshToken: 'refresh-token',
  );

  @override
  Future<(User, AuthTokens)> login({
    required String identifier,
    required String password,
  }) async {
    loginCalls.add((email: identifier, password: password));
    final result = loginResult;
    if (result is Failure) throw result;
    if (result is (User, AuthTokens)) return result;
    return (_defaultUser, _defaultTokens);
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
    registerTermsAcceptedCalls.add(termsAccepted);
    registerCalls.add((
      email: email ?? '',
      password: password,
      firstName: firstName,
      lastName: lastName,
      role: role,
      businessName: businessName,
      address: address,
      phone: phone,
      registrationTicket: registrationTicket,
    ));
    final result = registerResult;
    if (result is Failure) throw result;
    if (result is RegisterResult) return result;
    // Legacy convenience: tests that set registerResult to a (User, AuthTokens)
    // tuple keep their existing semantics — treated as auto-login.
    if (result is (User, AuthTokens)) {
      final (user, tokens) = result;
      return RegisterResult.authenticated(user: user, tokens: tokens);
    }
    // Default: verification-required (matches the current backend default).
    return RegisterResult.verificationRequired(email: email ?? '');
  }

  @override
  Future<void> sendRegistrationCode({required String phone}) async {
    sendRegistrationCodeCalls.add(phone);
    final Failure? failure = sendRegistrationCodeFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<String> verifyRegistrationCode({
    required String phone,
    required String code,
    String? socialTicket,
  }) async {
    verifyRegistrationCodeSocialTickets.add(socialTicket);
    verifyRegistrationCodeCalls.add((phone: phone, code: code));
    onVerifyRegistrationCode?.call();
    final Object result = verifyRegistrationCodeResult;
    if (result is Failure) throw result;
    return result as String;
  }

  @override
  Future<AuthTokens> refresh(String refreshToken) async {
    refreshCallCount++;
    final result = refreshResult;
    if (result is Failure) throw result;
    if (result is AuthTokens) return result;
    return _defaultTokens;
  }

  @override
  Future<User> me() async {
    meCallCount++;
    if (meDelay != null) await meDelay!;
    if (meFailuresBeforeResult > 0) {
      meFailuresBeforeResult--;
      throw const NetworkFailure();
    }
    final result = meResult;
    if (result is Failure) throw result;
    if (result is User) return result;
    return _defaultUser;
  }

  @override
  Future<void> revokeIssuedSession(AuthTokens pair) async {
    revokedSessions.add(pair);
  }

  /// M688 (D7) — every pair handed to [revokeIssuedSession].
  final List<AuthTokens> revokedSessions = <AuthTokens>[];

  /// M688 (D4) — the refresh token of every [logout] call.
  final List<String> logoutTokens = <String>[];

  @override
  Future<void> logout({required String refreshToken}) async {
    logoutTokens.add(refreshToken);
    logoutCallCount++;
    final delay = logoutDelayDuration;
    if (delay != null) await Future<void>.delayed(delay);
    if (logoutThrows) throw const UnauthorizedFailure();
  }

  @override
  Future<(User, AuthTokens)> verifyEmail({
    required String email,
    required String otp,
  }) async {
    verifyEmailCalls.add((email: email, otp: otp));
    final result = verifyEmailResult;
    if (result is Failure) throw result;
    if (result is (User, AuthTokens)) return result;
    return (_defaultUser, _defaultTokens);
  }

  @override
  Future<void> resendVerificationCode({required String email}) async {
    resendCalls.add((email: email));
    if (resendDelay != null) await resendDelay!;
    final result = resendVerificationResult;
    if (result is Failure) throw result;
  }

  @override
  Future<void> requestPasswordReset(String identifier) async {
    requestPasswordResetCalls.add((email: identifier));
    if (requestPasswordResetDelay != null) await requestPasswordResetDelay!;
    final result = requestPasswordResetResult;
    if (result is Failure) throw result;
  }

  @override
  Future<void> requestChangePasswordOtp() async {
    requestChangePasswordOtpCallCount++;
    if (requestChangePasswordOtpDelay != null) {
      await requestChangePasswordOtpDelay!;
    }
    final result = requestChangePasswordOtpResult;
    if (result is Failure) throw result;
  }

  @override
  Future<String> verifyPasswordResetOtp({
    required String identifier,
    required String code,
  }) async {
    verifyPasswordResetOtpCalls.add((email: identifier, code: code));
    final result = verifyPasswordResetOtpResult;
    if (result is Failure) throw result;
    if (result is String) return result;
    return 'default-reset-ticket';
  }

  @override
  Future<void> sendPhoneCode({required String phone}) async {
    sendPhoneCodeCalls.add(phone);
    final Failure? failure = sendPhoneCodeFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<void> verifyPhoneCode({
    required String phone,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
  }) async {
    reauthProviders.add(reauthProvider);
    verifyPhoneCodeCalls.add((
      phone: phone,
      code: code,
      currentPassword: currentPassword,
      reauthToken: reauthToken,
    ));
    final Failure? failure = verifyPhoneCodeFailure;
    if (failure != null) throw failure;
    final User? next = userAfterPhoneVerify;
    if (next != null) meResult = next;
  }

  @override
  Future<void> requestNotificationEmailCode({required String email}) async {
    requestNotificationEmailCodeCalls.add(email);
    final Failure? failure = requestNotificationEmailCodeFailure;
    if (failure != null) throw failure;
  }

  @override
  Future<void> verifyNotificationEmailCode({
    required String email,
    required String code,
    String? currentPassword,
    String? reauthToken,
    SocialProvider? reauthProvider,
  }) async {
    reauthProviders.add(reauthProvider);
    verifyNotificationEmailCodeCalls.add((
      email: email,
      code: code,
      currentPassword: currentPassword,
      reauthToken: reauthToken,
    ));
    final Failure? failure = verifyNotificationEmailCodeFailure;
    if (failure != null) throw failure;
    final User? next = userAfterEmailVerify;
    if (next != null) meResult = next;
  }

  @override
  Future<void> confirmPasswordReset({
    required String resetTicket,
    required String newPassword,
  }) async {
    confirmPasswordResetCalls.add((
      resetTicket: resetTicket,
      newPassword: newPassword,
    ));
    if (confirmPasswordResetDelay != null) await confirmPasswordResetDelay!;
    final result = confirmPasswordResetResult;
    if (result is Failure) throw result;
  }

  @override
  Future<InviteDetails> validateInvite({required String token}) async {
    validateInviteCalls.add(token);
    final result = validateInviteResult;
    if (result is Failure) throw result;
    if (result is InviteDetails) return result;
    return _defaultInvite;
  }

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
    acceptInviteSocialTickets.add(socialTicket);
    acceptInviteTermsAcceptedCalls.add(termsAccepted);
    acceptInviteTicketCalls.add(registrationTicket);
    acceptInviteCalls.add((
      token: token,
      password: password,
      firstName: firstName,
      lastName: lastName,
      phoneNumber: phoneNumber,
    ));
    final result = acceptInviteResult;
    if (result is Failure) throw result;
    if (result is (User, AuthTokens)) return result;
    return (_defaultUser, _defaultTokens);
  }

  @override
  Future<SocialSignInResult> socialSignIn({
    required SocialProvider provider,
    required String idToken,
    String? authorizationCode,
    String? rawNonce,
    String? givenName,
    String? familyName,
  }) async {
    socialSignInCalls.add((provider: provider, idToken: idToken));
    appleSignInExtras.add((
      authorizationCode: authorizationCode,
      rawNonce: rawNonce,
      givenName: givenName,
      familyName: familyName,
    ));
    final Object? result = socialSignInResult;
    if (result is Failure) throw result;
    if (result is SocialSignInResult) return result;
    throw UnimplementedError('socialSignInResult not configured');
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
    socialRegisterCalls.add(<String, Object?>{
      'socialTicket': socialTicket,
      'registrationTicket': registrationTicket,
      'role': role,
      'firstName': firstName,
      'lastName': lastName,
      'businessName': businessName,
      'termsAccepted': termsAccepted,
    });
    final Future<void>? hold = socialRegisterHold;
    if (hold != null) await hold;
    final Object? result = socialRegisterResult;
    if (result is Failure) throw result;
    if (result is (User, AuthTokens)) return result;
    return (_defaultUser, _defaultTokens);
  }

  @override
  Future<(User, AuthTokens)> socialLinkLogin({
    required String socialTicket,
    required String identifier,
    required String password,
  }) async {
    socialLinkLoginCalls.add(<String, Object?>{
      'socialTicket': socialTicket,
      'identifier': identifier,
      'password': password,
    });
    final Object? result = socialLinkLoginResult;
    if (result is Failure) throw result;
    if (result is (User, AuthTokens)) return result;
    return (_defaultUser, _defaultTokens);
  }

  @override
  Future<List<LinkedIdentity>> identities() async {
    identitiesCalls++;
    onIdentities?.call();
    final Completer<void>? hold = identitiesHold;
    if (hold != null) await hold.future;
    final Object? r = identitiesResult;
    if (r is Failure) throw r;
    return List<LinkedIdentity>.of(identitiesList);
  }

  @override
  Future<LinkedIdentity> linkGoogle({
    required String idToken,
    required StepUp stepUp,
  }) async {
    linkGoogleCalls.add((idToken: idToken, stepUp: stepUp));
    final Failure? f = linkGoogleFailure;
    if (f != null) throw f;
    return _link(SocialProvider.google, linkGoogleMaskedEmail);
  }

  /// The list always says `unchanged` (server rule); the link response carries
  /// [linkEmailOutcome].
  LinkedIdentity _link(SocialProvider provider, String? maskedEmail) {
    final LinkedIdentity linked = LinkedIdentity(
      provider: provider,
      maskedEmail: maskedEmail,
    );
    identitiesList = <LinkedIdentity>[...identitiesList, linked];
    if (meAfterLink != null) meResult = meAfterLink;
    return linked.copyWith(emailOutcome: linkEmailOutcome);
  }

  /// M678 — `appleNonce()` result / failure.
  String appleNonceResult = 'raw-nonce';
  Failure? appleNonceFailure;
  int appleNonceCalls = 0;

  /// M678 — the `provider` of every step-up `verify*Code` call.
  final List<SocialProvider?> reauthProviders = <SocialProvider?>[];

  /// M678 — the Apple-only extras of every [socialSignIn] call.
  final List<
    ({
      String? authorizationCode,
      String? rawNonce,
      String? givenName,
      String? familyName,
    })
  >
  appleSignInExtras = [];

  /// M678 — captured [linkApple] calls.
  final List<({String identityToken, StepUp stepUp})> linkAppleCalls = [];

  @override
  Future<String> appleNonce() async {
    appleNonceCalls++;
    final Failure? f = appleNonceFailure;
    if (f != null) throw f;
    return appleNonceResult;
  }

  @override
  Future<LinkedIdentity> linkApple({
    required String identityToken,
    required StepUp stepUp,
    String? authorizationCode,
    String? rawNonce,
  }) async {
    linkAppleCalls.add((identityToken: identityToken, stepUp: stepUp));
    final Failure? f = linkGoogleFailure;
    if (f != null) throw f;
    return _link(SocialProvider.apple, linkAppleMaskedEmail);
  }

  @override
  Future<AuthTokens> unlinkIdentity({
    required SocialProvider provider,
    required StepUp stepUp,
  }) async {
    unlinkCalls.add((provider: provider, stepUp: stepUp));
    await unlinkDelay;
    final Failure? f = unlinkFailure;
    if (f != null) throw f;
    identitiesList = <LinkedIdentity>[
      for (final LinkedIdentity i in identitiesList)
        if (i.provider != provider) i,
    ];
    if (meAfterUnlink != null) meResult = meAfterUnlink;
    return unlinkTokens;
  }
}
