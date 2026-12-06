// Phase 608 — shared fakes for the «Вільні години» tests.

import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_source.dart';

const FreeHoursSource kFreeHoursTestSource = FreeHoursSource(
  slug: 'olena-koval-x7k2',
  url: 'https://beautica.app/book/olena-koval-x7k2',
  serviceId: 'svc-short',
);

/// In-memory [FreeHoursRepository]: [bookable] days and [times] per day are
/// mutable so a test can change what the "public link" offers between calls.
class FakeFreeHoursRepository implements FreeHoursRepository {
  FakeFreeHoursRepository({
    Set<DateTime>? bookable,
    Map<DateTime, List<String>>? dayTimes,
  }) : bookable = bookable ?? <DateTime>{},
       dayTimes = dayTimes ?? <DateTime, List<String>>{};

  Set<DateTime> bookable;
  Map<DateTime, List<String>> dayTimes;

  final List<({DateTime from, DateTime to})> bookableCalls =
      <({DateTime from, DateTime to})>[];
  int shortestCalls = 0;
  final List<DateTime> timesCalls = <DateTime>[];

  /// When set, `times` waits for it (a day's times "still loading").
  Future<void>? timesGate;

  /// When set, every call throws it.
  Object? failWith;

  @override
  Future<String> shortestServiceId(String slug) async {
    shortestCalls++;
    return kFreeHoursTestSource.serviceId;
  }

  @override
  Future<Set<DateTime>> bookableDays(
    String slug, {
    required DateTime from,
    required DateTime to,
    required String serviceId,
  }) async {
    final Object? e = failWith;
    if (e != null) throw e;
    bookableCalls.add((from: from, to: to));
    return <DateTime>{
      for (final DateTime d in bookable)
        if (!d.isBefore(from) && !d.isAfter(to)) d,
    };
  }

  @override
  Future<List<String>> times(
    String slug,
    DateTime day, {
    required String serviceId,
  }) async {
    final Object? e = failWith;
    if (e != null) throw e;
    timesCalls.add(day);
    final Future<void>? gate = timesGate;
    if (gate != null) await gate;
    return List<String>.of(dayTimes[day] ?? const <String>[]);
  }

  // ── phase 610 — salon page ──────────────────────────────────────────────

  /// What `salonMasters` answers; empty by default.
  Map<String, FreeHoursSalonMaster> salonMastersAnswer =
      <String, FreeHoursSalonMaster>{};
  int salonMastersCalls = 0;

  /// Days the salon page marks working / times per day (per test).
  Set<DateTime> salonBookable = <DateTime>{};
  Map<DateTime, List<String>> salonDayTimes = <DateTime, List<String>>{};
  final List<({String masterId, String serviceId, DateTime day})>
  salonTimesCalls = <({String masterId, String serviceId, DateTime day})>[];
  final List<({String masterId, String serviceId})> salonBookableCalls =
      <({String masterId, String serviceId})>[];

  @override
  Future<Map<String, FreeHoursSalonMaster>> salonMasters(String slug) async {
    salonMastersCalls++;
    final Object? e = failWith;
    if (e != null) throw e;
    return salonMastersAnswer;
  }

  @override
  Future<Set<DateTime>> salonBookableDays(
    String slug,
    String masterId, {
    required DateTime from,
    required DateTime to,
    required String masterServiceId,
  }) async {
    final Object? e = failWith;
    if (e != null) throw e;
    salonBookableCalls.add((masterId: masterId, serviceId: masterServiceId));
    return <DateTime>{
      for (final DateTime d in salonBookable)
        if (!d.isBefore(from) && !d.isAfter(to)) d,
    };
  }

  @override
  Future<List<String>> salonTimes(
    String slug,
    String masterId,
    DateTime day, {
    required String masterServiceId,
  }) async {
    final Object? e = failWith;
    if (e != null) throw e;
    salonTimesCalls.add((
      masterId: masterId,
      serviceId: masterServiceId,
      day: day,
    ));
    return List<String>.of(salonDayTimes[day] ?? const <String>[]);
  }
}
