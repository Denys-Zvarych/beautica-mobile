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

class _FailingBookingsRepo implements BookingRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const NetworkFailure();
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
      c.listen(freeHoursEntryVisibleProvider, (_, _) {});
      await c.read(authProvider.future);
      await c.read(bookingLinksProvider.future);
      return c.read(freeHoursEntryVisibleProvider);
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
        c.listen(freeHoursSourceProvider, (_, _) {});
        await c.read(authProvider.future);
        final FreeHoursSource s = await c.read(freeHoursSourceProvider.future);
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
      c.listen(freeHoursSourceProvider, (_, _) {});
      await c.read(authProvider.future);
      await expectLater(
        c.read(freeHoursSourceProvider.future),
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
      await c.read(freeHoursSourceProvider.future);
      expect(repo.shortestCalls, 1);

      // The page closed (auto-dispose) and reopened: no second `info`.
      c.invalidate(freeHoursSourceProvider);
      await c.read(freeHoursSourceProvider.future);
      expect(repo.shortestCalls, 1);

      // Another account must never reuse it.
      auth.switchUser('u2');
      await c.read(freeHoursSourceProvider.future);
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
            (Ref ref) async => kFreeHoursTestSource,
          ),
          ownScheduleScopeProvider.overrideWithValue(
            const ScheduleScope.own(masterId: 'm1'),
          ),
          effectiveScheduleProvider.overrideWith2((_) => _Days()),
          bookingRepositoryProvider.overrideWithValue(_BookingsRepo(bookings)),
        ],
      );
      c.listen(freeHoursCalendarProvider, (_, _) {});
      await c.read(authProvider.future);
      return c.read(freeHoursCalendarProvider.future);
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
      expect(cal.lastDay, DateTime(2027, 1, 3));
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
        expect(cal.lastDay, DateTime(2027, 1, 4));
      },
    );

    test(
      'across the spring DST change the window stays 30 consecutive days',
      () async {
        final FreeHoursCalendar cal = await calendar(
          DateTime.utc(2027, 3, 20, 10),
        );
        expect(cal.today, DateTime(2027, 3, 20));
        expect(cal.lastDay, DateTime(2027, 4, 18));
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
        c.listen(freeHoursBookingCountsProvider, (_, _) {});
        final Map<DateTime, int> counts = await c.read(
          freeHoursBookingCountsProvider.future,
        );
        expect(counts[DateTime(2026, 12, 7)], 2);
        expect(counts[DateTime(2026, 12, 9)], 1);
        expect(counts[DateTime(2026, 12, 10)], 1);
        expect(counts[DateTime(2026, 12, 8)], isNull);
        expect(repoB.calls, 1, reason: 'one range read, not one per week');
      },
    );

    test('a counts failure reads as no counts (decoration only)', () async {
      final ProviderContainer c = makeTestContainer(
        overrides: <Object>[
          authProvider.overrideWith(
            () => FixedRoleAuth(UserRole.independentMaster),
          ),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 6)),
          bookingRepositoryProvider.overrideWithValue(_FailingBookingsRepo()),
        ],
      );
      c.listen(freeHoursBookingCountsProvider, (_, _) {});
      await c.read(authProvider.future);
      expect(await c.read(freeHoursBookingCountsProvider.future), isEmpty);
    });

    test('a day outside the window is never selectable', () async {
      final FreeHoursCalendar cal = await calendar(
        DateTime.utc(2026, 12, 5, 6),
      );
      expect(cal.infoFor(DateTime(2026, 12, 4)).block, FreeHoursDayBlock.past);
      expect(cal.infoFor(DateTime(2027, 2, 1)).selectable, isFalse);
    });
  });
}
