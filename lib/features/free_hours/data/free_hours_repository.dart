// Phase 608 — «Вільні години» data over the master's OWN public booking link
// (generated `PublicBookingControllerApi`, no backend change).
//
// Why the public link and not the authed `/masters/{id}/slots`: the card must
// never show a time the link refuses. The public endpoints use the guest lead
// time (SCH-12: now + 15 min), the authed ones the self-service lead (SCH-13).
//
//   * shortest service = min `durationMinutes` among `GET /book/{slug}/info`
//     services, a tie going to the first in the list (A3);
//   * days = `GET /book/{slug}/bookable-days` (`working` iff the day has ≥ 1
//     free start);
//   * times = `GET /book/{slug}/availability`, `startsAt` rendered `HH:mm`
//     in Kyiv time.
//
// Methods throw a typed [Failure]; the public endpoints are per-IP limited to
// 60/min (availability + bookable-days share one bucket, `info` has its own),
// far above the ~12 calls one share needs.

import 'dart:developer';

import 'package:beautica_api/beautica_api.dart' as api;
import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/errors/failures.dart';
import '../../../core/network/api_client_provider.dart';
import '../../../shared/time/time_zones.dart';
import '../../booking_links/domain/booking_link_url.dart';
import '../domain/free_hours_source.dart';

part 'free_hours_repository.g.dart';

const String _logName = 'feature.free_hours.repository';

abstract interface class FreeHoursRepository {
  /// The id of the master's shortest active service on the link [slug]
  /// (`GET /book/{slug}/info`); throws when the link offers no service.
  Future<String> shortestServiceId(String slug);

  /// Date tokens in `[from, to]` the link marks `working`
  /// (`GET /book/{slug}/bookable-days`).
  Future<Set<DateTime>> bookableDays(
    String slug, {
    required DateTime from,
    required DateTime to,
    required String serviceId,
  });

  /// Start times `HH:mm` (Kyiv) of [day] the link offers
  /// (`GET /book/{slug}/availability`), in time order.
  Future<List<String>> times(
    String slug,
    DateTime day, {
    required String serviceId,
  });

  /// Phase 610 — the masters of the salon page [slug] that can be booked
  /// (`GET /book/s/{slug}/info`), keyed by master id: the name as the page
  /// shows it and the `masterServiceId` of the master's shortest service
  /// (`durationMinutes`, a tie going to the first in coverage order). A master
  /// without a service reference is left out.
  Future<Map<String, FreeHoursSalonMaster>> salonMasters(String slug);

  /// Date tokens in `[from, to]` the salon page marks `working` for
  /// [masterId] (`GET /book/s/{slug}/masters/{masterId}/bookable-days`).
  Future<Set<DateTime>> salonBookableDays(
    String slug,
    String masterId, {
    required DateTime from,
    required DateTime to,
    required String masterServiceId,
  });

  /// Start times `HH:mm` (Kyiv) of [day] the salon page offers for [masterId]
  /// (`GET /book/s/{slug}/masters/{masterId}/availability`), in time order.
  Future<List<String>> salonTimes(
    String slug,
    String masterId,
    DateTime day, {
    required String masterServiceId,
  });
}

final class HttpFreeHoursRepository implements FreeHoursRepository {
  HttpFreeHoursRepository(this._api, [this._salonApi]);

  final api.PublicBookingControllerApi _api;

  /// The salon page endpoints (phase 610); `null` only where a caller never
  /// reads a salon.
  final api.PublicSalonBookingControllerApi? _salonApi;

  api.PublicSalonBookingControllerApi get _salon =>
      _salonApi ?? (throw const UnknownFailure());

  static void _checkSlug(String slug) {
    if (!isValidBookingSlug(slug)) throw const UnknownFailure();
  }

  static api.Date _date(DateTime token) =>
      api.Date(token.year, token.month, token.day);

  @override
  Future<String> shortestServiceId(String slug) async {
    _checkSlug(slug);
    try {
      final res = await _api.info(slug: slug);
      final Iterable<api.ServiceSummaryDto> services =
          res.data?.services ?? const <api.ServiceSummaryDto>[];
      String? best;
      int bestMinutes = 0;
      for (final api.ServiceSummaryDto s in services) {
        final String? id = s.id;
        final int? minutes = s.durationMinutes;
        if (id == null || minutes == null || minutes <= 0) continue;
        // Strictly shorter wins, so a tie keeps the first in list order.
        if (best == null || minutes < bestMinutes) {
          best = id;
          bestMinutes = minutes;
        }
      }
      if (best == null) throw const UnknownFailure();
      return best;
    } on DioException catch (e, st) {
      throw _mapDioException(e, 'info', st);
    }
  }

  @override
  Future<Set<DateTime>> bookableDays(
    String slug, {
    required DateTime from,
    required DateTime to,
    required String serviceId,
  }) async {
    _checkSlug(slug);
    try {
      final res = await _api.bookableDays(
        slug: slug,
        from: _date(from),
        to: _date(to),
        serviceId: BuiltList<String>(<String>[serviceId]),
      );
      return _workingDays(res.data);
    } on DioException catch (e, st) {
      throw _mapDioException(e, 'bookableDays', st);
    }
  }

  @override
  Future<List<String>> times(
    String slug,
    DateTime day, {
    required String serviceId,
  }) async {
    _checkSlug(slug);
    try {
      final res = await _api.availability(
        slug: slug,
        date: _date(day),
        serviceId: BuiltList<String>(<String>[serviceId]),
      );
      return _sortedHhmm(res.data);
    } on DioException catch (e, st) {
      throw _mapDioException(e, 'availability', st);
    }
  }

  @override
  Future<Map<String, FreeHoursSalonMaster>> salonMasters(String slug) async {
    _checkSlug(slug);
    try {
      final res = await _api.salonInfo(slug: slug);
      final api.SalonBookingSlugInfoResponse? info = res.data;
      if (info == null) return const <String, FreeHoursSalonMaster>{};
      // master id -> (service id, minutes) of the shortest service so far.
      final Map<String, (String, int)> best = <String, (String, int)>{};
      for (final api.SalonServiceCoverage c in info.serviceCoverage) {
        for (final api.SalonServiceMasterRef ref in c.masters) {
          if (ref.durationMinutes <= 0) continue;
          final (String, int)? now = best[ref.masterId];
          // Strictly shorter wins, so a tie keeps the first in coverage order.
          if (now == null || ref.durationMinutes < now.$2) {
            best[ref.masterId] = (ref.masterServiceId, ref.durationMinutes);
          }
        }
      }
      final Map<String, FreeHoursSalonMaster> out =
          <String, FreeHoursSalonMaster>{};
      for (final api.SalonBookingSlugMasterItem m in info.masters) {
        final String id = m.masterId.toString();
        final (String, int)? shortest = best[id];
        if (shortest == null) continue;
        out[id] = FreeHoursSalonMaster(
          masterId: id,
          name: m.name,
          serviceId: shortest.$1,
        );
      }
      return Map<String, FreeHoursSalonMaster>.unmodifiable(out);
    } on DioException catch (e, st) {
      throw _mapDioException(e, 'salonInfo', st);
    }
  }

  @override
  Future<Set<DateTime>> salonBookableDays(
    String slug,
    String masterId, {
    required DateTime from,
    required DateTime to,
    required String masterServiceId,
  }) async {
    _checkSlug(slug);
    try {
      final res = await _salon.bookableDays1(
        slug: slug,
        masterId: masterId,
        from: _date(from),
        to: _date(to),
        serviceId: BuiltList<String>(<String>[masterServiceId]),
      );
      return _workingDays(res.data);
    } on DioException catch (e, st) {
      throw _mapDioException(e, 'salonBookableDays', st);
    }
  }

  @override
  Future<List<String>> salonTimes(
    String slug,
    String masterId,
    DateTime day, {
    required String masterServiceId,
  }) async {
    _checkSlug(slug);
    try {
      final res = await _salon.availability1(
        slug: slug,
        masterId: masterId,
        date: _date(day),
        serviceId: BuiltList<String>(<String>[masterServiceId]),
      );
      return _sortedHhmm(res.data);
    } on DioException catch (e, st) {
      throw _mapDioException(e, 'salonAvailability', st);
    }
  }

  static Set<DateTime> _workingDays(
    Iterable<api.MasterWorkingDayResponse>? rows,
  ) {
    final Set<DateTime> days = <DateTime>{};
    for (final api.MasterWorkingDayResponse d
        in rows ?? const <api.MasterWorkingDayResponse>[]) {
      final api.Date? date = d.date;
      if (date != null && d.working == true) {
        days.add(DateTime(date.year, date.month, date.day));
      }
    }
    return days;
  }

  static List<String> _sortedHhmm(Iterable<api.AvailableSlotResponse>? rows) {
    final List<DateTime> starts = <DateTime>[
      for (final api.AvailableSlotResponse s
          in rows ?? const <api.AvailableSlotResponse>[])
        ?s.startsAt,
    ]..sort();
    return <String>[for (final DateTime t in starts) _hhmm(t)];
  }

  static String _hhmm(DateTime instant) {
    final DateTime k = toBeauticaTime(instant);
    return '${k.hour.toString().padLeft(2, '0')}:'
        '${k.minute.toString().padLeft(2, '0')}';
  }

  Failure _mapDioException(DioException e, String op, StackTrace st) {
    // The slug is never logged — it identifies the master's public page.
    log(
      '$op failed: ${e.type} ${e.response?.statusCode}',
      name: _logName,
      level: 900,
      stackTrace: st,
    );
    if (e.error is Failure) return e.error as Failure;
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return NetworkFailure(cause: e);
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
      case DioExceptionType.unknown:
        return ServerFailure(statusCode: e.response?.statusCode, cause: e);
    }
  }
}

@Riverpod(keepAlive: true)
FreeHoursRepository freeHoursRepository(Ref ref) => HttpFreeHoursRepository(
  ref.watch(publicBookingApiProvider),
  ref.watch(publicSalonBookingApiProvider),
);
