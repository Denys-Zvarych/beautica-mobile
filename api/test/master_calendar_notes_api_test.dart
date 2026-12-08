import 'package:test/test.dart';
import 'package:beautica_api/beautica_api.dart';

/// tests for MasterCalendarNotesApi
void main() {
  final instance = BeauticaApi().getMasterCalendarNotesApi();

  group(MasterCalendarNotesApi, () {
    // Add a calendar note; 409 when it overlaps an active booking
    //
    //Future<ApiResponseTimeBlockResponse> createTimeBlock(String masterId, TimeBlockRequest timeBlockRequest) async
    test('test createTimeBlock', () async {
      // TODO
    });

    // Delete a calendar note
    //
    //Future deleteTimeBlock(String masterId, String id) async
    test('test deleteTimeBlock', () async {
      // TODO
    });

    // List calendar notes overlapping a window (at most 93 days)
    //
    //Future<ApiResponseListTimeBlockResponse> listTimeBlocks(String masterId, DateTime from, DateTime to) async
    test('test listTimeBlocks', () async {
      // TODO
    });

    // Edit a calendar note; 409 when the new range overlaps an active booking
    //
    //Future<ApiResponseTimeBlockResponse> updateTimeBlock(String masterId, String id, TimeBlockRequest timeBlockRequest) async
    test('test updateTimeBlock', () async {
      // TODO
    });
  });
}
