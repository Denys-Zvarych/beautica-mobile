// Phase 608 — free-hours providers: the share icon's visibility (A6), the
// source (link + shortest service), the 30-day calendar (window across
// midnight and DST, day blocks, the week strip's count digit).
//
// DST/zone-sensitive cases: run under BOTH `TZ=UTC` and `TZ=Europe/Kyiv`.

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_source.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart' show TimeOfDay;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_notification_repository.dart'
    show FixedRoleAuth;
import '../../../helpers/test_container.dart';
import '../support/free_hours_fakes.dart';

const BookingLink _master = BookingLink(
  kind: BookingLinkKind.master,
  slug: 'olena-koval-x7k2',
  url: 'https://beautica.app/book/olena-koval-x7k2',
  displayName: 'Олена Коваль',
  bookable: true,
);

BookingLinks _links(List<BookingLink> links, {bool enabled = true}) =>
    BookingLinks(shareEnabled: enabled, links: links);

/// A schedule the test controls.
List<EffectiveDay> _schedule = <EffectiveDay>[];

class _Days extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => _schedule;
}

EffectiveDay _working(DateTime d, {int from = 9, int to = 18}) => EffectiveDay(
  date: d,
  source: EffectiveSource.template,
  intervals: <WorkInterval>[
    WorkInterval(
      start: TimeOfDay(hour: from, minute: 0),
      end: TimeOfDay(hour: to, minute: 0),
    ),
  ],
);

EffectiveDay _off(DateTime d) => EffectiveDay(
  date: d,
  source: EffectiveSource.template,
  intervals: const <WorkInterval>[],
);

Booking _booking(String id, DateTime startAt, BookingStatus status) => Booking(
  id: id,
  masterId: 'master-1',
  masterFirstName: 'Оля',
  masterLastName: 'Коваль',
  masterType: 'INDEPENDENT_MASTER',
  serviceId: 'service-1',
  serviceName: 'Манікюр',
  durationMinutes: 60,
  price: 500,
  startAt: startAt,
  endAt: startAt.add(const Duration(hours: 1)),
  status: status,
  canReview: false,
);

class _BookingsRepo implements BookingRepository {
  _BookingsRepo(this.server);

  final List<Booking> server;
  int calls = 0;

  @override
  Future<PageResponse<Booking>> getMyBookings({
    required Iterable<BookingStatus> statuses,
    required int page,
    int size = 100,
    BookingSort? sort,
    Iterable<String>? serviceIds,
    DateTime? from,
    DateTime? to,
    Object? partition,
    Object? cancelToken,
    bool asMaster = false,
  }) async {
    calls++;
    final List<Booking> inRange = <Booking>[
      for (final Booking b in server)
        if (!kyivDayOf(b.startAt).isBefore(from!) &&
            !kyivDayOf(b.startAt).isAfter(to!))
          b,
    ];
    return PageResponse<Booking>(
      items: page == 0 ? inRange : const <Booking>[],
      page: page,
      totalPages: 1,
      totalElements: inRange.length,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _ThrowingBookingsRepo implements BookingRepository {
  _ThrowingBookingsRepo(this.failure);

  final Object failure;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw failure;
}

/// A link whose guest window ends at [limit] (staging: today + 60): a request
/// reaching past it is refused with the error mapper's 400 shape.
class _WindowLimitedRepo extends FakeFreeHoursRepository {
  _WindowLimitedRepo({required this.limit});

  final DateTime limit;
  int bookableRefusals = 0;

  @override
  Future<Set<DateTime>> bookableDays(
    String slug, {
    required DateTime from,
    required DateTime to,
    required String serviceId,
  }) async {
    if (to.isAfter(limit)) {
      bookableRefusals++;
      throw const ValidationFailure(fieldErrors: <String, String>{});
    }
    return super.bookableDays(slug, from: from, to: to, serviceId: serviceId);
  }

  @override
  Future<List<String>> times(
    String slug,
    DateTime day, {
    required String serviceId,
  }) async {
    if (day.isAfter(limit)) {
      throw const ValidationFailure(fieldErrors: <String, String>{});
    }
    return super.times(slug, day, serviceId: serviceId);
  }
}

/// Salon board reads: records what the counts read asked for.
class _SalonBookingsRepo implements BookingRepository {
  _SalonBookingsRepo(this.server);

  final List<Booking> server;
  final List<({String salonId, String? masterId})> calls =
      <({String salonId, String? masterId})>[];

  @override
  Future<PageResponse<Booking>> getSalonBookings({
    required String salonId,
    DateTime? from,
    DateTime? to,
    String? masterId,
    Iterable<BookingStatus>? statuses,
    Object? partition,
    required int page,
    int size = 100,
    BookingSort? sort,
    Object? cancelToken,
  }) async {
    calls.add((salonId: salonId, masterId: masterId));
    final List<Booking> inRange = <Booking>[
      for (final Booking b in server)
        if (!kyivDayOf(b.startAt).isBefore(from!) &&
            !kyivDayOf(b.startAt).isAfter(to!))
          b,
    ];
    return PageResponse<Booking>(
      items: page == 0 ? inRange : const <Booking>[],
      page: page,
      totalPages: 1,
      totalElements: inRange.length,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

void main() {
  group('freeHoursDayBlock', () {
    final DateTime today = DateTime(2026, 12, 5);
    FreeHoursDayBlock block(
      DateTime day, {
      bool free = false,
      bool off = false,
      int? end,
      int now = 12 * 60,
    }) => freeHoursDayBlock(
      day: day,
      today: today,
      hasFreeTime: free,
      isDayOff: off,
      windowEndMinutes: end,
      nowMinutes: now,
    );

    test('a free day is selectable', () {
      expect(block(DateTime(2026, 12, 6), free: true), FreeHoursDayBlock.none);
    });

    test('a day before today is past', () {
      expect(block(DateTime(2026, 12, 4), free: true), FreeHoursDayBlock.past);
    });

    test('no hours → dayOff; working but nothing free → full', () {
      expect(block(DateTime(2026, 12, 6), off: true), FreeHoursDayBlock.dayOff);
      expect(
        block(DateTime(2026, 12, 6), end: 18 * 60),
        FreeHoursDayBlock.full,
      );
    });

    test('today is `ended` once the window closes within the 15-min lead', () {
      // Window ends 18:00. At 17:44 a start could still be offered (lead 15).
      expect(
        block(today, end: 18 * 60, now: 17 * 60 + 44),
        FreeHoursDayBlock.full,
      );
      // At 17:45 (18:00 <= now + 15) nothing more can be offered.
      expect(
        block(today, end: 18 * 60, now: 17 * 60 + 45),
        FreeHoursDayBlock.ended,
      );
      expect(block(today, end: 18 * 60, now: 20 * 60), FreeHoursDayBlock.ended);
    });

    test('`ended` is only today; a later day with nothing free is full', () {
      expect(
        block(DateTime(2026, 12, 6), end: 9 * 60, now: 23 * 60),
        FreeHoursDayBlock.full,
      );
    });
  });

  test('freeHoursMasterLink: a link WITH slug, url and bookable but status '
      'revoked is refused (defence in depth on the share gate)', () {
    const BookingLink revokedWithSlug = BookingLink(
      kind: BookingLinkKind.master,
      slug: 'olena-koval-x7k2',
      url: 'https://beautica.app/book/olena-koval-x7k2',
      displayName: 'Олена',
      bookable: true,
      status: BookingLinkStatus.revoked,
    );
    expect(freeHoursMasterLink(_links(<BookingLink>[revokedWithSlug])), isNull);
    expect(freeHoursMasterLink(_links(<BookingLink>[_master])), _master);
  });

  group('freeHoursEntryVisible (A6, GST-91)', () {
    Future<bool> visible(UserRole role, BookingLinks links) async {
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(() => FixedRoleAuth(role)),
          bookingLinksProvider.overrideWith((Ref ref) async => links),
        ],
      );
      c.listen(freeHoursEntryVisibleProvider(), (_, _) {});
      await c.read(authProvider.future);
      await c.read(bookingLinksProvider.future);
      return c.read(freeHoursEntryVisibleProvider());
    }

    test(
      'INDEPENDENT_MASTER with an active bookable master link → shown',
      () async {
        expect(
          await visible(
            UserRole.independentMaster,
            _links(<BookingLink>[_master]),
          ),
          isTrue,
        );
      },
    );

    test('SALON_MASTER, CLIENT, SALON_OWNER → hidden', () async {
      for (final UserRole r in <UserRole>[
        UserRole.salonMaster,
        UserRole.client,
        UserRole.salonOwner,
      ]) {
        expect(
          await visible(r, _links(<BookingLink>[_master])),
          isFalse,
          reason: '$r',
        );
      }
    });

    test(
      'link not bookable, revoked, sharing off or no links → hidden',
      () async {
        const BookingLink notBookable = BookingLink(
          kind: BookingLinkKind.master,
          slug: 'olena-koval-x7k2',
          url: 'https://beautica.app/book/olena-koval-x7k2',
          displayName: 'Олена',
          bookable: false,
        );
        const BookingLink revoked = BookingLink(
          kind: BookingLinkKind.master,
          slug: null,
          url: null,
          displayName: 'Олена',
          bookable: false,
          status: BookingLinkStatus.revoked,
        );
        expect(
          await visible(
            UserRole.independentMaster,
            _links(<BookingLink>[notBookable]),
          ),
          isFalse,
        );
        expect(
          await visible(
            UserRole.independentMaster,
            _links(<BookingLink>[revoked]),
          ),
          isFalse,
        );
        expect(
          await visible(
            UserRole.independentMaster,
            _links(<BookingLink>[_master], enabled: false),
          ),
          isFalse,
        );
        expect(
          await visible(
            UserRole.independentMaster,
            _links(const <BookingLink>[]),
          ),
          isFalse,
        );
      },
    );
  });

  group('freeHoursSource', () {
    test(
      'the active master link + the repository\'s shortest service',
      () async {
        final ProviderContainer c = makeTestContainer(
          overrides: <Object>[
            authProvider.overrideWith(
              () => FixedRoleAuth(UserRole.independentMaster),
            ),
            bookingLinksProvider.overrideWith(
              (Ref ref) async => _links(<BookingLink>[_master]),
            ),
            freeHoursRepositoryProvider.overrideWithValue(
              FakeFreeHoursRepository(),
            ),
          ],
        );
        c.listen(freeHoursSourceProvider(), (_, _) {});
        await c.read(authProvider.future);
        final FreeHoursSource s = await c.read(
          freeHoursSourceProvider().future,
        );
        expect(s.slug, 'olena-koval-x7k2');
        expect(s.url, 'https://beautica.app/book/olena-koval-x7k2');
        expect(s.serviceId, kFreeHoursTestSource.serviceId);
      },
    );

    test('no usable link → UnknownFailure', () async {
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(
            () => FixedRoleAuth(UserRole.independentMaster),
          ),
          bookingLinksProvider.overrideWith(
            (Ref ref) async => _links(const <BookingLink>[]),
          ),
          freeHoursRepositoryProvider.overrideWithValue(
            FakeFreeHoursRepository(),
          ),
        ],
      );
      c.listen(freeHoursSourceProvider(), (_, _) {});
      await c.read(authProvider.future);
      await expectLater(
        c.read(freeHoursSourceProvider().future),
        throwsA(isA<UnknownFailure>()),
      );
    });
  });

  group('freeHoursShortestService cache', () {
    test('a second source read in the session skips `info`; a user change '
        'refetches', () async {
      final FakeFreeHoursRepository repo = FakeFreeHoursRepository();
      final FixedRoleAuth auth = FixedRoleAuth(UserRole.independentMaster);
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(() => auth),
          bookingLinksProvider.overrideWith(
            (Ref ref) async => _links(<BookingLink>[_master]),
          ),
          freeHoursRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await c.read(authProvider.future);
      await c.read(freeHoursSourceProvider().future);
      expect(repo.shortestCalls, 1);

      // The page closed (auto-dispose) and reopened: no second `info`.
      c.invalidate(freeHoursSourceProvider);
      await c.read(freeHoursSourceProvider().future);
      expect(repo.shortestCalls, 1);

      // Another account must never reuse it.
      auth.switchUser('u2');
      await c.read(freeHoursSourceProvider().future);
      expect(repo.shortestCalls, 2);
    });
  });

  group('freeHoursCalendar', () {
    late FakeFreeHoursRepository repo;
    late List<Booking> bookings;

    Future<FreeHoursCalendar> calendar(DateTime clockInstant) async {
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(
            () => FixedRoleAuth(UserRole.independentMaster),
          ),
          clockProvider.overrideWithValue(() => clockInstant),
          freeHoursRepositoryProvider.overrideWithValue(repo),
          freeHoursSourceProvider.overrideWith(
            (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'm1'),
          ),
          effectiveScheduleProvider.overrideWith2((_) => _Days()),
          bookingRepositoryProvider.overrideWithValue(_BookingsRepo(bookings)),
        ],
      );
      c.listen(freeHoursCalendarProvider(), (_, _) {});
      await c.read(authProvider.future);
      return c.read(freeHoursCalendarProvider().future);
    }

    setUp(() {
      repo = FakeFreeHoursRepository();
      bookings = <Booking>[];
      _schedule = <EffectiveDay>[];
    });

    test('window is today..today+29 (Kyiv) and every day is present', () async {
      final FreeHoursCalendar cal = await calendar(
        DateTime.utc(2026, 12, 5, 10),
      );
      expect(cal.today, DateTime(2026, 12, 5));
      expect(cal.days.length, kFreeHoursWindowDays);
      expect(
        kyivAddDays(cal.today, kFreeHoursWindowDays - 1),
        DateTime(2027, 1, 3),
      );
      expect(repo.bookableCalls.single.from, DateTime(2026, 12, 5));
      expect(repo.bookableCalls.single.to, DateTime(2027, 1, 3));
    });

    test(
      'across Kyiv midnight: 22:30 UTC on Dec 5 is already Dec 6 in Kyiv',
      () async {
        final FreeHoursCalendar cal = await calendar(
          DateTime.utc(2026, 12, 5, 22, 30),
        );
        expect(cal.today, DateTime(2026, 12, 6));
        expect(
          kyivAddDays(cal.today, kFreeHoursWindowDays - 1),
          DateTime(2027, 1, 4),
        );
      },
    );

    test(
      'across the spring DST change the window stays 30 consecutive days',
      () async {
        final FreeHoursCalendar cal = await calendar(
          DateTime.utc(2027, 3, 20, 10),
        );
        expect(cal.today, DateTime(2027, 3, 20));
        expect(
          kyivAddDays(cal.today, kFreeHoursWindowDays - 1),
          DateTime(2027, 4, 18),
        );
        DateTime prev = cal.today;
        for (int i = 1; i < kFreeHoursWindowDays; i++) {
          final DateTime d = kyivAddDays(prev, 1);
          expect(cal.days.containsKey(d), isTrue, reason: '$d');
          prev = d;
        }
      },
    );

    test('blocks: none / dayOff / full', () async {
      repo.bookable = <DateTime>{DateTime(2026, 12, 7)};
      _schedule = <EffectiveDay>[
        _working(DateTime(2026, 12, 5)),
        _off(DateTime(2026, 12, 6)),
        _working(DateTime(2026, 12, 7)),
        _working(DateTime(2026, 12, 8)),
      ];
      final FreeHoursCalendar cal = await calendar(
        DateTime.utc(2026, 12, 5, 6),
      );
      expect(cal.infoFor(DateTime(2026, 12, 7)).block, FreeHoursDayBlock.none);
      expect(
        cal.infoFor(DateTime(2026, 12, 6)).block,
        FreeHoursDayBlock.dayOff,
      );
      expect(cal.infoFor(DateTime(2026, 12, 8)).block, FreeHoursDayBlock.full);
      // Today: working until 18:00, 08:00 Kyiv now, nothing free → full.
      expect(cal.infoFor(DateTime(2026, 12, 5)).block, FreeHoursDayBlock.full);
      expect(cal.firstSelectable, DateTime(2026, 12, 7));
    });

    test('today after the last working hour is `ended`', () async {
      _schedule = <EffectiveDay>[_working(DateTime(2026, 12, 5))];
      // 17:00 UTC = 19:00 Kyiv, after the 18:00 window end.
      final FreeHoursCalendar cal = await calendar(
        DateTime.utc(2026, 12, 5, 17),
      );
      expect(cal.infoFor(DateTime(2026, 12, 5)).block, FreeHoursDayBlock.ended);
    });

    test(
      'the calendar never waits for booking counts (digits start at 0)',
      () async {
        repo.bookable = <DateTime>{DateTime(2026, 12, 7)};
        bookings = <Booking>[
          _booking('a', DateTime.utc(2026, 12, 7, 8), BookingStatus.confirmed),
        ];
        final FreeHoursCalendar cal = await calendar(
          DateTime.utc(2026, 12, 5, 6),
        );
        expect(cal.infoFor(DateTime(2026, 12, 7)).bookings, 0);
        final FreeHoursCalendar filled = cal.withBookingCounts(<DateTime, int>{
          DateTime(2026, 12, 7): 4,
        });
        expect(filled.infoFor(DateTime(2026, 12, 7)).bookings, 4);
        expect(filled.infoFor(DateTime(2026, 12, 8)).bookings, 0);
      },
    );

    test(
      'counts: ONE range read, live bookings only, grouped by Kyiv day',
      () async {
        final List<Booking> rows = <Booking>[
          _booking('a', DateTime.utc(2026, 12, 7, 8), BookingStatus.confirmed),
          _booking('b', DateTime.utc(2026, 12, 7, 10), BookingStatus.completed),
          _booking('c', DateTime.utc(2026, 12, 7, 12), BookingStatus.cancelled),
          _booking('d', DateTime.utc(2026, 12, 7, 13), BookingStatus.declined),
          _booking('e', DateTime.utc(2026, 12, 9, 8), BookingStatus.confirmed),
          // 22:30 UTC Dec 9 is already Dec 10 in Kyiv.
          _booking(
            'f',
            DateTime.utc(2026, 12, 9, 22, 30),
            BookingStatus.confirmed,
          ),
        ];
        final _BookingsRepo repoB = _BookingsRepo(rows);
        final ProviderContainer c = makeTestContainer(
          overrides: <Object>[
            authProvider.overrideWith(
              () => FixedRoleAuth(UserRole.independentMaster),
            ),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 6)),
            bookingRepositoryProvider.overrideWithValue(repoB),
          ],
        );
        await c.read(authProvider.future);
        c.listen(
          freeHoursMonthBookingCountsProvider(DateTime(2026, 12)),
          (_, _) {},
        );
        final Map<DateTime, int> counts = await c.read(
          freeHoursMonthBookingCountsProvider(DateTime(2026, 12)).future,
        );
        expect(counts[DateTime(2026, 12, 7)], 2);
        expect(counts[DateTime(2026, 12, 9)], 1);
        expect(counts[DateTime(2026, 12, 10)], 1);
        expect(counts[DateTime(2026, 12, 8)], isNull);
        expect(repoB.calls, 1, reason: 'one range read, not one per week');
      },
    );

    group('month booking counts: which failures are swallowed', () {
      Future<Map<DateTime, int>> counts(Object failure) {
        final ProviderContainer c = makeTestContainer(
          overrides: <Object>[
            authProvider.overrideWith(
              () => FixedRoleAuth(UserRole.independentMaster),
            ),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 6)),
            bookingRepositoryProvider.overrideWithValue(
              _ThrowingBookingsRepo(failure),
            ),
          ],
        );
        final p = freeHoursMonthBookingCountsProvider(DateTime(2026, 12));
        c.listen(p, (_, _) {});
        return c.read(p.future);
      }

      test('no connection and 5xx read as no counts', () async {
        expect(await counts(const NetworkFailure()), isEmpty);
        expect(await counts(const ServerFailure(statusCode: 503)), isEmpty);
      });

      test('401 / 403 / anything else surface', () async {
        await expectLater(
          counts(const UnauthorizedFailure()),
          throwsA(isA<UnauthorizedFailure>()),
        );
        await expectLater(
          counts(const ServerFailure(statusCode: 403)),
          throwsA(isA<ServerFailure>()),
        );
        await expectLater(
          counts(const UnknownFailure()),
          throwsA(isA<UnknownFailure>()),
        );
      });
    });

    test('a day outside the quick table is unknown (not blocked), past stays '
        'past — the sheet reads per-month data instead', () async {
      final FreeHoursCalendar cal = await calendar(
        DateTime.utc(2026, 12, 5, 6),
      );
      expect(cal.infoFor(DateTime(2026, 12, 4)).block, FreeHoursDayBlock.past);
      expect(cal.infoFor(DateTime(2027, 2, 1)).block, FreeHoursDayBlock.none);
    });
  });

  group('freeHoursMonth (the «Інший день» sheet, no window)', () {
    late FakeFreeHoursRepository repo;

    Future<Map<DateTime, FreeHoursDayInfo>> month(
      DateTime month, {
      DateTime? now,
    }) async {
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(
            () => FixedRoleAuth(UserRole.independentMaster),
          ),
          clockProvider.overrideWithValue(
            () => now ?? DateTime.utc(2026, 12, 6, 6),
          ),
          freeHoursRepositoryProvider.overrideWithValue(repo),
          freeHoursSourceProvider.overrideWith(
            (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'm1'),
          ),
          effectiveScheduleProvider.overrideWith2((_) => _Days()),
        ],
      );
      c.listen(freeHoursMonthProvider(month), (_, _) {});
      await c.read(authProvider.future);
      return c.read(freeHoursMonthProvider(month).future);
    }

    setUp(() {
      repo = FakeFreeHoursRepository();
      _schedule = <EffectiveDay>[];
    });

    test('inside the link window: schedule + bookable-days decide', () async {
      repo.bookable = <DateTime>{DateTime(2026, 12, 9)};
      _schedule = <EffectiveDay>[
        _working(DateTime(2026, 12, 9)),
        _working(DateTime(2026, 12, 10)),
        _off(DateTime(2026, 12, 11)),
      ];
      final Map<DateTime, FreeHoursDayInfo> m = await month(DateTime(2026, 12));
      expect(m.length, 31);
      expect(m[DateTime(2026, 12, 5)]!.block, FreeHoursDayBlock.past);
      expect(m[DateTime(2026, 12, 9)]!.block, FreeHoursDayBlock.none);
      expect(m[DateTime(2026, 12, 10)]!.block, FreeHoursDayBlock.full);
      expect(m[DateTime(2026, 12, 11)]!.block, FreeHoursDayBlock.dayOff);
      // One bookable-days call for the in-window part of the month only.
      expect(repo.bookableCalls.single.from, DateTime(2026, 12, 6));
      expect(repo.bookableCalls.single.to, DateTime(2026, 12, 31));
    });

    test('beyond today + 730 the link has no data: the schedule decides, '
        'no bookable-days call', () async {
      _schedule = <EffectiveDay>[
        _working(DateTime(2029, 1, 20)),
        _off(DateTime(2029, 1, 21)),
      ];
      final Map<DateTime, FreeHoursDayInfo> m = await month(DateTime(2029, 1));
      expect(m[DateTime(2029, 1, 20)]!.block, FreeHoursDayBlock.none);
      expect(m[DateTime(2029, 1, 21)]!.block, FreeHoursDayBlock.dayOff);
      expect(repo.bookableCalls, isEmpty);
    });

    test('a month straddling the horizon splits at today + 730', () async {
      // Dec 6 2026 + 730 days = Dec 5 2028 (2028 is a leap year).
      repo.bookable = <DateTime>{DateTime(2028, 12, 1)};
      _schedule = <EffectiveDay>[
        _working(DateTime(2028, 12, 1)),
        _working(DateTime(2028, 12, 2)),
        _working(DateTime(2028, 12, 5)),
        _working(DateTime(2028, 12, 6)),
        _working(DateTime(2028, 12, 10)),
      ];
      final Map<DateTime, FreeHoursDayInfo> m = await month(DateTime(2028, 12));
      expect(m[DateTime(2028, 12, 1)]!.block, FreeHoursDayBlock.none);
      // Inside the window: the link says no free start → full.
      expect(m[DateTime(2028, 12, 2)]!.block, FreeHoursDayBlock.full);
      expect(m[DateTime(2028, 12, 5)]!.block, FreeHoursDayBlock.full);
      // Past it: the schedule decides.
      expect(m[DateTime(2028, 12, 6)]!.block, FreeHoursDayBlock.none);
      expect(m[DateTime(2028, 12, 10)]!.block, FreeHoursDayBlock.none);
      expect(repo.bookableCalls.single.to, DateTime(2028, 12, 5));
    });

    test(
      'staging (60-day guest window): bookable-days answers 400 for a '
      'far month → the schedule decides, no error (real-phone bug)',
      () async {
        final _WindowLimitedRepo limited = _WindowLimitedRepo(
          limit: DateTime(2027, 2, 4), // today (Dec 6 2026) + 60
        );
        repo = limited;
        _schedule = <EffectiveDay>[
          for (int n = 1; n <= 28; n++)
            if (DateTime(2027, 2, n).weekday == DateTime.sunday)
              _off(DateTime(2027, 2, n))
            else
              _working(DateTime(2027, 2, n)),
        ];
        final Map<DateTime, FreeHoursDayInfo> m = await month(
          DateTime(2027, 2),
        );
        for (int n = 1; n <= 28; n++) {
          final DateTime d = DateTime(2027, 2, n);
          expect(
            m[d]!.block,
            d.weekday == DateTime.sunday
                ? FreeHoursDayBlock.dayOff
                : FreeHoursDayBlock.none,
            reason: '$d',
          );
        }
        expect(limited.bookableRefusals, 1);
      },
    );

    test(
      'a code-less 400 for a NEAR month is a real error, not "too far"',
      () async {
        repo.failWith = const ValidationFailure(
          fieldErrors: <String, String>{},
        );
        await expectLater(
          month(DateTime(2026, 12)),
          throwsA(isA<ValidationFailure>()),
        );
      },
    );

    test('a ValidationFailure with another code, or any other failure, from '
        'bookable-days stays visible', () async {
      repo.failWith = const ValidationFailure(
        fieldErrors: <String, String>{},
        code: 'SOMETHING_ELSE',
      );
      await expectLater(
        month(DateTime(2026, 12)),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test(
      'freeHoursDayTimes of a day past the 60-day staging window is empty',
      () async {
        repo = _WindowLimitedRepo(limit: DateTime(2027, 2, 4));
        final ProviderContainer c = makeTestContainer(
          overrides: <Object>[
            authProvider.overrideWith(
              () => FixedRoleAuth(UserRole.independentMaster),
            ),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 6, 6)),
            freeHoursRepositoryProvider.overrideWithValue(repo),
            freeHoursSourceProvider.overrideWith(
              (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
            ),
          ],
        );
        final DateTime day = DateTime(2027, 2, 15);
        c.listen(freeHoursDayTimesProvider(day), (_, _) {});
        expect(await c.read(freeHoursDayTimesProvider(day).future), isEmpty);
      },
    );

    group('freeHoursDayTimes', () {
      Future<List<String>> times(DateTime day) async {
        final ProviderContainer c = makeTestContainer(
          overrides: <Object>[
            authProvider.overrideWith(
              () => FixedRoleAuth(UserRole.independentMaster),
            ),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 6, 6)),
            freeHoursRepositoryProvider.overrideWithValue(repo),
            freeHoursSourceProvider.overrideWith(
              (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
            ),
          ],
        );
        c.listen(freeHoursDayTimesProvider(day), (_, _) {});
        return c.read(freeHoursDayTimesProvider(day).future);
      }

      test('the 730th day still asks the link; the 731st does not', () async {
        repo.dayTimes[DateTime(2028, 12, 5)] = <String>['10:00'];
        expect(await times(DateTime(2028, 12, 5)), <String>['10:00']);
        expect(repo.timesCalls, <DateTime>[DateTime(2028, 12, 5)]);

        expect(await times(DateTime(2028, 12, 6)), isEmpty);
        expect(repo.timesCalls.length, 1, reason: 'no call past the horizon');
      });

      test('a per-day 400 "too far" (the mapper\'s ValidationFailure, no '
          'code) is no times, not an error', () async {
        repo.failWith = const ValidationFailure(
          fieldErrors: <String, String>{},
        );
        expect(await times(DateTime(2027, 6, 5)), isEmpty);
      });

      test('a 400 for a NEAR day is a real error, not "too far"', () async {
        repo.failWith = const ValidationFailure(
          fieldErrors: <String, String>{},
        );
        await expectLater(
          times(DateTime(2026, 12, 8)),
          throwsA(isA<ValidationFailure>()),
        );
      });

      test('the backend\'s too-far code (when it sends one) wins at any '
          'distance; another code is an error', () async {
        repo.failWith = const ValidationFailure(
          fieldErrors: <String, String>{},
          code: kDateTooFarCode,
        );
        expect(await times(DateTime(2026, 12, 8)), isEmpty);
        repo.failWith = const ValidationFailure(
          fieldErrors: <String, String>{},
          code: 'SOMETHING_ELSE',
        );
        await expectLater(
          times(DateTime(2027, 6, 5)),
          throwsA(isA<ValidationFailure>()),
        );
      });

      test('any other failure is still an error', () async {
        repo.failWith = const ServerFailure(statusCode: 500);
        await expectLater(
          times(DateTime(2027, 6, 5)),
          throwsA(isA<ServerFailure>()),
        );
      });
    });
  });

  // ── phase 610 — salon masters ────────────────────────────────────────────
  group('salon scope (phase 610)', () {
    const ScheduleScope anna = ScheduleScope.salonMaster(
      salonId: 'salon-1',
      masterId: 'master-anna',
    );
    const ScheduleScope bella = ScheduleScope.salonMaster(
      salonId: 'salon-1',
      masterId: 'master-bella',
    );
    const BookingLink salonLink = BookingLink(
      kind: BookingLinkKind.salon,
      slug: 'studio-kyiv-ab12',
      url: 'https://beautica.app/book/s/studio-kyiv-ab12',
      displayName: 'Studio',
      salonId: 'salon-1',
      bookable: true,
    );

    late FakeFreeHoursRepository repo;

    setUp(() {
      repo = FakeFreeHoursRepository()
        ..salonMastersAnswer = <String, FreeHoursSalonMaster>{
          'master-anna': const FreeHoursSalonMaster(
            masterId: 'master-anna',
            name: 'Анна Мельник',
            serviceId: 'ms-anna-short',
          ),
          'master-bella': const FreeHoursSalonMaster(
            masterId: 'master-bella',
            name: 'Белла Іванюк',
            serviceId: 'ms-bella-short',
          ),
        };
      _schedule = <EffectiveDay>[];
    });

    ProviderContainer container({
      UserRole role = UserRole.salonOwner,
      BookingLinks? links,
      List<Object> extra = const <Object>[],
    }) => makeTestContainer(
      overrides: <Object>[
        authProvider.overrideWith(() => FixedRoleAuth(role)),
        bookingLinksProvider.overrideWith(
          (Ref ref) async => links ?? _links(<BookingLink>[salonLink]),
        ),
        freeHoursRepositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 6)),
        ownScheduleScopeProvider.overrideWithValue(
          const ScheduleScope.own(masterId: ''),
        ),
        effectiveScheduleProvider.overrideWith2((_) => _Days()),
        ...extra,
      ],
    );

    Future<bool> visible(
      ScheduleScope scope, {
      UserRole role = UserRole.salonOwner,
      BookingLinks? links,
    }) async {
      final ProviderContainer c = container(role: role, links: links);
      c.listen(freeHoursEntryVisibleProvider(scope: scope), (_, _) {});
      await c.read(authProvider.future);
      await c.read(bookingLinksProvider.future);
      // The salon page read resolves in a microtask or two.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      return c.read(freeHoursEntryVisibleProvider(scope: scope));
    }

    group('entry visibility', () {
      test('SALON_OWNER and SALON_ADMIN on a listed master → shown', () async {
        expect(await visible(anna), isTrue);
        expect(await visible(anna, role: UserRole.salonAdmin), isTrue);
      });

      test('SALON_MASTER / CLIENT / INDEPENDENT_MASTER → never', () async {
        expect(await visible(anna, role: UserRole.salonMaster), isFalse);
        expect(await visible(anna, role: UserRole.client), isFalse);
        expect(await visible(anna, role: UserRole.independentMaster), isFalse);
      });

      test('the share switch off hides it', () async {
        expect(
          await visible(
            anna,
            links: _links(<BookingLink>[salonLink], enabled: false),
          ),
          isFalse,
        );
      });

      test("another salon's link is ignored", () async {
        expect(
          await visible(
            anna,
            links: _links(<BookingLink>[
              salonLink.copyWith(salonId: 'salon-2'),
            ]),
          ),
          isFalse,
        );
      });

      test('a revoked or unbookable salon link hides it', () async {
        expect(
          await visible(
            anna,
            links: _links(<BookingLink>[
              salonLink.copyWith(status: BookingLinkStatus.revoked),
            ]),
          ),
          isFalse,
        );
        expect(
          await visible(
            anna,
            links: _links(<BookingLink>[salonLink.copyWith(bookable: false)]),
          ),
          isFalse,
        );
      });

      test('a master the salon page does not list hides it', () async {
        expect(
          await visible(
            const ScheduleScope.salonMaster(
              salonId: 'salon-1',
              masterId: 'master-unlisted',
            ),
          ),
          isFalse,
        );
      });

      test('the master link alone never shows a salon scope', () async {
        expect(
          await visible(anna, links: _links(<BookingLink>[_master])),
          isFalse,
        );
      });

      test('the salon page is read once per session, not per resume', () async {
        final ProviderContainer c = container();
        await c.read(authProvider.future);
        await c.read(bookingLinksProvider.future);
        for (int i = 0; i < 3; i++) {
          final ProviderSubscription<bool> sub = c.listen(
            freeHoursEntryVisibleProvider(scope: anna),
            (_, _) {},
          );
          await Future<void>.delayed(Duration.zero);
          sub.close();
        }
        expect(repo.salonMastersCalls, 1);
      });
    });

    group('salon masters cache (GST-91)', () {
      const FreeHoursSalonMaster bellaRow = FreeHoursSalonMaster(
        masterId: 'master-bella',
        name: 'Белла Іванюк',
        serviceId: 'ms-bella-short',
      );

      Future<ProviderContainer> primed() async {
        repo.salonMastersAnswer = <String, FreeHoursSalonMaster>{};
        final ProviderContainer c = container();
        c.listen(freeHoursEntryVisibleProvider(scope: bella), (_, _) {});
        await c.read(authProvider.future);
        await c.read(bookingLinksProvider.future);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(freeHoursEntryVisibleProvider(scope: bella)), isFalse);
        repo.salonMastersAnswer = <String, FreeHoursSalonMaster>{
          'master-bella': bellaRow,
        };
        return c;
      }

      test('a master made bookable later appears after the masters list is '
          'invalidated', () async {
        final ProviderContainer c = await primed();
        c.invalidate(freeHoursSalonMastersProvider);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(freeHoursEntryVisibleProvider(scope: bella)), isTrue);
        expect(repo.salonMastersCalls, 2);
      });
    });

    test('GST-91: the cached masters list expires after '
        'bookingLinksCacheTtl once unlistened', () {
      fakeAsync((FakeAsync async) {
        const String slug = 'studio-kyiv-ab12';
        repo.salonMastersAnswer = <String, FreeHoursSalonMaster>{};
        final ProviderContainer c = container();
        ProviderSubscription<AsyncValue<Map<String, FreeHoursSalonMaster>>>
        sub = c.listen(freeHoursSalonMastersProvider(slug), (_, _) {});
        // The auth identity settles first (one rebuild); count from there.
        async.elapse(const Duration(seconds: 1));
        final int settled = repo.salonMastersCalls;
        sub.close();
        async.elapse(const Duration(seconds: 1));
        repo.salonMastersAnswer = <String, FreeHoursSalonMaster>{
          'master-bella': const FreeHoursSalonMaster(
            masterId: 'master-bella',
            name: 'Белла Іванюк',
            serviceId: 'ms-bella-short',
          ),
        };
        async.elapse(bookingLinksCacheTtl - const Duration(seconds: 10));
        sub = c.listen(freeHoursSalonMastersProvider(slug), (_, _) {});
        async.elapse(const Duration(seconds: 1));
        expect(repo.salonMastersCalls, settled, reason: 'pinned inside TTL');
        sub.close();
        async.elapse(bookingLinksCacheTtl + const Duration(seconds: 1));
        sub = c.listen(freeHoursSalonMastersProvider(slug), (_, _) {});
        async.elapse(const Duration(seconds: 1));
        expect(
          repo.salonMastersCalls,
          settled + 1,
          reason: 'TTL closed the pin',
        );
        expect(
          sub.read().value?.containsKey('master-bella'),
          isTrue,
          reason: 'the re-read lists the master made bookable meanwhile',
        );
        sub.close();
        async.elapse(bookingLinksCacheTtl + const Duration(seconds: 1));
      });
    });

    group('entry visibility guards (M610 audit)', () {
      test('SALON_MASTER and a non-salon scope never read the links', () async {
        int getMineCalls = 0;
        ProviderContainer build(UserRole role) => makeTestContainer(
          overrides: <Object>[
            authProvider.overrideWith(() => FixedRoleAuth(role)),
            bookingLinksProvider.overrideWith((Ref ref) async {
              getMineCalls++;
              return _links(<BookingLink>[salonLink]);
            }),
            freeHoursRepositoryProvider.overrideWithValue(repo),
          ],
        );

        final ProviderContainer master = build(UserRole.salonMaster);
        await master.read(authProvider.future);
        master.listen(freeHoursEntryVisibleProvider(scope: anna), (_, _) {});
        await Future<void>.delayed(Duration.zero);
        expect(
          master.read(freeHoursEntryVisibleProvider(scope: anna)),
          isFalse,
        );

        final ProviderContainer owner = build(UserRole.salonOwner);
        await owner.read(authProvider.future);
        const ScheduleScope own = ScheduleScope.own(masterId: 'm');
        owner.listen(freeHoursEntryVisibleProvider(scope: own), (_, _) {});
        await Future<void>.delayed(Duration.zero);
        expect(owner.read(freeHoursEntryVisibleProvider(scope: own)), isFalse);

        expect(getMineCalls, 0);
        expect(repo.salonMastersCalls, 0);
      });

      test('a failed salon page read retries on the next watch', () async {
        final ProviderContainer c = container();
        await c.read(authProvider.future);
        await c.read(bookingLinksProvider.future);
        repo.failWith = Exception('boom');
        ProviderSubscription<bool> sub = c.listen(
          freeHoursEntryVisibleProvider(scope: anna),
          (_, _) {},
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(freeHoursEntryVisibleProvider(scope: anna)), isFalse);
        sub.close();
        await Future<void>.delayed(const Duration(milliseconds: 10));

        repo.failWith = null;
        sub = c.listen(freeHoursEntryVisibleProvider(scope: anna), (_, _) {});
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(c.read(freeHoursEntryVisibleProvider(scope: anna)), isTrue);
        expect(repo.salonMastersCalls, 2);
      });
    });

    group('source', () {
      test(
        'the salon link + THIS master\'s shortest service and name',
        () async {
          final ProviderContainer c = container();
          await c.read(authProvider.future);
          final FreeHoursSource a = await c.read(
            freeHoursSourceProvider(scope: anna).future,
          );
          expect(a.kind, FreeHoursSourceKind.salon);
          expect(a.slug, 'studio-kyiv-ab12');
          expect(a.url, 'https://beautica.app/book/s/studio-kyiv-ab12');
          expect(a.serviceId, 'ms-anna-short');
          expect(a.masterId, 'master-anna');
          expect(a.masterName, 'Анна Мельник');
        },
      );

      test(
        'a second master never reuses the first one\'s service id',
        () async {
          final ProviderContainer c = container();
          await c.read(authProvider.future);
          await c.read(freeHoursSourceProvider(scope: anna).future);
          final FreeHoursSource b = await c.read(
            freeHoursSourceProvider(scope: bella).future,
          );
          expect(b.serviceId, 'ms-bella-short');
          expect(b.masterName, 'Белла Іванюк');
        },
      );

      test('no salon link → UnknownFailure', () async {
        final ProviderContainer c = container(
          links: _links(<BookingLink>[_master]),
        );
        await c.read(authProvider.future);
        await expectLater(
          c.read(freeHoursSourceProvider(scope: anna).future),
          throwsA(isA<UnknownFailure>()),
        );
      });

      test('a master missing from the salon page → UnknownFailure', () async {
        final ProviderContainer c = container();
        await c.read(authProvider.future);
        await expectLater(
          c.read(
            freeHoursSourceProvider(
              scope: const ScheduleScope.salonMaster(
                salonId: 'salon-1',
                masterId: 'nobody',
              ),
            ).future,
          ),
          throwsA(isA<UnknownFailure>()),
        );
      });

      test('the independent source stays the master link', () async {
        final ProviderContainer c = container(
          role: UserRole.independentMaster,
          links: _links(<BookingLink>[_master]),
        );
        await c.read(authProvider.future);
        final FreeHoursSource s = await c.read(
          freeHoursSourceProvider().future,
        );
        expect(s.kind, FreeHoursSourceKind.master);
        expect(s.masterName, isNull);
        expect(s.masterId, isNull);
        expect(repo.salonMastersCalls, 0);
      });
    });

    test(
      'day times come from the salon route with the master\'s service',
      () async {
        repo.salonDayTimes = <DateTime, List<String>>{
          DateTime(2026, 12, 8): <String>['10:00', '10:30'],
        };
        final ProviderContainer c = container();
        await c.read(authProvider.future);
        c.listen(
          freeHoursDayTimesProvider(DateTime(2026, 12, 8), scope: anna),
          (_, _) {},
        );
        final List<String> t = await c.read(
          freeHoursDayTimesProvider(DateTime(2026, 12, 8), scope: anna).future,
        );
        expect(t, <String>['10:00', '10:30']);
        expect(repo.salonTimesCalls.single.masterId, 'master-anna');
        expect(repo.salonTimesCalls.single.serviceId, 'ms-anna-short');
        expect(repo.timesCalls, isEmpty);
      },
    );

    test('calendar: working days from the page data, bookable from the salon '
        'route', () async {
      repo.salonBookable = <DateTime>{DateTime(2026, 12, 7)};
      _schedule = <EffectiveDay>[
        _working(DateTime(2026, 12, 7)),
        _off(DateTime(2026, 12, 6)),
      ];
      final ProviderContainer c = container();
      await c.read(authProvider.future);
      c.listen(freeHoursCalendarProvider(scope: anna), (_, _) {});
      final FreeHoursCalendar cal = await c.read(
        freeHoursCalendarProvider(scope: anna).future,
      );
      expect(cal.infoFor(DateTime(2026, 12, 7)).block, FreeHoursDayBlock.none);
      expect(
        cal.infoFor(DateTime(2026, 12, 6)).block,
        FreeHoursDayBlock.dayOff,
      );
      expect(repo.salonBookableCalls.single.masterId, 'master-anna');
      expect(repo.bookableCalls, isEmpty);
    });

    test('booking digits come from the salon board narrowed to the master, '
        'never /bookings/me', () async {
      final _SalonBookingsRepo salonRepo = _SalonBookingsRepo(<Booking>[
        _booking('a', DateTime.utc(2026, 12, 7, 8), BookingStatus.confirmed),
        _booking('b', DateTime.utc(2026, 12, 7, 9), BookingStatus.confirmed),
      ]);
      final ProviderContainer c = container(
        extra: <Object>[bookingRepositoryProvider.overrideWithValue(salonRepo)],
      );
      await c.read(authProvider.future);
      final DateTime month = DateTime(2026, 12);
      c.listen(
        freeHoursMonthBookingCountsProvider(month, scope: anna),
        (_, _) {},
      );
      final Map<DateTime, int> counts = await c.read(
        freeHoursMonthBookingCountsProvider(month, scope: anna).future,
      );
      expect(counts[DateTime(2026, 12, 7)], 2);
      expect(salonRepo.calls.single.salonId, 'salon-1');
      expect(salonRepo.calls.single.masterId, 'master-anna');
    });

    test('an unresolved master id reads no digits', () async {
      final _SalonBookingsRepo salonRepo = _SalonBookingsRepo(<Booking>[]);
      final ProviderContainer c = container(
        extra: <Object>[bookingRepositoryProvider.overrideWithValue(salonRepo)],
      );
      await c.read(authProvider.future);
      const ScheduleScope none = ScheduleScope.salonMaster(
        salonId: 'salon-1',
        masterId: '',
      );
      c.listen(
        freeHoursMonthBookingCountsProvider(DateTime(2026, 12), scope: none),
        (_, _) {},
      );
      final Map<DateTime, int> counts = await c.read(
        freeHoursMonthBookingCountsProvider(
          DateTime(2026, 12),
          scope: none,
        ).future,
      );
      expect(counts, isEmpty);
      expect(salonRepo.calls, isEmpty);
    });
  });
}
