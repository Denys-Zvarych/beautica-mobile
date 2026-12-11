// M623 — HttpClientNoteRepository over the GENERATED ClientNotesApi on a mocked
// Dio adapter with the production ErrorMapperInterceptor: wire path / query /
// body for every call, the multipart photo POST, and the failure mapping the
// editor's save queue (D7) branches on.
import 'dart:convert';
import 'dart:io';

import 'package:beautica_mobile/core/network/error_mapper_interceptor.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart' hide Matcher;

const String _booking = '3f0c9a52-0000-4000-8000-000000000001';
const String _user = '3f0c9a52-0000-4000-8000-000000000002';
const String _photo = '3f0c9a52-0000-4000-8000-000000000003';
const String _base = '/api/v1/bookings/$_booking/client-note';

Map<String, Object?> _note({
  String text = 'Алергія',
  int version = 4,
  List<Map<String, Object?>>? photos,
}) => <String, Object?>{
  'id': 'n1',
  'bookingId': _booking,
  'bookingStartsAt': '2026-12-07T12:00:00Z',
  'serviceName': 'Манікюр',
  'categoryKey': 'nails',
  'text': text,
  'photos':
      photos ??
      <Map<String, Object?>>[
        <String, Object?>{'id': _photo, 'url': 'https://m.test/p.jpg'},
      ],
  'photoUrlsExpireAt': '2026-12-07T12:15:00Z',
  'editable': true,
  'version': version,
};

Map<String, Object?> _ok(Object? data) => <String, Object?>{
  'success': true,
  'data': data,
};

Map<String, Object?> _err(String code) => <String, Object?>{
  'success': false,
  'data': <String, Object?>{'code': code},
};

/// Answers every request with [status], [body] and a `Retry-After` header
/// (`DioAdapter.reply` cannot carry a header next to a JSON map body).
final class _FixedReply implements HttpClientAdapter {
  _FixedReply(this.status, this.body, this.retryAfter);

  final int status;
  final Object? body;
  final String retryAfter;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      'retry-after': <String>[retryAfter],
    },
  );

  @override
  void close({bool force = false}) {}
}

HttpClientNoteRepository _repoReplying(
  int status,
  Object? body,
  String retryAfter,
) {
  final Dio d = Dio()
    ..httpClientAdapter = _FixedReply(status, body, retryAfter)
    ..interceptors.add(ErrorMapperInterceptor());
  return HttpClientNoteRepository(dio: d);
}

void main() {
  late Dio dio;
  late DioAdapter adapter;
  late HttpClientNoteRepository repo;
  late List<RequestOptions> sent;
  late File jpeg;

  setUp(() {
    dio = Dio()..interceptors.add(ErrorMapperInterceptor());
    sent = <RequestOptions>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (RequestOptions o, RequestInterceptorHandler h) {
          sent.add(o);
          h.next(o);
        },
      ),
    );
    adapter = DioAdapter(dio: dio);
    repo = HttpClientNoteRepository(dio: dio);
    final Directory tmp = Directory.systemTemp.createTempSync('cn_repo');
    addTearDown(() => tmp.deleteSync(recursive: true));
    jpeg = File('${tmp.path}/a.jpg')..writeAsBytesSync(<int>[0xFF, 0xD8, 0xFF]);
  });

  group('reads', () {
    test('getBlock maps note, latestNote, count and writable', () async {
      adapter.onGet(
        _base,
        (s) => s.reply(
          200,
          _ok(<String, Object?>{
            'note': _note(),
            'latestNote': null,
            'notesCount': 3,
            'writable': true,
          }),
        ),
      );
      final ClientNoteBlock b = await repo.getBlock(_booking);
      expect(b.notesCount, 3);
      expect(b.writable, isTrue);
      expect(b.latestNote, isNull);
      expect(b.note?.version, 4);
      expect(b.note?.text, 'Алергія');
      expect(b.note?.photos.single.id, _photo);
      expect(b.note?.startsAt, DateTime.utc(2026, 12, 7, 12));
      expect(b.note?.photoUrlsExpireAt, DateTime.utc(2026, 12, 7, 12, 15));
    });

    test('getBlock: a missing `editable` fails closed (false)', () async {
      adapter.onGet(
        _base,
        (s) => s.reply(
          200,
          _ok(<String, Object?>{
            'note': (_note()..remove('editable')),
            'notesCount': 1,
            'writable': true,
          }),
        ),
      );
      final ClientNoteBlock b = await repo.getBlock(_booking);
      expect(b.note?.editable, isFalse);
    });

    test('getBlock: an absent envelope body is an unknown failure', () async {
      adapter.onGet(_base, (s) => s.reply(200, _ok(null)));
      await expectLater(
        repo.getBlock(_booking),
        throwsA(isA<ClientNoteUnknownFailure>()),
      );
    });

    test('getBlock: a non-UUID id never opens a request', () async {
      await expectLater(
        repo.getBlock('../x'),
        throwsA(isA<ClientNoteUnknownFailure>()),
      );
      expect(sent, isEmpty);
    });

    test('listForClient (registered): GET users/{id}/notes', () async {
      adapter.onGet(
        '/api/v1/masters/me/clients/users/$_user/notes',
        (s) => s.reply(
          200,
          _ok(<String, Object?>{
            'items': <Object?>[
              _note(),
              <String, Object?>{'id': 'broken'},
            ],
          }),
        ),
      );
      final ClientNotesList out = await repo.listForClient(
        const ClientRef.registered(_user),
      );
      expect(
        out.items.single.bookingId,
        _booking,
        reason: 'unreadable row dropped',
      );
      expect(out.viewerRole, ClientNotesViewerRole.master);
    });

    test('listForClient (guest): GET guests/{bookingId}/notes', () async {
      adapter.onGet(
        '/api/v1/masters/me/clients/guests/$_booking/notes',
        (s) => s.reply(200, _ok(<String, Object?>{'items': <Object?>[]})),
      );
      expect(
        (await repo.listForClient(const ClientRef.guest(_booking))).items,
        isEmpty,
      );
    });
  });

  group('salon-wide list (M625 D1)', () {
    const String salon = '3f0c9a52-0000-4000-8000-000000000009';

    Map<String, Object?> page(String role) => <String, Object?>{
      'items': <Object?>[_note()],
      'authors': <Object?>[
        <String, Object?>{
          'userId': _user,
          'fullName': 'Анна Литвин',
          'left': false,
          'isOwner': false,
        },
        <String, Object?>{
          'userId': null,
          'fullName': 'Марта Гнатюк',
          'left': true,
          'isOwner': true,
        },
      ],
      'viewerRole': role,
    };

    test('registered: GET salons/{salonId}/clients/users/{id}/notes → '
        'authors + viewerRole', () async {
      adapter.onGet(
        '/api/v1/salons/$salon/clients/users/$_user/notes',
        (s) => s.reply(200, _ok(page('OWNER'))),
      );
      final ClientNotesList out = await repo.listForClient(
        const ClientRef.registered(_user),
        salonId: salon,
      );
      expect(out.viewerRole, ClientNotesViewerRole.owner);
      expect(out.showsAuthors, isTrue);
      expect(out.authors.map((ClientNoteAuthor a) => a.fullName), <String?>[
        'Анна Литвин',
        'Марта Гнатюк',
      ]);
      expect(out.authors.last.left, isTrue);
      expect(out.authors.last.isOwner, isTrue);
      expect(out.authors.last.userId, isNull);
    });

    test(
      'guest: GET salons/{salonId}/clients/guests/{bookingId}/notes',
      () async {
        adapter.onGet(
          '/api/v1/salons/$salon/clients/guests/$_booking/notes',
          (s) => s.reply(200, _ok(page('ADMIN'))),
        );
        final ClientNotesList out = await repo.listForClient(
          const ClientRef.guest(_booking),
          salonId: salon,
        );
        expect(out.viewerRole, ClientNotesViewerRole.admin);
      },
    );

    test('a non-UUID salonId never opens a request', () async {
      await expectLater(
        repo.listForClient(const ClientRef.guest(_booking), salonId: '../x'),
        throwsA(isA<ClientNoteUnknownFailure>()),
      );
    });

    test('no salonId + no viewerRole: MASTER, no author rows', () async {
      adapter.onGet(
        '/api/v1/masters/me/clients/guests/$_booking/notes',
        (s) => s.reply(200, _ok(<String, Object?>{'items': <Object?>[]})),
      );
      final ClientNotesList out = await repo.listForClient(
        const ClientRef.guest(_booking),
      );
      expect(out.viewerRole, ClientNotesViewerRole.master);
      expect(out.showsAuthors, isFalse);
    });
  });

  group('writes', () {
    test('saveText: PUT body carries text and version', () async {
      adapter.onPut(
        _base,
        (s) => s.reply(200, _ok(_note(text: 'Нове', version: 5))),
        data: <String, Object?>{'text': 'Нове', 'version': 4},
      );
      final ClientNote n = await repo.saveText(_booking, 'Нове', 4);
      expect(n.text, 'Нове');
      expect(n.version, 5);
    });

    test(
      'addPhoto: multipart with ONE `file` part, version in the query',
      () async {
        adapter.onPost(
          '$_base/photos',
          (s) => s.reply(201, _ok(_note(version: 6))),
          data: Matchers.any,
          queryParameters: <String, Object?>{'version': 5},
        );
        final ClientNote n = await repo.addPhoto(_booking, jpeg, 5);
        expect(n.version, 6);
        final RequestOptions o = sent.single;
        expect(o.method, 'POST');
        expect(o.queryParameters, <String, Object?>{'version': 5});
        final FormData form = o.data as FormData;
        expect(form.files, hasLength(1));
        expect(form.files.single.key, 'file');
        expect(form.files.single.value.filename, 'note.jpg');
        expect(form.files.single.value.contentType?.mimeType, 'image/jpeg');
        expect(form.fields, isEmpty);
      },
    );

    test(
      'addPhoto with no version (photo-only note) sends no version query',
      () async {
        adapter.onPost(
          '$_base/photos',
          (s) => s.reply(201, _ok(_note())),
          data: Matchers.any,
        );
        await repo.addPhoto(_booking, jpeg, null);
        expect(sent.single.queryParameters, isEmpty);
      },
    );

    test('deletePhoto: DELETE photos/{id}?version=', () async {
      adapter.onDelete(
        '$_base/photos/$_photo',
        (s) => s.reply(200, _ok(_note(photos: <Map<String, Object?>>[]))),
        queryParameters: <String, Object?>{'version': 6},
      );
      final ClientNote n = await repo.deletePhoto(_booking, _photo, 6);
      expect(n.photos, isEmpty);
    });

    test('delete: DELETE the note, 204', () async {
      adapter.onDelete(_base, (s) => s.reply(204, null));
      await repo.delete(_booking);
      expect(sent.single.method, 'DELETE');
      expect(sent.single.path, _base);
    });
  });

  group('failure mapping', () {
    Future<void> failsWith(int status, Object? body, Matcher matcher) async {
      adapter.onPut(_base, (s) => s.reply(status, body), data: Matchers.any);
      await expectLater(repo.saveText(_booking, 'x', 1), throwsA(matcher));
    }

    test(
      '409 CLIENT_NOTE_CONFLICT → ClientNoteConflict (stops the queue)',
      () async {
        await failsWith(
          409,
          _err('CLIENT_NOTE_CONFLICT'),
          isA<ClientNoteConflict>().having((f) => f.stopsQueue, 'stops', true),
        );
      },
    );

    test('409 CLIENT_NOTE_PHOTO_LIMIT_REACHED → ClientNoteConflict', () async {
      await failsWith(
        409,
        _err('CLIENT_NOTE_PHOTO_LIMIT_REACHED'),
        isA<ClientNoteConflict>(),
      );
    });

    test('409 CLIENT_NOTE_NOT_WRITABLE → ClientNoteNotWritable', () async {
      await failsWith(
        409,
        _err('CLIENT_NOTE_NOT_WRITABLE'),
        isA<ClientNoteNotWritable>(),
      );
    });

    test(
      '400 CLIENT_NOTE_EMPTY → ClientNoteEmpty (does not stop the queue)',
      () async {
        await failsWith(
          400,
          _err('CLIENT_NOTE_EMPTY'),
          isA<ClientNoteEmpty>().having((f) => f.stopsQueue, 'stops', false),
        );
      },
    );

    test('400 with any other code → ClientNoteFileRejected', () async {
      await failsWith(400, _err('VALIDATION'), isA<ClientNoteFileRejected>());
    });

    for (final int status in <int>[401, 403, 404]) {
      test(
        '$status → ClientNoteAccessDenied($status), stops the queue',
        () async {
          await failsWith(
            status,
            _err('X'),
            isA<ClientNoteAccessDenied>()
                .having((f) => f.status, 'status', status)
                .having((f) => f.stopsQueue, 'stops', true),
          );
        },
      );
    }

    test(
      '429 with Retry-After: 7 surfaces the seconds to the caller',
      () async {
        final HttpClientNoteRepository r = _repoReplying(429, _err('R'), '7');
        await expectLater(
          r.saveText(_booking, 'x', 1),
          throwsA(
            isA<ClientNoteRateLimited>().having(
              (f) => f.retryAfterSeconds,
              'retryAfterSeconds',
              7,
            ),
          ),
        );
      },
    );

    test('429 without Retry-After → retryAfterSeconds null', () async {
      await failsWith(
        429,
        _err('RATE_LIMITED'),
        isA<ClientNoteRateLimited>().having(
          (f) => f.retryAfterSeconds,
          'retryAfterSeconds',
          isNull,
        ),
      );
    });

    test('addPhoto 429 reaches the caller with its Retry-After', () async {
      final HttpClientNoteRepository r = _repoReplying(429, _err('R'), '12');
      await expectLater(
        r.addPhoto(_booking, jpeg, 1),
        throwsA(
          isA<ClientNoteRateLimited>().having(
            (f) => f.retryAfterSeconds,
            'retryAfterSeconds',
            12,
          ),
        ),
      );
    });

    test('413 → ClientNoteFileRejected', () async {
      await failsWith(413, null, isA<ClientNoteFileRejected>());
    });
  });
}
