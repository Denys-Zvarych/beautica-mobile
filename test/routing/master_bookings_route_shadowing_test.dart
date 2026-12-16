// mobile-qa Phase 247 audit — pins the RESOLVED screen TYPE for
// `/master/bookings/new` and `/master/bookings/archive`, not merely that
// SOME `GoRoute` in the tree happens to carry a matching `path` string.
//
// ## Why this test exists, and why it is NOT in `app_router_page_type_test.dart`
//
// `app_router.dart` registers three siblings under `/master/bookings`:
//   • `archive`      (literal)
//   • `new`          (literal)
//   • `:bookingId`   (dynamic)
// go_router resolves literal-before-dynamic segments ONLY by declaration
// order among siblings — both literals are (correctly, today) declared
// before `:bookingId`, with an inline comment on each warning that this must
// never change. Nothing besides that comment enforces it.
//
// `app_router_page_type_test.dart`'s `_findRoute` helper walks the route
// tree and returns the first `GoRoute` whose OWN `path` field equals the
// target string. That is a structural property of the `GoRoute` object, not
// of go_router's resolution — reordering the three siblings does not change
// any node's `path` field, so `_findRoute(routes, 'new')` still finds the
// `new` node regardless of where it sits in the list. FALSIFIED directly:
// commenting out the ENTIRE `/master/bookings/new` `GoRoute` (not just
// reordering it) left `test/routing/` green, because `:bookingId` silently
// absorbed the path as `bookingId == "new"` — proving the existing routing
// suite only asserts "the path resolves to *something*", never "to the
// RIGHT something". That gap is what this file closes, for both `new` and
// its structurally-identical sibling `archive`.
//
// Catching an order regression requires running go_router's own matcher —
// i.e. pumping the REAL `appRouterProvider`, calling `router.go(path)`, and
// asserting on the WIDGET TYPE that actually mounts. That is a widget-tier
// test, unlike `app_router_page_type_test.dart`'s deliberately pump-free
// "Layer: Unit" convention (see that file's own header) — so it lives here
// instead of diluting that file's stated scope. The plumbing (a
// `ProviderContainer` reading the real `appRouterProvider`, `_RouterApp`,
// `_FixedAuthNotifier`, the authenticated INDEPENDENT_MASTER session, the
// settled `MasterProfileScreen` overrides) mirrors `app_router_test.dart`'s
// "appRouter real redirect wiring" group verbatim — that is the file's own
// precedent for pumping the production router end-to-end.
//
// MUTATION-VERIFIED (see PR discussion / audit notes): swapping the
// `:bookingId` `GoRoute` ahead of `archive`/`new` in `app_router.dart` turns
// both tests below RED (they resolve `BookingDetailScreen` instead), and
// restoring the original order turns them back GREEN. A pin that would not
// fail on that reorder would be worthless — this one does.

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/features/client_notes/data/client_note_repository.dart';
import 'package:beautica_mobile/features/booking/domain/pending_actions_scope.dart';
import 'dart:async';

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/data/booking_providers.dart';
import 'package:beautica_mobile/features/booking/data/booking_repository.dart';
import 'package:beautica_mobile/features/booking/domain/appointment.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_create_seed.dart';
import 'package:beautica_mobile/features/booking/domain/booking_partition.dart';
import 'package:beautica_mobile/features/booking/domain/booking_sort.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/create_booking_request.dart';
import 'package:beautica_mobile/features/booking/domain/create_master_booking_request.dart';
import 'package:beautica_mobile/features/booking/presentation/booking_detail_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/master_archive_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/walk_in_guest_step_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/walk_in_service_step_screen.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/services/data/master_service_catalog_provider.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../features/client_notes/helpers/fake_client_note_repository.dart';
import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_master_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/fakes/fake_service_repository.dart';
import '../helpers/test_container.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import '../helpers/fakes/fake_media_upload_repository.dart';
import '../helpers/setup_hub_overrides.dart';

// ---------------------------------------------------------------------------
// Fixtures — mirrors app_router_test.dart's authenticated-redirect fixtures.
// ---------------------------------------------------------------------------

const _fakeUser = User(
  id: 'u1',
  email: 'master@example.com',
  role: UserRole.independentMaster,
  firstName: 'Тест',
  lastName: 'Майстер',
);

const _authenticatedSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _fakeUser, accessToken: 'token'),
);

class _SettledMasterProfileNotifier extends MasterProfile {
  @override
  Future<Master> build() async => const Master(
    id: 'u1',
    firstName: 'Тест',
    lastName: 'Майстер',
    avgRating: 0,
    reviewCount: 0,
    type: MasterType.independentMaster,
  );
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this._fixed);

  final AsyncValue<AuthSession> _fixed;

  @override
  Future<AuthSession> build() async {
    state = _fixed;
    return _fixed.value ?? const AuthSession.unauthenticated();
  }
}

/// Never touched by either route under test — `/master/bookings/new` only
/// reaches its `client` step (no repository call), and the archive fetch
/// below is answered by `getMyBookings` alone. Every other method throws so
/// an unexpected call fails loudly rather than silently hitting real Dio.
class _FakeBookingRepository implements BookingRepository {
  @override
  Future<int> getPendingActionsCount(
    PendingActionsScope scope, {
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  /// Phase 21.12 — the salon-wide board's endpoint. Unused by this fake's
  /// screen; present only because [BookingRepository] gained the method.
  @override
  Future<PageResponse<Booking>> getSalonBookings({
    required String salonId,
    DateTime? from,
    DateTime? to,
    String? masterId,
    Iterable<BookingStatus>? statuses,
    BookingPartition? partition,
    required int page,
    int size = kBookingsPageSize,
    BookingSort? sort,
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Future<PageResponse<Booking>> getMyBookings({
    required Iterable<BookingStatus> statuses,
    required int page,
    int size = kBookingsPageSize,
    BookingSort? sort,
    Iterable<String>? serviceIds,
    DateTime? from,
    DateTime? to,
    BookingPartition? partition,
    CancelToken? cancelToken,
    bool asMaster = false,
  }) async => const PageResponse<Booking>(
    items: <Booking>[],
    page: 0,
    totalPages: 1,
    totalElements: 0,
  );

  @override
  Future<Appointment> createMasterBooking(
    String masterId,
    CreateMasterBookingRequest request,
  ) => throw UnimplementedError();

  @override
  Future<Booking> createBooking(CreateBookingRequest req) =>
      throw UnimplementedError();

  @override
  Future<List<DateTime>> getMyBookedDays({
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
    bool asMaster = false,
  }) => throw UnimplementedError();

  @override
  Future<List<DateTime>> getSalonBookedDays({
    required String salonId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) => throw UnimplementedError();

  @override
  Future<Booking> getBookingById(String id) => throw UnimplementedError();

  @override
  Future<void> cancelBooking(String id, {String? reason}) =>
      throw UnimplementedError();

  @override
  Future<void> declineBooking(String id, {String? comment}) =>
      throw UnimplementedError();

  @override
  Future<void> completeBooking(String id) => throw UnimplementedError();

  @override
  Future<Booking> rescheduleBooking(
    String id,
    DateTime newStartAt, {
    bool allowClientOverlap = false,
  }) => throw UnimplementedError();

  @override
  Future<void> createReview({
    required String bookingId,
    required int rating,
    String? comment,
  }) => throw UnimplementedError();
}

/// [MaterialApp.router] wrapper for the real [appRouter] — byte-identical to
/// `app_router_test.dart`'s own `_RouterApp`.
class _RouterApp extends StatelessWidget {
  const _RouterApp({required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('uk', 'UA'),
  );
}

void main() {
  group('app_router — /master/bookings literal siblings resolve to their OWN '
      'screen, not the :bookingId shadow', () {
    setUp(
      () => AppStartTime.setStartForTest(
        DateTime.now().subtract(const Duration(seconds: 5)),
      ),
    );
    tearDown(AppStartTime.resetForTest);

    ProviderContainer makeContainer() {
      final container = makeTestContainer(
        retry: beauticaProviderRetry,
        overrides: [
          // The master nav's setup-hint dots (2026-10-30) are covered by
          // `velvet_bottom_nav_bar_setup_hints_test.dart`; pinned off here so this
          // suite never reaches the real schedule/catalogue APIs through them.
          masterNavSetupHintsProvider.overrideWithValue(
            BookingLinkSetupHints.none,
          ),
          ...pendingSetupHubOverrides(),
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          authProvider.overrideWith(
            () => _FixedAuthNotifier(_authenticatedSession),
          ),
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
          // The splash→authenticated redirect lands on MasterProfileScreen
          // before either explicit `router.go` below — settle its data so
          // it resolves without a real Dio request (mirrors
          // app_router_test.dart's `makeContainer`).
          masterProfileProvider.overrideWith(_SettledMasterProfileNotifier.new),
          masterRepositoryProvider.overrideWith((_) => FakeMasterRepository()),
          serviceRepositoryProvider.overrideWith(
            (_) => FakeServiceRepository(),
          ),
          approvedCategoriesProvider.overrideWith(
            (ref) async => const <ServiceCategoryOption>[],
          ),
          masterServiceCatalogProvider.overrideWith(
            (ref) async => const <MasterService>[],
          ),
          bookingRepositoryProvider.overrideWith(
            (_) => _FakeBookingRepository(),
          ),
          // M623: the booking detail reads the client-note block; a real Dio
          // read would leave a pending timer behind.
          clientNoteRepositoryProvider.overrideWithValue(
            FakeClientNoteRepository(),
          ),
        ],
      );
      return container;
    }

    testWidgets(
      'should_resolveWalkInGuestStepScreen_when_masterBookingNewPushed — '
      '/master/bookings/new resolves WalkInGuestStepScreen (Phase 264 D4), '
      'never BookingDetailScreen',
      (tester) async {
        final container = makeContainer();
        final router = container.read(appRouterProvider);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _RouterApp(router: router),
          ),
        );
        await tester.pump();

        router.go(RouteNames.masterBookingNew);
        await tester.pump();
        await tester.pump();

        expect(
          find.byType(WalkInGuestStepScreen),
          findsOneWidget,
          reason:
              'If :bookingId (declared AFTER new/archive) ever moves ahead '
              'of them, go_router absorbs "new" as bookingId and the '
              'walk-in chain becomes unreachable — this must catch that.',
        );
        expect(find.byType(BookingDetailScreen), findsNothing);
      },
    );

    testWidgets(
      'should_resolveWalkInServiceStepScreen_when_servicesChildPushed — '
      '/master/bookings/new/services resolves WalkInServiceStepScreen, '
      'given a well-formed WalkInGuest extra',
      (tester) async {
        final container = makeContainer();
        final router = container.read(appRouterProvider);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _RouterApp(router: router),
          ),
        );
        await tester.pump();

        unawaited(
          router.push(
            RouteNames.masterBookingNewServices,
            extra: const WalkInGuest(
              name: 'Марина',
              surname: 'Кравчук',
              phone: '+380501234567',
            ),
          ),
        );
        await tester.pump();
        await tester.pump();

        expect(find.byType(WalkInServiceStepScreen), findsOneWidget);
        expect(find.byType(BookingDetailScreen), findsNothing);
      },
    );

    testWidgets(
      'should_bounceToNew_when_servicesChildPushedWithoutGuestExtra — a '
      'missing/wrong-typed extra on the services child redirects back to '
      '[RouteNames.masterBookingNew] rather than crashing on a bad cast '
      '(phase-264 D9)',
      (tester) async {
        final container = makeContainer();
        final router = container.read(appRouterProvider);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _RouterApp(router: router),
          ),
        );
        await tester.pump();

        unawaited(router.push(RouteNames.masterBookingNewServices));
        await tester.pump();
        await tester.pump();

        expect(find.byType(WalkInGuestStepScreen), findsOneWidget);
        expect(find.byType(WalkInServiceStepScreen), findsNothing);
      },
    );

    // Phase 487 — the empty week-grid tap's `?at=` seed rides the query
    // only: the literal `new` still wins over `:bookingId`, the guest step
    // receives the parsed seed, and the services child forwards it into the
    // service step while the `WalkInGuest` extra contract is unchanged.
    testWidgets('phase 487: /master/bookings/new?at=… resolves the guest step '
        'with the parsed seed', (tester) async {
      final container = makeContainer();
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _RouterApp(router: router),
        ),
      );
      await tester.pump();

      unawaited(
        router.push('${RouteNames.masterBookingNew}?at=2025-11-12T14:30'),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(BookingDetailScreen), findsNothing);
      expect(
        tester
            .widget<WalkInGuestStepScreen>(find.byType(WalkInGuestStepScreen))
            .seed,
        BookingCreateSeed(day: DateTime(2025, 11, 12), minute: 14 * 60 + 30),
      );
    });

    testWidgets('phase 487: /master/bookings/new/services?at=… with the guest '
        'extra resolves the service step with the seed', (tester) async {
      final container = makeContainer();
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _RouterApp(router: router),
        ),
      );
      await tester.pump();

      unawaited(
        router.push(
          '${RouteNames.masterBookingNewServices}?at=2025-11-12T14:30',
          extra: const WalkInGuest(
            name: 'Марина',
            surname: 'Кравчук',
            phone: '+380501234567',
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        tester
            .widget<WalkInServiceStepScreen>(
              find.byType(WalkInServiceStepScreen),
            )
            .seed,
        BookingCreateSeed(day: DateTime(2025, 11, 12), minute: 14 * 60 + 30),
      );
    });

    testWidgets('phase 487: ?at= without the guest extra still bounces to '
        'the guest step (the extra redirect is unchanged)', (tester) async {
      final container = makeContainer();
      final router = container.read(appRouterProvider);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _RouterApp(router: router),
        ),
      );
      await tester.pump();

      unawaited(
        router.push(
          '${RouteNames.masterBookingNewServices}?at=2025-11-12T14:30',
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(WalkInGuestStepScreen), findsOneWidget);
      expect(find.byType(WalkInServiceStepScreen), findsNothing);
    });

    testWidgets('should_stillResolveBookingDetail_when_uuidPushed — '
        '/master/bookings/<uuid> still resolves BookingDetailScreen, not '
        'either walk-in chain screen', (tester) async {
      final container = makeContainer();
      final router = container.read(appRouterProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _RouterApp(router: router),
        ),
      );
      await tester.pump();

      router.go(
        RouteNames.masterBookingDetail('11111111-2222-4333-8444-555555555555'),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(BookingDetailScreen), findsOneWidget);
      expect(find.byType(WalkInGuestStepScreen), findsNothing);
      expect(find.byType(WalkInServiceStepScreen), findsNothing);
    });

    testWidgets('should_stillResolveArchive_when_archivePushed — '
        '/master/bookings/archive resolves MasterArchiveScreen, never '
        'BookingDetailScreen', (tester) async {
      final container = makeContainer();
      final router = container.read(appRouterProvider);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _RouterApp(router: router),
        ),
      );
      await tester.pump();

      router.go(RouteNames.masterBookingsArchive);
      await tester.pump();
      await tester.pump();

      expect(
        find.byType(MasterArchiveScreen),
        findsOneWidget,
        reason:
            'Same shadowing risk as /master/bookings/new — archive is '
            'the pre-existing literal sibling this gap already applied '
            'to before Phase 247 added a second one.',
      );
      expect(find.byType(BookingDetailScreen), findsNothing);
    });
  });
}
