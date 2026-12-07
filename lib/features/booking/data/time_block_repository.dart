// Phase 612 — TimeBlockRepository: master calendar notes (backend phase 611).
//
// `GET/POST /api/v1/masters/{masterId}/time-blocks`,
// `PUT/DELETE /api/v1/masters/{masterId}/time-blocks/{id}`.
//
// Uses the generated [MasterCalendarNotesApi]. The 409 conflict body
// (`data.code` + `data.conflicts`) is not a modelled response, so it is read
// from the raw error body.
//
// Provider-free (tests construct [HttpTimeBlockRepository] over a generated
// api on a Dio with an `http_mock_adapter`); the Riverpod wiring is
// `time_block_providers.dart`.

import 'dart:developer';

import 'package:beautica_api/beautica_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:beautica_mobile/core/errors/failures.dart';

import '../domain/time_block.dart';

const String _tag = 'feature.booking.time_block_repository';

/// Backend `error.code` of the booking-conflict 409.
const String kTimeBlockConflictCode = 'TIME_BLOCK_BOOKING_CONFLICT';

/// Contract of the calendar-note read/write layer. Every method resolves or
/// throws a [Failure] — or, for a 409 conflict, a [TimeBlockConflictException].
abstract interface class TimeBlockRepository {
  /// Notes of [masterId] overlapping `[from, to)` (instants, window ≤ 93 days).
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  });

  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  });

  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  });

  Future<void> delete({required String masterId, required String id});
}

final class HttpTimeBlockRepository implements TimeBlockRepository {
  HttpTimeBlockRepository(this._api);

  final MasterCalendarNotesApi _api;

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) => _guard('list', () async {
    final res = await _api.listTimeBlocks(
      masterId: masterId,
      from: from.toUtc(),
      to: to.toUtc(),
      cancelToken: cancelToken,
    );
    final rows = res.data?.data;
    if (rows == null) throw const ResponseUnusableFailure();
    return <TimeBlock>[for (final TimeBlockResponse r in rows) _toDomain(r)];
  });

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) => _guard('create', () async {
    final res = await _api.createTimeBlock(
      masterId: masterId,
      timeBlockRequest: _request(startsAt, endsAt, description),
    );
    return _toDomain(res.data?.data);
  });

  @override
  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) => _guard('update', () async {
    final res = await _api.updateTimeBlock(
      masterId: masterId,
      id: id,
      timeBlockRequest: _request(startsAt, endsAt, description),
    );
    return _toDomain(res.data?.data);
  });

  @override
  Future<void> delete({required String masterId, required String id}) =>
      _guard('delete', () async {
        await _api.deleteTimeBlock(masterId: masterId, id: id);
      });

  static TimeBlockRequest _request(
    DateTime startsAt,
    DateTime endsAt,
    String description,
  ) => TimeBlockRequest(
    (b) => b
      ..startsAt = startsAt.toUtc()
      ..endsAt = endsAt.toUtc()
      ..description = description.trim(),
  );

  /// Generated DTO → domain. A row missing a field is unusable.
  static TimeBlock _toDomain(TimeBlockResponse? r) {
    final String? id = r?.id;
    final DateTime? s = r?.startsAt;
    final DateTime? e = r?.endsAt;
    final String? d = r?.description;
    if (id == null || s == null || e == null || d == null) {
      throw const ResponseUnusableFailure();
    }
    return TimeBlock(
      id: id,
      startsAt: s.toUtc(),
      endsAt: e.toUtc(),
      description: d,
    );
  }

  /// 409 body → conflicts, from `data.code` / `data.conflicts`; `null` when it
  /// is not the booking-conflict 409.
  static List<TimeBlockConflict>? _parseConflicts(Object? body) {
    if (body is! Map<String, Object?>) return null;
    final Object? data = body['data'];
    if (data is! Map<String, Object?> ||
        data['code'] != kTimeBlockConflictCode) {
      return null;
    }
    final Object? list = data['conflicts'];
    if (list is! List) return const <TimeBlockConflict>[];
    final List<TimeBlockConflict> out = <TimeBlockConflict>[];
    for (final Object? e in list) {
      if (e is! Map<String, Object?>) continue;
      final Object? id = e['bookingId'];
      final Object? s = e['startsAt'];
      final Object? en = e['endsAt'];
      final DateTime? sd = s is String ? DateTime.tryParse(s) : null;
      final DateTime? ed = en is String ? DateTime.tryParse(en) : null;
      if (id is! String || sd == null || ed == null) continue;
      final Object? service = e['serviceName'];
      final Object? client = e['clientDisplayName'];
      out.add(
        TimeBlockConflict(
          bookingId: id,
          startsAt: sd.toUtc(),
          endsAt: ed.toUtc(),
          serviceName: service is String ? service : null,
          clientDisplayName: client is String ? client : null,
        ),
      );
    }
    return out;
  }

  Future<T> _guard<T>(String op, Future<T> Function() body) async {
    try {
      return await body();
    } on Failure {
      rethrow;
    } on DioException catch (e, st) {
      final Object? err = e.error;
      if (e.response?.statusCode == 409) {
        final List<TimeBlockConflict>? conflicts = _parseConflicts(
          e.response?.data,
        );
        if (conflicts != null) throw TimeBlockConflictException(conflicts);
      }
      if (kDebugMode) {
        log(
          '$op failed: ${e.type} ${e.response?.statusCode}',
          name: _tag,
          level: 900,
          stackTrace: st,
        );
      }
      // 429 (the shared schedule-write bucket, SCH-D19): the error mapper leaves
      // it as an UnknownFailure on this path — surface it as a typed 429.
      if (e.response?.statusCode == 429) {
        throw ServerFailure(statusCode: 429, cause: e);
      }
      if (err is Failure) throw err;
      switch (e.type) {
        case DioExceptionType.connectionError:
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          throw NetworkFailure(cause: e);
        case DioExceptionType.badResponse:
        case DioExceptionType.cancel:
        case DioExceptionType.badCertificate:
        case DioExceptionType.unknown:
          throw ServerFailure(statusCode: e.response?.statusCode, cause: e);
      }
    }
  }
}
