// Phase 21.2 QA follow-up — route-guard tests for `salonManageGuard`
// (`app_router.dart:221`), gating `/salons/:salonId/manage` and
// `/salons/:salonId/manage/settings`.
//
// WHY THIS FILE EXISTS
// ---------------------
// Before this file, `salonManageGuard` could be deleted outright, or its role
// check inverted, and every existing test stayed green:
//   • `test/routing/navigation_links_test.dart` (NL-R01) only asserts the two
//     paths resolve via `router.configuration.findMatch(...)` — that call
//     never invokes `redirect`, so it cannot observe a guard at all.
//   • NL-R01c is a constant<->map CARDINALITY ledger, not a behavioural test.
//   • `salon_management_profile_screen_test.dart` /
//     `salon_settings_screen_test.dart` each build their OWN private
//     `GoRouter` (no `redirect:` wired on either route) — the production
//     guard is never in play.
//
// MECHANISM (reused, not invented — REUSE-FIRST): mirrors
// `booking_route_guard_test.dart`'s proven shape — mount the REAL
// `appRouterProvider` via a `ProviderContainer` + `UncontrolledProviderScope`,
// drive `router.go(...)` directly, and assert the RESOLVED location plus the
// mounted widget TYPE. This is the only way to actually exercise
// `salonManageGuard`, which (like `clientOnlyGuard`) is a closure defined
// INSIDE `appRouterProvider` and wired as each route's own `redirect:` —
// there is no pure-function seam to call directly (see that file's header for
// the full rationale, which applies identically here).
//
// REDIRECT TARGETS COVERED (per `role_landing_dispatch_guard_test.dart` +
// `role_landing_chrome_matrix.dart`):
//   • SALON_OWNER            → ADMITTED unconditionally when `mySalonsProvider`
//     has not resolved yet (the documented cold-deep-link fallback — see the
//     dedicated group below), OWNERSHIP-BOUND once it has (Phase 21.1 QA
//     follow-up — `salonManageGuard`'s `TODO(phase-21.1)` is now CLOSED:
//     `GET /salons/mine` exists and the guard's owner arm reads
//     `mySalonsProvider`'s resolved value).
//   • SALON_ADMIN on their OWN `User.salonId` → ADMITTED.
//   • SALON_ADMIN on a DIFFERENT `salonId`    → roleHomePath = RouteNames.home
//     (mobile-security MEDIUM follow-up, 2026-08-27 — an admin could
//     previously open ANY salon's manage surface).
//   • CLIENT       → roleHomePath = RouteNames.clientHome (real chrome —
//     HomeHubScreen — needs its 5 data providers settled, same overrides
//     `role_landing_chrome_test.dart` uses, or a Riverpod retry Timer
//     outlives the test).
//   • SALON_MASTER → roleHomePath = RouteNames.salonMasterProfile
//     (`/staff/profile`, `SalonMasterProfileScreen` — the role's own
//     read-only self-view landing, fixing the "blank home" bug) — needs
//     `masterProfileProvider` + `publicServiceRepositoryProvider` settled,
//     same overrides `role_landing_chrome_test.dart` uses.
//   • unauthenticated → the GLOBAL `authRedirect` prefix gate (not
//     `salonManageGuard`) sends it to `/login`, alongside whatever
//     `salonManageGuard` itself would have done.

import 'dart:async';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/data/free_hours_repository.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_day.dart';
import 'package:beautica_mobile/features/free_hours/presentation/free_hours_screen.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/home/application/home_hub_notifier.dart';
import 'package:beautica_mobile/features/home/presentation/client_personal_info_edit_screen.dart';
import 'package:beautica_mobile/features/home/domain/home_hub_models.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/personal_info_edit_screen.dart';
import 'package:beautica_mobile/features/rating/application/my_rating_notifier.dart';
import 'package:beautica_mobile/features/rating/domain/client_rating.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_invites_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_staff_member_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon_invite.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/invite_staff_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/my_salons_screen.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_address_edit_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_pending_invites_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_profile_edit_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_settings_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_staff_profile_screen.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/presentation/service_edit_screen.dart';
import 'package:beautica_mobile/features/services/presentation/service_setup_screen.dart';
import 'package:beautica_mobile/features/services/presentation/services_list_screen.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/salon_bottom_nav.dart'
    show kSalonBookingsNavTab;
import 'package:beautica_mobile/features/auth/presentation/login_screen.dart';
import 'package:beautica_mobile/features/home/presentation/home_hub_screen.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/salon_master_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';

import '../features/free_hours/support/free_hours_fakes.dart';
import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/fakes/fake_service_repository.dart';
import '../helpers/test_container.dart';
import '../helpers/fakes/fake_media_upload_repository.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String _kSalonId = 'salon-guard-1';

const _kSalon = Salon(id: _kSalonId, name: 'Guard Test Salon');

/// [SalonManagementProfile] stub that resolves immediately so the ADMITTED
/// cases mount `SalonManagementProfileScreen` without the real
/// `salonRepositoryProvider` firing a Dio request (same leaked-timer
/// avoidance `booking_route_guard_test.dart` documents for its own
/// data-fetching overrides).
class _SettledSalonManagementProfile extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async =>
      (_kSalon, const <SalonStaffMember>[]);
}

/// [MasterProfile] stub that resolves immediately so a SALON_MASTER bounced
/// to `RouteNames.salonMasterProfile` mounts `SalonMasterProfileScreen`
/// without the real Dio stack firing — same leaked-timer avoidance as
/// [_SettledSalonManagementProfile] above (and
/// `role_landing_chrome_test.dart`'s identical stub).
class _SettledMasterProfileNotifier extends MasterProfile {
  @override
  Future<Master> build() async => const Master(
    id: 'sm-guard-1',
    firstName: 'Salon',
    lastName: 'Master',
    avgRating: 0,
    reviewCount: 0,
    type: MasterType.salonMaster,
  );
}

/// [PendingInvites] stub that resolves IMMEDIATELY to an empty list — for the
/// Phase 21.11 `/salons/:salonId/pending-invites` group below.
///
/// Mandatory, not merely tidy: [SalonPendingInvitesScreen]'s LOADING branch
/// renders `_PendingInvitesSkeleton` -> `SkeletonShimmerScope`, whose
/// `AnimationController` is `..repeat(reverse: true)` and NEVER settles, so an
/// unoverridden (real, Dio-backed) fetch would hang `pumpAndSettle()` forever
/// on every ADMITTED case — the same trap `pumpRouterAs`'s own
/// `initialSettle: false` escape hatch documents for MySalonsScreen. Resolving
/// to EMPTY also lands the screen on its static `_PendingInvitesEmptyState`
/// (no shimmer, no timers), which is all a guard test needs: this file asserts
/// WHO reaches the route, never what the list renders (that is
/// `salon_pending_invites_screen_test.dart`'s job).
class _SettledPendingInvites extends SalonInvites {
  @override
  Future<SalonInvitesState> build(String salonId) async => (
    invites: const <SalonInvite>[],
    pending: const <SalonInvite>[],
    truncated: false,
    cancelling: const <String>{},
    failed: const <String>{},
  );
}

// mobile-security LOW follow-up (2026-08-29) — `/salons/:salonId/manage/
// staff/:memberId` (Phase 21.5) reused `salonManageGuard` VERBATIM but had
// ZERO route-guard test coverage of its own: the ONE route in this app that
// reaches the unmasked-staff-PII endpoint (`GET /salons/{salonId}/staff`,
// phone numbers included) was never proven to actually admit/reject the same
// way `/manage` and `/manage/settings` do. See this file's own header doc —
// before ANY guard test existed, the guard could be deleted and every OTHER
// test in the suite stayed green.
const String _kMemberId = 'staff-guard-member-1';

const _kStaffMember = SalonStaffMember(
  userId: _kMemberId,
  masterId: 'master-row-guard-1',
  role: SalonStaffRole.master,
  firstName: 'Guard',
  lastName: 'Member',
);

/// A SECOND salon `_kSalonId`'s owner does NOT own — for the ownership-bound
/// redirect group below (Phase 21.1 QA follow-up).
const String _kOtherOwnedSalonId = 'salon-guard-other-owned';

/// [MySalons] stub that resolves IMMEDIATELY to [salons] — mirrors
/// `salon_bookings_route_shadowing_test.dart`'s `_SettledMySalons`, but
/// parameterised so the ownership-bound cases below can control WHICH
/// salons the owner is resolved to own.
class _ResolvedMySalons extends MySalons {
  _ResolvedMySalons(this.salons);

  final List<Salon> salons;

  @override
  Future<List<Salon>> build() async => salons;
}

/// [MySalons] stub that NEVER resolves — pins the guard's documented
/// "not resolved yet -> ADMIT" fallback deliberately, rather than relying on
/// the accidental unresolved-by-omission shape every OTHER test in this file
/// gets from not overriding `mySalonsProvider` at all.
class _NeverResolvingMySalons extends MySalons {
  @override
  Future<List<Salon>> build() => Completer<List<Salon>>().future;
}

/// [MySalons] stub that resolves ONLY once [complete] is called — lets the
/// `_bounceIfNotOwned` test admit a cold deep link (mySalonsProvider still
/// unresolved when the route's `redirect:` runs, same as production), THEN
/// resolve to a list that excludes the mounted salon, observing the SCREEN's
/// own `ref.listen` bounce fire — closing the residual window the guard's
/// synchronous-redirect fallback leaves open.
class _DeferredMySalons extends MySalons {
  final Completer<List<Salon>> _completer = Completer<List<Salon>>();

  @override
  Future<List<Salon>> build() => _completer.future;

  void resolve(List<Salon> salons) => _completer.complete(salons);
}

/// [MySalons] stub that resolves to [previousSalons] on its FIRST build, then
/// THROWS on every subsequent rebuild — reproducing, without a second
/// `authProvider` emission, the exact state shape a real cross-account
/// refresh failure leaves behind (`my_salons_notifier_test.dart`'s
/// `_ControllableAuthNotifier`-driven "Owner A resolved, then session
/// drops"/"flips to Owner B" cascade IS the natural mechanism; this stub
/// constructs the same STATE directly since the crux under test here is
/// purely the shape `AsyncError(...).copyWithPrevious(AsyncData(...))`, not
/// how it arose): Riverpod's own `copyWithPrevious` keeps [previousSalons]
/// attached to `.value` on the resulting `AsyncError`. mobile-security
/// MEDIUM follow-up (2026-08-28) — see the guard's own comment in
/// `app_router.dart` for the full exploit narrative this pins.
class _StaleErrorMySalons extends MySalons {
  _StaleErrorMySalons(this.previousSalons);

  final List<Salon> previousSalons;
  int _buildCount = 0;

  @override
  Future<List<Salon>> build() async {
    _buildCount++;
    if (_buildCount == 1) return previousSalons;
    throw const NetworkFailure();
  }
}

const _ownerUser = User(
  id: 'owner-1',
  email: 'owner@example.com',
  role: UserRole.salonOwner,
  firstName: 'Owner',
  lastName: 'User',
);
const _ownerSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _ownerUser, accessToken: 'token'),
);

const _adminUser = User(
  id: 'admin-1',
  email: 'admin@example.com',
  role: UserRole.salonAdmin,
  firstName: 'Admin',
  lastName: 'User',
  // Matches [_kSalonId] — the "own salon" case. [salonManageGuard] now binds
  // SALON_ADMIN to an exact `User.salonId` match (mobile-security MEDIUM
  // follow-up, 2026-08-27).
  salonId: _kSalonId,
);
const _adminSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _adminUser, accessToken: 'token'),
);

/// A SALON_ADMIN whose `salonId` does NOT match [_kSalonId] — the "someone
/// else's salon" case the MEDIUM finding was about.
const _otherSalonAdminUser = User(
  id: 'admin-2',
  email: 'other-admin@example.com',
  role: UserRole.salonAdmin,
  firstName: 'Other',
  lastName: 'Admin',
  salonId: 'salon-guard-2',
);
const _otherSalonAdminSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _otherSalonAdminUser, accessToken: 'token'),
);

const _clientUser = User(
  id: 'client-1',
  email: 'client@example.com',
  role: UserRole.client,
  firstName: 'Client',
  lastName: 'User',
);
const _clientSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _clientUser, accessToken: 'token'),
);

const _salonMasterUser = User(
  id: 'salon-master-1',
  email: 'salonmaster@example.com',
  role: UserRole.salonMaster,
  firstName: 'Salon',
  lastName: 'Master',
);
const _salonMasterSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _salonMasterUser, accessToken: 'token'),
);

/// Phase 317 — the INDEPENDENT_MASTER row of the new guard matrix. The role
/// this phase's own `/services*` routes belong to, and therefore the one most
/// likely to be admitted by accident if the salon leaves were bolted onto the
/// existing `/services` guard instead of getting their own subtree (D1).
const _independentMasterUser = User(
  id: 'independent-master-1',
  email: 'solo@example.com',
  role: UserRole.independentMaster,
  firstName: 'Соло',
  lastName: 'Майстер',
);
const _independentSession = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _independentMasterUser, accessToken: 'token'),
);

const _unauthenticatedSession = AsyncData<AuthSession>(
  AuthSession.unauthenticated(),
);

/// Phase 367 QA — settles `/owner/edit/personal`'s own data source
/// (`clientEditProfileProvider`, `GET /users/me`) for the ADMITTED owner row,
/// so [ClientPersonalInfoEditScreen] mounts without a Dio request.
class _SettledOwnerEditProfile extends ClientEditProfile {
  @override
  Future<User> build() async => _ownerUser;
}

/// [AuthNotifier] stub that immediately settles to a fixed [AsyncValue] —
/// mirrors `booking_route_guard_test.dart`'s `_FixedAuthNotifier`.
class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this._fixed);

  final AsyncValue<AuthSession> _fixed;

  @override
  Future<AuthSession> build() async {
    state = _fixed;
    return _fixed.value ?? const AuthSession.unauthenticated();
  }
}

/// [MaterialApp.router] wrapper for the real [appRouterProvider] with l10n
/// delegates — mirrors `booking_route_guard_test.dart`'s `_RouterApp`.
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
  group('salonManageGuard (Phase 21.2)', () {
    // Park the splash gate in the past so authRedirect does not pin the
    // router on /splash waiting for AppStartTime.minSplashDuration to elapse.
    setUp(
      () => AppStartTime.setStartForTest(
        DateTime.now().subtract(const Duration(seconds: 5)),
      ),
    );
    tearDown(AppStartTime.resetForTest);

    ProviderContainer makeContainer(
      AsyncValue<AuthSession> session, {
      // Phase 21.1 QA follow-up — optionally overrides `mySalonsProvider`
      // (a `@Riverpod(keepAlive: true)` CLASS provider) so the
      // ownership-bound SALON_OWNER cases can control what the guard (and,
      // for the bounce group, the screen) resolves the owner's salon list
      // to. `null` (every pre-existing test in this file) leaves it
      // UNOVERRIDDEN — the guard's `ref.read(mySalonsProvider).value` then
      // reads a genuinely un-initialized provider, exercising the SAME
      // "not resolved yet -> ADMIT" fallback the dedicated group below pins
      // deliberately (see `_NeverResolvingMySalons`'s own doc for why an
      // explicit stub is still worth having).
      MySalons Function()? mySalonsOverride,
      // Phase 367 QA — additive: extra overrides for one group's ADMITTED
      // screen. Empty for every pre-existing row.
      List<Object> extraOverrides = const <Object>[],
    }) {
      final container = makeTestContainer(
        retry: (_, _) => null,
        overrides: [
          // Setup-hint dots (2026-10-30) are covered by
          // `velvet_bottom_nav_bar_setup_hints_test.dart`; pinned off here so the
          // real schedule/catalogue reads (5-min cache timers) never run.
          masterNavSetupHintsProvider.overrideWithValue(
            BookingLinkSetupHints.none,
          ),
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          authProvider.overrideWith(() => _FixedAuthNotifier(session)),
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
          if (mySalonsOverride != null)
            mySalonsProvider.overrideWith(mySalonsOverride),
          // Settles the ADMITTED-case screen's data fetch synchronously — see
          // [_SettledSalonManagementProfile]'s doc.
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
          salonManagementProfileProvider(
            _kOtherOwnedSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
          // Phase 21.8 — `_otherSalonAdminSession`'s roleHomePath now
          // forwards (via the Salon Shell resolver) to THEIR OWN salon
          // (`salon-guard-2`, `_otherSalonAdminUser.salonId`), mounting the
          // shell's embedded Салон/Команда tabs. Settle it the same way, or
          // that transient landing hits the real Dio-backed
          // `salonRepositoryProvider`.
          salonManagementProfileProvider(
            'salon-guard-2',
          ).overrideWith(_SettledSalonManagementProfile.new),
          // Settles `/manage/staff/:memberId`'s own data source
          // (`salonStaffMemberProfileProvider`, a plain FutureProvider
          // family — not a class provider, so `.overrideWith((ref) async =>
          // ...)`, unlike the class-provider overrides above) synchronously,
          // for the SAME leaked-Dio-request-avoidance reason.
          salonStaffMemberProfileProvider(_kSalonId, _kMemberId).overrideWith(
            (ref) async => (_kStaffMember, const <MasterService>[]),
          ),
          // Settles `/salons/:salonId/pending-invites`'s own
          // data source for BOTH salon ids any test in this file can land on.
          // See [_SettledPendingInvites]: without it the ADMITTED cases hang
          // on a never-settling shimmer, not merely leak a Dio request.
          salonInvitesProvider(
            _kSalonId,
          ).overrideWith(_SettledPendingInvites.new),
          salonInvitesProvider(
            _kOtherOwnedSalonId,
          ).overrideWith(_SettledPendingInvites.new),
          // Settles the CLIENT redirect target (RouteNames.clientHome →
          // HomeHubScreen's 5 data providers) synchronously — same
          // leaked-Timer avoidance `role_landing_chrome_test.dart` documents
          // in full for these exact 5 overrides.
          clientProfileProvider.overrideWith(
            (ref) async => const ClientProfileSummary(
              firstName: 'Test',
              lastName: 'Client',
              city: '',
              phone: '',
              clientRating: null,
              memberSinceYear: 2026,
            ),
          ),
          nextAppointmentProvider.overrideWith((ref) async => null),
          beautyTimelineProvider.overrideWith(
            (ref) async => const <TimelineEntry>[],
          ),
          myRatingProvider.overrideWith((ref) async => const ClientRating()),
          // Settles SALON_MASTER's redirect target
          // (`RouteNames.salonMasterProfile`, `/staff/profile` —
          // `SalonMasterProfileScreen`) synchronously: `masterProfileProvider`
          // (`GET /masters/me`) and `publicServiceRepositoryProvider`
          // (`GET /masters/{id}/services`) both bypass the real Dio stack, so
          // this `pumpRouterAs(..., initialSettle: true)` -> `pumpAndSettle()`
          // never waits on an unresolved connection-timeout Timer. Mirrors
          // `role_landing_chrome_test.dart`'s identical pair of overrides.
          masterProfileProvider.overrideWith(_SettledMasterProfileNotifier.new),
          publicServiceRepositoryProvider.overrideWith(
            (_) => FakeServiceRepository(),
          ),
          // Phase 317 — the three salon-target services leaves mount
          // `ServicesListScreen` / `ServiceSetupScreen` / `ServiceEditScreen`
          // on the ADMITTED rows, and those screens read the OWNER-side
          // service seam. Settled here for the same leaked-Dio-request reason
          // every override above exists; a fake repository also keeps the
          // guard group honest about what it measures (the REDIRECT, not the
          // catalogue). Overridden at the ROOT: the shell's `ProviderScope`
          // builds its own element from this same (overridden) function body,
          // so the fake reaches the scoped element too.
          serviceRepositoryProvider.overrideWith(
            (_) => FakeServiceRepository(),
          ),
          approvedCategoriesProvider.overrideWith(
            (_) async => const <ServiceCategoryOption>[],
          ),
          ...extraOverrides,
        ],
      );
      return container;
    }

    // Every navigation in this file is `router.go(...)`, never
    // `context.push`/`GoRouter.push` — the `ImperativeRouteMatch` exclusion
    // this raw read is normally fragile against never applies here. Mirrors
    // `booking_route_guard_test.dart`'s identical `locationOf` helper
    // (grandfathered; this file is new).
    String locationOf(GoRouter router) {
      // router-location-ok: only router.go(...) is used in this file.
      return router.routerDelegate.currentConfiguration.uri.toString();
    }

    /// 2026-09-13 audit (M12) — location PLUS the resolved page TYPE, which is
    /// what this file's own header promises ("asserting on the resolved page
    /// TYPE (not just the URL), per this codebase's documented go_router
    /// trap") and what the salon-scoped rows already do.
    ///
    /// The bounced-role rows used to assert only `locationOf(router)` plus
    /// `findsNothing` on the guarded screen. "The guarded screen is absent"
    /// and "the URL string is right" together still do not say WHICH screen
    /// mounted: `project_gorouter_literal_before_dynamic_shadowing` is exactly
    /// the failure where declaration order alone makes a different route win
    /// while the location assertion stays green. Shadowing risk on these
    /// literal top-level destinations is low — but a file that contradicts its
    /// own header is worse than one that is merely conservative.
    ///
    /// Each `findsNothing` on the guarded screen is KEPT at the call site:
    /// this adds the positive half, it does not replace the negative one.
    void expectBouncedTo(GoRouter router, String expected) {
      expect(locationOf(router), equals(expected));
      final Finder page = switch (expected) {
        RouteNames.clientHome => find.byType(HomeHubScreen),
        RouteNames.login => find.byType(LoginScreen),
        RouteNames.salonMasterProfile => find.byType(SalonMasterProfileScreen),
        RouteNames.masterProfile => find.byType(MasterProfileScreen),
        // AUDIT cycle-3 (C4) — the salon-shell destinations are BUILT
        // (`RouteNames.salonShell(id)` → `/salons/<id>/shell`), so they cannot
        // be written as constant patterns; matched by SHAPE instead. The
        // encoded-id segment is deliberately not re-derived here — the row's
        // own `expected` already carries it and `locationOf` has compared it.
        final String location
            when location.startsWith('/salons/') &&
                location.endsWith('/shell') =>
          find.byType(SalonShellScreen),
        // AUDIT cycle-3 (C4) — was `_ => find.byType(SalonShellScreen)`, which
        // silently absorbed anything unlisted: a typo'd or newly-added
        // `expected` still resolved to a page-type assertion, and one that
        // could even PASS (every salon-role bounce parks on the shell), so the
        // row would look pinned while asserting nothing about its own
        // destination. An unhandled value is now a loud authoring error.
        _ => fail(
          'expectBouncedTo has no page type for "$expected" — add its arm to '
          'this switch rather than letting the default absorb it, or this '
          'row asserts nothing about WHERE the bounce landed',
        ),
      };
      expect(
        page,
        findsOneWidget,
        reason:
            'the bounce must RESOLVE to the destination screen for '
            '$expected, not merely report its URL',
      );
    }

    Future<GoRouter> pumpRouterAs(
      WidgetTester tester,
      AsyncValue<AuthSession> session, {
      MySalons Function()? mySalonsOverride,
      // Phase 21.1 QA follow-up — an authenticated SALON_OWNER's global
      // splash->authenticated redirect now lands on RouteNames.mySalons
      // (role_home.dart) BEFORE this helper's caller ever calls
      // `router.go(...)`. When [mySalonsOverride] leaves `mySalonsProvider`
      // UNRESOLVED (the ownership-binding "not resolved yet" case, and both
      // `_bounceIfNotOwned` cases below), that transient MySalonsScreen
      // mount renders `_HubSkeleton` -> `SkeletonShimmerScope`, whose
      // `AnimationController` is `..repeat(reverse: true)` and never
      // settles — `pumpAndSettle()` on THIS initial mount would hang
      // forever. Pass `initialSettle: false` for those cases (a single
      // bounded `pump()` instead, mirroring
      // `salon_bookings_route_shadowing_test.dart`'s own precedent for the
      // identical transient-mount trap) — safe because the very next
      // `router.go(...)` in the test body navigates AWAY from
      // MySalonsScreen, disposing its shimmer controller before any
      // subsequent `pumpAndSettle()`.
      bool initialSettle = true,
      List<Object> extraOverrides = const <Object>[],
    }) async {
      final container = makeContainer(
        session,
        mySalonsOverride: mySalonsOverride,
        extraOverrides: extraOverrides,
      );
      final router = container.read(appRouterProvider);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _RouterApp(router: router),
        ),
      );
      if (initialSettle) {
        // Safe here (unlike the bare leaked-timer guard file, which only
        // takes a bounded `pump`): every landed screen's data is settled
        // synchronously via the overrides above, so there is no unbounded
        // shimmer/animation to wait on.
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
      }
      return router;
    }

    group('/salons/:salonId/manage', () {
      testWidgets('SALON_OWNER is ADMITTED', (tester) async {
        final router = await pumpRouterAs(tester, _ownerSession);

        router.go(RouteNames.salonManage(_kSalonId));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });

      testWidgets('SALON_ADMIN is ADMITTED on their OWN salonId', (
        tester,
      ) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonManage(_kSalonId));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_ADMIN is redirected to roleHomePath on a DIFFERENT salonId, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _otherSalonAdminSession);

          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          // Phase 21.8 — roleHomePath(salonAdmin) now resolves to the shared
          // Salon Shell landing, which forwards the admin to THEIR OWN salon
          // (`salon-guard-2`, [_otherSalonAdminUser]'s `User.salonId`) — never
          // the requested `_kSalonId`.
          expectBouncedTo(router, RouteNames.salonShell('salon-guard-2'));
          expect(
            find.byWidgetPredicate(
              (Widget w) =>
                  w is SalonManagementProfileScreen && w.salonId == _kSalonId,
            ),
            findsNothing,
            reason: 'the unrequested salonId must never be admitted',
          );
        },
      );

      testWidgets(
        'CLIENT is redirected to roleHomePath (RouteNames.clientHome), never '
        'admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _clientSession);

          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.clientHome);
          expect(find.byType(SalonManagementProfileScreen), findsNothing);
        },
      );

      testWidgets('SALON_MASTER is redirected to roleHomePath '
          '(RouteNames.salonMasterProfile), never admitted', (tester) async {
        final router = await pumpRouterAs(tester, _salonMasterSession);

        router.go(RouteNames.salonManage(_kSalonId));
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.salonMasterProfile);
        expect(find.byType(SalonManagementProfileScreen), findsNothing);
      });

      testWidgets(
        'unauthenticated is redirected to /login by the global authRedirect '
        'gate',
        (tester) async {
          final router = await pumpRouterAs(tester, _unauthenticatedSession);

          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.login);
          expect(find.byType(SalonManagementProfileScreen), findsNothing);
        },
      );
    });

    // -------------------------------------------------------------------
    // mobile-security LOW follow-up (2026-08-29) — `/salons/:salonId/manage/
    // staff/:memberId` reuses `salonManageGuard` VERBATIM (see
    // `app_router.dart`'s own Phase 21.5 comment on that `GoRoute`), so its
    // ownership-binding behaviour is already fully proven by the `/manage`
    // group above and the dedicated ownership-binding groups further below
    // — this group only confirms the SAME guard is actually WIRED onto this
    // leaf, asserting on the resolved page TYPE (not just the URL), per
    // this codebase's documented go_router trap: declaration order alone
    // can make a literal route win, and a dynamic sibling absorbing the
    // path would leave the URL assertion green while the WRONG screen
    // mounted.
    // -------------------------------------------------------------------
    group('/salons/:salonId/manage/staff/:memberId (Phase 21.5)', () {
      testWidgets('SALON_OWNER is ADMITTED', (tester) async {
        final router = await pumpRouterAs(tester, _ownerSession);

        router.go(RouteNames.salonManageStaffMember(_kSalonId, _kMemberId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage/staff/$_kMemberId'),
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) =>
                w is SalonStaffProfileScreen &&
                w.salonId == _kSalonId &&
                w.memberId == _kMemberId,
          ),
          findsOneWidget,
        );
      });

      testWidgets('SALON_ADMIN is ADMITTED on their OWN salonId', (
        tester,
      ) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonManageStaffMember(_kSalonId, _kMemberId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage/staff/$_kMemberId'),
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) =>
                w is SalonStaffProfileScreen &&
                w.salonId == _kSalonId &&
                w.memberId == _kMemberId,
          ),
          findsOneWidget,
        );
      });

      testWidgets(
        'SALON_ADMIN is redirected to roleHomePath on a DIFFERENT salonId, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _otherSalonAdminSession);

          router.go(RouteNames.salonManageStaffMember(_kSalonId, _kMemberId));
          await tester.pumpAndSettle();

          // Phase 21.8 — see the identical `/manage` case above.
          expectBouncedTo(router, RouteNames.salonShell('salon-guard-2'));
          expect(
            find.byWidgetPredicate(
              (Widget w) =>
                  w is SalonStaffProfileScreen && w.salonId == _kSalonId,
            ),
            findsNothing,
            reason: 'the unrequested salonId must never be admitted',
          );
        },
      );

      testWidgets(
        'CLIENT is redirected to roleHomePath (RouteNames.clientHome), never '
        'admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _clientSession);

          router.go(RouteNames.salonManageStaffMember(_kSalonId, _kMemberId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.clientHome);
          expect(find.byType(SalonStaffProfileScreen), findsNothing);
        },
      );

      testWidgets('SALON_MASTER is redirected to roleHomePath '
          '(RouteNames.salonMasterProfile), never admitted', (tester) async {
        final router = await pumpRouterAs(tester, _salonMasterSession);

        router.go(RouteNames.salonManageStaffMember(_kSalonId, _kMemberId));
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.salonMasterProfile);
        expect(find.byType(SalonStaffProfileScreen), findsNothing);
      });

      testWidgets(
        'unauthenticated is redirected to /login by the global authRedirect '
        'gate',
        (tester) async {
          final router = await pumpRouterAs(tester, _unauthenticatedSession);

          router.go(RouteNames.salonManageStaffMember(_kSalonId, _kMemberId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.login);
          expect(find.byType(SalonStaffProfileScreen), findsNothing);
        },
      );
    });

    // Phase 317 — the three salon-target services leaves. Six NAMED rows per
    // path family: a single "some other role bounces" test hides the role that
    // is admitted by accident. NOTE the division of labour with
    // `salon_manage_staff_services_route_test.dart`: THIS file measures the
    // REDIRECT (which role reaches which location); that file pins which PAGE
    // TYPE each path builds and which URI the repository emits. A location
    // assertion alone cannot see go_router's literal-vs-dynamic shadowing.
    //
    // The ADMITTED rows assert the resolved LOCATION only — which page type
    // each admitted path builds is the sibling file's job, per the division of
    // labour above. The BOUNCED rows assert the roleHomePath AND that NO
    // services screen is anywhere in the tree, because "bounced" is precisely
    // the claim that the screen must not be reachable.
    group('/salons/:salonId/manage/staff/:memberId/services* (Phase 317)', () {
      const String kServiceId = 'svc-guard-1';

      final Map<String, String Function()> paths = <String, String Function()>{
        '/services': () =>
            RouteNames.salonManageStaffServices(_kSalonId, _kMemberId),
        '/services/setup': () =>
            RouteNames.salonManageStaffServiceSetup(_kSalonId, _kMemberId),
        '/services/:serviceId/edit': () =>
            RouteNames.salonManageStaffServiceEdit(
              _kSalonId,
              _kMemberId,
              kServiceId,
            ),
      };

      void expectNoServicesScreen() {
        expect(find.byType(ServicesListScreen), findsNothing);
        expect(find.byType(ServiceSetupScreen), findsNothing);
        expect(find.byType(ServiceEditScreen), findsNothing);
      }

      for (final MapEntry<String, String Function()> entry in paths.entries) {
        final String label = entry.key;
        final String Function() path = entry.value;

        testWidgets('$label — SALON_OWNER is ADMITTED', (tester) async {
          final router = await pumpRouterAs(tester, _ownerSession);

          router.go(path());
          await tester.pumpAndSettle();

          expect(locationOf(router), equals(path()));
        });

        testWidgets('$label — SALON_ADMIN is ADMITTED on their OWN salonId', (
          tester,
        ) async {
          final router = await pumpRouterAs(tester, _adminSession);

          router.go(path());
          await tester.pumpAndSettle();

          expect(
            locationOf(router),
            equals(path()),
            reason:
                'backend phase 306 parity — an assigned SALON_ADMIN manages '
                "a fellow master's services",
          );
        });

        testWidgets(
          '$label — SALON_ADMIN on a DIFFERENT salonId is redirected to '
          'roleHomePath, never admitted',
          (tester) async {
            final router = await pumpRouterAs(tester, _otherSalonAdminSession);

            router.go(path());
            await tester.pumpAndSettle();

            expect(
              locationOf(router),
              equals(RouteNames.salonShell('salon-guard-2')),
            );
            expectNoServicesScreen();
          },
        );

        testWidgets('$label — SALON_MASTER is redirected to roleHomePath '
            '(RouteNames.salonMasterProfile), never admitted', (tester) async {
          final router = await pumpRouterAs(tester, _salonMasterSession);

          router.go(path());
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.salonMasterProfile);
          expectNoServicesScreen();
        });

        testWidgets(
          '$label — INDEPENDENT_MASTER is redirected to roleHomePath, never '
          'admitted',
          (tester) async {
            final router = await pumpRouterAs(tester, _independentSession);

            router.go(path());
            await tester.pumpAndSettle();

            expectBouncedTo(router, RouteNames.masterProfile);
            expectNoServicesScreen();
          },
        );

        testWidgets('$label — CLIENT is redirected to roleHomePath '
            '(RouteNames.clientHome), never admitted', (tester) async {
          final router = await pumpRouterAs(tester, _clientSession);

          router.go(path());
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.clientHome);
          expectNoServicesScreen();
        });

        testWidgets(
          '$label — unauthenticated is redirected to /login by the global '
          'authRedirect gate',
          (tester) async {
            final router = await pumpRouterAs(tester, _unauthenticatedSession);

            router.go(path());
            await tester.pumpAndSettle();

            expectBouncedTo(router, RouteNames.login);
            expectNoServicesScreen();
          },
        );
      }
    });

    // Phase 610 (security LOW) — the «Вільні години» child of the staff
    // schedule page reuses `salonManageGuard`; this pins that it is WIRED on
    // the new leaf (a literal child, so a dynamic sibling must not absorb it)
    // and the page TYPE, not just the URL, for the bounced roles.
    group('/salons/:salonId/manage/staff/:memberId/schedule/free-hours '
        '(Phase 610)', () {
      final String path = RouteNames.salonManageStaffFreeHours(
        _kSalonId,
        _kMemberId,
      );
      const ScheduleScope scope = ScheduleScope.salonMaster(
        salonId: _kSalonId,
        masterId: 'master-row-guard-1',
      );
      final DateTime today = DateTime(2026, 12, 5);

      // Settles everything the ADMITTED screen reads, so no Dio request or
      // timer outlives the test (same reason as every override above).
      List<Object> freeHoursOverrides() => <Object>[
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 8)),
        freeHoursRepositoryProvider.overrideWithValue(
          FakeFreeHoursRepository(),
        ),
        freeHoursSourceProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => kFreeHoursTestSource,
        ),
        freeHoursCalendarProvider.overrideWith(
          (Ref ref, ScheduleScope? _) async => FreeHoursCalendar(
            today: today,
            days: <DateTime, FreeHoursDayInfo>{
              for (int i = 0; i < kFreeHoursWindowDays; i++)
                DateTime(2026, 12, 5 + i): const FreeHoursDayInfo(
                  block: FreeHoursDayBlock.none,
                ),
            },
          ),
        ),
      ];

      void expectNoFreeHoursScreen() {
        expect(find.byType(FreeHoursScreen), findsNothing);
      }

      testWidgets('SALON_OWNER is ADMITTED and the page mounts', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          extraOverrides: freeHoursOverrides(),
        );

        router.go(path, extra: scope);
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(path));
        expect(find.byType(FreeHoursScreen), findsOneWidget);
        expect(
          tester.widget<FreeHoursScreen>(find.byType(FreeHoursScreen)).scope,
          scope,
        );
      });

      testWidgets('SALON_ADMIN is ADMITTED on their OWN salonId', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _adminSession,
          extraOverrides: freeHoursOverrides(),
        );

        router.go(path, extra: scope);
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(path));
        expect(find.byType(FreeHoursScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_ADMIN of ANOTHER salon is redirected to roleHomePath, never '
        'admitted',
        (tester) async {
          final router = await pumpRouterAs(
            tester,
            _otherSalonAdminSession,
            extraOverrides: freeHoursOverrides(),
          );

          router.go(path, extra: scope);
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.salonShell('salon-guard-2'));
          expectNoFreeHoursScreen();
        },
      );

      testWidgets('SALON_MASTER is redirected to roleHomePath '
          '(RouteNames.salonMasterProfile), never admitted', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _salonMasterSession,
          extraOverrides: freeHoursOverrides(),
        );

        router.go(path, extra: scope);
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.salonMasterProfile);
        expectNoFreeHoursScreen();
      });

      testWidgets('INDEPENDENT_MASTER is redirected to roleHomePath, never '
          'admitted', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _independentSession,
          extraOverrides: freeHoursOverrides(),
        );

        router.go(path, extra: scope);
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.masterProfile);
        expectNoFreeHoursScreen();
      });

      testWidgets('CLIENT is redirected to roleHomePath '
          '(RouteNames.clientHome), never admitted', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _clientSession,
          extraOverrides: freeHoursOverrides(),
        );

        router.go(path, extra: scope);
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.clientHome);
        expectNoFreeHoursScreen();
      });

      testWidgets('unauthenticated is redirected to /login', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _unauthenticatedSession,
          extraOverrides: freeHoursOverrides(),
        );

        router.go(path, extra: scope);
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.login);
        expectNoFreeHoursScreen();
      });
    });

    group('/salons/:salonId/manage/settings', () {
      testWidgets('SALON_OWNER is ADMITTED', (tester) async {
        final router = await pumpRouterAs(tester, _ownerSession);

        router.go(RouteNames.salonManageSettings(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage/settings'),
        );
        expect(find.byType(SalonSettingsScreen), findsOneWidget);
      });

      testWidgets('SALON_ADMIN is ADMITTED on their OWN salonId', (
        tester,
      ) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonManageSettings(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage/settings'),
        );
        expect(find.byType(SalonSettingsScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_ADMIN is redirected to roleHomePath on a DIFFERENT salonId, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _otherSalonAdminSession);

          router.go(RouteNames.salonManageSettings(_kSalonId));
          await tester.pumpAndSettle();

          // Phase 21.8 — see the identical `/manage` case above.
          expectBouncedTo(router, RouteNames.salonShell('salon-guard-2'));
          expect(find.byType(SalonSettingsScreen), findsNothing);
        },
      );

      // mobile-qa follow-up (2026-08-30), closing the guard-test gap
      // `mobile-security` named at the Phase 21.9 close-out. The
      // DIFFERENT-salonId case immediately above asserts a LOCATION plus the
      // ABSENCE of `SalonSettingsScreen`; neither pins what actually
      // rendered. Two known traps make that insufficient on this route:
      //
      //  1. A literal route declared before a dynamic sibling wins on
      //     declaration order alone (`my_salons_route_shadowing_test.dart`,
      //     `register_salon_route_shadowing_test.dart`), so a location
      //     string can be right while the resolved PAGE is another one
      //     entirely. Pin the resolved page TYPE.
      //  2. `context.push` produces an `ImperativeRouteMatch`, which carries
      //     no `fullPath` — a guard that happens to work for `go` and NOT
      //     for `push` (the way the settings hub's own rows navigate:
      //     `salon_settings_screen.dart` uses `context.push` throughout)
      //     would be invisible to every `router.go` case in this file.
      //
      // Both are covered at once by landing the admin on their OWN salon's
      // settings first (`go`, admitted — one `SalonSettingsScreen` mounted),
      // then PUSHING the foreign salon's settings on top. A working guard
      // leaves the count at one and mounts the roleHomePath page type; a
      // broken one mounts a SECOND `SalonSettingsScreen` — which the
      // arithmetic below distinguishes without reading a location at all.
      testWidgets('SALON_ADMIN who PUSHES a DIFFERENT salonId resolves to the '
          'roleHomePath PAGE TYPE (SalonShellScreen), never a second '
          'SalonSettingsScreen', (tester) async {
        final router = await pumpRouterAs(tester, _otherSalonAdminSession);

        // `push`, deliberately — see trap 2 above. `unawaited`: a push
        // Future completes only when the pushed route is POPPED, so awaiting
        // it here would hang the test forever.
        unawaited(router.push(RouteNames.salonManageSettings(_kSalonId)));
        await tester.pumpAndSettle();

        expect(
          find.byType(SalonSettingsScreen, skipOffstage: false),
          findsNothing,
          reason:
              'the foreign salon-1 settings page must never be built at '
              'all — `skipOffstage: false` so a page mounted BELOW the '
              'top route (which the Navigator marks offstage) still '
              'counts',
        );
        expect(
          find.byType(SalonShellScreen),
          findsOneWidget,
          reason:
              'the page actually on screen is the roleHomePath page TYPE '
              '(the salon shell) — asserted as a TYPE, not as a path '
              'string, because a literal-vs-dynamic shadow can satisfy '
              'the path while building a different page',
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) => w is SalonShellScreen && w.salonId == 'salon-guard-2',
          ),
          findsOneWidget,
          reason: "the redirect lands on the admin's OWN salon shell",
        );
      });

      testWidgets(
        'CLIENT is redirected to roleHomePath (RouteNames.clientHome), never '
        'admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _clientSession);

          router.go(RouteNames.salonManageSettings(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.clientHome);
          expect(find.byType(SalonSettingsScreen), findsNothing);
        },
      );

      testWidgets('SALON_MASTER is redirected to roleHomePath '
          '(RouteNames.salonMasterProfile), never admitted', (tester) async {
        final router = await pumpRouterAs(tester, _salonMasterSession);

        router.go(RouteNames.salonManageSettings(_kSalonId));
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.salonMasterProfile);
        expect(find.byType(SalonSettingsScreen), findsNothing);
      });

      testWidgets(
        'unauthenticated is redirected to /login by the global authRedirect '
        'gate',
        (tester) async {
          final router = await pumpRouterAs(tester, _unauthenticatedSession);

          router.go(RouteNames.salonManageSettings(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.login);
          expect(find.byType(SalonSettingsScreen), findsNothing);
        },
      );
    });

    // -------------------------------------------------------------------
    // mobile-security HIGH follow-up (2026-08-29) — `salonManageOwnerOnlyGuard`
    // for the three Phase 21.10 edit-form routes. Unlike every other group in
    // this file, these three routes now REJECT a SALON_ADMIN even on their
    // OWN `salonId` — the approved design is explicit that only the owner may
    // edit salon info (`salon_settings_screen.dart:274`). Before this guard,
    // `salonManageGuard` alone admitted a same-salon SALON_ADMIN cleanly.
    //
    // The owner-admitted cases pass a RESOLVED `mySalonsOverride` deliberately
    // (unlike the `/manage`/`/manage/settings` groups above, which leave
    // `mySalonsProvider` unoverridden to exercise the "unresolved -> ADMIT"
    // cold-deep-link fallback): `salonManageOwnerOnlyGuard` does NOT inherit
    // that fallback for these three routes — an unresolved owner is bounced,
    // not admitted (see the guard's own doc in `app_router.dart`) — so a
    // resolved override is required for the ADMIT path to be reachable here.
    // -------------------------------------------------------------------
    group('owner-only edit-form routes (mobile-security HIGH follow-up, '
        'salonManageOwnerOnlyGuard)', () {
      testWidgets('SALON_OWNER reaches profile-edit', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonProfileEdit(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage/settings/profile-edit'),
        );
        expect(find.byType(SalonProfileEditScreen), findsOneWidget);
      });

      testWidgets('SALON_OWNER reaches address-edit', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonAddressEdit(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage/settings/address-edit'),
        );
        expect(find.byType(SalonAddressEditScreen), findsOneWidget);
      });

      testWidgets('SALON_OWNER on contacts-edit lands on profile-edit', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonContactsEdit(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals(RouteNames.salonProfileEdit(_kSalonId)),
        );
        expect(find.byType(SalonProfileEditScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_ADMIN on their OWN salonId is redirected OFF profile-edit, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _adminSession);

          router.go(RouteNames.salonProfileEdit(_kSalonId));
          await tester.pumpAndSettle();

          expect(
            locationOf(router),
            equals(RouteNames.salonShell(_kSalonId)),
            reason:
                'roleHomePath(salonAdmin) forwards, via the Salon Home '
                'resolver, to the admin\'s OWN salon — this route is '
                'owner-only regardless of salonId matching',
          );
          expect(find.byType(SalonProfileEditScreen), findsNothing);
        },
      );

      testWidgets(
        'SALON_ADMIN on their OWN salonId is redirected OFF address-edit, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _adminSession);

          router.go(RouteNames.salonAddressEdit(_kSalonId));
          await tester.pumpAndSettle();

          expect(locationOf(router), equals(RouteNames.salonShell(_kSalonId)));
          expect(find.byType(SalonAddressEditScreen), findsNothing);
        },
      );

      testWidgets(
        'SALON_ADMIN on their OWN salonId is redirected OFF contacts-edit, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _adminSession);

          router.go(RouteNames.salonContactsEdit(_kSalonId));
          await tester.pumpAndSettle();

          expect(locationOf(router), equals(RouteNames.salonShell(_kSalonId)));
          expect(find.byType(SalonProfileEditScreen), findsNothing);
        },
      );

      // Phase 686 — the retired `contacts-edit` leaf must never hand a
      // non-owner to «Про салон».
      for (final (String label, AsyncValue<AuthSession> session, String home)
          in <(String, AsyncValue<AuthSession>, String)>[
            (
              'SALON_MASTER',
              _salonMasterSession,
              RouteNames.salonMasterProfile,
            ),
            ('CLIENT', _clientSession, RouteNames.clientHome),
            ('unauthenticated', _unauthenticatedSession, RouteNames.login),
          ]) {
        testWidgets('$label on contacts-edit is bounced to $home, never onto '
            'profile-edit', (tester) async {
          final router = await pumpRouterAs(tester, session);

          router.go(RouteNames.salonContactsEdit(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, home);
          expect(find.byType(SalonProfileEditScreen), findsNothing);
        });
      }

      testWidgets('the owner of ANOTHER salon on contacts-edit lands on their '
          'OWN shell, never on this salon\'s profile-edit', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[
            Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
          ]),
        );

        router.go(RouteNames.salonContactsEdit(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals(RouteNames.salonShell(_kOtherOwnedSalonId)),
        );
        expect(find.byType(SalonProfileEditScreen), findsNothing);
      });

      // The target route has its own owner-only guard, so the final location
      // cannot tell whether the leaf guards BEFORE redirecting. Evaluate the
      // leaf's own redirect to pin that order.
      testWidgets('the contacts-edit leaf itself guards first: an admin\'s '
          'redirect is never profile-edit', (tester) async {
        final router = await pumpRouterAs(tester, _adminSession);
        const String pattern = '/salons/:salonId/manage/settings/contacts-edit';
        GoRoute? findLeaf(List<RouteBase> routes) {
          for (final RouteBase r in routes) {
            if (r is GoRoute && r.path == pattern) return r;
            final GoRoute? nested = findLeaf(r.routes);
            if (nested != null) return nested;
          }
          return null;
        }

        final GoRoute leaf = findLeaf(router.configuration.routes)!;
        final String location = RouteNames.salonContactsEdit(_kSalonId);
        final String? target = await leaf.redirect!(
          tester.element(find.byType(Navigator).first),
          GoRouterState(
            router.configuration,
            uri: Uri.parse(location),
            matchedLocation: location,
            fullPath: pattern,
            path: pattern,
            pathParameters: const <String, String>{'salonId': _kSalonId},
            pageKey: const ValueKey<String>(pattern),
          ),
        );

        expect(target, isNotNull);
        expect(target, isNot(RouteNames.salonProfileEdit(_kSalonId)));
      });

      testWidgets('SALON_ADMIN on a DIFFERENT salonId is also redirected OFF '
          'profile-edit (salonManageGuard\'s own ownership check still '
          'applies first)', (tester) async {
        final router = await pumpRouterAs(tester, _otherSalonAdminSession);

        router.go(RouteNames.salonProfileEdit(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals(RouteNames.salonShell('salon-guard-2')),
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) => w is SalonProfileEditScreen && w.salonId == _kSalonId,
          ),
          findsNothing,
        );
      });

      testWidgets(
        'SALON_OWNER with mySalonsProvider still UNRESOLVED is redirected '
        'OFF profile-edit, NOT admitted — narrower than salonManageGuard\'s '
        'own cold-deep-link fallback',
        (tester) async {
          // NOT pumpAndSettle anywhere in this test: with mySalonsProvider
          // NEVER resolving, both the initial landing AND the post-redirect
          // landing render `SalonHomeResolverScreen`'s `_LoadingBody` ->
          // `SkeletonShimmerScope`, whose repeating shimmer
          // `AnimationController` never settles — mirrors the
          // `_bounceIfNotOwned` group's own `initialSettle: false`
          // precedent above, applied to BOTH pumps here.
          final router = await pumpRouterAs(
            tester,
            _ownerSession,
            mySalonsOverride: _NeverResolvingMySalons.new,
            initialSettle: false,
          );

          router.go(RouteNames.salonProfileEdit(_kSalonId));
          await tester.pump();

          expect(
            locationOf(router),
            equals(RouteNames.salonHome),
            reason:
                'roleHomePath(salonOwner) is the Salon Home resolver; it '
                'cannot forward further because mySalonsProvider is still '
                'unresolved for the resolver either — the important '
                'assertion is that the edit screen never mounts',
          );
          expect(find.byType(SalonProfileEditScreen), findsNothing);
        },
      );

      testWidgets(
        'CLIENT is redirected to roleHomePath (RouteNames.clientHome), '
        'never admitted to profile-edit',
        (tester) async {
          final router = await pumpRouterAs(tester, _clientSession);

          router.go(RouteNames.salonProfileEdit(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.clientHome);
          expect(find.byType(SalonProfileEditScreen), findsNothing);
        },
      );

      testWidgets(
        'unauthenticated is redirected to /login by the global authRedirect '
        'gate, never admitted to profile-edit',
        (tester) async {
          final router = await pumpRouterAs(tester, _unauthenticatedSession);

          router.go(RouteNames.salonProfileEdit(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.login);
          expect(find.byType(SalonProfileEditScreen), findsNothing);
        },
      );

      // Proves the guard change was NARROWED to these three routes, not
      // broadened onto the admin-permitted surfaces.
      testWidgets('SALON_ADMIN on their OWN salonId still reaches /manage', (
        tester,
      ) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonManage(_kSalonId));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_ADMIN on their OWN salonId still reaches /manage/settings',
        (tester) async {
          final router = await pumpRouterAs(tester, _adminSession);

          router.go(RouteNames.salonManageSettings(_kSalonId));
          await tester.pumpAndSettle();

          expect(
            locationOf(router),
            equals('/salons/$_kSalonId/manage/settings'),
          );
          expect(find.byType(SalonSettingsScreen), findsOneWidget);
        },
      );

      testWidgets(
        'SALON_ADMIN on their OWN salonId still reaches /manage/invite',
        (tester) async {
          final router = await pumpRouterAs(tester, _adminSession);

          router.go(RouteNames.salonInviteStaff(_kSalonId));
          await tester.pumpAndSettle();

          expect(
            locationOf(router),
            equals('/salons/$_kSalonId/manage/invite'),
          );
          expect(find.byType(InviteStaffScreen), findsOneWidget);
        },
      );
    });

    // -------------------------------------------------------------------
    // mobile-qa gap-closure (2026-08-28) — `/salons/:salonId/shell`
    // (Phase 21.8) had NO route-guard coverage at all: `salonManageGuard` is
    // reused VERBATIM for this route (see `app_router.dart`'s own comment on
    // that `GoRoute`), so its ownership-binding behaviour is already proven
    // by every group above — this one just confirms the SAME guard is
    // actually WIRED onto `/shell`, asserting on `SalonShellScreen` (not
    // `SalonManagementProfileScreen`, which the shell also mounts internally
    // for its Салон tab — asserting on the wrong type here would pass for
    // the wrong reason).
    // -------------------------------------------------------------------
    group('/salons/:salonId/shell (Phase 21.8 — reuses salonManageGuard)', () {
      testWidgets('SALON_OWNER is ADMITTED on a salon they own', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonShell(_kSalonId));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals('/salons/$_kSalonId/shell'));
        expect(find.byType(SalonShellScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_OWNER is redirected away from a salon they do NOT own, '
        'never admitted',
        (tester) async {
          final router = await pumpRouterAs(
            tester,
            _ownerSession,
            mySalonsOverride: () => _ResolvedMySalons(const <Salon>[
              Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
            ]),
          );

          // `_kSalonId` is NOT in the resolved list above.
          router.go(RouteNames.salonShell(_kSalonId));
          await tester.pumpAndSettle();

          expect(
            locationOf(router),
            equals(RouteNames.salonShell(_kOtherOwnedSalonId)),
            reason:
                'roleHomePath(salonOwner) forwards, via the Salon Home '
                'resolver, to a salon the owner actually owns — never the '
                'requested, unowned $_kSalonId',
          );
          expect(
            find.byWidgetPredicate(
              (Widget w) => w is SalonShellScreen && w.salonId == _kSalonId,
            ),
            findsNothing,
            reason: 'the unowned salonId must never be admitted',
          );
        },
      );

      testWidgets('phase 391: ?tab=reviews is parsed onto openReviewsTab', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonShell(_kSalonId, openReviews: true));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/shell?tab=reviews'),
        );
        final SalonShellScreen shell = tester.widget(
          find.byType(SalonShellScreen),
        );
        expect(shell.openReviewsTab, isTrue);
        expect(shell.initialNavTab, isNull);
        await tester.pumpWidget(const SizedBox());
        // fixed-wait-ok: crosses the reviews providers' 5-minute keepAlive TTL so no timer outlives the test
        await tester.pump(const Duration(minutes: 6));
      });

      testWidgets('M684: ?tab=bookings opens the shell on «Записи»', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonShell(_kSalonId, openBookings: true));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/shell?tab=bookings'),
        );
        final SalonShellScreen shell = tester.widget(
          find.byType(SalonShellScreen),
        );
        expect(shell.initialNavTab, kSalonBookingsNavTab);
        expect(shell.openReviewsTab, isFalse);
        await tester.pumpWidget(const SizedBox());
        // fixed-wait-ok: crosses the board's keepAlive TTLs so no timer outlives the test
        await tester.pump(const Duration(minutes: 40));
      });

      test('M684: the salonShell tab flags are exclusive', () {
        expect(
          () => RouteNames.salonShell(
            _kSalonId,
            openTeam: true,
            openBookings: true,
          ),
          throwsA(isA<AssertionError>()),
        );
        expect(
          () => RouteNames.salonShell(
            _kSalonId,
            openReviews: true,
            openBookings: true,
          ),
          throwsA(isA<AssertionError>()),
        );
      });

      // `?tab` parse (allow-list, EXACT-match, case-sensitive). Documented
      // outcomes: `Reviews` (wrong case), empty and unknown values are ignored
      // -> «Про салон» (no tab flags). A DUPLICATE key resolves to the LAST
      // value (`Uri.queryParameters`), so `tab=reviews&tab=team` is the team
      // landing and `tab=team&tab=reviews` the reviews landing.
      for (final ({String query, bool reviews, int? navTab}) c
          in <({String query, bool reviews, int? navTab})>[
            (query: 'tab=bogus', reviews: false, navTab: null),
            (query: 'tab=Reviews', reviews: false, navTab: null),
            (query: 'tab=', reviews: false, navTab: null),
            (query: 'tab', reviews: false, navTab: null),
            (query: 'tab=reviews&tab=team', reviews: false, navTab: 2),
            (query: 'tab=team&tab=reviews', reviews: true, navTab: null),
          ]) {
        testWidgets('phase 391: ?${c.query} -> openReviewsTab=${c.reviews}, '
            'initialNavTab=${c.navTab}', (tester) async {
          final router = await pumpRouterAs(
            tester,
            _ownerSession,
            mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
          );

          router.go('/salons/$_kSalonId/shell?${c.query}');
          await tester.pumpAndSettle();

          final SalonShellScreen shell = tester.widget(
            find.byType(SalonShellScreen),
          );
          expect(shell.openReviewsTab, c.reviews);
          expect(shell.initialNavTab, c.navTab);
          await tester.pumpWidget(const SizedBox());
          // fixed-wait-ok: crosses the reviews providers' 5-minute keepAlive TTL so no timer outlives the test
          await tester.pump(const Duration(minutes: 6));
        });
      }

      testWidgets('phase 391: SALON_ADMIN on their own salon with '
          '?tab=reviews is admitted with openReviewsTab', (tester) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonShell(_kSalonId, openReviews: true));
        await tester.pumpAndSettle();

        final SalonShellScreen shell = tester.widget(
          find.byType(SalonShellScreen),
        );
        expect(shell.openReviewsTab, isTrue);
        expect(shell.salonId, _kSalonId);
        await tester.pumpWidget(const SizedBox());
        // fixed-wait-ok: crosses the reviews providers' 5-minute keepAlive TTL so no timer outlives the test
        await tester.pump(const Duration(minutes: 6));
      });

      testWidgets(
        'phase 391: SALON_MASTER with ?tab=reviews is still bounced',
        (tester) async {
          final router = await pumpRouterAs(tester, _salonMasterSession);

          router.go(RouteNames.salonShell(_kSalonId, openReviews: true));
          await tester.pumpAndSettle();

          expect(find.byType(SalonShellScreen), findsNothing);
          expect(locationOf(router), isNot(contains('/shell')));
        },
      );

      testWidgets('SALON_ADMIN is ADMITTED on their OWN salonId', (
        tester,
      ) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonShell(_kSalonId));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals('/salons/$_kSalonId/shell'));
        expect(find.byType(SalonShellScreen), findsOneWidget);
      });

      testWidgets('SALON_ADMIN is redirected to their OWN salon on a DIFFERENT '
          'salonId, never admitted to the requested one', (tester) async {
        final router = await pumpRouterAs(tester, _otherSalonAdminSession);

        router.go(RouteNames.salonShell(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals(RouteNames.salonShell('salon-guard-2')),
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) => w is SalonShellScreen && w.salonId == _kSalonId,
          ),
          findsNothing,
          reason: 'the unrequested salonId must never be admitted',
        );
      });
    });

    // -------------------------------------------------------------------
    // mobile-security follow-up (2026-08-30) — Phase 21.11's
    // `/salons/:salonId/pending-invites` reuses `salonManageGuard` VERBATIM
    // (`app_router.dart`'s own Phase 21.11 doc) but shipped with NO group of
    // its own here, so the route was in exactly the state this file's header
    // describes: `redirect: salonManageGuard` could be deleted from that
    // GoRoute outright and every test in the repo stayed green
    // (`navigation_links_test.dart`'s NL-R01 only calls `findMatch`, which
    // never invokes `redirect`; `salon_pending_invites_screen_test.dart`
    // builds its OWN router with no `redirect:` wired).
    //
    // This matters more here than on a read-only surface: the screen behind
    // this route both LISTS invitee email addresses (PII) and exposes a
    // DESTRUCTIVE `DELETE .../invites/{inviteId}`, so a lost guard is an
    // any-authenticated-user "cancel someone else's salon's invitations"
    // hole, not just an information leak.
    //
    // Matrix mirrors the `/salons/:salonId/manage` exemplar exactly (same
    // guard, so the same admit/redirect contract), plus the ownership-bound
    // SALON_OWNER case the `/shell` group pins for its own route.
    // -------------------------------------------------------------------
    group('/salons/:salonId/pending-invites (Phase 21.11)', () {
      testWidgets('SALON_OWNER is ADMITTED on a salon they own', (
        tester,
      ) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
        );

        router.go(RouteNames.salonPendingInvites(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/pending-invites'),
        );
        expect(find.byType(SalonPendingInvitesScreen), findsOneWidget);
      });

      testWidgets('SALON_OWNER is redirected off a salon they do NOT own once '
          'mySalonsProvider RESOLVES, never admitted', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[
            Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
          ]),
        );

        // `_kSalonId` is NOT in the resolved list above.
        router.go(RouteNames.salonPendingInvites(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          isNot(equals('/salons/$_kSalonId/pending-invites')),
          reason:
              'the guard must bounce an owner off a salon absent from '
              'their RESOLVED mySalonsProvider list',
        );
        expect(
          find.byWidgetPredicate(
            (Widget w) =>
                w is SalonPendingInvitesScreen && w.salonId == _kSalonId,
          ),
          findsNothing,
          reason:
              'the unowned salonId must never reach the invite list — that '
              'screen both renders invitee emails and can DELETE the '
              'invitations',
        );
      });

      testWidgets('SALON_ADMIN is ADMITTED on their OWN salonId', (
        tester,
      ) async {
        final router = await pumpRouterAs(tester, _adminSession);

        router.go(RouteNames.salonPendingInvites(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/pending-invites'),
        );
        expect(find.byType(SalonPendingInvitesScreen), findsOneWidget);
      });

      testWidgets(
        'SALON_ADMIN of salon A is redirected OFF salon B\'s pending-invites '
        'path, never admitted',
        (tester) async {
          // `_otherSalonAdminSession` is bound to `salon-guard-2`; the route
          // below asks for `_kSalonId` — a DIFFERENT salon.
          final router = await pumpRouterAs(tester, _otherSalonAdminSession);

          router.go(RouteNames.salonPendingInvites(_kSalonId));
          await tester.pumpAndSettle();

          expect(
            locationOf(router),
            equals(RouteNames.salonShell('salon-guard-2')),
            reason:
                'roleHomePath(salonAdmin) forwards, via the Salon Shell '
                'resolver, to the admin\'s OWN salon — never the requested one',
          );
          expect(
            find.byWidgetPredicate(
              (Widget w) =>
                  w is SalonPendingInvitesScreen && w.salonId == _kSalonId,
            ),
            findsNothing,
            reason:
                'an admin must never read or cancel another salon\'s '
                'invitations',
          );
        },
      );

      testWidgets(
        'CLIENT is redirected to roleHomePath (RouteNames.clientHome), never '
        'admitted',
        (tester) async {
          final router = await pumpRouterAs(tester, _clientSession);

          router.go(RouteNames.salonPendingInvites(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.clientHome);
          expect(find.byType(SalonPendingInvitesScreen), findsNothing);
        },
      );

      testWidgets('SALON_MASTER is redirected to roleHomePath '
          '(RouteNames.salonMasterProfile), never admitted', (tester) async {
        final router = await pumpRouterAs(tester, _salonMasterSession);

        router.go(RouteNames.salonPendingInvites(_kSalonId));
        await tester.pumpAndSettle();

        expectBouncedTo(router, RouteNames.salonMasterProfile);
        expect(find.byType(SalonPendingInvitesScreen), findsNothing);
      });

      testWidgets(
        'unauthenticated is redirected to /login by the global authRedirect '
        'gate',
        (tester) async {
          final router = await pumpRouterAs(tester, _unauthenticatedSession);

          router.go(RouteNames.salonPendingInvites(_kSalonId));
          await tester.pumpAndSettle();

          expectBouncedTo(router, RouteNames.login);
          expect(find.byType(SalonPendingInvitesScreen), findsNothing);
        },
      );
    });

    // -------------------------------------------------------------------
    // Phase 21.1 QA follow-up — the guard's SALON_OWNER arm is no longer
    // role-only: it now reads `mySalonsProvider`'s RESOLVED value and binds
    // the owner to the salons they actually own, closing the
    // `TODO(phase-21.1)` the Phase 21.2 arm left behind. Three cases:
    // resolved+owned -> ADMIT, resolved+NOT owned -> redirect,
    // unresolved -> ADMIT (the documented cold-deep-link fallback).
    //
    // MUTATION-VERIFIED (mobile-qa, 2026-08-28) — commenting out the
    // ownership `if (salons != null && !salons.any(...))` check in
    // `salonManageGuard` (`app_router.dart`) turns the "resolved+NOT owned"
    // case below RED (it stays admitted instead of redirecting) while the
    // OTHER two cases in this group stay green — restoring the check turns
    // it back GREEN with a clean `git diff`. See the QA report for the
    // exact commands run.
    // -------------------------------------------------------------------
    group('SALON_OWNER ownership binding (Phase 21.1 QA follow-up)', () {
      testWidgets(
        'mySalonsProvider RESOLVED and the route salonId IS in the list -> '
        'ADMITTED',
        (tester) async {
          final router = await pumpRouterAs(
            tester,
            _ownerSession,
            mySalonsOverride: () => _ResolvedMySalons(const <Salon>[
              _kSalon,
              Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
            ]),
          );

          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
          expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
        },
      );

      testWidgets(
        'mySalonsProvider RESOLVED and the route salonId is NOT in the list '
        '-> redirected to roleHomePath, never admitted',
        (tester) async {
          final router = await pumpRouterAs(
            tester,
            _ownerSession,
            mySalonsOverride: () => _ResolvedMySalons(const <Salon>[
              Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
            ]),
          );

          // `_kSalonId` is NOT in the resolved list above.
          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          // Phase 21.8 — roleHomePath(salonOwner) now resolves through the
          // Salon Shell landing (a transient resolver), which forwards to
          // the salon the owner actually owns (`_kOtherOwnedSalonId`, the
          // list's only entry) — never the requested, unowned `_kSalonId`.
          expect(
            locationOf(router),
            equals(RouteNames.salonShell(_kOtherOwnedSalonId)),
          );
          expect(
            find.byWidgetPredicate(
              (Widget w) =>
                  w is SalonManagementProfileScreen && w.salonId == _kSalonId,
            ),
            findsNothing,
            reason: 'the unowned salonId must never be admitted',
          );
        },
      );

      testWidgets('mySalonsProvider still UNRESOLVED -> ADMITTED (documented '
          'cold-deep-link fallback — a redirect: callback must never await '
          'the network)', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: _NeverResolvingMySalons.new,
          initialSettle: false,
        );

        router.go(RouteNames.salonManage(_kSalonId));
        await tester.pumpAndSettle();

        expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });
    });

    // -------------------------------------------------------------------
    // Phase 21.1 QA follow-up — `SalonManagementProfileScreen._bounceIfNotOwned`
    // closes the guard's own "unresolved -> ADMIT" window: once
    // `mySalonsProvider` resolves to a list that excludes the mounted
    // `salonId`, the screen itself bounces the owner to `roleHomePath`
    // (`RouteNames.mySalons`) via `ref.listen`. This is the ONLY mechanism
    // that closes that window — the guard's own `redirect:` never re-runs on
    // its own after the initial navigation.
    // -------------------------------------------------------------------
    group('_bounceIfNotOwned (Phase 21.1 QA follow-up, closes the guard '
        'window)', () {
      testWidgets(
        'cold deep link is admitted (mySalonsProvider unresolved), then '
        'bounces to RouteNames.mySalons once it resolves EXCLUDING the '
        'mounted salonId',
        (tester) async {
          final deferred = _DeferredMySalons();
          final container = makeContainer(
            _ownerSession,
            mySalonsOverride: () => deferred,
          );
          final router = container.read(appRouterProvider);
          addTearDown(router.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: _RouterApp(router: router),
            ),
          );
          // Bounded pump, NOT pumpAndSettle — mySalonsProvider is still
          // unresolved at this point, so the transient MySalonsScreen
          // landing renders SkeletonShimmerScope's never-settling repeating
          // shimmer (see pumpRouterAs's own `initialSettle` doc for the full
          // rationale). The router.go(...) below navigates away from it
          // before any subsequent pumpAndSettle.
          await tester.pump();

          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          // Admitted while unresolved — the guard's documented fallback.
          expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
          expect(find.byType(SalonManagementProfileScreen), findsOneWidget);

          // Now resolve mySalonsProvider to a list that does NOT include
          // the mounted salonId — the screen's own ref.listen must bounce.
          deferred.resolve(const <Salon>[
            Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
          ]);
          await tester.pumpAndSettle();

          // Phase 21.8 — `_bounceIfNotOwned` still calls
          // `context.go(roleHomePath(role))`, but that now resolves to the
          // Salon Shell landing, which forwards to the salon the owner
          // actually owns (`_kOtherOwnedSalonId`) rather than the old
          // `RouteNames.mySalons` hub.
          expect(
            locationOf(router),
            equals(RouteNames.salonShell(_kOtherOwnedSalonId)),
            reason:
                '_bounceIfNotOwned must fire once mySalonsProvider resolves '
                'and the owner turns out not to own this salon',
          );
          expect(
            find.byWidgetPredicate(
              (Widget w) =>
                  w is SalonManagementProfileScreen && w.salonId == _kSalonId,
            ),
            findsNothing,
          );
          expect(find.byType(MySalonsScreen), findsNothing);
        },
      );

      testWidgets(
        'resolves INCLUDING the mounted salonId -> stays put, no bounce',
        (tester) async {
          final deferred = _DeferredMySalons();
          final container = makeContainer(
            _ownerSession,
            mySalonsOverride: () => deferred,
          );
          final router = container.read(appRouterProvider);
          addTearDown(router.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: _RouterApp(router: router),
            ),
          );
          // Bounded pump, NOT pumpAndSettle — mySalonsProvider is still
          // unresolved at this point, so the transient MySalonsScreen
          // landing renders SkeletonShimmerScope's never-settling repeating
          // shimmer (see pumpRouterAs's own `initialSettle` doc for the full
          // rationale). The router.go(...) below navigates away from it
          // before any subsequent pumpAndSettle.
          await tester.pump();

          router.go(RouteNames.salonManage(_kSalonId));
          await tester.pumpAndSettle();

          deferred.resolve(const <Salon>[_kSalon]);
          await tester.pumpAndSettle();

          expect(locationOf(router), equals('/salons/$_kSalonId/manage'));
          expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
        },
      );
    });

    // -------------------------------------------------------------------
    // mobile-security MEDIUM follow-up (2026-08-28) — `salonManageGuard`'s
    // SALON_OWNER arm used to trust `ref.read(mySalonsProvider).value`
    // regardless of whether the STATE it came from was genuinely resolved.
    // Riverpod's `copyWithPrevious` keeps the previous `AsyncData`'s `.value`
    // attached to a LATER `AsyncError` (e.g. right after a cross-account
    // login on the same device — owner A logs out, owner B logs in, no app
    // restart — while `mySalonsProvider` refetches and fails). A `.value`
    // read alone cannot distinguish that stale-but-present value from a
    // genuinely resolved one, so the guard's ownership check could fire
    // against DATA FROM A DIFFERENT ACCOUNT.
    //
    // This group pins the fix: the guard now only trusts `.value` when the
    // state is the concrete `AsyncData` subtype. An `AsyncError` — even one
    // whose `.value` still carries a stale list — must fall through to the
    // SAME "not resolved yet -> ADMIT" fallback a genuine cold deep link
    // gets, never to the ownership-bound branch.
    //
    // Why the mismatched-list shape (not a matching one) is what actually
    // PROVES the fix: when the stale `.value` happens to CONTAIN the route's
    // salonId, both the old (`.value`-trusting) and new (`AsyncData`-gated)
    // code land on the same observable outcome — ADMIT — just for different
    // (one wrong, one right) reasons a router-outcome assertion cannot tell
    // apart. The old bug is only OBSERVABLE, and therefore only
    // mutation-provable, when the stale `.value` does NOT contain the
    // route's salonId: the old code reads that as "resolved AND not owned"
    // and wrongly REDIRECTS a legitimate owner away from their own salon
    // based on another account's leftover cache; the fixed code correctly
    // reads the AsyncError as unresolved and ADMITS, exactly like a cold
    // deep link.
    //
    // MUTATION-VERIFIED (2026-08-28) — reverting `app_router.dart`'s
    // `AsyncData<List<Salon>>` type-gate back to a bare `.value` read turns
    // this test RED (it redirects to `RouteNames.mySalons` instead of
    // admitting); restoring the gate turns it back GREEN with a clean `git
    // diff`.
    group('SALON_OWNER ownership binding does not trust a stale .value '
        '(mobile-security MEDIUM follow-up)', () {
      testWidgets('AsyncError with a previous .value that does NOT contain the '
          'route salonId is treated as UNRESOLVED -> ADMITTED, never as '
          'resolved-and-not-owned', (tester) async {
        final stale = _StaleErrorMySalons(const <Salon>[
          Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
        ]);
        final container = makeContainer(
          _ownerSession,
          mySalonsOverride: () => stale,
        );
        final router = container.read(appRouterProvider);
        addTearDown(router.dispose);

        // Resolve the FIRST build to AsyncData — the "owner A" snapshot.
        final List<Salon> firstResolved = await container.read(
          mySalonsProvider.future,
        );
        expect(
          firstResolved,
          equals(const <Salon>[
            Salon(id: _kOtherOwnedSalonId, name: 'Second Owned Salon'),
          ]),
        );
        expect(container.read(mySalonsProvider), isA<AsyncData<List<Salon>>>());

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: _RouterApp(router: router),
          ),
        );
        await tester.pumpAndSettle();

        // Force a rebuild that THROWS — Riverpod's own `copyWithPrevious`
        // keeps the just-resolved (mismatched) list attached to the
        // resulting AsyncError's `.value`, exactly the shape a real
        // cross-account refresh failure leaves behind.
        //
        // Phase 21.8 — the initial landing now goes THROUGH the Salon Shell
        // resolver, which (unlike the old direct `MySalonsScreen` landing)
        // does not stay mounted watching `mySalonsProvider` once it has
        // forwarded onward — its embedded `SalonManagementProfileScreen`
        // children skip `_bounceIfNotOwned` (H1b) entirely, so nothing in
        // the mounted tree watches `mySalonsProvider` any more. With no
        // active widget watcher, bare `tester.pump()`s no longer drive the
        // invalidated rebuild forward (pre-Phase-21.8, `MySalonsScreen`'s own
        // `ref.watch` did). Await the provider's own `.future` instead — this
        // reads (and thus drives) the CURRENT rebuild directly, regardless of
        // whether anything is watching it.
        container.invalidate(mySalonsProvider);
        await container.read(mySalonsProvider.future).catchError((_) {
          return const <Salon>[];
        });
        await tester.pump();

        final AsyncValue<List<Salon>> midState = container.read(
          mySalonsProvider,
        );
        expect(
          midState,
          isA<AsyncError<List<Salon>>>(),
          reason:
              'the rebuild must actually fail for this test to exercise '
              'the AsyncError-with-stale-.value shape',
        );
        expect(
          midState.value,
          isNotNull,
          reason:
              'copyWithPrevious must retain the stale list on .value — '
              'this IS the exploitable shape the fix guards against',
        );
        expect(
          midState.value!.any((Salon s) => s.id == _kSalonId),
          isFalse,
          reason:
              'the stale snapshot deliberately does NOT contain the '
              'route salonId — this is the mismatched case that makes '
              'the old bug OBSERVABLE (see group doc)',
        );

        router.go(RouteNames.salonManage(_kSalonId));
        await tester.pumpAndSettle();

        expect(
          locationOf(router),
          equals('/salons/$_kSalonId/manage'),
          reason:
              'an AsyncError state must be treated as UNRESOLVED — same '
              'as a cold deep link — never as a resolved-and-not-owned '
              'redirect target sourced from a stale, possibly '
              'cross-account, cached value',
        );
        expect(find.byType(SalonManagementProfileScreen), findsOneWidget);
      });
    });

    // Phase 367 (9.6, D6) — `/owner/edit/personal` reuses the SALON_OWNER-only
    // `mySalonsGuard`. Before this group nothing exercised that `redirect:`
    // on this route (`navigation_links_test` only resolves the path via
    // `findMatch`, which never runs a redirect), so dropping or swapping the
    // guard stayed green while every other role reached the owner's
    // «Особисті дані».
    // Phase 686 D10 — only the OWNER lost the personal Instagram field.
    group('«Особисті дані» Instagram per role (Phase 686)', () {
      testWidgets('INDEPENDENT_MASTER masterEditPersonal still shows '
          'Instagram', (tester) async {
        // `makeContainer` already settles `masterProfileProvider`.
        final router = await pumpRouterAs(tester, _independentSession);

        router.go(RouteNames.masterEditPersonal);
        await tester.pumpAndSettle();

        expect(find.byType(PersonalInfoEditScreen), findsOneWidget);
        expect(find.byKey(const Key('field-instagram')), findsOneWidget);
      });
    });

    group('/owner/edit/personal (Phase 367, mySalonsGuard)', () {
      testWidgets('SALON_OWNER is ADMITTED onto the reused master '
          'PersonalInfoEditScreen (Phase 399)', (tester) async {
        final router = await pumpRouterAs(
          tester,
          _ownerSession,
          mySalonsOverride: () => _ResolvedMySalons(const <Salon>[_kSalon]),
          extraOverrides: <Object>[
            clientEditProfileProvider.overrideWith(
              _SettledOwnerEditProfile.new,
            ),
          ],
        );

        router.go(RouteNames.ownerEditPersonal);
        await tester.pumpAndSettle();

        expect(locationOf(router), equals(RouteNames.ownerEditPersonal));
        expect(find.byType(PersonalInfoEditScreen), findsOneWidget);
        expect(find.byType(ClientPersonalInfoEditScreen), findsNothing);
      });

      for (final (String label, AsyncValue<AuthSession> session, String home)
          in <(String, AsyncValue<AuthSession>, String)>[
            ('CLIENT', _clientSession, RouteNames.clientHome),
            ('SALON_ADMIN', _adminSession, RouteNames.salonShell(_kSalonId)),
            (
              'SALON_MASTER',
              _salonMasterSession,
              RouteNames.salonMasterProfile,
            ),
            (
              'INDEPENDENT_MASTER',
              _independentSession,
              RouteNames.masterProfile,
            ),
            ('unauthenticated', _unauthenticatedSession, RouteNames.login),
          ]) {
        testWidgets('$label is bounced off ${RouteNames.ownerEditPersonal} to '
            '$home, never admitted', (tester) async {
          final router = await pumpRouterAs(tester, session);

          router.go(RouteNames.ownerEditPersonal);
          await tester.pumpAndSettle();

          expectBouncedTo(router, home);
          expect(find.byType(PersonalInfoEditScreen), findsNothing);
          expect(find.byType(ClientPersonalInfoEditScreen), findsNothing);
        });
      }
    });
  });
}
