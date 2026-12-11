// M623 — ClientNoteRepository: the one seam for backend B622 (client notes).
//
// Reads and the JSON writes go through the GENERATED `ClientNotesApi`; the
// photo `POST` is multipart on the shared authenticated Dio (same precedent as
// `HttpMediaUploadRepository`: the generated multipart call cannot set the
// 60 s upload send timeout or retry a 401 with a fresh body), deserialised
// with the SAME `standardSerializers` into the generated response — never a
// hand-written DTO.
//
// SEC: rows carry client-note TEXT and signed photo URLs. Nothing here ever
// logs a body, a path id or `$e`; the failure RUNTIME TYPE is logged in debug
// builds only. `/api/v1/bookings/` and `/api/v1/masters/me/clients` are
// redacted prefixes in `LoggingInterceptor`.

import 'dart:developer';
import 'dart:io';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart'
    show kUploadPartName, kUploadSendTimeout, uploadRetryAfterSeconds;
import 'package:beautica_mobile/core/network/path_segment.dart';
import 'package:beautica_mobile/core/network/dio_provider.dart';
import 'package:beautica_mobile/core/network/retry_on_unauthorized.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note_failure.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/shared/validators/uuid_validator.dart';
import 'package:built_value/serializer.dart' show FullType;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http_parser/http_parser.dart' show MediaType;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'client_note_repository.g.dart';

const String _tag = 'feature.client_notes';

/// Resolves or throws a [ClientNoteFailure]; raw Dio types never cross this
/// boundary. Every write returns the WHOLE note (its `version` is what the
/// next call sends).
abstract interface class ClientNoteRepository {
  /// The block on «Деталі запису» for [bookingId].
  Future<ClientNoteBlock> getBlock(
    String bookingId, {
    CancelToken? cancelToken,
  });

  /// Every note the viewer may read about [client], newest first, with the
  /// authors and the page role. [salonId] non-null = the salon-wide page of an
  /// owner / admin (M625 D1); null = the viewer's own notes (`/masters/me`).
  Future<ClientNotesList> listForClient(
    ClientRef client, {
    String? salonId,
    CancelToken? cancelToken,
  });

  /// Sets the text only. [version] `null` = "I expect no note yet".
  Future<ClientNote> saveText(
    String bookingId,
    String? text,
    int? version, {
    CancelToken? cancelToken,
  });

  /// Adds ONE photo. [version] `null` creates a photo-only note.
  Future<ClientNote> addPhoto(
    String bookingId,
    File file,
    int? version, {
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  });

  /// Removes one photo; [version] is required.
  Future<ClientNote> deletePhoto(
    String bookingId,
    String photoId,
    int version, {
    CancelToken? cancelToken,
  });

  /// Removes the whole note.
  Future<void> delete(String bookingId);
}

final class HttpClientNoteRepository implements ClientNoteRepository {
  HttpClientNoteRepository({
    required Dio dio,
    bool Function()? isSessionLive,
    String? Function()? currentUserId,
  }) : _dio = dio,
       _api = ClientNotesApi(dio, standardSerializers),
       _isSessionLive = isSessionLive ?? _alwaysLive,
       _currentUserId = currentUserId;

  final Dio _dio;
  final ClientNotesApi _api;
  final bool Function() _isSessionLive;
  final String? Function()? _currentUserId;

  static bool _alwaysLive() => true;

  @override
  Future<ClientNoteBlock> getBlock(
    String bookingId, {
    CancelToken? cancelToken,
  }) => _guard('getBlock', () async {
    final Response<ApiResponseClientNoteBlockResponse> r = await _api
        .getClientNoteBlock(
          bookingId: _id(bookingId, 'bookingId'),
          cancelToken: cancelToken,
        );
    final ClientNoteBlockResponse? b = r.data?.data;
    if (b == null) throw const ClientNoteUnknownFailure();
    return ClientNoteBlock(
      note: _noteOrNull(b.note),
      latestNote: _noteOrNull(b.latestNote),
      notesCount: b.notesCount ?? 0,
      writable: b.writable ?? false,
    );
  });

  @override
  Future<ClientNotesList> listForClient(
    ClientRef client, {
    String? salonId,
    CancelToken? cancelToken,
  }) => _guard('listForClient', () async {
    final String? salon = salonId == null ? null : _id(salonId, 'salonId');
    final Response<ApiResponseClientNotesListResponse> r = switch ((
      client,
      salon,
    )) {
      (RegisteredClientRef(:final String userId), null) =>
        await _api.listClientNotesOfUser(
          userId: _id(userId, 'userId'),
          cancelToken: cancelToken,
        ),
      (GuestClientRef(:final String bookingId), null) =>
        await _api.listClientNotesOfGuest(
          bookingId: _id(bookingId, 'bookingId'),
          cancelToken: cancelToken,
        ),
      (RegisteredClientRef(:final String userId), final String s) =>
        await _api.listSalonClientNotesOfUser(
          salonId: s,
          userId: _id(userId, 'userId'),
          cancelToken: cancelToken,
        ),
      (GuestClientRef(:final String bookingId), final String s) =>
        await _api.listSalonClientNotesOfGuest(
          salonId: s,
          bookingId: _id(bookingId, 'bookingId'),
          cancelToken: cancelToken,
        ),
    };
    final ClientNotesListResponse? d = r.data?.data;
    return ClientNotesList(
      items: <ClientNote>[
        for (final ClientNoteResponse i
            in d?.items ?? const <ClientNoteResponse>[])
          ?_noteOrNull(i),
      ],
      authors: <ClientNoteAuthor>[
        for (final ClientNoteAuthorResponse a
            in d?.authors ?? const <ClientNoteAuthorResponse>[])
          _authorOf(a),
      ],
      viewerRole: switch (d?.viewerRole) {
        ClientNotesListResponseViewerRoleEnum.OWNER =>
          ClientNotesViewerRole.owner,
        ClientNotesListResponseViewerRoleEnum.ADMIN =>
          ClientNotesViewerRole.admin,
        _ => ClientNotesViewerRole.master,
      },
    );
  });

  @override
  Future<ClientNote> saveText(
    String bookingId,
    String? text,
    int? version, {
    CancelToken? cancelToken,
  }) => _guard('saveText', () async {
    final Response<ApiResponseClientNoteResponse> r = await _api.putClientNote(
      bookingId: _id(bookingId, 'bookingId'),
      cancelToken: cancelToken,
      clientNoteTextRequest: ClientNoteTextRequest(
        (ClientNoteTextRequestBuilder b) => b
          ..text = text
          ..version = version,
      ),
    );
    return _requireNote(r.data?.data);
  });

  @override
  Future<ClientNote> addPhoto(
    String bookingId,
    File file,
    int? version, {
    ProgressCallback? onSendProgress,
    CancelToken? cancelToken,
  }) => _guard('addPhoto', () async {
    final String path =
        '/api/v1/bookings/${encodePathSegment(_id(bookingId, 'bookingId'), 'bookingId', logTag: 'client_notes')}/client-note/photos';
    final String? Function()? currentUserId = _currentUserId;
    final String? startedBy = currentUserId?.call();
    bool sameUser() =>
        currentUserId == null ||
        (startedBy != null && currentUserId() == startedBy);
    // FormData is single-use: a 401 gets ONE re-attempt with a fresh body.
    final Response<Object?>
    response = await retryOnceOnUnauthorized<Response<Object?>>(
      () async => _dio.post<Object?>(
        path,
        queryParameters: <String, Object>{'version': ?version},
        data: FormData.fromMap(<String, Object>{
          kUploadPartName: await MultipartFile.fromFile(
            file.path,
            // The pick pipeline re-encodes every photo to JPEG (MED-33..35);
            // the backend re-validates by magic bytes regardless.
            filename: 'note.jpg',
            contentType: MediaType('image', 'jpeg'),
          ),
        }),
        options: Options(
          contentType: 'multipart/form-data',
          sendTimeout: kUploadSendTimeout,
          followRedirects: false,
        ),
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
      ),
      isSessionLive: () => _isSessionLive() && sameUser(),
    );
    final Object? body = response.data;
    if (body == null) throw const ClientNoteUnknownFailure();
    final ApiResponseClientNoteResponse parsed =
        standardSerializers.deserialize(
              body,
              specifiedType: const FullType(ApiResponseClientNoteResponse),
            )!
            as ApiResponseClientNoteResponse;
    return _requireNote(parsed.data);
  });

  @override
  Future<ClientNote> deletePhoto(
    String bookingId,
    String photoId,
    int version, {
    CancelToken? cancelToken,
  }) => _guard('deletePhoto', () async {
    final Response<ApiResponseClientNoteResponse> r = await _api
        .deleteClientNotePhoto(
          bookingId: _id(bookingId, 'bookingId'),
          photoId: _id(photoId, 'photoId'),
          version: version,
          cancelToken: cancelToken,
        );
    return _requireNote(r.data?.data);
  });

  @override
  Future<void> delete(String bookingId) => _guard('delete', () async {
    await _api.deleteClientNote(bookingId: _id(bookingId, 'bookingId'));
  });

  // ── helpers ───────────────────────────────────────────────────────────

  /// Every id on these routes is a server-issued UUID: anything else never
  /// opens a request (and is never logged).
  String _id(String raw, String name) {
    if (!isUuid(raw)) throw const ClientNoteUnknownFailure();
    return raw;
  }

  Future<T> _guard<T>(String op, Future<T> Function() body) async {
    try {
      return await body();
    } on ClientNoteFailure {
      rethrow;
    } on DioException catch (e) {
      final ClientNoteFailure f = mapClientNoteFailure(e);
      if (kDebugMode) {
        log('$op failed: ${f.runtimeType}', name: _tag, level: 900);
      }
      throw f;
    }
  }

  static ClientNote _requireNote(ClientNoteResponse? r) {
    final ClientNote? n = _noteOrNull(r);
    if (n == null) throw const ClientNoteUnknownFailure();
    return n;
  }

  static ClientNoteAuthor _authorOf(ClientNoteAuthorResponse a) =>
      ClientNoteAuthor(
        userId: a.userId,
        fullName: a.fullName,
        left: a.left ?? false,
        isOwner: a.isOwner ?? false,
      );

  /// A row the app cannot read (no id / booking / start) is dropped.
  static ClientNote? _noteOrNull(ClientNoteResponse? r) {
    if (r == null) return null;
    final String? id = r.id;
    final String? bookingId = r.bookingId;
    final DateTime? startsAt = r.bookingStartsAt;
    if (id == null || bookingId == null || startsAt == null) return null;
    final ClientNoteAuthorResponse? a = r.author;
    return ClientNote(
      id: id,
      bookingId: bookingId,
      startsAt: startsAt,
      serviceName: r.serviceName ?? '',
      categoryKey: r.categoryKey,
      text: (r.text == null || r.text!.trim().isEmpty) ? null : r.text,
      photos: <ClientNotePhoto>[
        for (final ClientNotePhotoResponse p
            in r.photos ?? const <ClientNotePhotoResponse>[])
          if (p.id != null && p.url != null)
            ClientNotePhoto(id: p.id!, url: p.url!),
      ],
      photoUrlsExpireAt: r.photoUrlsExpireAt,
      author: a == null ? null : _authorOf(a),
      editable: r.editable ?? false,
      version: r.version ?? 0,
    );
  }
}

/// Maps a [DioException] to a [ClientNoteFailure]. Exposed for tests.
@visibleForTesting
ClientNoteFailure mapClientNoteFailure(DioException e) {
  if (e.type == DioExceptionType.cancel) return const ClientNoteCancelled();
  final int? status = e.response?.statusCode;
  final String? code = _errorCode(e);
  switch (status) {
    case 429:
      return ClientNoteRateLimited(
        retryAfterSeconds: uploadRetryAfterSeconds(e),
      );
    case 401:
    case 403:
    case 404:
      return ClientNoteAccessDenied(status: status!);
    case 409:
      return switch (code) {
        'CLIENT_NOTE_NOT_WRITABLE' => const ClientNoteNotWritable(),
        _ => const ClientNoteConflict(),
      };
    case 400:
      return code == 'CLIENT_NOTE_EMPTY'
          ? const ClientNoteEmpty()
          : const ClientNoteFileRejected();
    case 413:
      return const ClientNoteFileRejected();
  }
  switch (e.type) {
    case DioExceptionType.connectionTimeout:
    case DioExceptionType.sendTimeout:
    case DioExceptionType.receiveTimeout:
    case DioExceptionType.connectionError:
      return const ClientNoteNetworkFailure();
    case DioExceptionType.cancel:
    case DioExceptionType.badCertificate:
    case DioExceptionType.badResponse:
    case DioExceptionType.unknown:
      return ClientNoteUnknownFailure(status);
  }
}

/// `data.code` of an error envelope, or `null`.
String? _errorCode(DioException e) {
  final Object? body = e.response?.data;
  if (body is! Map) return null;
  final Object? data = body['data'];
  if (data is! Map) return null;
  final Object? code = data['code'];
  return code is String ? code : null;
}

/// App-wide [ClientNoteRepository] over the authenticated Dio.
@Riverpod(keepAlive: true)
ClientNoteRepository clientNoteRepository(Ref ref) => HttpClientNoteRepository(
  dio: ref.watch(dioProvider),
  isSessionLive: () => isAuthSessionLive(ref),
  currentUserId: () => authUserIdOrNull(ref.read(authProvider)),
);
