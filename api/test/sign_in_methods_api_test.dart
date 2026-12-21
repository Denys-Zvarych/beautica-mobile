import 'package:test/test.dart';
import 'package:beautica_api/beautica_api.dart';

/// tests for SignInMethodsApi
void main() {
  final instance = BeauticaApi().getSignInMethodsApi();

  group(SignInMethodsApi, () {
    // Link Apple to my account
    //
    // Needs identityToken, authorizationCode and rawNonce (from POST /auth/social/apple/nonce) plus step-up: currentPassword when hasPassword, else reauthToken {provider, token}. 201; 400 data.code SOCIAL_TOKEN_INVALID / CURRENT_PASSWORD_INVALID / REAUTH_INVALID (never 401); 403 SOCIAL_PROVIDER_DISABLED; 409 IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED; 429; 503. Sends the security notice; does not end sessions.
    //
    //Future<ApiResponseIdentityResponse> linkApple(LinkAppleRequest linkAppleRequest) async
    test('test linkApple', () async {
      // TODO
    });

    // Link Google to my account
    //
    // Needs idToken (a fresh Google ID token) plus step-up: currentPassword when hasPassword, else reauthToken {provider, token}. 201; 400 data.code SOCIAL_TOKEN_INVALID / CURRENT_PASSWORD_INVALID / REAUTH_INVALID (never 401); 403 SOCIAL_PROVIDER_DISABLED; 409 IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED; 429; 503 SOCIAL_PROVIDER_UNAVAILABLE. Sends the security notice; does not end sessions.
    //
    //Future<ApiResponseIdentityResponse> linkGoogle(LinkIdentityRequest linkIdentityRequest) async
    test('test linkGoogle', () async {
      // TODO
    });

    // List my linked sign-in providers
    //
    // 200: the caller's identities, each with the MASKED provider email. The password is not listed here: see hasPassword on GET /users/me.
    //
    //Future<ApiResponseListIdentityResponse> list1() async
    test('test list1', () async {
      // TODO
    });

    // Unlink a sign-in provider
    //
    // Needs step-up: currentPassword when hasPassword, else reauthToken. Ends EVERY session of the account and returns a fresh AuthResponse for the calling device. 200; 400 data.code CURRENT_PASSWORD_INVALID / REAUTH_INVALID; 404 IDENTITY_NOT_FOUND (or an unknown provider value); 409 LAST_SIGN_IN_METHOD; 429. Allowed while the provider is switched off.
    //
    //Future<ApiResponseAuthResponse> unlink(String provider, UnlinkIdentityRequest unlinkIdentityRequest) async
    test('test unlink', () async {
      // TODO
    });
  });
}
