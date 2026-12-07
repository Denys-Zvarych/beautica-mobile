# beautica_api.api.MasterCalendarNotesApi

## Load the API package
```dart
import 'package:beautica_api/api.dart';
```

All URIs are relative to *http://localhost:8080*

Method | HTTP request | Description
------------- | ------------- | -------------
[**createTimeBlock**](MasterCalendarNotesApi.md#createtimeblock) | **POST** /api/v1/masters/{masterId}/time-blocks | Add a calendar note; 409 when it overlaps an active booking
[**deleteTimeBlock**](MasterCalendarNotesApi.md#deletetimeblock) | **DELETE** /api/v1/masters/{masterId}/time-blocks/{id} | Delete a calendar note
[**listTimeBlocks**](MasterCalendarNotesApi.md#listtimeblocks) | **GET** /api/v1/masters/{masterId}/time-blocks | List calendar notes overlapping a window (at most 93 days)
[**updateTimeBlock**](MasterCalendarNotesApi.md#updatetimeblock) | **PUT** /api/v1/masters/{masterId}/time-blocks/{id} | Edit a calendar note; 409 when the new range overlaps an active booking


# **createTimeBlock**
> ApiResponseTimeBlockResponse createTimeBlock(masterId, timeBlockRequest)

Add a calendar note; 409 when it overlaps an active booking

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterCalendarNotesApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final TimeBlockRequest timeBlockRequest = ; // TimeBlockRequest | 

try {
    final response = api.createTimeBlock(masterId, timeBlockRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterCalendarNotesApi->createTimeBlock: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **timeBlockRequest** | [**TimeBlockRequest**](TimeBlockRequest.md)|  | 

### Return type

[**ApiResponseTimeBlockResponse**](ApiResponseTimeBlockResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **deleteTimeBlock**
> deleteTimeBlock(masterId, id)

Delete a calendar note

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterCalendarNotesApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final String id = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    api.deleteTimeBlock(masterId, id);
} catch on DioException (e) {
    print('Exception when calling MasterCalendarNotesApi->deleteTimeBlock: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **id** | **String**|  | 

### Return type

void (empty response body)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: Not defined

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **listTimeBlocks**
> ApiResponseListTimeBlockResponse listTimeBlocks(masterId, from, to)

List calendar notes overlapping a window (at most 93 days)

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterCalendarNotesApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final DateTime from = 2013-10-20T19:20:30+01:00; // DateTime | 
final DateTime to = 2013-10-20T19:20:30+01:00; // DateTime | 

try {
    final response = api.listTimeBlocks(masterId, from, to);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterCalendarNotesApi->listTimeBlocks: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **from** | **DateTime**|  | 
 **to** | **DateTime**|  | 

### Return type

[**ApiResponseListTimeBlockResponse**](ApiResponseListTimeBlockResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **updateTimeBlock**
> ApiResponseTimeBlockResponse updateTimeBlock(masterId, id, timeBlockRequest)

Edit a calendar note; 409 when the new range overlaps an active booking

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getMasterCalendarNotesApi();
final String masterId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final String id = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final TimeBlockRequest timeBlockRequest = ; // TimeBlockRequest | 

try {
    final response = api.updateTimeBlock(masterId, id, timeBlockRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling MasterCalendarNotesApi->updateTimeBlock: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **masterId** | **String**|  | 
 **id** | **String**|  | 
 **timeBlockRequest** | [**TimeBlockRequest**](TimeBlockRequest.md)|  | 

### Return type

[**ApiResponseTimeBlockResponse**](ApiResponseTimeBlockResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

