// Phase 608 — HttpFreeHoursRepository over the generated public booking API:
// shortest service (tie → first), Kyiv HH:mm start times, bookable-days.

import 'package:beautica_api/beautica_api.dart' as api;
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_source.dart';
import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockApi extends Mock implements api.PublicBookingControllerApi {}

class _MockSalonApi extends Mock
    implements api.PublicSalonBookingControllerApi {}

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

  group('salon page (phase 610)', () {
    late _MockSalonApi salonApi;
    late HttpFreeHoursRepository salonRepo;

    setUp(() {
      salonApi = _MockSalonApi();
      salonRepo = HttpFreeHoursRepository(publicApi, salonApi);
    });

    api.SalonServiceMasterRef ref(String masterId, String msId, int minutes) =>
        api.SalonServiceMasterRef(
          (b) => b
            ..masterId = masterId
            ..masterServiceId = msId
            ..durationMinutes = minutes,
        );

    api.SalonBookingSlugMasterItem master(String id, String name) =>
        api.SalonBookingSlugMasterItem(
          (b) => b
            ..name = name
            ..masterId = id
            ..reviewCount = 0,
        );

    void stubSalonInfo({
      required List<api.SalonBookingSlugMasterItem> masters,
      required List<List<api.SalonServiceMasterRef>> coverage,
    }) {
      when(() => publicApi.salonInfo(slug: any(named: 'slug'))).thenAnswer(
        (_) async => _ok(
          api.SalonBookingSlugInfoResponse(
            (b) => b
              ..salonId = 'salon-1'
              ..name = 'Studio'
              ..reviewCount = 0
              ..bookable = true
              ..updatedAt = DateTime.utc(2026, 12, 5)
              ..masters = ListBuilder<api.SalonBookingSlugMasterItem>(masters)
              ..serviceCoverage = ListBuilder<api.SalonServiceCoverage>(
                <api.SalonServiceCoverage>[
                  for (int i = 0; i < coverage.length; i++)
                    api.SalonServiceCoverage(
                      (c) => c
                        ..serviceId = 'svc-$i'
                        ..masters = ListBuilder<api.SalonServiceMasterRef>(
                          coverage[i],
                        ),
                    ),
                ],
              ),
          ),
        ),
      );
    }

    test('salonMasters: shortest by durationMinutes per master, a tie goes '
        'to the first in coverage order, the name is the page\'s', () async {
      stubSalonInfo(
        masters: <api.SalonBookingSlugMasterItem>[
          master('m-anna', 'Анна Мельник'),
          master('m-bella', 'Белла Іванюк'),
        ],
        coverage: <List<api.SalonServiceMasterRef>>[
          <api.SalonServiceMasterRef>[
            ref('m-anna', 'ms-a-90', 90),
            ref('m-bella', 'ms-b-60', 60),
          ],
          <api.SalonServiceMasterRef>[
            ref('m-anna', 'ms-a-30', 30),
            ref('m-bella', 'ms-b-60-late', 60),
          ],
          <api.SalonServiceMasterRef>[ref('m-anna', 'ms-a-30-late', 30)],
        ],
      );
      final Map<String, FreeHoursSalonMaster> m = await salonRepo.salonMasters(
        'studio-kyiv-ab12',
      );
      expect(m['m-anna']?.serviceId, 'ms-a-30');
      expect(m['m-anna']?.name, 'Анна Мельник');
      expect(m['m-bella']?.serviceId, 'ms-b-60');
    });

    test(
      'salonMasters: a master without a service reference is left out',
      () async {
        stubSalonInfo(
          masters: <api.SalonBookingSlugMasterItem>[
            master('m-anna', 'Анна'),
            master('m-idle', 'Без послуг'),
          ],
          coverage: <List<api.SalonServiceMasterRef>>[
            <api.SalonServiceMasterRef>[ref('m-anna', 'ms-a', 45)],
          ],
        );
        final Map<String, FreeHoursSalonMaster> m = await salonRepo
            .salonMasters('studio-kyiv-ab12');
        expect(m.keys, <String>['m-anna']);
      },
    );

    test('salonTimes hits the per-master route with the masterServiceId and '
        'renders Kyiv HH:mm in order', () async {
      when(
        () => salonApi.availability1(
          slug: any(named: 'slug'),
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          serviceId: any(named: 'serviceId'),
        ),
      ).thenAnswer(
        (_) async => _ok(
          BuiltList<api.AvailableSlotResponse>(<api.AvailableSlotResponse>[
            api.AvailableSlotResponse(
              (b) => b
                ..startsAt = DateTime.utc(2026, 12, 8, 12, 30)
                ..endsAt = DateTime.utc(2026, 12, 8, 13, 30),
            ),
            api.AvailableSlotResponse(
              (b) => b
                ..startsAt = DateTime.utc(2026, 12, 8, 8)
                ..endsAt = DateTime.utc(2026, 12, 8, 9),
            ),
          ]),
        ),
      );
      final List<String> t = await salonRepo.salonTimes(
        'studio-kyiv-ab12',
        'm-anna',
        DateTime(2026, 12, 8),
        masterServiceId: 'ms-a-30',
      );
      expect(t, <String>['10:00', '14:30']);
      final BuiltList<String> sent =
          verify(
                () => salonApi.availability1(
                  slug: 'studio-kyiv-ab12',
                  masterId: 'm-anna',
                  date: any(named: 'date'),
                  serviceId: captureAny(named: 'serviceId'),
                ),
              ).captured.single
              as BuiltList<String>;
      expect(sent.toList(), <String>['ms-a-30']);
      verifyNever(
        () => publicApi.availability(
          slug: any(named: 'slug'),
          date: any(named: 'date'),
          serviceId: any(named: 'serviceId'),
        ),
      );
    });

    test(
      'salonBookableDays keeps only `working` days of that master',
      () async {
        when(
          () => salonApi.bookableDays1(
            slug: any(named: 'slug'),
            masterId: any(named: 'masterId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            serviceId: any(named: 'serviceId'),
          ),
        ).thenAnswer(
          (_) async => _ok(
            BuiltList<api.MasterWorkingDayResponse>(
              <api.MasterWorkingDayResponse>[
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
              ],
            ),
          ),
        );
        final Set<DateTime> days = await salonRepo.salonBookableDays(
          'studio-kyiv-ab12',
          'm-anna',
          from: DateTime(2026, 12, 5),
          to: DateTime(2026, 12, 6),
          masterServiceId: 'ms-a-30',
        );
        expect(days, <DateTime>{DateTime(2026, 12, 5)});
      },
    );

    test('a salon read without the salon api is a typed failure', () async {
      await expectLater(
        repo.salonTimes(
          'studio-kyiv-ab12',
          'm',
          DateTime(2026, 12, 8),
          masterServiceId: 's',
        ),
        throwsA(isA<UnknownFailure>()),
      );
    });

    test(
      'a slug outside the backend format never reaches the network',
      () async {
        await expectLater(
          salonRepo.salonMasters('../evil'),
          throwsA(isA<UnknownFailure>()),
        );
        verifyNever(() => publicApi.salonInfo(slug: any(named: 'slug')));
      },
    );
  });
}
