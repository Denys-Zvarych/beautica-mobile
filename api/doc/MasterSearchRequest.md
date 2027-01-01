# beautica_api.model.MasterSearchRequest

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**location** | [**LocationFilter**](LocationFilter.md) |  | [optional] 
**q** | **String** |  | [optional] 
**category** | **String** |  | [optional] 
**sort** | **String** |  | [optional] 
**minPrice** | **num** |  | [optional] 
**maxPrice** | **num** |  | [optional] 
**minRating** | **num** |  | [optional] 
**page** | **int** |  | [optional] 
**size** | **int** |  | [optional] 
**serviceTypeSlugs** | **BuiltList&lt;String&gt;** |  | [optional] 
**dateFrom** | [**Date**](Date.md) | First Kyiv day, yyyy-MM-dd; needs dateTo | [optional] 
**dateTo** | [**Date**](Date.md) | Last Kyiv day (inclusive), yyyy-MM-dd | [optional] 
**priceRangeValid** | **bool** |  | [optional] 
**withinResultWindow** | **bool** |  | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


