// Phase 15.1 — Unit tests for [HttpScheduleRepository].
//
// Strategy mirrors working_hours_repository_test.dart: mock MasterControllerApi
// with mocktail, construct the repo directly with a fixed masterId. No
// ProviderScope.
//
// Covers: the bounded-range guard (>366 days throws BEFORE any API call);
// listOverrides multi-row mapping; 400 → ValidationFailure; connectionError →
// NetworkFailure; empty masterId → UnauthorizedFailure (no call).

import 'package:beautica_api/beautica_api.dart';
import 'package:built_collection/built_collection.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/features/schedule/data/schedule_repository.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockMasterControllerApi extends Mock implements MasterControllerApi {}

class _MockExtraHoursApi extends Mock
    implements MasterExtraHoursControllerApi {}

const _masterId = 'master-1';
const _path = '/api/v1/masters/$_masterId/effective-schedule';

Response<ApiResponseListScheduleOverrideResponse> _overridesEnvelope(
  Iterable<ScheduleOverrideResponse> rows,
) {
  final envelope = ApiResponseListScheduleOverrideResponse(
    (b) => b
      ..success = true
      ..data.replace(rows),
  );
  return Response<ApiResponseListScheduleOverrideResponse>(
    data: envelope,
    requestOptions: RequestOptions(path: _path),
    statusCode: 200,
  );
}

const _weeklyPath = '/api/v1/masters/$_masterId/weekly-schedules';

Response<ApiResponseListWeeklyScheduleResponse> _weeklyEnvelope(
  Iterable<WeeklyScheduleResponse> rows,
) {
  final envelope = ApiResponseListWeeklyScheduleResponse(
    (b) => b
      ..success = true
      ..data.replace(rows),
  );
  return Response<ApiResponseListWeeklyScheduleResponse>(
    data: envelope,
    requestOptions: RequestOptions(path: _weeklyPath),
    statusCode: 200,
  );
}

/// A persisted weekly template row carrying its server [id] — Mon 09:00–18:00,
/// every other day omitted (the backend may send a sparse week).
WeeklyScheduleResponse _weeklyRow({required String? id}) =>
    WeeklyScheduleResponse(
      (b) => b
        ..id = id
        ..validFrom = Date(2026, 6, 1)
        ..days = ListBuilder<WeeklyScheduleDayResponse>(
          <WeeklyScheduleDayResponse>[
            WeeklyScheduleDayResponse(
              (db) => db
                ..dayOfWeek = 1
                ..intervals = ListBuilder<WorkIntervalDto>(<WorkIntervalDto>[
                  WorkIntervalDto(
                    (i) => i
                      ..startTime = '09:00:00'
                      ..endTime = '18:00:00',
                  ),
                ]),
            ),
          ],
        ),
    );

ScheduleOverrideResponse _dayOffRow(int year, int month, int day) =>
    ScheduleOverrideResponse(
      (b) => b
        ..date = Date(year, month, day)
        ..kind = ScheduleOverrideResponseKindEnum.DAY_OFF,
    );

void main() {
  late _MockMasterControllerApi masterApi;
  late HttpScheduleRepository repository;

  setUpAll(() {
    registerFallbackValue(Date(2026, 1, 1));
    registerFallbackValue(
      ScheduleOverrideRequest(
        (b) => b
          ..date = Date(2026, 1, 1)
          ..cancelOverlapping = false
          ..kind = ScheduleOverrideRequestKindEnum.DAY_OFF,
      ),
    );
    registerFallbackValue(
      OverrideConflictQueryRequest(
        (b) => b
          ..from = Date(2026, 1, 1)
          ..to = Date(2026, 1, 1)
          ..kind = OverrideConflictQueryRequestKindEnum.DAY_OFF,
      ),
    );
  });

  setUp(() {
    masterApi = _MockMasterControllerApi();
    repository = HttpScheduleRepository(
      masterApi: masterApi,
      masterId: _masterId,
    );
  });

  group('bounded-range guard — fails before any API call', () {
    // The guard asserts in debug (test) mode and throws ValidationFailure in
    // release; tests run with asserts ON, so an AssertionError fires first. The
    // contract under audit is "rejects BEFORE any API call" — accept either the
    // debug AssertionError or the release ValidationFailure, and prove no call.
    final rejectsBeforeCall = throwsA(
      anyOf(isA<AssertionError>(), isA<ValidationFailure>()),
    );

    test(
      'effectiveSchedule >366-day range rejects before any API call',
      () async {
        final from = DateTime(2026, 1, 1);
        final to = DateTime(2027, 6, 1); // ~516 days

        await expectLater(
          repository.effectiveSchedule(from, to),
          rejectsBeforeCall,
        );

        verifyNever(
          () => masterApi.getEffectiveSchedule(
            masterId: any(named: 'masterId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
          ),
        );
      },
    );

    test('listOverrides >366-day range rejects before any API call', () async {
      await expectLater(
        repository.listOverrides(DateTime(2026, 1, 1), DateTime(2027, 6, 1)),
        rejectsBeforeCall,
      );

      verifyNever(
        () => masterApi.getOverrides(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      );
    });

    test(
      'inverted range (to before from) rejects before any API call',
      () async {
        await expectLater(
          repository.effectiveSchedule(
            DateTime(2026, 6, 10),
            DateTime(2026, 6, 1),
          ),
          rejectsBeforeCall,
        );

        verifyNever(
          () => masterApi.getEffectiveSchedule(
            masterId: any(named: 'masterId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
          ),
        );
      },
    );

    // Phase 15.6 — pin the guard on listOverrides for the INVERTED case too. The
    // existing >366-day test covers listOverrides' upper bound; this adds the
    // ordering half so BOTH range methods reject BOTH invariants before any call.
    test('listOverrides inverted range rejects before any API call', () async {
      await expectLater(
        repository.listOverrides(DateTime(2026, 6, 10), DateTime(2026, 6, 1)),
        rejectsBeforeCall,
      );

      verifyNever(
        () => masterApi.getOverrides(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      );
    });

    // Phase 15.6 — the guard's ACCEPT path: a normal in-bounds window (and the
    // exact 366-day boundary, which is inclusive) must pass through to the API.
    // Without this, all three guard tests above would still pass if the guard
    // rejected EVERYTHING — this proves it admits the valid range.
    test('a normal month range passes the guard and reaches the API', () async {
      when(
        () => masterApi.getEffectiveSchedule(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).thenAnswer(
        (_) async => Response<ApiResponseListEffectiveDayResponse>(
          data: ApiResponseListEffectiveDayResponse((b) => b..success = true),
          requestOptions: RequestOptions(path: _path),
          statusCode: 200,
        ),
      );

      await repository.effectiveSchedule(
        DateTime(2026, 6, 1),
        DateTime(2026, 6, 30),
      );

      verify(
        () => masterApi.getEffectiveSchedule(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).called(1);
    });

    test(
      'the inclusive 366-day boundary is accepted (reaches the API)',
      () async {
        when(
          () => masterApi.getOverrides(
            masterId: any(named: 'masterId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
          ),
        ).thenAnswer(
          (_) async => _overridesEnvelope(const <ScheduleOverrideResponse>[]),
        );

        final from = DateTime(2026, 1, 1);
        // Exactly kMaxScheduleRangeDays apart → span == 366 → on the inclusive bound.
        final to = from.add(const Duration(days: kMaxScheduleRangeDays));

        await repository.listOverrides(from, to);

        verify(
          () => masterApi.getOverrides(
            masterId: any(named: 'masterId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
          ),
        ).called(1);
      },
    );
  });

  group('listOverrides — happy path', () {
    test('a multi-row range maps to N single-date overrides', () async {
      when(
        () => masterApi.getOverrides(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).thenAnswer(
        (_) async => _overridesEnvelope(<ScheduleOverrideResponse>[
          _dayOffRow(2026, 6, 10),
          _dayOffRow(2026, 6, 11),
          _dayOffRow(2026, 6, 12),
        ]),
      );

      final overrides = await repository.listOverrides(
        DateTime(2026, 6, 1),
        DateTime(2026, 6, 30),
      );

      expect(overrides, hasLength(3));
      expect(overrides.every((o) => o.isSingleDay), isTrue);
      expect(overrides.map((o) => o.start.day), [10, 11, 12]);
      expect(overrides.every((o) => o.kind == OverrideKind.dayOff), isTrue);
    });

    test('null data → empty list', () async {
      when(
        () => masterApi.getOverrides(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).thenAnswer(
        (_) async => Response<ApiResponseListScheduleOverrideResponse>(
          data: ApiResponseListScheduleOverrideResponse(
            (b) => b..success = true,
          ),
          requestOptions: RequestOptions(path: _path),
          statusCode: 200,
        ),
      );

      final overrides = await repository.listOverrides(
        DateTime(2026, 6, 1),
        DateTime(2026, 6, 30),
      );
      expect(overrides, isEmpty);
    });
  });

  group('clearOverride — happy path', () {
    test(
      'DELETEs the override on the given date and completes (void)',
      () async {
        when(
          () => masterApi.clearOverride(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            cancelOverlapping: any(named: 'cancelOverlapping'),
          ),
        ).thenAnswer(
          (_) async => Response<ApiResponseVoid>(
            data: ApiResponseVoid((b) => b..success = true),
            requestOptions: RequestOptions(
              path: '/api/v1/masters/$_masterId/overrides',
            ),
            statusCode: 200,
          ),
        );

        await expectLater(
          repository.clearOverride(DateTime(2026, 6, 10)),
          completes,
        );

        // The DateTime's year/month/day must reach the API as the wire Date,
        // addressed to this master.
        verify(
          () => masterApi.clearOverride(
            masterId: _masterId,
            date: Date(2026, 6, 10),
            cancelOverlapping: false,
          ),
        ).called(1);
      },
    );

    test('connectionError → NetworkFailure', () async {
      when(
        () => masterApi.clearOverride(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          cancelOverlapping: any(named: 'cancelOverlapping'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(
            path: '/api/v1/masters/$_masterId/overrides',
          ),
          type: DioExceptionType.connectionError,
        ),
      );

      await expectLater(
        repository.clearOverride(DateTime(2026, 6, 10)),
        throwsA(isA<NetworkFailure>()),
      );
    });

    test('empty masterId → UnauthorizedFailure, no API call', () async {
      final unauthRepo = HttpScheduleRepository(
        masterApi: masterApi,
        masterId: '',
      );

      await expectLater(
        unauthRepo.clearOverride(DateTime(2026, 6, 10)),
        throwsA(isA<UnauthorizedFailure>()),
      );

      verifyNever(
        () => masterApi.clearOverride(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          cancelOverlapping: any(named: 'cancelOverlapping'),
        ),
      );
    });
  });

  group('deleteWeeklySchedule — happy path', () {
    test(
      'DELETEs the template by id for this master and completes (void)',
      () async {
        when(
          () => masterApi.deleteWeeklySchedule(
            masterId: any(named: 'masterId'),
            scheduleId: any(named: 'scheduleId'),
          ),
        ).thenAnswer(
          (_) async => Response<ApiResponseVoid>(
            data: ApiResponseVoid((b) => b..success = true),
            requestOptions: RequestOptions(path: _weeklyPath),
            statusCode: 200,
          ),
        );

        await expectLater(
          repository.deleteWeeklySchedule('sched-42'),
          completes,
        );

        verify(
          () => masterApi.deleteWeeklySchedule(
            masterId: _masterId,
            scheduleId: 'sched-42',
          ),
        ).called(1);
      },
    );

    test('connectionError → NetworkFailure', () async {
      when(
        () => masterApi.deleteWeeklySchedule(
          masterId: any(named: 'masterId'),
          scheduleId: any(named: 'scheduleId'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: _weeklyPath),
          type: DioExceptionType.connectionError,
        ),
      );

      await expectLater(
        repository.deleteWeeklySchedule('sched-42'),
        throwsA(isA<NetworkFailure>()),
      );
    });

    test('empty masterId → UnauthorizedFailure, no API call', () async {
      final unauthRepo = HttpScheduleRepository(
        masterApi: masterApi,
        masterId: '',
      );

      await expectLater(
        unauthRepo.deleteWeeklySchedule('sched-42'),
        throwsA(isA<UnauthorizedFailure>()),
      );

      verifyNever(
        () => masterApi.deleteWeeklySchedule(
          masterId: any(named: 'masterId'),
          scheduleId: any(named: 'scheduleId'),
        ),
      );
    });
  });

  // ── Regression: list path must yield self-identifying templates ───────────
  //
  // The dropped-id bug lived on THIS path. `listWeeklySchedules` maps each row
  // through `weeklyScheduleFromResponse` with no explicit `id:` override, so the
  // id has to ride in on `dto.id`. When it didn't, every loaded template had
  // `id == null` → the editor's create-vs-update diff (`existing.id`) chose
  // CREATE on the second save → a duplicate window → backend overlap rejection.
  //
  // The behavioral assertion: given a persisted row with a non-null wire id,
  // the listed `WeeklySchedule` carries that exact id (NOT null) — which is what
  // makes the editor PUT (`scheduleId: <that id>`) instead of POST.
  group('listWeeklySchedules — id propagation (dropped-id regression)', () {
    test(
      'a persisted row keeps its server id (non-null, equal to dto.id)',
      () async {
        when(
          () => masterApi.getWeeklySchedules(masterId: any(named: 'masterId')),
        ).thenAnswer(
          (_) async => _weeklyEnvelope(<WeeklyScheduleResponse>[
            _weeklyRow(id: 'sched-42'),
          ]),
        );

        final templates = await repository.listWeeklySchedules();

        expect(templates, hasLength(1));
        expect(
          templates.single.id,
          'sched-42',
          reason:
              'the reloaded list template must be self-identifying so the editor '
              'PUTs with this id rather than POSTing a duplicate window',
        );
        expect(
          templates.single.id,
          isNotNull,
          reason:
              'a null id here is the exact bug: it forces a duplicate CREATE',
        );
      },
    );

    test('null data → empty list', () async {
      when(
        () => masterApi.getWeeklySchedules(masterId: any(named: 'masterId')),
      ).thenAnswer(
        (_) async => Response<ApiResponseListWeeklyScheduleResponse>(
          data: ApiResponseListWeeklyScheduleResponse((b) => b..success = true),
          requestOptions: RequestOptions(path: _weeklyPath),
          statusCode: 200,
        ),
      );

      expect(await repository.listWeeklySchedules(), isEmpty);
    });
  });

  group('error mapping', () {
    test('400 pre-mapped ValidationFailure is surfaced unchanged', () async {
      const mapped = ValidationFailure(
        fieldErrors: {'from': 'range too large'},
      );
      when(
        () => masterApi.getEffectiveSchedule(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: _path),
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: RequestOptions(path: _path),
            statusCode: 400,
          ),
          error: mapped,
        ),
      );

      await expectLater(
        repository.effectiveSchedule(
          DateTime(2026, 6, 1),
          DateTime(2026, 6, 30),
        ),
        throwsA(same(mapped)),
      );
    });

    test('connectionError → NetworkFailure', () async {
      when(
        () => masterApi.getEffectiveSchedule(
          masterId: any(named: 'masterId'),
          from: any(named: 'from'),
          to: any(named: 'to'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: _path),
          type: DioExceptionType.connectionError,
        ),
      );

      await expectLater(
        repository.effectiveSchedule(
          DateTime(2026, 6, 1),
          DateTime(2026, 6, 30),
        ),
        throwsA(isA<NetworkFailure>()),
      );
    });
  });

  group('auth guard', () {
    test('empty masterId → UnauthorizedFailure, no API call', () async {
      final unauthRepo = HttpScheduleRepository(
        masterApi: masterApi,
        masterId: '',
      );

      await expectLater(
        unauthRepo.listWeeklySchedules(),
        throwsA(isA<UnauthorizedFailure>()),
      );

      verifyNever(
        () => masterApi.getWeeklySchedules(masterId: any(named: 'masterId')),
      );
    });

    test(
      'empty masterId short-circuits effectiveSchedule before range guard',
      () async {
        final unauthRepo = HttpScheduleRepository(
          masterApi: masterApi,
          masterId: '',
        );

        await expectLater(
          unauthRepo.effectiveSchedule(
            DateTime(2026, 6, 1),
            DateTime(2026, 6, 30),
          ),
          throwsA(isA<UnauthorizedFailure>()),
        );

        verifyNever(
          () => masterApi.getEffectiveSchedule(
            masterId: any(named: 'masterId'),
            from: any(named: 'from'),
            to: any(named: 'to'),
          ),
        );
      },
    );
  });

  // ── 2026-07-26 booking-conflict design ──────────────────────────────────
  //
  // Zero coverage existed for `previewConflicts` or the `putOverride` 409/429
  // mapping before this audit (mobile-qa, 2026-07-26). Both are wire-boundary
  // behaviour no widget test (which mocks `ScheduleRepository`, never
  // `MasterControllerApi`) can reach.
  group('M583 / SCH-51 — reset-to-template gate (CLEAR)', () {
    test('previewClearConflicts POSTs kind CLEAR for [date, date] only — no '
        'mode / intervals / times', () async {
      OverrideConflictQueryRequest? sent;
      when(
        () => masterApi.previewOverrideConflicts(
          masterId: any(named: 'masterId'),
          overrideConflictQueryRequest: any(
            named: 'overrideConflictQueryRequest',
          ),
        ),
      ).thenAnswer((inv) async {
        sent =
            inv.namedArguments[#overrideConflictQueryRequest]
                as OverrideConflictQueryRequest;
        return Response<ApiResponseOverrideConflictPreviewResponse>(
          data: ApiResponseOverrideConflictPreviewResponse(
            (b) => b
              ..success = true
              ..data.replace(
                OverrideConflictPreviewResponse(
                  (d) => d
                    ..totalCount = 0
                    ..truncated = false
                    ..scanTruncated = false,
                ),
              ),
          ),
          requestOptions: RequestOptions(path: _path),
          statusCode: 200,
        );
      });

      final check = await repository.previewClearConflicts(
        DateTime(2026, 6, 10),
      );

      expect(check.isNotEmpty, isFalse);
      expect(sent!.kind, OverrideConflictQueryRequestKindEnum.CLEAR);
      expect(sent!.from, Date(2026, 6, 10));
      expect(sent!.to, Date(2026, 6, 10));
      expect(sent!.mode, isNull);
      expect(sent!.intervals, isNull);
      expect(sent!.times, isNull);
    });

    test('clearOverride forwards the consent flag to the DELETE', () async {
      when(
        () => masterApi.clearOverride(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          cancelOverlapping: any(named: 'cancelOverlapping'),
        ),
      ).thenAnswer(
        (_) async => Response<ApiResponseVoid>(
          data: ApiResponseVoid((b) => b..success = true),
          requestOptions: RequestOptions(path: _path),
          statusCode: 200,
        ),
      );

      await repository.clearOverride(
        DateTime(2026, 6, 10),
        cancelOverlapping: true,
      );

      verify(
        () => masterApi.clearOverride(
          masterId: _masterId,
          date: Date(2026, 6, 10),
          cancelOverlapping: true,
        ),
      ).called(1);
    });

    DioException dio(int status, {Map<String, List<String>>? headers}) =>
        DioException(
          requestOptions: RequestOptions(path: _path),
          type: DioExceptionType.badResponse,
          response: Response<Object>(
            requestOptions: RequestOptions(path: _path),
            statusCode: status,
            headers: Headers.fromMap(headers ?? const {}),
          ),
        );

    void stubDelete(DioException e) => when(
      () => masterApi.clearOverride(
        masterId: any(named: 'masterId'),
        date: any(named: 'date'),
        cancelOverlapping: any(named: 'cancelOverlapping'),
      ),
    ).thenThrow(e);

    void stubPreview(DioException e) => when(
      () => masterApi.previewOverrideConflicts(
        masterId: any(named: 'masterId'),
        overrideConflictQueryRequest: any(
          named: 'overrideConflictQueryRequest',
        ),
      ),
    ).thenThrow(e);

    test('clearOverride maps 409 → ConflictFailure', () async {
      stubDelete(dio(409));
      await expectLater(
        repository.clearOverride(DateTime(2026, 6, 10)),
        throwsA(isA<ConflictFailure>()),
      );
    });

    test('clearOverride maps 429 + Retry-After → '
        'ScheduleOverrideRateLimitedFailure(retryAfterSeconds: 42)', () async {
      stubDelete(
        dio(
          429,
          headers: {
            'retry-after': ['42'],
          },
        ),
      );
      await expectLater(
        repository.clearOverride(DateTime(2026, 6, 10)),
        throwsA(
          isA<ScheduleOverrideRateLimitedFailure>().having(
            (f) => f.retryAfterSeconds,
            'retryAfterSeconds',
            42,
          ),
        ),
      );
    });

    test('previewClearConflicts maps 429 + Retry-After → '
        'ScheduleOverrideRateLimitedFailure(retryAfterSeconds: 17)', () async {
      stubPreview(
        dio(
          429,
          headers: {
            'retry-after': ['17'],
          },
        ),
      );
      await expectLater(
        repository.previewClearConflicts(DateTime(2026, 6, 10)),
        throwsA(
          isA<ScheduleOverrideRateLimitedFailure>().having(
            (f) => f.retryAfterSeconds,
            'retryAfterSeconds',
            17,
          ),
        ),
      );
    });
  });

  group('previewConflicts — happy path', () {
    test('maps the response envelope to OverrideConflictCheck', () async {
      final row = OverrideConflictResponse(
        (b) => b
          ..bookingId = 'b1'
          ..date = Date(2026, 6, 10)
          ..startsAt = DateTime.utc(2026, 6, 10, 10)
          ..endsAt = DateTime.utc(2026, 6, 10, 11)
          ..clientDisplayName = 'Клієнт'
          ..serviceName = 'Послуга',
      );
      final envelope = ApiResponseOverrideConflictPreviewResponse(
        (b) => b
          ..success = true
          ..data.replace(
            OverrideConflictPreviewResponse(
              (d) => d
                ..conflicts.replace(<OverrideConflictResponse>[row])
                ..totalCount = 1
                ..truncated = false
                ..scanTruncated = false,
            ),
          ),
      );
      when(
        () => masterApi.previewOverrideConflicts(
          masterId: any(named: 'masterId'),
          overrideConflictQueryRequest: any(
            named: 'overrideConflictQueryRequest',
          ),
        ),
      ).thenAnswer(
        (_) async => Response<ApiResponseOverrideConflictPreviewResponse>(
          data: envelope,
          requestOptions: RequestOptions(path: _path),
          statusCode: 200,
        ),
      );

      final span = ScheduleOverride.dayOff(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 6, 10),
      );
      final check = await repository.previewConflicts(span);

      expect(check.conflicts, hasLength(1));
      expect(check.conflicts.single.bookingId, 'b1');
      expect(check.totalCount, 1);
    });

    test('a span wider than kMaxScheduleRangeDays rejects BEFORE any API '
        'call', () async {
      // Mirrors the "bounded-range guard" group above: asserts run in test
      // mode, so the debug AssertionError fires before the release
      // ValidationFailure path would.
      final span = ScheduleOverride.dayOff(
        start: DateTime(2026, 1, 1),
        end: DateTime(2028, 1, 1),
      );
      await expectLater(
        repository.previewConflicts(span),
        throwsA(anyOf(isA<AssertionError>(), isA<ValidationFailure>())),
      );
      verifyNever(
        () => masterApi.previewOverrideConflicts(
          masterId: any(named: 'masterId'),
          overrideConflictQueryRequest: any(
            named: 'overrideConflictQueryRequest',
          ),
        ),
      );
    });

    test('empty masterId → UnauthorizedFailure, no API call', () async {
      final unauthRepo = HttpScheduleRepository(
        masterApi: masterApi,
        masterId: '',
      );
      final span = ScheduleOverride.dayOff(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 6, 10),
      );
      await expectLater(
        unauthRepo.previewConflicts(span),
        throwsA(isA<UnauthorizedFailure>()),
      );
      verifyNever(
        () => masterApi.previewOverrideConflicts(
          masterId: any(named: 'masterId'),
          overrideConflictQueryRequest: any(
            named: 'overrideConflictQueryRequest',
          ),
        ),
      );
    });
  });

  group('replaceExtraHours — B587 wire key on PUT + preview', () {
    // built_value's default structured form is `{'': [k1, v1, k2, v2, ...]}`.
    Map<String, dynamic> wireMap(Object serialized) {
      final List<Object?> flat =
          (serialized as Map<Object?, Object?>)[''] as List<Object?>;
      return <String, dynamic>{
        for (int i = 0; i < flat.length; i += 2)
          flat[i]! as String: flat[i + 1],
      };
    }

    ScheduleOverride custom({required bool replace}) => ScheduleOverride.custom(
      start: DateTime(2026, 6, 10),
      end: DateTime(2026, 6, 10),
      intervals: <WorkInterval>[
        WorkInterval(
          start: const TimeOfDay(hour: 9, minute: 0),
          end: const TimeOfDay(hour: 12, minute: 0),
        ),
      ],
      replaceExtraHours: replace,
    );

    Future<Map<String, dynamic>> putBody(ScheduleOverride o) async {
      ScheduleOverrideRequest? sent;
      when(
        () => masterApi.upsertOverride(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          scheduleOverrideRequest: any(named: 'scheduleOverrideRequest'),
        ),
      ).thenAnswer((inv) async {
        sent =
            inv.namedArguments[#scheduleOverrideRequest]
                as ScheduleOverrideRequest;
        throw const ServerFailure();
      });
      await repository.putOverride(o).then((_) {}, onError: (_) {});
      return wireMap(standardSerializers.serialize(sent!)!);
    }

    Future<Map<String, dynamic>> previewBody(ScheduleOverride o) async {
      OverrideConflictQueryRequest? sent;
      when(
        () => masterApi.previewOverrideConflicts(
          masterId: any(named: 'masterId'),
          overrideConflictQueryRequest: any(
            named: 'overrideConflictQueryRequest',
          ),
        ),
      ).thenAnswer((inv) async {
        sent =
            inv.namedArguments[#overrideConflictQueryRequest]
                as OverrideConflictQueryRequest;
        throw const ServerFailure();
      });
      await repository.previewConflicts(o).then((_) {}, onError: (_) {});
      return wireMap(standardSerializers.serialize(sent!)!);
    }

    test('PUT carries replaceExtraHours: true only when asked', () async {
      expect((await putBody(custom(replace: true)))['replaceExtraHours'], true);
      expect(
        (await putBody(
          custom(replace: false),
        )).containsKey('replaceExtraHours'),
        isFalse,
      );
    });

    test('preview carries replaceExtraHours: true only when asked', () async {
      expect(
        (await previewBody(custom(replace: true)))['replaceExtraHours'],
        true,
      );
      expect(
        (await previewBody(
          custom(replace: false),
        )).containsKey('replaceExtraHours'),
        isFalse,
      );
    });

    test('a DAY_OFF write never carries the flag', () async {
      final body = await putBody(
        ScheduleOverride.dayOff(
          start: DateTime(2026, 6, 10),
          end: DateTime(2026, 6, 10),
        ),
      );
      expect(body.containsKey('replaceExtraHours'), isFalse);
    });
  });

  group('putOverride — 2026-07-26 conflict-write status mapping', () {
    test(
      '409 (conflict set changed since preview) → ConflictFailure',
      () async {
        when(
          () => masterApi.upsertOverride(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            scheduleOverrideRequest: any(named: 'scheduleOverrideRequest'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: RequestOptions(path: _path),
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: RequestOptions(path: _path),
              statusCode: 409,
            ),
          ),
        );

        final override = ScheduleOverride.dayOff(
          start: DateTime(2026, 6, 10),
          end: DateTime(2026, 6, 10),
        );
        await expectLater(
          repository.putOverride(override, cancelOverlapping: true),
          throwsA(isA<ConflictFailure>()),
        );
      },
    );

    test(
      '429 (write rate limit / aggregate decline budget) → '
      'ScheduleOverrideRateLimitedFailure carrying the parsed Retry-After',
      () async {
        when(
          () => masterApi.upsertOverride(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            scheduleOverrideRequest: any(named: 'scheduleOverrideRequest'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: RequestOptions(path: _path),
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: RequestOptions(path: _path),
              statusCode: 429,
              headers: Headers.fromMap(<String, List<String>>{
                'retry-after': <String>['30'],
              }),
            ),
          ),
        );

        final override = ScheduleOverride.dayOff(
          start: DateTime(2026, 6, 10),
          end: DateTime(2026, 6, 10),
        );

        await expectLater(
          repository.putOverride(override, cancelOverlapping: true),
          throwsA(
            isA<ScheduleOverrideRateLimitedFailure>().having(
              (f) => f.retryAfterSeconds,
              'retryAfterSeconds',
              30,
            ),
          ),
        );
      },
    );

    test(
      '429 with no Retry-After header → retryAfterSeconds is null (the UI '
      'falls back to a static "try later" message, not a broken countdown)',
      () async {
        when(
          () => masterApi.upsertOverride(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            scheduleOverrideRequest: any(named: 'scheduleOverrideRequest'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: RequestOptions(path: _path),
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: RequestOptions(path: _path),
              statusCode: 429,
            ),
          ),
        );

        final override = ScheduleOverride.dayOff(
          start: DateTime(2026, 6, 10),
          end: DateTime(2026, 6, 10),
        );

        await expectLater(
          repository.putOverride(override, cancelOverlapping: true),
          throwsA(
            isA<ScheduleOverrideRateLimitedFailure>().having(
              (f) => f.retryAfterSeconds,
              'retryAfterSeconds',
              isNull,
            ),
          ),
        );
      },
    );

    test('a plain 500 on putOverride still falls through to the generic mapper '
        '(the 409/429 special-casing does not swallow every status)', () async {
      when(
        () => masterApi.upsertOverride(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          scheduleOverrideRequest: any(named: 'scheduleOverrideRequest'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: RequestOptions(path: _path),
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: RequestOptions(path: _path),
            statusCode: 500,
          ),
        ),
      );

      final override = ScheduleOverride.dayOff(
        start: DateTime(2026, 6, 10),
        end: DateTime(2026, 6, 10),
      );

      await expectLater(
        repository.putOverride(override, cancelOverlapping: true),
        throwsA(isA<ServerFailure>()),
      );
    });
  });

  group('addExtraHours — M559 POST /extra-hours/{date}/add', () {
    late _MockExtraHoursApi extraApi;
    late HttpScheduleRepository repo;
    const addPath = '/api/v1/masters/$_masterId/extra-hours/2026-12-05/add';

    setUpAll(() {
      registerFallbackValue(
        AddExtraHoursRequest(
          (b) => b..mode = AddExtraHoursRequestModeEnum.INTERVAL,
        ),
      );
    });

    setUp(() {
      extraApi = _MockExtraHoursApi();
      repo = HttpScheduleRepository(
        masterApi: _MockMasterControllerApi(),
        masterId: _masterId,
        extraHoursApi: extraApi,
      );
    });

    Response<ApiResponseEffectiveDayResponse> ok() {
      final EffectiveDayResponse day = EffectiveDayResponse(
        (b) => b
          ..date = Date(2026, 12, 5)
          ..source_ = EffectiveDayResponseSource_Enum.NO_SCHEDULE
          ..extra = ExtraHoursDto(
            (e) => e
              ..mode = ExtraHoursDtoModeEnum.INTERVAL
              ..intervals = ListBuilder<WorkIntervalDto>(<WorkIntervalDto>[
                WorkIntervalDto(
                  (i) => i
                    ..startTime = '10:00:00'
                    ..endTime = '11:30:00',
                ),
              ]),
          ).toBuilder()
          ..availableIntervals = ListBuilder<WorkIntervalDto>(<WorkIntervalDto>[
            WorkIntervalDto(
              (i) => i
                ..startTime = '10:00:00'
                ..endTime = '11:30:00',
            ),
          ]),
      );
      return Response<ApiResponseEffectiveDayResponse>(
        data: ApiResponseEffectiveDayResponse(
          (b) => b
            ..success = true
            ..data = day.toBuilder(),
        ),
        requestOptions: RequestOptions(path: addPath),
        statusCode: 200,
      );
    }

    DioException badRequest(Object? body) => DioException(
      requestOptions: RequestOptions(path: addPath),
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: RequestOptions(path: addPath),
        statusCode: 400,
        data: body,
      ),
    );

    test('INTERVAL sends only `intervals` and maps the merged day', () async {
      AddExtraHoursRequest? sent;
      when(
        () => extraApi.addExtraHours(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          addExtraHoursRequest: any(named: 'addExtraHoursRequest'),
        ),
      ).thenAnswer((Invocation i) async {
        sent = i.namedArguments[#addExtraHoursRequest] as AddExtraHoursRequest;
        return ok();
      });

      final EffectiveDay day = await repo.addExtraHours(
        DateTime(2026, 12, 5),
        explicitTimes: false,
        intervals: <WorkInterval>[
          WorkInterval(
            start: const TimeOfDay(hour: 10, minute: 0),
            end: const TimeOfDay(hour: 11, minute: 30),
          ),
        ],
      );

      final Object? json = standardSerializers.serializeWith(
        AddExtraHoursRequest.serializer,
        sent,
      );
      expect(json, isA<Map<String, Object?>>());
      final Map<String, Object?> map = json! as Map<String, Object?>;
      expect(map['mode'], 'INTERVAL');
      expect(map.containsKey('intervals'), isTrue);
      expect(map.containsKey('times'), isFalse);
      expect(day.extra, isNotNull);
      expect(
        day.intervals,
        isEmpty,
        reason: 'base `intervals` keep BASE meaning',
      );
      expect(day.mergedIntervals, hasLength(1));
      verify(
        () => extraApi.addExtraHours(
          masterId: _masterId,
          date: Date(2026, 12, 5),
          addExtraHoursRequest: any(named: 'addExtraHoursRequest'),
        ),
      ).called(1);
    });

    test('EXPLICIT_TIMES sends only `times`', () async {
      AddExtraHoursRequest? sent;
      when(
        () => extraApi.addExtraHours(
          masterId: any(named: 'masterId'),
          date: any(named: 'date'),
          addExtraHoursRequest: any(named: 'addExtraHoursRequest'),
        ),
      ).thenAnswer((Invocation i) async {
        sent = i.namedArguments[#addExtraHoursRequest] as AddExtraHoursRequest;
        return ok();
      });
      await repo.addExtraHours(
        DateTime(2026, 12, 5),
        explicitTimes: true,
        times: <TimeOfDay>[const TimeOfDay(hour: 10, minute: 0)],
      );
      final Map<String, Object?> map =
          standardSerializers.serializeWith(
                AddExtraHoursRequest.serializer,
                sent,
              )!
              as Map<String, Object?>;
      expect(map['mode'], 'EXPLICIT_TIMES');
      expect(map.containsKey('times'), isTrue);
      expect(map.containsKey('intervals'), isFalse);
    });

    test(
      '400 data.code EXTRA_MODE_MISMATCH is distinct from a code-less 400',
      () async {
        when(
          () => extraApi.addExtraHours(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            addExtraHoursRequest: any(named: 'addExtraHoursRequest'),
          ),
        ).thenThrow(
          badRequest(<String, Object?>{
            'success': false,
            'data': <String, Object?>{'code': 'EXTRA_MODE_MISMATCH'},
          }),
        );
        Object? mismatch;
        try {
          await repo.addExtraHours(DateTime(2026, 12, 5), explicitTimes: false);
        } on Object catch (e) {
          mismatch = e;
        }
        expect(mismatch, isA<ValidationFailure>());
        expect(isExtraModeMismatch(mismatch! as ValidationFailure), isTrue);

        when(
          () => extraApi.addExtraHours(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            addExtraHoursRequest: any(named: 'addExtraHoursRequest'),
          ),
        ).thenThrow(badRequest(<String, Object?>{'success': false}));
        Object? plain;
        try {
          await repo.addExtraHours(DateTime(2026, 12, 5), explicitTimes: false);
        } on Object catch (e) {
          plain = e;
        }
        expect(
          plain,
          isNot(
            isA<ValidationFailure>().having(
              (ValidationFailure f) => isExtraModeMismatch(f),
              'isExtraModeMismatch',
              isTrue,
            ),
          ),
        );
      },
    );

    test(
      '429 → ScheduleOverrideRateLimitedFailure (shared write bucket)',
      () async {
        when(
          () => extraApi.addExtraHours(
            masterId: any(named: 'masterId'),
            date: any(named: 'date'),
            addExtraHoursRequest: any(named: 'addExtraHoursRequest'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: RequestOptions(path: addPath),
            type: DioExceptionType.badResponse,
            response: Response<dynamic>(
              requestOptions: RequestOptions(path: addPath),
              statusCode: 429,
            ),
          ),
        );
        await expectLater(
          repo.addExtraHours(DateTime(2026, 12, 5), explicitTimes: false),
          throwsA(isA<ScheduleOverrideRateLimitedFailure>()),
        );
      },
    );

    test('empty masterId → UnauthorizedFailure, no call', () async {
      final HttpScheduleRepository unauth = HttpScheduleRepository(
        masterApi: _MockMasterControllerApi(),
        masterId: '',
        extraHoursApi: extraApi,
      );
      await expectLater(
        unauth.addExtraHours(DateTime(2026, 12, 5), explicitTimes: false),
        throwsA(isA<UnauthorizedFailure>()),
      );
      verifyZeroInteractions(extraApi);
    });
  });
}
