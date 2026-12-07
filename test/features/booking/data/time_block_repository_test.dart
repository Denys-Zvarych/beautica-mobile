// Phase 612 — HttpTimeBlockRepository over the GENERATED MasterCalendarNotesApi
// on a mocked Dio adapter, with the production ErrorMapperInterceptor: wire
// path / query / body, 200-201 / 204, 400 field errors, both 409 codes, 429.
import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/error_mapper_interceptor.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

const String _path = '/api/v1/masters/m1/time-blocks';
const String _id = '3f0c9a52-0000-4000-8000-000000000001';

Map<String, Object?> _block() => <String, Object?>{
  'id': _id,
  'startsAt': '2026-11-09T08:00:00Z',
  'endsAt': '2026-11-11T16:00:00Z',
  'description': 'Відпустка',
};

Map<String, Object?> _envelope(Object? data) => <String, Object?>{
  'success': true,
  'data': data,
};

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late HttpTimeBlockRepository repo;

  // future-date-ok: fixed wire instants, never compared to the real clock.
  final DateTime t1 = DateTime.utc(2026, 11, 9, 8);
  // future-date-ok: fixed wire instants, never compared to the real clock.
  final DateTime t2 = DateTime.utc(2026, 11, 11, 16);

  setUp(() {
    dio = Dio()..interceptors.add(ErrorMapperInterceptor());
    adapter = DioAdapter(dio: dio);
    repo = HttpTimeBlockRepository(
      MasterCalendarNotesApi(dio, standardSerializers),
    );
  });

  Future<void> createExpecting(Object matcher) => expectLater(
    repo.create(masterId: 'm1', startsAt: t1, endsAt: t2, description: 'x'),
    throwsA(matcher),
  );

  test('list: GET with from/to instants, parses the envelope', () async {
    adapter.onGet(
      _path,
      (s) => s.reply(200, _envelope(<Object?>[_block()])),
      queryParameters: <String, Object?>{
        'from': '2026-11-08T22:00:00.000Z',
        'to': '2026-11-15T22:00:00.000Z',
      },
    );
    final List<TimeBlock> out = await repo.list(
      masterId: 'm1',
      // future-date-ok: fixed wire instants, never compared to the real clock.
      from: DateTime.utc(2026, 11, 8, 22),
      // future-date-ok: fixed wire instants, never compared to the real clock.
      to: DateTime.utc(2026, 11, 15, 22),
    );
    expect(out.single.id, _id);
    expect(out.single.endsAt, t2);
    expect(out.single.description, 'Відпустка');
  });

  test('create: POST trimmed description + UTC instants, 201 parsed', () async {
    adapter.onPost(
      _path,
      (s) => s.reply(201, _envelope(_block())),
      data: <String, Object?>{
        'startsAt': '2026-11-09T08:00:00.000Z',
        'endsAt': '2026-11-11T16:00:00.000Z',
        'description': 'Відпустка',
      },
    );
    final TimeBlock b = await repo.create(
      masterId: 'm1',
      startsAt: t1,
      endsAt: t2,
      description: '  Відпустка ',
    );
    expect(b.id, _id);
  });

  test('update: PUT .../{id}', () async {
    adapter.onPut(
      '$_path/$_id',
      (s) => s.reply(200, _envelope(_block())),
      data: Matchers.any,
    );
    final TimeBlock b = await repo.update(
      masterId: 'm1',
      id: _id,
      startsAt: t1,
      endsAt: t2,
      description: 'Відпустка',
    );
    expect(b.id, _id);
  });

  test('delete: DELETE .../{id}, 204', () async {
    adapter.onDelete('$_path/$_id', (s) => s.reply(204, null));
    await repo.delete(masterId: 'm1', id: _id);
  });

  test('400 field errors -> ValidationFailure with the fields', () async {
    adapter.onPost(
      _path,
      (s) => s.reply(400, <String, Object?>{
        'success': false,
        'errors': <String, Object?>{'description': 'bad'},
      }),
      data: Matchers.any,
    );
    await createExpecting(
      isA<ValidationFailure>().having(
        (ValidationFailure f) => f.fieldErrors.keys,
        'fields',
        contains('description'),
      ),
    );
  });

  test(
    '409 TIME_BLOCK_BOOKING_CONFLICT -> conflicts from data.conflicts',
    () async {
      adapter.onPost(
        _path,
        (s) => s.reply(409, <String, Object?>{
          'success': false,
          'data': <String, Object?>{
            'code': 'TIME_BLOCK_BOOKING_CONFLICT',
            'conflicts': <Object?>[
              <String, Object?>{
                'bookingId': 'bk1',
                'startsAt': '2026-11-10T08:00:00Z',
                'endsAt': '2026-11-10T09:00:00Z',
                'serviceName': 'Манікюр',
                'clientDisplayName': 'Олена К.',
              },
            ],
          },
        }),
        data: Matchers.any,
      );
      await createExpecting(
        isA<TimeBlockConflictException>().having(
          (TimeBlockConflictException e) =>
              e.conflicts.single.clientDisplayName,
          'client',
          'Олена К.',
        ),
      );
    },
  );

  test(
    'a top-level `conflicts` (no data envelope) is NOT a conflict',
    () async {
      adapter.onPost(
        _path,
        (s) => s.reply(409, <String, Object?>{
          'code': 'TIME_BLOCK_BOOKING_CONFLICT',
          'conflicts': <Object?>[],
        }),
        data: Matchers.any,
      );
      await createExpecting(isA<ServerFailure>());
    },
  );

  test(
    '409 TIME_BLOCK_LIMIT_REACHED -> ServerFailure carrying the code',
    () async {
      adapter.onPost(
        _path,
        (s) => s.reply(409, <String, Object?>{
          'success': false,
          'data': <String, Object?>{'code': 'TIME_BLOCK_LIMIT_REACHED'},
        }),
        data: Matchers.any,
      );
      await createExpecting(
        isA<ServerFailure>().having(
          (ServerFailure f) => f.errorCode,
          'code',
          'TIME_BLOCK_LIMIT_REACHED',
        ),
      );
    },
  );

  test('429 -> ServerFailure(429)', () async {
    adapter.onPost(_path, (s) => s.reply(429, null), data: Matchers.any);
    await createExpecting(
      isA<ServerFailure>().having(
        (ServerFailure f) => f.statusCode,
        'status',
        429,
      ),
    );
  });

  test('an offline error maps to NetworkFailure', () async {
    adapter.onDelete(
      '$_path/$_id',
      (s) => s.throws(
        0,
        DioException(
          requestOptions: RequestOptions(path: '$_path/$_id'),
          type: DioExceptionType.connectionError,
        ),
      ),
    );
    await expectLater(
      repo.delete(masterId: 'm1', id: _id),
      throwsA(isA<NetworkFailure>()),
    );
  });

  test('an envelope without data is a ResponseUnusableFailure', () async {
    adapter.onPost(
      _path,
      (s) => s.reply(201, <String, Object?>{'success': true}),
      data: Matchers.any,
    );
    await createExpecting(isA<ResponseUnusableFailure>());
  });
}
