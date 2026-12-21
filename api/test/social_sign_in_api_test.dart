import 'package:test/test.dart';
import 'package:beautica_api/beautica_api.dart';

/// tests for SocialSignInApi
void main() {
  final instance = BeauticaApi().getSocialSignInApi();

  group(SocialSignInApi, () {
    // Continue with Google
    //
    // Always 200 with outcome SIGNED_IN (auth), SIGNUP_REQUIRED (socialTicket, suggestedName, maskedEmail) or ACCOUNT_EXISTS (socialTicket, maskedEmail). 401 SOCIAL_TOKEN_INVALID (bad, stale or replayed token); 403 SOCIAL_PROVIDER_DISABLED; 503 SOCIAL_PROVIDER_UNAVAILABLE (Retry-After); 429; an inactive account gets the password-login 401.
    //
    //Future<ApiResponseSocialSignInResponse> google(GoogleSignInRequest googleSignInRequest) async
    test('test google', () async {
      // TODO
    });

    // Link a provider to an existing account with its password
    //
    // Needs the ACCOUNT_EXISTS socialTicket plus the account's identifier and password (checked exactly like login, shared lockout). 200 AuthResponse; 400 SOCIAL_TICKET_INVALID; 401 as login; 403 SOCIAL_PROVIDER_DISABLED; 409 IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED; 429.
    //
    //Future<ApiResponseAuthResponse> linkLogin(SocialLinkLoginRequest socialLinkLoginRequest) async
    test('test linkLogin', () async {
      // TODO
    });

    // Issue an Apple sign-in nonce
    //
    // 200 {nonce, expiresAt}: give Apple sha256-hex(nonce), post the raw nonce back. Single use, 10 min. 403 SOCIAL_PROVIDER_DISABLED; 429.
    //
    //Future<ApiResponseAppleNonceResponse> nonce() async
    test('test nonce', () async {
      // TODO
    });

    // Apple server-to-server notification
    //
    // Body {payload: <JWT>}. 200 (also for an unknown account, an unknown type or an already processed event); 400 on a malformed or badly signed payload; 404 when Apple is not configured; 429; 503 when Apple's keys are unreachable.
    //
    //Future receive(AppleNotificationRequest appleNotificationRequest) async
    test('test receive', () async {
      // TODO
    });

    // Finish a social sign-up
    //
    // Needs the SIGNUP socialTicket and the registrationTicket of the SMS phone step. Creates the account with no password and signs in. 201; 400 SOCIAL_TICKET_INVALID; 403 SOCIAL_PROVIDER_DISABLED; 409 PHONE_ALREADY_REGISTERED / IDENTITY_IN_USE; 429.
    //
    //Future<ApiResponseAuthResponse> register(SocialRegisterRequest socialRegisterRequest) async
    test('test register', () async {
      // TODO
    });

    // Continue with Apple
    //
    // Same outcomes as /auth/social/google. 401 SOCIAL_TOKEN_INVALID (bad, stale or replayed token; missing, unknown, expired or reused nonce); 403 SOCIAL_PROVIDER_DISABLED; 503 SOCIAL_PROVIDER_UNAVAILABLE; 429.
    //
    //Future<ApiResponseSocialSignInResponse> signIn(AppleSignInRequest appleSignInRequest) async
    test('test signIn', () async {
      // TODO
    });
  });
}
