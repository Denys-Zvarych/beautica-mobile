# beautica_api.api.SocialSignInApi

## Load the API package
```dart
import 'package:beautica_api/api.dart';
```

All URIs are relative to *http://localhost:8080*

Method | HTTP request | Description
------------- | ------------- | -------------
[**appleNonce**](SocialSignInApi.md#applenonce) | **POST** /api/v1/auth/social/apple/nonce | Issue an Apple sign-in nonce
[**appleNotification**](SocialSignInApi.md#applenotification) | **POST** /api/v1/auth/apple/notifications | Apple server-to-server notification
[**appleSignIn**](SocialSignInApi.md#applesignin) | **POST** /api/v1/auth/social/apple | Continue with Apple
[**socialGoogleSignIn**](SocialSignInApi.md#socialgooglesignin) | **POST** /api/v1/auth/social/google | Continue with Google
[**socialLinkLogin**](SocialSignInApi.md#sociallinklogin) | **POST** /api/v1/auth/social/link-login | Link a provider to an existing account with its password
[**socialRegister**](SocialSignInApi.md#socialregister) | **POST** /api/v1/auth/social/register | Finish a social sign-up


# **appleNonce**
> ApiResponseAppleNonceResponse appleNonce()

Issue an Apple sign-in nonce

200 {nonce, expiresAt}: give Apple sha256-hex(nonce), post the raw nonce back. Single use, 10 min. 403 SOCIAL_PROVIDER_DISABLED; 429.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSocialSignInApi();

try {
    final response = api.appleNonce();
    print(response);
} catch on DioException (e) {
    print('Exception when calling SocialSignInApi->appleNonce: $e\n');
}
```

### Parameters
This endpoint does not need any parameter.

### Return type

[**ApiResponseAppleNonceResponse**](ApiResponseAppleNonceResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **appleNotification**
> appleNotification(appleNotificationRequest)

Apple server-to-server notification

Body {payload: <JWT>}. 200 (also for an unknown account, an unknown type or an already processed event); 400 on a malformed or badly signed payload; 404 when Apple is not configured; 429; 503 when Apple's keys are unreachable.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSocialSignInApi();
final AppleNotificationRequest appleNotificationRequest = ; // AppleNotificationRequest | 

try {
    api.appleNotification(appleNotificationRequest);
} catch on DioException (e) {
    print('Exception when calling SocialSignInApi->appleNotification: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **appleNotificationRequest** | [**AppleNotificationRequest**](AppleNotificationRequest.md)|  | 

### Return type

void (empty response body)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: Not defined

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **appleSignIn**
> ApiResponseSocialSignInResponse appleSignIn(appleSignInRequest)

Continue with Apple

Same outcomes as /auth/social/google. 401 SOCIAL_TOKEN_INVALID (bad, stale or replayed token; missing, unknown, expired or reused nonce); 403 SOCIAL_PROVIDER_DISABLED; 503 SOCIAL_PROVIDER_UNAVAILABLE; 429.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSocialSignInApi();
final AppleSignInRequest appleSignInRequest = ; // AppleSignInRequest | 

try {
    final response = api.appleSignIn(appleSignInRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SocialSignInApi->appleSignIn: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **appleSignInRequest** | [**AppleSignInRequest**](AppleSignInRequest.md)|  | 

### Return type

[**ApiResponseSocialSignInResponse**](ApiResponseSocialSignInResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **socialGoogleSignIn**
> ApiResponseSocialSignInResponse socialGoogleSignIn(googleSignInRequest)

Continue with Google

Always 200 with outcome SIGNED_IN (auth), SIGNUP_REQUIRED (socialTicket, suggestedName, maskedEmail) or ACCOUNT_EXISTS (socialTicket, maskedEmail). 401 SOCIAL_TOKEN_INVALID (bad, stale or replayed token); 403 SOCIAL_PROVIDER_DISABLED; 503 SOCIAL_PROVIDER_UNAVAILABLE (Retry-After); 429; an inactive account gets the password-login 401.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSocialSignInApi();
final GoogleSignInRequest googleSignInRequest = ; // GoogleSignInRequest | 

try {
    final response = api.socialGoogleSignIn(googleSignInRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SocialSignInApi->socialGoogleSignIn: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **googleSignInRequest** | [**GoogleSignInRequest**](GoogleSignInRequest.md)|  | 

### Return type

[**ApiResponseSocialSignInResponse**](ApiResponseSocialSignInResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **socialLinkLogin**
> ApiResponseAuthResponse socialLinkLogin(socialLinkLoginRequest)

Link a provider to an existing account with its password

Needs the ACCOUNT_EXISTS socialTicket plus the account's identifier and password (checked exactly like login, shared lockout). 200 AuthResponse; 400 SOCIAL_TICKET_INVALID; 401 as login; 403 SOCIAL_PROVIDER_DISABLED; 409 PASSWORD_NOT_SET (the account has no password) / IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED; 429.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSocialSignInApi();
final SocialLinkLoginRequest socialLinkLoginRequest = ; // SocialLinkLoginRequest | 

try {
    final response = api.socialLinkLogin(socialLinkLoginRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SocialSignInApi->socialLinkLogin: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **socialLinkLoginRequest** | [**SocialLinkLoginRequest**](SocialLinkLoginRequest.md)|  | 

### Return type

[**ApiResponseAuthResponse**](ApiResponseAuthResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **socialRegister**
> ApiResponseAuthResponse socialRegister(socialRegisterRequest)

Finish a social sign-up

Needs the SIGNUP socialTicket and the registrationTicket of the SMS phone step. Creates the account with no password and signs in. 201; 400 SOCIAL_TICKET_INVALID; 403 SOCIAL_PROVIDER_DISABLED; 409 PHONE_ALREADY_REGISTERED / IDENTITY_IN_USE; 429.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSocialSignInApi();
final SocialRegisterRequest socialRegisterRequest = ; // SocialRegisterRequest | 

try {
    final response = api.socialRegister(socialRegisterRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SocialSignInApi->socialRegister: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **socialRegisterRequest** | [**SocialRegisterRequest**](SocialRegisterRequest.md)|  | 

### Return type

[**ApiResponseAuthResponse**](ApiResponseAuthResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

