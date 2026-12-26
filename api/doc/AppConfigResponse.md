# beautica_api.model.AppConfigResponse

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**android** | [**AndroidAppConfig**](AndroidAppConfig.md) |  | 
**ios** | [**IosAppConfig**](IosAppConfig.md) | iOS version window; null until configured | [optional] 
**socialProviders** | **BuiltList&lt;String&gt;** | B672 (AUTH-98): the ENABLED social sign-in providers, upper-case (e.g. GOOGLE); the app shows only these buttons. Empty when none is on; always sent, optional for older clients. | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


