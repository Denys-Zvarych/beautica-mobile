# beautica_api.model.IdentityResponse

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**provider** | **String** |  | 
**email** | **String** | Masked provider email; null when the provider sent none. | [optional] 
**linkedAt** | [**DateTime**](DateTime.md) |  | 
**emailOutcome** | **String** | ADOPTED when this link made the provider email the notifications email, else UNCHANGED; the identities list always says UNCHANGED. | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


