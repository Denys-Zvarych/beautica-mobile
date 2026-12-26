# beautica_api.api.SignInMethodsApi

## Load the API package
```dart
import 'package:beautica_api/api.dart';
```

All URIs are relative to *http://localhost:8080*

Method | HTTP request | Description
------------- | ------------- | -------------
[**linkAppleIdentity**](SignInMethodsApi.md#linkappleidentity) | **POST** /api/v1/users/me/identities/apple | Link Apple to my account
[**linkGoogleIdentity**](SignInMethodsApi.md#linkgoogleidentity) | **POST** /api/v1/users/me/identities/google | Link Google to my account
[**listIdentities**](SignInMethodsApi.md#listidentities) | **GET** /api/v1/users/me/identities | List my linked sign-in providers
[**unlinkIdentity**](SignInMethodsApi.md#unlinkidentity) | **POST** /api/v1/users/me/identities/{provider}/unlink | Unlink a sign-in provider


# **linkAppleIdentity**
> ApiResponseIdentityResponse linkAppleIdentity(linkAppleRequest)

Link Apple to my account

Needs identityToken, authorizationCode and rawNonce (from POST /auth/social/apple/nonce) plus step-up: currentPassword when hasPassword, else reauthToken {provider, token}. 201; 400 data.code SOCIAL_TOKEN_INVALID / CURRENT_PASSWORD_INVALID / REAUTH_INVALID (never 401 for these); 401 = the session ended during the call; 403 SOCIAL_PROVIDER_DISABLED; 409 IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED; 429; 503. Sends the security notice; does not end sessions.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSignInMethodsApi();
final LinkAppleRequest linkAppleRequest = ; // LinkAppleRequest | 

try {
    final response = api.linkAppleIdentity(linkAppleRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SignInMethodsApi->linkAppleIdentity: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **linkAppleRequest** | [**LinkAppleRequest**](LinkAppleRequest.md)|  | 

### Return type

[**ApiResponseIdentityResponse**](ApiResponseIdentityResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **linkGoogleIdentity**
> ApiResponseIdentityResponse linkGoogleIdentity(linkIdentityRequest)

Link Google to my account

Needs idToken (a fresh Google ID token) plus step-up: currentPassword when hasPassword, else reauthToken {provider, token}. 201; 400 data.code SOCIAL_TOKEN_INVALID / CURRENT_PASSWORD_INVALID / REAUTH_INVALID (never 401 for these); 401 = the session ended during the call; 403 SOCIAL_PROVIDER_DISABLED; 409 IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED; 429; 503 SOCIAL_PROVIDER_UNAVAILABLE. Sends the security notice; does not end sessions.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSignInMethodsApi();
final LinkIdentityRequest linkIdentityRequest = ; // LinkIdentityRequest | 

try {
    final response = api.linkGoogleIdentity(linkIdentityRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SignInMethodsApi->linkGoogleIdentity: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **linkIdentityRequest** | [**LinkIdentityRequest**](LinkIdentityRequest.md)|  | 

### Return type

[**ApiResponseIdentityResponse**](ApiResponseIdentityResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **listIdentities**
> ApiResponseListIdentityResponse listIdentities()

List my linked sign-in providers

200: the caller's identities, each with the MASKED provider email. The password is not listed here: see hasPassword on GET /users/me.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSignInMethodsApi();

try {
    final response = api.listIdentities();
    print(response);
} catch on DioException (e) {
    print('Exception when calling SignInMethodsApi->listIdentities: $e\n');
}
```

### Parameters
This endpoint does not need any parameter.

### Return type

[**ApiResponseListIdentityResponse**](ApiResponseListIdentityResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **unlinkIdentity**
> ApiResponseAuthResponse unlinkIdentity(provider, unlinkIdentityRequest)

Unlink a sign-in provider

Needs step-up: currentPassword when hasPassword, else reauthToken. Ends EVERY session of the account and returns a fresh AuthResponse for the calling device. 200; 400 data.code CURRENT_PASSWORD_INVALID / REAUTH_INVALID; 401 = the session ended during the call; 404 IDENTITY_NOT_FOUND (or an unknown provider value); 409 LAST_SIGN_IN_METHOD; 429. Allowed while the provider is switched off.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getSignInMethodsApi();
final String provider = provider_example; // String | 
final UnlinkIdentityRequest unlinkIdentityRequest = ; // UnlinkIdentityRequest | 

try {
    final response = api.unlinkIdentity(provider, unlinkIdentityRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling SignInMethodsApi->unlinkIdentity: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **provider** | **String**|  | 
 **unlinkIdentityRequest** | [**UnlinkIdentityRequest**](UnlinkIdentityRequest.md)|  | 

### Return type

[**ApiResponseAuthResponse**](ApiResponseAuthResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

