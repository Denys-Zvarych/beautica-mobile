// Phase 246 — unit suite for [MasterCreateBookingNotifier] (the master
// «Новий запис» wizard's submit-state notifier).
//
// Mirrors `master_archive_notifier_test.dart`'s isolation discipline: a
// fresh [ProviderContainer] per test with a mocktail-backed [BookingRepository]
// override, disposed via addTearDown, and `retry: beauticaProviderRetry` (the
// real app-wide retry predicate) rather than Riverpod's own default backoff.
//
// This suite pins:
//   * double-submit is a NO-OP while the first call is still in flight —
//     asserted by mocktail CALL COUNT (`.called(1)`), not merely "no
//     exception was thrown" (a locked test-quality requirement — see the
//     phase doc's Test Cases section).
//   * success invalidates `bookingsDayProvider` — proven by observing a REAL
//     second fetch on an already-live family member, not by inspecting
//     private notifier state.
//   * the mapped [Failure] surfaces on [AsyncError] via an ASYNC throw
//     (`thenAnswer((_) async => throw ...)`), never a sync `thenThrow` — the
//     locked "sync thenThrow can defang an assertion" gotcha this repo's
//     other suites already avoid.

import 'dart:async';

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/features/booking/application/bookings_day_notifier.dart';
import 'package:beautica_mobile/features/booking/application/master_create_booking_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booked_days_notifier.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_query.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:beautica_mobile/features/salon/application/salon_shell_provider.dart';
import 'package:beautica_mobile/shared/widgets/salon_bottom_nav.dart'
    show kSalonBookingsNavTab;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockBookingRepository extends Mock implements BookingRepository {}

/// A minimal enriched [Appointment] fixture (Phase 252 — the endpoint's
/// response widened from a lean `Booking` to the full visit) —
/// [MasterCreateBookingNotifier] never reads any field off the result (submit
/// state is `void`), so only the shape needs to satisfy the return type.
Appointment _appointmentFixture() => Appointment(
  id: 'appt-1',
  status: BookingStatus.confirmed,
  masterId: 'master-1',
  masterFirstName: 'Марія',
  masterLastName: 'Іванюк',
  masterType: 'INDEPENDENT_MASTER',
  startAt: DateTime.utc(2000, 1, 1, 11),
  endAt: DateTime.utc(2000, 1, 1, 12),
  totalDurationMinutes: 60,
  totalPrice: 500,
  items: <AppointmentItem>[
    AppointmentItem(
      bookingId: 'booking-1',
      masterServiceId: 'service-1',
      serviceName: 'Манікюр',
      startAt: DateTime.utc(2000, 1, 1, 11),
      endAt: DateTime.utc(2000, 1, 1, 12),
      durationMinutes: 60,
      price: 500,
    ),
  ],
);

final CreateMasterBookingRequest _request = CreateMasterBookingRequest(
  masterServiceIds: <String>['service-1'],
  startsAt: DateTime.utc(2000, 1, 1, 11),
  guest: const WalkInGuest(
    name: 'Іван',
    surname: 'Петренко',
    phone: '+380501234567',
  ),
);

final BookingsDayQuery _dayQuery = BookingsDayQuery.of(
  day: DateTime.utc(2000, 1, 1),
);

PageResponse<Booking> _emptyDayPage() => const PageResponse<Booking>(
  items: <Booking>[],
  page: 0,
  totalPages: 1,
  totalElements: 0,
);

/// Stubs [repo.getMyBookings] (what [BookingsDayNotifier.build] calls) so a
/// live `bookingsDayProvider(_dayQuery)` member can build without throwing —
/// mirrors `bookings_day_rebuild_isolation_test.dart`'s setup. Returns a
/// fresh empty page every call so a SECOND call (the post-invalidate
/// refetch) is just as well-formed as the first.
void _stubDayFetch(_MockBookingRepository repo) {
  when(
    () => repo.getMyBookings(
      statuses: any(named: 'statuses'),
      page: any(named: 'page'),
      size: any(named: 'size'),
      sort: any(named: 'sort'),
      serviceIds: any(named: 'serviceIds'),
      from: any(named: 'from'),
      to: any(named: 'to'),
      partition: any(named: 'partition'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).thenAnswer((_) async => _emptyDayPage());
}

ProviderContainer _container(_MockBookingRepository repo) {
  final ProviderContainer c = ProviderContainer(
    retry: beauticaProviderRetry,
    // ignore: avoid_dynamic_calls
    overrides: <Object>[
      bookingRepositoryProvider.overrideWithValue(repo),
    ].cast(),
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  // Phase 780 (D9) — the confirm page is closed (app link, sign-out, system
  // back in the salon wizard) while the request runs.
  for (final bool fails in <bool>[false, true]) {
    test('submit(): page closed during the request, then '
        '${fails ? 'a failure: no refresh, no error' : 'success: the kept day list and the dots load again'}; '
        'the provider lives until the answer', () async {
      final _MockBookingRepository closedRepo = _MockBookingRepository();
      _stubDayFetch(closedRepo);
      final Completer<Appointment> gate = Completer<Appointment>();
      when(
        () => closedRepo.createMasterBooking(any(), any()),
      ).thenAnswer((_) => gate.future);
      int dayFetches() => verify(
        () => closedRepo.getMyBookings(
          statuses: any(named: 'statuses'),
          page: any(named: 'page'),
          size: any(named: 'size'),
          sort: any(named: 'sort'),
          serviceIds: any(named: 'serviceIds'),
          from: any(named: 'from'),
          to: any(named: 'to'),
          partition: any(named: 'partition'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).callCount;

      int dotFetches = 0;
      final ProviderContainer c = ProviderContainer(
        retry: beauticaProviderRetry,
        // ignore: avoid_dynamic_calls
        overrides: <Object>[
          bookingRepositoryProvider.overrideWithValue(closedRepo),
          bookedDaysProvider.overrideWith((ref) async {
            dotFetches++;
            return <DateTime>{};
          }),
        ].cast(),
      );
      addTearDown(c.dispose);
      addTearDown(c.listen(bookedDaysProvider, (_, _) {}).close);
      await c.read(bookedDaysProvider.future);

      // Visited once, then left: kept alive, not watched.
      final ProviderSubscription<AsyncValue<BookingsDayState>> day = c.listen(
        bookingsDayProvider(_dayQuery),
        (_, _) {},
      );
      await c.read(bookingsDayProvider(_dayQuery).future);
      day.close();
      await c.pump();
      expect(dayFetches(), 1);

      final ProviderSubscription<AsyncValue<void>> page = c.listen(
        masterCreateBookingProvider,
        (_, _) {},
      );
      await c.read(masterCreateBookingProvider.future);
      final Future<Appointment?> result = c
          .read(masterCreateBookingProvider.notifier)
          .submit(masterId: 'master-1', request: _request);
      page.close();
      await c.pump();
      expect(c.exists(masterCreateBookingProvider), isTrue);

      final Appointment fixture = _appointmentFixture();
      if (fails) {
        gate.completeError(const ConflictFailure());
        expect(await result, isNull);
      } else {
        gate.complete(fixture);
        expect(await result, same(fixture));
      }
      await c.pump();
      expect(c.exists(masterCreateBookingProvider), isFalse);
      await c.read(bookedDaysProvider.future);

      expect(dotFetches, fails ? 1 : 2);
      if (fails) {
        verifyNever(
          () => closedRepo.getMyBookings(
            statuses: any(named: 'statuses'),
            page: any(named: 'page'),
            size: any(named: 'size'),
            sort: any(named: 'sort'),
            serviceIds: any(named: 'serviceIds'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            partition: any(named: 'partition'),
            cancelToken: any(named: 'cancelToken'),
          ),
        );
      } else {
        expect(dayFetches(), 1, reason: 'one more: the kept day');
      }
    });
  }

  setUpAll(() {
    registerFallbackValue(<BookingStatus>{});
    registerFallbackValue(_request);
  });

  late _MockBookingRepository repo;
  late ProviderContainer container;

  setUp(() {
    repo = _MockBookingRepository();
    container = _container(repo);
  });

  // The OTHER half of `invalidateBookingViewsAfterBookingCreated`'s fan-out
  // (2026-08-20). `bookedDaysProvider` is a filter-independent `keepAlive()`
  // SINGLETON with a THIRTY-MINUTE TTL, so it is not a member of the
  // `bookingsDayProvider` family the test below covers and nothing else drops
  // it. Without this invalidation the day the master had just booked carried
  // no rail/month dot for up to half an hour — a brand-new booking on a day
  // that had none is precisely a change to a booking's EXISTENCE, which is the
  // condition `booked_days_notifier.dart`'s header names as requiring an
  // explicit invalidation.
  //
  // Asserted by REFETCH COUNT: `ref.invalidate` reloads seamlessly and retains
  // the previous `.value`, so no value-shape assertion could ever fail here.
  test('submit(): a successful create also invalidates bookedDaysProvider — '
      'the rail/month dot for the newly-booked day', () async {
    _stubDayFetch(repo);
    when(
      () => repo.createMasterBooking(any(), any()),
    ).thenAnswer((_) async => _appointmentFixture());

    int bookedDaysFetches = 0;
    final ProviderContainer c = ProviderContainer(
      retry: beauticaProviderRetry,
      // ignore: avoid_dynamic_calls
      overrides: <Object>[
        bookingRepositoryProvider.overrideWithValue(repo),
        // Overridden rather than real: the production provider parks its own
        // 30-minute keepAlive `Timer`, and a counting closure is the only way
        // to observe a seamless invalidate at all.
        bookedDaysProvider.overrideWith((ref) async {
          bookedDaysFetches++;
          return <DateTime>{};
        }),
      ].cast(),
    );
    addTearDown(c.dispose);

    // A LIVE subscription — invalidating a provider with no active listener
    // DROPS it instead of refetching, which would make this unobservable.
    final ProviderSubscription<AsyncValue<Set<DateTime>>> sub = c.listen(
      bookedDaysProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(sub.close);
    await c.read(bookedDaysProvider.future);
    expect(bookedDaysFetches, 1, reason: 'sanity: one fetch for the watcher');

    await c.read(masterCreateBookingProvider.future);
    await c
        .read(masterCreateBookingProvider.notifier)
        .submit(masterId: 'master-1', request: _request);

    await c.read(bookedDaysProvider.future);
    expect(
      bookedDaysFetches,
      2,
      reason:
          'the dot set must be dropped alongside the day list — it is a '
          '30-minute-TTL singleton that nothing else here invalidates',
    );
  });

  test('submit(): happy path calls createMasterBooking with the exact args, '
      'ends AsyncData, and invalidates bookingsDayProvider (a second live '
      'fetch actually happens)', () async {
    _stubDayFetch(repo);
    when(
      () => repo.createMasterBooking(any(), any()),
    ).thenAnswer((_) async => _appointmentFixture());

    // Instantiate + subscribe to a LIVE bookingsDayProvider member BEFORE
    // submit — invalidating a family with no active listener is a
    // documented no-op (see `booking_calendar_invalidation.dart`'s header),
    // so this is what makes the second fetch observable at all.
    final List<AsyncValue<BookingsDayState>> emissions =
        <AsyncValue<BookingsDayState>>[];
    container.listen<AsyncValue<BookingsDayState>>(
      bookingsDayProvider(_dayQuery),
      (_, AsyncValue<BookingsDayState> next) => emissions.add(next),
      fireImmediately: true,
    );
    await container.read(bookingsDayProvider(_dayQuery).future);

    // Let the notifier's own idle `build()` settle first — otherwise its
    // still-pending initial AsyncLoading trips the `state.isLoading`
    // double-submit guard on this very first call.
    await container.read(masterCreateBookingProvider.future);

    await container
        .read(masterCreateBookingProvider.notifier)
        .submit(masterId: 'master-1', request: _request);

    final AsyncValue<void> state = container.read(masterCreateBookingProvider);
    expect(state.hasError, isFalse);
    expect(state.isLoading, isFalse);
    expect(state, isA<AsyncData<void>>());

    verify(() => repo.createMasterBooking('master-1', _request)).called(1);

    // The invalidated member rebuilds and re-fetches — a second
    // getMyBookings call, and a fresh AsyncLoading→AsyncData cycle on the
    // already-live listener.
    await container.read(bookingsDayProvider(_dayQuery).future);
    verify(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        page: any(named: 'page'),
        size: any(named: 'size'),
        sort: any(named: 'sort'),
        serviceIds: any(named: 'serviceIds'),
        from: any(named: 'from'),
        to: any(named: 'to'),
        partition: any(named: 'partition'),
        cancelToken: any(named: 'cancelToken'),
      ),
    ).called(2);
    expect(
      emissions.any((AsyncValue<BookingsDayState> e) => e.isLoading),
      isTrue,
      reason:
          'the invalidated member must have gone through a fresh '
          'AsyncLoading — proof this was a REAL rebuild, not the retained '
          'previous value read again',
    );
  });

  // PHASE 256 — submit() now RETURNS the created Appointment (see the
  // notifier file's own "PHASE 256" doc section for why `state` itself stays
  // `void`). Pinned separately from the happy-path test above: that test
  // never inspects the return value, only `state`.
  test('submit(): returns the SERVER Appointment on success, and null on both '
      'the double-submit no-op and a mapped Failure', () async {
    _stubDayFetch(repo);
    final Appointment fixture = _appointmentFixture();
    when(
      () => repo.createMasterBooking(any(), any()),
    ).thenAnswer((_) async => fixture);

    await container.read(masterCreateBookingProvider.future);
    final Appointment? created = await container
        .read(masterCreateBookingProvider.notifier)
        .submit(masterId: 'master-1', request: _request);
    expect(created, same(fixture));

    // A second call — this time on a rejecting repo, via a FRESH
    // container/notifier so it is not still gated by the first call's own
    // AsyncLoading window.
    final _MockBookingRepository failingRepo = _MockBookingRepository();
    _stubDayFetch(failingRepo);
    when(
      () => failingRepo.createMasterBooking(any(), any()),
    ).thenAnswer((_) async => throw const ConflictFailure());
    final ProviderContainer failingContainer = _container(failingRepo);
    await failingContainer.read(masterCreateBookingProvider.future);
    final Appointment? onFailure = await failingContainer
        .read(masterCreateBookingProvider.notifier)
        .submit(masterId: 'master-1', request: _request);
    expect(onFailure, isNull);
  });

  test(
    'submit(): a second call while the first is still in flight is a NO-OP '
    '— the repository is called exactly ONCE, not merely "no exception"',
    () async {
      final completer = Completer<Appointment>();
      when(
        () => repo.createMasterBooking(any(), any()),
      ).thenAnswer((_) => completer.future);

      // Let the notifier's own idle `build()` settle first — see the happy-
      // path test's identical note.
      await container.read(masterCreateBookingProvider.future);
      final notifier = container.read(masterCreateBookingProvider.notifier);

      // Fire both without awaiting the first — the guard must trip
      // SYNCHRONOUSLY (state is written to AsyncLoading before any `await`),
      // so the second call sees it immediately, before the event loop gets a
      // chance to interleave anything else.
      final Future<Appointment?> first = notifier.submit(
        masterId: 'master-1',
        request: _request,
      );
      final Future<Appointment?> second = notifier.submit(
        masterId: 'master-1',
        request: _request,
      );

      completer.complete(_appointmentFixture());
      final Appointment? firstResult = await first;
      final Appointment? secondResult = await second;

      expect(firstResult, isNotNull, reason: 'the real call succeeded');
      expect(
        secondResult,
        isNull,
        reason:
            'PHASE 256 — the no-op call returns null, never the '
            "in-flight call's eventual result",
      );

      verify(() => repo.createMasterBooking(any(), any())).called(1);
    },
  );

  test(
    'submit(): a mapped Failure surfaces as AsyncError — stubbed with an '
    'ASYNC throw (thenAnswer(() async => throw ...)), never a sync '
    'thenThrow (locked gotcha: a sync throw can defang the assertion)',
    () async {
      when(() => repo.createMasterBooking(any(), any())).thenAnswer((_) async {
        throw const MasterBookingNotPermittedFailure();
      });

      // Let the notifier's own idle `build()` settle first — see the happy-
      // path test's identical note.
      await container.read(masterCreateBookingProvider.future);
      await container
          .read(masterCreateBookingProvider.notifier)
          .submit(masterId: 'master-1', request: _request);

      final AsyncValue<void> state = container.read(
        masterCreateBookingProvider,
      );
      // mobile-qa Phase 256 audit gap-fill (M12 — `mobile-backlog.md`):
      // `hasError` alone is ALSO satisfied by a mid-retry `AsyncLoading
      // (retrying: true)`, so it cannot on its own pin a TERMINAL error.
      // [MasterBookingNotPermittedFailure] is non-transient
      // (`isTransientFailure` → `false`, `failure_retry_policy_test.dart`),
      // so this particular failure is never retried and the trap cannot
      // concretely bite THIS test — the assertion below is added for
      // consistency with the pattern the rest of this suite (and
      // `master_create_booking_screen_test.dart`) is expected to follow, not
      // because a mutation here is provable against a currently-reachable
      // retrying state.
      expect(state, isA<AsyncError<void>>());
      expect(state.hasError, isTrue);
      expect(state.error, isA<MasterBookingNotPermittedFailure>());
    },
  );

  // ══════════════════════════════════════════════════════════════════════
  // 2026-09-19 (mobile-qa, PASS A) — the `salonId` fan-out arm.
  // ══════════════════════════════════════════════════════════════════════
  //
  // `salonBookedDaysProvider` (`booked_days_notifier.dart:126`) is the SALON
  // twin of the `bookedDaysProvider` singleton the first test in this file
  // covers: same ±180-day sweep, same 30-minute `keepAlive` TTL — but a
  // FAMILY, keyed by salon id. It was never invalidated anywhere in `lib/`,
  // so after a salon walk-in the «Записи» board's day-rail DOT stayed absent
  // for up to half an hour while the day LIST underneath it refreshed
  // normally. Exactly the reported symptom.
  //
  // BOTH walk-in wizards funnel through THIS notifier's `submit`, so the
  // salon id has to ride alongside the request (it is never part of the wire
  // body — `salon_create_booking_screen.dart`'s header) and the
  // independent-master wizard must keep passing nothing.
  //
  // WHY A FAMILY-KEY TEST AND NOT JUST "something got invalidated": the bug
  // class here is a WRONG ARGUMENT. A test that only proves "some member of
  // the family was dropped" passes just as well against
  // `ref.invalidate(salonBookedDaysProvider('whatever'))`. Both members below
  // are live-subscribed and counted independently, so the assertion can tell
  // the right key from a wrong one.
  //
  // Asserted by REFETCH COUNT, like every other invalidation test in this
  // file: `ref.invalidate` reloads seamlessly and retains the previous
  // `.value`, so no value-shape assertion could ever fail here.
  group('submit(): the salonId fan-out arm', () {
    const String kSalonUnderTest = 'salon-1';
    const String kOtherSalon = 'salon-2';

    /// A container in which BOTH day-dot providers are counting overrides and
    /// BOTH named salon members are LIVE — invalidating a member with no
    /// active listener DROPS it instead of refetching, which would make the
    /// distinction this group exists to draw unobservable in either
    /// direction.
    (ProviderContainer, Map<String, int>) countingContainer() {
      final Map<String, int> salonFetches = <String, int>{};
      final ProviderContainer c = ProviderContainer(
        retry: beauticaProviderRetry,
        // ignore: avoid_dynamic_calls
        overrides: <Object>[
          bookingRepositoryProvider.overrideWithValue(repo),
          // Both overridden rather than real, for the reason the first test
          // in this file states: the production bodies park a 30-minute
          // keepAlive `Timer` that `flutter_test` fails on at teardown.
          bookedDaysProvider.overrideWith((ref) async => <DateTime>{}),
          salonBookedDaysProvider.overrideWith((ref, String salonId) async {
            salonFetches[salonId] = (salonFetches[salonId] ?? 0) + 1;
            return <DateTime>{};
          }),
        ].cast(),
      );
      addTearDown(c.dispose);
      // AUDIT LOW-4 (2026-09-20) — the salon walk-in wizard is opened FROM
      // the board, so in production the shell is standing on «Записи» when
      // this fan-out fires. Since the fix,
      // `invalidateBookingViewsAfterBookingCreated` reads that index and
      // DEFERS the board-scoped half for any other tab, so a harness that
      // left `salonShellProvider` at its default 0 would assert the deferred
      // path while claiming to assert the live one. The NOT-selected case has
      // its own group in `booking_calendar_invalidation_test.dart`.
      for (final String id in const <String>[kSalonUnderTest, kOtherSalon]) {
        final ProviderSubscription<AsyncValue<Set<DateTime>>> sub = c.listen(
          salonBookedDaysProvider(id),
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(sub.close);

        final ProviderSubscription<int> shell = c.listen(
          salonShellProvider(id),
          (_, _) {},
        );
        addTearDown(shell.close);
        c.read(salonShellProvider(id).notifier).select(kSalonBookingsNavTab);
      }
      return (c, salonFetches);
    }

    Future<void> settleBoth(ProviderContainer c) async {
      await c.read(salonBookedDaysProvider(kSalonUnderTest).future);
      await c.read(salonBookedDaysProvider(kOtherSalon).future);
    }

    test('a salon walk-in drops THIS salon\'s dot set — and leaves ANOTHER '
        'salon\'s member alone (the family key is load-bearing)', () async {
      _stubDayFetch(repo);
      when(
        () => repo.createMasterBooking(any(), any()),
      ).thenAnswer((_) async => _appointmentFixture());

      final (ProviderContainer c, Map<String, int> fetches) =
          countingContainer();
      await settleBoth(c);
      expect(fetches, <String, int>{
        kSalonUnderTest: 1,
        kOtherSalon: 1,
      }, reason: 'sanity: one fetch per live member before any submit');

      await c.read(masterCreateBookingProvider.future);
      await c
          .read(masterCreateBookingProvider.notifier)
          .submit(
            masterId: 'master-1',
            request: _request,
            salonId: kSalonUnderTest,
          );
      await settleBoth(c);

      expect(
        fetches[kSalonUnderTest],
        2,
        reason:
            'the board the walk-in was created FROM must refetch its dot '
            'set — without it the newly-booked day stays undotted for the '
            'provider\'s full 30-minute keepAlive TTL',
      );
      expect(
        fetches[kOtherSalon],
        1,
        reason:
            'and no OTHER salon\'s member may be dropped: an owner managing '
            'several salons would pay a full ±180-day sweep per board for a '
            'booking that cannot have moved any of their dots',
      );
    });

    test(
      'the INDEPENDENT-master wizard (no salonId) drops NO salon member — '
      'its behaviour is byte-for-byte what it was before the arm existed',
      () async {
        _stubDayFetch(repo);
        when(
          () => repo.createMasterBooking(any(), any()),
        ).thenAnswer((_) async => _appointmentFixture());

        final (ProviderContainer c, Map<String, int> fetches) =
            countingContainer();
        await settleBoth(c);
        expect(fetches, <String, int>{kSalonUnderTest: 1, kOtherSalon: 1});

        await c.read(masterCreateBookingProvider.future);
        await c
            .read(masterCreateBookingProvider.notifier)
            .submit(masterId: 'master-1', request: _request);
        await settleBoth(c);

        expect(
          fetches,
          <String, int>{kSalonUnderTest: 1, kOtherSalon: 1},
          reason:
              '`booking_confirm_screen.dart` has no salon to drop — the null '
              'guard in invalidateBookingViewsAfterBookingCreated is what '
              'keeps this arm inert for the solo flow',
        );
      },
    );
  });
}
