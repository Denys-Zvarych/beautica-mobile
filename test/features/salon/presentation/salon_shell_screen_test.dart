// Phase 21.8 QA follow-up — widget tests for [SalonShellScreen].
//
// Before this file the shell had almost no direct coverage: only the
// router-tier `role_landing_chrome_test.dart` mounted it, and only through
// ONE fixture (a salon the owner already owns) that never exercises tab
// switching, the LAZY TABS mechanism, or the provider's per-salonId reset.
//
// NAV INDEX vs STACK SLOT (mobile-perf LOW follow-up, 2026-08-30)
// ---------------------------------------------------------------
// The shell no longer mounts one `IndexedStack` child per nav destination.
// «Салон» (nav 0) and «Команда» (nav 2) used to be two byte-identical
// `SalonManagementProfileScreen` configurations differing only by `Key`, so
// one of them was always offstage re-rendering what the user was already
// looking at. They now share ONE host, and the stack has 3 children:
//
//   nav 0 «Салон» ─┬─> stack slot 0 (the one profile host)
//   nav 2 «Команда»┘
//   nav 1 «Записи» ──> stack slot 1
//   nav 3 «Профіль»──> stack slot 2 (ADMIN only — Phase 384: an OWNER's
//                       «Профіль» tap leaves the shell for owner master
//                       mode, `RouteNames.ownerMasterProfile`)
//
// Assertions below therefore distinguish the two index spaces explicitly:
// `SalonBottomNav.currentIndex` is a NAV index (0..3), `IndexedStack.index`
// is a STACK SLOT (0..2). Conflating them is the bug this note exists to
// prevent a future reader from reintroducing.
//
// Covers:
//   1. Салон renders by default; Записи/Профіль are lazy (`SizedBox.shrink`)
//      until first visited.
//   2. Tapping each `SalonBottomNav` tile switches the visible body to the
//      MAPPED `IndexedStack.index`, while the nav highlight keeps the nav
//      index.
//   3. Exactly ONE `SalonManagementProfileScreen` exists in the tree, serving
//      both «Салон» and «Команда», controlled from the shared
//      `salonManageTabProvider` value (the dedupe itself).
//   4. Once visited, a slot's real widget REPLACES the lazy placeholder
//      permanently (not just for the one frame it was selected).
//   5. Switching away and back to a visited slot preserves that slot's State
//      object — the whole point of the lazy-but-never-disposed design
//      (`IndexedStack` never uses Offstage/TickerMode for its non-current
//      children, so nothing here needs `AutomaticKeepAliveClientMixin`) —
//      and, since «Салон»/«Команда» are now one child, moving between THOSE
//      two destinations must not re-mount anything at all.
//   6. `salonShellProvider` is family-keyed on `salonId` — selecting a tab
//      for one salon leaves a DIFFERENT salon's provider instance untouched
//      at its default (0).
//
// Ownership-bounce coverage (the H1b double-mount hazard + the AsyncData
// concrete-subtype gate) lives in `role_landing_chrome_test.dart` (H1b) and
// its own regression group below — see that file and
// `salon_management_profile_screen_test.dart` for the sibling gate.

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart' show CancelToken;
import 'package:beautica_mobile/features/booking/application/pending_booking_actions_count.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/network/page_response.dart';
import 'package:beautica_mobile/features/clients/data/client_repository.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/features/clients/presentation/clients_screen.dart';
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:beautica_mobile/core/storage/secure_storage.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/bookings_day_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_shell_provider.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/admin_own_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/owner_own_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/widgets/salon_shell_tab_placeholder.dart';
import 'package:beautica_mobile/features/salon/application/salon_manage_capability.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:beautica_mobile/shared/widgets/salon_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/test_container.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../helpers/authed_router_harness.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_bookings_screen.dart';

/// Records the scope of every list request; serves an empty roster.
class _ClientsRepoProbe implements ClientRepository {
  // M510 — the card reads are not exercised here.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  final List<ClientListScope> scopes = <ClientListScope>[];

  @override
  Future<PageResponse<ClientSummary>> list(
    ClientListScope scope, {
    String? q,
    int page = 0,
    int size = kClientPageSize,
    CancelToken? cancelToken,
  }) async {
    scopes.add(scope);
    return const PageResponse<ClientSummary>(
      items: <ClientSummary>[],
      page: 0,
      totalPages: 0,
      totalElements: 0,
    );
  }
}

const String _kSalonId = 'shell-salon-1';
const String _kOtherSalonId = 'shell-salon-2';

const _stubOwner = User(
  id: 'owner-shell-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Власник',
);

const _stubAdmin = User(
  id: 'admin-shell-1',
  email: 'admin@beautica.ua',
  role: UserRole.salonAdmin,
  firstName: 'Ірина',
  lastName: 'Адміністратор',
  salonId: _kSalonId,
);

const _stubSalon = Salon(id: _kSalonId, name: 'Salon Shell Test');

class _OwnerAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _stubOwner, accessToken: 'tok');
}

class _AdminAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _stubAdmin, accessToken: 'tok');
}

/// Auth that never resolves — `authUserRoleOrNull` reads `null` for the whole
/// test (Phase 384 null-role spec).
class _PendingAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() => Completer<AuthSession>().future;
}

/// [MySalons] stub that resolves immediately to a list CONTAINING
/// [_kSalonId] — the owner genuinely owns the shell's salon, so
/// `_bounceIfNotOwned` never fires and does not interfere with the tab
/// mechanics under test here.
class _OwnedMySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[_stubSalon];
}

/// [SalonManagementProfile] stub that resolves immediately — settles both
/// the Салон and Команда tabs (same family key, `_kSalonId`) off the real
/// Dio stack.
class _SettledSalonManagementProfile extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async =>
      (_stubSalon, const <SalonStaffMember>[]);
}

/// Phase 414 perf — the salon manage screen warms the booking-links load for
/// owner / admin (`ref.listen(bookingLinksVisibleProvider, ...)`); without
/// this the read reaches the real Dio client (`BookingLinksApi.getMine`) and
/// leaves a pending Timer behind.
///
/// The load never settles (the "first in-flight load" state, which reads as
/// NOT visible): a SETTLED load is pinned by `bookingLinksForAccount` and its
/// 60 s TTL timer would outlive every test whose container outlives the tree.
/// An error is no better (Riverpod 3 retries it on a timer). No test in this
/// file asserts on booking links.
class _PendingBookingLinksRepository implements BookingLinksRepository {
  _PendingBookingLinksRepository();

  final Completer<BookingLinks> _never = Completer<BookingLinks>();

  @override
  Future<BookingLinks> getMine() => _never.future;

  @override
  Future<BookingLinkMutationOutcome> regenerate(BookingLink link) =>
      throw UnimplementedError();
}

Object _bookingLinksOverride() => bookingLinksRepositoryProvider
    .overrideWithValue(_PendingBookingLinksRepository());

List<Object> _ownerOverrides() => <Object>[
  // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
  portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
  // «Записи» nav badge (2026-11-05): no real Dio count request.
  pendingBookingActionsCountProvider.overrideWith((ref, scope) async => 0),
  _bookingLinksOverride(),
  authProvider.overrideWith(_OwnerAuthNotifier.new),
  mySalonsProvider.overrideWith(_OwnedMySalons.new),
  salonManagementProfileProvider(
    _kSalonId,
  ).overrideWith(_SettledSalonManagementProfile.new),
];

/// [ClientEditProfile] stub that resolves immediately to the signed-in admin.
///
/// Phase 21.16 — slot 2's admin branch is a real [AdminOwnProfileScreen] now,
/// and that screen's identity read is the keepAlive `GET /users/me`
/// (`clientEditProfileProvider`, reused verbatim — see its own doc). Without
/// this the shell's admin cases would reach the real Dio stack and trip the
/// suite-wide no-network `HttpOverrides`.
class _SettledClientEditProfile extends ClientEditProfile {
  @override
  Future<User> build() async => _stubAdmin;
}

List<Object> _adminOverrides() => <Object>[
  // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
  portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
  // «Записи» nav badge (2026-11-05): no real Dio count request.
  pendingBookingActionsCountProvider.overrideWith((ref, scope) async => 0),
  _bookingLinksOverride(),
  authProvider.overrideWith(_AdminAuthNotifier.new),
  clientEditProfileProvider.overrideWith(_SettledClientEditProfile.new),
  salonManagementProfileProvider(
    _kSalonId,
  ).overrideWith(_SettledSalonManagementProfile.new),
];

// ---------------------------------------------------------------------------
// Phase 287 — last-visited salon recording. Fixtures below back the writer
// test cases at the bottom of this file.
// ---------------------------------------------------------------------------

/// [MySalons] stub that resolves to a list containing BOTH [_kSalonId] and
/// [_kOtherSalonId] — needed so `should_writeLastSalon_when_salonIdChanges`
/// can rebuild the SAME owner-scoped shell element from one salon to the
/// other without `_bounceIfNotOwned` navigating the element away out from
/// under the test (it bounces the moment the shell's `widget.salonId` is not
/// found in `mySalonsProvider`'s resolved list).
class _MultiOwnedMySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    _stubSalon,
    Salon(id: _kOtherSalonId, name: 'Salon Shell Test — Other'),
  ];
}

List<Object> _ownerOverridesMultiSalon() => <Object>[
  // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
  portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
  // «Записи» nav badge (2026-11-05): no real Dio count request.
  pendingBookingActionsCountProvider.overrideWith((ref, scope) async => 0),
  _bookingLinksOverride(),
  authProvider.overrideWith(_OwnerAuthNotifier.new),
  mySalonsProvider.overrideWith(_MultiOwnedMySalons.new),
  salonManagementProfileProvider(
    _kSalonId,
  ).overrideWith(_SettledSalonManagementProfile.new),
  salonManagementProfileProvider(
    _kOtherSalonId,
  ).overrideWith(_SettledSalonManagementProfile.new),
];

/// [SecureStorage] test double for the Phase 287 writer cases — wraps a
/// `FakeSecureStorage` (so reads/writes for every OTHER key behave exactly as
/// the rest of the suite expects) while instrumenting `writeLastSalon`
/// specifically:
///   - [writeLastSalonCallCount] — a byte-identical re-write of the SAME
///     envelope is otherwise indistinguishable from "never wrote again"
///     (mobile-qa "fixture values can defang assertions" trap) — a call
///     COUNTER is the only way `should_notWriteLastSalon_when_salonIdUnchanged`
///     can tell the two apart.
///   - [throwOnWrite] — the D2 "storage failure never surfaces" pin.
///   - [hangWrite] — the D2 "never blocks the first frame" pin: a Future that
///     never completes, standing in for a Keystore write that never resolves
///     within the test's lifetime.
///   - [writeLastSalonPhase] — the D2 "deferred to POST-frame, not issued
///     synchronously inside initState/build" pin. `initState`/`build` run
///     under `SchedulerPhase.persistentCallbacks`; `addPostFrameCallback`
///     callbacks run only after that, under `SchedulerPhase.
///     postFrameCallbacks`. Recording the phase at the moment
///     `writeLastSalon` is actually invoked distinguishes the two — merely
///     asserting the first frame painted does NOT, because `initState`
///     cannot `await` and a synchronous call inside it returns a pending
///     Future just as readily as a deferred one, so the frame renders either
///     way (mobile-qa finding, 2026-09-02: the deferral mutation left this
///     case green because its old assertions only checked paint survived,
///     never WHEN the write was issued).
class _InstrumentedSecureStorage implements SecureStorage {
  @override
  Future<void> deleteRefreshToken() async {}

  _InstrumentedSecureStorage() : _backing = FakeSecureStorage();

  final FakeSecureStorage _backing;

  int writeLastSalonCallCount = 0;
  bool throwOnWrite = false;
  bool hangWrite = false;
  final Completer<void> _hangCompleter = Completer<void>();
  SchedulerPhase? writeLastSalonPhase;

  @override
  Future<String?> readRefreshToken() => _backing.readRefreshToken();
  @override
  Future<void> writeRefreshToken(String token) =>
      _backing.writeRefreshToken(token);
  @override
  Future<String?> readUserJson() => _backing.readUserJson();
  @override
  Future<void> writeUserJson(String json) => _backing.writeUserJson(json);
  @override
  Future<String?> readPendingLocality() => _backing.readPendingLocality();
  @override
  Future<void> writePendingLocality(String json) =>
      _backing.writePendingLocality(json);
  @override
  Future<void> deletePendingLocality() => _backing.deletePendingLocality();
  @override
  Future<String?> readLastSalon() => _backing.readLastSalon();
  @override
  Future<String?> readPendingPick() => _backing.readPendingPick();
  @override
  Future<void> writePendingPick(String json) => _backing.writePendingPick(json);
  @override
  Future<void> deletePendingPick() => _backing.deletePendingPick();
  @override
  Future<bool> readPushPermissionAsked() => _backing.readPushPermissionAsked();
  @override
  Future<void> writePushPermissionAsked() =>
      _backing.writePushPermissionAsked();
  @override
  Future<bool> readPushRevokePending() => _backing.readPushRevokePending();
  @override
  Future<void> writePushRevokePending() => _backing.writePushRevokePending();
  @override
  Future<void> clearPushRevokePending() => _backing.clearPushRevokePending();
  @override
  Future<void> wipeForReinstall() => _backing.wipeForReinstall();

  @override
  Future<void> writeLastSalon(String json) {
    writeLastSalonCallCount++;
    writeLastSalonPhase = SchedulerBinding.instance.schedulerPhase;
    if (throwOnWrite) {
      // Synchronous throw — still caught by `_writeLastSalon`'s try/catch
      // regardless of the `await` at the call site (a sync throw inside an
      // async function body propagates to the surrounding try normally).
      throw StateError('simulated secure-storage write failure');
    }
    if (hangWrite) return _hangCompleter.future;
    return _backing.writeLastSalon(json);
  }

  @override
  Future<void> deleteLastSalon() => _backing.deleteLastSalon();
  @override
  Future<void> deleteAll() => _backing.deleteAll();
}

/// [BaseCacheManager] test double that lets a test pause `AuthNotifier.logout()`
/// exactly between its `deleteAll()` call and the final `Unauthenticated`
/// state flip — the mobile-security MEDIUM-1 window `_writeLastSalon`'s
/// `logoutInFlight` guard exists to close. `emptyCache()` (the call
/// `purgeBeauticaMediaCache()` makes, which `logout()` awaits right after
/// wiping storage) never resolves until [complete] is called.
class _HangingCacheManager implements BaseCacheManager {
  final Completer<void> _completer = Completer<void>();

  @override
  Future<void> emptyCache() => _completer.future;

  void complete() {
    if (!_completer.isCompleted) _completer.complete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    '_HangingCacheManager.${invocation.memberName} is not wired for this test',
  );
}

/// [DayKeepAliveLru] test double for the mobile-security MEDIUM-2 pin below
/// — `clear()` throws synchronously, standing in for the class of bug the
/// three post-wipe cleanup calls in `AuthNotifier.logout()`
/// (`screenProtectionProvider.reset()`, `registerDraftProvider.notifier
/// .reset()`, `dayKeepAliveLruProvider.clear()`) are not individually
/// try/caught against. Overriding the LAST of the three is deliberate: it
/// lets the first two run for real (their own coverage lives elsewhere),
/// isolating the throw to the exact call whose failure the MEDIUM-2 fix
/// (the `wipedStorage`-gated `finally`, not `state`-gated) exists for.
class _ThrowingDayKeepAliveLru extends DayKeepAliveLru {
  @override
  void clear() => throw StateError('simulated dayKeepAliveLru.clear() failure');
}

/// The shell's `IndexedStack` — its `index` is a STACK SLOT, never a nav
/// index (see the file-header mapping note).
IndexedStack _stack(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack));

/// The shell's current bottom-nav highlight — a NAV index (0..3).
int _navIndex(WidgetTester tester) => tester
    .widget<SalonBottomNav>(find.byKey(const Key('salon-shell-bottom-nav')))
    .currentIndex;

void main() {
  group('nav index -> stack slot mapping (the 2026-08-30 dedupe)', () {
    testWidgets('the stack holds exactly 4 children and exactly ONE '
        'SalonManagementProfileScreen, shared by «Салон» and «Команда»', (
      tester,
    ) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _ownerOverrides(),
      );
      await tester.pumpAndSettle();

      // 4, not 5: «Салон» and «Команда» collapsed onto one child (M509 added
      // «Клієнти» as the 4th slot). If a future edit re-forks them this goes
      // to 5 and fails here first.
      expect(_stack(tester).children, hasLength(4));

      // THE DEDUPE ASSERTION. `skipOffstage: false` is what makes it real:
      // the old shape kept its duplicate host OFFSTAGE, so a default finder
      // would have reported `findsOneWidget` for the two-instance tree too
      // (mobile-qa M14 — a finder that cannot see the thing it is checking
      // is a vacuous assertion in disguise).
      expect(
        find.byType(SalonManagementProfileScreen, skipOffstage: false),
        findsOneWidget,
        reason:
            'nav 0 and nav 2 must be two views of ONE hosted screen — a '
            'second, offstage instance is a full duplicate render of what '
            'the user is already looking at',
      );

      // Both destinations resolve to the SAME stack slot, while the nav
      // highlight keeps the destination the user actually chose.
      expect(_stack(tester).index, 0);
      expect(_navIndex(tester), 0);

      await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
      await tester.pumpAndSettle();

      expect(
        _stack(tester).index,
        0,
        reason: '«Команда» (nav 2) maps to stack slot 0 — the shared host',
      );
      expect(
        _navIndex(tester),
        2,
        reason:
            'the nav highlight must stay the NAV index; passing the stack '
            'slot here would light «Салон» while standing on «Команда»',
      );
      expect(
        find.byType(SalonManagementProfileScreen, skipOffstage: false),
        findsOneWidget,
        reason: 'and visiting «Команда» must not construct a second host',
      );

      // The other two destinations map to their own slots.
      await tester.tap(find.byKey(const Key('salon-nav-tile-1')));
      await tester.pumpAndSettle();
      expect(_stack(tester).index, 1);
      expect(_navIndex(tester), 1);
      // Nav 3 is not a shell destination for an OWNER (Phase 384 — it enters
      // owner master mode); its nav→slot mapping is pinned on the ADMIN
      // fixture in the next test.
    });

    testWidgets('admin: nav 4 «Профіль» renders stack slot 2 — the two '
        'indices diverge here', (tester) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _adminOverrides(),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
      await tester.pumpAndSettle();
      expect(_stack(tester).index, 2);
      expect(
        _navIndex(tester),
        4,
        reason: 'nav 4 renders stack slot 2 — the two indices diverge here',
      );
    });
  });

  group('M509 «Клієнти» tab (nav 3)', () {
    List<Object> withClients(List<Object> base, _ClientsRepoProbe probe) =>
        <Object>[...base, clientRepositoryProvider.overrideWithValue(probe)];

    testWidgets('phase 752: the body runs under the floating bar '
        '(extendBody)', (tester) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _ownerOverrides(),
      );
      await tester.pumpAndSettle();

      final double screen =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      final Rect bar = tester.getRect(
        find.byKey(const Key('salon-shell-bottom-nav')),
      );
      expect(tester.getRect(find.byType(IndexedStack).first).bottom, screen);
      expect(bar.top, lessThan(screen));
    });

    testWidgets('the bar has 5 destinations: Салон · Записи · Команда · '
        'Клієнти · Профіль', (tester) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _ownerOverrides(),
      );
      await tester.pumpAndSettle();

      final SalonBottomNav nav = tester.widget<SalonBottomNav>(
        find.byType(SalonBottomNav),
      );
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(SalonBottomNav)),
      );
      expect(nav.items.map((SalonNavItem i) => i.label), <String>[
        l10n.salonShellTabSalon,
        l10n.salonShellTabBookings,
        l10n.salonShellTabTeam,
        l10n.providerNavClients,
        l10n.salonShellTabProfile,
      ]);
      expect(find.byKey(const Key('salon-nav-tile-4')), findsOneWidget);
      expect(find.byKey(const Key('salon-nav-tile-5')), findsNothing);
    });

    testWidgets('tapping «Клієнти» selects stack slot 3 and mounts the '
        'salon-wide list (salon scope, NO masterId, no second bar)', (
      tester,
    ) async {
      final probe = _ClientsRepoProbe();
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: withClients(_ownerOverrides(), probe),
      );
      await tester.pumpAndSettle();
      expect(probe.scopes, isEmpty, reason: 'lazy: nothing before the tab');

      await tester.tap(find.byKey(const Key('salon-nav-tile-3')));
      await tester.pumpAndSettle();

      expect(_stack(tester).index, 3);
      expect(_navIndex(tester), 3);
      final ClientsScreen screen = tester.widget<ClientsScreen>(
        find.byKey(const Key('salon-shell-tab-clients')),
      );
      expect(
        screen.scope,
        const ClientListScope.salon(salonId: _kSalonId),
        reason:
            'the shell tab lists the WHOLE salon (owner master mode is '
            'the one that adds masterId)',
      );
      expect(screen.cardBase, RouteNames.salonClients(_kSalonId));
      expect(screen.bottomNavBar, isNull, reason: 'the shell owns the bar');
      expect(find.byType(SalonBottomNav), findsOneWidget);
      expect(find.byType(VelvetBottomNavBar), findsNothing);
      expect(probe.scopes, hasLength(1));
      expect((probe.scopes.single as SalonClientListScope).masterId, isNull);
    });

    testWidgets('admin gets the SAME «Клієнти» tab', (tester) async {
      final probe = _ClientsRepoProbe();
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: withClients(_adminOverrides(), probe),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salon-nav-tile-3')));
      await tester.pumpAndSettle();
      expect(_stack(tester).index, 3);
      expect(find.byKey(const Key('salon-shell-tab-clients')), findsOneWidget);
    });

    testWidgets('leaving and returning keeps the slot mounted (no refetch)', (
      tester,
    ) async {
      final probe = _ClientsRepoProbe();
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: withClients(_ownerOverrides(), probe),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salon-nav-tile-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salon-nav-tile-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salon-nav-tile-3')));
      await tester.pumpAndSettle();
      expect(probe.scopes, hasLength(1));
    });
  });

  group('default tab + lazy construction', () {
    testWidgets('Салон renders by default; the Записи/Профіль slots are lazy '
        'placeholders until visited', (tester) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _ownerOverrides(),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SalonBottomNav), findsOneWidget);
      expect(find.byKey(const Key('salon-shell-slot-profile')), findsOneWidget);
      // The other 2 slots are still the trivial lazy placeholder — the real
      // hosts have never been built. `skipOffstage: false` is REQUIRED here:
      // `IndexedStack` keeps its non-current children mounted but marks them
      // offstage, and `find.byKey`'s default `skipOffstage: true` silently
      // excludes them — without this the assertion would pass (or fail)
      // for the wrong reason regardless of whether the lazy child is really
      // there (mobile-qa M14: a finder that can't see the thing it is
      // checking is a vacuous assertion in disguise).
      //
      // These keys say `slot`, not `tab`: they are indexed by STACK SLOT, so
      // slot 1 is «Записи» (nav 1) and slot 2 is «Профіль» (nav 3).
      expect(
        find.byKey(const Key('salon-shell-slot-1-lazy'), skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-shell-slot-2-lazy'), skipOffstage: false),
        findsOneWidget,
      );
      expect(
        find.byType(SalonShellTabPlaceholder, skipOffstage: false),
        findsNothing,
      );
      // Slot 0 is NOT lazy on the first frame — it is the seeded destination,
      // exactly as it was before the dedupe (which removed a build, not added
      // one).
      expect(
        find.byKey(const Key('salon-shell-slot-0-lazy'), skipOffstage: false),
        findsNothing,
      );
    });

    testWidgets(
      'visiting «Команда» does NOT build the «Записи»/«Профіль» slots — the '
      'shared host must not make its siblings eager',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-shell-slot-1-lazy'), skipOffstage: false),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('salon-shell-slot-2-lazy'), skipOffstage: false),
          findsOneWidget,
        );
        expect(
          find.byType(SalonShellTabPlaceholder, skipOffstage: false),
          findsNothing,
        );
      },
    );
  });

  group('tab switching (IndexedStack via SalonBottomNav taps)', () {
    testWidgets('tapping each nav item switches the visible body', (
      tester,
    ) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _ownerOverrides(),
      );
      await tester.pumpAndSettle();

      // Nav 1 — Записи (stack slot 1).
      await tester.tap(find.byKey(const Key('salon-nav-tile-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('salon-shell-tab-bookings')), findsOneWidget);
      // The lazy placeholder key is GONE (not merely offstage) — visiting a
      // slot replaces it permanently, per the file-header LAZY SLOTS note.
      expect(
        find.byKey(const Key('salon-shell-slot-1-lazy'), skipOffstage: false),
        findsNothing,
      );

      // Nav 2 — Команда (stack slot 0, the shared host).
      await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('salon-shell-slot-profile')), findsOneWidget);
      expect(_stack(tester).index, 0);

      // (Nav 3 «Профіль» is not a tab for an OWNER — Phase 384; see the
      // owner master-mode entry group below.)

      // Back to nav 0 — Салон. The point of the lazy-but-never-disposed
      // design: both previously-visited placeholder slots must STILL be
      // mounted (offstage, not removed) — `skipOffstage: false` proves
      // presence rather than accepting the vacuous "not currently visible"
      // reading `findsNothing` would give by default.
      await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('salon-shell-slot-profile')), findsOneWidget);
      expect(
        find.byKey(const Key('salon-shell-tab-bookings'), skipOffstage: false),
        findsOneWidget,
        reason: 'a previously-visited slot must remain MOUNTED, just offstage',
      );
      // …and there is still only the one profile host behind all of it.
      expect(
        find.byType(SalonManagementProfileScreen, skipOffstage: false),
        findsOneWidget,
      );
    });

    testWidgets('admin Профіль tab uses the admin key suffix, and hosts the '
        'REAL admin profile rather than the coming-soon placeholder', (
      tester,
    ) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _adminOverrides(),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('salon-shell-tab-profile-admin')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-shell-tab-profile-owner')),
        findsNothing,
      );
      // Phase 21.16 — the resolved TYPE, not merely the key: the key survived
      // the placeholder→screen swap on purpose (it is how the two role
      // branches stay distinguishable), so a key-only assertion would have
      // gone on passing against the placeholder this phase replaced.
      expect(
        find.byType(AdminOwnProfileScreen),
        findsOneWidget,
        reason:
            'slot 2 must be the real admin host, not SalonShellTabPlaceholder',
      );
      expect(
        find.byType(SalonShellTabPlaceholder, skipOffstage: false),
        findsNothing,
        reason:
            'the «Профіль» placeholder is gone entirely; «Записи» (slot 1) is '
            'still lazy and unvisited in this test, so nothing else can supply '
            'one either.',
      );
      expect(
        find.byKey(const Key('admin-own-profile-name')),
        findsOneWidget,
        reason: 'and it must actually render the admin\'s own identity',
      );
      // Embedded: the shell supplies the nav, so there is nothing to pop.
      expect(find.byIcon(Icons.arrow_back_ios_new_rounded), findsNothing);
    });

    testWidgets('the admin Профіль slot is told whether it is the VISIBLE one', (
      tester,
    ) async {
      // The same signal `OwnerOwnProfileScreen` needs, for the same two
      // defects (spent-off-screen entrance, latched PII screen-protection) —
      // a raw `IndexedStack` gives its non-current children neither `Offstage`
      // nor `TickerMode`, so the shell has to say so explicitly. Asserted
      // separately from the owner case because the two branches are two
      // different constructor calls: threading `visible` on one of them proves
      // nothing about the other.
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _adminOverrides(),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AdminOwnProfileScreen>(
              find.byKey(const Key('salon-shell-tab-profile-admin')),
            )
            .visible,
        isTrue,
      );

      await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<AdminOwnProfileScreen>(
              find.byKey(
                const Key('salon-shell-tab-profile-admin'),
                skipOffstage: false,
              ),
            )
            .visible,
        isFalse,
      );
    });

    testWidgets('the admin affiliation card returns the shell to «Салон» — '
        'through the nav path, so the shared sub-tab is reconciled too', (
      tester,
    ) async {
      // The card's destination is a NAV MOVE, not a route. The interesting
      // part is not that the highlight lands on 0 — it is that the shared
      // `salonManageTabProvider` is dragged back to the «Про салон» sub-tab
      // with it. Park the sub-tab on «Команда» first so a raw
      // `salonShellProvider.select(0)` (the shortcut this wiring avoids)
      // would leave the shell on «Салон» while the hosted screen still
      // rendered the staff grid — see `_onNavSelected`'s doc.
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: _adminOverrides(),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SalonShellScreen)),
      );
      expect(
        container.read(salonManageTabProvider(_kSalonId)),
        kSalonStaffSubTab,
        reason: 'sanity: the sub-tab really is parked away from «Про салон»',
      );

      await tester.tap(find.byKey(const Key('admin-own-profile-salon-card')));
      await tester.pumpAndSettle();

      expect(container.read(salonShellProvider(_kSalonId)), 0);
      expect(
        container.read(salonManageTabProvider(_kSalonId)),
        0,
        reason:
            'the card must go through the shell\'s own nav handler, which is '
            'the only thing that also reconciles the shared sub-tab',
      );
      expect(_stack(tester).index, 0);
    });
  });

  group('Phase 384 — owner «Профіль» enters owner master mode', () {
    /// Mounts the shell under a real [GoRouter] (the tap calls `context.go`)
    /// with a stub master-mode profile route, on a container the test can
    /// read after the shell route is gone.
    Future<ProviderContainer> pumpRouted(
      WidgetTester tester,
      List<Object> overrides,
    ) async {
      final ProviderContainer container = makeTestContainer(
        overrides: overrides,
      );
      final GoRouter router = GoRouter(
        initialLocation: RouteNames.salonShell(_kSalonId),
        routes: <RouteBase>[
          GoRoute(
            path: '/salons/:salonId/shell',
            builder: (context, state) =>
                SalonShellScreen(salonId: state.pathParameters['salonId']!),
          ),
          GoRoute(
            path: RouteNames.ownerMasterProfile,
            builder: (context, state) =>
                const Scaffold(key: Key('owner-master-profile-stub')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('owner tap «Профіль» → router at /owner/master/profile, and '
        'the shell\'s selected tab is NOT moved to 3', (tester) async {
      final ProviderContainer container = await pumpRouted(
        tester,
        _ownerOverrides(),
      );
      // Park the shell on «Команда» first so "unchanged" is distinguishable
      // from the provider's default 0.
      await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
      await tester.pumpAndSettle();
      // `salonShellProvider` is autoDispose: hold a listener so its value is
      // still readable after the shell route is replaced.
      final ProviderSubscription<int> sub = container.listen<int>(
        salonShellProvider(_kSalonId),
        (_, _) {},
      );
      addTearDown(sub.close);
      expect(sub.read(), kSalonTeamNavTab);

      await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
      await tester.pumpAndSettle();

      // The stub is registered ONLY at `RouteNames.ownerMasterProfile`, so
      // finding it IS the router being there (asserted by widget rather than
      // a raw `currentConfiguration` read — `forbid_naive_router_location`).
      expect(
        find.byKey(const Key('owner-master-profile-stub')),
        findsOneWidget,
      );
      expect(find.byType(SalonShellScreen), findsNothing);
      expect(
        sub.read(),
        kSalonTeamNavTab,
        reason:
            'the owner branch returns BEFORE salonShellProvider.select — the '
            'shell\'s tab must stay where the owner left it',
      );
      expect(find.byType(OwnerOwnProfileScreen), findsNothing);
    });

    testWidgets('admin tap «Профіль» stays in the shell on the embedded admin '
        'profile (unchanged)', (tester) async {
      await pumpRouted(tester, _adminOverrides());

      await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
      await tester.pumpAndSettle();

      expect(find.byType(SalonShellScreen), findsOneWidget);
      expect(
        find.byKey(const Key('salon-shell-tab-profile-admin')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('owner-master-profile-stub')), findsNothing);
    });

    testWidgets(
      'SPEC (security INFO) — role not resolved (null) → «Профіль» is a '
      'no-op: no route change, no slot-2 admin profile, tab unchanged',
      // Phase 384 security INFO: only `UserRole.salonAdmin` may select the
      // admin profile slot; a null (unresolved) role is a no-op.
      (tester) async {
        final ProviderContainer container = await pumpRouted(tester, <Object>[
          // Phase 404 — timer-free portfolio (the container outlives the tree).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          _bookingLinksOverride(),
          authProvider.overrideWith(_PendingAuthNotifier.new),
          clientEditProfileProvider.overrideWith(_SettledClientEditProfile.new),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
        ]);
        expect(
          authUserRoleOrNull(container.read(authProvider)),
          isNull,
          reason: 'precondition: the role is genuinely unresolved',
        );

        await tester.tap(find.byKey(const Key('salon-nav-tile-4')));
        await tester.pump();
        await tester.pump();

        expect(find.byType(SalonShellScreen), findsOneWidget);
        expect(
          find.byKey(const Key('owner-master-profile-stub')),
          findsNothing,
        );
        expect(
          find.byKey(
            const Key('salon-shell-tab-profile-admin'),
            skipOffstage: false,
          ),
          findsNothing,
          reason: 'an unresolved role must never mount the admin profile slot',
        );
        expect(_navIndex(tester), 0);
        expect(_stack(tester).index, 0);
      },
    );
  });

  group('Салон vs Команда controlled sub-tab', () {
    testWidgets(
      'the ONE hosted SalonManagementProfileScreen is CONTROLLED from the '
      'shared salonManageTabProvider value, and the nav destination is what '
      'moves it (the former one-way initialTab seed is gone)',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();

        final host = tester.widget<SalonManagementProfileScreen>(
          find.byKey(const Key('salon-shell-slot-profile')),
        );
        expect(host.tab, equals(0));
        expect(host.onTabSelected, isNotNull);
        expect(host.embedded, isTrue);
        expect(host.salonId, equals(_kSalonId));

        await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
        await tester.pumpAndSettle();

        // The SAME child — nav 2 maps to the same stack slot — now driven to
        // the staff sub-tab. There is no second widget to read here any more,
        // which is the dedupe: the two destinations cannot disagree about the
        // sub-tab because there is only one of them to disagree.
        final hostOnTeam = tester.widget<SalonManagementProfileScreen>(
          find.byKey(const Key('salon-shell-slot-profile')),
        );
        expect(hostOnTeam.tab, equals(1));
        expect(hostOnTeam.onTabSelected, isNotNull);
        expect(hostOnTeam.embedded, isTrue);
        expect(hostOnTeam.salonId, equals(_kSalonId));
        expect(
          find.byType(SalonManagementProfileScreen, skipOffstage: false),
          findsOneWidget,
          reason:
              'no offstage twin may be left behind holding the previous '
              'sub-tab — that twin was FINDING 1',
        );

        // Back to «Салон»: the same child is re-driven to «Про салон». Under
        // the old two-instance shape this is where slot 0 could come back
        // still showing the staff grid.
        await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SalonManagementProfileScreen>(
                find.byKey(const Key('salon-shell-slot-profile')),
              )
              .tab,
          equals(0),
        );
      },
    );
  });

  group('in-screen tab row <-> bottom nav sync', () {
    /// Alias for the file-level helper — the shell's current bottom-nav
    /// highlight, a NAV index.
    int navIndex(WidgetTester tester) => _navIndex(tester);

    testWidgets(
      'tapping the IN-SCREEN «Команда» tab moves the bottom-nav highlight to '
      'the «Команда» destination (the reported bug: it used to stay put)',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();
        expect(navIndex(tester), equals(0));

        // The in-screen switcher of the one hosted profile screen. There is
        // only ever one `salon-tab-1` in the tree now, so the default
        // `skipOffstage: true` is belt-and-braces rather than load-bearing.
        await tester.tap(find.byKey(const Key('salon-tab-1')));
        await tester.pumpAndSettle();

        expect(navIndex(tester), equals(2));
        // The STACK does not move: nav 2 renders the same slot 0 as nav 0
        // (see the file-header mapping). Asserting `2` here would be reading
        // the nav index off the wrong object — precisely the conflation the
        // dedupe makes possible to get wrong.
        expect(_stack(tester).index, equals(0));
      },
    );

    testWidgets(
      'the mirror case: from «Команда», tapping an in-screen non-staff tab '
      'moves the nav highlight back to «Салон»',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
        await tester.pumpAndSettle();
        expect(navIndex(tester), equals(2));

        // «Послуги» (sub-tab 2) — not «Про салон», to prove the rule is
        // "anything but the staff sub-tab", not "sub-tab 0".
        await tester.tap(find.byKey(const Key('salon-tab-2')));
        await tester.pumpAndSettle();

        expect(navIndex(tester), equals(0));
        expect(
          ProviderScope.containerOf(
            tester.element(find.byKey(const Key('salon-shell-screen'))),
          ).read(salonManageTabProvider(_kSalonId)),
          equals(2),
        );
      },
    );

    testWidgets(
      'a round trip through «Команда» leaves the «Салон» destination on its '
      'own «Про салон» sub-tab (IndexedStack never disposes slot 0, so an '
      'UNCONTROLLED host would have kept the staff grid)',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-tab-1')));
        await tester.pumpAndSettle();
        expect(navIndex(tester), equals(2));

        await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
        await tester.pumpAndSettle();

        expect(navIndex(tester), equals(0));
        expect(
          tester
              .widget<SalonManagementProfileScreen>(
                find.byKey(const Key('salon-shell-slot-profile')),
              )
              .tab,
          equals(0),
        );
      },
    );
  });

  group('lazy child state survives switching away and back', () {
    /// The `State` of the one hosted profile screen, wherever it currently
    /// sits in the stack. `skipOffstage: false` because the caller may be
    /// standing on a placeholder destination at the time.
    State hostState(WidgetTester tester) => tester.state(
      find.byKey(const Key('salon-shell-slot-profile'), skipOffstage: false),
    );

    testWidgets(
      'the profile host keeps the SAME State instance after switching to '
      'another destination and back — proving IndexedStack never disposes it',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
        await tester.pumpAndSettle();
        final State before = hostState(tester);

        // Switch away to Салон, then to Записи, then BACK to Команда.
        await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('salon-nav-tile-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
        await tester.pumpAndSettle();

        expect(
          identical(before, hostState(tester)),
          isTrue,
          reason:
              'the profile host\'s State must be the SAME object across a '
              'round trip through two other destinations — a fresh State '
              'here would mean the lazy child was rebuilt/disposed, '
              'defeating the documented "survives every subsequent switch" '
              'guarantee.',
        );
      },
    );

    testWidgets(
      'moving between «Салон» and «Команда» does not re-mount the shared host '
      'at all — same State object, same stack slot, no dispose/re-create',
      (tester) async {
        await tester.pumpApp(
          const SalonShellScreen(salonId: _kSalonId),
          overrides: _ownerOverrides(),
        );
        await tester.pumpAndSettle();

        final State onSalon = hostState(tester);
        expect(_stack(tester).index, 0);

        await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
        await tester.pumpAndSettle();
        final State onTeam = hostState(tester);

        await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
        await tester.pumpAndSettle();
        final State backOnSalon = hostState(tester);

        expect(
          identical(onSalon, onTeam) && identical(onTeam, backOnSalon),
          isTrue,
          reason:
              'the two destinations share ONE child at ONE stack position '
              'under ONE const Key, so switching between them must be a '
              'prop change only — a new State object here would mean lost '
              'scroll position and re-triggered provider fetches on every '
              '«Салон»<->«Команда» tap.',
        );
        expect(
          _stack(tester).index,
          0,
          reason: 'and the stack slot never moved across the round trip',
        );
      },
    );
  });

  group('salonShellProvider family isolation', () {
    testWidgets('selecting a tab for one salonId leaves a DIFFERENT salonId\'s '
        'provider instance at its default (0)', (tester) async {
      final container = makeTestContainer(overrides: _ownerOverrides());

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
      await tester.pumpAndSettle();

      expect(container.read(salonShellProvider(_kSalonId)), equals(2));
      expect(
        container.read(salonShellProvider(_kOtherSalonId)),
        equals(0),
        reason:
            'salonShellProvider is family-keyed on salonId — selecting a '
            'tab for $_kSalonId must never leak into a different salon\'s '
            'provider instance.',
      );
    });
  });

  // -------------------------------------------------------------------
  // mobile-qa gap-closure (2026-08-28) — the shell's OWN `_bounceIfNotOwned`
  // (`salon_shell_screen.dart:141`) gates on the SAME concrete `AsyncData`
  // subtype as `salon_management_profile_screen.dart`'s sibling listener
  // (see that file's own mutation-verified regression group) and
  // `app_router.dart`'s `salonManageGuard`. Pinned here with the identical
  // technique (driving `mySalonsProvider` directly via the notifier's own
  // `state` setter, bypassing `build()`, so the listener is never exposed to
  // an intermediate genuinely-resolved mismatched frame — see the sibling
  // file's group doc for why that intermediate shape is not the interesting
  // case).
  //
  // Sanity mutation-checked (not re-run as part of this suite): replacing
  // `if (next is! AsyncData<List<Salon>>) return;` with a bare
  // `final salons = next.value; if (salons == null) return;` in
  // `salon_shell_screen.dart` turns this test RED for the same reason the
  // sibling screen's mutation does.
  group('shell _bounceIfNotOwned does not trust a stale .value '
      '(mobile-security MEDIUM follow-up gap-closure)', () {
    testWidgets('AsyncError with a previous .value that does NOT contain the '
        'shell\'s salonId is treated as UNRESOLVED -> the shell stays '
        'mounted, never bounced on stale/wrong data', (tester) async {
      final container = makeTestContainer(overrides: _ownerOverrides());

      final router = GoRouter(
        initialLocation: RouteNames.salonShell(_kSalonId),
        routes: <RouteBase>[
          GoRoute(
            path: '/salons/:salonId/shell',
            builder: (context, state) =>
                SalonShellScreen(salonId: state.pathParameters['salonId']!),
          ),
          GoRoute(
            path: RouteNames.salonHome,
            builder: (context, state) =>
                const Scaffold(key: Key('shell-bounce-target')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SalonShellScreen), findsOneWidget);

      // Drive mySalonsProvider DIRECTLY into an AsyncError carrying a
      // stale, MISMATCHED .value via copyWithPrevious — see the sibling
      // regression group in `salon_management_profile_screen_test.dart`
      // for why this is the only public-API-reachable way to construct
      // this exact state shape, and why `copyWithPrevious` (`@internal`
      // to the riverpod package) is deliberately used here regardless.
      final AsyncError<List<Salon>> staleError = AsyncError<List<Salon>>(
        const NetworkFailure(),
        StackTrace.current,
      );
      const AsyncData<List<Salon>> stalePrevious = AsyncData<List<Salon>>(
        <Salon>[Salon(id: 'a-different-salon-entirely', name: 'Different')],
      );
      // ignore: invalid_use_of_internal_member
      container.read(mySalonsProvider.notifier).state = staleError
          // ignore: invalid_use_of_internal_member
          .copyWithPrevious(stalePrevious);
      await tester.pumpAndSettle();

      expect(
        container.read(mySalonsProvider),
        isA<AsyncError<List<Salon>>>(),
        reason:
            'the state must actually BE an AsyncError for this test to '
            'exercise the concrete-subtype gate at all',
      );
      expect(
        find.byType(SalonShellScreen),
        findsOneWidget,
        reason:
            'an AsyncError state — even one carrying a stale, '
            'non-owning .value — must be treated as UNRESOLVED and '
            'never bounce the shell away',
      );
      expect(find.byKey(const Key('shell-bounce-target')), findsNothing);
    });
  });

  // -------------------------------------------------------------------
  // Phase 287 — record the last-visited salon on shell entry.
  //
  // Six spec cases (`docs/mobile-phases/phase-287-record-last-visited-
  // salon-on-shell-entry.md` § Test cases), authored by mobile-qa.
  // -------------------------------------------------------------------
  group('Phase 287 — last-visited salon writer', () {
    testWidgets('should_writeLastSalon_when_shellMounts', (tester) async {
      final storage = _InstrumentedSecureStorage();
      // Explicit-container pattern (not `pumpApp`) — the shell's one-shot
      // postFrameCallback fires at the end of the FIRST frame, before the
      // Dart microtask queue gets a turn to resolve `_OwnerAuthNotifier`'s
      // async `build()`. `pumpApp` builds its ProviderScope/container INSIDE
      // `pumpWidget()`, so there is no handle to pre-warm `authProvider`
      // before that first frame. Building the container ourselves and
      // awaiting `authProvider.future` first settles it to `AsyncData`
      // before the widget is ever pumped — matching what the real
      // `app_router.dart` guards already guarantee in production (they read
      // `authProvider` synchronously in `redirect:` and never navigate to
      // the shell until it is settled).
      final container = makeTestContainer(
        overrides: <Object>[
          ..._ownerOverrides(),
          secureStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(authProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final String? raw = await storage.readLastSalon();
      expect(
        raw,
        isNotNull,
        reason: 'mounting the shell must write BEAUTICA_LAST_SALON',
      );
      final Map<String, dynamic> decoded =
          jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['salonId'], equals(_kSalonId));
      expect(decoded['userId'], equals(_stubOwner.id));
      expect(
        decoded['userId'],
        isNot(equals(decoded['salonId'])),
        reason:
            'guard against a fixture where userId and salonId coincide, '
            'which would make the two assertions above indistinguishable',
      );
    });

    testWidgets('should_writeLastSalon_when_salonIdChanges', (tester) async {
      // The D3 pin. `container` is built ONCE and reused, unmodified, across
      // BOTH `pumpWidget` calls below — that is what keeps the element tree
      // structurally identical so the second pump reuses the SAME element
      // (didUpdateWidget) instead of remounting a fresh one. `authProvider`
      // is pre-warmed on this container before the first pump for the same
      // reason as `should_writeLastSalon_when_shellMounts` above (see that
      // test's comment) — otherwise the FIRST mount's postFrameCallback
      // would already miss its write.
      final storage = _InstrumentedSecureStorage();
      final container = makeTestContainer(
        overrides: <Object>[
          ..._ownerOverridesMultiSalon(),
          secureStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(authProvider.future);

      Widget shellApp(String salonId) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
          home: SalonShellScreen(salonId: salonId),
        ),
      );

      await tester.pumpWidget(shellApp(_kSalonId));
      await tester.pumpAndSettle();
      final Element before = tester.element(
        find.byKey(const Key('salon-shell-screen')),
      );
      expect(
        jsonDecode((await storage.readLastSalon())!)['salonId'],
        equals(_kSalonId),
      );

      await tester.pumpWidget(shellApp(_kOtherSalonId));
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.element(find.byKey(const Key('salon-shell-screen'))),
          before,
        ),
        isTrue,
        reason:
            'this test must rebuild the SAME element via didUpdateWidget — a '
            'fresh element here would mean the test is re-exercising initState '
            '(case 1) a second time instead of the D3 salonId-change path',
      );
      final Map<String, dynamic> decoded =
          jsonDecode((await storage.readLastSalon())!) as Map<String, dynamic>;
      expect(decoded['salonId'], equals(_kOtherSalonId));
      expect(decoded['userId'], equals(_stubOwner.id));
    });

    testWidgets('should_applyInitialNavTab_when_sameElementGetsNewSalonAndTab', (
      tester,
    ) async {
      // Phase 364 audit — a `go` between two shells reuses the element; the new
      // `initialNavTab` must be applied once, not silently dropped.
      final container = makeTestContainer(
        overrides: <Object>[..._ownerOverridesMultiSalon()],
      );
      await container.read(authProvider.future);

      Widget shellApp(String salonId, int? tab) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
          home: SalonShellScreen(salonId: salonId, initialNavTab: tab),
        ),
      );

      await tester.pumpWidget(shellApp(_kSalonId, null));
      await tester.pumpAndSettle();
      final Element before = tester.element(
        find.byKey(const Key('salon-shell-screen')),
      );
      expect(container.read(salonShellProvider(_kSalonId)), 0);

      await tester.pumpWidget(shellApp(_kOtherSalonId, kSalonTeamNavTab));
      await tester.pumpAndSettle();

      expect(
        identical(
          tester.element(find.byKey(const Key('salon-shell-screen'))),
          before,
        ),
        isTrue,
        reason: 'must exercise didUpdateWidget on the SAME element',
      );
      expect(
        container.read(salonShellProvider(_kOtherSalonId)),
        kSalonTeamNavTab,
      );

      // Unchanged rebuild applies nothing again: move off team, re-pump same.
      await tester.tap(find.byKey(const Key('salon-nav-tile-0')));
      await tester.pumpAndSettle();
      await tester.pumpWidget(shellApp(_kOtherSalonId, kSalonTeamNavTab));
      await tester.pumpAndSettle();
      expect(container.read(salonShellProvider(_kOtherSalonId)), 0);
    });

    testWidgets('should_notWriteLastSalon_when_salonIdUnchanged', (
      tester,
    ) async {
      // Same explicit-container / pre-warmed-authProvider pattern as
      // `should_writeLastSalon_when_shellMounts` — see that test's comment.
      // `container` is reused, unmodified, across BOTH `pumpWidget` calls so
      // the second pump rebuilds the SAME element (didUpdateWidget) with an
      // unchanged salonId, which is exactly the case under test.
      final storage = _InstrumentedSecureStorage();
      final container = makeTestContainer(
        overrides: <Object>[
          ..._ownerOverridesMultiSalon(),
          secureStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(authProvider.future);

      Widget shellApp() => UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('uk'),
          home: SalonShellScreen(salonId: _kSalonId),
        ),
      );

      await tester.pumpWidget(shellApp());
      await tester.pumpAndSettle();
      expect(storage.writeLastSalonCallCount, equals(1));

      // A plain rebuild with the SAME salonId (e.g. an authProvider
      // re-emission) — didUpdateWidget fires, but `widget.salonId ==
      // oldWidget.salonId`, so no second write must happen. A byte-identical
      // re-write would be invisible to a content-only assertion, which is
      // exactly why this asserts the CALL COUNT instead.
      await tester.pumpWidget(shellApp());
      await tester.pumpAndSettle();

      expect(
        storage.writeLastSalonCallCount,
        equals(1),
        reason:
            'a rebuild with an UNCHANGED salonId must not re-invoke '
            'writeLastSalon — a call count of 2 here means didUpdateWidget '
            'is missing its salonId-changed guard',
      );
    });

    testWidgets('should_renderShell_when_storageWriteThrows', (tester) async {
      // Same explicit-container / pre-warmed-authProvider pattern as
      // `should_writeLastSalon_when_shellMounts` — see that test's comment.
      final storage = _InstrumentedSecureStorage()..throwOnWrite = true;
      final container = makeTestContainer(
        overrides: <Object>[
          ..._ownerOverrides(),
          secureStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(authProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('salon-shell-screen')),
        findsOneWidget,
        reason: 'a storage write failure must never block the shell painting',
      );
      expect(find.byKey(const Key('salon-shell-bottom-nav')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(
        tester.takeException(),
        isNull,
        reason: 'the storage failure must never surface as an uncaught error',
      );
      expect(
        storage.writeLastSalonCallCount,
        greaterThanOrEqualTo(1),
        reason: 'precondition: the write was actually attempted',
      );
    });

    testWidgets('should_notBlockFirstFrame_when_storageWriteIsSlow', (
      tester,
    ) async {
      // Same explicit-container / pre-warmed-authProvider pattern as
      // `should_renderShell_when_storageWriteThrows` — see that test's
      // comment. Pre-warming is REQUIRED here, not just consistency: without
      // it `authProvider` is still `AsyncLoading` at the moment the first
      // frame's postFrameCallback fires (its `async build()` can only
      // resolve on a microtask, and this single `pumpWidget()` call never
      // yields to one), so `_writeLastSalon` bails out on `session is!
      // Authenticated` before ever reaching storage — for BOTH the deferred
      // and a hypothetically-synchronous call site, which would make the
      // ordering assertion below pass vacuously (always `null`) regardless
      // of D2. Pre-warming makes the session already `Authenticated` before
      // the shell ever mounts, so the write is actually reachable from
      // wherever `_writeLastSalon` is invoked from — which is exactly what
      // lets the phase captured below discriminate the two call sites.
      final storage = _InstrumentedSecureStorage()..hangWrite = true;
      final container = makeTestContainer(
        overrides: <Object>[
          ..._ownerOverrides(),
          secureStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(authProvider.future);

      // Deliberately NOT followed by pumpAndSettle — the pending write must
      // never need to resolve for the first frame to have already rendered.
      // This single `pumpWidget()` call executes exactly one frame, and the
      // postFrameCallback (which kicks off the never-completing write) fires
      // within that same frame without blocking it.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );

      expect(find.byKey(const Key('salon-shell-screen')), findsOneWidget);
      expect(find.byKey(const Key('salon-shell-bottom-nav')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // THE D2 ORDERING ASSERTION. The three assertions above are satisfied
      // identically whether or not the write is deferred — `initState`
      // cannot `await`, so even a synchronous `_writeLastSalon(...)` call
      // right there returns a pending Future without blocking paint. Only
      // the SCHEDULER PHASE at the moment of the call tells the two apart:
      // `postFrameCallbacks` proves it was deferred past the first frame
      // (D2); `persistentCallbacks` would mean it fired from inside
      // initState/build instead.
      expect(
        storage.writeLastSalonPhase,
        SchedulerPhase.postFrameCallbacks,
        reason:
            'D2 — the write must be deferred to addPostFrameCallback, not '
            'issued synchronously inside initState/build (which run under '
            'SchedulerPhase.persistentCallbacks)',
      );
    });

    testWidgets('should_writeLastSalon_when_adminOpensShell', (tester) async {
      // D4 — an admin's slot is written unconditionally too, exactly like an
      // owner's. Same explicit-container / pre-warmed-authProvider pattern
      // as `should_writeLastSalon_when_shellMounts` — see that test's
      // comment.
      final storage = _InstrumentedSecureStorage();
      final container = makeTestContainer(
        overrides: <Object>[
          ..._adminOverrides(),
          secureStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(authProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Map<String, dynamic> decoded =
          jsonDecode((await storage.readLastSalon())!) as Map<String, dynamic>;
      expect(decoded['salonId'], equals(_kSalonId));
      expect(decoded['userId'], equals(_stubAdmin.id));
    });
  });

  // -------------------------------------------------------------------
  // mobile-security MEDIUM-1 (Phase 287 audit cycle 1, 2026-09-02) — a
  // logout() in progress wipes secure storage several `await`s before it
  // flips [authProvider] to Unauthenticated. Across that window a shell
  // rebuild landing mid-logout must NOT re-populate the just-wiped
  // `lastSalon` slot with the outgoing session's data. Drives the REAL
  // `AuthNotifier` (not the `_OwnerAuthNotifier`/`_AdminAuthNotifier` stubs
  // used above) because the guard under test — `logoutInFlight` — is real
  // notifier state, not something a stub can fake convincingly.
  // -------------------------------------------------------------------
  group('Phase 287 mobile-security MEDIUM-1 — logout-in-flight guard', () {
    testWidgets('should_notWriteLastSalon_when_logoutIsMidFlight', (
      tester,
    ) async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');

      final repo = FakeAuthRepository()
        ..refreshResult = const AuthTokens(
          accessToken: 'tok-1',
          refreshToken: 'stored-refresh',
        )
        ..meResult = _stubAdmin;

      final container = makeTestContainer(
        overrides: [
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          // «Записи» nav badge (2026-11-05): no real Dio count request.
          pendingBookingActionsCountProvider.overrideWith(
            (ref, scope) async => 0,
          ),
          _bookingLinksOverride(),
          secureStorageProvider.overrideWith((_) => storage),
          authRepositoryProvider.overrideWith((_) => repo),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
        ],
      );

      // Cold-start restore -> Authenticated.
      await container.read(authProvider.future);
      // `pumpEventQueue()` MUST NOT be used inside `testWidgets` — see
      // `test/features/auth/presentation/logout_router_race_test.dart`
      // lines 42-46: the test body runs in a FakeAsync zone and
      // `pumpEventQueue()` is implemented via `Future.delayed(Duration.zero)`,
      // which never fires without an explicit `tester.pump()` advancing the
      // fake clock — it hangs the test forever. This call sits BEFORE the
      // first `tester.pumpWidget()`, so there is no widget tree to `pump()`
      // yet; `await container.read(authProvider.future)` above already fully
      // resolves its own await chain, so this is a harmless microtask flush,
      // not a required wait.
      await Future<void>.value();
      final notifier = container.read(authProvider.notifier);
      expect(container.read(authProvider).value, isA<Authenticated>());

      // Pause logout() exactly between its `deleteAll()` wipe and the
      // final state flip, via the media-cache purge that sits in between.
      final hangingCache = _HangingCacheManager();
      debugMediaCacheManager = hangingCache;
      addTearDown(() => debugMediaCacheManager = null);

      final Future<void> logoutFuture = notifier.logout();
      // See the `pumpEventQueue()` note above — still before the first
      // `tester.pumpWidget()`, so a plain microtask flush stands in.
      await Future<void>.value();

      // Preconditions — genuinely mid-flight, not merely "about to start".
      expect(
        notifier.logoutInFlight,
        isTrue,
        reason: 'precondition: logout() must be mid-flight',
      );
      expect(
        container.read(authProvider).value,
        isA<Authenticated>(),
        reason:
            'precondition: state has NOT flipped to Unauthenticated yet '
            '— this is the exact stale-session window the guard closes',
      );
      expect(
        await storage.readLastSalon(),
        isNull,
        reason: 'precondition: deleteAll() has already wiped the slot',
      );

      // Mount the shell DURING the hang — the scenario the regression
      // describes: a rebuild landing mid-logout.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pump();
      // After the first `tester.pumpWidget()` — use a bounded `pump()`
      // (this codebase's documented remedy) rather than `pumpEventQueue()`.
      await tester.pump();

      expect(
        await storage.readLastSalon(),
        isNull,
        reason:
            'a shell mount landing mid-logout must NOT re-populate the '
            'just-wiped lastSalon slot with the outgoing session\'s data '
            '— this is the MEDIUM-1 regression pin',
      );

      // Let logout() actually finish so the container tears down cleanly.
      hangingCache.complete();
      await logoutFuture;
      await tester.pump();
    });
  });

  // -------------------------------------------------------------------
  // mobile-security MEDIUM-2 (Phase 287 audit cycle 2, 2026-09-02) —
  // `logout()`'s three post-wipe cleanup calls (`screenProtectionProvider
  // .reset()`, `registerDraftProvider.notifier.reset()`,
  // `dayKeepAliveLruProvider.clear()`) run WITHOUT individual try/catch,
  // between the `deleteAll()` wipe and the terminal `state = Unauthenticated`
  // flip. THE BUG: the original `finally` reset `_logoutInFlight` whenever
  // `state.value is! Unauthenticated` — if one of those three calls threw,
  // control reached `finally` with storage ALREADY wiped but `state` still
  // holding the stale `Authenticated` session, so the predicate read
  // "session still alive" and wrongly re-armed the writer, letting a
  // subsequent shell mount repopulate the just-wiped `lastSalon` slot with
  // the outgoing session. THE FIX: `finally` now gates on a local
  // `wipedStorage` flag set right after `deleteAll()` returns, not on
  // `state` — see `auth_notifier.dart`'s `logout()` doc comment.
  //
  // Drives a REAL `logout()` (not a hand-rolled equivalent) with
  // `dayKeepAliveLruProvider` overridden to throw, so the throw is genuinely
  // the LAST of the three post-wipe calls — the other two run for real. This
  // is deliberately a widget test (not a plain `auth_notifier_test.dart`
  // unit test): the property that actually matters is the CONSEQUENCE — a
  // fresh shell mount landing after the failed logout must not repopulate
  // the wiped slot — and only this file has the real `SalonShellScreen` +
  // `_writeLastSalon` wiring to assert that directly.
  // -------------------------------------------------------------------
  group('Phase 287 mobile-security MEDIUM-2 — logoutInFlight survives a '
      'post-wipe cleanup throw', () {
    testWidgets('should_notWriteLastSalon_when_postWipeCleanupCallThrows', (
      tester,
    ) async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');

      final repo = FakeAuthRepository()
        ..refreshResult = const AuthTokens(
          accessToken: 'tok-1',
          refreshToken: 'stored-refresh',
        )
        ..meResult = _stubAdmin;

      final container = makeTestContainer(
        overrides: [
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          // «Записи» nav badge (2026-11-05): no real Dio count request.
          pendingBookingActionsCountProvider.overrideWith(
            (ref, scope) async => 0,
          ),
          _bookingLinksOverride(),
          secureStorageProvider.overrideWith((_) => storage),
          authRepositoryProvider.overrideWith((_) => repo),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
          dayKeepAliveLruProvider.overrideWithValue(_ThrowingDayKeepAliveLru()),
        ],
      );

      // Cold-start restore -> Authenticated.
      await container.read(authProvider.future);
      await Future<void>.value();
      final notifier = container.read(authProvider.notifier);
      expect(container.read(authProvider).value, isA<Authenticated>());

      // Establish a baseline write — mount the shell once BEFORE
      // logout() so the slot holds the OUTGOING session's data, mirroring
      // a real device where the shell was already visited this session.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        await storage.readLastSalon(),
        isNotNull,
        reason:
            'precondition: the writer must have populated the slot '
            'before logout() runs',
      );

      // Unmount so the shell mount below (after the failed logout) is a
      // genuinely FRESH element — `initState`'s post-frame write only
      // fires once per element, and `didUpdateWidget` only re-fires on a
      // salonId change, so re-using the SAME element would not exercise
      // the writer again.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // The REAL logout() — the throwing `dayKeepAliveLruProvider`
      // override means it must propagate past the terminal state flip.
      await expectLater(
        notifier.logout(),
        throwsA(isA<StateError>()),
        reason:
            'the post-wipe dayKeepAliveLruProvider.clear() throw must '
            'propagate out of logout() uncaught — this test pins the '
            'exit path where it does',
      );

      // Storage IS wiped — deleteAll() ran and completed before the
      // throwing cleanup call.
      expect(
        await storage.readLastSalon(),
        isNull,
        reason:
            'precondition: deleteAll() already wiped the slot before '
            'the throwing post-wipe call ran',
      );

      // (1) — localises a failure to the flag itself, before checking
      // the practical consequence below.
      expect(
        notifier.logoutInFlight,
        isTrue,
        reason:
            'a post-wipe cleanup throw must NOT reset _logoutInFlight — '
            'gating the finally on `state` instead of wipe-completion '
            'is exactly the MEDIUM-2 regression',
      );

      // ── UPDATED 2026-09-17 (mobile-security INFO, `auth_notifier.dart`) ──
      // This used to assert `isA<Authenticated>()`, and the reason called it a
      // precondition: the post-wipe throw skipped the terminal state flip, so
      // a `state`-gated reset would read "still logged in" and wrongly re-arm
      // the writer. That asymmetry is GONE ON PURPOSE. The flip now lives in
      // `logout()`'s `finally`, gated on wipe completion, because leaving a
      // WIPED token store behind an `Authenticated` in-memory session was
      // itself a finding (accepted at `mobile-backlog.md:76`, closed once this
      // audit added two more uncaught statements into that window).
      //
      // ⚠ AND THAT COSTS THIS TEST ITS DISCRIMINATING POWER FOR MEDIUM-2.
      // With `state` now Unauthenticated here, a `state`-gated finally would
      // ALSO skip the reset, so this scenario no longer tells the two
      // predicates apart — everything below it still passes under either.
      // Do not read the two assertions that follow as proof of the
      // `wipedStorage` gate. The one scenario that DOES still discriminate it
      // (an already-unauthenticated session whose `deleteAll()` throws, where
      // the two gates disagree in the OPPOSITE direction) is pinned by
      // `auth_notifier_test.dart`'s test 5a2c, added in the same commit.
      // What this test still pins, and pins well, is the CONSEQUENCE: a fresh
      // shell mount after a failed logout must not repopulate the wiped slot.
      expect(
        container.read(authProvider).value,
        isA<Unauthenticated>(),
        reason:
            'the state flip now runs in the finally on wipe completion — a '
            'wiped token store must never be paired with a live in-memory '
            'session (mobile-security INFO, closed 2026-09-17)',
      );

      // (2) — the consequence that matters: a FRESH shell mount landing
      // after the failed logout (e.g. a navigation race back into the
      // shell before the app reacts to the throw) must NOT repopulate
      // the wiped slot with the outgoing session's data.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        await storage.readLastSalon(),
        isNull,
        reason:
            'a shell mount after a failed post-wipe cleanup call must '
            'NOT re-populate the just-wiped lastSalon slot with the '
            'outgoing session\'s data — the MEDIUM-2 regression pin',
      );
    });
  });

  // -------------------------------------------------------------------
  // Flag-wedge regression — `_logoutInFlight` is plain Dart state on a
  // `keepAlive` notifier, so it does NOT reset itself between an in-session
  // logout and the next login. Without the explicit reset in `login()`
  // (auth_notifier.dart:389), the writer would be silently and permanently
  // dead for the rest of the process after the FIRST logout. This is the
  // only thing standing between us and that regression on a future refactor
  // of those resets.
  // -------------------------------------------------------------------
  group('Phase 287 — logoutInFlight flag reset (flag-wedge regression)', () {
    testWidgets('should_writeLastSalon_after_loginFollowingLogout', (
      tester,
    ) async {
      final storage = FakeSecureStorage();
      await storage.writeRefreshToken('stored-refresh');

      final repo = FakeAuthRepository()
        ..refreshResult = const AuthTokens(
          accessToken: 'tok-1',
          refreshToken: 'stored-refresh',
        )
        ..meResult = _stubAdmin;

      final container = makeTestContainer(
        overrides: [
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          // «Записи» nav badge (2026-11-05): no real Dio count request.
          pendingBookingActionsCountProvider.overrideWith(
            (ref, scope) async => 0,
          ),
          _bookingLinksOverride(),
          secureStorageProvider.overrideWith((_) => storage),
          authRepositoryProvider.overrideWith((_) => repo),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
        ],
      );

      await container.read(authProvider.future);
      // `pumpEventQueue()` MUST NOT be used inside `testWidgets` — see
      // `test/features/auth/presentation/logout_router_race_test.dart`
      // lines 42-46 and the identical note in the MEDIUM-1 test above. Every
      // call in this test sits BEFORE the first `tester.pumpWidget()`, and
      // each preceding `await` already fully resolves its own await chain,
      // so a plain microtask flush stands in.
      await Future<void>.value();
      final notifier = container.read(authProvider.notifier);
      expect(container.read(authProvider).value, isA<Authenticated>());

      // A clean, un-hung logout — same `keepAlive` notifier instance.
      await notifier.logout();
      await Future<void>.value();
      expect(container.read(authProvider).value, isA<Unauthenticated>());

      // Log back in on the SAME notifier instance.
      repo.loginResult = (
        _stubAdmin,
        const AuthTokens(accessToken: 'tok-2', refreshToken: 'fresh-refresh'),
      );
      await notifier.login('admin@beautica.ua', 'password');
      await Future<void>.value();
      expect(container.read(authProvider).value, isA<Authenticated>());
      expect(
        notifier.logoutInFlight,
        isFalse,
        reason:
            'login() must reset _logoutInFlight, or the writer is wedged '
            'off for the rest of the process',
      );

      // Open a shell — the writer must actually write now.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('uk'),
            home: SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final String? raw = await storage.readLastSalon();
      expect(
        raw,
        isNotNull,
        reason:
            'the writer must not be permanently dead after a '
            'logout -> login round trip on the same keepAlive notifier',
      );
      final Map<String, dynamic> decoded =
          jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['salonId'], equals(_kSalonId));
      expect(decoded['userId'], equals(_stubAdmin.id));
    });
  });

  // -------------------------------------------------------------------
  // Phase 391 (+ audit-fix cycle 1) — the «Відгуки» landing.
  // -------------------------------------------------------------------
  group('openReviewsTab (phase 391)', () {
    /// Mounts [home] under a plain Navigator on a fresh container.
    Future<ProviderContainer> pump(
      WidgetTester tester,
      Widget home, {
      List<Object>? overrides,
      bool warmProfile = false,
    }) async {
      final container = makeTestContainer(
        overrides: overrides ?? <Object>[..._ownerOverridesMultiSalon()],
      );
      await container.read(authProvider.future);
      if (warmProfile) {
        await container.read(salonManagementProfileProvider(_kSalonId).future);
      }
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
            home: home,
          ),
        ),
      );
      return container;
    }

    int selectedSubTab(WidgetTester tester) =>
        tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).selected;

    Future<void> drainReviewTimers(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      // fixed-wait-ok: crosses the providers' 5-minute keepAlive TTL so no timer outlives the test
      await tester.pump(const Duration(minutes: 6));
    }

    test('kSalonReviewsSubTab indexes the «reviews» tab key', () {
      expect(kSalonManageTabKeys[kSalonReviewsSubTab], 'reviews');
      expect(kSalonReviewsSubTab, 3);
    });

    testWidgets('should_showReviewsOnTheFIRSTFrame_neverBuildingAbout', (
      tester,
    ) async {
      await pump(
        tester,
        const SalonShellScreen(salonId: _kSalonId, openReviewsTab: true),
        warmProfile: true,
      );
      // ONE built frame (pumpWidget), no further pump: perf MEDIUM 2.
      expect(
        find.byKey(const Key('salon-manage-tab-body-about')),
        findsNothing,
        reason: 'the throwaway «Про салон» first frame must never be built',
      );
      expect(
        find.byKey(const Key('salon-manage-tab-body-reviews')),
        findsOneWidget,
      );
      expect(selectedSubTab(tester), 3, reason: 'salon-tab-3 selected');
      expect(_navIndex(tester), 0, reason: 'nav highlight stays «Салон»');
      await drainReviewTimers(tester);
    });

    testWidgets('anti-vacuity: the default shell DOES build «Про салон» on '
        'its first frame with the same warm profile', (tester) async {
      await pump(
        tester,
        const SalonShellScreen(salonId: _kSalonId),
        warmProfile: true,
      );
      expect(
        find.byKey(const Key('salon-manage-tab-body-about')),
        findsOneWidget,
      );
      expect(selectedSubTab(tester), 0);
      await drainReviewTimers(tester);
    });

    testWidgets('should_openTeam_when_initialNavTabTeam', (tester) async {
      final container = await pump(
        tester,
        const SalonShellScreen(
          salonId: _kSalonId,
          initialNavTab: kSalonTeamNavTab,
        ),
      );
      await tester.pump();
      expect(container.read(salonShellProvider(_kSalonId)), kSalonTeamNavTab);
      expect(
        container.read(salonManageTabProvider(_kSalonId)),
        kSalonStaffSubTab,
      );
    });

    testWidgets('should_leaveSharedStateUntouched_when_landing', (
      tester,
    ) async {
      final container = await pump(
        tester,
        const SalonShellScreen(salonId: _kSalonId, openReviewsTab: true),
      );
      await tester.pump();
      expect(container.read(salonShellProvider(_kSalonId)), 0);
      expect(container.read(salonManageTabProvider(_kSalonId)), 0);
      await drainReviewTimers(tester);
    });

    testWidgets('perf MEDIUM 3: popping a pushed reviews landing leaves the '
        'underlying shell of the SAME salon on «Записи»', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      final container = makeTestContainer(
        overrides: <Object>[..._ownerOverridesMultiSalon()],
      );
      await container.read(authProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
            home: const SalonShellScreen(salonId: _kSalonId),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('salon-nav-tile-1')));
      await tester.pumpAndSettle();
      expect(_navIndex(tester), 1, reason: 'underlying shell is on «Записи»');
      expect(container.read(salonShellProvider(_kSalonId)), 1);

      unawaited(
        navKey.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const SalonShellScreen(
              salonId: _kSalonId,
              openReviewsTab: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('salon-manage-tab-body-reviews')),
        findsOneWidget,
      );
      expect(selectedSubTab(tester), 3);
      expect(
        container.read(salonShellProvider(_kSalonId)),
        1,
        reason: 'the pushed landing must not write the shared nav index',
      );
      expect(container.read(salonManageTabProvider(_kSalonId)), 0);

      navKey.currentState!.pop();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('salon-shell-tab-bookings')), findsOneWidget);
      expect(
        _navIndex(tester),
        1,
        reason: 'back on the underlying shell: still «Записи»',
      );
      expect(container.read(salonShellProvider(_kSalonId)), 1);
      expect(container.read(salonManageTabProvider(_kSalonId)), 0);
      await tester.pumpWidget(const SizedBox());
      // fixed-wait-ok: crosses the board providers' 30-minute keepAlive TTL so no timer outlives the test
      await tester.pump(const Duration(minutes: 31));
    });

    testWidgets('perf LOW 4: false -> true on the SAME element re-seeds on '
        '«Відгуки»; true -> false returns to the shared state', (tester) async {
      final container = makeTestContainer(
        overrides: <Object>[..._ownerOverridesMultiSalon()],
      );
      await container.read(authProvider.future);
      Widget app({required bool reviews}) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
          home: SalonShellScreen(salonId: _kSalonId, openReviewsTab: reviews),
        ),
      );

      await tester.pumpWidget(app(reviews: false));
      await tester.pumpAndSettle();
      final Element before = tester.element(
        find.byKey(const Key('salon-shell-screen')),
      );
      expect(selectedSubTab(tester), 0);

      await tester.pumpWidget(app(reviews: true));
      await tester.pumpAndSettle();
      expect(
        identical(
          tester.element(find.byKey(const Key('salon-shell-screen'))),
          before,
        ),
        isTrue,
        reason: 'must exercise didUpdateWidget on the SAME element',
      );
      expect(selectedSubTab(tester), 3);
      expect(container.read(salonManageTabProvider(_kSalonId)), 0);

      // An unchanged rebuild does not re-seed: move off «Відгуки», re-pump.
      await tester.tap(find.byKey(const Key('salon-tab-2')));
      await tester.pumpAndSettle();
      expect(selectedSubTab(tester), 2);
      await tester.pumpWidget(app(reviews: true));
      await tester.pumpAndSettle();
      expect(selectedSubTab(tester), 2);

      await tester.pumpWidget(app(reviews: false));
      await tester.pumpAndSettle();
      expect(selectedSubTab(tester), 0, reason: 'shared state again');
      await drainReviewTimers(tester);
    });

    testWidgets('security MEDIUM: an owner whose mySalons RESOLVES without the '
        'route salon id is redirected to «Мої салони»', (tester) async {
      final Completer<List<Salon>> salons = Completer<List<Salon>>();
      final container = makeTestContainer(
        overrides: <Object>[
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          _bookingLinksOverride(),
          authProvider.overrideWith(_OwnerAuthNotifier.new),
          mySalonsProvider.overrideWith(() => _CompleterMySalons(salons)),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
        ],
      );
      await container.read(authProvider.future);
      final router = GoRouter(
        initialLocation: RouteNames.salonShell(_kSalonId, openReviews: true),
        routes: <RouteBase>[
          GoRoute(
            path: '/salons/:salonId/shell',
            builder: (context, state) => SalonShellScreen(
              salonId: state.pathParameters['salonId']!,
              openReviewsTab: true,
            ),
          ),
          GoRoute(
            path: RouteNames.mySalons,
            builder: (context, state) =>
                const Scaffold(key: Key('shell-bounce-target')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SalonShellScreen), findsOneWidget, reason: 'admitted');

      salons.complete(const <Salon>[
        Salon(id: _kOtherSalonId, name: 'Not the route salon'),
      ]);
      await tester.pumpAndSettle();

      expect(find.byType(SalonShellScreen), findsNothing);
      expect(find.byKey(const Key('shell-bounce-target')), findsOneWidget);
      await drainReviewTimers(tester);
    });

    testWidgets('security MEDIUM: mySalons already resolved WITHOUT the id '
        'before the first build is also redirected (post-frame check)', (
      tester,
    ) async {
      final container = makeTestContainer(
        overrides: <Object>[
          // Phase 404 — timer-free portfolio (the real notifier's keep-alive timer / Dio read would outlive the test).
          portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
          _bookingLinksOverride(),
          authProvider.overrideWith(_OwnerAuthNotifier.new),
          mySalonsProvider.overrideWith(_OtherOnlyMySalons.new),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
        ],
      );
      await container.read(authProvider.future);
      await container.read(mySalonsProvider.future);
      final router = GoRouter(
        initialLocation: RouteNames.salonShell(_kSalonId, openReviews: true),
        routes: <RouteBase>[
          GoRoute(
            path: '/salons/:salonId/shell',
            builder: (context, state) => SalonShellScreen(
              salonId: state.pathParameters['salonId']!,
              openReviewsTab: true,
            ),
          ),
          GoRoute(
            path: RouteNames.mySalons,
            builder: (context, state) =>
                const Scaffold(key: Key('shell-bounce-target')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SalonShellScreen), findsNothing);
      expect(find.byKey(const Key('shell-bounce-target')), findsOneWidget);
      await drainReviewTimers(tester);
    });
  });

  // 2026-11-05 — «Записи» nav red pending-actions badge (salon owner/admin).
  group('«Записи» nav pending-actions badge', () {
    const Key badge = Key('salon-nav-bookings-badge');
    const Key bookingsTile = Key('salon-nav-tile-1');
    late List<PendingActionsScope> requested;
    late int count;

    setUp(() {
      requested = <PendingActionsScope>[];
      count = 4;
    });

    /// [base] with its default `0` count override swapped for a counting one.
    List<Object> withCount(List<Object> base, {bool? canManage}) => <Object>[
      ...base.where(
        (Object o) =>
            !(o is Override && o.origin == pendingBookingActionsCountProvider),
      ),
      pendingBookingActionsCountProvider.overrideWith((ref, scope) async {
        requested.add(scope);
        return count;
      }),
      if (canManage != null)
        canManageSalonProvider(_kSalonId).overrideWithValue(canManage),
    ];

    Finder badgeText(String text) =>
        find.descendant(of: find.byKey(badge), matching: find.text(text));

    Future<void> pumpShell(WidgetTester tester, List<Object> overrides) async {
      await tester.pumpApp(
        const SalonShellScreen(salonId: _kSalonId),
        overrides: overrides,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('owner → badge «4» on «Записи», read with .salon(id)', (
      tester,
    ) async {
      await pumpShell(tester, withCount(_ownerOverrides()));

      expect(
        find.descendant(
          of: find.byKey(bookingsTile),
          matching: find.byKey(badge),
        ),
        findsOneWidget,
      );
      expect(badgeText('4'), findsOneWidget);
      expect(requested, <PendingActionsScope>[
        const PendingActionsScope.salon(_kSalonId),
      ]);
    });

    testWidgets('admin → badge «4» on «Записи»', (tester) async {
      await pumpShell(tester, withCount(_adminOverrides()));
      expect(badgeText('4'), findsOneWidget);
      expect(requested, <PendingActionsScope>[
        const PendingActionsScope.salon(_kSalonId),
      ]);
    });

    testWidgets('count 0 → no badge', (tester) async {
      count = 0;
      await pumpShell(tester, withCount(_ownerOverrides()));
      expect(find.byKey(badge), findsNothing);
    });

    testWidgets('count 250 → caps at «99+»', (tester) async {
      count = 250;
      await pumpShell(tester, withCount(_ownerOverrides()));
      expect(badgeText('99+'), findsOneWidget);
    });

    testWidgets('semantics hint announces the count', (tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await pumpShell(tester, withCount(_ownerOverrides()));
      expect(
        tester.getSemantics(find.byKey(bookingsTile)).hint,
        lookupAppLocalizations(const Locale('uk')).navBookingsPendingHint(4),
      );
      semantics.dispose();
    });

    testWidgets('canManageSalon false → no badge and NO count request', (
      tester,
    ) async {
      await pumpShell(tester, withCount(_ownerOverrides(), canManage: false));
      expect(find.byKey(badge), findsNothing);
      expect(requested, isEmpty);
    });
  });

  // M684 (DC10) — the `?tab=` query on the REAL router.
  group('lone page back (M684): shell tab query', () {
    Future<void> open(WidgetTester tester, String location) async {
      final GoRouter router = await pumpAuthedRouter(
        tester,
        SettableAuthNotifier(
          harnessUser(role: UserRole.salonOwner, salonId: _kSalonId),
        ),
        overrides: <Object>[
          pendingBookingActionsCountProvider.overrideWith(
            (ref, scope) async => 0,
          ),
          _bookingLinksOverride(),
          mySalonsProvider.overrideWith(_OwnedMySalons.new),
          salonManagementProfileProvider(
            _kSalonId,
          ).overrideWith(_SettledSalonManagementProfile.new),
        ],
      );
      router.go(location);
      await settleRouter(tester);
      expect(find.byKey(const Key('salon-shell-screen')), findsOneWidget);
    }

    Future<void> drain(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      // fixed-wait-ok: fires the providers' keepAlive window, nothing to await.
      await tester.pump(const Duration(minutes: 40));
    }

    testWidgets('?tab=bookings opens the «Записи» tab', (tester) async {
      await open(tester, RouteNames.salonShell(_kSalonId, openBookings: true));
      expect(find.byType(SalonBookingsScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await drain(tester);
    });

    testWidgets('an unknown tab value is ignored', (tester) async {
      await open(tester, '${RouteNames.salonShell(_kSalonId)}?tab=bogus');
      expect(find.byType(SalonBookingsScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await drain(tester);
    });
  });
}

/// [MySalons] that stays unresolved until [salons] completes.
class _CompleterMySalons extends MySalons {
  _CompleterMySalons(this._salons);
  final Completer<List<Salon>> _salons;
  @override
  Future<List<Salon>> build() => _salons.future;
}

/// [MySalons] resolved to a list NOT containing [_kSalonId].
class _OtherOnlyMySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    Salon(id: _kOtherSalonId, name: 'Not the route salon'),
  ];
}
