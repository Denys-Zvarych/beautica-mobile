// Phase 608 — providers behind «Вільні години».
//
//   freeHoursEntryVisible      the schedule screen's share icon (A6, GST-91)
//   freeHoursSource            slug + url + shortest service of the master link
//                              (or, phase 610, of the salon link + one master)
//   freeHoursSalonMasters      the salon page's bookable masters (session cache)
//   freeHoursCalendar          30 days: block reason (quick chips, card seed)
//   freeHoursMonth(month)      one calendar month for the «Інший день» sheet:
//                              block reason per day, from «Графік» data
//   freeHoursMonthBookingCounts(month)  that month's booking digits
//   freeHoursDayTimes(day)     the link's free start times of one day
//
// Phase 610 — every family takes an additive `scope`: `null` is the
// independent master's own link (unchanged); a [SalonMasterScheduleScope] reads
// the SALON link narrowed to that master (owner/admin on a staff «Графік», or
// the owner's own master mode).
//
// "Today" always comes from the injected clock through `kyivToday` (device
// supplies the instant, Kyiv decides the day). The user id is watched through
// the narrowed selector only — never a bare `authProvider` — so a silent token
// refresh re-runs nothing, while an account switch re-keys everything.

import 'dart:async' as dart_async;
import 'dart:developer';
import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show KeepAliveLink;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/features/booking/application/bookings_week_notifier.dart'
    show kWeekMaxPages, kWeekPageSize;
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_strip.dart'
    show countsInWeekStrip;
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';

import '../data/free_hours_repository.dart';
import '../domain/free_hours_day.dart';
import '../domain/free_hours_source.dart';

part 'free_hours_providers.g.dart';

const String _logName = 'feature.free_hours';

/// The public link answers slots up to today + 730 (backend
/// `BookingWindow.MAX_DAYS_AHEAD`); a later date is a 400. A backend that has
/// not taken the new horizon yet answers 400 earlier — [freeHoursDayTimes]
/// reads that per-day 400 as "no times" too.
const int kFreeHoursLinkHorizonDays = 730;

/// The master's own active, bookable public link, or `null`.
BookingLink? freeHoursMasterLink(BookingLinks links) {
  if (!links.isVisible) return null;
  for (final BookingLink l in links.links) {
    if (l.kind == BookingLinkKind.master &&
        l.status == BookingLinkStatus.active &&
        l.bookable &&
        l.slug != null &&
        l.url != null) {
      return l;
    }
  }
  return null;
}

/// The salon's own active, bookable public link for [salonId], or `null`.
BookingLink? freeHoursSalonLink(BookingLinks links, String salonId) {
  if (!links.isVisible) return null;
  for (final BookingLink l in links.links) {
    if (l.kind == BookingLinkKind.salon &&
        l.salonId == salonId &&
        l.status == BookingLinkStatus.active &&
        l.bookable &&
        l.slug != null &&
        l.url != null) {
      return l;
    }
  }
  return null;
}

/// Whether «Графік роботи» may show the «Вільні години» icon (A6, GST-91,
/// phase 610). `scope == null`: the signed-in INDEPENDENT_MASTER with link
/// sharing on and an active bookable master link. A salon scope: the signed-in
/// SALON_OWNER / SALON_ADMIN, sharing on, that salon's link active and
/// bookable, and the master listed on the salon page with a service. `false`
/// while loading and on any error — never a spinner or a stray icon. The
/// caller adds "this is the right schedule".
///
/// The salon page is cached briefly ([freeHoursSalonMasters]), so opening
/// «Графік» again soon adds no request.
@riverpod
bool freeHoursEntryVisible(Ref ref, {ScheduleScope? scope}) {
  final UserRole? role = ref.watch(authProvider.select(authUserRoleOrNull));
  if (scope == null) {
    if (role != UserRole.independentMaster) return false;
    final BookingLinks? links = ref.watch(bookingLinksProvider).value;
    return links != null && freeHoursMasterLink(links) != null;
  }
  if (scope is! SalonMasterScheduleScope) return false;
  if (role != UserRole.salonOwner && role != UserRole.salonAdmin) return false;
  final BookingLinks? links = ref.watch(bookingLinksProvider).value;
  final String? slug = links == null
      ? null
      : freeHoursSalonLink(links, scope.salonId)?.slug;
  if (slug == null) return false;
  final Map<String, FreeHoursSalonMaster>? masters = ref
      .watch(freeHoursSalonMastersProvider(slug))
      .value;
  return masters != null && masters.containsKey(scope.masterId);
}

/// The bookable masters of the salon page [slug] (`info`): the entry icon and
/// every source read it, so a second visit skips the round trip. Keyed by slug
/// (every master of the salon shares it) and rebuilt on a user change.
///
/// Success only: pinned for [bookingLinksCacheTtl] once unlistened (the timer
/// is cancelled when a listener comes back, and on dispose), so a master made
/// bookable later (a service or a schedule added) shows up within the TTL —
/// «Графік» also invalidates it on refresh, re-entry and resume (GST-91). A
/// failed read is not pinned, so the next watch retries.
@riverpod
Future<Map<String, FreeHoursSalonMaster>> freeHoursSalonMasters(
  Ref ref,
  String slug,
) async {
  ref.watch(authProvider.select(authUserIdOrNull));
  // The listener hooks go in BEFORE the fetch: a last listener leaving while
  // it is in flight must still be seen, or the pin below would never expire.
  bool listened = true;
  KeepAliveLink? keepAlive;
  dart_async.Timer? ttl;
  void stopTtl() {
    ttl?.cancel();
    ttl = null;
  }

  void startTtl() {
    stopTtl();
    final KeepAliveLink? link = keepAlive;
    if (link != null) ttl = dart_async.Timer(bookingLinksCacheTtl, link.close);
  }

  ref.onCancel(() {
    listened = false;
    startTtl();
  });
  ref.onResume(() {
    listened = true;
    stopTtl();
  });
  ref.onDispose(stopTtl);

  final Map<String, FreeHoursSalonMaster> masters = await ref
      .watch(freeHoursRepositoryProvider)
      .salonMasters(slug);
  if (!ref.mounted) return masters;
  keepAlive = ref.keepAlive();
  if (!listened) startTtl();
  return masters;
}

/// Where the exported picture is written (the app's temp dir). A provider so a
/// test points it at a scratch directory instead of the platform channel.
@riverpod
Future<Directory> Function() freeHoursTempDir(Ref ref) => getTemporaryDirectory;

/// "Today" in Kyiv — a date token.
@riverpod
DateTime freeHoursToday(Ref ref) => kyivToday(ref.watch(clockProvider));

/// The shortest service id of the link [slug] (`info`), cached for the
/// session: a second visit to the page skips that round trip. Keyed by slug and
/// rebuilt on a user change (same identity watch as the booking-links
/// provider), so it never outlives the account it was read for.
@Riverpod(keepAlive: true)
Future<String> freeHoursShortestService(Ref ref, String slug) {
  ref.watch(authProvider.select(authUserIdOrNull));
  return ref.watch(freeHoursRepositoryProvider).shortestServiceId(slug);
}

/// The link and the shortest service. Throws a [Failure] when the master has
/// no usable link or the link offers no service (the screen shows a retry).
/// A salon [scope] reads the salon link and that master's shortest service.
@riverpod
Future<FreeHoursSource> freeHoursSource(Ref ref, {ScheduleScope? scope}) async {
  ref.watch(authProvider.select(authUserIdOrNull));
  final BookingLinks links = await ref.watch(bookingLinksProvider.future);
  if (scope is SalonMasterScheduleScope) {
    final BookingLink? salonLink = freeHoursSalonLink(links, scope.salonId);
    final String? slug = salonLink?.slug;
    final String? url = salonLink?.url;
    if (slug == null || url == null) throw const UnknownFailure();
    final Map<String, FreeHoursSalonMaster> masters = await ref.watch(
      freeHoursSalonMastersProvider(slug).future,
    );
    final FreeHoursSalonMaster? master = masters[scope.masterId];
    if (master == null) throw const UnknownFailure();
    return FreeHoursSource(
      slug: slug,
      url: url,
      serviceId: master.serviceId,
      kind: FreeHoursSourceKind.salon,
      masterId: master.masterId,
      masterName: master.name,
    );
  }
  final BookingLink? link = freeHoursMasterLink(links);
  final String? slug = link?.slug;
  final String? url = link?.url;
  if (slug == null || url == null) throw const UnknownFailure();
  final String serviceId = await ref.watch(
    freeHoursShortestServiceProvider(slug).future,
  );
  return FreeHoursSource(slug: slug, url: url, serviceId: serviceId);
}

/// The free start times (`HH:mm`, Kyiv) [source]'s link offers on [day] — the
/// master link's, or the salon link's for the source's master.
Future<List<String>> freeHoursReadTimes(
  FreeHoursRepository repo,
  FreeHoursSource source,
  DateTime day,
) {
  final String? masterId = source.masterId;
  return source.kind == FreeHoursSourceKind.salon && masterId != null
      ? repo.salonTimes(
          source.slug,
          masterId,
          day,
          masterServiceId: source.serviceId,
        )
      : repo.times(source.slug, day, serviceId: source.serviceId);
}

/// The bookable days of `[from, to]` on [source]'s link (see
/// [freeHoursReadTimes]).
Future<Set<DateTime>> freeHoursReadBookableDays(
  FreeHoursRepository repo,
  FreeHoursSource source, {
  required DateTime from,
  required DateTime to,
}) {
  final String? masterId = source.masterId;
  return source.kind == FreeHoursSourceKind.salon && masterId != null
      ? repo.salonBookableDays(
          source.slug,
          masterId,
          from: from,
          to: to,
          masterServiceId: source.serviceId,
        )
      : repo.bookableDays(
          source.slug,
          from: from,
          to: to,
          serviceId: source.serviceId,
        );
}

/// The schedule scope the page reads «Графік» data for: the salon [scope], or
/// the viewer's own.
ScheduleScope _scheduleScope(Ref ref, ScheduleScope? scope) =>
    scope ?? ref.watch(ownScheduleScopeProvider);

/// The free start times (`HH:mm`, Kyiv) the link offers on [day].
@riverpod
Future<List<String>> freeHoursDayTimes(
  Ref ref,
  DateTime day, {
  ScheduleScope? scope,
}) async {
  // Beyond the link's horizon (`kFreeHoursLinkHorizonDays`) there is no data:
  // read as "no times", never an error that would take the whole card down.
  if (kyivDaysBetween(ref.watch(freeHoursTodayProvider), day) >
      kFreeHoursLinkHorizonDays) {
    return const <String>[];
  }
  final FreeHoursSource source = await ref.watch(
    freeHoursSourceProvider(scope: scope).future,
  );
  try {
    return await freeHoursReadTimes(
      ref.watch(freeHoursRepositoryProvider),
      source,
      day,
    );
  } on ValidationFailure catch (e) {
    if (_isDateTooFar(e, day, ref.read(freeHoursTodayProvider))) {
      return const <String>[];
    }
    rethrow;
  }
}

/// The backend's code for "date too far ahead" once it carries one. Today the
/// wire body of that 400 carries NO code, so the code alone cannot be relied on
/// (see [_isDateTooFar]).
const String kDateTooFarCode = 'DATE_TOO_FAR_AHEAD';

/// Whether [e] is the link's "date too far ahead" refusal for [day].
///
/// The error mapper turns a 400 into a [ValidationFailure] (never a
/// `ServerFailure(400)`). The backend sends no code yet, so: the code wins when
/// present; a code-less one counts only for a day beyond the quick table
/// ([kFreeHoursWindowDays] — inside every backend's horizon). A 400 for a
/// nearer day (e.g. a bad service id) is a real error and surfaces.
bool _isDateTooFar(ValidationFailure e, DateTime day, DateTime today) {
  if (e.code != null) return e.code == kDateTooFarCode;
  return kyivDaysBetween(today, day) >= kFreeHoursWindowDays;
}

/// Last working minute-of-day of [day] (merged hours), or `null` when it has
/// none.
int? _windowEndMinutes(EffectiveDay day) {
  int? end;
  for (final interval in day.mergedIntervals) {
    if (end == null || interval.endMinutes > end) end = interval.endMinutes;
  }
  for (final t in day.mergedTimes) {
    final int m = t.hour * 60 + t.minute;
    if (end == null || m > end) end = m;
  }
  return end;
}

/// Booking digits of one calendar [month] (a first-of-month token) for the
/// «Інший день» sheet — the same bookings read, per month, so scrolling loads
/// the next month on demand. Past days of the month are not read.
@riverpod
Future<Map<DateTime, int>> freeHoursMonthBookingCounts(
  Ref ref,
  DateTime month, {
  ScheduleScope? scope,
}) {
  final DateTime today = ref.watch(freeHoursTodayProvider);
  final DateTime first = DateTime(month.year, month.month);
  return _readBookingCounts(
    ref,
    from: first.isBefore(today) ? today : first,
    to: DateTime(month.year, month.month + 1, 0),
    scope: scope,
  );
}

/// A failure the counts read may swallow: no connection, or a server error.
bool _isTransientCountsFailure(Object e) =>
    e is NetworkFailure || (e is ServerFailure && (e.statusCode ?? 500) >= 500);

/// Booking counts per Kyiv day over `[from, to]` — ONE range read through the
/// bookings repository (paged, same method «Записи» uses), deliberately NOT
/// through `bookingsWeekProvider`, whose bounded keep-alive cache («Записи»
/// keeps 3 weeks) a multi-week read here would evict. The digit is
/// decoration, so a failure reads as no counts.
Future<Map<DateTime, int>> _readBookingCounts(
  Ref ref, {
  required DateTime from,
  required DateTime to,
  ScheduleScope? scope,
}) async {
  if (from.isAfter(to)) return const <DateTime, int>{};
  // A salon master's digits come from the salon board's read (the source
  // «Графік» uses for that scope); an unresolved master id has none.
  if (scope is SalonMasterScheduleScope && scope.masterId.isEmpty) {
    return const <DateTime, int>{};
  }
  ref.watch(authProvider.select(authUserIdOrNull));
  final CancelToken cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  final BookingRepository repo = ref.watch(bookingRepositoryProvider);
  final Map<String, Booking> collected = <String, Booking>{};
  try {
    int rowsRead = 0;
    for (int page = 0; page < kWeekMaxPages; page++) {
      final PageResponse<Booking> res = scope is SalonMasterScheduleScope
          ? await repo.getSalonBookings(
              salonId: scope.salonId,
              masterId: scope.masterId,
              from: from,
              to: to,
              sort: BookingSort.oldest,
              page: page,
              size: kWeekPageSize,
              cancelToken: cancel,
            )
          : await repo.getMyBookings(
              statuses: const <BookingStatus>[],
              from: from,
              to: to,
              sort: BookingSort.oldest,
              page: page,
              size: kWeekPageSize,
              cancelToken: cancel,
            );
      rowsRead += res.items.length;
      for (final Booking b in res.items) {
        collected.putIfAbsent(b.id, () => b);
      }
      if (rowsRead >= res.totalElements || res.items.isEmpty) break;
    }
  } on Object catch (e, st) {
    // The digit is decoration: only a network blip or a 5xx may hide it. An
    // auth failure (401/403) or anything unexpected is a real problem and
    // surfaces (the sheet reads `.value`, so it still just shows no digits).
    if (!_isTransientCountsFailure(e)) rethrow;
    log(
      'booking counts unavailable: ${e.runtimeType}',
      name: _logName,
      level: 900,
      stackTrace: st,
    );
    return const <DateTime, int>{};
  }
  final Map<DateTime, int> counts = <DateTime, int>{};
  for (final Booking b in collected.values) {
    if (!countsInWeekStrip(b.status)) continue;
    final DateTime day = kyivDayOf(b.startAt);
    counts[day] = (counts[day] ?? 0) + 1;
  }
  return counts;
}

/// The 30-day table: for each day why it can / cannot go on the card, plus
/// the booking digit.
@riverpod
Future<FreeHoursCalendar> freeHoursCalendar(
  Ref ref, {
  ScheduleScope? scope,
}) async {
  final DateTime today = ref.watch(freeHoursTodayProvider);
  final DateTime last = kyivAddDays(today, kFreeHoursWindowDays - 1);
  final ScheduleScope schedScope = _scheduleScope(ref, scope);
  final int nowMinutes = _minuteOfDay(ref.read(clockProvider)());
  final FreeHoursRepository repo = ref.watch(freeHoursRepositoryProvider);

  // Source (link + shortest service → bookable days) and the schedule are
  // independent: start both at once. Booking counts are NOT awaited — the
  // card and chips never wait for a decoration (the sheet fills them in).
  final Future<List<EffectiveDay>> scheduleF = ref.watch(
    effectiveScheduleProvider(
      schedScope,
      ScheduleRange(from: today, to: last),
    ).future,
  );
  final Future<Set<DateTime>> bookableF = ref
      .watch(freeHoursSourceProvider(scope: scope).future)
      .then(
        (FreeHoursSource source) =>
            freeHoursReadBookableDays(repo, source, from: today, to: last),
      );
  final (List<EffectiveDay> schedule, Set<DateTime> bookable) = await (
    scheduleF,
    bookableF,
  ).wait;

  final Map<DateTime, EffectiveDay> byDay = <DateTime, EffectiveDay>{
    for (final EffectiveDay d in schedule)
      DateTime(d.date.year, d.date.month, d.date.day): d,
  };
  final Map<DateTime, FreeHoursDayInfo> days = <DateTime, FreeHoursDayInfo>{};
  for (int i = 0; i < kFreeHoursWindowDays; i++) {
    final DateTime d = kyivAddDays(today, i);
    final EffectiveDay? eff = byDay[d];
    days[d] = FreeHoursDayInfo(
      block: freeHoursDayBlock(
        day: d,
        today: today,
        hasFreeTime: bookable.contains(d),
        isDayOff: eff?.isMergedNonWorking ?? false,
        windowEndMinutes: eff == null ? null : _windowEndMinutes(eff),
        nowMinutes: nowMinutes,
      ),
    );
  }
  return FreeHoursCalendar(today: today, days: days);
}

/// One calendar [month] (a first-of-month token) of the «Інший день» sheet:
/// why each day can or cannot go on the card.
///
/// Working days / days off come from the SAME provider the «Графік» page
/// reads — `effectiveScheduleProvider(scope, ScheduleRange.month(month))`
/// (template + overrides), so the two can never disagree. Inside the link's
/// window (today … today + [kFreeHoursLinkHorizonDays]) the public
/// `bookable-days` additionally marks a working day with every start taken as
/// `full`; beyond it the link has no data, so a working day stays selectable.
/// Loading is the provider's own `AsyncLoading` — the sheet never paints an
/// unloaded month as days off.
@riverpod
Future<Map<DateTime, FreeHoursDayInfo>> freeHoursMonth(
  Ref ref,
  DateTime month, {
  ScheduleScope? scope,
}) async {
  final DateTime today = ref.watch(freeHoursTodayProvider);
  final ScheduleScope schedScope = _scheduleScope(ref, scope);
  final int nowMinutes = _minuteOfDay(ref.read(clockProvider)());
  final FreeHoursRepository repo = ref.watch(freeHoursRepositoryProvider);
  final DateTime first = DateTime(month.year, month.month);
  final DateTime last = DateTime(month.year, month.month + 1, 0);
  final DateTime horizon = kyivAddDays(today, kFreeHoursLinkHorizonDays);
  final DateTime bookableFrom = first.isBefore(today) ? today : first;
  final DateTime bookableTo = last.isAfter(horizon) ? horizon : last;

  final Future<List<EffectiveDay>> scheduleF = ref.watch(
    effectiveScheduleProvider(schedScope, ScheduleRange.month(first)).future,
  );
  // `null` = the link has no answer for this month (nothing to ask, or its
  // window is shorter than ours: a staging backend still on 60 days answers
  // 400 -> ValidationFailure): the schedule alone decides then.
  final Future<Set<DateTime>?> bookableF = bookableFrom.isAfter(bookableTo)
      ? Future<Set<DateTime>?>.value()
      : _bookableOrNull(
          ref,
          repo,
          scope: scope,
          from: bookableFrom,
          to: bookableTo,
          today: today,
        );
  final List<EffectiveDay> schedule;
  final Set<DateTime>? bookable;
  try {
    (schedule, bookable) = await (scheduleF, bookableF).wait;
  } on ParallelWaitError<
    (List<EffectiveDay>?, Set<DateTime>?),
    (dart_async.AsyncError?, dart_async.AsyncError?)
  > catch (e) {
    // Surface the typed Failure itself (the sheet's ErrorState and the retry
    // policy read it), not the record wrapper.
    final dart_async.AsyncError? first = e.errors.$1 ?? e.errors.$2;
    if (first == null) rethrow;
    Error.throwWithStackTrace(first.error, first.stackTrace);
  }

  final Map<DateTime, EffectiveDay> byDay = <DateTime, EffectiveDay>{
    for (final EffectiveDay d in schedule)
      DateTime(d.date.year, d.date.month, d.date.day): d,
  };
  final Map<DateTime, FreeHoursDayInfo> days = <DateTime, FreeHoursDayInfo>{};
  for (int n = 1; n <= last.day; n++) {
    final DateTime d = DateTime(month.year, month.month, n);
    final EffectiveDay? eff = byDay[d];
    final bool nonWorking = eff?.isMergedNonWorking ?? false;
    days[d] = FreeHoursDayInfo(
      block: freeHoursDayBlock(
        day: d,
        today: today,
        hasFreeTime: bookable != null && kyivDaysBetween(horizon, d) <= 0
            ? bookable.contains(d)
            : eff != null && !nonWorking,
        isDayOff: nonWorking,
        windowEndMinutes: eff == null ? null : _windowEndMinutes(eff),
        nowMinutes: nowMinutes,
      ),
    );
  }
  return days;
}

/// The link's bookable days of `[from, to]`, or `null` when the link refuses
/// the window as too far ahead (see [_isDateTooFar], applied to the window's
/// far end: a code-less 400 for a window ending within the quick table is a
/// real error). Every other failure stays visible.
Future<Set<DateTime>?> _bookableOrNull(
  Ref ref,
  FreeHoursRepository repo, {
  required ScheduleScope? scope,
  required DateTime from,
  required DateTime to,
  required DateTime today,
}) async {
  final FreeHoursSource source = await ref.watch(
    freeHoursSourceProvider(scope: scope).future,
  );
  try {
    return await freeHoursReadBookableDays(repo, source, from: from, to: to);
  } on ValidationFailure catch (e) {
    if (!_isDateTooFar(e, to, today)) rethrow;
    log(
      'bookable-days refused the window: the schedule decides',
      name: _logName,
      level: 900,
    );
    return null;
  }
}

/// Kyiv minute-of-day of [instant].
int _minuteOfDay(DateTime instant) {
  final DateTime k = toBeauticaTime(instant);
  return k.hour * 60 + k.minute;
}

/// One day's [FreeHoursDayInfo]; `null` while the calendar loads.
@riverpod
FreeHoursDayInfo? freeHoursDayState(
  Ref ref,
  DateTime day, {
  ScheduleScope? scope,
}) => ref.watch(freeHoursCalendarProvider(scope: scope)).value?.infoFor(day);
