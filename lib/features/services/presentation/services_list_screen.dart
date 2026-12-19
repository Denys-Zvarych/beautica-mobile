// Phase 5.2 — Services List Screen.
//
// The INDEPENDENT_MASTER's "Мої послуги" catalogue. Three AsyncValue states:
//   • loading → three [_SkeletonCard] widgets (shimmer sweep)
//   • data    → if empty: [_EmptyState]; else [ListView.builder] of [ServiceCard]
//   • error   → [ErrorState] with retry
//
// A neumorphic extended FAB (hidden in the empty state: the empty state has its
// own primary CTA) sits bottom-right via [Scaffold.floatingActionButton].
//
// Pull-to-refresh via [RefreshIndicator] delegates to
// [ServicesListNotifier.refresh].
//
// Design source: `docs/signup-designs/ServiceListScreen/lib/screens/service_list_screen.dart`
// and `service_widgets.dart` — transcribed 1:1; local state / Navigator
// replaced by Riverpod notifier + go_router.
//
// Phase 247 (part 1) — [CategoryGroup], [CategorySection],
// [CategoryCountBadge], [ServiceCard], [PhotoThumbnail], [ServiceInfo],
// [MetaLine] and [MetaItem] were PROMOTED out of this file (dropped their
// leading underscore) into
// `presentation/widgets/service_category_list.dart` so the master booking
// wizard (Phase 247 part 2) can reuse the exact same widgets rather than
// forking a lookalike. Pure move — no behaviour change.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/app_refresh_indicator.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/size_reveal.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/domain/service_name_hint.dart';
import 'package:beautica_mobile/features/services/presentation/category_catalogue_freshness.dart';
import 'package:beautica_mobile/features/services/presentation/service_catalogue_invalidation.dart';
import 'package:beautica_mobile/features/services/presentation/widgets/service_category_list.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/services_empty_state.dart';
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import 'services_list_notifier.dart';

export 'services_list_notifier.dart' show servicesListProvider;

/// The INDEPENDENT_MASTER's services catalogue screen.
///
/// Handles all three [AsyncValue] states (loading / data / error).
/// Pull-to-refresh triggers [ServicesListNotifier.refresh].
///
/// [initialExpandCategory] — when non-null and non-empty, the matching
/// category section is pre-expanded on first build and all others start
/// collapsed. When null or empty (the default — e.g. "Усі послуги" link or
/// bottom-nav "Послуги" tab) ALL sections start collapsed; the user can
/// toggle any section freely afterward.
/// Passed from the profile screen's category cards via the `expandCategory`
/// query parameter on the `/services` route.
///
/// Converted to [ConsumerStatefulWidget] to manage the [ScreenProtector]
/// lifecycle (SEC MEDIUM-1): screenshot suppression is enabled in release
/// builds on entry and lifted on exit, matching the project-wide pattern
/// used by [MasterProfileScreen].
class ServicesListScreen extends ConsumerStatefulWidget {
  const ServicesListScreen({
    super.key,
    this.initialExpandCategory,
    this.setupRoute,
    this.editRouteBuilder,
    this.writable = true,
    this.showBottomNav = true,
    this.showBack = false,
    this.backFallbackRoute,
    this.navScheduleRoute,
    this.navProfileRoute,
    this.navBookingsRoute,
    this.navClientsRoute,
    this.backLabel,
    this.backSemanticLabel,
    this.bottomNavBar,
    this.intro,
  });

  /// Optional upper-cased wire slug. When set, the matching category section
  /// is pre-expanded and all others start collapsed on first entry. When null
  /// or empty all sections start collapsed (the default).
  final String? initialExpandCategory;

  /// Phase 317 (D3) — where the FAB and the empty-state CTA push to.
  ///
  /// ADDITIVE and NULLABLE: `null` means [RouteNames.serviceSetup], i.e.
  /// exactly what every call site shipped before phase 317 did, so no existing
  /// caller changes. The salon-target route
  /// ([RouteNames.salonManageStaffServiceSetup]) supplies its own leaf so the
  /// operator stays inside the salon subtree — and therefore inside the
  /// `ProviderScope` that points the repository at that salon master.
  ///
  /// Deliberately NOT `ref.watch(serviceTargetProvider)` inside this screen:
  /// D3 rejects that because the screen would then know about salons, which is
  /// the exact knowledge the repository seam exists to keep out of it.
  final String? setupRoute;

  /// Phase 317 (D3) — how a card's «Редагувати» builds its destination from a
  /// service id. `null` means [RouteNames.serviceEdit]. Same additive/nullable
  /// contract as [setupRoute].
  final String Function(String serviceId)? editRouteBuilder;

  /// Phase 320 (D1) — additive, defaults to `true` so every existing caller
  /// renders exactly as today. `false` removes the FAB, the empty-state CTA
  /// and the card's edit tap (D3) — hidden, not disabled. No route passes
  /// `false` yet — that lands in phase 321.
  final bool writable;

  /// 2026-09-13 audit (M6, mobile-security LOW) — additive, defaults to `true`
  /// so every existing caller renders exactly as today.
  ///
  /// This screen was authored as the INDEPENDENT_MASTER's tab-0 surface and
  /// hardcoded `VelvetBottomNavBar(activeIndex: 0)`. Phase 317/321/322 mounted
  /// it for two more roles, and for a SALON_OWNER / SALON_ADMIN viewing a
  /// staff member's catalogue at `/salons/:id/manage/staff/:member/services`
  /// the master 4-tile bar is simply the wrong chrome — that operator has no
  /// «Мої записи» / «Графік» / «Профіль» of the master shape at all. `false`
  /// removes the bar entirely (the screen keeps its own `AppBar` back
  /// affordance, which is how the operator got here and how they leave).
  final bool showBottomNav;

  /// Phase 323 — additive, defaults to `false` so every existing caller
  /// renders EXACTLY as today.
  ///
  /// `true` supplies an explicit [AppBar.leading] back affordance (the shared
  /// [NeumorphicIconButton] arrow idiom, identical to the one
  /// `schedule_editor_stubs.dart` and `booking_detail_screen.dart` already
  /// place in an `AppBar.leading` slot) that pops the route.
  ///
  /// WHY A FLAG AND NOT `automaticallyImplyLeading`: this screen is mounted on
  /// three routes with three different needs.
  ///
  ///  • `/services` (INDEPENDENT_MASTER, pushed onto the ROOT navigator) —
  ///    `automaticallyImplyLeading` already draws Material's own arrow, so
  ///    this stays `false` and NOTHING about that screen changes. The default
  ///    branch deliberately does NOT set `automaticallyImplyLeading: false`,
  ///    which would regress that working arrow.
  ///  • `/staff/services` (SALON_MASTER bottom-nav tab, entered with
  ///    `context.go`) — a tab root has nowhere to go back TO, so it stays
  ///    `false` and stays bare.
  ///  • `/salons/:salonId/manage/staff/:memberId/services` (SALON_OWNER /
  ///    SALON_ADMIN) — this is the case the flag exists for. That leaf is a
  ///    `ShellRoute` child declared WITHOUT a `navigatorKey`, so go_router
  ///    mints a private nested `Navigator` and the list is page #1 inside it.
  ///    `ModalRoute.impliesAppBarDismissal` walks THAT navigator's history,
  ///    reaches itself and returns false, so `AppBar` suppresses the automatic
  ///    arrow. Android system-back still exits (the delegate falls through the
  ///    one-page shell navigator to the root), so this was a missing
  ///    AFFORDANCE, never a broken exit.
  final bool showBack;

  /// 2026-09-14 audit (mobile-security LOW) — where [showBack]'s arrow goes
  /// when there is NOTHING to pop. Additive and nullable; only meaningful when
  /// [showBack] is `true`, so both `showBack: false` mounts are untouched.
  ///
  /// `GoRouterDelegate.pop` THROWS `GoError('There is nothing to pop')` in
  /// release, not just in debug. An empty root stack is reachable on the
  /// opted-in route: `ServiceSetupScreen`'s own no-stack branch calls
  /// `context.go(exitRoute)`, and `app_router.dart` aims that `exitRoute` at
  /// `RouteNames.salonManageStaffServices(...)` — i.e. back at this screen.
  /// Since that same mount passes `showBottomNav: false`, the arrow is the
  /// operator's ONLY on-screen exit, so an unguarded pop would throw and
  /// strand them inside the privileged salon-manage shell.
  ///
  /// Same additive-route-parameter shape as [setupRoute] /
  /// [ServiceSetupScreen.exitRoute]: the SCREEN stays ignorant of salons, the
  /// ROUTE supplies the destination. The salon-manage leaf passes
  /// [RouteNames.salonManageStaffMember] — the staff profile the operator
  /// pushed from.
  ///
  /// `null` + nothing to pop absorbs the tap rather than throwing.
  final String? backFallbackRoute;

  /// Test contract for the [showBack] affordance. Mirrors
  /// [VelvetTopBar.backKey] / `booking_detail_screen.dart`'s
  /// `Key('booking-detail-back')`: a stable handle widget and integration
  /// tests tap, so the control cannot be renamed out from under them.
  static const Key backKey = Key('services-list-back');

  /// 2026-09-13 audit (M6) — additive nav-bar destination overrides, threaded
  /// straight through to [VelvetBottomNavBar]'s own additive params. `null`
  /// (every pre-existing caller) means that widget's own literals, so the
  /// INDEPENDENT_MASTER surface is byte-identical to before.
  ///
  /// The SALON_MASTER's `/staff/services` route passes
  /// [RouteNames.salonMasterSchedule] / [RouteNames.salonMasterProfile]:
  /// without them tiles 2 and 3 targeted `/master/*`, which
  /// `auth_redirect.dart` bounces straight back to `roleHomePath` — a tap
  /// that visibly does nothing.
  final String? navScheduleRoute;
  final String? navProfileRoute;

  /// Tile 1 («Мої записи»). `null` for the INDEPENDENT_MASTER and the
  /// owner/admin mounts; phase 330 points the SALON_MASTER's `/staff/services`
  /// mount at [RouteNames.salonMasterBookings], so that tile no longer
  /// bounces — see [VelvetBottomNavBar.bookingsRoute].
  final String? navBookingsRoute;

  /// M509 — tile 3's («Клієнти») route override. `null` (the
  /// INDEPENDENT_MASTER) means [RouteNames.masterClients]; the SALON_MASTER's
  /// `/staff/services` mount passes [RouteNames.salonMasterClients].
  final String? navClientsRoute;

  /// Phase 380 (24.1c) — optional VISIBLE text beside [showBack]'s arrow,
  /// forwarded to [NeumorphicIconButton.label] (the owner master-mode
  /// «‹ Салон» pill). Non-null also widens `AppBar.leadingWidth` so the pill
  /// fits. Only meaningful when [showBack] is `true`. `null` (every
  /// pre-existing caller) renders the byte-identical app bar.
  final String? backLabel;

  /// Phase 380 (24.1c) — optional screen-reader label for [showBack]'s
  /// button. `null` keeps `servicesListBackSemanticLabel` («Назад»).
  final String? backSemanticLabel;

  /// Phase 380 (24.1c) — optional prebuilt bottom bar that REPLACES the
  /// default `VelvetBottomNavBar(activeIndex: 0, …)` built from
  /// [navScheduleRoute] / [navProfileRoute] / [navBookingsRoute]. The owner
  /// master-mode mount passes its canonical `const` tile-0 bar, so every
  /// owner tab reads its routes from ONE table. Ignored when [showBottomNav]
  /// is `false`. `null` (every pre-existing caller) keeps today's bar.
  final Widget? bottomNavBar;

  /// Optional headline + lead block (the salon setup hub's `SetupTaskIntro`),
  /// rendered as the FIRST scroll child above the category sections and above
  /// the empty state. `null` (every pre-existing caller) leaves the widget
  /// tree exactly as before.
  final Widget? intro;

  /// Resolved setup destination — the parameter, or today's literal.
  String get resolvedSetupRoute => setupRoute ?? RouteNames.serviceSetup;

  /// Resolved edit-destination builder — the parameter, or today's literal.
  String Function(String serviceId) get resolvedEditRouteBuilder =>
      editRouteBuilder ?? RouteNames.serviceEdit;

  @override
  ConsumerState<ServicesListScreen> createState() => _ServicesListScreenState();
}

class _ServicesListScreenState extends ConsumerState<ServicesListScreen> {
  // Captured in initState so dispose() never touches `ref` — under Riverpod
  // 3.x using `ref` in dispose() throws. Hold the keepAlive manager instead.
  late final ScreenProtectionManager _screenProtection;

  /// True while a destination pushed by [_openAndRefresh] is still open.
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    // SEC MEDIUM: ref-counted screenshot + iOS app-switcher-snapshot guard
    // (single app-wide owner; the manager is internally !kDebugMode-guarded).
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
    // The approved-category list ([approvedCategoriesProvider], keepAlive) is
    // cached in the root container for the whole session, so the picker can go
    // stale after an admin approves a category server-side. Refreshing on
    // first entry guarantees a fresh fetch. (Returns to this kept-alive route
    // are handled by [_openAndRefresh], since initState does NOT re-fire on
    // pop-back.)
    //
    // Entry refreshes unless the last successful refresh is under
    // [kCategoryEntryFloor] old or a fetch is already in flight (so entry →
    // setup/edit open inside 30 s costs ONE fetch). An admin-approved category
    // therefore shows up on every open past the floor; pull-to-refresh forces
    // it regardless. Pop-back keeps the coarser [kCategoryCatalogueFreshFor]
    // throttle via [_openAndRefresh] (setup / edit refresh on their own open).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        refreshCategoryCataloguesIfOlderThan(ref, kCategoryEntryFloor);
      }
    });
  }

  /// Pop-back path: refreshes both APP-WIDE category caches at most once per
  /// [kCategoryCatalogueFreshFor] (and never while a fetch is in flight). The
  /// stamp is written on SUCCESS only, so a failed read retries on the next
  /// open instead of waiting out the window. Pull-to-refresh bypasses this via
  /// [refreshCategoryCatalogues].
  void _refreshCategoryCataloguesIfStale() =>
      refreshCategoryCataloguesIfOlderThan(ref, kCategoryCatalogueFreshFor);

  @override
  void dispose() {
    _screenProtection.release();
    super.dispose();
  }

  /// Pushes [location] and, once the pushed flow pops back to this (kept-alive)
  /// screen, invalidates [approvedCategoriesProvider] so a category approved
  /// by an admin while the user was away appears without a cold restart.
  ///
  /// This is the route-return hook: because the /services route is kept alive,
  /// [initState] fires only on first entry and will NOT re-run on pop-back —
  /// awaiting the [GoRouter.push] Future (which completes when the destination
  /// pops) is the simplest mechanism that reliably re-fires on every return
  /// from the setup / edit / request-category flows.
  ///
  /// CONTRACT: every destination opened through here MUST exit by POPPING.
  /// A `context.go(...)` exit replaces the stack instead of popping, so this
  /// Future never completes, the invalidation never fires, and the awaited call
  /// leaks — the exact bug that shipped when [ServiceSetupScreen] exited with
  /// `go`. That screen now pops (see its `_leave`), which is why this hook is
  /// sound for both the FAB and the empty-state CTA.
  ///
  /// SINGLE-FLIGHT: [_opening] drops every tap that lands while a pushed
  /// destination is still open. Without it, taps queued during a stalled frame
  /// (or a fast double-tap) each pushed their own setup / edit page, stacking
  /// several copies. Same guard as `NotificationsScreen._opening`.
  Future<void> _openAndRefresh(String location) async {
    if (_opening) return;
    _opening = true;
    try {
      await context.push<void>(location);
    } finally {
      _opening = false;
    }
    if (mounted) _refreshCategoryCataloguesIfStale();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final asyncServices = ref.watch(servicesListProvider);

    return Scaffold(
      backgroundColor: BrandColors.base,
      appBar: _ServicesAppBar(
        title: l10n.servicesTitle,
        showBack: widget.showBack,
        backFallbackRoute: widget.backFallbackRoute,
        backLabel: widget.backLabel,
        backSemanticLabel: widget.backSemanticLabel,
      ),
      // Tile 0 ("Послуги") — this screen IS that destination. Hosted via
      // Scaffold's own slot (not nested inside a body SafeArea) so it mounts
      // identically to the other three master tab screens — see
      // `VelvetBottomNavBar`'s doc comment and `ProfileScaffold.bottomNavBar`.
      bottomNavigationBar: widget.showBottomNav
          ? widget.bottomNavBar ??
                VelvetBottomNavBar(
                  activeIndex: 0,
                  scheduleRoute: widget.navScheduleRoute,
                  profileRoute: widget.navProfileRoute,
                  bookingsRoute: widget.navBookingsRoute,
                  clientsRoute: widget.navClientsRoute,
                  // INDEPENDENT_MASTER-gated inside the hint providers.
                  showSetupHints: true,
                  // «Записи» pending-actions badge on the INDEPENDENT_MASTER
                  // bar only — the SALON_MASTER mount overrides the bookings
                  // route, and gets no badge and no request.
                  showBookingsBadge: widget.navBookingsRoute == null,
                )
          : null,
      floatingActionButton: asyncServices.maybeWhen(
        data: (list) => (list.isEmpty || !widget.writable)
            ? null
            : _NeumorphicExtendedFab(
                key: const Key('btn-create-service'),
                label: l10n.servicesAdd,
                // ONE "add services" surface for both cases: the FAB (master
                // already has services) and the empty-state CTA below both open
                // the multi-select setup screen. The backend bulk endpoint is
                // additive, so the same screen appends to an existing catalogue.
                onTap: () => _openAndRefresh(widget.resolvedSetupRoute),
              ),
        orElse: () => null,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      body: AppRefreshIndicator(
        // Pull-to-refresh refreshes BOTH the master's own services AND the
        // approved-category cache, so a category approved by an admin appears
        // on the next pull without a cold restart. The spinner covers both
        // re-fetches.
        onRefresh: () async {
          // UNCONDITIONAL (unlike pop-back): a pull is an explicit request for
          // fresh data. Stamping through the same helper keeps a pop-back
          // moments later from busting the caches all over again.
          refreshCategoryCatalogues(ref);
          // `refresh()` stays: self-invalidating the list is forbidden
          // (`forbid_provider_self_invalidation.sh`). A failed category read
          // must not fail the pull — the picker has its own retry.
          await Future.wait<Object?>(<Future<Object?>>[
            ref.read(servicesListProvider.notifier).refresh(),
            ref.read(approvedCategoriesProvider.future).catchError((Object e) {
              if (kDebugMode) {
                // Runtime type only — never the exception object, which
                // can carry server data in its message.
                log(
                  'category refresh failed: ${e.runtimeType}',
                  name: 'feature.services',
                  level: 900,
                );
              }
              return const <ServiceCategoryOption>[];
            }),
          ]);
        },
        child: asyncServices.when(
          loading: () => const _LoadingBody(),
          error: (e, _) {
            if (kDebugMode) {
              // Log the runtime type only — never the exception object, which
              // can carry server data in its message.
              log(
                'ServicesListScreen: async error — ${e.runtimeType}',
                name: 'feature.services.presentation',
                level: 900,
              );
            }
            final failure = e is Failure ? e : UnknownFailure(cause: e);
            return _errorScrollable(
              ErrorState(
                key: const Key('services_error_state'),
                failure: failure,
                // N2: routed through the ONE fan-out helper rather than
                // `ref.invalidate(servicesListProvider)`. Measured honestly:
                // the old form still worked here, because the screen holds a
                // live subscription and Riverpod re-runs the errored upstream
                // when the rebuilt wrapper re-watches it. It is kept out of the
                // screen anyway so the structural guard in
                // `services_catalogue_invalidation_test.dart` can be absolute —
                // no `onRetry` exemption, and no dependence on a `dart format`
                // line break landing in the right place to keep that exemption
                // working. Behaviourally covered by "the error-state RETRY
                // BUTTON re-fetches and recovers to the list" in
                // `services_list_screen_test.dart`, which had no coverage at
                // all before N2.
                onRetry: () => invalidateMasterServiceCatalogues(ref),
              ),
            );
          },
          data: (list) {
            if (list.isEmpty) {
              // Same destination as the FAB — the multi-select setup screen is
              // the only "add services" surface. It POPs back here on save /
              // close, which is what lets [_openAndRefresh]'s awaited push
              // resolve and re-fire the category invalidation.
              final Widget empty = ServicesEmptyState(
                title: l10n.servicesEmpty,
                // The read-only viewer (SALON_MASTER at `/staff/services`,
                // Phase 321 D12) cannot add services themselves — the
                // writable body's "add your first service" copy would
                // address the wrong person. Same fix, same audience, as
                // `SalonMasterProfileScreen`'s embedded «Послуги» tab empty
                // state.
                body: widget.writable
                    ? l10n.servicesEmptyBody
                    : l10n.salonMasterServicesEmptyHint,
                createLabel: l10n.servicesAdd,
                // Phase 320 (D3): null hides the CTA entirely rather than
                // disabling it — a greyed "Додати послугу" would promise a
                // write the backend refuses.
                onCreate: widget.writable
                    ? () => _openAndRefresh(widget.resolvedSetupRoute)
                    : null,
              );
              final Widget? intro = widget.intro;
              if (intro == null) return empty;
              // Scrollable (not Column + Expanded) so a short viewport or a
              // large text scale cannot overflow, and pull-to-refresh still
              // works via AlwaysScrollableScrollPhysics.
              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: <Widget>[
                  SliverToBoxAdapter(child: intro),
                  SliverFillRemaining(hasScrollBody: false, child: empty),
                ],
              );
            }
            return _LoadedBody(
              intro: widget.intro,
              onOpen: _openAndRefresh,
              editRouteBuilder: widget.resolvedEditRouteBuilder,
              services: list,
              initialExpandCategory: widget.initialExpandCategory,
              writable: widget.writable,
            );
          },
        ),
      ),
    );
  }

  /// Wraps [child] in a [SingleChildScrollView] with [AlwaysScrollableScrollPhysics]
  /// so [RefreshIndicator] can still be triggered even on the error state, which
  /// might not have enough content to scroll naturally.
  Widget _errorScrollable(Widget child) {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: SizedBox(height: 400, child: child),
    );
  }
}

// ---------------------------------------------------------------------------
// App bar
// ---------------------------------------------------------------------------

class _ServicesAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _ServicesAppBar({
    required this.title,
    this.showBack = false,
    this.backFallbackRoute,
    this.backLabel,
    this.backSemanticLabel,
  });

  final String title;

  /// See [ServicesListScreen.showBack]. `false` (the default, and what both
  /// pre-existing mounts pass) emits the byte-identical `AppBar` this bar
  /// shipped with — `leading: null` leaves `automaticallyImplyLeading` at its
  /// `true` default, so the root-navigator `/services` push keeps Material's
  /// automatic arrow untouched.
  final bool showBack;

  /// See [ServicesListScreen.backFallbackRoute].
  final String? backFallbackRoute;

  /// See [ServicesListScreen.backLabel].
  final String? backLabel;

  /// See [ServicesListScreen.backSemanticLabel].
  final String? backSemanticLabel;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  /// 2026-09-14 audit (mobile-security LOW) — the GUARDED pop.
  ///
  /// `GoRouterDelegate.pop` does not merely assert on an empty stack: it
  /// THROWS `GoError('There is nothing to pop')` in release too. That state is
  /// reachable here — `service_setup_screen.dart`'s no-stack branch falls back
  /// to `context.go(exitRoute)` and `app_router.dart` points that `exitRoute`
  /// at THIS route, so the operator can legitimately arrive with an empty root
  /// stack. Combined with `showBottomNav: false` this arrow is then their only
  /// on-screen exit, so an unguarded `pop()` would throw and strand them
  /// inside the privileged salon-manage shell.
  ///
  /// REUSE-FIRST: the same `canPop() ? pop() : <fallback>` idiom
  /// `service_edit_screen.dart`'s `_popServiceEditScreen` already established
  /// for this feature, with the fallback supplied by the route rather than
  /// hard-coded, exactly as `ServiceSetupScreen.exitRoute` is.
  void _handleBack(BuildContext context) {
    final GoRouter router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
      return;
    }
    final String? fallback = backFallbackRoute;
    if (fallback != null) {
      router.go(fallback);
    }
    // No fallback and nothing to pop: absorb the tap. Throwing would be worse
    // than a no-op, and the two `showBack: false` mounts never reach here.
  }

  bool _labelFits(BuildContext context) {
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    return VelvetTopBar.labelledBackFits(
      titleRoom:
          MediaQuery.sizeOf(context).width -
          (VelvetSpacing.md + VelvetTopBar.labelledTitleInsetFor(scaler)) -
          NavigationToolbar.kMiddleSpacing,
      title: title,
      scaler: scaler,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? requested = showBack ? backLabel : null;
    // Phase 383 (LOW layout) — the shared collapse rule
    // ([VelvetTopBar.labelledBackFits]): when the labelled pill would leave
    // the title below its readable minimum, render the plain chevron (same
    // key, same semantics) in AppBar's default leading slot. The AppBar is
    // full-width, so the screen width is the bar width; the title starts
    // after the leading slot and AppBar's own middle spacing.
    final String? label = requested != null && _labelFits(context)
        ? requested
        : null;
    return AppBar(
      // Phase 380 — the labelled pill is wider than the default 56 dp slot.
      // Sized by the SAME measured pill width [VelvetTopBar] insets its title
      // by (text-scale aware, capped at the pill's own max), plus a left
      // inset so the pill clears the screen edge. `null` (no label) keeps
      // AppBar's default — byte-identical for every pre-existing mount.
      leadingWidth: label == null
          ? null
          : VelvetSpacing.md +
                VelvetTopBar.labelledTitleInsetFor(
                  MediaQuery.textScalerOf(context),
                ),
      backgroundColor: BrandColors.base,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      // GEOMETRY NOTE (2026-09-14 audit) — MEASURED, not reasoned. A probe on
      // this leading slot's laid-out `RenderBox` returns Size(56, 56) at
      // (0,0)-(56,56): `AppBar` constrains `leading` TIGHT ON BOTH AXES
      // (`_kLeadingWidth == kToolbarHeight == 56`), so `NeumorphicIconButton`'s
      // own 48x48 `Container` is stretched to 56x56 with zero clearance.
      //
      // `extrudedSmall`'s light shadow is `Offset(-5, -5)` at blur 12
      // (`velvet_geometry.dart:199-210`), reaching ~17 dp left of a pillow
      // whose left edge already sits at x = 0, so it IS clipped horizontally.
      // ACCEPTED for parity with `schedule_editor_stubs.dart:51`, which puts
      // the same button in the same `AppBar.leading` slot.
      leading: !showBack
          ? null
          : label == null
          ? NeumorphicIconButton(
              key: ServicesListScreen.backKey,
              icon: Icons.arrow_back_ios_new_rounded,
              semanticLabel:
                  backSemanticLabel ?? l10n.servicesListBackSemanticLabel,
              onTap: () => _handleBack(context),
            )
          // Loose-aligned so AppBar's TIGHT leading constraints do not stretch
          // the pill to the whole slot; the left inset keeps its light shadow
          // off the screen edge.
          : Padding(
              padding: const EdgeInsets.only(left: VelvetSpacing.md),
              child: Align(
                alignment: Alignment.centerLeft,
                child: NeumorphicIconButton(
                  key: ServicesListScreen.backKey,
                  icon: Icons.arrow_back_ios_new_rounded,
                  semanticLabel:
                      backSemanticLabel ?? l10n.servicesListBackSemanticLabel,
                  onTap: () => _handleBack(context),
                  label: label,
                ),
              ),
            ),
      title: Text(title, style: VelvetText.pageTitle),
    );
  }
}

// ---------------------------------------------------------------------------
// Loaded body
// ---------------------------------------------------------------------------

class _LoadedBody extends ConsumerStatefulWidget {
  const _LoadedBody({
    required this.onOpen,
    required this.editRouteBuilder,
    required this.services,
    this.initialExpandCategory,
    this.writable = true,
    this.intro,
  });

  /// See [ServicesListScreen.intro].
  final Widget? intro;

  /// Pushes a route and invalidates [approvedCategoriesProvider] on return.
  /// Provided by [_ServicesListScreenState._openAndRefresh].
  final Future<void> Function(String location) onOpen;

  /// Phase 317 (D3) — already resolved by
  /// [ServicesListScreen.resolvedEditRouteBuilder], so this private widget
  /// never re-applies the `?? RouteNames.serviceEdit` default and cannot drift
  /// from the public one.
  final String Function(String serviceId) editRouteBuilder;

  final List<MasterService> services;

  /// Upper-cased wire slug of the category to pre-expand on first build.
  /// When null or empty all sections start collapsed (the default).
  final String? initialExpandCategory;

  /// Phase 320 (D3) — already resolved by [ServicesListScreen.writable].
  /// `false` passes a null `onEdit` to every [ServiceCard], which
  /// [ServiceCard] itself treats as "not tappable" (D3).
  final bool writable;

  @override
  ConsumerState<_LoadedBody> createState() => _LoadedBodyState();
}

/// How many times the list regrouped its services (cache MISSES in
/// `_resolveGroups`). Test-only observability for the grouping memo.
@visibleForTesting
int debugRegroupCount = 0;

/// How many times the list ran the copy-hint rule (cache MISSES in
/// `_resolveNameHints`). Test-only observability for the hints memo.
@visibleForTesting
int debugNameHintsCount = 0;

class _LoadedBodyState extends ConsumerState<_LoadedBody> {
  // PERF A2 (MEDIUM): the memoized grouping. Re-run [_group] only when the
  // services list changes by identity or the categories list changes by value
  // equality (`listEquals`), so a label-only category
  // refresh ([approvedCategoriesProvider] invalidated on entry / return / pull)
  // does not re-bucket. Living in [State] keeps the cache alive across the
  // frequent rebuilds those invalidations trigger.
  List<MasterService>? _cachedServices;
  List<ServiceCategoryOption>? _cachedCategories;
  List<CategoryGroup>? _cachedGroups;
  // P-M2 fix: cache the _flatten() result. Invalidated whenever _cachedGroups
  // is recomputed (identity change of services or categories).
  List<_ListItem>? _cachedItems;

  // Phase 469 — copy hints for this owner's list, memoised per services-list
  // identity (computed once per list, not per card build).
  List<MasterService>? _hintsSource;
  Map<String, String> _nameHints = const <String, String>{};

  Map<String, String> _resolveNameHints() {
    if (!identical(_hintsSource, widget.services)) {
      assert(() {
        debugNameHintsCount++;
        return true;
      }());
      _hintsSource = widget.services;
      _nameHints = masterServiceNameHints(widget.services);
    }
    return _nameHints;
  }

  // Phase 076 rows 1-2 — the open/closed set lives HERE, not in the
  // `CategorySection` State: a section scrolled beyond the cache extent is
  // disposed by the lazy list, and with it any private toggle state. Keyed by
  // `group.key` ('' for uncategorized). Seeded once from
  // [_LoadedBody.initialExpandCategory], exactly like the old
  // `initiallyExpanded` (applied once, user toggles freely afterwards).
  final Set<String> _expandedKeys = <String>{};

  // Service ids whose staggered entrance already played IN VIEW (recorded by
  // ServiceCard.onEntranceStarted; pruned against the data in [_resolveGroups]). A card the lazy list
  // disposes and re-mounts on scroll-back mounts settled instead of replaying
  // the 460 ms fade/rise. Cleared per group on collapse, so a fresh expand
  // still animates in as before.
  final Set<String> _appeared = <String>{};

  @override
  void initState() {
    super.initState();
    final String seed = (widget.initialExpandCategory ?? '')
        .trim()
        .toUpperCase();
    if (seed.isNotEmpty) _expandedKeys.add(seed);
  }

  // Phase 076 B — the expand/collapse reveal that flattening the cards into the
  // lazy list dropped (it used to be `CategorySection`'s whole-body
  // `AnimatedSize`, 220 ms easeOutCubic). Now per card, via [SizeReveal]:
  //
  //  * [_revealIds] — card ids that exist BECAUSE the user just expanded.
  //    Populated in [_setExpanded] and emptied after the frame that built
  //    them, so a card the lazy list builds LATER (scrolled in, or re-mounted
  //    on scroll-back) is born settled. The initial-expand seed never enters
  //    it: first paint does not animate, exactly as before.
  //  * [_closing] — groups mid-collapse. Their card items stay in the list
  //    while each shrinks to 0, then [_closeTimers] removes them. A lazy list
  //    cannot animate an item it has already dropped, hence the deferral.
  //
  //  * N1 cap — only the FIRST [_revealCap] cards of an expanding section
  //    animate (born at height 0); the rest are inserted settled. A reveal
  //    card is 0 dp tall on the expand frame, so ALL of them would fit the
  //    cache extent and mount at once; settled cards occupy their natural
  //    height, so the lazy list stops building at the cache extent and the
  //    expand frame mounts a bounded number (cap + what fits on screen).
  final Set<String> _revealIds = <String>{};
  static const int _revealCap = 12;
  final Set<String> _closing = <String>{};
  final Map<String, Timer> _closeTimers = <String, Timer>{};

  @override
  void dispose() {
    for (final Timer t in _closeTimers.values) {
      t.cancel();
    }
    super.dispose();
  }

  void _setExpanded(CategoryGroup group, bool expanded) {
    setState(() {
      if (expanded) {
        final Timer? pending = _closeTimers.remove(group.key);
        if (pending != null) {
          // Re-opened mid-collapse: the cards are still mounted and simply
          // grow back from where they are.
          pending.cancel();
          _closing.remove(group.key);
        } else if (_expandedKeys.add(group.key)) {
          for (final CategoryGroupEntry e in group.cards.take(_revealCap)) {
            _revealIds.add(e.service.id);
          }
          // Cards built on later frames (scrolled in) must NOT reveal.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _revealIds.clear();
          });
        }
      } else if (_expandedKeys.contains(group.key) &&
          !_closing.contains(group.key)) {
        _closing.add(group.key);
        _closeTimers[group.key] = Timer(SizeReveal.duration, () {
          _closeTimers.remove(group.key);
          if (!mounted) return;
          setState(() {
            _closing.remove(group.key);
            _expandedKeys.remove(group.key);
            for (final CategoryGroupEntry e in group.cards) {
              _appeared.remove(e.service.id);
            }
            _cachedItems = null;
          });
        });
      }
      _cachedItems = null;
    });
  }

  List<CategoryGroup> _resolveGroups(
    List<ServiceCategoryOption>? categoriesValue,
    String uncategorizedLabel,
  ) {
    final bool hit =
        _cachedGroups != null &&
        identical(_cachedServices, widget.services) &&
        // Value equality (ServiceCategoryOption is freezed): an equal-but-new
        // list from a re-fetch must not regroup.
        listEquals(_cachedCategories, categoriesValue);
    if (hit) return _cachedGroups!;
    assert(() {
      debugRegroupCount++;
      return true;
    }());

    final List<CategoryGroup> groups = groupServicesByCategory(
      services: widget.services,
      categoriesAsync: categoriesValue == null
          ? const AsyncLoading<List<ServiceCategoryOption>>()
          : AsyncData<List<ServiceCategoryOption>>(categoriesValue),
      uncategorizedLabel: uncategorizedLabel,
    );
    // N2: on a DATA change, drop bookkeeping for ids / sections that no longer
    // exist, so a removed-then-re-added service animates in again and a gone
    // section does not come back pre-expanded. Skipped on the first resolve
    // (keeps the initial-expand seed) and on a categories-only change (group
    // keys derive from the services alone).
    if (_cachedGroups != null && !identical(_cachedServices, widget.services)) {
      final Set<String> ids = <String>{
        for (final MasterService s in widget.services) s.id,
      };
      final Set<String> keys = <String>{
        for (final CategoryGroup g in groups) g.key,
      };
      _appeared.retainAll(ids);
      _expandedKeys.retainAll(keys);
    }
    _cachedServices = widget.services;
    _cachedCategories = categoriesValue;
    _cachedGroups = groups;
    // P-M2: invalidate the flatten cache whenever groups are recomputed.
    _cachedItems = null;
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Phase 076 row 3 — only the resolved list is consumed, so select it: the
    // loading/refresh transition of an invalidation no longer rebuilds this
    // body (and, through fresh closures, every mounted card).
    final List<ServiceCategoryOption>? categoriesValue = ref.watch(
      approvedCategoriesProvider.select(
        (AsyncValue<List<ServiceCategoryOption>> a) => a.value,
      ),
    );

    final List<CategoryGroup> groups = _resolveGroups(
      categoriesValue,
      l10n.serviceCategoryUncategorized,
    );

    // PERF A1 (HIGH): flatten the active-count header + ordered groups into a
    // single typed item list (header, section, section, …) once, then drive a
    // lazy [ListView.builder] off it. This restores off-screen / collapsed
    // construction laziness (resolves M1 + L1) — only visible sections are
    // built, so off-screen cards never allocate an AnimationController nor
    // schedule a Future.delayed entrance timer.
    //
    // P-M2 fix: cache the flattened list and only recompute when groups
    // changed by identity (tracked via _cachedItems null-check set by
    // _resolveGroups on cache miss).
    _cachedItems ??= _flatten(l10n, groups, widget.services.length);
    final List<_ListItem> items = _cachedItems!;
    final Map<String, String> nameHints = _resolveNameHints();

    // [ServicesListScreen.intro] brings its own horizontal inset, so with an
    // intro it is a full-bleed leading sliver and the list keeps the same
    // padding as without one. Without an intro nothing differs from before.
    final Widget? intro = widget.intro;
    const AlwaysScrollableScrollPhysics physics = AlwaysScrollableScrollPhysics(
      parent: BouncingScrollPhysics(),
    );
    const EdgeInsets listPadding = EdgeInsets.fromLTRB(
      VelvetSpacing.lg,
      VelvetSpacing.md,
      VelvetSpacing.lg,
      // Bottom padding so the last card clears the floating FAB.
      VelvetSpacing.xxl + VelvetSpacing.xl,
    );
    if (intro != null) {
      return CustomScrollView(
        key: const Key('services-list-scroll'),
        physics: physics,
        slivers: <Widget>[
          SliverToBoxAdapter(child: intro),
          SliverPadding(
            // The intro owns the space above the list, so no extra top gap.
            padding: listPadding.copyWith(top: 0),
            sliver: SliverList.builder(
              itemCount: items.length,
              itemBuilder: (BuildContext context, int index) =>
                  _buildItem(context, items[index], nameHints),
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      // Phase 076 — scroll target for `integration_test/perf/scroll_jank_test.dart`.
      key: const Key('services-list-scroll'),
      physics: physics,
      padding: listPadding,
      itemCount: items.length,
      itemBuilder: (BuildContext context, int index) =>
          _buildItem(context, items[index], nameHints),
    );
  }

  Widget _buildItem(
    BuildContext context,
    _ListItem item,
    Map<String, String> nameHints,
  ) {
    switch (item) {
      case _HeaderItem(:final label):
        return Padding(
          padding: const EdgeInsets.only(bottom: VelvetSpacing.sm),
          // Keyed so tests can locate/assert the active-count heading
          // without matching on the localized plural copy itself.
          child: Text(
            label,
            key: const Key('services_count_header'),
            style: VelvetText.label(),
          ),
        );
      case _SectionItem(:final group, :final expanded, :final hasBody):
        final String sectionSlug = group.key.isEmpty ? '_none' : group.key;
        return Padding(
          // A section with a body keeps its bottom gap on its last card
          // item (see [_CardItem.last]) so the total spacing is unchanged.
          padding: EdgeInsets.only(bottom: hasBody ? 0 : VelvetSpacing.md),
          child: CategorySection(
            // Stable key per bucket; also used by widget tests and
            // profile card navigation.
            key: Key('category_section_$sectionSlug'),
            title: group.label,
            count: group.cards.length,
            slug: group.key.isEmpty ? null : group.key,
            // CONTROLLED (phase 076): the header only. The open body is
            // emitted by [_flatten] as one lazy [_CardItem] per service, so
            // `ListView.builder` virtualizes the cards instead of a
            // non-lazy Column mounting all N at once.
            expanded: expanded,
            onExpandedChanged: (bool v) => _setExpanded(group, v),
            children: const <Widget>[],
          ),
        );
      case _CardItem(:final entry, :final last, :final closing):
        final String id = entry.service.id;
        // N2: a pure read — the id is recorded by the card itself
        // (`onEntranceStarted`) once it has really mounted in view, never
        // here (a build-only / cache-extent pass must not count).
        final bool animate = !_appeared.contains(id);
        return SizeReveal(
          key: Key('service_card_reveal_$id'),
          revealOnMount: _revealIds.contains(id),
          collapsing: closing,
          child: Padding(
            padding: EdgeInsets.only(
              top: VelvetSpacing.md,
              bottom: last ? VelvetSpacing.md : 0,
            ),
            child: ServiceCard(
              key: Key('service_card_$id'),
              service: entry.service,
              // Opt out of the leading photo well: service photo upload is
              // deferred to Phase 9.x, so every card here would render the
              // identical spa placeholder. When Phase 9.x lands, drop this.
              showPhoto: false,
              // ALIGNMENT RULE: a service name starts at exactly the same x
              // as its category section's TITLE. Derived from the header's
              // own constituents minus the card's leading inset, never a
              // literal.
              leadingIndent:
                  CategorySection.headerTitleInset - ServiceCard.contentInset,
              onEdit: widget.writable
                  ? () => widget.onOpen(widget.editRouteBuilder(id))
                  : null,
              // P-M3: cap the stagger index at 5 (max 450 ms delay).
              appearDelay: Duration(
                milliseconds: 90 * entry.staggerIndex.clamp(0, 5),
              ),
              // Already played once (scrolled out and back): mount settled.
              animateEntrance: animate,
              onEntranceStarted: animate ? () => _appeared.add(id) : null,
              // Phase 469 — null for a uniquely-named service.
              nameHint: nameHints[id],
            ),
          ),
        );
    }
  }

  /// Flattens the active-count header + ordered [groups] into a single typed
  /// item list for the lazy [ListView.builder]. Each category section carries
  /// its own cards (with their precomputed continuous stagger index) so the
  /// builder can construct one section at a time as it scrolls into view.
  List<_ListItem> _flatten(
    AppLocalizations l10n,
    List<CategoryGroup> groups,
    int total,
  ) {
    return <_ListItem>[
      _HeaderItem(_activeServicesLabel(l10n, total)),
      for (final CategoryGroup group in groups) ...<_ListItem>[
        _SectionItem(
          group,
          // The chevron/semantics flip the moment a collapse starts.
          expanded:
              _expandedKeys.contains(group.key) &&
              !_closing.contains(group.key),
          hasBody: _expandedKeys.contains(group.key),
        ),
        if (_expandedKeys.contains(group.key))
          for (int i = 0; i < group.cards.length; i++)
            _CardItem(
              group.cards[i],
              last: i == group.cards.length - 1,
              closing: _closing.contains(group.key),
            ),
      ],
    ];
  }

  /// Formats the count sub-heading.
  ///
  /// Full localisation for plural forms is deferred until the l10n team approves
  /// Ukrainian plural copy; for now a simple Ukrainian string is used inline
  /// (will migrate to ARB once copy is approved — backlog LOW).
  String _activeServicesLabel(AppLocalizations l10n, int count) =>
      '$count ${_serviceWordUk(count)}';

  String _serviceWordUk(int n) {
    if (n % 100 >= 11 && n % 100 <= 14) return 'послуг';
    switch (n % 10) {
      case 1:
        return 'послуга';
      case 2:
      case 3:
      case 4:
        return 'послуги';
      default:
        return 'послуг';
    }
  }
}

// ---------------------------------------------------------------------------
// Flattened list items (header + sections) for the lazy ListView.builder
// ---------------------------------------------------------------------------

/// One row in the flattened item list driving [ListView.builder].
@immutable
sealed class _ListItem {
  const _ListItem();
}

/// The active-count sub-heading row at the top of the list.
@immutable
class _HeaderItem extends _ListItem {
  const _HeaderItem(this.label);

  final String label;
}

/// A category section (header pillow + its collapsible cards).
@immutable
class _SectionItem extends _ListItem {
  const _SectionItem(
    this.group, {
    required this.expanded,
    required this.hasBody,
  });

  final CategoryGroup group;
  final bool expanded;

  /// Card items follow this section in the list (true while it is collapsing).
  final bool hasBody;
}

/// One service card of an EXPANDED section, flattened into the lazy list.
@immutable
class _CardItem extends _ListItem {
  const _CardItem(this.entry, {required this.last, required this.closing});

  final CategoryGroupEntry entry;
  final bool last;

  /// Its section is collapsing: the card shrinks out before being removed.
  final bool closing;
}

// ---------------------------------------------------------------------------
// Loading body — three shimmer skeleton cards
// ---------------------------------------------------------------------------

class _LoadingBody extends StatefulWidget {
  const _LoadingBody();

  @override
  State<_LoadingBody> createState() => _LoadingBodyState();
}

class _LoadingBodyState extends State<_LoadingBody>
    with SingleTickerProviderStateMixin {
  // Phase 076 row 8 — ONE controller drives every skeleton card's shimmer
  // (was one repeating controller per card).
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1350),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const List<double> titleWidths = <double>[0.62, 0.45, 0.54];
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.md,
        VelvetSpacing.lg,
        VelvetSpacing.lg,
      ),
      children: <Widget>[
        for (int i = 0; i < titleWidths.length; i++) ...<Widget>[
          _SkeletonCard(
            key: Key('skeleton_card_$i'),
            controller: _shimmer,
            titleWidthFactor: titleWidths[i],
          ),
          const SizedBox(height: VelvetSpacing.md),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Skeleton card
// ---------------------------------------------------------------------------

/// A raised neumorphic card whose content areas are replaced by shimmering
/// inset bars — depth preserved (never flat grey) so the loading state reads
/// on-brand. The shimmer is driven by ONE controller owned by `_LoadingBody`.
class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard({
    super.key,
    required this.controller,
    this.titleWidthFactor = 0.62,
  });

  final AnimationController controller;
  final double titleWidthFactor;

  @override
  Widget build(BuildContext context) {
    return NeumorphicCard(
      // The animating bars repaint inside their own layer, so the blurred
      // card shadow (outside this child) is not re-rasterised every frame.
      child: RepaintBoundary(
        child: Row(
          children: <Widget>[
            _ShimmerBar(
              controller: controller,
              height: 48,
              width: 48,
              radius: VelvetRadii.field,
            ),
            const SizedBox(width: VelvetSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _ShimmerBar(
                    controller: controller,
                    height: 16,
                    widthFactor: titleWidthFactor,
                    radius: 6,
                  ),
                  const SizedBox(height: VelvetSpacing.md),
                  Row(
                    children: <Widget>[
                      Expanded(
                        flex: 3,
                        child: _ShimmerBar(
                          controller: controller,
                          height: 26,
                          radius: VelvetRadii.pill,
                        ),
                      ),
                      const SizedBox(width: VelvetSpacing.sm),
                      Expanded(
                        flex: 4,
                        child: _ShimmerBar(
                          controller: controller,
                          height: 26,
                          radius: VelvetRadii.pill,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: VelvetSpacing.md),
            _ShimmerBar(
              controller: controller,
              height: 32,
              width: 32,
              radius: VelvetRadii.field,
            ),
          ],
        ),
      ),
    );
  }
}

/// A single recessed bar with a travelling camel highlight sweep.
class _ShimmerBar extends StatelessWidget {
  const _ShimmerBar({
    required this.controller,
    required this.height,
    required this.radius,
    this.width,
    this.widthFactor,
  });

  final AnimationController controller;
  final double height;
  final double radius;
  final double? width;
  final double? widthFactor;

  @override
  Widget build(BuildContext context) {
    final Widget bar = AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, _) {
        final double t = controller.value;
        final double pos = -1.3 + t * 2.6;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            color: BrandColors.shadowDarkCard.withValues(alpha: 0.55),
            gradient: LinearGradient(
              begin: Alignment(pos - 0.6, 0),
              end: Alignment(pos + 0.6, 0),
              colors: <Color>[
                BrandColors.shadowDarkCard.withValues(alpha: 0.0),
                BrandColors.accent.withValues(alpha: 0.35),
                BrandColors.shadowDarkCard.withValues(alpha: 0.0),
              ],
              stops: const <double>[0.0, 0.5, 1.0],
            ),
          ),
          child: SizedBox(height: height),
        );
      },
    );

    if (widthFactor != null) {
      return FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: bar,
      );
    }
    return SizedBox(width: width, child: bar);
  }
}

// Empty state — see `ServicesEmptyState` in
// `shared/widgets/services_empty_state.dart` (PROMOTED from this file,
// REUSE-FIRST, so `SalonMasterProfileScreen`'s embedded «Послуги» tab can use
// the identical medallion + heading + body + optional-CTA treatment).

// ---------------------------------------------------------------------------
// Neumorphic extended FAB
// ---------------------------------------------------------------------------

/// A hand-built neumorphic extended FAB — camel/mocha gradient pill that
/// depresses on press. Material's [FloatingActionButton.extended] cannot
/// render the paired soft-UI shadows, so this widget replicates the approved
/// preview's approach exactly.
class _NeumorphicExtendedFab extends StatefulWidget {
  const _NeumorphicExtendedFab({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<_NeumorphicExtendedFab> createState() => _NeumorphicExtendedFabState();
}

class _NeumorphicExtendedFabState extends State<_NeumorphicExtendedFab> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  BrandColors.accentLatte,
                  BrandColors.accentDeep,
                ],
              ),
              borderRadius: BorderRadius.circular(VelvetRadii.pill),
              boxShadow: _pressed ? null : VelvetShadows.extrudedButtonAccent,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.add_rounded,
                  color: BrandColors.white,
                  size: 22,
                ),
                const SizedBox(width: VelvetSpacing.sm),
                Text(widget.label, style: VelvetText.cta()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
