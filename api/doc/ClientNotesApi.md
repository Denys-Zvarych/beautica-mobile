# beautica_api.api.ClientNotesApi

## Load the API package
```dart
import 'package:beautica_api/api.dart';
```

All URIs are relative to *http://localhost:8080*

Method | HTTP request | Description
------------- | ------------- | -------------
[**addClientNotePhoto**](ClientNotesApi.md#addclientnotephoto) | **POST** /api/v1/bookings/{bookingId}/client-note/photos | Add one photo to the note of a booking (own booking only)
[**deleteClientNote**](ClientNotesApi.md#deleteclientnote) | **DELETE** /api/v1/bookings/{bookingId}/client-note | Delete the note of a booking (own booking only)
[**deleteClientNotePhoto**](ClientNotesApi.md#deleteclientnotephoto) | **DELETE** /api/v1/bookings/{bookingId}/client-note/photos/{photoId} | Remove one photo of the note of a booking
[**getClientNoteBlock**](ClientNotesApi.md#getclientnoteblock) | **GET** /api/v1/bookings/{bookingId}/client-note | The note block of a booking (own booking only)
[**listClientNotesOfGuest**](ClientNotesApi.md#listclientnotesofguest) | **GET** /api/v1/masters/me/clients/guests/{bookingId}/notes | The caller&#39;s notes about a guest client
[**listClientNotesOfUser**](ClientNotesApi.md#listclientnotesofuser) | **GET** /api/v1/masters/me/clients/users/{userId}/notes | The caller&#39;s notes about a registered client
[**listSalonClientNotesOfGuest**](ClientNotesApi.md#listsalonclientnotesofguest) | **GET** /api/v1/salons/{salonId}/clients/guests/{bookingId}/notes | The salon&#39;s readable notes about a guest client
[**listSalonClientNotesOfUser**](ClientNotesApi.md#listsalonclientnotesofuser) | **GET** /api/v1/salons/{salonId}/clients/users/{userId}/notes | The salon&#39;s readable notes about a registered client
[**putClientNote**](ClientNotesApi.md#putclientnote) | **PUT** /api/v1/bookings/{bookingId}/client-note | Set the note text of a booking (own booking only)


# **addClientNotePhoto**
> ApiResponseClientNoteResponse addClientNotePhoto(bookingId, file, version)

Add one photo to the note of a booking (own booking only)

Multipart: `file` (exactly one JPEG/PNG/WebP, 5 MB) and optional `version` (the version of the last response; omit when no note exists yet - a photo-only note is created, D4 window). At most 2 photos per note. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final BuiltList<MultipartFile> file = /path/to/file.txt; // BuiltList<MultipartFile> | The photo (JPEG, PNG or WebP, 5 MB)
final int version = 789; // int | 

try {
    final response = api.addClientNotePhoto(bookingId, file, version);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->addClientNotePhoto: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **bookingId** | **String**|  | 
 **file** | [**BuiltList&lt;MultipartFile&gt;**](MultipartFile.md)| The photo (JPEG, PNG or WebP, 5 MB) | 
 **version** | **int**|  | [optional] 

### Return type

[**ApiResponseClientNoteResponse**](ApiResponseClientNoteResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: multipart/form-data
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **deleteClientNote**
> deleteClientNote(bookingId)

Delete the note of a booking (own booking only)

Removes the note and its photos. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    api.deleteClientNote(bookingId);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->deleteClientNote: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **bookingId** | **String**|  | 

### Return type

void (empty response body)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: Not defined

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **deleteClientNotePhoto**
> ApiResponseClientNoteResponse deleteClientNotePhoto(bookingId, photoId, version)

Remove one photo of the note of a booking

`version` (required) is the version of the last response. Removing the last photo of a note without text is 400 CLIENT_NOTE_EMPTY (delete the whole note instead). Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final String photoId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final int version = 789; // int | 

try {
    final response = api.deleteClientNotePhoto(bookingId, photoId, version);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->deleteClientNotePhoto: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **bookingId** | **String**|  | 
 **photoId** | **String**|  | 
 **version** | **int**|  | 

### Return type

[**ApiResponseClientNoteResponse**](ApiResponseClientNoteResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **getClientNoteBlock**
> ApiResponseClientNoteBlockResponse getClientNoteBlock(bookingId)

The note block of a booking (own booking only)

This booking's note, else the newest readable note about the same client, how many notes the viewer can read about the client, and whether a note may be written on this booking now. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    final response = api.getClientNoteBlock(bookingId);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->getClientNoteBlock: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **bookingId** | **String**|  | 

### Return type

[**ApiResponseClientNoteBlockResponse**](ApiResponseClientNoteBlockResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **listClientNotesOfGuest**
> ApiResponseClientNotesListResponse listClientNotesOfGuest(bookingId)

The caller's notes about a guest client

The guest is identified by any of their bookings in the caller's scope. Newest booking first, unpaged, at most 200. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    final response = api.listClientNotesOfGuest(bookingId);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->listClientNotesOfGuest: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **bookingId** | **String**|  | 

### Return type

[**ApiResponseClientNotesListResponse**](ApiResponseClientNotesListResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **listClientNotesOfUser**
> ApiResponseClientNotesListResponse listClientNotesOfUser(userId)

The caller's notes about a registered client

Newest booking first, unpaged, at most 200 (one note per booking). The client is the one on the client card (same identity). Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String userId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    final response = api.listClientNotesOfUser(userId);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->listClientNotesOfUser: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **userId** | **String**|  | 

### Return type

[**ApiResponseClientNotesListResponse**](ApiResponseClientNotesListResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **listSalonClientNotesOfGuest**
> ApiResponseClientNotesListResponse listSalonClientNotesOfGuest(salonId, bookingId)

The salon's readable notes about a guest client

Same as the registered-client route; the guest is identified by any of their bookings in the salon. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String salonId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    final response = api.listSalonClientNotesOfGuest(salonId, bookingId);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->listSalonClientNotesOfGuest: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **salonId** | **String**|  | 
 **bookingId** | **String**|  | 

### Return type

[**ApiResponseClientNotesListResponse**](ApiResponseClientNotesListResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **listSalonClientNotesOfUser**
> ApiResponseClientNotesListResponse listSalonClientNotesOfUser(salonId, userId)

The salon's readable notes about a registered client

SALON_OWNER: every note of the salon's masters (incl. former masters) and the owner's own (`editable` only on own); SALON_ADMIN: the same without the owner's own notes, never editable. Newest booking first, unpaged, at most 200; no master filter (the app filters on the device). `authors` = the distinct authors incl. former masters, `viewerRole` = OWNER | ADMIN. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String salonId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final String userId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 

try {
    final response = api.listSalonClientNotesOfUser(salonId, userId);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->listSalonClientNotesOfUser: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **salonId** | **String**|  | 
 **userId** | **String**|  | 

### Return type

[**ApiResponseClientNotesListResponse**](ApiResponseClientNotesListResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: Not defined
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

# **putClientNote**
> ApiResponseClientNoteResponse putClientNote(bookingId, clientNoteTextRequest)

Set the note text of a booking (own booking only)

JSON `{text, version}`. Sets the text only; photos are untouched. `version` is the version of the last response (`null` = expect no note yet). Blank text clears the text, allowed only while a photo remains. A new note is allowed only on a COMPLETED booking or a CONFIRMED one that has started. Sent with `Cache-Control: no-store`.

### Example
```dart
import 'package:beautica_api/api.dart';

final api = BeauticaApi().getClientNotesApi();
final String bookingId = 38400000-8cf0-11bd-b23e-10b96e4ef00d; // String | 
final ClientNoteTextRequest clientNoteTextRequest = ; // ClientNoteTextRequest | 

try {
    final response = api.putClientNote(bookingId, clientNoteTextRequest);
    print(response);
} catch on DioException (e) {
    print('Exception when calling ClientNotesApi->putClientNote: $e\n');
}
```

### Parameters

Name | Type | Description  | Notes
------------- | ------------- | ------------- | -------------
 **bookingId** | **String**|  | 
 **clientNoteTextRequest** | [**ClientNoteTextRequest**](ClientNoteTextRequest.md)|  | 

### Return type

[**ApiResponseClientNoteResponse**](ApiResponseClientNoteResponse.md)

### Authorization

No authorization required

### HTTP request headers

 - **Content-Type**: application/json
 - **Accept**: */*

[[Back to top]](#) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to Model list]](../README.md#documentation-for-models) [[Back to README]](../README.md)

