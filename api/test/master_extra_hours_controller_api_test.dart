import 'package:test/test.dart';
import 'package:beautica_api/beautica_api.dart';

/// tests for MasterExtraHoursControllerApi
void main() {
  final instance = BeauticaApi().getMasterExtraHoursControllerApi();

  group(MasterExtraHoursControllerApi, () {
    //Future<ApiResponseEffectiveDayResponse> addExtraHours(String masterId, Date date, AddExtraHoursRequest addExtraHoursRequest) async
    test('test addExtraHours', () async {
      // TODO
    });

    //Future<ApiResponseVoid> deleteExtraHours(String masterId, Date date, { bool cancelOverlapping }) async
    test('test deleteExtraHours', () async {
      // TODO
    });

    //Future<ApiResponseListExtraHoursResponse> getExtraHours(String masterId, Date from, Date to) async
    test('test getExtraHours', () async {
      // TODO
    });

    //Future<ApiResponseOverrideConflictPreviewResponse> previewExtraHoursConflicts(String masterId, ExtraHoursConflictQueryRequest extraHoursConflictQueryRequest) async
    test('test previewExtraHoursConflicts', () async {
      // TODO
    });

    //Future<ApiResponseExtraHoursResponse> replaceExtraHours(String masterId, Date date, ExtraHoursRequest extraHoursRequest) async
    test('test replaceExtraHours', () async {
      // TODO
    });
  });
}
