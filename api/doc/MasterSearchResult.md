# beautica_api.model.MasterSearchResult

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**masterId** | **String** |  | [optional] 
**firstName** | **String** |  | [optional] 
**lastName** | **String** |  | [optional] 
**cityLabel** | **String** |  | [optional] 
**districtLabel** | **String** |  | [optional] 
**avgRating** | **double** |  | [optional] 
**reviewCount** | **int** |  | [optional] 
**avatarUrl** | **String** |  | [optional] 
**minEffectivePrice** | **num** |  | [optional] 
**priceMax** | **num** |  | [optional] 
**serviceNames** | **BuiltList&lt;String&gt;** |  | [optional] 
**street** | **String** |  | [optional] 
**buildingNo** | **String** |  | [optional] 
**locationNote** | **String** |  | [optional] 
**matchedServiceNames** | **BuiltList&lt;String&gt;** |  | [optional] 
**isFavorite** | **bool** | Whether the signed-in CLIENT has favourited this master. Always false for anonymous and non-CLIENT callers. Decorated per request, after the cache read. | [optional] [default to false]
**photos** | [**BuiltList&lt;SearchCardPhoto&gt;**](SearchCardPhoto.md) |  | [optional] 
**photoCount** | **int** |  | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


