# beautica_api.model.SalonServiceMasterRef

## Load the model package
```dart
import 'package:beautica_api/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**masterId** | **String** | Matches SalonBookingSlugMasterItem.masterId; the {masterId} of the salon guest routes. | 
**masterServiceId** | **String** | This master's assignment of the service: the serviceId / masterServiceIds value of the salon guest availability, bookable-days and booking routes. | 
**durationMinutes** | **int** | Phase 609: minutes this master performs the service in — their own override, else the service's base duration (same value as ServiceSummaryDto.durationMinutes on a master link). | 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


