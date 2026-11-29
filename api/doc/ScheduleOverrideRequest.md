# beautica_api.model.ScheduleOverrideRequest

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**date** | [**Date**](Date.md) |  | 
**kind** | **String** |  | 
**mode** | **String** |  | [optional] 
**intervals** | [**BuiltList&lt;WorkIntervalDto&gt;**](WorkIntervalDto.md) |  | [optional] 
**times** | **BuiltList&lt;String&gt;** |  | [optional] 
**cancelOverlapping** | **bool** |  | [optional] 
**windowStart** | **String** |  | [optional] 
**windowEnd** | **String** |  | [optional] 
**replaceExtraHours** | **bool** |  | [optional] 
**kindConsistent** | **bool** |  | [optional] 
**windowConsistent** | **bool** |  | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


