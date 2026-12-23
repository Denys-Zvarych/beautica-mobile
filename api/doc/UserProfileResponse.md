# beautica_api.model.UserProfileResponse

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**id** | **String** |  | [optional] 
**email** | **String** |  | [optional] 
**role** | **String** |  | [optional] 
**firstName** | **String** |  | [optional] 
**lastName** | **String** |  | [optional] 
**phoneNumber** | **String** |  | [optional] 
**cityId** | **String** |  | [optional] 
**districtId** | **String** |  | [optional] 
**oblastId** | **String** |  | [optional] 
**cityName** | **String** |  | [optional] 
**oblastName** | **String** |  | [optional] 
**districtName** | **String** |  | [optional] 
**street** | **String** |  | [optional] 
**buildingNo** | **String** |  | [optional] 
**locationNote** | **String** |  | [optional] 
**bio** | **String** |  | [optional] 
**instagram** | **String** |  | [optional] 
**professionalTitle** | **String** |  | [optional] 
**isActive** | **bool** |  | [optional] 
**emailVerified** | **bool** |  | [optional] 
**salonId** | **String** |  | [optional] 
**hasMasterProfile** | **bool** |  | [optional] 
**citySettlementType** | **String** | Kind of the saved settlement (cityId); null when no cityId is set. | [optional] 
**cityHromadaNameUk** | **String** | Bare hromada adjective of the saved settlement, populated only when its name is ambiguous within its oblast; null otherwise. | [optional] 
**avatarUrl** | **String** | The caller's own avatar URL (https); null when no avatar is set. Written only via /api/v1/media/avatar. | [optional] 
**phoneVerified** | **bool** | True once the phone was confirmed by an SMS code. | [optional] 
**phoneRequiredBy** | [**Date**](Date.md) | ISO date by which the phone must be confirmed by SMS: today for any account without a verified phone, null once verified. | [optional] 
**hasPassword** | **bool** | True when the account has a password; false for a social-only account (no password login until one is created). | 
**emailManagedBy** | **String** | Provider that manages the notifications email; null when the user manages it. | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


