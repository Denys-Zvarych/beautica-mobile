# beautica_api.api.MasterExtraHoursControllerApi

## Load the API package
```dart
import 'package:beautica_api/api.dart';
```

All URIs are relative to *http://localhost:8080*

Method | HTTP request | Description
------------- | ------------- | -------------
[**addExtraHours**](MasterExtraHoursControllerApi.md#addextrahours) | **POST** /api/v1/masters/{masterId}/extra-hours/{date}/add | 
[**deleteExtraHours**](MasterExtraHoursControllerApi.md#deleteextrahours) | **DELETE** /api/v1/masters/{masterId}/extra-hours/{date} | 
[**getExtraHours**](MasterExtraHoursControllerApi.md#getextrahours) | **GET** /api/v1/masters/{masterId}/extra-hours | 
[**previewExtraHoursConflicts**](MasterExtraHoursControllerApi.md#previewextrahoursconflicts) | **POST** /api/v1/masters/{masterId}/extra-hours/conflicts | 
[**replaceExtraHours**](MasterExtraHoursControllerApi.md#replaceextrahours) | **PUT** /api/v1/masters/{masterId}/extra-hours/{date} | 


# **addExtraHours**
> ApiResponseEffectiveDayResponse addExtraHours(masterId, date, addExtraHoursRequest)



### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterExtraHoursControllerApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final Date date = 2013-10-20; // Date | 
final AddExtraHoursRequest addExtraHoursRequest = ; // AddExtraHoursRequest | 

try {
    final response = api.addExtraHours(masterId, date, addExtraHoursRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterExtraHoursControllerApi->addExtraHours: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **date** | **Date**|  | 
 **addExtraHoursRequest** | [**AddExtraHoursRequest**](AddExtraHoursRequest.md)|  | 

### Return type

[**ApiResponseEffectiveDayResponse**](ApiResponseEffectiveDayResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **deleteExtraHours**
> ApiResponseVoid deleteExtraHours(masterId, date, cancelOverlapping)



### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterExtraHoursControllerApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final Date date = 2013-10-20; // Date | 
final bool cancelOverlapping = true; // bool | 

try {
    final response = api.deleteExtraHours(masterId, date, cancelOverlapping);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterExtraHoursControllerApi->deleteExtraHours: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **date** | **Date**|  | 
 **cancelOverlapping** | **bool**|  | [optional] [default to false]

### Return type

[**ApiResponseVoid**](ApiResponseVoid.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **getExtraHours**
> ApiResponseListExtraHoursResponse getExtraHours(masterId, from, to)



### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterExtraHoursControllerApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final Date from = 2013-10-20; // Date | 
final Date to = 2013-10-20; // Date | 

try {
    final response = api.getExtraHours(masterId, from, to);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterExtraHoursControllerApi->getExtraHours: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **from** | **Date**|  | 
 **to** | **Date**|  | 

### Return type

[**ApiResponseListExtraHoursResponse**](ApiResponseListExtraHoursResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **previewExtraHoursConflicts**
> ApiResponseOverrideConflictPreviewResponse previewExtraHoursConflicts(masterId, extraHoursConflictQueryRequest)



### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterExtraHoursControllerApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final ExtraHoursConflictQueryRequest extraHoursConflictQueryRequest = ; // ExtraHoursConflictQueryRequest | 

try {
    final response = api.previewExtraHoursConflicts(masterId, extraHoursConflictQueryRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterExtraHoursControllerApi->previewExtraHoursConflicts: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **extraHoursConflictQueryRequest** | [**ExtraHoursConflictQueryRequest**](ExtraHoursConflictQueryRequest.md)|  | 

### Return type

[**ApiResponseOverrideConflictPreviewResponse**](ApiResponseOverrideConflictPreviewResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **replaceExtraHours**
> ApiResponseExtraHoursResponse replaceExtraHours(masterId, date, extraHoursRequest)



### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterExtraHoursControllerApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final Date date = 2013-10-20; // Date | 
final ExtraHoursRequest extraHoursRequest = ; // ExtraHoursRequest | 

try {
    final response = api.replaceExtraHours(masterId, date, extraHoursRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterExtraHoursControllerApi->replaceExtraHours: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **date** | **Date**|  | 
 **extraHoursRequest** | [**ExtraHoursRequest**](ExtraHoursRequest.md)|  | 

### Return type

[**ApiResponseExtraHoursResponse**](ApiResponseExtraHoursResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

