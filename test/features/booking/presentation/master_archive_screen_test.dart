// Phase 231 — widget suite for [MasterArchiveScreen] (the master «Архів»
// page).
//
// Mirrors `master_bookings_filter_wiring_test.dart`'s isolation discipline —
// a real `GoRouter`, a mocktail [BookingRepository], `_NoOpScreenProtection`,
// and `masterServiceCatalogProvider` overridden directly (no real Dio
// reachable from this tree). Covers:
//   * all 4 async states (loading / data / error / empty — both true-empty
//     and filter-empty);
//   * the default request sends BOTH `partition: HISTORY` and the legacy
//     status set (end-to-end through the real screen, not just the
//     notifier);
//   * the reused `BookingsFilterSheet`'s «Заплановано» row, applied with NO
//     new UI, narrows the visible list to exactly the `awaitingClosure` rows
//     (fixture carries a non-awaiting row too, so the assertion is not
//     vacuous);
//   * the «Виконано» CTA renders ONLY on `awaitingClosure` rows, opens the
//     SAME `CompleteBookingDialog`, and on confirm calls
//     `BookingRepository.completeBooking` with the tapped row's id;
//   * RE-ENTRANCY: a second tap fired while the WRITE is still pending
//     (dialog already dismissed) does not open a second dialog or fire a
//     second write — see that test's own note on why the dialog-open window
//     itself is not independently reachable via a real tap in this layout;
//   * the header back arrow pops the route (go_router `context.pop`, no
//     `Navigator`).
//
// `booking.appointmentId` is `null` on every fixture in this file — the
// appointment-child branch (`AppointmentRepository.completeAppointmentService`
// — the PER-SERVICE endpoint) mirrors `booking_detail_screen.dart`'s own identical
// branch verbatim and is not re-proven here.

import '../../../helpers/back_router.dart';
import 'dart:async';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/booking/application/booking_detail_notifier.dart';
import 'package:beautica_mobile/features/booking/application/booking_viewer_role.dart';
import 'package:beautica_mobile/features/booking/application/bookings_day_notifier.dart';
import 'package:beautica_mobile/features/booking/application/client_review_signal_provider.dart';
import 'package:beautica_mobile/features/booking/application/master_archive_notifier.dart';
import 'package:beautica_mobile/features/booking/application/pending_booking_actions_count.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/data/client_review_repository.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_partition.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_query.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart';
import 'package:beautica_mobile/features/booking/domain/master_archive_query.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/leave_client_feedback_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/master_archive_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/bookings_filter_sheet.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/pump_app.dart';
import '../../../helpers/velvet_snack_matchers.dart';

/// Phase 332 — the signed-in identity every test in this file assumes: an
/// `INDEPENDENT_MASTER` looking at their own «Архів».
///
/// [MasterArchiveScreen] now reads `bookingTransitionsEnabledProvider`, which
/// derives the «Виконано» close affordance from the SESSION through the STRICT
/// settled selector. Without an authenticated session that provider correctly
/// fails closed and the button is ABSENT — so every harness in this file seeds
/// a real session, rather than overriding the capability provider itself (an
/// override there would bypass the very role mapping the screen now depends
/// on — the `approvedCategoriesProvider` footgun the backlog records).
///
/// Mirrors `master_bookings_screen_test.dart`'s
/// `_IndependentMasterAuthNotifier` (phase 329) exactly; the read-only
/// SALON_MASTER counterpart lives in
/// `master_archive_read_only_salon_master_test.dart`.
const User _stubIndependentMaster = User(
  id: 'master-archive-test-1',
  email: 'master@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Олена',
  lastName: 'Майстер',
);

/// ## Why [SynchronousFuture] and not `build() async =>` (phase 342 D6)
///
/// `MasterArchiveNotifier.build` now `ref.watch`es
/// `authProvider.select(authUserIdOrNull)`. An `async` stub passes through one
/// `AsyncLoading` frame, so the archive's FIRST build sees `null` and its
/// second sees the user id — a genuine identity change, which rebuilds the
/// notifier and DOUBLES every `getMyBookings` count this file asserts (and
/// hangs the seamless-reload test, whose stub only completes page 1). That is
/// a pure stub artifact: in production `auth_redirect.dart` holds the splash
/// until the session is settled, so no authed route ever mounts against an
/// in-flight `authProvider`. Resolving synchronously reproduces production.
/// The same reasoning is recorded, with the opposite remedy (no override at
/// all), on the counting harness further down this file.
class _IndependentMasterAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() => SynchronousFuture<AuthSession>(
    const AuthSession.authenticated(
      user: _stubIndependentMaster,
      accessToken: 'tok',
    ),
  );
}

/// Phase 332 — the invited, READ-ONLY provider. Same screen, same route
/// topology, different session: `bookingTransitionsEnabledProvider` resolves
/// `false` for this role, so «Виконано» must be ABSENT while «Відгук» — gated
/// on the SERVER's `providerCanReviewClient`, not on any client-side role map
/// — must still render (backend phase 316 grants exactly that one write).
const User _stubSalonMaster = User(
  id: 'salon-master-archive-test-1',
  email: 'salonmaster@beautica.ua',
  role: UserRole.salonMaster,
  firstName: 'Ірина',
  lastName: 'Салонна',
);

class _SalonMasterAuthNotifier extends AuthNotifier {
  /// [SynchronousFuture] for the same phase 342 D6 reason as
  /// [_IndependentMasterAuthNotifier] — see its doc.
  @override
  Future<AuthSession> build() => SynchronousFuture<AuthSession>(
    const AuthSession.authenticated(user: _stubSalonMaster, accessToken: 'tok'),
  );
}

/// A session that can be MOVED after the screen is mounted — the identity
/// change `skipLoadingOnReload` governs (mobile-qa, phase 342 QA pass).
///
/// [SynchronousFuture] on the initial build for the same phase 342 D6 reason
/// as [_IndependentMasterAuthNotifier]; [emit] is the only mutation, and it
/// emits a settled `AsyncData` so the archive sees one clean id → id' step
/// rather than an intermediate `null`.
class _SettableAuthNotifier extends AuthNotifier {
  AuthSession _session = const AuthSession.authenticated(
    user: _stubIndependentMaster,
    accessToken: 'tok',
  );

  @override
  Future<AuthSession> build() => SynchronousFuture<AuthSession>(_session);

  void emit(AuthSession session) {
    _session = session;
    state = AsyncData<AuthSession>(session);
  }
}

/// A SALON_OWNER session — `bookingTransitionsEnabledProvider` resolves `true`
/// for it, so «Виконано» renders on the salon-scoped archive. Used only by the
/// salon case of the page-0 reload refill regression group.
const User _stubSalonOwner = User(
  id: 'salon-owner-archive-test-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Ганна',
  lastName: 'Власниця',
);

class _SalonOwnerAuthNotifier extends AuthNotifier {
  /// [SynchronousFuture] for the same phase 342 D6 reason as
  /// [_IndependentMasterAuthNotifier] — see its doc.
  @override
  Future<AuthSession> build() => SynchronousFuture<AuthSession>(
    const AuthSession.authenticated(user: _stubSalonOwner, accessToken: 'tok'),
  );
}

class _MockBookingRepository extends Mock implements BookingRepository {}

/// Only the archive→«Відгук»→submit journey at the bottom of this file needs
/// it — every other test in here never reaches a real write.
class _MockClientReviewRepository extends Mock
    implements ClientReviewRepository {}

class _NoOpScreenProtection extends ScreenProtectionManager {
  @override
  void acquire() {}
  @override
  void release() {}
}

Booking _booking({
  required String id,
  required BookingStatus status,
  bool awaitingClosure = false,
  // The server-computed «Відгук» gate (`MasterBookingCard.onReview`). Left
  // `false` by default — matching the backend's own default and the common
  // case of an already-reviewed archive row — so only the tests that mean to
  // exercise the CTA opt in, and every other row in this file keeps rendering
  // exactly what it rendered before the gate moved off `status` (2026-08-17).
  bool providerCanReviewClient = false,
  // Overridable ONLY for the date-group-header tests below, which need
  // several distinct instants to exercise grouping — every other call site
  // in this file relies on the fixed PAST literal default (this screen is
  // HISTORY-scoped by construction, HISTORY ⊇ PAST, and a fixed past instant
  // can never drift into "upcoming"; see
  // `test/helpers/booking_fixture_dates.dart`'s header on why a FUTURE
  // fixture needs the relative helper but a PAST one does not).
  DateTime? startAt,
}) => Booking(
  id: id,
  masterId: 'm-$id',
  masterFirstName: 'Марія',
  masterLastName: 'Іванюк',
  masterType: 'INDEPENDENT_MASTER',
  clientFirstName: 'Олена',
  clientLastName: 'Ковальчук',
  serviceId: 's-$id',
  serviceName: 'Манікюр з покриттям',
  durationMinutes: 60,
  price: 500,
  startAt: startAt ?? DateTime.utc(2000, 1, 1, 10),
  endAt: (startAt ?? DateTime.utc(2000, 1, 1, 10)).add(
    const Duration(hours: 1),
  ),
  status: status,
  canReview: false,
  awaitingClosure: awaitingClosure,
  providerCanReviewClient: providerCanReviewClient,
);

PageResponse<Booking> _page(List<Booking> items) => PageResponse<Booking>(
  items: items,
  page: 0,
  totalPages: 1,
  totalElements: items.length,
);

void main() {
  setUpAll(() {
    registerFallbackValue(BookingStatus.confirmed);
    registerFallbackValue(BookingPartition.past);
    // Idempotent — needed by the date-group-header tests below, which read
    // real Kyiv-day boundaries via `kyivDayOf`/`formatBookingDayHeader`.
    initBeauticaTimeZones();
  });

  late _MockBookingRepository repo;

  setUp(() {
    repo = _MockBookingRepository();
  });

  /// Stubs a DIFFERENT raw server page per requested `page` index, for EVERY
  /// request regardless of `statuses`/`partition` (unlike
  /// [stubConfirmedFilterPages], which only differentiates on the
  /// «Заплановано» filter) — used by the date-group-header pagination test
  /// below, which never applies a filter and needs page 0 and page 1 to
  /// return genuinely different rows on the SAME (unfiltered) request shape.
  void stubByPage(Map<int, List<Booking>> byPage, {required int totalPages}) {
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        partition: any(named: 'partition'),
        serviceIds: any(named: 'serviceIds'),
        sort: any(named: 'sort'),
        page: any(named: 'page'),
      ),
    ).thenAnswer((Invocation invocation) async {
      final int page = invocation.namedArguments[#page] as int;
      final List<Booking> items = byPage[page] ?? const <Booking>[];
      return PageResponse<Booking>(
        items: items,
        page: page,
        totalPages: totalPages,
        totalElements: byPage.values.fold<int>(0, (int a, l) => a + l.length),
      );
    });
  }

  void stubList(List<Booking> items) {
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        partition: any(named: 'partition'),
        serviceIds: any(named: 'serviceIds'),
        sort: any(named: 'sort'),
        page: any(named: 'page'),
      ),
    ).thenAnswer((_) async => _page(items));
  }

  /// Stubs a DIFFERENT raw server page per requested `page` index, ONLY for
  /// the request the «Заплановано» filter sends (`statuses == {confirmed}`).
  /// Every OTHER request — critically, the screen's own initial UNFILTERED
  /// landing fetch, which every test in this group also triggers via
  /// [pump] before it ever applies a filter — gets back a single, harmless
  /// empty page (`hasMore == false`), so it can never grow a trailing
  /// `MyBookingsLoadMoreSpinner` of its own and race the scenario under
  /// test: that spinner's `CircularProgressIndicator` starts an
  /// indeterminate animation unconditionally in `initState` (unlike
  /// `BookingsSkeleton`'s guarded `postFrameCallback`) and never stops on
  /// its own, so an incidental one on the UNFILTERED fetch would make a
  /// perfectly ordinary `pumpAndSettle()` (e.g. right after the route push
  /// transition) hang exactly like it would on `BookingsSkeleton` — see
  /// [pump]'s own note above.
  void stubConfirmedFilterPages(
    Map<int, List<Booking>> byPage, {
    required int totalPages,
  }) {
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        partition: any(named: 'partition'),
        serviceIds: any(named: 'serviceIds'),
        sort: any(named: 'sort'),
        page: any(named: 'page'),
      ),
    ).thenAnswer((Invocation invocation) async {
      final Set<BookingStatus>? statuses =
          invocation.namedArguments[#statuses] as Set<BookingStatus>?;
      final bool isConfirmedFilterRequest =
          statuses != null &&
          statuses.length == 1 &&
          statuses.single == BookingStatus.confirmed;
      if (!isConfirmedFilterRequest) {
        return _page(const <Booking>[]);
      }
      final int page = invocation.namedArguments[#page] as int;
      final List<Booking> items = byPage[page] ?? const <Booking>[];
      return PageResponse<Booking>(
        items: items,
        page: page,
        totalPages: totalPages,
        totalElements: byPage.values.fold<int>(0, (int a, l) => a + l.length),
      );
    });
  }

  /// mobile-qa MEDIUM fix (2026-08-16) — stubs an EFFECTIVELY UNBOUNDED
  /// «Заплановано» filtered stream: every raw page comes back with ZERO
  /// rows (the predicate never matches) and `hasMore: true` forever
  /// (`totalPages: 999`) — the shape needed to drive
  /// [_MasterArchiveScreenState._autoContinueAttempts] all the way to
  /// exhaustion without hand-authoring one page per attempt. Every OTHER
  /// (non-filter) request gets back one harmless empty page, mirroring
  /// [stubConfirmedFilterPages]'s identical reasoning for why the screen's
  /// own unfiltered landing fetch must never grow its own spinner.
  ///
  /// Returns the list of PAGE INDICES requested under the confirmed
  /// filter, in call order — the load-bearing observable for the whole
  /// cap-boundary group below: a regression to unbounded auto-continue
  /// scheduling shows up here as a list that keeps growing past the
  /// expected length, not merely as a widget that eventually happens to
  /// look right.
  List<int> stubUnboundedEmptyConfirmedFilter() {
    final List<int> filteredPageRequests = <int>[];
    when(
      () => repo.getMyBookings(
        statuses: any(named: 'statuses'),
        partition: any(named: 'partition'),
        serviceIds: any(named: 'serviceIds'),
        sort: any(named: 'sort'),
        page: any(named: 'page'),
      ),
    ).thenAnswer((Invocation invocation) async {
      final Set<BookingStatus>? statuses =
          invocation.namedArguments[#statuses] as Set<BookingStatus>?;
      final bool isConfirmedFilterRequest =
          statuses != null &&
          statuses.length == 1 &&
          statuses.single == BookingStatus.confirmed;
      if (!isConfirmedFilterRequest) {
        return _page(const <Booking>[]);
      }
      final int page = invocation.namedArguments[#page] as int;
      filteredPageRequests.add(page);
      return PageResponse<Booking>(
        items: const <Booking>[],
        page: page,
        totalPages: 999,
        totalElements: 0,
      );
    });
    return filteredPageRequests;
  }

  /// Pumps `MasterArchiveScreen` behind a stub `/from` route, so the back
  /// arrow (`context.pop`) has somewhere real to land.
  ///
  /// Phase 332 — [auth] is ADDITIVE and defaults to
  /// [_IndependentMasterAuthNotifier], the identity every pre-existing test
  /// in this file assumes, so none of them changed. The read-only group at
  /// the bottom passes [_SalonMasterAuthNotifier] instead; it is the SAME
  /// harness and the SAME screen, only the session differs — which is the
  /// whole point, since read-only-ness is derived from the session and from
  /// nothing else.
  Future<void> pump(
    WidgetTester tester, {
    AuthNotifier Function() auth = _IndependentMasterAuthNotifier.new,
    // Phase 343 — the widget under test, in full.
    //
    // A `const MasterArchiveScreen()` LITERAL by default, NOT a set of
    // pass-through named parameters carrying the screen's own defaults.
    // That distinction is the whole point: this harness must exercise the
    // screen's DECLARED defaults, exactly as `app_router.dart:1762` does,
    // so flipping one of them in `master_archive_screen.dart` turns the
    // unattributed/«mine»-scoped tests RED. A harness that re-stated
    // `showMasterAttribution: false` would silently override the mutation
    // and pass — mutation-verified 2026-09-19 (it did, before this was
    // changed).
    MasterArchiveScreen screen = const MasterArchiveScreen(),
    // The catalogue `masterServiceCatalogProvider` resolves to. Empty by
    // default — exactly what every pre-343 call site in this file got — so
    // only the filter-facet tests below, which need a POSITIVE control for
    // "the «Послуга» section really can render", opt into a non-empty one.
    List<MasterService> services = const <MasterService>[],
    // mobile-qa 2026-09-19 — incremented every time
    // `masterServiceCatalogProvider` is BUILT. `null` (the default) leaves
    // every existing call site untouched; the salon-scope test below passes
    // a counter to pin that the owner never fires a catalogue fetch at all,
    // which is a claim about a NETWORK CALL and therefore unobservable from
    // the rendered sheet.
    List<int>? catalogueBuilds,
    // Appended AFTER the harness's own overrides; empty by default, so every
    // existing call site is unchanged. The page-1-refill-FAILURE test pins
    // `clockProvider` to a fake clock it advances in lockstep with `pump`.
    List<Object> extraOverrides = const <Object>[],
  }) async {
    final GoRouter router = GoRouter(
      initialLocation: '/from',
      routes: <RouteBase>[
        GoRoute(
          path: '/from',
          builder: (BuildContext context, GoRouterState state) => Scaffold(
            key: const Key('from-stub'),
            body: TextButton(
              key: const Key('open-archive'),
              onPressed: () => context.push('/archive'),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: '/archive',
          builder: (BuildContext context, GoRouterState state) => screen,
        ),
        // A probe standing in for `LeaveClientFeedbackScreen` at the SAME
        // path `RouteNames.clientReview` builds — proves the «Відгук» slot
        // pushes the real route rather than merely calling some callback.
        //
        // Registered as a plain top-level `GoRoute`, which is now what
        // `app_router.dart` ACTUALLY does (mobile-qa MEDIUM/finding-1 fix,
        // 2026-08-16): `review` used to be nested under a
        // `masterBookingDetail`-shaped parent there, which made go_router
        // insert that ancestor's own match into every push and silently
        // mount a shadow `BookingDetailScreen` underneath — including on
        // THIS archive→review path, where popping then landed on the
        // shadow detail screen instead of back on the archive list. See
        // `app_router.dart`'s `review` route registration comment for the
        // full investigation. This isolated probe only proves the PUSH call
        // itself is correct (id, path); it does NOT exercise the ancestor-
        // insertion question — `master_archive_screen_test.dart`'s own
        // «real route topology» group below does, against the real
        // `BookingDetailScreen` + `LeaveClientFeedbackScreen` widgets.
        GoRoute(
          path: '/master/bookings/:bookingId/review',
          builder: (BuildContext context, GoRouterState state) => Scaffold(
            key: Key('review-probe-${state.pathParameters['bookingId']}'),
          ),
        ),
      ],
    );

    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        // Phase 332 — see [_IndependentMasterAuthNotifier] / the `auth` param.
        authProvider.overrideWith(auth),
        screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
        bookingRepositoryProvider.overrideWithValue(repo),
        // SYNCHRONOUS on purpose (`=>`, not `async =>`). `_applyFilters`
        // reads this provider COLD (`ref.read(...).asData?.value`) — nothing
        // on this screen watches it — so an `async` override is still
        // `AsyncLoading` on the frame the sheet is built and the «Послуга»
        // section can never render, which would make the
        // `showServiceFilter: false` assertion below pass vacuously. A
        // `FutureOr` create that returns the value directly resolves to
        // `AsyncData` immediately, so the section's presence is genuinely
        // controlled by the flag under test. The default is still an empty
        // catalogue, so every pre-343 test in this file is unaffected.
        masterServiceCatalogProvider.overrideWith((ref) {
          catalogueBuilds?.add(1);
          return services;
        }),
        ...extraOverrides,
      ],
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('open-archive')));
    await tester.pump();
    // Pump UNTIL the pushed screen itself lands in the tree, rather than
    // guessing the push transition's duration — deliberately NOT
    // `pumpAndSettle`: `BookingsSkeleton`'s loading state runs a PERPETUAL
    // `repeat(reverse: true)` animation controller, so `pumpAndSettle` never
    // returns while the fetch is still pending (which every gated/
    // loading-state test in this file relies on). `pumpUntilFound` waits
    // exactly as long as the transition takes and no longer. Callers that
    // need the resolved data settle explicitly afterwards.
    await tester.pumpUntilFound(find.byKey(const Key('master-archive-screen')));
  }

  group('async states', () {
    testWidgets('shows the skeleton while the first page is in flight', (
      WidgetTester tester,
    ) async {
      final Completer<PageResponse<Booking>> gate =
          Completer<PageResponse<Booking>>();
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) => gate.future);

      await pump(tester);

      expect(find.byKey(const Key('master-archive-skeleton')), findsOneWidget);
      gate.complete(_page(const <Booking>[]));
      await tester.pumpAndSettle();
    });

    testWidgets('renders every fetched row', (WidgetTester tester) async {
      stubList(<Booking>[
        _booking(id: 'b1', status: BookingStatus.completed),
        _booking(
          id: 'b2',
          status: BookingStatus.confirmed,
          awaitingClosure: true,
        ),
      ]);

      await pump(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('b1')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('b2')), findsOneWidget);
    });

    testWidgets('a repository failure renders the error state with retry', (
      WidgetTester tester,
    ) async {
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) async => throw Exception('boom'));

      await pump(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('my_bookings_error')), findsOneWidget);
      expect(find.byKey(const Key('my_bookings_error_retry')), findsOneWidget);
    });

    testWidgets('the TRUE-empty state (no bookings, no filter) shows no '
        'clear-filters CTA', (WidgetTester tester) async {
      stubList(const <Booking>[]);

      await pump(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-archive-empty')), findsOneWidget);
      expect(
        find.byKey(const Key('master-archive-clear-filters')),
        findsNothing,
      );
    });
  });

  group('date-group headers — grouping ONLY, `master_booking_card.dart` '
      'itself untouched', () {
    /// A day header's expected `Key`, mirroring
    /// `master_archive_screen.dart`'s own construction (`kyivDayOf` +
    /// `toIso8601String()`). Kept as a helper so a test asserting on a
    /// specific header does not have to hand-derive the timezone math.
    Key headerKeyFor(DateTime instant) => ValueKey<String>(
      'master-archive-day-header-${kyivDayOf(instant).toIso8601String()}',
    );

    testWidgets('a header of another year carries the year (778 D1)', (
      tester,
    ) async {
      stubList(<Booking>[
        _booking(
          id: 'a',
          status: BookingStatus.completed,
          // future-date-ok: fixed date judged against the pinned clockProvider only.
          startAt: DateTime.utc(2027, 3, 9, 8),
        ),
      ]);

      await pump(
        tester,
        extraOverrides: <Object>[
          // future-date-ok: fixed date judged against the pinned clockProvider only.
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 6, 15, 12)),
        ],
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          // future-date-ok: fixed date judged against the pinned clockProvider only.
          of: find.byKey(headerKeyFor(DateTime.utc(2027, 3, 9, 8))),
          // i18n-finder-ok: the date label under test
          matching: find.text('вт, 9 бер 2027'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'bookings on the SAME Kyiv day render under exactly ONE header; a '
      'different day gets a SEPARATE header, newest-first order preserved '
      '— `MasterBookingCard` itself renders unchanged (bare time range, no '
      'date)',
      (WidgetTester tester) async {
        final DateTime sameDayLater = DateTime.utc(
          2024,
          8,
          12,
          11,
        ); // 14:00 Kyiv
        final DateTime sameDayEarlier = DateTime.utc(
          2024,
          8,
          12,
          6,
        ); // 09:00 Kyiv
        final DateTime otherDay = DateTime.utc(2024, 8, 10, 8);

        stubList(<Booking>[
          _booking(
            id: 'a',
            status: BookingStatus.completed,
            startAt: sameDayLater,
          ),
          _booking(
            id: 'b',
            status: BookingStatus.completed,
            startAt: sameDayEarlier,
          ),
          _booking(id: 'c', status: BookingStatus.completed, startAt: otherDay),
        ]);

        // The fixtures' year, so the headers carry none (778 D1).
        await pump(
          tester,
          extraOverrides: <Object>[
            clockProvider.overrideWithValue(() => DateTime.utc(2024, 12, 1)),
          ],
        );
        await tester.pumpAndSettle();

        expect(find.byKey(headerKeyFor(sameDayLater)), findsOneWidget);
        expect(
          find.byKey(headerKeyFor(otherDay)),
          findsOneWidget,
          reason: 'a genuinely different Kyiv day gets its own header',
        );
        expect(
          find.byKey(headerKeyFor(sameDayEarlier)),
          findsOneWidget,
          reason:
              'same key as sameDayLater — both on Aug 12 Kyiv, so this must '
              'resolve to the SAME single header widget, not a second one',
        );

        // `sameDayLater` and `sameDayEarlier` derive the IDENTICAL Key (both
        // resolve to Aug 12 Kyiv) — the single `findsOneWidget` above,
        // located by that shared key, already proves the merge: two
        // separate headers could never both satisfy a `findsOneWidget`
        // lookup on the same key.
        expect(headerKeyFor(sameDayLater), headerKeyFor(sameDayEarlier));

        expect(find.text(formatBookingDayHeader(sameDayLater)), findsOneWidget);
        expect(find.text(formatBookingDayHeader(otherDay)), findsOneWidget);

        // Every card still renders — grouping is purely additive.
        expect(find.byKey(const ValueKey<String>('a')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('b')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('c')), findsOneWidget);

        // `MasterBookingCard` itself was never touched — no per-card date
        // text, only the bare `formatSlotTimeRange` time range it always
        // rendered.
        expect(find.textContaining('–'), findsNWidgets(3));
      },
    );

    testWidgets(
      'the list stays VIRTUALIZED (builder-backed `ListView`, never an '
      'eager `Column`) after flattening in headers',
      (WidgetTester tester) async {
        stubList(<Booking>[_booking(id: 'a', status: BookingStatus.completed)]);

        await pump(tester);
        await tester.pumpAndSettle();

        final ListView listView = tester.widget<ListView>(
          find.byKey(const Key('master-archive-list')),
        );
        expect(
          listView.childrenDelegate,
          isA<SliverChildBuilderDelegate>(),
          reason:
              'builder-backed — proves the flattened header-or-card list '
              'is still index-addressed through itemBuilder, not eagerly '
              'materialised as a Column of widgets',
        );
      },
    );

    testWidgets(
      'a Kyiv day whose bookings straddle a PAGE BOUNDARY collapses to '
      'exactly ONE header once loadMore() appends the second raw page — '
      'the core trap: grouping runs over the notifier\'s FULL accumulated '
      '`state.items`, not per fetched page',
      (WidgetTester tester) async {
        // Mirrors `archive_day_groups_test.dart`'s pure-function fixture:
        // page 0's last row (23:50 Kyiv) and page 1's first row (20:00
        // Kyiv, earlier in wall-clock terms but on a LATER-fetched raw
        // page) share the SAME Kyiv day.
        final DateTime p0First = DateTime.utc(2024, 8, 12, 8);
        final DateTime p0Last = DateTime.utc(2024, 8, 12, 20, 50); // 23:50 Kyiv
        final DateTime p1First = DateTime.utc(
          2024,
          8,
          12,
          17,
        ); // 20:00 Kyiv, same day
        final DateTime p1Second = DateTime.utc(2024, 8, 11, 9);

        stubByPage(<int, List<Booking>>{
          0: <Booking>[
            _booking(
              id: 'p0-first',
              status: BookingStatus.completed,
              startAt: p0First,
            ),
            _booking(
              id: 'p0-last',
              status: BookingStatus.completed,
              startAt: p0Last,
            ),
          ],
          1: <Booking>[
            _booking(
              id: 'p1-first',
              status: BookingStatus.completed,
              startAt: p1First,
            ),
            _booking(
              id: 'p1-second',
              status: BookingStatus.completed,
              startAt: p1Second,
            ),
          ],
        }, totalPages: 2);

        await pump(tester);
        await tester.pumpUntilFound(
          find.byKey(const ValueKey<String>('p0-last')),
        );

        // Exactly ONE header for Aug 12 before page 1 has even loaded.
        expect(find.byKey(headerKeyFor(p0First)), findsOneWidget);

        // Drive `loadMore()` directly through the real provider (the exact
        // same call `_onScroll` fires past the threshold) — deterministic
        // regardless of whether a 2-row page 0 happens to overflow this
        // test's viewport enough for a drag gesture to cross the 320px
        // threshold, which two short rows cannot reliably guarantee. Mirrors
        // `master_archive_screen_test.dart`'s own existing
        // `ProviderScope.containerOf` idiom (day-timeline invalidation
        // group below).
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(MasterArchiveScreen)),
        );
        // Matches the screen's own default (untouched filter selection —
        // `_MasterArchiveScreenState._query` with empty `_statuses`/
        // `_serviceIds`).
        final MasterArchiveQuery query = MasterArchiveQuery.of(
          statuses: const <BookingStatus>{},
          serviceIds: const <String>{},
        );
        unawaited(
          container.read(masterArchiveProvider(query).notifier).loadMore(),
        );
        await tester.pumpUntilFound(
          find.byKey(const ValueKey<String>('p1-first')),
        );

        // STILL exactly ONE Aug-12 header — proves it was NOT duplicated
        // when the second raw page landed. Checked BEFORE scrolling further
        // (below) so the Aug-12 header, near the TOP of the list, is still
        // built rather than recycled off-screen.
        expect(
          find.byKey(headerKeyFor(p0First)),
          findsOneWidget,
          reason:
              'a naive per-page grouping would emit a SECOND Aug-12 header '
              'here, at the start of the newly-appended page',
        );

        // `p1-second` (the last row, on a different Kyiv day) may sit below
        // the test viewport once 4 full-layout cards + 2 headers are laid
        // out — scroll it into view before asserting on it.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('p1-second')),
          200,
          scrollable: find.byType(Scrollable).first,
        );

        expect(
          find.byKey(const ValueKey<String>('p1-second')),
          findsOneWidget,
          reason: 'page 1 genuinely arrived — both its rows are present',
        );
        expect(find.byKey(headerKeyFor(p1Second)), findsOneWidget);
      },
    );
  });

  group('mobile-perf MEDIUM (2026-08-16) — grouping identity memo', () {
    // `debugGroupArchiveByKyivDayCallCount` only increments on a real
    // cache-MISS call into `groupArchiveByKyivDay` (see
    // `_MasterArchiveScreenState._groupedEntries`) — asserting on it, rather
    // than on the rendered output, is load-bearing: the function is PURE, so
    // a regression back to calling it unconditionally on every build would
    // render byte-identical output and pass every OTHER test in this file.
    setUp(debugResetGroupArchiveByKyivDayCallCount);

    testWidgets(
      'the «Виконано» dialog open/close flow (opened, then dismissed with '
      '«Залишити», never confirmed) rebuilds the screen several times over '
      'an UNCHANGED state.items reference — none of those rebuilds may '
      're-run the O(n) regroup',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
        ]);

        await pump(tester);
        await tester.pumpAndSettle();

        // The initial `data` build is the one and only expected cache MISS.
        expect(debugGroupArchiveByKyivDayCallCount, 1);

        await tester.tap(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('complete-booking-dialog')),
          findsOneWidget,
        );

        // «Залишити» — backs out without confirming. This still round-trips
        // `masterArchiveInFlightProvider`/`masterArchiveDialogVisibleProvider`
        // through begin() → begin() → end() → end() (see
        // `_confirmComplete`'s doc), each flip forcing a fresh `build()` —
        // but `state.items` itself never changes, since no write ever fires.
        await tester.tap(find.byKey(const Key('complete-booking-keep')));
        await tester.pumpAndSettle();

        expect(
          debugGroupArchiveByKyivDayCallCount,
          1,
          reason:
              'the dialog open/close flow rebuilds the screen several times '
              'over the SAME state.items reference — the memo must absorb '
              'every one of them, not just the first',
        );
      },
    );

    testWidgets(
      'loadMore() appending a new raw page DOES re-run groupArchiveByKyivDay '
      '— state.items becomes a genuinely NEW List reference',
      (WidgetTester tester) async {
        stubByPage(<int, List<Booking>>{
          0: <Booking>[_booking(id: 'p0', status: BookingStatus.completed)],
          1: <Booking>[_booking(id: 'p1', status: BookingStatus.completed)],
        }, totalPages: 2);

        await pump(tester);
        await tester.pumpUntilFound(find.byKey(const ValueKey<String>('p0')));
        expect(debugGroupArchiveByKyivDayCallCount, 1);

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(MasterArchiveScreen)),
        );
        final MasterArchiveQuery query = MasterArchiveQuery.of(
          statuses: const <BookingStatus>{},
          serviceIds: const <String>{},
        );
        unawaited(
          container.read(masterArchiveProvider(query).notifier).loadMore(),
        );
        await tester.pumpUntilFound(find.byKey(const ValueKey<String>('p1')));

        expect(
          debugGroupArchiveByKyivDayCallCount,
          2,
          reason:
              'loadMore() replaces state.items with a NEW List (the spread '
              'in master_archive_notifier.dart) — the memo must treat this '
              'as a genuine cache MISS and regroup',
        );
      },
    );
  });

  group('mobile-security LOW (2026-08-16) — the REAL, newly-live 400 failure '
      'mode of the HISTORY cutover (a pre-81e8166 backend 400s on the '
      'unrecognised `HISTORY` partition value — see '
      '`booking_partition.dart`\'s HARD SEQUENCING HAZARD doc), NOT the '
      'generic `Exception(\'boom\')` UnknownFailure path the async-states '
      'group above covers', () {
    testWidgets(
      'renders the localized errValidation copy — never raw server text, '
      'never an exception string — and shows neither the skeleton nor '
      'the empty state',
      (WidgetTester tester) async {
        // `HttpBookingRepository` never leaks a raw `DioException` to a
        // caller — `booking_repository.dart`'s own file header: "Every
        // method either resolves successfully or throws a [Failure]
        // subclass". A live 400 first passes through
        // `ErrorMapperInterceptor`, whose generic 400/422 rule
        // (`error_mapper_interceptor.dart` ~L170) maps it to
        // `ValidationFailure`; `_mapDioException`'s
        // `if (e.error is Failure) return e.error as Failure;` guard then
        // passes that straight through unchanged. THAT typed value —
        // not a bare `DioException` — is what this mock (standing in for
        // the whole repository, so neither the interceptor nor
        // `_mapDioException` ever runs) must reproduce to test the
        // SCREEN honestly. Stubbing a raw `DioException` here instead
        // would misrepresent the repository's own documented contract
        // AND would actually render `errUnknown`
        // (`MyBookingsErrorState`'s `error is Failure` check would be
        // false for a bare `DioException`) — a DIFFERENT bug than the
        // one this test exists to pin.
        //
        // `cause`/`serverMessage` carry the REAL body a modern Spring
        // Boot default error controller returns for a
        // `MethodArgumentTypeMismatchException` — `{timestamp, status,
        // error, message, path}`, NOT the app's own `{success, data,
        // message}` envelope (same "unrecognised shape" as
        // `error_mapper_interceptor_test.dart`'s "missing errors key"
        // case) — so `fieldErrors` comes back empty exactly as the real
        // interceptor would produce, and the raw `message` is embedded
        // as a concrete string this test can assert is NEVER shown.
        const String rawServerMessage =
            "Failed to convert value of type 'java.lang.String' to "
            "required type 'com.beautica.booking.BookingPartition'; "
            "Failed to convert from type [java.lang.String] to type "
            "[@org.springframework.web.bind.annotation.RequestParam "
            "com.beautica.booking.BookingPartition] for value [HISTORY]";
        final RequestOptions opts = RequestOptions(path: '/api/v1/bookings/me');
        final DioException dioError = DioException(
          requestOptions: opts,
          type: DioExceptionType.badResponse,
          response: Response<Map<String, dynamic>>(
            requestOptions: opts,
            statusCode: 400,
            data: const <String, dynamic>{
              // Decorative Spring error-envelope filler, never parsed by
              // any code under test — `ValidationFailure` is constructed
              // directly below and `MyBookingsErrorState` only ever reads
              // `Failure.userMessage`, never `cause` or this map.
              // future-date-ok: not a wall-clock comparison of any kind
              'timestamp': '2026-08-16T10:00:00.000+00:00',
              'status': 400,
              'error': 'Bad Request',
              'message': rawServerMessage,
              'path': '/api/v1/bookings/me',
            },
          ),
        );
        when(
          () => repo.getMyBookings(
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            serviceIds: any(named: 'serviceIds'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        ).thenAnswer(
          (_) async => throw ValidationFailure(
            fieldErrors: const <String, String>{},
            serverMessage: rawServerMessage,
            cause: dioError,
          ),
        );

        await pump(tester);
        await tester.pumpAndSettle();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(MasterArchiveScreen)),
        );

        expect(find.byKey(const Key('my_bookings_error')), findsOneWidget);
        expect(
          find.text(l10n.errValidation),
          findsOneWidget,
          reason:
              'the 400-from-an-unrecognised-partition-value failure must '
              'degrade to the SAME localized validation copy every other '
              'ValidationFailure renders — never a raw server string',
        );
        expect(
          find.text(rawServerMessage),
          findsNothing,
          reason:
              'the raw Spring exception message must never reach the '
              'UI verbatim — that is exactly the leak this test guards '
              'against',
        );
        expect(find.byKey(const Key('master-archive-skeleton')), findsNothing);
        expect(
          find.byKey(const Key('master-archive-empty')),
          findsNothing,
          reason:
              'a blank list would read to the master as "no history" — '
              'exactly the misreading this whole HISTORY cutover exists '
              'to fix; the error must render as an ERROR, never as an '
              'empty result',
        );
      },
    );
  });

  group('default request — partition: BookingPartition.history PLUS the '
      'legacy status set, unconditionally', () {
    testWidgets(
      'the landing fetch sends BOTH params together — asserted on the '
      'CAPTURED request',
      (WidgetTester tester) async {
        stubList(const <Booking>[]);

        await pump(tester);
        await tester.pumpAndSettle();

        final captured = verify(
          () => repo.getMyBookings(
            statuses: captureAny(named: 'statuses'),
            partition: captureAny(named: 'partition'),
            serviceIds: any(named: 'serviceIds'),
            sort: any(named: 'sort'),
            page: 0,
          ),
        ).captured;
        final Set<BookingStatus>? sentStatuses =
            captured[0] as Set<BookingStatus>?;
        final BookingPartition? sentPartition =
            captured[1] as BookingPartition?;

        expect(sentPartition, BookingPartition.history);
        expect(sentPartition?.wireValue, 'HISTORY');
        expect(sentStatuses, const <BookingStatus>{
          BookingStatus.completed,
          BookingStatus.notCompleted,
          BookingStatus.cancelled,
          BookingStatus.declined,
        });
      },
    );
  });

  group('auto-continue past a raw page with zero filter matches '
      '(mobile-perf HIGH-1/2)', () {
    // Deliberately no `pumpAndSettle()` once the FILTERED request's own
    // `hasMore` can be `true` (i.e. from the filter-apply tap onward until
    // a match or exhaustion is confirmed): the trailing
    // `MyBookingsLoadMoreSpinner` / the auto-continue branch's own spinner
    // wraps a plain `CircularProgressIndicator`, whose indeterminate
    // animation starts unconditionally in `initState` (unlike
    // `BookingsSkeleton`'s guarded `postFrameCallback`) and never stops on
    // its own — `pumpAndSettle` would hang exactly like it would on
    // `BookingsSkeleton` (see `pump()`'s own note above).
    // [stubConfirmedFilterPages] keeps the screen's own initial UNFILTERED
    // landing fetch innocuous (single empty page), so `pumpAndSettle()` IS
    // safe immediately after [pump] (needed to let the route's push
    // transition finish before the filter button is hit-testable) — only
    // the FILTERED request drives `hasMore: true`.
    Future<void> applyConfirmedFilter(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('master-bookings-filter-button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('master-bookings-filter-status-confirmed')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('master-bookings-filter-apply')));
      await tester.pump();
    }

    testWidgets(
      'a first raw page with ZERO rows matching the active filter, plus '
      'hasMore, is NOT the terminal empty state — the screen keeps '
      'fetching and surfaces the match from the next raw page',
      (WidgetTester tester) async {
        // Page 0: a COMPLETED row only — invisible under the «Заплановано»
        // filter. totalPages: 2, so hasMore is true after this page.
        // Page 1: the CONFIRMED/awaitingClosure row the filter is meant to
        // surface — totalPages: 2 makes this the LAST page (hasMore false).
        stubConfirmedFilterPages(<int, List<Booking>>{
          0: <Booking>[_booking(id: 'done', status: BookingStatus.completed)],
          1: <Booking>[
            _booking(
              id: 'awaiting',
              status: BookingStatus.confirmed,
              awaitingClosure: true,
            ),
          ],
        }, totalPages: 2);

        await pump(tester);
        await tester.pumpAndSettle();
        await applyConfirmedFilter(tester);

        // Must NOT settle on the terminal empty state while a raw page
        // remains — that is finding HIGH-1 itself.
        await tester.pumpUntilFound(
          find.byKey(const ValueKey<String>('awaiting')),
        );

        expect(
          find.byKey(const ValueKey<String>('awaiting')),
          findsOneWidget,
          reason: 'the match on the SECOND raw page must render',
        );
        expect(
          find.byKey(const Key('master-archive-empty')),
          findsNothing,
          reason:
              'the terminal empty state must never have shown while a '
              'raw page with a potential match was still unfetched',
        );
        expect(
          find.byKey(const Key('master-archive-auto-continue')),
          findsNothing,
          reason: 'the auto-continue branch must have resolved by now',
        );
      },
    );

    testWidgets(
      'the empty-but-hasMore branch attaches the scroll controller too — '
      'not just the non-empty list',
      (WidgetTester tester) async {
        // Gated per-page (rather than [stubConfirmedFilterPages]'s
        // immediately-resolving pages) so this test can pause DETERMINISTICALLY
        // in the auto-continue branch — with only a microtask-speed fetch,
        // that branch can be genuinely transient (page 0 resolves, the
        // scheduled `loadMore()` fires on the very next frame, page 1
        // resolves) and racy to catch with a plain poll.
        final Completer<PageResponse<Booking>> page0Gate =
            Completer<PageResponse<Booking>>();
        final Completer<PageResponse<Booking>> page1Gate =
            Completer<PageResponse<Booking>>();
        when(
          () => repo.getMyBookings(
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            serviceIds: any(named: 'serviceIds'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        ).thenAnswer((Invocation invocation) {
          final Set<BookingStatus>? statuses =
              invocation.namedArguments[#statuses] as Set<BookingStatus>?;
          final bool isConfirmedFilterRequest =
              statuses != null &&
              statuses.length == 1 &&
              statuses.single == BookingStatus.confirmed;
          if (!isConfirmedFilterRequest) {
            return Future<PageResponse<Booking>>.value(
              _page(const <Booking>[]),
            );
          }
          final int page = invocation.namedArguments[#page] as int;
          return page == 0 ? page0Gate.future : page1Gate.future;
        });

        await pump(tester);
        await tester.pumpAndSettle();
        await applyConfirmedFilter(tester);

        page0Gate.complete(
          PageResponse<Booking>(
            items: <Booking>[
              _booking(id: 'done', status: BookingStatus.completed),
            ],
            page: 0,
            totalPages: 2,
            totalElements: 2,
          ),
        );
        // Page 0 resolved but only to a filter-invisible row, and page 1 is
        // still gated — the screen must be sitting in the auto-continue
        // branch right now, not stuck on loading and not skipped past it.
        await tester.pumpUntilFound(
          find.byKey(const Key('master-archive-auto-continue')),
        );

        final ListView autoContinueListView = tester.widget<ListView>(
          find.byKey(const Key('master-archive-auto-continue')),
        );
        expect(
          autoContinueListView.controller,
          isNotNull,
          reason:
              'the empty-but-hasMore branch must stay scrollable too '
              '(mobile-perf HIGH-2)',
        );

        page1Gate.complete(
          PageResponse<Booking>(
            items: <Booking>[
              _booking(
                id: 'awaiting',
                status: BookingStatus.confirmed,
                awaitingClosure: true,
              ),
            ],
            page: 1,
            totalPages: 2,
            totalElements: 2,
          ),
        );
        await tester.pumpUntilFound(
          find.byKey(const ValueKey<String>('awaiting')),
        );
      },
    );

    testWidgets('the loading branch attaches the scroll controller too', (
      WidgetTester tester,
    ) async {
      final Completer<PageResponse<Booking>> gate =
          Completer<PageResponse<Booking>>();
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) => gate.future);

      await pump(tester);

      final ListView loadingListView = tester.widget<ListView>(
        find.byKey(const Key('master-archive-skeleton')),
      );
      expect(
        loadingListView.controller,
        isNotNull,
        reason: 'a scroll/pull gesture must be live even while loading',
      );

      gate.complete(_page(const <Booking>[]));
      await tester.pumpAndSettle();
    });

    testWidgets('the error branch attaches the scroll controller too', (
      WidgetTester tester,
    ) async {
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) async => throw Exception('boom'));

      await pump(tester);
      await tester.pumpAndSettle();

      final ListView errorListView = tester.widget<ListView>(
        find.ancestor(
          of: find.byKey(const Key('my_bookings_error')),
          matching: find.byType(ListView),
        ),
      );
      expect(errorListView.controller, isNotNull);
    });

    testWidgets(
      'the terminal empty state attaches the scroll controller too, and '
      'still shows once the raw pages are EXHAUSTED (hasMore == false) '
      'with zero filter matches — the fix must not regress into never '
      'showing an empty state at all',
      (WidgetTester tester) async {
        // Single raw page (totalPages: 1 → hasMore false immediately),
        // containing only a COMPLETED row — invisible under the
        // «Заплановано» filter, and nothing left to fetch.
        stubConfirmedFilterPages(<int, List<Booking>>{
          0: <Booking>[_booking(id: 'done', status: BookingStatus.completed)],
        }, totalPages: 1);

        await pump(tester);
        await tester.pumpAndSettle();

        await applyConfirmedFilter(tester);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('master-archive-empty')), findsOneWidget);
        expect(
          find.byKey(const Key('master-archive-clear-filters')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-archive-auto-continue')),
          findsNothing,
        );

        final ListView emptyListView = tester.widget<ListView>(
          find.ancestor(
            of: find.byKey(const Key('master-archive-empty')),
            matching: find.byType(ListView),
          ),
        );
        expect(emptyListView.controller, isNotNull);
      },
    );

    // ── mobile-qa MEDIUM fix (2026-08-16) — the CAP BOUNDARY itself ────────
    //
    // Every case above resolves within ONE automatic attempt (a match on
    // raw page 2). None of them ever drive the filter through enough
    // consecutive zero-match raw pages to reach
    // [_MasterArchiveScreenState._kMaxAutoContinueAttempts] (3) — the
    // fallback a master actually hits when a narrow filter needs MORE than
    // 3 raw pages before a match (or exhaustion) surfaces. That is this
    // page's own core use case for the «Заплановано» filter (the master
    // scanning back through old, mostly-COMPLETED history for the rare
    // still-open row), so leaving the cap itself unpinned was a real gap,
    // not a theoretical one.
    testWidgets('the automatic burst stops at EXACTLY 3 attempts and shows the '
        'manual «Завантажити ще» CTA — not the terminal empty state, and '
        'not an unbounded scheduling loop', (WidgetTester tester) async {
      final List<int> filteredPageRequests =
          stubUnboundedEmptyConfirmedFilter();

      await pump(tester);
      await tester.pumpAndSettle();
      await applyConfirmedFilter(tester);

      // Deterministically ride out all 3 automatic attempts to the cap —
      // NOT `pumpAndSettle` beforehand: the interim scanning spinner is
      // an INDETERMINATE `CircularProgressIndicator` (see this group's
      // own file-level note above) and would hang it.
      await tester.pumpUntilFound(
        find.byKey(const Key('master-archive-continue')),
      );

      expect(
        filteredPageRequests,
        <int>[0, 1, 2, 3],
        reason:
            'page 0 (the filter-apply fetch) plus EXACTLY 3 automatic '
            'continuations — a regression to unbounded scheduling would '
            'keep this list growing past 3; a regression that stops '
            'scheduling too early would leave it short. Asserted '
            'against the REPOSITORY call log, not just the rendered '
            'output, so a bug that renders the right widget by '
            'coincidence still fails loudly here.',
      );
      expect(
        find.byKey(const Key('master-archive-load-more')),
        findsOneWidget,
        reason:
            'the manual CTA — the master\'s way back in once the '
            'automatic budget is spent',
      );
      expect(
        find.byKey(const Key('master-archive-empty')),
        findsNothing,
        reason:
            'hasMore is still true here — the terminal empty state '
            'would be WRONG, a raw page may still hold a match the '
            'master has to ask for manually',
      );

      // Prove the stop is genuine, not a coincidence of timing: settle
      // fully now that the cap state (`_ArchiveContinueState` — a
      // static widget, no ticker) is showing, and confirm NOTHING
      // further was requested.
      await tester.pumpAndSettle();
      expect(
        filteredPageRequests,
        <int>[0, 1, 2, 3],
        reason:
            'no further post-frame callback may still be scheduled '
            'after the cap — a 5th entry here would mean the budget '
            'check was bypassed, not merely rendered around',
      );
    });

    testWidgets('tapping «Завантажити ще» RE-ARMS a fresh bounded burst (the '
        'counter resets to 0, up to 3 MORE automatic attempts) — not one '
        'lone call, and not a resumed UNBOUNDED loop', (
      WidgetTester tester,
    ) async {
      final List<int> filteredPageRequests =
          stubUnboundedEmptyConfirmedFilter();

      await pump(tester);
      await tester.pumpAndSettle();
      await applyConfirmedFilter(tester);
      await tester.pumpUntilFound(
        find.byKey(const Key('master-archive-continue')),
      );
      expect(filteredPageRequests, <int>[0, 1, 2, 3]);

      await tester.tap(find.byKey(const Key('master-archive-load-more')));
      await tester.pump();

      // `onLoadMore` resets [_MasterArchiveScreenState._autoContinueAttempts]
      // to 0 in the SAME `setState` that fires the tap's own manual
      // `loadMore()` — so the cap state unmounts (losing
      // `master-archive-continue`) while a FRESH 3-attempt burst runs,
      // then remounts once THAT one is spent too. Bracketing gone→found
      // catches this deterministically regardless of exactly how many
      // frames the burst takes.
      await tester.pumpUntilGone(
        find.byKey(const Key('master-archive-continue')),
      );
      await tester.pumpUntilFound(
        find.byKey(const Key('master-archive-continue')),
      );

      expect(
        filteredPageRequests,
        <int>[0, 1, 2, 3, 4, 5, 6, 7],
        reason:
            'the tap\'s own manual fetch (page 4) PLUS a fresh '
            '3-attempt automatic burst (pages 5-7) — a broken re-arm '
            'that fired only the tap\'s own call would stop at '
            '[0,1,2,3,4]; a broken re-arm that resumed an UNBOUNDED '
            'loop instead of a fresh BOUNDED one would keep growing '
            'past 7',
      );

      await tester.pumpAndSettle();
      expect(
        filteredPageRequests,
        <int>[0, 1, 2, 3, 4, 5, 6, 7],
        reason:
            'the SECOND cap must hold too — no drift into an unbounded '
            'loop on a repeated exhaustion',
      );
    });

    testWidgets(
      'pull-to-refresh ALSO resets the auto-continue counter — pinning '
      'the reset path so it is not dead code',
      (WidgetTester tester) async {
        final List<int> filteredPageRequests =
            stubUnboundedEmptyConfirmedFilter();

        await pump(tester);
        await tester.pumpAndSettle();
        await applyConfirmedFilter(tester);
        await tester.pumpUntilFound(
          find.byKey(const Key('master-archive-continue')),
        );
        expect(filteredPageRequests, <int>[0, 1, 2, 3]);

        // `RefreshIndicatorState.show()` is the standard deterministic way
        // to drive a pull-to-refresh in a widget test without simulating a
        // drag gesture. Deliberately NOT awaited directly — its own Future
        // only resolves once `_refresh()`'s fetch AND the indicator's
        // retract animation both complete, and the auto-continue burst
        // that follows keeps an INDETERMINATE spinner mounted in between
        // (same hang risk this whole group avoids `pumpAndSettle` for).
        // `pumpUntilGone`/`pumpUntilFound` below pump real frames on their
        // own, which is all `show()` needs to make progress.
        unawaited(
          tester
              .state<RefreshIndicatorState>(find.byType(RefreshIndicator))
              .show(),
        );

        await tester.pumpUntilGone(
          find.byKey(const Key('master-archive-continue')),
        );
        await tester.pumpUntilFound(
          find.byKey(const Key('master-archive-continue')),
        );

        expect(
          filteredPageRequests,
          <int>[0, 1, 2, 3, 0, 1, 2, 3],
          reason:
              '`_refresh()` re-fetches page 0 fresh — the SAME page '
              'index again, proving a genuine refetch happened rather '
              'than a resumed stale burst — AND resets the local attempt '
              'counter. Without that reset this would stop dead after '
              'the lone refetch (`[...,0]`) instead of running a full '
              'SECOND 3-attempt burst (`[...,0,1,2,3]`) — the observable '
              'difference that proves the reset path is not dead code.',
        );
      },
    );
  });

  group('«Заплановано» filter row = «Потребують закриття», with NO new UI', () {
    testWidgets('ticking ONLY «Заплановано» in the reused BookingsFilterSheet '
        'narrows the visible list to exactly the awaitingClosure row — a '
        'non-awaiting row in the fixture proves this is not vacuous', (
      WidgetTester tester,
    ) async {
      stubList(<Booking>[
        _booking(
          id: 'awaiting',
          status: BookingStatus.confirmed,
          awaitingClosure: true,
        ),
        _booking(id: 'done', status: BookingStatus.completed),
      ]);

      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('awaiting')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('done')), findsOneWidget);

      await tester.tap(find.byKey(const Key('master-bookings-filter-button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('master-bookings-filter-status-confirmed')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('master-bookings-filter-apply')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('awaiting')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('done')), findsNothing);
    });
  });

  group('«Виконано» close action', () {
    testWidgets(
      'renders ONLY on the awaitingClosure row, never on a plain COMPLETED '
      'row',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
          _booking(id: 'done', status: BookingStatus.completed),
        ]);

        await pump(tester);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-booking-card-complete-done')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'tap → CompleteBookingDialog (non-appointment copy) → confirm → calls '
      'completeBooking with the tapped booking\'s id',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
        ]);
        when(() => repo.completeBooking('awaiting')).thenAnswer((_) async {});

        await pump(tester);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('complete-booking-dialog')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('complete-booking-confirm')));
        await tester.pumpAndSettle();

        verify(() => repo.completeBooking('awaiting')).called(1);
      },
    );

    testWidgets(
      'RE-ENTRANCY: a second tap fired while the WRITE is still in flight '
      '(dialog already dismissed, button visible again) is ignored — the '
      'guard spans the write, not just the dialog',
      (WidgetTester tester) async {
        // A raw double-tap on the SAME frame cannot reach this button twice
        // in practice: `showDialog`'s route insertion covers it before any
        // further pump can occur (empirically confirmed while authoring this
        // suite), so the physically-reachable re-entrancy window is AFTER
        // the dialog is dismissed but WHILE the write it kicked off is still
        // pending — exactly `booking_cancel_navigation.dart`'s own
        // "the write phase was the one part of the flow ... un-guarded"
        // finding, restated for this screen. Gate the write itself to open
        // that window on demand.
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
        ]);
        final Completer<void> gate = Completer<void>();
        when(
          () => repo.completeBooking('awaiting'),
        ).thenAnswer((_) => gate.future);

        await pump(tester);
        await tester.pumpAndSettle();

        final Finder closeButton = find.byKey(
          const Key('master-booking-card-complete-awaiting'),
        );
        await tester.tap(closeButton);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('complete-booking-confirm')));
        await tester.pump();
        // Pump UNTIL the dialog's own exit transition finishes leaving the
        // tree, rather than guessing a fixed duration — deliberately NOT
        // `pumpAndSettle` (the write is still pending on `gate`, so nothing
        // else settles).
        await tester.pumpUntilGone(
          find.byKey(const Key('complete-booking-dialog')),
        );

        expect(
          find.byKey(const Key('complete-booking-dialog')),
          findsNothing,
          reason:
              'the dialog must already be gone — the button is visible '
              'and physically tappable again at this point',
        );

        // Second tap DURING the still-pending write. MUTATION NOTE: at this
        // point the row's `NeumorphicButton(loading: closing, onPressed:
        // closing ? null : onComplete)` is ALSO watching the same in-flight
        // flag, so this specific tap is discriminated by the WIDGET disable
        // — mutating away the standalone `if (ref.read(
        // masterArchiveInFlightProvider)) return;` synchronous check inside
        // `_confirmComplete` alone does NOT turn this assertion red, because
        // that check is unreachable from a real tap once the button is
        // already disabled by the same watched flag. That check remains
        // defense-in-depth for a caller that could reach `_confirmComplete`
        // without going through this disabled button (mirrors
        // `startBookingCancel`'s own "reads it FIRST … rather than relying
        // on the UI alone" reasoning) — this widget test proves the
        // END-TO-END outcome (one write, one dialog, ever), not that one
        // specific internal line fired.
        await tester.tap(closeButton);
        await tester.pump();

        expect(
          find.byKey(const Key('complete-booking-dialog')),
          findsNothing,
          reason:
              'a broken guard would let this second tap open a SECOND '
              'confirmation dialog while the first write is still pending',
        );

        gate.complete();
        await tester.pumpAndSettle();

        verify(() => repo.completeBooking('awaiting')).called(1);
      },
    );

    testWidgets(
      'backing out of the dialog (tapping «Скасувати») writes nothing',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
        ]);

        await pump(tester);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('complete-booking-keep')));
        await tester.pumpAndSettle();

        verifyNever(() => repo.completeBooking(any()));
      },
    );
  });

  // -------------------------------------------------------------------------
  // 2026-08-16 — `_confirmComplete` migrated from a hand-rolled
  // `ref.invalidate(masterArchiveProvider); ref.invalidate(bookingsDayProvider);`
  // pair to the shared `invalidateBookingViewsAfterProviderClose` helper
  // (`booking_calendar_invalidation.dart`) — this screen's OWN close action
  // already invalidated both correctly by hand; this group pins that the
  // migration preserved the observable behaviour exactly, on both targets.
  // The archive-list half is already implicit in the existing «Виконано»
  // tests above (the screen watches `masterArchiveProvider` directly, so a
  // dropped invalidation would leave the closed row's card still showing
  // «Виконано»/spinner state) — this group's own contribution is the
  // `bookingsDayProvider` half, which nothing above establishes a live
  // subscription to.
  // -------------------------------------------------------------------------

  group('day-timeline invalidation survives the shared-helper migration '
      '(2026-08-16)', () {
    void stubDayList(_MockBookingRepository repo) {
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          serviceIds: any(named: 'serviceIds'),
          from: any(named: 'from'),
          to: any(named: 'to'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
          size: any(named: 'size'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => const PageResponse<Booking>(
          items: <Booking>[],
          page: 0,
          totalPages: 1,
          totalElements: 0,
        ),
      );
    }

    testWidgets('a successful «Виконано» close refetches an actively-watched '
        'bookingsDayProvider family member for the booking\'s day', (
      WidgetTester tester,
    ) async {
      final Booking booking = _booking(
        id: 'awaiting',
        status: BookingStatus.confirmed,
        awaitingClosure: true,
      );
      stubList(<Booking>[booking]);
      stubDayList(repo);
      when(() => repo.completeBooking('awaiting')).thenAnswer((_) async {});

      await pump(tester);
      await tester.pumpAndSettle();

      // Mirrors `booking_detail_provider_footer_test.dart`'s identical
      // "day-list invalidation on success" group: a LIVE subscription on
      // the plain empty-status day-list member for this booking's day,
      // standing in for whatever screen underneath keeps it warm.
      final BookingsDayQuery dayQuery = BookingsDayQuery.of(
        day: booking.startAt,
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(MasterArchiveScreen)),
      );
      final ProviderSubscription<AsyncValue<BookingsDayState>> sub = container
          .listen(bookingsDayProvider(dayQuery), (_, _) {});
      addTearDown(sub.close);
      await container.read(bookingsDayProvider(dayQuery).future);

      await tester.tap(
        find.byKey(const Key('master-booking-card-complete-awaiting')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complete-booking-confirm')));
      await tester.pumpAndSettle();

      verify(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          serviceIds: any(named: 'serviceIds'),
          from: any(named: 'from'),
          to: any(named: 'to'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
          size: any(named: 'size'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).called(2); // initial watch fetch + the post-complete refetch.
    });
  });

  group('reload seamlessness (mobile-perf LOW, 2026-08-17)', () {
    testWidgets('a «Виконано» close reload keeps the accumulated list on '
        'screen — the skeleton never replaces it', (WidgetTester tester) async {
      // What the finding asked for was `skipLoadingOnReload: true` on this
      // screen's `async.when`, on the premise that the post-close
      // `ref.invalidate` swaps the list for the skeleton. MEASURED: it does
      // not, and never did — `AsyncValue.when`'s `skipLoadingOnRefresh`
      // already defaults to `true` and an invalidate IS a refresh, so the
      // retained previous value keeps rendering. Deleting the flag leaves this
      // test green (mutation-verified 2026-08-17). The flag stays as the guard
      // for the reload trigger `skipLoadingOnRefresh` does NOT cover (a
      // dependency of the provider changing); THIS test is the standing pin on
      // the behaviour the master actually sees.
      //
      // The reload is held PENDING across the asserted frames on purpose —
      // against an immediately-resolving stub no frame would ever observe the
      // reload at all and the assertions would be vacuous.
      final Booking booking = _booking(
        id: 'awaiting',
        status: BookingStatus.confirmed,
        awaitingClosure: true,
      );
      final List<Completer<PageResponse<Booking>>> pages =
          <Completer<PageResponse<Booking>>>[];
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) {
        final Completer<PageResponse<Booking>> c =
            Completer<PageResponse<Booking>>();
        pages.add(c);
        if (pages.length == 1) c.complete(_page(<Booking>[booking]));
        return c.future;
      });
      when(() => repo.completeBooking('awaiting')).thenAnswer((_) async {});

      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('awaiting')), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('master-booking-card-complete-awaiting')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complete-booking-confirm')));

      // Deliberately NOT `pumpAndSettle` — the skeleton this test is watching
      // for runs a PERPETUAL breathe animation, so a settle here would hang
      // rather than fail if the regression ever landed.
      for (int frame = 0; frame < 8; frame++) {
        await tester.pump();
        expect(
          find.byKey(const Key('master-archive-skeleton')),
          findsNothing,
          reason:
              'frame $frame of the post-close reload: the master\'s '
              'accumulated pages and scroll position must survive it',
        );
      }
      expect(
        pages,
        hasLength(2),
        reason:
            'the close really did trigger a reload, and it really is still '
            'pending across every frame above — otherwise the loop proved '
            'nothing',
      );
      expect(
        find.byKey(const ValueKey<String>('awaiting')),
        findsOneWidget,
        reason: 'the previous value is what stays on screen, not a skeleton',
      );

      pages.last.complete(_page(<Booking>[booking]));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('awaiting')), findsOneWidget);
    });
  });

  group('«Відгук» review action', () {
    // RETARGETED 2026-08-18. The 2026-08-17 pass gated this slot on
    // `providerCanReviewClient` alone, reasoning the server's
    // `isReviewEligible` predicate (COMPLETED or CONFIRMED-and-elapsed)
    // already covered it — which let an elapsed-but-unclosed CONFIRMED row
    // (awaitingClosure) stack «Відгук» next to «Виконано», offering a rating
    // CTA before the master had closed the booking. The gate is now
    // `status == BookingStatus.completed` AND `providerCanReviewClient` (see
    // `MasterBookingCard.onReview`'s doc). Three rows so every direction of
    // the real gate is pinned on one fixture and none can pass vacuously:
    // an awaitingClosure CONFIRMED row with the flag true (review must be
    // ABSENT, complete must remain PRESENT — proving the two slots are still
    // independently gated, not coupled), a COMPLETED + reviewable row
    // (review present), and a COMPLETED-but-already-reviewed row (review
    // absent).
    testWidgets(
      'renders only on a COMPLETED row the server also marks reviewable; an '
      'awaitingClosure CONFIRMED row keeps its «Виконано» slot but never '
      'offers «Відгук», even when the server flag is true',
      (WidgetTester tester) async {
        stubList(<Booking>[
          // Elapsed-but-unclosed but NOT completed: must hide «Відгук» even
          // though the server flag says reviewable — the master has not
          // closed this booking yet.
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
            providerCanReviewClient: true,
          ),
          _booking(
            id: 'done',
            status: BookingStatus.completed,
            providerCanReviewClient: true,
          ),
          // COMPLETED but already reviewed — the user-reported bug: this row
          // used to keep its CTA forever.
          _booking(id: 'reviewed', status: BookingStatus.completed),
        ]);

        await pump(tester);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-review-done')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-booking-card-review-awaiting')),
          findsNothing,
          reason:
              'status is CONFIRMED, not completed, so «Відгук» must be '
              'absent even though providerCanReviewClient is true on this '
              'row — a master must close a booking before rating the '
              'client.',
        );
        expect(
          find.byKey(const Key('master-booking-card-review-reviewed')),
          findsNothing,
          reason:
              'already-reviewed COMPLETED row — the defect the flag gate '
              'fixes. Also keeps the positive expectation above non-vacuous.',
        );
        // «Виконано» is still gated on awaitingClosure + its own callback,
        // and is unaffected by the review gate — pinned on the same fixture
        // so the two slots are shown to be independent: the review gate
        // hiding the CTA above does NOT also hide «Виконано» on that same
        // row.
        expect(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-booking-card-complete-done')),
          findsNothing,
        );
      },
    );

    testWidgets(
      "tap pushes RouteNames.clientReview with the tapped row's own booking "
      'id — via a real context.push, not a bare callback assertion',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'done',
            status: BookingStatus.completed,
            providerCanReviewClient: true,
          ),
        ]);
        // `_openReview` prefetches `bookingDetailProvider('done')` (finding-2
        // fix) before pushing, which calls this on the shared mock —
        // unstubbed, mocktail throws `MissingStubError`. The probe route
        // never reads the result, so any resolved `Booking` is fine here.
        when(() => repo.getBookingById(any())).thenAnswer(
          (_) async => _booking(id: 'done', status: BookingStatus.completed),
        );

        await pump(tester);
        await tester.pumpAndSettle();

        expect(
          RouteNames.clientReview('done'),
          '/master/bookings/done/review',
          reason:
              'sanity-check the route this test drives through actually is '
              'the one MasterArchiveScreen calls',
        );

        await tester.tap(
          find.byKey(const Key('master-booking-card-review-done')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('review-probe-done')), findsOneWidget);
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────
  // Phase 332 — the READ-ONLY SALON_MASTER mount.
  //
  // Same `pump` harness, same `MasterArchiveScreen`, same fixtures — only
  // the SESSION differs, which is exactly the claim: read-only-ness comes
  // from `bookingTransitionsEnabledProvider`, never from a route, a flag or
  // a fork. Every assertion below has its INDEPENDENT_MASTER counterpart
  // above (the «Виконано» / «Відгук» groups), so an absence here is proved
  // against a presence there rather than against a blank screen.
  //
  // Mutation check: force `bookingTransitionsEnabled` to return `true`
  // unconditionally (`bookings_capability.dart`) — the first test must go
  // RED. Force it to `false` — the INDEPENDENT_MASTER control must go RED.
  // ─────────────────────────────────────────────────────────────────────
  group('Phase 332 — a read-only SALON_MASTER sees no «Виконано», but keeps '
      '«Відгук»', () {
    testWidgets(
      '«Виконано» is ABSENT on an awaitingClosure row for a SALON_MASTER — '
      'absent, not disabled',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
        ]);

        await pump(tester, auth: _SalonMasterAuthNotifier.new);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-awaiting')),
          findsOneWidget,
          reason:
              'ANTI-VACUITY — the row itself must render, otherwise the '
              'absence below would pass on an empty list.',
        );
        expect(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
          findsNothing,
          reason:
              'bookingTransitionsEnabledProvider resolves false for '
              'SALON_MASTER, so the close affordance must not be drawn at '
              'all — a control that can never be tapped is never shown.',
        );
      },
    );

    testWidgets(
      'CONTROL — the SAME fixture on the SAME harness DOES render «Виконано» '
      'for an INDEPENDENT_MASTER',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'awaiting',
            status: BookingStatus.confirmed,
            awaitingClosure: true,
          ),
        ]);

        await pump(tester);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-complete-awaiting')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '«Відгук» STILL renders for a SALON_MASTER on a COMPLETED row the '
      'SERVER marks reviewable — the one write backend phase 316 grants this '
      'role must not be collateral damage of the transitions gate',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(
            id: 'done',
            status: BookingStatus.completed,
            providerCanReviewClient: true,
          ),
        ]);

        await pump(tester, auth: _SalonMasterAuthNotifier.new);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-review-done')),
          findsOneWidget,
          reason:
              'the review CTA is gated on the server flag alone; if this '
              'goes red, the read-only gate has been widened past status '
              'transitions and taken the review capability with it.',
        );
        expect(
          find.byKey(const Key('master-booking-card-complete-done')),
          findsNothing,
        );
      },
    );
  });

  group('navigation', () {
    testWidgets('the back arrow pops the route', (WidgetTester tester) async {
      stubList(const <Booking>[]);

      await pump(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('master-archive-screen')), findsOneWidget);

      await tester.tap(find.byKey(const Key('master-archive-back')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('from-stub')), findsOneWidget);
      expect(find.byKey(const Key('master-archive-screen')), findsNothing);
    });
  });

  group('«Відгук» real route topology (regression guard — finding 1 & 2)', () {
    // Mirrors `app_router.dart`'s ACTUAL registration, not a simplified
    // stand-in: `archive` nested as a real child of the `masterBookings`
    // tab-root (exactly like production — the archive DOES legitimately
    // inherit that ancestor), `:bookingId` a sibling child rendering the
    // REAL `BookingDetailScreen`, and `review` registered as a STANDALONE
    // top-level route — NOT nested under `:bookingId`. This is the shape
    // that would go RED if a future change reintroduced nesting review
    // under the detail route (see `app_router.dart`'s `review` route
    // registration comment for why that silently mounts a shadow
    // `BookingDetailScreen`).
    Future<void> pumpRealTopology(
      WidgetTester tester, {
      required Booking archiveRow,
      required void Function() bumpFetchCount,
      _MockClientReviewRepository? clientReviewRepo,
      // What `bookingDetailProvider(archiveRow.id)` returns from its SECOND
      // fetch onward, i.e. after a post-submit invalidate — the server's own
      // answer once the client has been reviewed. Null (the default) keeps the
      // original behaviour for every pre-existing test in this group: the same
      // row on every fetch.
      Booking? detailRowAfterReview,
    }) async {
      stubList(<Booking>[archiveRow]);
      int detailFetch = 0;

      final GoRouter router = GoRouter(
        // Straight to the archive location so go_router computes the full
        // ancestor + leaf match list ONCE, at parse time — pushing it as a
        // second step after an initial `masterBookings` location would
        // insert a SECOND, redundant `masterBookings` match (ancestor-
        // insertion applies per-push, not de-duplicated across an existing
        // stack), which is beside the point of this test.
        initialLocation: RouteNames.masterBookingsArchive,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.masterBookings,
            builder: (BuildContext context, GoRouterState state) =>
                const Scaffold(key: Key('master-bookings-tab-root-stub')),
            routes: <RouteBase>[
              GoRoute(
                path: 'archive',
                builder: (BuildContext context, GoRouterState state) =>
                    const MasterArchiveScreen(),
              ),
              GoRoute(
                path: ':bookingId',
                builder: (BuildContext context, GoRouterState state) =>
                    BookingDetailScreen(
                      bookingId: state.pathParameters['bookingId']!,
                    ),
              ),
            ],
          ),
          // STANDALONE — a sibling of `masterBookings`, exactly matching
          // `app_router.dart`'s real registration; deliberately NOT nested
          // under the `:bookingId` route above.
          GoRoute(
            path: '/master/bookings/:bookingId/review',
            builder: (BuildContext context, GoRouterState state) =>
                LeaveClientFeedbackScreen(
                  bookingId: state.pathParameters['bookingId']!,
                  // The ENTRY POINT decode, mirroring `app_router.dart`'s own
                  // `switch` verbatim (2026-08-17) — including its fallback for
                  // an absent/foreign `extra`. Without this the archive's push
                  // would silently be treated as a DETAIL entry here and the
                  // "no wasted GET /bookings/{id} on success" assertion below
                  // could never fail.
                  entry: switch (state.extra) {
                    final ClientReviewEntry e => e,
                    _ => ClientReviewEntry.bookingDetail,
                  },
                ),
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          // Phase 332 — see [_IndependentMasterAuthNotifier].
          authProvider.overrideWith(_IndependentMasterAuthNotifier.new),
          screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
          bookingRepositoryProvider.overrideWithValue(repo),
          if (clientReviewRepo != null)
            clientReviewRepositoryProvider.overrideWithValue(clientReviewRepo),
          masterServiceCatalogProvider.overrideWith(
            (ref) async => const <MasterService>[],
          ),
          // The `:bookingId` route above renders the REAL
          // `BookingDetailScreen`, whose footer CTA set is chosen by this
          // provider (which normally derives from the auth session — absent in
          // a widget test, where it fails closed onto the CLIENT footer). Only
          // the detail-ENTRY group below actually navigates there; for every
          // other test in this group it is inert, since no detail screen is
          // ever mounted.
          bookingViewerRoleProvider.overrideWithValue(
            BookingViewerRole.provider,
          ),
          bookingDetailProvider(archiveRow.id).overrideWith((ref) async {
            bumpFetchCount();
            detailFetch++;
            if (detailFetch > 1 && detailRowAfterReview != null) {
              return detailRowAfterReview;
            }
            return archiveRow;
          }),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-archive-screen')), findsOneWidget);
    }

    testWidgets('tapping «Відгук» from an archive row lands on '
        'LeaveClientFeedbackScreen, NEVER mounts a shadow BookingDetailScreen, '
        'prefetches bookingDetailProvider with exactly ONE network fetch, and '
        'popping returns to the ARCHIVE list — not a detail screen', (
      WidgetTester tester,
    ) async {
      final Booking booking = _booking(
        id: 'done',
        status: BookingStatus.completed,
        // Required for the row to offer «Відгук» at all since the gate moved
        // to this flag (2026-08-17) — this test drives the CTA.
        providerCanReviewClient: true,
      );
      int fetchCount = 0;
      await pumpRealTopology(
        tester,
        archiveRow: booking,
        bumpFetchCount: () => fetchCount++,
      );

      expect(
        find.byType(BookingDetailScreen),
        findsNothing,
        reason: 'no detail screen was ever navigated to on this path',
      );
      expect(fetchCount, 0, reason: 'no prefetch has fired yet');

      await tester.tap(
        find.byKey(const Key('master-booking-card-review-done')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LeaveClientFeedbackScreen), findsOneWidget);
      expect(
        find.byType(BookingDetailScreen),
        findsNothing,
        reason:
            'REGRESSION GUARD (finding 1): nesting `review` under the '
            'detail route would silently mount BookingDetailScreen '
            'underneath via go_router\'s ancestor-match insertion — this '
            'must never happen on the archive entry path',
      );
      expect(
        fetchCount,
        1,
        reason:
            'the archive list is fed by GET /bookings/me, which never '
            'warms bookingDetailProvider — `_openReview` must prefetch it '
            'exactly once, via `listenManual` (NOT a bare `ref.read(...'
            'future)`, which would not survive the navigation — proven RED '
            'first), so the round trip overlaps the push transition AND '
            'LeaveClientFeedbackScreen\'s own `ref.watch` reuses the SAME '
            'element instead of firing an independent second GET',
      );

      await tester.tap(find.byKey(const Key('leave-client-feedback-back')));
      await tester.pumpAndSettle();

      expect(
        find.byType(LeaveClientFeedbackScreen),
        findsNothing,
        reason: 'popped away from the review screen',
      );
      expect(
        find.byType(BookingDetailScreen),
        findsNothing,
        reason:
            'REGRESSION GUARD (finding 1): pop must not land on a '
            'shadow detail screen',
      );
      expect(
        find.byKey(const Key('master-archive-screen')),
        findsOneWidget,
        reason:
            'REGRESSION GUARD (finding 1): popping the review screen must '
            'return to the ARCHIVE list the master actually came from',
      );
    });

    testWidgets('REGRESSION (the reported bug, end to end) — submitting the '
        'review drops that row\'s «Відгук» CTA on pop-back, WITHOUT refetching '
        'the archive and WITHOUT a second GET /bookings/{id}', (
      WidgetTester tester,
    ) async {
      // The whole 2026-08-17 mechanism in one journey: archive → «Відгук» →
      // submit → pop → CTA gone.
      //
      // It deliberately pins the COST as well as the outcome. The first
      // implementation invalidated the whole `masterArchiveProvider` family
      // from inside the review screen, which also produced a gone CTA — and
      // threw away every accumulated page, the scroll position, and (on a
      // filtered archive) up to `_kMaxAutoContinueAttempts` extra `loadMore`
      // round trips to do it. So "CTA gone" alone cannot distinguish the
      // surgical `MasterArchiveNotifier.markClientReviewed` from the
      // invalidate it replaced; the `getMyBookings` call count is what does
      // (mobile-perf MEDIUM). The `bookingDetailProvider` count is the
      // finding-2 half: the archive entry must not fire a
      // `GET /bookings/{id}` nobody reads (mobile-perf LOW).
      final Booking booking = _booking(
        id: 'done',
        status: BookingStatus.completed,
        providerCanReviewClient: true,
      );
      final _MockClientReviewRepository reviewRepo =
          _MockClientReviewRepository();
      when(
        () => reviewRepo.createClientReview(
          bookingId: any(named: 'bookingId'),
          rating: any(named: 'rating'),
          comment: any(named: 'comment'),
        ),
      ).thenAnswer((_) async {});

      int detailFetches = 0;
      await pumpRealTopology(
        tester,
        archiveRow: booking,
        clientReviewRepo: reviewRepo,
        bumpFetchCount: () => detailFetches++,
      );
      expect(
        find.byKey(const Key('master-booking-card-review-done')),
        findsOneWidget,
        reason: 'precondition — the server marks this row reviewable',
      );

      await tester.tap(
        find.byKey(const Key('master-booking-card-review-done')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LeaveClientFeedbackScreen), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('review-star-5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('leave-client-feedback-submit')));
      await tester.pumpAndSettle();

      verify(
        () => reviewRepo.createClientReview(
          bookingId: 'done',
          rating: 5,
          comment: '',
        ),
      ).called(1);
      expect(
        find.byType(LeaveClientFeedbackScreen),
        findsNothing,
        reason: 'a successful submit pops back',
      );
      expect(
        find.byKey(const Key('master-archive-screen')),
        findsOneWidget,
        reason: 'and lands on the archive, not a shadow detail screen',
      );
      expect(
        find.byKey(const Key('master-booking-card-done')),
        findsOneWidget,
        reason:
            'the row itself must SURVIVE — leaving a review changes no '
            'status, so nothing may drop it from the HISTORY list',
      );
      expect(
        find.byKey(const Key('master-booking-card-review-done')),
        findsNothing,
        reason:
            'THE REPORTED BUG: the «Відгук» CTA must be gone the moment the '
            'master is back on the archive, with no pull-to-refresh',
      );
      verify(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).called(1);
      expect(
        detailFetches,
        1,
        reason:
            'exactly the `_openReview` prefetch — the archive entry must not '
            'invalidate bookingDetailProvider on success (finding 2)',
      );

      await pumpPastVelvetSnack(tester);
    });

    // -----------------------------------------------------------------------
    // mobile-perf MEDIUM, 2026-08-17 CYCLE 2 — the SAME user-reported defect,
    // on the OTHER entry path. The pop-result mechanism the two tests above
    // pin only reaches the archive when the archive is the PUSHER. Deleting
    // the cross-screen `ref.invalidate(masterArchiveProvider)` left this
    // journey with no refresh at all:
    //
    //   archive → row tap → BookingDetailScreen → footer «Залишити відгук про
    //   клієнта» → review → submit → pop → pop → back on the archive
    //
    // `_openDetail` is fire-and-forget, so nothing awaits a result; the review
    // screen pops to the DETAIL screen, not here. The archive stays mounted
    // and PAUSED underneath two routes. `clientReviewSignalProvider` is what
    // reaches it.
    // -----------------------------------------------------------------------
    testWidgets('SIGNAL — reviewing via the DETAIL screen (the archive is two '
        'routes down and never receives a pop result) still drops that '
        "row's «Відгук» CTA on return, with NO archive refetch", (
      WidgetTester tester,
    ) async {
      final Booking booking = _booking(
        id: 'done',
        status: BookingStatus.completed,
        providerCanReviewClient: true,
      );
      final _MockClientReviewRepository reviewRepo =
          _MockClientReviewRepository();
      when(
        () => reviewRepo.createClientReview(
          bookingId: any(named: 'bookingId'),
          rating: any(named: 'rating'),
          comment: any(named: 'comment'),
        ),
      ).thenAnswer((_) async {});

      int detailFetches = 0;
      await pumpRealTopology(
        tester,
        archiveRow: booking,
        clientReviewRepo: reviewRepo,
        bumpFetchCount: () => detailFetches++,
        // The post-submit invalidate on THIS entry path refetches the detail;
        // the server's answer then is "no longer reviewable".
        detailRowAfterReview: booking.copyWith(providerCanReviewClient: false),
      );
      expect(
        find.byKey(const Key('master-booking-card-review-done')),
        findsOneWidget,
        reason: 'precondition — the server marks this row reviewable',
      );

      // 1. Tap the ROW ITSELF (not the «Відгук» slot) — the detail entry.
      await tester.tap(find.byKey(const Key('master-booking-card-done')));
      await tester.pumpAndSettle();
      expect(
        find.byType(BookingDetailScreen),
        findsOneWidget,
        reason:
            'precondition — this journey really does go through the detail '
            'screen, which is what makes the archive a COVERED, PAUSED '
            'consumer with no pop result coming its way',
      );
      expect(
        detailFetches,
        1,
        reason: 'the detail screen fetched its own booking',
      );

      // 2. The detail screen's own provider footer CTA — NOT the archive's
      //    slot, so `_openReview`'s `await context.push` never runs and no
      //    `ClientReviewEntry.masterArchive` extra is attached.
      await tester.tap(
        find.byKey(const Key('booking-detail-leave-client-feedback')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LeaveClientFeedbackScreen), findsOneWidget);

      // 3. Submit.
      await tester.tap(find.byKey(const ValueKey<String>('review-star-5')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('leave-client-feedback-submit')));
      await tester.pumpAndSettle();

      verify(
        () => reviewRepo.createClientReview(
          bookingId: 'done',
          rating: 5,
          comment: '',
        ),
      ).called(1);
      expect(
        find.byType(BookingDetailScreen),
        findsOneWidget,
        reason: 'a successful submit pops back onto the DETAIL screen',
      );
      expect(
        find.byKey(const Key('booking-detail-leave-client-feedback')),
        findsNothing,
        reason:
            'the detail screen refetched and lost its own CTA — the '
            'ClientReviewEntry.bookingDetail behaviour, unchanged',
      );

      // 4. Back to the archive. Deliberately the DETAIL screen's own back
      //    affordance rather than a synthetic pop-with-result: nothing on this
      //    path can carry a `bool` down to the archive, which is exactly the
      //    point (a predictive-back gesture would pop `null` too).
      await tester.tap(find.byKey(const Key('booking-detail-back')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-archive-screen')), findsOneWidget);
      expect(
        find.byKey(const Key('master-booking-card-done')),
        findsOneWidget,
        reason:
            'the row itself must SURVIVE — leaving a review changes no status',
      );
      expect(
        find.byKey(const Key('master-booking-card-review-done')),
        findsNothing,
        reason:
            'THE CYCLE-2 REGRESSION: the «Відгук» CTA must be gone here too. '
            'The archive was PAUSED while covered, so this only passes if the '
            'signal is actually delivered on RESUME — proving the mechanism '
            'lands rather than merely being wired up.',
      );
      verify(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).called(1);

      await pumpPastVelvetSnack(tester);
    });
  });

  group('client-review signal — build-time application, termination and the '
      'fail-closed direction (mobile-perf MEDIUM, 2026-08-17 cycle 2)', () {
    setUp(debugResetGroupArchiveByKyivDayCallCount);

    /// Pumps the archive behind `/from` exactly like [pump], but runs
    /// [beforeOpen] against the live container BEFORE the archive route is
    /// pushed — so an id can be planted in `clientReviewSignalProvider` while
    /// no `MasterArchiveScreen` exists yet.
    Future<void> pumpWithSeededSignal(
      WidgetTester tester,
      void Function(ProviderContainer container) beforeOpen, {
      List<Object> extraOverrides = const <Object>[],
    }) async {
      final GoRouter router = GoRouter(
        initialLocation: '/from',
        routes: <RouteBase>[
          GoRoute(
            path: '/from',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              key: const Key('from-stub'),
              body: TextButton(
                key: const Key('open-archive'),
                onPressed: () => context.push('/archive'),
                child: const Text('open'),
              ),
            ),
          ),
          GoRoute(
            path: '/archive',
            builder: (BuildContext context, GoRouterState state) =>
                const MasterArchiveScreen(),
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          // Phase 332 — DELIBERATELY NO `authProvider` override here, unlike
          // the two harnesses above. This one COUNTS regroups and fetches;
          // `AuthNotifier.build` is `async`, so any stub of it passes through
          // one extra `AsyncLoading` frame and shifts those counts by a pure
          // stub artifact (the same reasoning phase 329 recorded for
          // `master_bookings_screen_test.dart`'s `_pump`). None of this
          // group's tests touch «Виконано» — the one affordance
          // `bookingTransitionsEnabledProvider` gates — so the fail-closed
          // default is inert for them.
          screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
          bookingRepositoryProvider.overrideWithValue(repo),
          masterServiceCatalogProvider.overrideWith(
            (ref) async => const <MasterService>[],
          ),
          ...extraOverrides,
        ],
      );
      await tester.pump();

      beforeOpen(
        ProviderScope.containerOf(
          tester.element(find.byKey(const Key('from-stub'))),
        ),
      );

      await tester.tap(find.byKey(const Key('open-archive')));
      await tester.pump();
      await tester.pumpUntilFound(
        find.byKey(const Key('master-archive-screen')),
      );
    }

    testWidgets('an id ALREADY in the set when the archive is BUILT is '
        'applied — the archive may be rebuilt long after the review, so the '
        'signal cannot rely on being observed live', (
      WidgetTester tester,
    ) async {
      stubList(<Booking>[
        _booking(
          id: 'reviewed-earlier',
          status: BookingStatus.completed,
          providerCanReviewClient: true,
        ),
        _booking(
          id: 'untouched',
          status: BookingStatus.completed,
          providerCanReviewClient: true,
        ),
      ]);

      await pumpWithSeededSignal(tester, (ProviderContainer container) {
        container
            .read(clientReviewSignalProvider.notifier)
            .markReviewed('reviewed-earlier');
      });
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-booking-card-review-reviewed-earlier')),
        findsNothing,
        reason:
            'the id was in the set before this screen existed — the patch '
            'must be applied from the first build, not only on a live signal',
      );
      expect(
        find.byKey(const Key('master-booking-card-review-untouched')),
        findsOneWidget,
        reason:
            'the un-signalled sibling keeps its CTA — proves the patch is '
            'id-scoped and keeps the assertion above non-vacuous',
      );
    });

    testWidgets('a LIVE signal deposited while the archive is MOUNTED and '
        'nothing else changes still patches the row — this is what makes the '
        'consumer a real subscriber (`ref.watch`) rather than something that '
        'happens to resample on somebody else\'s rebuild', (
      WidgetTester tester,
    ) async {
      // Deliberately isolates the SUBSCRIPTION from the "the archive rebuilds
      // on resume anyway" coincidence: no navigation happens here at all, so
      // the only thing that can schedule a rebuild is the watch itself.
      // Downgrading `ref.watch(clientReviewSignalProvider)` to `ref.read`
      // turns this test RED while leaving the pop-back journey green.
      stubList(<Booking>[
        _booking(
          id: 'live',
          status: BookingStatus.completed,
          providerCanReviewClient: true,
        ),
      ]);

      await pumpWithSeededSignal(tester, (_) {});
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('master-booking-card-review-live')),
        findsOneWidget,
        reason: 'precondition — nothing signalled yet, the CTA is there',
      );

      ProviderScope.containerOf(
        tester.element(find.byType(MasterArchiveScreen)),
      ).read(clientReviewSignalProvider.notifier).markReviewed('live');
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-booking-card-review-live')),
        findsNothing,
        reason:
            'the signal alone — no navigation, no refetch, no other state '
            'change — must be enough to drop the CTA',
      );
    });

    // Phase 394 (24.7b) — the archive's two review-patch sites must refresh
    // the pending-actions count (a review mutates no booking status, so no
    // other helper covers it).
    testWidgets('a signalled review patched at build time refetches the '
        'pending-actions count (_scheduleClientReviewSignalPatch)', (
      WidgetTester tester,
    ) async {
      stubList(<Booking>[
        _booking(
          id: 'sig',
          status: BookingStatus.completed,
          providerCanReviewClient: true,
        ),
      ]);
      int countFetches = 0;
      await pumpWithSeededSignal(
        tester,
        (ProviderContainer container) {
          // A live count listener BEFORE the archive builds, as «Записи» is.
          final sub = container.listen(
            pendingBookingActionsCountProvider(
              const PendingActionsScope.me(asMaster: false),
            ),
            (_, _) {},
          );
          addTearDown(sub.close);
          container
              .read(clientReviewSignalProvider.notifier)
              .markReviewed('sig');
        },
        extraOverrides: <Object>[
          pendingBookingActionsCountProvider.overrideWith((ref, scope) async {
            countFetches++;
            return 1;
          }),
        ],
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-booking-card-review-sig')),
        findsNothing,
        reason: 'precondition — the patch ran',
      );
      expect(countFetches, 2, reason: 'initial fetch + one invalidation');
    });

    testWidgets('a row «Відгук» tap that pops true refetches the '
        'pending-actions count (_openReview)', (WidgetTester tester) async {
      stubList(<Booking>[
        _booking(
          id: 'row',
          status: BookingStatus.completed,
          providerCanReviewClient: true,
        ),
      ]);
      int countFetches = 0;
      final GoRouter router = GoRouter(
        initialLocation: '/archive',
        routes: <RouteBase>[
          GoRoute(
            path: '/archive',
            builder: (BuildContext context, GoRouterState state) =>
                MasterArchiveScreen(reviewRouteBuilder: (_) => '/review-stub'),
          ),
          GoRoute(
            path: '/review-stub',
            builder: (BuildContext context, GoRouterState state) => Scaffold(
              body: TextButton(
                key: const Key('review-stub-pop'),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('done'),
              ),
            ),
          ),
        ],
      );
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          screenProtectionProvider.overrideWithValue(_NoOpScreenProtection()),
          bookingRepositoryProvider.overrideWithValue(repo),
          masterServiceCatalogProvider.overrideWith(
            (ref) async => const <MasterService>[],
          ),
          pendingBookingActionsCountProvider.overrideWith((ref, scope) async {
            countFetches++;
            return 1;
          }),
        ],
      );
      await tester.pumpUntilFound(
        find.byKey(const Key('master-archive-screen')),
      );
      final sub =
          ProviderScope.containerOf(
            tester.element(find.byType(MasterArchiveScreen)),
          ).listen(
            pendingBookingActionsCountProvider(
              const PendingActionsScope.me(asMaster: false),
            ),
            (_, _) {},
          );
      addTearDown(sub.close);
      await tester.pumpAndSettle();
      expect(countFetches, 1, reason: 'precondition — one initial fetch');

      await tester.tap(find.byKey(const Key('master-booking-card-review-row')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('review-stub-pop')));
      await tester.pumpAndSettle();

      expect(countFetches, 2);
    });

    testWidgets('TERMINATION — applying the patch does not spin the frame '
        'loop: the regroup runs exactly once more, never once per frame', (
      WidgetTester tester,
    ) async {
      stubList(<Booking>[
        _booking(
          id: 'reviewed-earlier',
          status: BookingStatus.completed,
          providerCanReviewClient: true,
        ),
      ]);

      await pumpWithSeededSignal(tester, (ProviderContainer container) {
        container
            .read(clientReviewSignalProvider.notifier)
            .markReviewed('reviewed-earlier');
      });
      await tester.pumpAndSettle();

      final int afterPatch = debugGroupArchiveByKyivDayCallCount;
      expect(
        afterPatch,
        2,
        reason:
            'one regroup for the initial data build, one for the patched '
            'items list — and no more',
      );

      // Any number of further frames must add nothing: the pending-id filter
      // skips rows already at `providerCanReviewClient == false`, so no
      // further `markClientReviewed` (and therefore no further items
      // re-allocation, and no further regroup) can be scheduled.
      // Bare frame pumps, no fixed wait: the regression this guards against
      // (an items rewrite scheduled from every build) would fire on the very
      // next frame, so frame COUNT is the right axis, not elapsed time.
      for (int i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(
        debugGroupArchiveByKyivDayCallCount,
        afterPatch,
        reason:
            'dropping the `providerCanReviewClient` term from the pending '
            "filter would rewrite `items` on every build — spinning the "
            'frame loop AND defeating the identity memo',
      );
    });

    testWidgets(
      'RE-ARM — a signalled row that arrives LATER, on a loadMore page, is '
      'patched too, and the patch still terminates in one extra regroup '
      '(mobile-perf INFO, 2026-08-17 cycle 3)',
      (WidgetTester tester) async {
        // The gap this closes: the build-time patch is derived from the rows
        // the screen currently HOLDS, so an id sitting in the signal set while
        // its row is still unfetched produces an EMPTY pending set and
        // schedules nothing. Everything then rests on the next build (the one
        // the appended page triggers) re-deriving that set from the NEW rows.
        // Nothing pinned that re-derivation, so a "compute the pending set
        // once" optimisation — or hoisting it out of `build` into `initState`
        // — would leave a stale «Відгук» CTA on every paged-in reviewed row and
        // stay green everywhere else.
        stubByPage(<int, List<Booking>>{
          0: <Booking>[
            _booking(
              id: 'onscreen',
              status: BookingStatus.completed,
              providerCanReviewClient: true,
            ),
          ],
          1: <Booking>[
            _booking(
              id: 'paged-in',
              status: BookingStatus.completed,
              providerCanReviewClient: true,
            ),
          ],
        }, totalPages: 2);

        await pumpWithSeededSignal(tester, (ProviderContainer container) {
          container
              .read(clientReviewSignalProvider.notifier)
              .markReviewed('paged-in');
        });
        // NOT `pumpAndSettle`: `hasMore` is true here, so the list carries a
        // trailing `MyBookingsLoadMoreSpinner` whose indeterminate
        // `CircularProgressIndicator` never stops — the same hazard [pump]'s
        // own note describes for `BookingsSkeleton`.
        await tester.pumpUntilFound(
          find.byKey(const Key('master-booking-card-onscreen')),
        );

        expect(
          find.byKey(const Key('master-booking-card-paged-in')),
          findsNothing,
          reason:
              'precondition — the signalled row is NOT loaded yet, so the '
              'first build has nothing to patch',
        );
        expect(
          find.byKey(const Key('master-booking-card-review-onscreen')),
          findsOneWidget,
          reason:
              'precondition — the un-signalled page-0 row shows its CTA, so '
              'the CTA gate itself is working',
        );
        final int afterFirstPage = debugGroupArchiveByKyivDayCallCount;
        expect(
          afterFirstPage,
          1,
          reason:
              'one regroup for the initial page, and NO patch regroup — the '
              'signalled id matched no loaded row',
        );

        // The page lands. Driven through the notifier rather than a scroll
        // gesture on purpose: the scroll→loadMore wiring is pinned by the
        // auto-continue group above, and what is under test here is what the
        // screen does with the rows once they ARRIVE.
        await ProviderScope.containerOf(
              tester.element(find.byType(MasterArchiveScreen)),
            )
            .read(masterArchiveProvider(MasterArchiveQuery.of()).notifier)
            .loadMore();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-paged-in')),
          findsOneWidget,
          reason: 'the appended page really did render',
        );
        expect(
          find.byKey(const Key('master-booking-card-review-paged-in')),
          findsNothing,
          reason:
              'THE RE-ARM — the pending set is re-derived from the newly '
              'appended rows, so the row arrives with its CTA already dropped',
        );
        expect(
          find.byKey(const Key('master-booking-card-review-onscreen')),
          findsOneWidget,
          reason:
              'SIBLING IMMUTABILITY across the merge — the un-signalled row '
              'that was already on screen keeps its CTA',
        );

        final int afterPatch = debugGroupArchiveByKyivDayCallCount;
        expect(
          afterPatch,
          afterFirstPage + 2,
          reason:
              'exactly two more regroups: one for the appended items list, one '
              'for the patched one. A third would mean the patch re-entered',
        );
        for (int i = 0; i < 5; i++) {
          await tester.pump();
        }
        expect(
          debugGroupArchiveByKyivDayCallCount,
          afterPatch,
          reason:
              'and it TERMINATES — the patched row no longer satisfies the '
              'pending filter, so no further frame schedules anything',
        );
      },
    );

    testWidgets('FAIL-CLOSED — a signalled id whose row the server ALREADY '
        'reports as not reviewable stays without a CTA; the signal can never '
        'move the flag back to true', (WidgetTester tester) async {
      stubList(<Booking>[
        // Server says: already reviewed.
        _booking(id: 'already', status: BookingStatus.completed),
      ]);

      await pumpWithSeededSignal(tester, (ProviderContainer container) {
        container
            .read(clientReviewSignalProvider.notifier)
            .markReviewed('already');
      });
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-booking-card-already')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('master-booking-card-review-already')),
        findsNothing,
        reason:
            'the only direction this mechanism may move the flag is '
            'true → false; a signal must never resurrect a CTA',
      );
      expect(
        debugGroupArchiveByKyivDayCallCount,
        1,
        reason:
            'and it must not even rewrite `items` to do nothing — the row is '
            'already false, so there is no pending id at all',
      );
    });
  });

  // ───────────────────────────────────────────────────────────────────────────
  // mobile-security LOW (phase 342 QA pass) — the `skipLoadingOnReload`
  // FAIL-SAFE, pinned.
  //
  // `master_archive_screen.dart`'s comment above `async.when` says the flag is
  // provably inert here because "`MasterArchiveNotifier.build` only ever
  // `ref.read`s … so it has zero dependencies and `isReloading` can never be
  // true". Phase 342 FALSIFIED that: `build()` now `ref.watch`es
  // `authProvider.select(authUserIdOrNull)` (`master_archive_notifier.dart`),
  // which is exactly the trigger `skipLoadingOnRefresh` does NOT cover.
  //
  // Today's behaviour is correct BY ACCIDENT — there is no flag, so an
  // identity-change reload paints the skeleton. If someone re-adds
  // `skipLoadingOnReload: true` trusting that stale comment, the PREVIOUS
  // ACCOUNT'S ROWS would keep painting across the session boundary — and once
  // phase 343 hands this same screen a `salonId`, those rows are client names
  // across the whole salon roster. This test is the standing guard that makes
  // re-adding the flag go RED.
  //
  // Mutation-verified: adding `skipLoadingOnReload: true` to the `async.when`
  // turns this test red (the skeleton never appears and `session-1-row` keeps
  // rendering); removing it again turns it green.
  // ───────────────────────────────────────────────────────────────────────────
  group('session-boundary reload is NOT seamless (mobile-security LOW, phase '
      '342)', () {
    testWidgets('an IDENTITY CHANGE repaints the skeleton — the previous '
        'account\'s rows never survive the reload', (
      WidgetTester tester,
    ) async {
      final _SettableAuthNotifier auth = _SettableAuthNotifier();

      // Page 0 for session 1 resolves immediately; the identity-change reload
      // is held PENDING, because against an immediately-resolving stub no
      // frame would ever OBSERVE the reload and the assertions below would be
      // vacuous in both directions.
      final List<Completer<PageResponse<Booking>>> fetches =
          <Completer<PageResponse<Booking>>>[];
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) {
        final Completer<PageResponse<Booking>> c =
            Completer<PageResponse<Booking>>();
        fetches.add(c);
        if (fetches.length == 1) {
          c.complete(
            _page(<Booking>[
              _booking(id: 'session-1-row', status: BookingStatus.completed),
            ]),
          );
        }
        return c.future;
      });

      await pump(tester, auth: () => auth);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('session-1-row')),
        findsOneWidget,
      );

      auth.emit(
        const AuthSession.authenticated(
          user: User(
            id: 'master-archive-test-2',
            email: 'other@beautica.ua',
            role: UserRole.independentMaster,
            firstName: 'Ірина',
            lastName: 'Інша',
          ),
          accessToken: 'tok-2',
        ),
      );

      // Deliberately NOT `pumpAndSettle` — `BookingsSkeleton` runs a PERPETUAL
      // breathe animation, so a settle would hang rather than fail.
      for (int frame = 0; frame < 8; frame++) {
        await tester.pump();
        expect(
          find.byKey(const ValueKey<String>('session-1-row')),
          findsNothing,
          reason:
              'frame $frame after the identity change: the signed-out '
              'account\'s booking rows must not keep painting. If this fails, '
              '`skipLoadingOnReload: true` is back on this screen\'s '
              '`async.when` — see this group\'s header',
        );
      }
      expect(
        find.byKey(const Key('master-archive-skeleton')),
        findsOneWidget,
        reason: 'the identity-change reload renders the loading branch',
      );
      expect(
        fetches,
        hasLength(2),
        reason:
            'the identity change really did trigger a reload and it really is '
            'still pending across every frame above — otherwise the loop '
            'proved nothing',
      );

      // And the NEW session\'s rows are what lands, not the old ones.
      fetches.last.complete(
        _page(<Booking>[
          _booking(id: 'session-2-row', status: BookingStatus.declined),
        ]),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('session-2-row')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('session-1-row')), findsNothing);
    });
  });

  group('teammate filter section — absent on «Архів»', () {
    // 2026-09-18 (mobile-qa LOW) — the salon board's «Майстер» section is
    // driven entirely by `BookingsFilterSheet.masters`. `master_archive_screen
    // .dart` calls `BookingsFilterSheet.show` DIRECTLY (no
    // `BookingsDiscoveryView` in between, so no `showMasterFilter` flag to
    // read) and passes no roster at all — it has none. Nothing pinned that:
    // `bookings_filter_sheet_test.dart` pins the sheet's own empty-roster
    // rule, but not that THIS screen keeps feeding it an empty roster.
    //
    // Asserted on the RENDERED sheet — there is no constructor field to read
    // here even if a field read were acceptable, since the roster is an
    // argument to a `show()` call made inside an async handler.
    //
    // Located by KEY, never by the section's Cyrillic label:
    // `scripts/forbid_cyrillic_finder.sh` bans a Cyrillic literal inside a
    // `find.text(...)` argument across `test/**`.
    testWidgets(
      'opening the filter sheet renders the status section but NO teammate '
      'section',
      (WidgetTester tester) async {
        stubList(<Booking>[
          _booking(id: 'b1', status: BookingStatus.completed),
        ]);

        await pump(tester);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();

        // POSITIVE CONTROL — the sheet genuinely opened and built its other
        // sections, so the absence assertion below cannot pass vacuously on a
        // sheet that never mounted.
        expect(
          find.byKey(const Key('master-bookings-filter-sheet')),
          findsOneWidget,
          reason: 'the sheet is genuinely mounted',
        );
        expect(
          find.byKey(const Key('master-bookings-filter-section-status')),
          findsOneWidget,
          reason:
              'the sheet rendered its sections — so an absent teammate '
              'section below means ABSENT, not "never built"',
        );

        expect(
          find.byKey(const Key('master-bookings-filter-section-master')),
          findsNothing,
          reason:
              '«Архів» has no roster whatsoever; this fails the moment '
              '`master_archive_screen.dart` starts passing a non-empty '
              '`masters:` to `BookingsFilterSheet.show`',
        );
      },
    );
  });

  // ==========================================================================
  // Phase 343 — the SALON host: a third mount of this same screen, reached by
  // three additive parameters and nothing else.
  // ==========================================================================
  group('phase 343 — the salon host', () {
    const String kSalonId = 'salon-9';

    final List<MasterService> catalogue = <MasterService>[
      const MasterService(
        id: 's-1',
        serviceDefId: 'def-s-1',
        name: 'Манікюр з покриттям',
        durationMinutes: 60,
      ),
    ];

    /// Stubs the SALON read and captures every invocation, so the assertions
    /// below can read the ARGUMENTS the repository was actually called with
    /// rather than a field of the widget
    /// (`project_widget_field_assertion_is_vacuous`).
    void stubSalonList(List<Booking> items) {
      when(
        () => repo.getSalonBookings(
          salonId: any(named: 'salonId'),
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          from: any(named: 'from'),
          to: any(named: 'to'),
          masterId: any(named: 'masterId'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((_) async => _page(items));
    }

    Booking bookingBy(
      String id,
      String first,
      String last, {
      bool providerCanReviewClient = false,
    }) =>
        _booking(
          id: id,
          status: BookingStatus.completed,
          providerCanReviewClient: providerCanReviewClient,
        ).copyWith(
          masterId: 'm-$first',
          masterFirstName: first,
          masterLastName: last,
        );

    testWidgets(
      'SCOPE — `salonId` reaches the REPOSITORY as the salon read; the '
      '"mine" endpoint is never touched',
      (WidgetTester tester) async {
        stubList(<Booking>[]);
        stubSalonList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(
            salonId: kSalonId,
            showServiceFilter: false,
          ),
        );
        await tester.pumpAndSettle();

        // The query IS the family key, so the only honest place to observe
        // the scope is the call the notifier made through it. A screen that
        // merely held `salonId` in a field would fail here.
        final VerificationResult call = verify(
          () => repo.getSalonBookings(
            salonId: captureAny(named: 'salonId'),
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            masterId: any(named: 'masterId'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        );
        expect(call.captured.single, kSalonId);
        verifyNever(
          () => repo.getMyBookings(
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            serviceIds: any(named: 'serviceIds'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        );
      },
    );

    testWidgets('ATTRIBUTION — two rows performed by DIFFERENT masters render '
        'different names; a hardcoded or row-wide attribution fails here', (
      WidgetTester tester,
    ) async {
      stubSalonList(<Booking>[
        bookingBy('b1', 'Оля', 'Коваль'),
        bookingBy('b2', 'Дарина', 'Ткач'),
      ]);

      await pump(
        tester,
        screen: const MasterArchiveScreen(
          salonId: kSalonId,
          showServiceFilter: false,
          showMasterAttribution: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-booking-card-master-b1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('master-booking-card-master-b2')),
        findsOneWidget,
      );
      expect(
        (tester.widget<Text>(
          find.byKey(const Key('master-booking-card-master-b1')),
        )).data,
        'Оля',
      );
      expect(
        (tester.widget<Text>(
          find.byKey(const Key('master-booking-card-master-b2')),
        )).data,
        'Дарина',
      );
    });

    testWidgets(
      'the MASTER hosts stay unattributed on the SAME fixture — the flag is '
      'opt-in at the screen level too, not just at the card',
      (WidgetTester tester) async {
        stubList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(tester);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-master-b1')),
          findsNothing,
        );
        // Positive control: the row itself really did render.
        expect(find.byKey(const Key('master-booking-card-b1')), findsOneWidget);
      },
    );

    testWidgets(
      'FILTER — `showServiceFilter: false` drops the «Послуга» section while '
      'the status section stays reachable AND functional',
      (WidgetTester tester) async {
        stubList(<Booking>[]);
        stubSalonList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(
            salonId: kSalonId,
            showServiceFilter: false,
          ),
          // A non-empty catalogue, so an absent section means the FLAG cut
          // it — not that there was nothing to show. This is the anti-vacuity
          // half; the positive control below pumps the same catalogue with
          // the flag left at its default.
          services: catalogue,
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-bookings-filter-sheet')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-bookings-filter-section-status')),
          findsOneWidget,
          reason: 'the status half of the sheet is untouched by the flag',
        );
        expect(
          find.byKey(const Key('master-bookings-filter-section-service')),
          findsNothing,
        );

        // FUNCTIONAL, not merely present: ticking a status group and applying
        // must re-key the provider and re-read the salon endpoint.
        await tester.tap(
          find.byKey(
            Key(
              'master-bookings-filter-status-'
              '${BookingStatusFilterGroup.completed.name}',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('master-bookings-filter-apply')));
        await tester.pumpAndSettle();

        verify(
          () => repo.getSalonBookings(
            salonId: any(named: 'salonId'),
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            masterId: any(named: 'masterId'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        ).called(greaterThan(1));
      },
    );

    testWidgets(
      'POSITIVE CONTROL — the same catalogue DOES render a «Послуга» section '
      'on a master host, so the absence above is the flag and nothing else',
      (WidgetTester tester) async {
        stubList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(tester, services: catalogue);
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-bookings-filter-section-service')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '«Відгук» follows the SERVER flag on the salon host too — never the '
      'role, and never the scope',
      (WidgetTester tester) async {
        stubSalonList(<Booking>[
          bookingBy('yes', 'Оля', 'Коваль', providerCanReviewClient: true),
          bookingBy('no', 'Дарина', 'Ткач'),
        ]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(
            salonId: kSalonId,
            showServiceFilter: false,
            showMasterAttribution: true,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-review-yes')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-booking-card-review-no')),
          findsNothing,
        );
      },
    );

    // ========================================================================
    // mobile-qa 2026-09-19 — the three parameters are ORTHOGONAL by decision
    // (343 D1), and nothing above pinned that. EVERY authored test binds the
    // two render flags 1:1 with `salonId`, so deriving either one FROM the
    // scope — the exact refactor D1 forbids, and the one that would force a
    // future scope to fork this screen — passed the whole suite.
    //
    // MEASURED 2026-09-19 against the authored suite (48 tests, all green):
    //   * `showMasterAttribution: widget.showMasterAttribution` replaced with
    //     `widget.salonId != null`            -> 48/48 STILL GREEN;
    //   * both `widget.showServiceFilter` reads in `_applyFilters` replaced
    //     with `widget.salonId == null`       -> 48/48 STILL GREEN.
    // Each of the four tests below turns one of those two red.
    // ========================================================================

    testWidgets(
      'ORTHOGONAL (343 D1) — attribution is the FLAG, not the scope: the '
      '«mine» scope with the flag ON does attribute',
      (WidgetTester tester) async {
        stubList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(showMasterAttribution: true),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-master-b1')),
          findsOneWidget,
        );
        // The scope really was «mine» — otherwise this would be passing for
        // the very reason it exists to rule out.
        verifyNever(
          () => repo.getSalonBookings(
            salonId: any(named: 'salonId'),
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            from: any(named: 'from'),
            to: any(named: 'to'),
            masterId: any(named: 'masterId'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        );
      },
    );

    testWidgets(
      'ORTHOGONAL (343 D1) — and the SALON scope with the flag left at its '
      'default does NOT attribute',
      (WidgetTester tester) async {
        stubSalonList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(
            salonId: kSalonId,
            showServiceFilter: false,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-booking-card-master-b1')),
          findsNothing,
        );
        // Positive control: the salon-scoped row itself rendered, and the
        // fixture it rendered from does carry a master name.
        expect(find.byKey(const Key('master-booking-card-b1')), findsOneWidget);
      },
    );

    testWidgets(
      'ORTHOGONAL (343 D3) — the service facet is the FLAG, not the scope: '
      '«mine» with `showServiceFilter: false` drops the «Послуга» section',
      (WidgetTester tester) async {
        stubList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(showServiceFilter: false),
          services: catalogue,
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-bookings-filter-section-service')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-bookings-filter-section-status')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'the SALON host never BUILDS `masterServiceCatalogProvider` — the '
      'skipped read is a skipped FETCH, which no rendered assertion can see',
      (WidgetTester tester) async {
        final List<int> builds = <int>[];
        stubSalonList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(
            salonId: kSalonId,
            showServiceFilter: false,
          ),
          services: catalogue,
          catalogueBuilds: builds,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();

        expect(
          builds,
          isEmpty,
          reason:
              'the owner fetched a master service catalogue they have no use '
              'for — `_applyFilters` read the provider before gating on the '
              'flag',
        );
      },
    );

    testWidgets(
      'POSITIVE CONTROL — a master host DOES build it, so the emptiness '
      'above is the flag and not a dead override',
      (WidgetTester tester) async {
        final List<int> builds = <int>[];
        stubList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(tester, services: catalogue, catalogueBuilds: builds);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();

        expect(builds, hasLength(1));
      },
    );

    testWidgets(
      'THE FACET FLAG IS THE GUARD — turn it on for a salon scope and '
      "`MasterArchiveQuery.of`'s ArgumentError is genuinely reachable",
      (WidgetTester tester) async {
        // `_query`'s doc calls the forbidden salon+serviceIds combination
        // "not a latent crash here" because the salon host offers no service
        // facet. That is an argument, and this is the measurement behind it:
        // the SAME screen, with the SAME salon scope, differing ONLY in
        // `showServiceFilter`, does reach the throw. So the flag is load-
        // bearing rather than cosmetic, and the three tests above — which
        // pin that the route passes it — are guarding a real edge.
        stubSalonList(<Booking>[bookingBy('b1', 'Оля', 'Коваль')]);

        await pump(
          tester,
          screen: const MasterArchiveScreen(salonId: kSalonId),
          services: catalogue,
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('master-bookings-filter-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('master-bookings-filter-section-service')),
          findsOneWidget,
          reason: 'the misconfiguration under test did not materialise',
        );

        await tester.tap(
          find.byKey(
            Key('master-bookings-filter-service-${catalogue.single.id}'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('master-bookings-filter-apply')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isA<ArgumentError>());
      },
    );
  });

  // ═════════════════════════════════════════════════════════════════════════
  // mobile-qa (2026-09-20) — LOAD-MORE RETRY STORM on the raw ScrollController
  //
  // `_onScroll` (`master_archive_screen.dart:421-429`) fires `loadMore()` on
  // EVERY scroll notification whose position is within `_loadMoreThreshold`
  // (320 px) of the bottom, gated only on `_hasMore && !_isLoadingMore` —
  // both of which are mirrored off the async snapshot in `build()`
  // (`:880-881`).
  //
  // `MasterArchiveNotifier.loadMore`'s failure arm
  // (`master_archive_notifier.dart:506-510`) writes
  // `copyWith(isLoadingMore: false)` and deliberately leaves `hasMore`
  // untouched — so a FAILED page re-opens the gate while the position is
  // still past the threshold. The next scroll notification re-fires, fails,
  // re-opens, and so on: an unbounded fetch storm against a backend that is
  // very often failing precisely because it is rate-limiting this user
  // (backend PR #130 put a shared 60/min budget on this exact route).
  //
  // WHY THE EXISTING COVERAGE MISSES IT. `master_archive_notifier_test.dart`
  // has «a FAILED salon load-more leaves the already-rendered list intact and
  // clears isLoadingMore» (:1730) and its «mine» twin (:713), but both call
  // `loadMore()` ONCE and neither asserts on `hasMore` afterwards. Every
  // load-more test in THIS file drives the notifier directly through
  // `ProviderContainer` (see the date-group-header test above, which says so
  // explicitly) — so `_onScroll` itself, the component that actually decides
  // HOW MANY times `loadMore()` is called, has never been driven by a real
  // gesture in either tier.
  //
  // COUNTING IS AT THE REPOSITORY, not at the notifier: the notifier's
  // in-flight guard collapses same-frame re-entry, so a notifier-level call
  // count would under-report. What costs the user (and the limiter) is
  // round-trips, and that is what `pageOneAttempts` counts.
  group('load-more retry storm (raw ScrollController re-arm)', () {
    late int pageOneAttempts;

    /// Page 0 lands with enough rows to overflow the 800x600 test viewport
    /// and reports `hasMore`; every page past it FAILS, for ever.
    void stubFailingSecondPage() {
      pageOneAttempts = 0;
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer((Invocation invocation) async {
        final int page = invocation.namedArguments[#page] as int;
        if (page > 0) {
          pageOneAttempts++;
          // ASYNC throw, not `thenThrow`. A synchronous throw would resolve
          // before the notifier's `state = AsyncData(isLoadingMore: true)`
          // had a frame to be observed, which is not how a real Dio failure
          // arrives and would change the re-arm timing under test.
          throw const NetworkFailure();
        }
        return PageResponse<Booking>(
          items: <Booking>[
            for (int i = 0; i < 12; i++)
              _booking(id: 'p0-$i', status: BookingStatus.completed),
          ],
          page: 0,
          totalPages: 4,
          totalElements: 40,
        );
      });
    }

    /// Drags the list to its bottom and keeps it there for [frames] frames —
    /// the shape of a user who has hit the end of the list and is still
    /// nudging it, which is exactly when `_onScroll` re-fires.
    Future<void> holdAtBottom(WidgetTester tester, {int frames = 12}) async {
      final Finder scrollable = find.byType(Scrollable).first;
      // A single large drag lands the position past the 320 px threshold.
      await tester.drag(scrollable, const Offset(0, -4000));
      for (int i = 0; i < frames; i++) {
        // fixed-wait-ok: this is not waiting FOR anything — it is ADVANCING
        // the physics simulation one display frame at a time, because the
        // quantity under measurement IS "fetches per frame of overscroll
        // settle". `pumpUntilFound` would defeat the measurement outright:
        // there is no awaited state to appear, and pumping until one did
        // would make the frame count (and therefore the storm size) depend on
        // machine speed. 16 ms is the frame period, not a guess at a
        // duration.
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    // ── CLAMPING (Android / Linux / Windows — the shipping defaults) ──
    //
    // GREEN today, and it is NOT a formality: it is the control that makes
    // the iOS measurement below mean something. `ClampingScrollPhysics`
    // parks the position exactly at `maxScrollExtent`, so the controller
    // stops notifying and the re-arm has nothing to fire it. One failed
    // fetch per NEW gesture — survivable.
    testWidgets(
      'clamping physics: a failed load-more costs exactly one fetch per '
      'gesture',
      (WidgetTester tester) async {
        stubFailingSecondPage();
        await pump(tester);
        await tester.pumpUntilFound(find.byKey(const ValueKey<String>('p0-0')));

        await holdAtBottom(tester);

        // POSITIVE CONTROL first: without this, a harness where the drag
        // never crossed the threshold (a viewport too tall, a scrollable
        // that never overflowed) would pass the bound assertion below
        // vacuously, having issued ZERO attempts.
        expect(
          pageOneAttempts,
          greaterThanOrEqualTo(1),
          reason:
              'harness precondition: the gesture must actually cross '
              '_loadMoreThreshold and fire loadMore at least once',
        );

        expect(
          pageOneAttempts,
          1,
          reason:
              'under clamping physics the position comes to rest AT '
              'maxScrollExtent, so the controller stops notifying and the '
              're-arm never fires again. A regression that made even this '
              'configuration storm must turn this RED.',
        );
      },
    );

    // ── BOUNCING (iOS — a live target: `beautica-mobile/ios/` exists, and
    //    `BouncingScrollPhysics` is named explicitly in 12+ lib/ screens) ──
    //
    // The archive list is `AlwaysScrollableScrollPhysics()` with NO parent
    // (`master_archive_screen.dart:965,971,1025,1051,1084`), so `applyTo`
    // chains it onto whatever the ambient `ScrollConfiguration` supplies —
    // bouncing on iOS. An overscroll bounce keeps the position CHANGING for
    // the whole settle, so `_onScroll` fires on every one of those frames,
    // and each failed `loadMore` re-opens the gate before the next.
    //
    // MEASURED on this branch (2026-09-20, flutter-tester 800x600, page 1
    // failing with NetworkFailure):
    //     one drag-to-bottom ................  12 fetches
    //     one fling .........................  109 fetches
    //     four flings .......................  556 fetches
    //     ~10 gestures total ................  687 fetches
    // Against backend PR #130's shared 60/min per-user budget, a single
    // flick spends the user's entire minute — and the 429 that follows maps
    // to `UnknownFailure` with `Retry-After` discarded
    // (`test/core/network/salon_board_429_contract_test.dart`), so the
    // screen cannot even render a cooldown. The two defects compound.
    //
    // UN-SKIPPED AND GREEN (2026-09-20). This was the ACCEPTANCE GATE for the
    // mobile-security HIGH on `master_archive_screen.dart:420-429`; the fix
    // is `MasterArchiveState.retryNotBefore`, consulted by BOTH
    // `_MasterArchiveScreenState._onScroll` and
    // `MasterArchiveNotifier.loadMore`, so a failed page parks the tail for
    // `kLoadMoreFailureBackoff` (or the server's own `Retry-After`) instead
    // of re-arming itself once per frame. Measured RED at 12 before the fix
    // and 1 after, with the clamping control above still green.
    testWidgets(
      'bouncing physics: a failed load-more must not re-arm a fetch storm '
      'during the overscroll settle',
      (WidgetTester tester) async {
        // Cleared inside the BODY, not via `addTearDown`:
        // `TestWidgetsFlutterBinding._verifyInvariants` runs
        // `debugAssertAllFoundationVarsUnset` at the end of the test body,
        // BEFORE tear-downs, so an `addTearDown` reset fails the test with
        // "the value of a foundation debug variable was changed by the test"
        // even when everything under assertion passed. (Found the moment this
        // test was un-skipped — it had never actually run.) `try/finally` so
        // a failed expectation still restores it for the next test.
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          stubFailingSecondPage();
          await pump(tester);
          await tester.pumpUntilFound(
            find.byKey(const ValueKey<String>('p0-0')),
          );

          await holdAtBottom(tester);

          expect(
            pageOneAttempts,
            greaterThanOrEqualTo(1),
            reason:
                'harness precondition: the gesture must cross '
                '_loadMoreThreshold at least once',
          );
          expect(
            pageOneAttempts,
            lessThanOrEqualTo(2),
            reason:
                'a failed page must not re-arm itself once per frame. '
                '`loadMore`\'s catch arm clears isLoadingMore and leaves '
                'hasMore true, so every scroll notification past the '
                'threshold re-fires the same failing fetch for the whole '
                'bounce settle. Fix by remembering the failure (a cooldown '
                'deadline cleared by a landed page / refresh / filter '
                'change), not by clearing hasMore — clearing hasMore also '
                'kills the «Завантажити ще» affordance.',
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'the notifier leaves hasMore true after a failed load-more — the '
      're-arm mechanism, pinned at its source',
      (WidgetTester tester) async {
        stubFailingSecondPage();
        await pump(tester);
        await tester.pumpUntilFound(find.byKey(const ValueKey<String>('p0-0')));

        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(MasterArchiveScreen)),
        );
        final MasterArchiveQuery query = MasterArchiveQuery.of(
          statuses: const <BookingStatus>{},
          serviceIds: const <String>{},
        );

        await container.read(masterArchiveProvider(query).notifier).loadMore();
        await tester.pump();

        final MasterArchiveState after = container
            .read(masterArchiveProvider(query))
            .requireValue;

        expect(pageOneAttempts, 1, reason: 'exactly one page-1 round trip');
        expect(
          after.isLoadingMore,
          isFalse,
          reason: 'the spinner must clear — existing, unchanged behaviour',
        );
        // THIS is what makes `_onScroll`\'s gate re-open. Asserted here, at
        // the notifier, so a fix that bounds the storm in the SCREEN still
        // documents the notifier contract it is compensating for — and a fix
        // that instead clears `hasMore` turns this RED and must say so.
        expect(
          after.hasMore,
          isTrue,
          reason:
              'GROUND TRUTH: the failure arm leaves hasMore untouched, which '
              'is precisely what re-opens _onScroll\'s gate. If a fix clears '
              'it here instead, update this and the storm test together.',
        );

        // ── THE FAILURE IS NOW REMEMBERED (updated with the fix, 2026-09-20)
        //
        // This block used to assert the OPPOSITE — `pageOneAttempts == 2`,
        // "nothing in the notifier remembers that page 1 just failed" — and
        // that was the DEFECT stated as ground truth, not a contract worth
        // keeping. `MasterArchiveState.retryNotBefore` is the memory: a
        // failed page parks the tail for `kLoadMoreFailureBackoff` (or the
        // server's own `Retry-After` on a `SalonBoardRateLimitedFailure`), so
        // an immediate identical call is a no-op at the NOTIFIER, not merely
        // at the screen's scroll listener. The two assertions above are
        // unchanged and still green: `hasMore` stays `true` (the
        // «Завантажити ще» affordance survives) and the spinner still clears.
        expect(
          after.retryNotBefore,
          isNotNull,
          reason:
              'the failure arm must record a cooldown deadline — that is what '
              'both _onScroll and loadMore consult',
        );
        expect(
          // The screen's own clock is un-overridden in this harness, so the
          // deadline was built from `DateTime.now` too — one clock, both
          // halves. The question asked is "is this deadline still in the
          // future", which no zone conversion changes; no calendar DAY is
          // resolved here, so `kyivToday` would be the wrong tool.
          // instant-ok: an absolute-instant comparison against a deadline.
          after.isRetryBlockedAt(DateTime.now()),
          isTrue,
          reason:
              'the recorded deadline must actually be in the future right '
              'after the failure, or the gate is inert',
        );

        await container.read(masterArchiveProvider(query).notifier).loadMore();
        await tester.pump();
        expect(
          pageOneAttempts,
          1,
          reason:
              'the notifier remembers that page 1 just failed, so an '
              'identical call inside the cooldown must NOT re-issue it',
        );
      },
    );
  });

  // ═════════════════════════════════════════════════════════════════════════
  // REGRESSION (fix/archive-reload-pagination-stall, 2026-11-05) — «Виконано»
  // on a row PAST page 0 left the tail spinner on screen for ever.
  //
  // The post-close `ref.invalidate(masterArchiveProvider)` rebuilds to page 0
  // only. The scroll offset clamps to the shorter list WITHOUT notifying
  // listeners, so the viewport rests on `MyBookingsLoadMoreSpinner`, and under
  // clamping physics a further downward drag moves no pixels — `_onScroll`,
  // then the only `loadMore` trigger, never ran again. The fix is the
  // post-frame fill check in the `data:` branch of `master_archive_screen.dart`.
  //
  // Mutation-verified 2026-11-05: deleting that `addPostFrameCallback` block
  // turns both tests below RED at the "page 1 refetched with no gesture"
  // assertion; restored byte-identical (md5 checked).
  // ═════════════════════════════════════════════════════════════════════════
  group('«Виконано» past page 0 — the reload must refill, not strand the '
      'tail spinner', () {
    const String kSalonId = 'salon-9';
    const int kPageSize = 20;
    const int kTotalPages = 3;
    const String kTarget = 'p1-5';

    late List<int> requestedPages;
    // Armed right before the close confirm: the NEXT page-1 request (the
    // refill) is parked here, so the stranded-spinner frame is OBSERVABLE
    // instead of resolving inside the same pump.
    late bool holdNextPageOne;
    late Completer<void> releaseHeldPageOne;
    // Armed right before the close confirm by the FAILURE test: every page-1
    // request from then on fails asynchronously (a real Dio failure is never
    // synchronous — see M13), until [failPageOne] is cleared.
    late bool failPageOne;

    Future<PageResponse<Booking>> answer(Invocation invocation) async {
      final int page = invocation.namedArguments[#page] as int;
      requestedPages.add(page);
      if (page == 1 && failPageOne) throw const NetworkFailure();
      if (page == 1 && holdNextPageOne) {
        holdNextPageOne = false;
        await releaseHeldPageOne.future;
      }
      return PageResponse<Booking>(
        items: <Booking>[
          for (int i = 0; i < kPageSize; i++)
            _booking(
              id: 'p$page-$i',
              status: BookingStatus.confirmed,
              awaitingClosure: true,
            ),
        ],
        page: page,
        totalPages: kTotalPages,
        totalElements: kPageSize * kTotalPages,
      );
    }

    void reset() {
      requestedPages = <int>[];
      holdNextPageOne = false;
      failPageOne = false;
      releaseHeldPageOne = Completer<void>();
      when(() => repo.completeBooking(kTarget)).thenAnswer((_) async {});
    }

    void stubMine() {
      reset();
      when(
        () => repo.getMyBookings(
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          serviceIds: any(named: 'serviceIds'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer(answer);
    }

    void stubSalon() {
      reset();
      when(
        () => repo.getSalonBookings(
          salonId: kSalonId,
          statuses: any(named: 'statuses'),
          partition: any(named: 'partition'),
          from: any(named: 'from'),
          to: any(named: 'to'),
          masterId: any(named: 'masterId'),
          sort: any(named: 'sort'),
          page: any(named: 'page'),
        ),
      ).thenAnswer(answer);
    }

    /// Explicit 16 ms frames until [done] holds — never `pumpAndSettle`: the
    /// tail `CircularProgressIndicator` animates for ever, and a settle would
    /// fire no `Timer` either. Returns whether [done] was reached.
    Future<bool> pumpFramesUntil(
      WidgetTester tester,
      bool Function() done, {
      int maxFrames = 60,
    }) async {
      for (int i = 0; i < maxFrames && !done(); i++) {
        // fixed-wait-ok: advancing one display frame, polled against [done].
        await tester.pump(const Duration(milliseconds: 16));
      }
      return done();
    }

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byKey(const Key('master-archive-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    /// Lands page 0, drags in page 1, brings the page-1 [kTarget] row into
    /// view and opens its close dialog. Returns the [requestedPages] mark
    /// taken just before the confirm tap the caller fires.
    Future<int> openCloseDialogOnPageOneRow(WidgetTester tester) async {
      await tester.pumpUntilFound(find.byKey(const ValueKey<String>('p0-0')));
      expect(requestedPages, <int>[0]);

      // ── Page 1 via a real gesture. ──
      await tester.drag(
        find.byKey(const Key('master-archive-list')),
        const Offset(0, -4000),
      );
      expect(
        await pumpFramesUntil(tester, () => requestedPages.contains(1)),
        isTrue,
        reason: 'harness precondition: the drag must load page 1',
      );
      await tester.pump();
      expect(requestedPages, <int>[0, 1]);

      // ── Bring a PAGE-1 row into view and close it. ──
      final Finder target = find.byKey(
        const Key('master-booking-card-complete-$kTarget'),
      );
      await tester.scrollUntilVisible(
        target,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('master-archive-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(target);
      await tester.pump();
      expect(
        requestedPages,
        <int>[0, 1],
        reason:
            'harness precondition: reaching the page-1 row must not itself '
            'pull page 2, or the reload below starts from a different shape',
      );

      await tester.tap(target);
      await tester.pumpUntilFound(
        find.byKey(const Key('complete-booking-dialog')),
      );

      return requestedPages.length;
    }

    Future<void> runScenario(WidgetTester tester) async {
      final int mark = await openCloseDialogOnPageOneRow(tester);
      holdNextPageOne = true;
      await tester.tap(find.byKey(const Key('complete-booking-confirm')));

      // ── The reload lands page 0 only; the refill must follow by itself. ──
      final bool refilled = await pumpFramesUntil(
        tester,
        () => requestedPages.length >= mark + 2,
      );
      verify(() => repo.completeBooking(kTarget)).called(1);
      expect(
        requestedPages.sublist(mark),
        <int>[0, 1],
        reason:
            'after the page-0 reload, page 1 must be re-fetched with NO '
            'further gesture — the shrunk list left the viewport on the tail '
            'spinner, where no scroll notification will ever fire again',
      );
      expect(refilled, isTrue);

      // POSITIVE CONTROL: the refill is parked, so this is the exact frame
      // the bug left on screen for ever — the viewport resting on the tail.
      expect(
        find.byKey(const Key('my_bookings_load_more_spinner')),
        findsOneWidget,
        reason:
            'harness precondition: the reload must actually strand the '
            'viewport on the tail spinner, or the refill proves nothing',
      );
      final ScrollPosition stranded = position(tester);
      expect(stranded.pixels, stranded.maxScrollExtent);

      releaseHeldPageOne.complete();
      expect(
        await pumpFramesUntil(
          tester,
          () => find
              .byKey(const Key('my_bookings_load_more_spinner'))
              .evaluate()
              .isEmpty,
        ),
        isTrue,
        reason: 'the refilled page must push the tail spinner off screen',
      );
      expect(
        requestedPages.sublist(mark),
        <int>[0, 1],
        reason: 'one refill, deduped — not a fetch per frame',
      );

      // ── And the list scrolls again. ──
      final double before = position(tester).pixels;
      await tester.drag(
        find.byKey(const Key('master-archive-list')),
        const Offset(0, -300),
      );
      await tester.pump();
      expect(
        position(tester).pixels,
        greaterThan(before),
        reason: 'a downward drag must move the list after the refill',
      );
    }

    testWidgets(
      'MINE (independent master) — closing a page-1 row refetches page 1 '
      'with no gesture, clears the tail spinner, and the list scrolls again',
      (WidgetTester tester) async {
        stubMine();
        await pump(tester);
        await runScenario(tester);
      },
    );

    testWidgets(
      'SALON (owner, salon scope) — the same screen refills the same way '
      'through the salon read',
      (WidgetTester tester) async {
        stubSalon();
        await pump(
          tester,
          auth: _SalonOwnerAuthNotifier.new,
          screen: const MasterArchiveScreen(
            salonId: kSalonId,
            showServiceFilter: false,
            showMasterAttribution: true,
          ),
        );
        await runScenario(tester);
        verifyNever(
          () => repo.getMyBookings(
            statuses: any(named: 'statuses'),
            partition: any(named: 'partition'),
            serviceIds: any(named: 'serviceIds'),
            sort: any(named: 'sort'),
            page: any(named: 'page'),
          ),
        );
      },
    );

    // ── The refill FAILS ────────────────────────────────────────────────
    //
    // The fill check re-runs `_onScroll` after EVERY data build with
    // `hasMore && !isLoadingMore` — and a failed `loadMore` restores exactly
    // that shape. So a failing refill is the one input that could turn the
    // fill check into a once-per-frame fetch loop; `retryNotBefore` is what
    // must stop it. One clock for both halves (M15): `clockProvider` is pinned
    // to [fakeNow], advanced in lockstep with every pump, so the notifier's
    // deadline and `CooldownTicker`'s fake-async `Timer` agree.
    //
    // Mutation-verified 2026-11-05: `retryNotBefore: null` in
    // `MasterArchiveNotifier.loadMore`'s catch arm turns both tests below RED
    // with a page-1 request on EVERY frame (`[0, 1, 1, 1, …]`).
    //
    // When the cooldown elapses, the tail `MyBookingsRetryCooldown`'s
    // `onElapsed` re-runs the fill check post-frame, so page 1 is retried
    // automatically — no drag needed (the second test below pins that).
    late DateTime fakeNow;

    Future<void> advance(WidgetTester tester, Duration by) async {
      fakeNow = fakeNow.add(by);
      // fixed-wait-ok: advancing the fake clock and the fake-async zone
      // together by an exact amount — the quantity under test IS time.
      await tester.pump(by);
    }

    Future<int> closeWithFailingRefill(WidgetTester tester) async {
      // Seeded from the host clock (noon UTC of today) so the start can never
      // go stale. Every fixture booking is dated 2000, so any present-day
      // instant reads them as past.
      // instant-ok: this read only SEEDS the pinned clock below; no fixture is derived from it, so app and fixtures share one clock.
      final DateTime hostNow = DateTime.now().toUtc();
      fakeNow = DateTime.utc(hostNow.year, hostNow.month, hostNow.day, 12);
      stubMine();
      await pump(
        tester,
        extraOverrides: <Object>[
          clockProvider.overrideWithValue(() => fakeNow),
        ],
      );
      final int mark = await openCloseDialogOnPageOneRow(tester);
      failPageOne = true;
      await tester.tap(find.byKey(const Key('complete-booking-confirm')));
      for (int i = 0; i < 60; i++) {
        if (find
            .byKey(const Key('master-archive-retry-cooldown'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await advance(tester, const Duration(milliseconds: 16));
      }
      verify(() => repo.completeBooking(kTarget)).called(1);
      expect(
        requestedPages.sublist(mark),
        <int>[0, 1],
        reason:
            'harness precondition: the page-0 reload landed and the fill '
            'check fired exactly one page-1 refill, which failed',
      );
      return mark;
    }

    testWidgets(
      'REFILL FAILS — the tail parks on the retry cooldown, not a permanent '
      'spinner, and the fill check does not re-fire during the cooldown',
      (WidgetTester tester) async {
        final int mark = await closeWithFailingRefill(tester);

        expect(
          find.byKey(const Key('master-archive-retry-cooldown')),
          findsOneWidget,
          reason: 'a failed refill must surface the cooldown at the tail',
        );
        expect(
          find.byKey(const Key('my_bookings_load_more_spinner')),
          findsNothing,
        );

        // STORM PROBE: 120 explicit frames (~1.9 s, inside the 5 s
        // `kLoadMoreFailureBackoff`), each one a fresh chance for the fill
        // check or the scroll listener to re-fire; plus a real downward drag
        // at the tail halfway through.
        for (int i = 0; i < 60; i++) {
          await advance(tester, const Duration(milliseconds: 16));
        }
        await tester.drag(
          find.byKey(const Key('master-archive-list')),
          const Offset(0, -300),
        );
        for (int i = 0; i < 60; i++) {
          await advance(tester, const Duration(milliseconds: 16));
        }
        expect(
          requestedPages.sublist(mark),
          <int>[0, 1],
          reason:
              'inside the cooldown NOTHING may re-issue page 1 — not the '
              'post-frame fill check (which runs after every data build), '
              'not the scroll listener',
        );
        expect(
          find.byKey(const Key('master-archive-retry-cooldown')),
          findsOneWidget,
          reason: 'the cooldown holds for its whole window',
        );
      },
    );

    testWidgets(
      'REFILL FAILS — once the cooldown elapses, the stranded tail retries '
      'page 1 automatically, exactly once, and page 1 lands',
      (WidgetTester tester) async {
        final int mark = await closeWithFailingRefill(tester);
        failPageOne = false;

        // Past `kLoadMoreFailureBackoff` (5 s), in 100 ms steps so the
        // ticker's 1 Hz Timer fires on schedule. NO drag: the cooldown's
        // `onElapsed` must re-run the fill check by itself.
        for (int i = 0; i < 60; i++) {
          await advance(tester, const Duration(milliseconds: 100));
        }
        expect(
          find.byKey(const Key('master-archive-retry-cooldown')),
          findsNothing,
          reason: 'harness precondition: the cooldown window has elapsed',
        );
        // Settle frames, each a fresh chance for a duplicate retry.
        for (int i = 0; i < 30; i++) {
          await advance(tester, const Duration(milliseconds: 16));
        }
        expect(
          requestedPages.sublist(mark),
          <int>[0, 1, 1],
          reason:
              'after the cooldown, page 1 must be retried automatically '
              'exactly once — with no drag — or the viewport stays parked on '
              'a spinner with nothing in flight',
        );
        expect(
          find.byKey(const Key('my_bookings_load_more_spinner')),
          findsNothing,
          reason: 'the retried page pushes the tail off screen',
        );
      },
    );
  });

  // M684 (C3).
  group('lone page back (M684)', () {
    Future<GoRouter> pumpBack(
      WidgetTester tester, {
      required bool lone,
      String? fallback = '/fallback',
    }) async {
      final GoRouter router = backRouter(
        location: '/archive',
        path: '/archive',
        lone: lone,
        fallbacks: const <String>['/fallback'],
        builder: (_, _) => MasterArchiveScreen(backFallbackRoute: fallback),
      );
      await tester.pumpWithRouter(
        router,
        push: lone ? null : '/archive',
        overrides: <Object>[
          authProvider.overrideWith(_IndependentMasterAuthNotifier.new),
          bookingRepositoryProvider.overrideWithValue(repo),
          masterServiceCatalogProvider.overrideWith(
            (ref) async => const <MasterService>[],
          ),
        ],
      );
      return router;
    }

    for (final bool system in <bool>[false, true]) {
      for (final bool lone in <bool>[true, false]) {
        testWidgets(
          '${lone ? 'lone' : 'pushed'} ${system ? 'system' : 'tap'} back',
          (tester) async {
            final GoRouter router = await pumpBack(tester, lone: lone);
            if (system) {
              await tester.binding.handlePopRoute();
            } else {
              await tester.tap(find.byKey(const Key('master-archive-back')));
            }
            await tester.pumpAndSettle();
            expect(locationOf(router), lone ? '/fallback' : kBackStub);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }

    testWidgets('no fallback + lone: system back is left to the OS', (
      tester,
    ) async {
      final GoRouter router = await pumpBack(
        tester,
        lone: true,
        fallback: null,
      );
      expect(await tester.binding.handlePopRoute(), isFalse);
      expect(locationOf(router), '/archive');
    });
  });
}
