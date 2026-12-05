// Phase 608 — HttpFreeHoursRepository over the generated public booking API:
// shortest service (tie → first), Kyiv HH:mm start times, bookable-days.

import 'package:beautica_api/beautica_api.dart' as api;
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockApi extends Mock implements api.PublicBookingControllerApi {}

api.ServiceSummaryDto _svc(String id, int minutes) => api.ServiceSummaryDto(
  (b) => b
    ..id = id
    ..name = 'S $id'
    ..durationMinutes = minutes,
);

Response<T> _ok<T>(T data) => Response<T>(
  data: data,
  statusCode: 200,
  requestOptions: RequestOptions(path: '/x'),
);

void main() {
  late _MockApi publicApi;
  late HttpFreeHoursRepository repo;

  setUpAll(() {
    registerFallbackValue(api.Date(2026, 1, 1));
    registerFallbackValue(BuiltList<String>());
  });

  setUp(() {
    publicApi = _MockApi();
    repo = HttpFreeHoursRepository(publicApi);
  });

  void stubInfo(List<api.ServiceSummaryDto> services) {
    when(() => publicApi.info(slug: any(named: 'slug'))).thenAnswer(
      (_) async => _ok(
        api.BookingSlugInfoResponse(
          (b) => b
            ..masterName = 'Олена'
            ..services = ListBuilder<api.ServiceSummaryDto>(services)
            ..masterId = 'm1'
            ..reviewCount = 0
            ..bookable = true
            ..updatedAt = DateTime.utc(2026, 12, 5)
            ..masterType =
                api.BookingSlugInfoResponseMasterTypeEnum.INDEPENDENT_MASTER,
        ),
      ),
    );
  }

  group('shortestServiceId', () {
    test('picks the minimum duration', () async {
      stubInfo(<api.ServiceSummaryDto>[
        _svc('a', 90),
        _svc('b', 30),
        _svc('c', 60),
      ]);
      expect(await repo.shortestServiceId('olena-koval-x7k2'), 'b');
    });

    test('a tie goes to the first in list order', () async {
      stubInfo(<api.ServiceSummaryDto>[
        _svc('a', 60),
        _svc('b', 30),
        _svc('c', 30),
      ]);
      expect(await repo.shortestServiceId('olena-koval-x7k2'), 'b');
    });

    test('no usable service → a typed failure, never a null id', () async {
      stubInfo(const <api.ServiceSummaryDto>[]);
      await expectLater(
        repo.shortestServiceId('olena-koval-x7k2'),
        throwsA(isA<UnknownFailure>()),
      );
    });

    test(
      'a slug outside the backend format never reaches the network',
      () async {
        await expectLater(
          repo.shortestServiceId('../evil'),
          throwsA(isA<UnknownFailure>()),
        );
        verifyNever(() => publicApi.info(slug: any(named: 'slug')));
      },
    );
  });

  test('bookableDays keeps only `working` days as date tokens', () async {
    when(
      () => publicApi.bookableDays(
        slug: any(named: 'slug'),
        from: any(named: 'from'),
        to: any(named: 'to'),
        serviceId: any(named: 'serviceId'),
      ),
    ).thenAnswer(
      (_) async => _ok(
        BuiltList<api.MasterWorkingDayResponse>(<api.MasterWorkingDayResponse>[
          api.MasterWorkingDayResponse(
            (b) => b
              ..date = api.Date(2026, 12, 5)
              ..working = true,
          ),
          api.MasterWorkingDayResponse(
            (b) => b
              ..date = api.Date(2026, 12, 6)
              ..working = false,
          ),
        ]),
      ),
    );

    final Set<DateTime> days = await repo.bookableDays(
      'olena-koval-x7k2',
      from: DateTime(2026, 12, 5),
      to: DateTime(2026, 12, 6),
      serviceId: 'svc',
    );
    expect(days, <DateTime>{DateTime(2026, 12, 5)});
  });

  test(
    'times renders Kyiv HH:mm (winter UTC+2, summer UTC+3), sorted',
    () async {
      api.AvailableSlotResponse slot(DateTime utc) =>
          api.AvailableSlotResponse((b) => b..startsAt = utc);
      when(
        () => publicApi.availability(
          slug: any(named: 'slug'),
          date: any(named: 'date'),
          serviceId: any(named: 'serviceId'),
        ),
      ).thenAnswer(
        (_) async => _ok(
          BuiltList<api.AvailableSlotResponse>(<api.AvailableSlotResponse>[
            slot(DateTime.utc(2026, 12, 5, 12, 30)), // 14:30 Kyiv (winter)
            slot(DateTime.utc(2026, 12, 5, 7)), // 09:00 Kyiv
          ]),
        ),
      );
      expect(
        await repo.times(
          'olena-koval-x7k2',
          DateTime(2026, 12, 5),
          serviceId: 's',
        ),
        <String>['09:00', '14:30'],
      );

      when(
        () => publicApi.availability(
          slug: any(named: 'slug'),
          date: any(named: 'date'),
          serviceId: any(named: 'serviceId'),
        ),
      ).thenAnswer(
        (_) async => _ok(
          BuiltList<api.AvailableSlotResponse>(<api.AvailableSlotResponse>[
            slot(DateTime.utc(2026, 7, 10, 6)), // 09:00 Kyiv (summer)
          ]),
        ),
      );
      expect(
        await repo.times(
          'olena-koval-x7k2',
          DateTime(2026, 7, 10),
          serviceId: 's',
        ),
        <String>['09:00'],
      );
    },
  );

  test('a transport error becomes a NetworkFailure', () async {
    when(() => publicApi.info(slug: any(named: 'slug'))).thenThrow(
      DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.connectionError,
      ),
    );
    await expectLater(
      repo.shortestServiceId('olena-koval-x7k2'),
      throwsA(isA<NetworkFailure>()),
    );
  });
}
