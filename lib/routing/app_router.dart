// Phase 1.4 — go_router scaffold.
// Phase 2.5 — LoginScreen wired.
// Phase 2.6 — RegisterScreen wired.
// Phase 2.8 — SettingsScreen + RouteNames.settings wired.
// Phase 2.9 — AuthRefreshNotifier + real authRedirect(session, state) guard.
// Phase 2.11 — VerificationScreen at /verification (email via GoRouter extra).
//              /done placeholder → redirects to / until Phase 2.12.
// Phase 2.12 — Real [DoneScreen] replaces the [DonePlaceholderScreen]. The
//              draft-reset (HIGH-1) contract migrates to the real screen's
//              own initState post-frame callback.
// Phase 2.16 — Multi-step registration wizard. /register/role hosts the
//              role-selection entry gate; /register, /register/step-2 and
//              /register/step-3 are nested under a ShellRoute that draws
//              the shared RegisterFlowShell chrome (brand row + role chip
//              + 4-pill progress + glass card + back link). Step 2 / Step 3
//              widgets are placeholders here — Phase 2.17 / 2.19 supply the
//              real screens.
//
// [appRouterProvider] is kept alive because [GoRouter] must survive tab
// switches and is shared across the entire widget tree via
// [MaterialApp.router].

import 'dart:developer' show log;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:beautica_mobile/core/diagnostics/crash_reporting.dart';
import 'package:beautica_mobile/core/navigation/back_navigation.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';

import '../features/auth/presentation/accept_invite_screen.dart';
import '../features/auth/presentation/add_phone_screen.dart';
import '../features/auth/presentation/auth_notifier.dart';
import '../features/auth/presentation/contact_verify_screen.dart';
import '../features/auth/presentation/done_screen.dart';
import '../features/auth/presentation/forgot_password_request_screen.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/notification_email_screen.dart';
import '../features/auth/presentation/reset_otp_verification_screen.dart';
import '../features/auth/presentation/reset_password_screen.dart';
import '../features/auth/presentation/register_code_screen.dart';
import '../features/auth/presentation/register_flow_shell.dart';
import '../features/auth/presentation/register_password_screen.dart';
import '../features/auth/presentation/register_step_1_screen.dart';
import '../features/auth/presentation/register_step_2_screen.dart';
import '../features/auth/presentation/register_step_3_screen.dart';
import '../features/auth/presentation/role_selection_screen.dart';
import '../features/auth/presentation/splash_screen.dart';
import '../features/auth/presentation/verification_screen.dart';
import '../features/auth/domain/auth_session.dart';
import '../features/auth/domain/user.dart';
import '../features/auth/domain/contact_verify_args.dart';
import '../features/auth/domain/reset_password_args.dart';
import '../features/auth/domain/user_role.dart';
import '../features/booking/domain/booking_confirm_args.dart';
import '../features/booking/domain/booking_create_seed.dart';
import '../features/booking/domain/booking_entry_args.dart';
import '../features/booking/domain/booking_slot_picker_args.dart';
import '../features/booking/domain/booking_success_args.dart';
import '../features/booking/domain/create_master_booking_request.dart'
    show WalkInGuest;
import '../features/booking/domain/salon_booking_args.dart';
import '../features/booking/domain/salon_booking_confirm_args.dart';
import '../features/booking/domain/walk_in_launch.dart';
import '../features/booking/presentation/booking_confirm_screen.dart';
import '../features/booking/presentation/booking_detail_screen.dart';
import '../features/booking/presentation/leave_client_feedback_screen.dart';
import '../features/booking/presentation/leave_review_screen.dart';
import '../features/booking/presentation/master_archive_screen.dart';
import '../features/booking/presentation/master_bookings_screen.dart';
import '../features/booking/presentation/booking_success_screen.dart';
import '../features/booking/presentation/my_bookings_screen.dart';
import '../features/booking/presentation/salon_booking_confirm_screen.dart';
import '../features/booking/presentation/salon_booking_success_screen.dart';
import '../features/booking/presentation/salon_create_booking_screen.dart';
import '../features/booking/presentation/salon_master_selection_screen.dart';
import '../features/booking/presentation/salon_service_selection_screen.dart';
import '../features/booking/presentation/salon_time_screen.dart';
import '../features/booking/presentation/service_selector_sheet.dart';
import '../features/booking/presentation/slot_picker_screen.dart';
import '../features/booking/presentation/walk_in_guest_step_screen.dart';
import '../features/booking/presentation/walk_in_service_step_screen.dart';
import '../features/booking/presentation/widgets/booking_wizard_steps.dart'
    show walkInGuestFromPrefill;
import '../features/clients/domain/client_summary.dart';
import '../shared/validators/uuid_validator.dart';
import '../features/client_notes/presentation/client_notes_screen.dart';
import '../features/client_notes/presentation/note_editor_screen.dart';
import '../features/client_notes/presentation/note_view_screen.dart';
import '../features/clients/presentation/client_card_screen.dart';
import '../features/clients/presentation/client_rating_screen.dart';
import '../features/clients/presentation/clients_screen.dart';
import '../features/clients/presentation/widgets/client_picker_sheet.dart';
import '../features/clients/domain/client_prefill.dart';
import '../features/discovery/domain/search_filters.dart';
import '../features/discovery/presentation/search_filters_screen.dart';
import '../features/discovery/presentation/search_results_screen.dart';
import '../features/master/domain/master.dart';
import '../features/master/presentation/location_edit_screen.dart';
import '../features/master/presentation/master_profile_screen.dart';
import '../features/master/presentation/setup/photos_task_screen.dart';
import '../features/master/presentation/setup/setup_hub_screen.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';
import '../features/master/presentation/personal_info_edit_screen.dart';
import '../features/master/presentation/public_master_profile_screen.dart';
import '../features/master/presentation/public_master_reviews_screen.dart';
import '../features/master/presentation/salon_master_profile_screen.dart';
import '../features/master/presentation/settings_hub_screen.dart';
import '../features/booking_links/presentation/booking_link_screen.dart';
import '../core/errors/failures.dart';
import '../core/theme/brand_colors.dart';
import '../features/services/data/service_repository.dart';
import '../features/services/domain/service_target.dart';
import '../shared/feedback/show_velvet_snack.dart';
import '../shared/widgets/async_value_view.dart';
import '../shared/widgets/error_state.dart';
import '../shared/widgets/loading_skeleton.dart';
import '../shared/widgets/velvet_bottom_nav_bar.dart';
import '../l10n/app_localizations.dart';
import '../features/services/presentation/service_edit_screen.dart';
import '../features/services/presentation/service_setup_screen.dart';
import '../features/services/presentation/services_list_screen.dart';
import '../features/settings/domain/account_settings_extras.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/settings/presentation/sign_in_security_screen.dart';
import '../features/auth/domain/social_provider.dart';
import '../features/home/presentation/client_location_edit_screen.dart';
import '../features/home/presentation/client_personal_info_edit_screen.dart';
import '../features/home/presentation/client_settings_hub_screen.dart';
import '../features/favorites/presentation/favorites_screen.dart';
import '../features/free_hours/presentation/free_hours_screen.dart';
import '../features/moderation/presentation/blocked_clients_screen.dart';
import '../features/home/presentation/home_hub_screen.dart';
import '../features/passport/presentation/passport_screen.dart';
import '../features/wishlist/presentation/wishlist_screen.dart';
import '../features/rating/presentation/my_rating_screen.dart';
import '../features/salon/application/my_salons_notifier.dart';
import '../features/salon/application/salon_management_profile_notifier.dart';
import '../features/salon/application/salon_manage_capability.dart';
import '../features/salon/application/salon_staff_member_notifier.dart';
import '../features/salon/domain/salon.dart';
import '../features/salon/domain/salon_staff_member.dart';
import '../features/salon/presentation/admin_own_profile_screen.dart';
import '../features/salon/presentation/my_salons_screen.dart';
import '../features/salon/presentation/owner_own_profile_screen.dart';
import '../features/salon/presentation/staff_settings_screen.dart';
import '../features/salon/presentation/invite_staff_screen.dart';
import '../features/salon/presentation/move_admin_salon_screen.dart';
import '../features/salon/presentation/public_salon_profile_screen.dart';
import '../features/salon/presentation/register_salon_screen.dart';
import '../features/salon/presentation/salon_home_resolver_screen.dart';
import '../features/salon/presentation/salon_address_edit_screen.dart';
import '../features/salon/presentation/salon_management_profile_screen.dart';
import '../features/salon/presentation/salon_pending_invites_screen.dart';
import '../features/salon/presentation/salon_profile_edit_screen.dart';
import '../features/salon/presentation/salon_settings_screen.dart';
import '../features/salon/presentation/salon_shell_screen.dart';
import '../features/salon/domain/primary_salon.dart';
import '../features/salon/presentation/setup/salon_about_task_screen.dart';
import '../features/salon/presentation/setup/salon_photos_task_screen.dart';
import '../features/salon/presentation/setup/salon_setup_hub_screen.dart';
import '../features/salon/presentation/setup/salon_team_task_screen.dart';
import '../shared/widgets/salon_bottom_nav.dart'
    show kSalonBookingsNavTab, kSalonTeamNavTab;
import '../features/salon/presentation/salon_staff_profile_screen.dart';
import '../features/shell/presentation/client_shell.dart';
import '../features/notifications/presentation/notification_navigation.dart'
    show notificationUnavailableHandler;
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/support/presentation/contact_support_screen.dart';
import '../features/schedule/domain/schedule_scope.dart';
import '../features/schedule/presentation/master_schedule_screen.dart';
import '../features/schedule/presentation/schedule_editor_stubs.dart';
import '../features/schedule/presentation/weekly_template_editor_screen.dart';
import '../features/services/domain/category_slug.dart';
import '../features/services/application/owner_performed_services_provider.dart';
import '../features/services/domain/master_service.dart' show MasterService;
import '../features/services/presentation/service_by_id_notifier.dart';
import '../shared/formatters/api_date.dart';
import 'app_link_replay.dart';
import 'auth_redirect.dart';
import 'auth_refresh_notifier.dart';
import 'booking_reschedule_seed.dart';
import 'role_home.dart';
import 'route_names.dart';
import 'tab_root_page.dart';

part 'app_router.g.dart';

// ---------------------------------------------------------------------------
// Zero-duration transition helper (auth flow only)
// ---------------------------------------------------------------------------
//
// The default MaterialPage uses Android's OpenUpwardsPageTransitionsBuilder
// slide-and-fade — adding 300+ ms of compounded layout/animation cost between
// `context.push(...)` and the first paint of the destination. On the auth flow
// — splash, login, register, verification, home — every millisecond before
// the destination is interactive directly hurts the impression the user forms
// of the app. Switch those routes to a `CustomTransitionPage` with zero
// duration so the destination renders the instant the framework can build it.
// Secondary-only parallax tween (iOS-style: the revealed page eases ~1/3 screen
// to the LEFT as the route above slides in/out). `Animatable.chain` keeps the
// curve in the tween itself, so we drive it straight off `secondaryAnimation`
// with no `CurvedAnimation` object to dispose — no leaked ticker (see
// app_router_no_leaked_timer_test).
final Animatable<Offset> _instantPageSecondaryParallax = Tween<Offset>(
  begin: Offset.zero,
  end: const Offset(-1.0 / 3.0, 0),
).chain(CurveTween(curve: Curves.fastEaseInToSlowEaseOut));

// PRIMARY (forward/entry) transition stays INSTANT — `transitionDuration:
// Duration.zero` pins `animation` at 1.0, so the destination paints the instant
// the framework can build it (the invariant this helper exists for). We
// deliberately ignore `animation` here: the page's own entry has no motion.
//
// SECONDARY transition is now honoured: when a route is pushed ON TOP of this
// page (e.g. /search/results over the search tab root), `secondaryAnimation`
// drives a SlideTransition so the revealed page underneath parallaxes instead of
// sitting static / flashing through during the swipe-back of the page above. At
// rest (`secondaryAnimation` == 0) the offset is `Offset.zero`, so the page is
// untransformed and the instant-forward-paint is unchanged. No gesture detector
// is added (the page above owns its own swipe-back); this is purely the revealed
// page's reveal motion.
/// M517 — the shared contact-code step for [kind], built from the route's
/// [ContactVerifyArgs] `extra`. ALWAYS the same widget type: go_router
/// re-parses the stack on every redirect-key auth change (`authRouterKey`;
/// kept as defence in depth now that profile-only emissions no longer
/// refresh the router) and a restored push loses its
/// non-codec `extra`, so a placeholder (empty target) must rebuild the SAME
/// [ContactVerifyScreen] — whose State keeps the args it was opened with —
/// never swap the page for another screen. Opened with no target at all (a
/// deep link), the step sends the user back to where the target is entered.
Widget _contactVerifyFor(GoRouterState state, ContactVerifyKind kind) {
  final Object? extra = state.extra;
  return ContactVerifyScreen(
    args: extra is ContactVerifyArgs && extra.kind == kind
        ? extra
        : ContactVerifyArgs(kind: kind, target: ''),
  );
}

CustomTransitionPage<void> _instantPage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          SlideTransition(
            position: secondaryAnimation.drive(_instantPageSecondaryParallax),
            child: child,
          ),
    );

/// Phase 752 (D1) — `builder:` for a bottom-bar TAB ROOT. Builds the page
/// go_router's `builder:` would, as a [TabRootPage]: instant when reached by
/// `go` (the bar stands still), the theme's slide + swipe-back when pushed.
GoRouterPageBuilder _tabRoot(GoRouterWidgetBuilder builder) =>
    (BuildContext context, GoRouterState state) => _tabRootPage(
      state,
      Builder(builder: (BuildContext context) => builder(context, state)),
    );

TabRootPage<void> _tabRootPage(GoRouterState state, Widget child) =>
    TabRootPage<void>(
      key: state.pageKey,
      name: state.name ?? state.path,
      arguments: <String, String>{
        ...state.pathParameters,
        ...state.uri.queryParameters,
      },
      restorationId: state.pageKey.value,
      child: child,
    );

// ---------------------------------------------------------------------------
// CLIENT shell branch indices (locked — must match the [StatefulShellBranch]
// order in the [StatefulShellRoute.indexedStack] below). These are the single
// source of truth for "which tab is which index": the shell hops branches via
// `navigationShell.goBranch(<index>)`, the bottom nav fills the tile whose
// `index == navigationShell.currentIndex`, and in-page tiles that target a tab
// must hop the SAME index (never `context.push`, which stacks on the current
// branch and leaves the nav selection out of sync).
const int kClientHomeBranch = 0;
const int kClientFavoritesBranch = 1;
const int kClientSearchBranch = 2;
const int kClientBookingsBranch = 3;
const int kClientPassportBranch = 4;

/// One [GlobalKey] per CLIENT branch, indexed by the branch constants above.
///
/// Each key is handed to the matching `StatefulShellBranch(navigatorKey: ...)`
/// below, which pins it to that branch's inner [Navigator]. [ClientShell] reads
/// `.currentState` off the ACTIVE branch's key so the edge-swipe / system-back
/// [ShellBackDispatcher] can pop a pushed detail page (e.g. `/search/results`)
/// off that branch's OWN stack — returning to the PREVIOUS page — instead of
/// jumping to the Home tab. The platform back button already pops the branch
/// first (Flutter dispatches to the innermost Navigator); these keys let the
/// left-edge swipe, which is mounted OUTSIDE the branch navigators, do the same.
final List<GlobalKey<NavigatorState>> clientBranchNavigatorKeys =
    <GlobalKey<NavigatorState>>[
      GlobalKey<NavigatorState>(debugLabel: 'clientHomeBranch'),
      GlobalKey<NavigatorState>(debugLabel: 'clientFavoritesBranch'),
      GlobalKey<NavigatorState>(debugLabel: 'clientSearchBranch'),
      GlobalKey<NavigatorState>(debugLabel: 'clientBookingsBranch'),
      GlobalKey<NavigatorState>(debugLabel: 'clientPassportBranch'),
    ];

/// `true` when [error] is go_router's "no route matches this location"
/// exception — the one [GoException] `appRouter`'s `onException` sends home.
///
/// go_router 17 exposes no type or code for it, only the message raised by
/// `RouteConfiguration.findMatch` (`configuration.dart:360`); pinned by
/// `test/routing/router_not_found_test.dart`, which goes red if a go_router
/// upgrade rewords it.
@visibleForTesting
bool isNoRouteMatch(GoException error) =>
    error.message.startsWith('no routes for location');

@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final refresh = AuthRefreshNotifier(ref);
  ref.onDispose(refresh.dispose);

  // mobile-security LOW (2026-09-05) — the ONE resolved-session read every
  // role-only per-route guard below goes through.
  //
  // A bare `ref.read(authProvider).value` is NOT "the current session".
  // Riverpod's `copyWithPrevious` keeps a prior `AsyncData`'s value attached
  // to a LATER `AsyncError` / `AsyncLoading(retrying: true)`, so right after a
  // same-device account switch (user A logs out, user B logs in, no restart)
  // `.value` can still be user A for one frame while the state itself is not
  // `AsyncData`. A role gate reading that stale value decides with the WRONG
  // role — the exact inverse of its intent. [salonManageGuard] already applies
  // this rule to its `mySalonsProvider` read (see its own note); this is the
  // same rule for the session read, factored once instead of copied four
  // times.
  //
  // Returning `null` on an unresolved state makes these guards ADMIT rather
  // than bounce. That is the deliberate trade — bouncing on a stale role is a
  // wrong decision that a later re-evaluation cannot un-make, whereas an
  // admission is re-decided the moment the session settles, because
  // `refreshListenable` re-runs every redirect on each `authProvider`
  // redirect-key change (`authRouterKey`). But be precise about what backs
  // the admission, because the two unresolved states are NOT equivalent:
  //
  //   * `AsyncLoading` — [authRedirect] parks the visitor on `/splash` (or
  //     leaves them on an auth route) for the whole window, so nothing under
  //     these guards is actually rendered. Genuinely just a frame.
  //   * `AsyncError` CARRYING a stale `AsyncData(Authenticated)` — `isLoading`
  //     is false, so [authRedirect] skips the splash park, reads that stale
  //     `.value` at `auth_redirect.dart:221` (the `isAuthenticated` binding —
  //     `:172` there is now the head of its rationale comment, not the read)
  //     and ADMITS. This state persists until the next auth action, not for
  //     one frame, and [authRedirect] does NOT fence it. (That read is
  //     deliberately left lenient, but NOT for the reason once given here:
  //     hardening it is fail-CLOSED, not fail-open. It stays lenient because
  //     all four `AsyncError` producers retain a SAME-ACCOUNT previous value,
  //     so no cross-account stale-role read is constructible — see
  //     `auth_redirect.dart`'s own note, which enumerates them.)
  //
  // So for the routes these per-route guards cover — `/salons/mine`,
  // `/salons/home`, `/profile/admin`, `/masters/*`, `/booking/*` and
  // `/salons/:salonId` (note: `/salons/`, PLURAL — [authRedirect]'s prefix
  // gate is on the SINGULAR `/salon/`, and does not match any of these) —
  // there is no second client-side fence behind this one. During an
  // `AsyncError` window the surface is admitted, and what actually keeps
  // another account's data off it is BACKEND authorization on every request
  // the screen makes, not this redirect. Screens reached this way must
  // therefore not act on a stale session either: see
  // `salon_home_resolver_screen.dart`, which applies the same concrete-subtype
  // gate to its own session read for exactly this reason.
  // DO NOT add `&& !auth.isLoading` here, however much it looks like the
  // missing half of `authUserRoleSettledOrNull`'s gate (which grew exactly
  // that clause on 2026-09-15, because a SEAMLESS refresh —
  // `ref.invalidate(authProvider)` from a settled session — produces an
  // `AsyncData` still carrying the stale value with `isRefreshing == true`;
  // `riverpod-3.2.1/.../async_value.dart:789-796`). In a SELECTOR, `null`
  // means "no role" and tightening the gate fails CLOSED. Here it means the
  // opposite: every guard below reads `resolvedSession()` and returns `null`
  // — ADMIT, fall through to the global [authRedirect] — when it cannot see an
  // `Authenticated`. Returning `null` more often therefore makes every
  // per-route role guard MORE permissive, inverting the fix. The staleness the
  // selectors fence is harmless on this side: an admission is re-decided the
  // moment the session settles, because `refreshListenable` re-runs every
  // redirect on each `authProvider` redirect-key change (`authRouterKey`;
  // the trade-off spelled out immediately above). Leave this on the subtype
  // check alone.
  AuthSession? resolvedSession() {
    final AsyncValue<AuthSession> auth = ref.read(authProvider);
    return auth is AsyncData<AuthSession> ? auth.value : null;
  }

  // Per-route CLIENT gate for the public discovery surfaces that are NOT covered
  // by the prefix gates in [authRedirect] (they sit on /masters/* and /booking/*
  // rather than a client-shell branch). An authenticated non-CLIENT role that
  // reaches one of these is bounced to its own landing — INDEPENDENT_MASTER back
  // to /master/profile, every other role to the home shell. Unauthenticated
  // access is still handled by the global [authRedirect] (→ /login), which runs
  // alongside this route-level redirect.
  String? clientOnlyGuard(BuildContext context, GoRouterState state) {
    final session = resolvedSession();
    if (session is Authenticated && session.user.role != UserRole.client) {
      return roleHomePath(session.user.role);
    }
    return null;
  }

  /// M510 — the salon-scoped client scope for [salonId]. `?masterId=` narrows
  /// the salon endpoint to one master row (owner master mode, B507 D2; the
  /// card's master chips, CLI-74 / CLI-D12) and is honoured ONLY for a
  /// SALON_OWNER or SALON_ADMIN session and ONLY when it is a canonical UUID
  /// (it is put in the request query); anything else is ignored, so the card
  /// reads the whole-salon scope — the server stays the authority (M509 audit
  /// carry-over).
  /// Client-profile audit — the detail was pushed from a client card
  /// ([kBookingFromClientCardQuery]); its client strip pops back to it.
  bool openedFromClientCard(GoRouterState state) =>
      state.uri.queryParameters[kBookingFromClientCardQuery] == '1';

  /// M553 (BOOK-79, D1) — the walk-in client step's picker, bound to
  /// [scope]; `null` (no picker control) unless the settled role may pick
  /// ([canPickClients] — never SALON_MASTER). The sheet re-checks the role
  /// on open and the server enforces the scope (B550).
  Future<ClientPrefill?> Function(BuildContext)? walkInClientPicker(
    ClientListScope scope,
  ) {
    if (!canPickClients(authUserRoleSettledOrNull(ref.read(authProvider)))) {
      return null;
    }
    return (BuildContext context) =>
        showClientPickerSheet(context, scope: scope);
  }

  /// M543 (CLI-80, D2/D3/D6) — the client card's «Записати», pushing the
  /// staff walk-in at [location] with a typed in-memory [WalkInLaunch]
  /// `extra` (never a path / query / log). `null` (no button) unless the
  /// settled role may pick clients ([canPickClients] — never SALON_MASTER);
  /// the target route's own gate still decides. `context.push`, so closing
  /// the flow returns to the card.
  ///
  /// BOOK-80 / CLI-80 (user 2026-11-26) — with [servicesLocation] set and a
  /// COMPLETE prefill ([walkInGuestFromPrefill]) the client step is skipped:
  /// the service step is pushed directly with the minted [WalkInGuest]
  /// `extra` (which satisfies its redirect), so back returns to the card.
  /// `null` (the default) or an incomplete prefill → [location], as before.
  void Function(BuildContext, ClientPrefill)? cardBookLauncher(
    String location, {
    String? salonId,
    String? servicesLocation,
  }) {
    if (!canPickClients(authUserRoleSettledOrNull(ref.read(authProvider)))) {
      return null;
    }
    return (BuildContext context, ClientPrefill prefill) {
      final WalkInGuest? guest = servicesLocation == null
          ? null
          : walkInGuestFromPrefill(prefill);
      if (servicesLocation != null && guest != null) {
        context.pushOnce<void>(servicesLocation, extra: guest);
        return;
      }
      context.pushOnce<void>(
        location,
        extra: WalkInLaunch(prefill: prefill, salonId: salonId),
      );
    };
  }

  /// M543 D6 — the card launch's prefill from a route `extra`, type-checked
  /// (any other / absent extra → `null`, the empty form).
  ClientPrefill? walkInPrefillOf(GoRouterState state) => switch (state.extra) {
    final WalkInLaunch launch => launch.prefill,
    _ => null,
  };

  /// M543 D6 — `/salon/bookings/new`'s salon id: the legacy `String` extra
  /// or a [WalkInLaunch]'s `salonId`; `null` when absent or empty.
  String? salonBookingNewSalonIdOf(Object? extra) => switch (extra) {
    final String id when id.isNotEmpty => id,
    WalkInLaunch(salonId: final String id) when id.isNotEmpty => id,
    _ => null,
  };

  ClientListScope salonClientScope(GoRouterState state, String salonId) {
    final String? raw = state.uri.queryParameters[kClientCardMasterIdQuery];
    final session = ref.read(authProvider).value;
    final bool salonManagerSession =
        session is Authenticated &&
        (session.user.role == UserRole.salonOwner ||
            session.user.role == UserRole.salonAdmin);
    final String? masterId = (raw != null && isUuid(raw) && salonManagerSession)
        ? raw
        : null;
    return ClientListScope.salon(salonId: salonId, masterId: masterId);
  }

  // Phase 21.2 — per-route SALON_OWNER/SALON_ADMIN gate for the owner/admin
  // salon management surfaces (`/salons/:salonId/manage`,
  // `/salons/:salonId/manage/settings`). These sit under the SAME literal
  // `/salons/:salonId` segment [clientOnlyGuard] gates immediately above (the
  // CLIENT-facing public profile), not the `/salon/*` (singular) prefix
  // `auth_redirect.dart` gates for the Phase 250 staff-booking surfaces — so
  // neither existing gate covers this path and it needs its own, mirroring
  // [clientOnlyGuard]'s exact shape but for the inverse role set. An
  // unauthenticated visitor is left to the global [authRedirect] (→ /login).
  //
  // mobile-security MEDIUM follow-up (2026-08-27): role-only was not
  // ownership-bound — a SALON_ADMIN could open ANY salon's `:salonId`, not
  // just their own (not a privilege-escalation: only public salon data
  // renders here, and PATCH/DELETE are backend-gated — but a real UX/exposure
  // gap). `User.salonId` (from `UserProfileResponse.salonId`, mapped in
  // `UserMapper.fromProfileDto`) now lets SALON_ADMIN be checked for an EXACT
  // match against the route's `:salonId`.
  //
  // SALON_OWNER is bound to `mySalonsProvider` (Phase 21.1, `GET
  // /salons/mine`) below, mirroring the admin arm above but against a LIST
  // (an owner can own many salons, so no single session-wide `salonId` can
  // authorize them the way `User.salonId` does for an admin).
  String? salonManageGuard(BuildContext context, GoRouterState state) {
    final session = ref.read(authProvider).value;
    if (session is! Authenticated) return null;
    final UserRole role = session.user.role;
    if (role != UserRole.salonOwner && role != UserRole.salonAdmin) {
      return roleHomePath(role);
    }
    if (role == UserRole.salonAdmin) {
      final String? routeSalonId = state.pathParameters['salonId'];
      if (session.user.salonId != routeSalonId) {
        return roleHomePath(role);
      }
    }
    if (role == UserRole.salonOwner) {
      // `redirect:` is synchronous — NEVER await the network here. Bind
      // against `mySalonsProvider`'s ALREADY-RESOLVED value only:
      //   • resolved AND the route's salonId is not in the owner's list →
      //     redirect (this is the actual authorization check Phase 21.2 left
      //     as a TODO — `GET /salons/mine` now exists to answer it).
      //   • not resolved yet (e.g. a cold deep link that never visited the
      //     hub, so nothing has triggered `mySalonsProvider` before now) →
      //     ADMIT and let `SalonManagementProfileScreen` itself surface a
      //     404/error from the backend. Backend `@authz.canManageSalon` is
      //     the real security boundary regardless — this check is UX-only,
      //     same as the admin arm above.
      //
      // mobile-perf HIGH follow-up (2026-08-28) — `mySalonsProvider` is now
      // `@Riverpod(keepAlive: true)` (`my_salons_notifier.dart`), so this
      // `ref.read` genuinely reads an ALREADY-RESOLVED value on every
      // navigation after the first, instead of re-initializing (and
      // immediately auto-disposing) a fresh fetch on every hub→manage→
      // settings hop and every `authProvider` re-emission while parked
      // there. The "not resolved yet" branch below now fires at most ONCE
      // per session — a true cold deep link that never visited the hub —
      // and `SalonManagementProfileScreen` itself closes that residual
      // window once `mySalonsProvider` resolves (mobile-security LOW
      // follow-up, same date — see that screen's own doc for the bounce).
      //
      // mobile-security MEDIUM follow-up (2026-08-28) — a bare `.value` read
      // is NOT the same as "resolved". Riverpod's `copyWithPrevious` keeps
      // the previous `AsyncData`'s `.value` attached to a LATER `AsyncError`
      // / `AsyncLoading` (e.g. `AsyncLoading(retrying: true)` mid-retry), so
      // right after a cross-account login on the same device (owner A logs
      // out, owner B logs in, no app restart) `.value` can still be owner
      // A's list for one frame while the state itself is not `AsyncData`.
      // Trusting that stale `.value` would ADMIT a deep link to an ID that
      // only matched owner A's (no-longer-current) list — the inverse of
      // this guard's intent. Gate on the concrete `AsyncData` subtype so
      // only a GENUINELY resolved state is ever trusted; an error/loading
      // state — stale `.value` or not — falls through to the documented
      // "not resolved yet" ADMIT fallback below, same as a true cold deep
      // link.
      final String? routeSalonId = state.pathParameters['salonId'];
      final AsyncValue<List<Salon>> mySalonsState = ref.read(mySalonsProvider);
      final List<Salon>? salons = mySalonsState is AsyncData<List<Salon>>
          ? mySalonsState.value
          : null;
      if (salons != null &&
          !salons.any((Salon salon) => salon.id == routeSalonId)) {
        return roleHomePath(role);
      }
    }
    return null;
  }

  // mobile-security HIGH follow-up (2026-08-29) — owner-only gate for the
  // three Phase 21.10 edit-form routes (`/manage/settings/profile-edit`,
  // `/address-edit`, and the `/contacts-edit` redirect). The approved design is explicit
  // (`docs/signup-designs/SalonManagementDesign/lib/screens/
  // salon_settings_screen.dart:274`: "Owner-only: admins cannot edit salon
  // info.") and `salon_settings_screen.dart` already gates the three rows
  // that push these routes behind `isOwner` — but [salonManageGuard] itself
  // does not distinguish these routes from the admin-permitted ones
  // (`/manage`, `/manage/settings`, `/manage/invite`, `/manage/staff/
  // :memberId`, `/shell`): a SALON_ADMIN of the salon passes it cleanly via
  // deep link or back-stack and can reach a form that actually persists
  // (`PATCH /salons/{salonId}` is `@PreAuthorize("hasAnyRole('SALON_OWNER',
  // 'SALON_ADMIN') and ...")` backend-side).
  //
  // REUSE-FIRST: delegates to [salonManageGuard] FIRST — it already owns the
  // role check, the admin `User.salonId` binding, and the owner
  // `mySalonsProvider` ownership binding (including its documented
  // "unresolved -> ADMIT" cold-deep-link fallback). This wrapper only adds
  // the ADDITIONAL owner-only restriction these three routes need, rather
  // than re-implementing any of that.
  //
  // Fail-closed on the unresolved-ownership window: [salonManageGuard]'s own
  // SALON_OWNER arm deliberately ADMITS while `mySalonsProvider` has not
  // resolved yet (`salons == null` below) — a UX-only tradeoff acceptable for
  // `/manage`/`/manage/settings` because [SalonManagementProfileScreen]
  // itself self-heals via `_bounceIfNotOwned` once the list resolves, and the
  // backend is the real boundary regardless. These three routes are the
  // actual PATCH-triggering forms, so this guard does NOT inherit that
  // admit-while-unresolved tolerance: an owner whose `mySalonsProvider` has
  // not resolved yet is bounced the same as an unowned salon, until
  // ownership can be confirmed synchronously. A non-`Authenticated` session
  // reaching this point (should be unreachable — the top-level [authRedirect]
  // already requires a settled, authenticated session before any per-route
  // redirect runs) is likewise bounced to `/login` rather than silently
  // admitted.
  String? salonManageOwnerOnlyGuard(BuildContext context, GoRouterState state) {
    final String? baseRedirect = salonManageGuard(context, state);
    if (baseRedirect != null) return baseRedirect;

    final session = ref.read(authProvider).value;
    if (session is! Authenticated) {
      // Defensive fail-closed only — see doc above on why this should be
      // unreachable in practice.
      return RouteNames.login;
    }
    final UserRole role = session.user.role;
    if (role != UserRole.salonOwner) {
      // SALON_ADMIN already passed [salonManageGuard]'s ownership binding
      // above but these three forms are owner-only regardless.
      return roleHomePath(role);
    }

    final String? routeSalonId = state.pathParameters['salonId'];
    final AsyncValue<List<Salon>> mySalonsState = ref.read(mySalonsProvider);
    final List<Salon>? salons = mySalonsState is AsyncData<List<Salon>>
        ? mySalonsState.value
        : null;
    if (salons == null ||
        !salons.any((Salon salon) => salon.id == routeSalonId)) {
      return roleHomePath(role);
    }
    return null;
  }

  // Phase 21.1 — per-route SALON_OWNER-only gate for the My Salons Hub
  // (`/salons/mine`). Mirrors [clientOnlyGuard]'s exact shape but for a
  // single role: any other authenticated role — including SALON_ADMIN, who
  // always belongs to exactly one salon and has no use for this hub — is
  // bounced to its own landing. Unauthenticated access is left to the global
  // [authRedirect] (-> /login).
  String? mySalonsGuard(BuildContext context, GoRouterState state) {
    final session = resolvedSession();
    if (session is Authenticated && session.user.role != UserRole.salonOwner) {
      return roleHomePath(session.user.role);
    }
    return null;
  }

  // Phase 21.16 — per-route SALON_ADMIN-only gate for the admin's own
  // first-person profile (`/profile/admin`). The exact mirror of
  // [mySalonsGuard] one role over: any other authenticated role — including
  // SALON_OWNER, who has [RouteNames.ownerOwnProfile] instead — is bounced to
  // its own landing, and unauthenticated access is left to the global
  // [authRedirect] (-> /login).
  //
  // REUSE-FIRST was checked and does not apply: no shipped guard expresses
  // "SALON_ADMIN and nothing else". [salonManageGuard] admits BOTH salon roles
  // and, for an admin, binds `User.salonId` against a `:salonId` PATH PARAM —
  // which this route does not carry, so delegating to it would compare against
  // `null` and bounce every admin. [salonHomeGuard] admits both roles with no
  // binding at all, which would let a SALON_OWNER onto the admin profile.
  String? salonAdminOnlyGuard(BuildContext context, GoRouterState state) {
    final session = resolvedSession();
    if (session is Authenticated && session.user.role != UserRole.salonAdmin) {
      return roleHomePath(session.user.role);
    }
    return null;
  }

  // Phase 331 — per-route INDEPENDENT_MASTER-only gate for the walk-in
  // booking chain (`/master/bookings/new`, `/master/bookings/new/services`).
  // The exact mirror of [salonAdminOnlyGuard] / [mySalonsGuard] one role
  // over: any other authenticated role is bounced to its own landing, and
  // unauthenticated access is left to the global [authRedirect] (-> /login).
  //
  // WHY IT EXISTS EVEN THOUGH `/master/*` IS ALREADY FENCED: today
  // `auth_redirect.dart`'s `/master/*` prefix gate admits INDEPENDENT_MASTER
  // only, so this guard is a no-op — but the salon-staff track widens that
  // prefix to admit the read-only SALON_MASTER. At that moment the only thing
  // standing between a read-only master and the walk-in wizard would be the
  // ABSENCE of the add (+) button (`bookingCreationEnabled`, phase 329) — a
  // hidden control is not an authorization boundary, and this track exists to
  // forbid load-bearing client-side affordance gates. The backend already
  // 403s (`StaffBookingScopeResolver`), so the exposure ceiling was a
  // dead-end wizard rather than data loss; the gate still belongs in the
  // router, and it belongs here BEFORE the widening, not after.
  //
  // REUSE-FIRST was checked: no shipped guard expresses "INDEPENDENT_MASTER
  // and nothing else" — the existing prefix gate in `auth_redirect.dart` is
  // location-keyed, not a reusable per-route closure, and every guard in this
  // file admits a salon role set.
  String? independentMasterOnlyGuard(
    BuildContext context,
    GoRouterState state,
  ) {
    final session = resolvedSession();
    if (session is Authenticated &&
        session.user.role != UserRole.independentMaster) {
      return roleHomePath(session.user.role);
    }
    return null;
  }

  // Phase 21.8 — per-route role gate for the shared SALON_OWNER/SALON_ADMIN
  // landing (`/salons/home`, [SalonHomeResolverScreen]). A role-only sibling
  // of [mySalonsGuard] — admits BOTH salon roles (the resolver itself
  // branches on which one), bounces every other authenticated role to its
  // own landing. Unauthenticated access is left to the global [authRedirect]
  // (-> /login).
  String? salonHomeGuard(BuildContext context, GoRouterState state) {
    final session = resolvedSession();
    if (session is Authenticated &&
        session.user.role != UserRole.salonOwner &&
        session.user.role != UserRole.salonAdmin) {
      return roleHomePath(session.user.role);
    }
    return null;
  }

  final GoRouter router = GoRouter(
    initialLocation: RouteNames.splash,
    // Phase 410 (R.3 D7) — Sentry navigation breadcrumbs, only when crash
    // reporting is configured for this build; an empty list otherwise.
    observers: CrashReporting.navigatorObservers(),
    refreshListenable: refresh,
    // 2026-11-14 — the decision is [authRedirect]'s alone; the wrapper only
    // HOLDS an allow-listed App Link it defers to /splash or /login, for
    // [attachAppLinkReplay] to open once the session settles.
    redirect: (ctx, state) => holdAppLinkIfDeferred(
      ref.read(pendingAppLinkProvider),
      state.uri,
      authRedirect(ref.read(authProvider), state),
    ),
    // Phase 380 — branded not-found handling. Without a handler, a location
    // no route matches (`/owner/master/services//edit`: go_router's
    // `:serviceId` never matches an EMPTY segment; a stale or malformed deep
    // link) fell through to go_router's default, unbranded "Page Not Found"
    // page. A no-match now lands on the viewer's OWN home via the same
    // [roleHomePath] the auth gate forwards with; an unresolved session goes
    // to the splash, where [authRedirect] decides (login vs. home) once the
    // session settles.
    //
    // ONLY the no-match case redirects. Any other [GoException] (redirect
    // loop / limit, a throwing redirect) is logged and the current page is
    // kept: forwarding those to a home that may itself be in the loop would
    // re-raise the same exception forever.
    onException: (BuildContext context, GoRouterState state, GoRouter router) {
      final GoException? error = state.error;
      if (error == null || !isNoRouteMatch(error)) {
        // Type only — `state.uri` and the message both embed path ids.
        log(
          'router exception: ${error?.runtimeType}',
          name: 'routing',
          level: 1000,
        );
        return;
      }
      log('no route match — sent home', name: 'routing');
      final AuthSession? session = resolvedSession();
      router.go(
        session is Authenticated
            ? roleHomePath(session.user.role)
            : RouteNames.splash,
      );
    },
    routes: [
      GoRoute(
        path: RouteNames.splash,
        pageBuilder: (context, state) =>
            _instantPage(state, const SplashScreen()),
      ),
      GoRoute(
        path: RouteNames.login,
        pageBuilder: (context, state) =>
            _instantPage(state, const LoginScreen()),
      ),
      // Phase 2.20 — accept-invite deep link. The single-use token arrives as
      // the `token` query parameter from the emailed link. A missing/empty
      // token still loads the screen — the backend's 400/404 on validation
      // then renders the invalid-invite state via AsyncError.
      GoRoute(
        path: RouteNames.acceptInvite,
        pageBuilder: (context, state) {
          final token = state.uri.queryParameters['token'] ?? '';
          return _instantPage(state, AcceptInviteScreen(token: token));
        },
      ),
      // mobile-debugger fix (same latent bug as `/salons/:salonId` and
      // `/masters/:masterId`): pushed from the login screen's "Зареєструватись"
      // link via `context.push`, so it needs the theme's
      // CupertinoPageTransitionsBuilder-installed left-edge swipe-back gesture,
      // which only `builder:` (MaterialPage) honors — `pageBuilder: _instantPage`
      // silently suppressed it. `context.go(RouteNames.registerRole)` elsewhere
      // (back-links inside the register wizard) is unaffected by this — `.go`
      // replaces the stack regardless of page type.
      GoRoute(
        path: RouteNames.registerRole,
        builder: (context, state) => const RoleSelectionScreen(),
      ),
      // Phase 2.13 — forgot-password flow. Both routes render outside the
      // RegisterFlowShell and acquire the app-wide screenshot guard via the
      // ref-counted ScreenProtectionManager (email + reset token are PII).
      //
      // mobile-debugger fix (same latent bug as `/salons/:salonId` and
      // `/masters/:masterId`): pushed from the login screen's "Забули пароль?"
      // link via `context.push`, so it needs `builder:` (MaterialPage) for the
      // theme's CupertinoPageTransitionsBuilder to install the left-edge
      // swipe-back gesture — `pageBuilder: _instantPage` silently suppressed it.
      GoRoute(
        path: RouteNames.forgotPassword,
        builder: (context, state) => const ForgotPasswordRequestScreen(),
      ),
      // Beautica OTP task Phase B3 — generalized password-reset OTP screen,
      // unauthenticated (forgot-password) entry point. Pushed from
      // [ForgotPasswordRequestScreen] with the submitted email (a bare
      // `String`) in `extra`. A missing/empty extra still loads the screen
      // with an empty display email (masking degrades gracefully) rather
      // than crashing on a bad cast — mirrors the `/verification` route's
      // own missing-extra tolerance.
      //
      // M517 (AUTH-D18) — `extra` is the phone-or-email identifier as typed
      // (normalised); the screen never shows it (neutral copy).
      GoRoute(
        path: RouteNames.resetOtpVerification,
        builder: (context, state) {
          final identifier = (state.extra as String?) ?? '';
          return ResetOtpVerificationScreen(
            displayEmail: null,
            fromChangePassword: false,
            onRequestOtp: () => ref
                .read(authProvider.notifier)
                .requestPasswordReset(identifier),
            onVerify: (code) => ref
                .read(authProvider.notifier)
                .verifyPasswordResetOtp(identifier: identifier, code: code),
          );
        },
      ),
      // M517 (AUTH-D12) — the blocking add-phone step and its code step. Both
      // are admitted ONLY for a `mustAddPhone` session (auth_redirect.dart);
      // literal paths under a prefix with no dynamic sibling.
      GoRoute(
        path: RouteNames.addPhone,
        pageBuilder: (context, state) =>
            _instantPage(state, const AddPhoneScreen()),
      ),
      GoRoute(
        path: RouteNames.addPhoneVerify,
        builder: (context, state) =>
            _contactVerifyFor(state, ContactVerifyKind.phoneAdd),
      ),
      // M517 (AUTH-D13 / AUTH-D17) — every role's phone-change code step and
      // the «Email для сповіщень» entry + code step. Missing / foreign
      // `extra` (a deep link) falls back to the role home instead of a crash.
      GoRoute(
        path: RouteNames.phoneChangeVerify,
        builder: (context, state) =>
            _contactVerifyFor(state, ContactVerifyKind.phoneChange),
      ),
      GoRoute(
        path: RouteNames.notificationEmail,
        builder: (context, state) => const NotificationEmailScreen(),
      ),
      GoRoute(
        path: RouteNames.notificationEmailVerify,
        builder: (context, state) =>
            _contactVerifyFor(state, ContactVerifyKind.notificationEmail),
      ),
      // Beautica OTP task Phase B5 — the SAME generalized OTP screen,
      // authenticated (settings "change password") entry point. Pushed from
      // the account settings screen's "Змінити пароль" row — no extra needed,
      // the caller's identity comes from the authenticated session.
      // [displayEmail] is sourced from the already-loaded session user purely
      // for display; the backend resolves the authoritative identity from the
      // JWT for the request-otp call itself.
      GoRoute(
        path: RouteNames.settingsSignInMethods,
        builder: (context, state) {
          // M677 D11 — `?unlink=GOOGLE|APPLE` opens that provider's unlink
          // confirmation; an unknown value is ignored.
          final SocialProvider? unlink = SocialProvider.tryParse(
            state.uri.queryParameters[RouteNames.signInMethodsUnlinkParam],
          );
          return SignInSecurityScreen(unlinkProvider: unlink);
        },
      ),
      GoRoute(
        path: RouteNames.changePassword,
        builder: (context, state) {
          // M677 D3 — `?create=1` only changes the titles.
          final bool create =
              state.uri.queryParameters[RouteNames.changePasswordCreateParam] ==
              '1';
          final session = ref.read(authProvider).value;
          final User? user = session is Authenticated ? session.user : null;
          final email = user?.email ?? '';
          // M517 — the backend resolves the account from `identifier`
          // (email or phone); a phone-registered account has no email.
          // M690 (D9) — a VERIFIED phone wins for every account: the server
          // verifies the code through it whichever channel sent it.
          final String phone = user?.phoneNumber ?? '';
          final String identifier =
              user?.phoneVerified == true && phone.isNotEmpty
              ? phone
              : (email.isNotEmpty ? email : phone);
          // Copy only: an Apple-managed account gets the code by SMS.
          final bool noEmailCopy =
              email.isEmpty || user?.emailManagedBy == EmailManagedBy.apple;
          return ResetOtpVerificationScreen(
            displayEmail: noEmailCopy ? null : email,
            fromChangePassword: true,
            create: create,
            onRequestOtp: () =>
                ref.read(authProvider.notifier).requestChangePasswordOtp(),
            onVerify: (code) => ref
                .read(authProvider.notifier)
                .verifyPasswordResetOtp(identifier: identifier, code: code),
          );
        },
      ),
      // Beautica OTP task Phase B4 — the single-use reset ticket (minted by
      // `POST /auth/verify-password-reset-otp`) now arrives via in-app
      // navigation as a [ResetPasswordArgs] in `GoRouterState.extra`, NOT the
      // old `?token=` deep-link query parameter (there is no more emailed
      // link to deep-link from). A missing/invalid extra still loads the
      // screen with an empty ticket — the first submit then surfaces the
      // invalid-link state via the backend's generic 400, mirroring the old
      // missing-token tolerance.
      GoRoute(
        path: RouteNames.resetPassword,
        pageBuilder: (context, state) {
          final args = state.extra as ResetPasswordArgs?;
          return _instantPage(
            state,
            ResetPasswordScreen(
              resetTicket: args?.resetTicket ?? '',
              fromChangePassword: args?.fromChangePassword ?? false,
              create: args?.create ?? false,
            ),
          );
        },
      ),
      // Phase 2.16 — Wizard ShellRoute. The three /register* paths share
      // the RegisterFlowShell chrome (brand row + role chip + 4-pill
      // progress + glass card + back link); only the step screen inside
      // the glass card differs per route.
      ShellRoute(
        builder: (context, state, child) => RegisterFlowShell(child: child),
        routes: [
          GoRoute(
            path: RouteNames.register,
            // M515 — the code step returns here with the 409
            // PHONE_ALREADY_REGISTERED code as `extra` (never a query
            // param: no phone / code / ticket in a URL).
            pageBuilder: (context, state) => _instantPage(
              state,
              RegisterStep1Screen(
                initialSendError: state.extra is PhoneIdentityErrorCode
                    ? state.extra! as PhoneIdentityErrorCode
                    : null,
              ),
            ),
          ),
          GoRoute(
            path: RouteNames.registerCode,
            // M515 — SMS code for the phone (shared PhoneCodeStep).
            pageBuilder: (context, state) =>
                _instantPage(state, const RegisterCodeScreen()),
          ),
          GoRoute(
            path: RouteNames.registerPassword,
            // M515 — password + confirmation.
            pageBuilder: (context, state) =>
                _instantPage(state, const RegisterPasswordScreen()),
          ),
          GoRoute(
            path: RouteNames.registerStep2,
            // Phase 2.17 — real Step 2 (Profile) screen.
            pageBuilder: (context, state) =>
                _instantPage(state, const RegisterStep2Screen()),
          ),
          GoRoute(
            path: RouteNames.registerStep3,
            // Phase 2.19 — real Step 3 (Address / Locality) screen.
            pageBuilder: (context, state) =>
                _instantPage(state, const RegisterStep3Screen()),
          ),
        ],
      ),
      GoRoute(
        // Phase 2.19 MEDIUM-2 (PII screen-protection coverage; the finding's
        // FLAG_SECURE half was REVERSED on 2026-08-20 by product decision —
        // screenshots are allowed, see the header of
        // `lib/core/security/screen_protection.dart`. What the manager still
        // drives is the iOS app-switcher blur plus the shared reference count,
        // and the coverage argument below is unchanged for that):
        // /verification renders OUTSIDE the RegisterFlowShell, so it is NOT
        // covered by the shell's acquire. It instead acquires the
        // app-wide ScreenProtectionManager in VerificationScreen.initState and
        // releases it in dispose (the manager is internally !kDebugMode-guarded
        // and ref-counts a single native toggle). The three wizard steps
        // (role-selection self-acquires; /register, /register/step-2,
        // /register/step-3 are inside the shell) are covered by
        // RegisterFlowShell. Net effect: every PII-collecting auth route holds
        // the shared guard — no gap, no desync.
        //
        // mobile-debugger fix (same latent bug as `/salons/:salonId` and
        // `/masters/:masterId`): the login screen's EMAIL_NOT_VERIFIED banner
        // action reaches this route via `context.push`, so it needs `builder:`
        // (MaterialPage) for the theme's CupertinoPageTransitionsBuilder to
        // install the left-edge swipe-back gesture — `pageBuilder: _instantPage`
        // silently suppressed it. `context.go(RouteNames.verification, ...)`
        // from register step 3 is unaffected — `.go` replaces the whole stack
        // regardless of page type, so there is nothing below it to swipe back to
        // in that flow.
        path: RouteNames.verification,
        builder: (context, state) {
          final email = (state.extra as String?) ?? '';
          return VerificationScreen(email: email);
        },
      ),
      GoRoute(
        // Phase 2.12 — Registration Done screen. Renders the celebration
        // surface and owns the HIGH-1 contract: clearing the in-memory
        // registration draft on arrival via a post-frame callback in
        // [DoneScreen.initState].
        path: RouteNames.done,
        pageBuilder: (context, state) =>
            _instantPage(state, const DoneScreen()),
      ),
      GoRoute(
        path: RouteNames.home,
        pageBuilder: (context, state) =>
            _instantPage(state, const _Placeholder('home')),
      ),
      // Phase 13.1 — CLIENT 5-tab StatefulShellRoute. Each branch is an
      // independent navigator with its own stack, so hopping tabs via
      // `goBranch` (in [ClientShell._onTap]) never grows the parent nav stack
      // — the fix for the prior `context.push`-retains-shell growth note. The
      // five branches, in index order:
      //   0 — Головна  /home     (CLIENT post-login landing)
      //   1 — Улюблені /favorites
      //   2 — Пошук    /search   (the elevated center disc)
      //   3 — Записи   /bookings
      //   4 — BEAUTY PASSPORT /passport
      // CLIENT-only gating lives in [authRedirect] (the `/home`,`/favorites`,
      // `/search`,`/bookings`,`/passport` prefixes redirect any non-CLIENT
      // role to the home shell), mirroring the `/master/*` and `/services`
      // gates that fence INDEPENDENT_MASTER in. The MASTER shell keeps its own
      // standalone routes + 4-tile VelvetBottomNavBar (unchanged).
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            ClientShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            navigatorKey: clientBranchNavigatorKeys[kClientHomeBranch],
            routes: [
              // Phase 13.7 — real HomeHubScreen replaces the placeholder.
              GoRoute(
                path: RouteNames.clientHome,
                pageBuilder: (context, state) =>
                    _instantPage(state, const HomeHubScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: clientBranchNavigatorKeys[kClientFavoritesBranch],
            routes: [
              // Phase 111 — real FavoritesScreen replaces the placeholder.
              // Carries the placeholder's `client-branch-favorites` Key
              // forward (see `forbid_missing_client_branch_key.sh`).
              GoRoute(
                path: RouteNames.clientFavorites,
                pageBuilder: (context, state) =>
                    _instantPage(state, const FavoritesScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: clientBranchNavigatorKeys[kClientSearchBranch],
            routes: [
              // Phase 13.3 — real ClientSearchScreen replaces the placeholder.
              GoRoute(
                path: RouteNames.clientSearch,
                pageBuilder: (context, state) =>
                    _instantPage(state, const ClientSearchScreen()),
                routes: [
                  // /search/results — pushed from the Пошук CTA with the
                  // assembled SearchFilters in `extra`. Nested under the search
                  // branch so it pushes onto that branch's navigator (swipe-back
                  // returns to the still-populated filters). Phase 13.4 — real
                  // paged results list replaces the placeholder.
                  GoRoute(
                    path: 'results',
                    builder: (context, state) => SearchResultsScreen(
                      initialFilters: state.extra as SearchFilters?,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: clientBranchNavigatorKeys[kClientBookingsBranch],
            routes: [
              // Phase 14.3 — real MyBookingsScreen replaces the placeholder.
              GoRoute(
                path: RouteNames.clientBookings,
                pageBuilder: (context, state) =>
                    _instantPage(state, const MyBookingsScreen()),
                routes: [
                  // MO-8 [mobile-security MEDIUM, fixed] — the
                  // `visit/:appointmentId` GoRoute (and its nested `review`
                  // child) was REMOVED here; it backed the whole-visit detail
                  // screen's cancel, which had no UI entry point since MO-7
                  // deleted `VisitCard` but stayed reachable via an explicit
                  // component-targeted intent. Its backing screens
                  // (`VisitDetailScreen`/`AppointmentReviewScreen`) were
                  // themselves deleted once the "1 booking = 1 feedback"
                  // product decision closed off any whole-visit review
                  // journey — see the mobile-dev deletion-sweep commit that
                  // removed `visit_detail_screen.dart` /
                  // `appointment_review_screen.dart`. Re-adding a whole-visit
                  // entry point starts from scratch, not from those files.
                  // /bookings/:bookingId — «Деталі запису» (14.3/14.4),
                  // pushed onto this branch's own navigator (swipe-back
                  // returns to the still-scrolled list) from a BookingCard
                  // tap. `builder:` (not `pageBuilder: _instantPage`) so the
                  // default Material transition + swipe-back gesture apply,
                  // matching every other pushed-detail route in this file.
                  GoRoute(
                    path: ':bookingId',
                    builder: (context, state) => bookingIdGuarded(
                      state,
                      (id) => BookingDetailScreen(bookingId: id),
                    ),
                    routes: [
                      // Phase 14.6 — «Відгук про майстра» (leave-review),
                      // nested under the detail so it pushes onto the Записи
                      // branch's own navigator (swipe-back returns to the
                      // detail). Reached from the detail's `canReview` entry CTA
                      // AND as the backend 18.5 `reviewUrl` push deep-link
                      // target. CLIENT-only via the `/bookings` prefix gate in
                      // [authRedirect]. `builder:` (not `pageBuilder:
                      // _instantPage`) so the default Material transition +
                      // left-edge swipe-back apply, matching the detail route.
                      GoRoute(
                        path: 'review',
                        builder: (context, state) => bookingIdGuarded(
                          state,
                          (id) => LeaveReviewScreen(bookingId: id),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            navigatorKey: clientBranchNavigatorKeys[kClientPassportBranch],
            routes: [
              // Phase 13.8 — real PassportScreen replaces the placeholder.
              GoRoute(
                path: RouteNames.clientPassport,
                pageBuilder: (context, state) =>
                    _instantPage(state, const PassportScreen()),
                routes: [
                  // Phase 239 — /passport/wishlist, «Усі збережені». Pushed
                  // from the section's «Показати всі (N)» outline button.
                  // Nested under the passport branch so it lands on that
                  // branch's own navigator and swipe-back returns to the
                  // still-scrolled passport page.
                  //
                  // `builder:`, NOT `pageBuilder: _instantPage` — the default
                  // Material transition and the swipe-back gesture apply, which
                  // is what every other pushed-detail route in this file does.
                  // `_instantPage` is for branch ROOTS, where a transition
                  // would animate a tab switch.
                  GoRoute(
                    path: 'wishlist',
                    builder: (context, state) => const WishlistScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      // Phase 21.13 — `extra` is OPTIONAL: every existing caller pushes with
      // none at all, which resolves `state.extra` to `null` here and falls
      // through to `SettingsScreen`'s own all-`false`/`null` defaults,
      // rendering EXACTLY as before this phase. Only a caller that already
      // knows a salonId (salon «Налаштування» → «Акаунт», Phase 21.9) passes
      // an [AccountSettingsExtras].
      GoRoute(
        path: RouteNames.settings,
        builder: (context, state) {
          final Object? extra = state.extra;
          final AccountSettingsExtras? extras = extra is AccountSettingsExtras
              ? extra
              : null;
          return SettingsScreen(
            salonId: extras?.salonId,
            showDeleteSalon: extras?.showDeleteSalon ?? false,
          );
        },
      ),
      // Phase 414 — «Посилання для запису». Standalone literal leaf (the
      // `/settings` route above has no children). Role-gated in
      // `auth_redirect.dart` (INDEPENDENT_MASTER / SALON_OWNER / SALON_ADMIN
      // only); the screen itself also closes when the role is not allowed or
      // the links are gone (defence in depth).
      GoRoute(
        path: RouteNames.bookingLinks,
        builder: (context, state) => const BookingLinkScreen(),
      ),
      // Phase 426 — «Заблоковані клієнти». Standalone literal leaf, same
      // shape as booking links above. Role-gated in `auth_redirect.dart`
      // (INDEPENDENT_MASTER / SALON_OWNER / SALON_ADMIN only).
      GoRoute(
        path: RouteNames.blockedClients,
        builder: (context, state) => const BlockedClientsScreen(),
      ),
      // Support / contact-us («Напишіть нам»). Pushed from the settings hub's
      // "Допомога" row. MaterialPage (builder:) so the swipe-back gesture works.
      // Phase 361 — notification feed (placeholder until phase 363). Literal
      // top-level leaf, no role gate: the feed is per user.
      GoRoute(
        path: RouteNames.notifications,
        builder: (context, state) => const NotificationsScreen(),
        routes: [
          // Phase 364 — feed-scoped ALIASES of the CLIENT's `/bookings/:id`
          // and its `review` child. Those live inside the client
          // StatefulShellRoute, and pushing them from this root-level feed
          // appends a second shell copy (go_router asserts). Same screens, same
          // props, so Back returns to the feed. CLIENT-only: `authRedirect`
          // bounces other roles from `/notifications/bookings/**`.
          GoRoute(
            path: 'bookings/:bookingId',
            // Second guard layer (security L3): the same per-route CLIENT gate
            // as `/masters/:masterId`, independent of the `authRedirect` prefix.
            redirect: clientOnlyGuard,
            builder: (context, state) => bookingIdGuarded(
              state,
              (id) => BookingDetailScreen(
                bookingId: id,
                leaveReviewRouteBuilder: RouteNames.notificationBookingReview,
                onUnavailable: notificationUnavailableHandler(context, state),
              ),
            ),
            routes: [
              GoRoute(
                path: 'review',
                redirect: clientOnlyGuard,
                builder: (context, state) => bookingIdGuarded(
                  state,
                  (id) => LeaveReviewScreen(bookingId: id),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: RouteNames.contactSupport,
        builder: (context, state) => const ContactSupportScreen(),
      ),
      // Phase 13.7 (revised) — CLIENT's aggregate rating screen.
      // Backend GET /clients/me/rating is not yet shipped; the screen shows the
      // empty state. Client comments are never shown (two-sided ratings only).
      GoRoute(
        path: RouteNames.myRating,
        builder: (context, state) => const MyRatingScreen(),
      ),
      // Phase 13.5 — Public master profile (CLIENT-facing, read-only). A
      // top-level route (full-screen, over the client bottom nav) pushed from
      // the search-results / favourites master cards. CLIENT-guarded: an
      // INDEPENDENT_MASTER that lands here is redirected to /master/profile; any
      // other non-CLIENT role to its own home. Registered with exported:false so
      // it is reachable only by an in-app push, never an external deep link.
      GoRoute(
        path: '/masters/:masterId',
        redirect: clientOnlyGuard,
        // MaterialPage (builder:), NOT `pageBuilder: _instantPage` — same
        // mobile-debugger fix as `/salons/:salonId` immediately below (see
        // that route's comment for the full investigation). This route was
        // the sibling instance of the identical defect, deferred at the time
        // of the salon fix; this is that follow-up.
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['masterId'],
          (ids) => PublicMasterProfileScreen(
            masterId: ids[0],
            // MAS-39 — booking-context entry hides the book CTA; every other
            // entry (no query) renders exactly as before.
            hideBookCta:
                state.uri.queryParameters[kMasterProfileFromBookingQuery] ==
                '1',
          ),
        ),
      ),
      // Phase 4.x — Public master reviews (CLIENT-facing, read-only). Kept
      // (D7); since MAS-39 no in-app surface pushes it (the booking-card
      // master taps open `/masters/:masterId?fromBooking=1` instead, and the
      // public master profile renders reviews inline in its «Відгуки» tab). Same lifecycle/guard as
      // `/masters/:masterId` above — CLIENT-guarded, in-app-push-only. This
      // route carries the target masterId as a path param — distinct from
      // the deleted param-less own-master reviews route (D11), which always
      // resolved the AUTHENTICATED master's own reviews — so
      // `PublicMasterReviewsScreen` queries the correct master's reviews.
      GoRoute(
        path: '/masters/:masterId/reviews',
        redirect: clientOnlyGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'masterId',
        ], (ids) => PublicMasterReviewsScreen(masterId: ids[0])),
      ),
      // Phase 13.6 — Public salon profile (CLIENT-facing, read-only). Same
      // lifecycle/guard as `/masters/:masterId` above: a top-level route
      // pushed from the search-results / favourites salon cards, CLIENT-
      // guarded, in-app-push-only (exported:false — never an external deep
      // link).
      //
      // MaterialPage (builder:), NOT `pageBuilder: _instantPage` (mobile-debugger
      // fix — left-edge swipe-back was dead on this route). `_instantPage` builds
      // a `CustomTransitionPage`, and go_router's `_CustomTransitionPageRoute`
      // overrides `buildTransitions` with the page's own `transitionsBuilder`
      // (go_router's `custom_transition_page.dart`), which completely bypasses
      // `Theme.of(context).pageTransitionsTheme` — the `CupertinoPageTransitionsBuilder`
      // wired for every platform in `app_theme.dart` that installs Flutter's
      // `_CupertinoBackGestureDetector` (the widget actually responsible for the
      // full-width, drag-to-dismiss swipe-back gesture used everywhere else in
      // this app; see the `builder:` routes below). With `_instantPage`, the ONLY
      // thing that ever popped this route on a left-edge swipe was Android's own
      // `systemGestureInsets` edge interception (Q+ gesture nav) — a narrow ~24dp
      // OS-reserved strip at the *true* screen edge (confirmed empirically: a
      // swipe starting past that strip does nothing on this route, with or
      // without this fix's sibling `/masters/:masterId` above, which carried the
      // exact same defect but was easier to hit by accident because its content
      // sits behind `ProfileScaffold`'s `SafeArea` + `Padding(horizontal: lg)`,
      // which visually cues the true edge; `PublicSalonProfileScreen`'s
      // edge-to-edge `SalonCover` has no such margin, so a natural swipe
      // habitually starts a few dp further in — just past that OS strip — and
      // is silently swallowed). Switching to `builder:` matches the
      // established, precedented pattern already used by every other "needs
      // swipe-back" route in this file (`SettingsHubScreen`,
      // `ServicesListScreen`, etc. below) and gives this route the same
      // full-width gesture instead of relying on the OS's unreliable,
      // content-agnostic edge sliver. `/masters/:masterId` above received the
      // identical `builder:` treatment in a follow-up fix — see its own route
      // registration comment above for details.
      // Phase 21.1 — My Salons Hub, the SALON_OWNER's landing. STANDALONE
      // top-level route registered as a LITERAL path segment ('/salons/mine')
      // DECLARED BEFORE the dynamic '/salons/:salonId' route immediately
      // below — go_router resolves literal-vs-dynamic purely by declaration
      // order, so this ordering is the ONLY thing preventing 'mine' from
      // being swallowed as a `:salonId` value (see `RouteNames.mySalons`'s
      // own doc). Not nested under '/salons/:salonId' for the same "an
      // ancestor route's own redirect always runs" reason [RouteNames
      // .salonManage] documents two routes down.
      GoRoute(
        path: RouteNames.mySalons,
        redirect: mySalonsGuard,
        builder: (context, state) => const MySalonsScreen(),
      ),
      // Phase 21.8 — the shared SALON_OWNER/SALON_ADMIN landing
      // (`roleHomePath`). A SECOND literal under the `/salons/` prefix,
      // registered BEFORE the dynamic `/salons/:salonId` route immediately
      // below for the identical "declaration order, not specificity" reason
      // [RouteNames.mySalons] documents — otherwise `/salons/home` resolves
      // to the public-profile route with `salonId == 'home'`.
      GoRoute(
        path: RouteNames.salonHome,
        redirect: salonHomeGuard,
        builder: (context, state) => const SalonHomeResolverScreen(),
      ),
      // Phase 21.3 — the «+ Додати салон» form ([RouteNames.registerSalon]).
      // A THIRD literal under the `/salons/` prefix, registered BEFORE the
      // dynamic `/salons/:salonId` route immediately below for the identical
      // "declaration order, not specificity" reason [RouteNames.mySalons] /
      // [RouteNames.salonHome] document — otherwise `/salons/register` would
      // resolve to the public-profile route with `salonId == 'register'`.
      // Reuses [mySalonsGuard] VERBATIM — identical SALON_OWNER-only
      // semantics, so no second guard closure was written.
      GoRoute(
        path: RouteNames.registerSalon,
        redirect: mySalonsGuard,
        builder: (context, state) => const RegisterSalonScreen(),
      ),
      // Phase 21.14 — the owner's own first-person profile
      // ([RouteNames.ownerOwnProfile]), pushed STAND-ALONE (`embedded: false`
      // → keeps a back chevron). The SAME screen is hosted as the owner
      // shell's «Профіль» tab with `embedded: true`, but that is an
      // `IndexedStack` slot built directly by `SalonShellScreen`, not a nested
      // route — so this registration is the stand-alone (non-embedded) entry.
      //
      // `/profile` is a fresh top-level prefix with no dynamic sibling, so
      // unlike the three `/salons/` literals above there is no
      // literal-vs-dynamic shadowing to order around here. A future
      // `/profile/:id` would have to be declared AFTER this route.
      //
      // Reuses [mySalonsGuard] VERBATIM — identical SALON_OWNER-only
      // semantics, so no second guard closure was written.
      //
      // DOUBLE MOUNT (mobile-perf LOW, 2026-08-31) — pushed from INSIDE the
      // shell this mounts a second `OwnerOwnProfileScreen` alongside the
      // retained `IndexedStack` slot-2 instance (that stack never disposes a
      // visited child). That is now BALANCED BY CONSTRUCTION rather than by
      // luck, which is why the route is kept rather than deleted:
      //   • screen protection is REF-COUNTED and each instance holds exactly
      //     one reference while it is visible, releasing it on its own
      //     visibility flip or dispose (`OwnerOwnProfileScreen.visible`), so
      //     count 2 → 1 on pop is correct, not a leak;
      //   • the shell's instance has already spent its one-shot entrance and
      //     is `TickerMode`-muted by go_router while covered, so its
      //     `AnimationController` costs nothing;
      //   • both instances watch the SAME keepAlive `ownerOwnProfileProvider`,
      //     so the second subscription issues no extra request.
      // Gated by [mySalonsGuard]. One in-app linker today: the salon
      // roster's self-row fork (`salon_management_profile_screen.dart`'s
      // `_openStaffMember`) pushes here for the viewer's own row.
      GoRoute(
        path: RouteNames.ownerOwnProfile,
        redirect: mySalonsGuard,
        builder: (context, state) => const OwnerOwnProfileScreen(),
      ),
      // Phase 21.16 — the admin's own first-person profile
      // ([RouteNames.adminOwnProfile]), pushed STAND-ALONE (`embedded: false`
      // → keeps a back chevron). The SAME screen is hosted as the admin
      // shell's «Профіль» tab with `embedded: true`, but that is an
      // `IndexedStack` slot built directly by `SalonShellScreen`, not a nested
      // route — so this registration is the stand-alone (non-embedded) entry.
      //
      // A sibling literal of `/profile/owner` directly above: two literals at
      // the same segment, so neither shadows the other and their relative
      // order is irrelevant. A future `/profile/:id` would have to be declared
      // after BOTH.
      //
      // No `onSalonTap` is passed here: the affiliation card's destination is
      // a nav move inside the shell, which a stand-alone push has none of, so
      // the card renders inert — which is also exactly what the approved
      // preview draws (see `AdminOwnProfileScreen.onSalonTap`).
      //
      // Gated by [salonAdminOnlyGuard]. One in-app linker today: the salon
      // roster's self-row fork (`salon_management_profile_screen.dart`'s
      // `_openStaffMember`) pushes here for the viewer's own row.
      GoRoute(
        path: RouteNames.adminOwnProfile,
        redirect: salonAdminOnlyGuard,
        builder: (context, state) => const AdminOwnProfileScreen(),
      ),
      // DEBUG-chain fix (2026-09-26) — the SALON_ADMIN own-profile settings
      // hub. REUSE-FIRST: the SAME [SettingsHubScreen] widget
      // `RouteNames.masterMenu`/`RouteNames.salonMasterSettings` render, via
      // its additive `showLocation`/`fallbackHomeRoute` params — see that
      // widget's own class doc. «Акаунт» still pushes [RouteNames.settings]
      // unchanged, where «Видалити акаунт» stays at the bottom exactly as
      // before this fix.
      //
      // Phase 356 — «Особисті дані» is routed to the admin edit leaf below
      // via `personalInfoRoute`. M679: the hub has no «Контакти» row any more
      // (phone + email live in «Вхід і безпека»).
      GoRoute(
        path: RouteNames.adminSettings,
        redirect: salonAdminOnlyGuard,
        builder: (context, state) => const SettingsHubScreen(
          showLocation: false,
          personalInfoRoute: RouteNames.adminEditPersonal,
          fallbackHomeRoute: RouteNames.adminOwnProfile,
          // No `showBookingLinks` — SALON_ADMIN reaches «Посилання для
          // запису» from salon «Налаштування» only (user decision
          // 2026-10-29).
        ),
      ),
      // Phase 356 — «Особисті дані» edit for a SALON_ADMIN. REUSES
      // [ClientPersonalInfoEditScreen] VERBATIM via its additive `doneRoute`
      // and `backFallbackRoute` params (saving lands on the admin's own
      // profile, M685 U2; a lone back falls to the admin hub). See
      // `RouteNames.adminEditPersonal`'s own doc for why this is a new top-level sibling rather than a reuse of
      // `RouteNames.clientEditPersonal` (the `/client/*` role gate in
      // `auth_redirect.dart` would bounce a SALON_ADMIN off it).
      GoRoute(
        path: RouteNames.adminEditPersonal,
        redirect: salonAdminOnlyGuard,
        builder: (context, state) => const ClientPersonalInfoEditScreen(
          doneRoute: RouteNames.adminOwnProfile,
          backFallbackRoute: RouteNames.adminSettings,
        ),
      ),
      // Phase 137 (21.15) — the SALON_OWNER own settings hub. REUSES
      // [SettingsHubScreen] VERBATIM in a third configuration (additive
      // `showLocation: false`; the owner is always a master, so no toggle). Gated by [mySalonsGuard] (SALON_OWNER only).
      GoRoute(
        path: RouteNames.ownerSettings,
        redirect: mySalonsGuard,
        builder: (context, state) => const SettingsHubScreen(
          showLocation: false,
          personalInfoRoute: RouteNames.ownerEditPersonal,
          fallbackHomeRoute: RouteNames.ownerMasterProfile,
          // No `showBookingLinks` — SALON_OWNER reaches «Посилання для
          // запису» from salon «Налаштування» only (user decision
          // 2026-10-29).
        ),
      ),
      // Phase 367 / 399 — «Особисті дані» for a SALON_OWNER. REUSES
      // [PersonalInfoEditScreen] (name + label + bio + avatar) via its
      // additive `doneRoute` / `backFallbackRoute`; saving returns to the
      // owner's master-mode profile (Phase 137 — the hub is reached from
      // master mode). See `RouteNames.ownerEditPersonal`'s own doc.
      GoRoute(
        path: RouteNames.ownerEditPersonal,
        redirect: mySalonsGuard,
        builder: (context, state) => const PersonalInfoEditScreen(
          doneRoute: RouteNames.ownerMasterProfile,
          backFallbackRoute: RouteNames.ownerSettings,
          // Phase 686 (D10, reverses M679 R-b for the owner): the owner has no
          // personal Instagram; the salon's is edited on «Про салон».
          showInstagram: false,
        ),
      ),
      // M679 (D1) — the old SALON_ADMIN «Контакти» leaf is a redirect to
      // «Вхід і безпека» for one release (saved back stacks, notification
      // payloads). The route-level [salonAdminOnlyGuard] runs first and sends a
      // non-admin to its role home; a signed-out user is still sent to /login
      // by `authRedirect`.
      GoRoute(
        path: RouteNames.adminEditContacts,
        redirect: (context, state) =>
            salonAdminOnlyGuard(context, state) ??
            RouteNames.settingsSignInMethods,
      ),
      GoRoute(
        path: '/salons/:salonId',
        redirect: clientOnlyGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => PublicSalonProfileScreen(salonId: ids[0])),
      ),
      // Phase 21.2 — owner/admin editable salon profile + its settings page.
      //
      // Registered as STANDALONE top-level routes, NOT nested under
      // `/salons/:salonId` above, even though the path literally extends it.
      // go_router's redirect resolution walks the WHOLE match list and runs
      // every ancestor route's own `redirect` (see `RouteConfiguration
      // ._processRouteLevelRedirects` → `visitRouteMatches`), not just the
      // leaf's — nesting here would mean `/salons/:salonId`'s own
      // `clientOnlyGuard` ALSO ran on every `.../manage` navigation and
      // bounced every owner/admin away before `salonManageGuard` below ever
      // got a chance to run. Mirrors [RouteNames.salonStaffBookingNew]'s own
      // "no shell to nest under" precedent, just for a different reason (a
      // conflicting ANCESTOR guard, not a missing one).
      // NOTE: the path below is a literal `:salonId` GoRouter placeholder,
      // NOT built via `RouteNames.salonManage(...)` — that helper
      // URL-encodes its argument (`Uri.encodeComponent`), which would mangle
      // the literal colon into `%3A` and break route matching. Mirrors how
      // `/salons/:salonId` immediately above is registered as a raw literal
      // for the same reason.
      GoRoute(
        path: '/salons/:salonId/manage',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => SalonManagementProfileScreen(salonId: ids[0])),
      ),
      GoRoute(
        path: '/salons/:salonId/manage/settings',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => SalonSettingsScreen(salonId: ids[0])),
      ),
      // Phase 21.4 — invite an admin/master to this salon. Literal `/invite`
      // leaf below the ALREADY-RESOLVED `:salonId` capture, so no
      // literal-vs-dynamic shadowing applies (that concern is limited to a
      // literal declared after a dynamic SIBLING at the SAME segment, e.g.
      // /salons/mine vs /salons/:salonId). STANDALONE top-level route for
      // the same "an ancestor's own redirect always runs" reason /manage and
      // /manage/settings document — nesting under /salons/:salonId would let
      // clientOnlyGuard bounce every owner/admin first. Reuses
      // salonManageGuard VERBATIM: it already binds SALON_OWNER (against
      // mySalonsProvider) and SALON_ADMIN (against User.salonId).
      GoRoute(
        path: '/salons/:salonId/manage/invite',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => InviteStaffScreen(salonId: ids[0])),
      ),
      // Phase 21.11 — «Надіслані запрошення», the sent-but-unaccepted staff
      // invitations. Reuses [salonManageGuard] VERBATIM (owner + admin, each
      // bound to their own salon) rather than
      // [salonManageOwnerOnlyGuard]: this surface is admin-permitted by
      // design — the Phase 21.9 settings hub renders its entry row OUTSIDE
      // the owner-only block, and backend 23.1's
      // `GET/DELETE /salons/{salonId}/invites/...` pair is itself owner+admin
      // scoped. The owner-only guard exists for the three Phase 21.10 salon
      // EDIT forms ("admins cannot edit salon info"), which this is not.
      // STANDALONE top-level route for the same "an ancestor's own redirect
      // always runs" reason `/manage` and `/manage/invite` document — nesting
      // under `/salons/:salonId` would let `clientOnlyGuard` bounce every
      // owner/admin first.
      GoRoute(
        path: '/salons/:salonId/pending-invites',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => SalonPendingInvitesScreen(salonId: ids[0])),
      ),
      // Phase 21.5 — staff member (master OR admin) management profile.
      // STANDALONE for the same reason as `/manage/invite` directly above:
      // go_router runs every ancestor's redirect, so nesting under
      // `/salons/:salonId` would let clientOnlyGuard bounce owners/admins
      // first.
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
          'memberId',
        ], (ids) => SalonStaffProfileScreen(salonId: ids[0], memberId: ids[1])),
      ),
      // Phase 21.6 — the admin-settings page and its rotate-destination
      // picker. Two literal leaves (`/settings`, `/move`) below the
      // ALREADY-RESOLVED `:salonId`/`:memberId` captures, so declaration
      // order among them carries no shadowing risk (that concern applies
      // only to a literal declared after a dynamic SIBLING at the SAME
      // segment, e.g. `/salons/mine` vs `/salons/:salonId`). STANDALONE
      // top-level routes for the same "an ancestor's own redirect always
      // runs" reason `/manage/staff/:memberId` directly above documents.
      //
      // Gated by `salonManageGuard`, NOT `salonManageOwnerOnlyGuard`: all
      // three backend endpoints these screens call
      // (`DELETE|PATCH /salons/{salonId}/admins/{userId}` and
      // `GET /salons/{salonId}/sibling-salons`) are
      // `hasAnyRole('SALON_OWNER','SALON_ADMIN') and @authz.canManageSalon`
      // — an assigned admin may manage a fellow admin. The owner-only guard
      // exists for the Phase 21.10 salon EDIT forms, which these are not.
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/settings',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
          'memberId',
        ], (ids) => StaffSettingsScreen(salonId: ids[0], memberId: ids[1])),
      ),
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/move',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
          'memberId',
        ], (ids) => MoveAdminSalonScreen(salonId: ids[0], memberId: ids[1])),
      ),
      // Phase 312 (D9) — a chosen master's «Графік роботи», reached from the
      // `SettingsRow` D3 adds to [SalonStaffProfileScreen]. Renders the SAME
      // [MasterScheduleScreen] widget the INDEPENDENT_MASTER's own `/schedule`
      // does (D1 — byte-identical), pointed at a `ScheduleScope.salonMaster`
      // instead of "me". Literal `/schedule` leaf below the ALREADY-RESOLVED
      // `:salonId`/`:memberId` captures, STANDALONE top-level route, gated by
      // `salonManageGuard` VERBATIM — same reasoning as every sibling route
      // in this subtree (`/settings`, `/move`, directly above).
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/schedule',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['salonId', 'memberId'],
          (ids) => _SalonMasterScheduleRoute(
            salonId: ids[0],
            memberId: ids[1],
            extra: state.extra,
          ),
        ),
      ),
      // Phase 610 — «Вільні години» of that master: the share icon on the page
      // above pushes here. Same guard, same scope resolution
      // ([_SalonMasterScheduleRoute]); a literal leaf below resolved captures.
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/schedule/free-hours',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['salonId', 'memberId'],
          (ids) => _SalonMasterScheduleRoute(
            salonId: ids[0],
            memberId: ids[1],
            extra: state.extra,
            screenBuilder: (ScheduleScope scope) => FreeHoursScreen(
              scope: scope,
              backRoute: RouteNames.salonManageStaffSchedule(ids[0], ids[1]),
            ),
          ),
        ),
      ),
      // Phase 312 (D9) — the PARAMETERISED weekly-template editor.
      // `MasterScheduleScreen._openTemplateEditor` pushes here (never the
      // root `/schedule/weekly`, hard-wired to "me") whenever its resolved
      // scope is a `ScheduleScope.salonMaster` — WITHOUT this route
      // «Редагувати» would land an admin on the root editor and either 403 or
      // silently drive the WRONG masterId. Always pushed with `extra:`
      // carrying the already-resolved [ScheduleScope]; a request with no
      // `extra` (a genuine cold deep link straight to this leaf — never the
      // normal tap path, which always goes through the `/schedule` entry
      // route above first) redirects back to that entry route rather than
      // guessing a scope.
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/weekly',
        redirect: (context, state) {
          final String? baseRedirect = salonManageGuard(context, state);
          if (baseRedirect != null) return baseRedirect;
          if (state.extra is! ScheduleScope) {
            return RouteNames.salonManageStaffSchedule(
              state.pathParameters['salonId'] ?? '',
              state.pathParameters['memberId'] ?? '',
            );
          }
          return null;
        },
        builder: (context, state) => WeeklyTemplateEditorScreen(
          scope: state.extra as ScheduleScope,
          // Phase 669 (D8) — opened by the SALON_OWNER setup hub: a save pops
          // `true` back to it. Absent → `false` → today's behaviour.
          fromSetup: RouteNames.isFromSetup(state.uri),
          lead: RouteNames.isFromSetup(state.uri)
              ? AppLocalizations.of(context).salonSetupHubScheduleLead
              : null,
        ),
      ),
      // Phase 312 (D9) — registered for symmetry with the root
      // `/schedule/day` immediately below in this file: auth-guarded, but
      // NOT a live UI destination — [DayHoursSheet] is a direct modal for
      // either scope shape, never routed. Kept dead-but-registered exactly
      // like its root counterpart.
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/day',
        redirect: salonManageGuard,
        pageBuilder: (context, state) =>
            _instantPage(state, const PerDateOverrideStubScreen()),
      ),
      // Phase 312 (D9) — registered for symmetry with the root
      // `/schedule/copy` immediately below in this file: auth-guarded, but
      // NOT a live UI destination — [ApplyScheduleSheet] is a direct modal
      // for either scope shape, never routed. Same `extra`-required /
      // redirect-to-entry-route shape as the `/weekly` leaf above.
      GoRoute(
        path: '/salons/:salonId/manage/staff/:memberId/copy',
        redirect: (context, state) {
          final String? baseRedirect = salonManageGuard(context, state);
          if (baseRedirect != null) return baseRedirect;
          if (state.extra is! ScheduleScope) {
            return RouteNames.salonManageStaffSchedule(
              state.pathParameters['salonId'] ?? '',
              state.pathParameters['memberId'] ?? '',
            );
          }
          return null;
        },
        pageBuilder: (context, state) => _instantPage(
          state,
          WeeklyTemplateEditorScreen(scope: state.extra as ScheduleScope),
        ),
      ),
      // Phase 317 — a chosen MASTER's «Послуги», «Додати послуги» and
      // «Редагувати послугу». All three render the SAME screen classes the
      // INDEPENDENT_MASTER's own `/services`, `/services/setup` and
      // `/services/:id/edit` do (D5 — zero new pixels), pointed at a
      // `SalonMasterTarget` instead of "me".
      //
      // WHY A ShellRoute. It follows EXISTING precedent in this file rather
      // than introducing a new structure: the register wizard is a `ShellRoute`
      // (`:616`) and the CLIENT 5-tab shell is a
      // `StatefulShellRoute.indexedStack` (`:699`). (An earlier revision of
      // this comment claimed the file "otherwise has none" — factually wrong,
      // corrected by the phase 317 audit.) What IS the file's convention is
      // flat, standalone TOP-LEVEL `GoRoute`s for the `/salons/:salonId/manage`
      // family (`:1102`, `:1115`), and that convention is preserved below.
      //
      // D2 requires ONE `ProviderScope` shared by all three leaves: a delete on
      // the edit screen fires `invalidateMasterServiceCatalogues(ref)`, and if
      // each leaf had its own scope that invalidation would land in the edit
      // scope while the list — a `keepAlive` provider in a DIFFERENT scope —
      // kept serving the deleted row. A parent `GoRoute`'s builder cannot
      // supply that scope: go_router contributes each matched route as a
      // SIBLING `Page` in the same Navigator, so a parent builder is never an
      // ancestor of its children. `ShellRoute` is the only construct whose
      // builder genuinely wraps the child Navigator.
      //
      // The flat-guard convention is preserved despite the nesting: each leaf
      // keeps its OWN full path and its OWN `redirect: salonManageGuard`, and
      // the `ShellRoute` itself declares no redirect. (`ShellRoute` has no
      // `path`, so it contributes no ancestor guard to bypass — the reason the
      // `/salons/:salonId` nesting ban at `:1102`/`:1115` does not apply.)
      //
      // MEASURED (2026-09-10): the `ShellRoute` builder's `GoRouterState`
      // carries the MATCHED LEAF's `pathParameters` in full — `salonId`,
      // `memberId`, and `serviceId` on the edit leaf — plus that leaf's
      // `fullPath`. So the scope reads its two ids straight off `state`; no
      // `GoRouterState.of(context)` lookup inside the shell child is needed.
      ShellRoute(
        builder: (context, state, child) => pathIdsGuarded(
          state,
          <String>['salonId', 'memberId'],
          (ids) => _SalonManageStaffServicesShell(
            salonId: ids[0],
            memberId: ids[1],
            child: child,
          ),
          // M684 (R34) — this branch renders without [child] too.
          wrapInvalid: (Widget scaffold) => _StaffServicesGatedBack(
            fallback: RouteNames.login,
            child: scaffold,
          ),
        ),
        routes: <RouteBase>[
          GoRoute(
            path: '/salons/:salonId/manage/staff/:memberId/services',
            redirect: salonManageGuard,
            builder: (context, state) => pathIdsGuarded(
              state,
              <String>['salonId', 'memberId'],
              (ids) {
                final String salonId = ids[0];
                final String memberId = ids[1];
                // D3 — the two additive destinations, so the FAB, the
                // empty-state CTA and every card's «Редагувати» stay INSIDE this
                // subtree (and therefore inside the shell's ProviderScope).
                //
                // Phase 322 (D1/D4) — `writable:` is now the salon-scoped
                // [canManageSalonProvider] predicate, watched reactively by
                // [_SalonManageServicesListRoute] rather than left at its
                // implicit `true` default. `salonManageGuard` above already
                // admits only an owner/salon-scoped-admin to this route, so
                // this is defense-in-depth (same shape as
                // `scheduleEditable`'s owner/admin arm) — never a widget that
                // trusts route reachability alone for a MUTATION affordance.
                return _SalonManageServicesListRoute(
                  salonId: salonId,
                  memberId: memberId,
                );
              },
            ),
          ),
          // `/setup` (literal leaf) and `/:serviceId/edit` below do NOT
          // shadow each other: they differ in segment count (`.../setup` vs
          // `.../<id>/edit`) and go_router matches whole patterns, so either
          // registration order resolves each to its own screen. Literal-vs-
          // dynamic shadowing (`project_gorouter_literal_before_dynamic_
          // shadowing`) needs a dynamic peer of the SAME length — e.g. a
          // future `services/:serviceId` leaf, which would have to be declared
          // AFTER `/setup`.
          GoRoute(
            path: '/salons/:salonId/manage/staff/:memberId/services/setup',
            redirect: salonManageGuard,
            // 2026-09-13 audit (M1, mobile-security MEDIUM) — this leaf used
            // to build [ServiceSetupScreen] BARE while both its siblings (the
            // list above and the edit below) carry the Phase 322
            // [canManageSalonProvider] predicate. `salonManageGuard`'s
            // SALON_OWNER arm ADMITS on an unresolved `mySalonsProvider` (the
            // documented cold-deep-link fallback at `:372-380`), so a cold
            // deep link by the owner of a DIFFERENT salon rendered a fully
            // writable bulk-create form. The backend rejects the POST, so
            // there was no escalation — but this is the one leaf of three
            // that trusted route reachability alone for a MUTATION surface.
            builder: (context, state) => pathIdsGuarded(
              state,
              <String>['salonId', 'memberId'],
              (ids) => _SalonManageServiceSetupRoute(
                salonId: ids[0],
                memberId: ids[1],
              ),
            ),
          ),
          GoRoute(
            path:
                '/salons/:salonId/manage/staff/:memberId/services'
                '/:serviceId/edit',
            // No empty-id branch: go_router compiles `:serviceId` to
            // `[^/]+`, so `services//edit` never matches this route — it is a
            // router-level no-match, handled by `appRouter`'s `onException`
            // (-> role home).
            redirect: salonManageGuard,
            // ServiceEditScreen's post-save/post-delete exit is
            // `_popServiceEditScreen` (GoRouter.pop with a Navigator.maybePop
            // fallback) and carries no route literal — no new parameter
            // needed for that. `writable:` (Phase 322, D1/D4) IS new: the
            // salon-scoped [canManageSalonProvider] predicate, watched
            // reactively by [_SalonManageServiceEditRoute] — same
            // defense-in-depth reasoning as the list route above.
            builder: (context, state) => pathIdsGuarded(
              state,
              <String>['salonId', 'memberId', 'serviceId'],
              (ids) => _SalonManageServiceEditRoute(
                salonId: ids[0],
                memberId: ids[1],
                serviceId: ids[2],
                backFallbackRoute: RouteNames.salonManageStaffServices(
                  ids[0],
                  ids[1],
                ),
              ),
            ),
          ),
        ],
      ),
      // Phase 21.10 — the three lightweight edit-form screens the Phase 21.9
      // settings hub pushes to. STANDALONE top-level routes,
      // same "an ancestor's own redirect always runs" reason
      // [salonManage]/[salonManageSettings] document immediately above — and
      // literal children of the ALREADY-literal `.../manage/settings` chain,
      // so there is no dynamic `:salonId`-shadowing risk at this level (that
      // concern only applies to a literal declared AFTER a dynamic SIBLING at
      // the SAME segment, e.g. `/salons/mine` vs `/salons/:salonId` above —
      // these three segments sit strictly BELOW the already-resolved
      // `:salonId` capture, so declaration order among them doesn't matter).
      //
      // mobile-security HIGH follow-up (2026-08-29) — these three routes are
      // owner-only (design: "Owner-only: admins cannot edit salon info.") but
      // were still gated by the shared [salonManageGuard], which admits any
      // SALON_ADMIN of the salon. Now Phase 21.9 wired real in-app entry
      // points (the settings hub's owner-only rows), a SALON_ADMIN could
      // reach these actually-persisting PATCH forms by deep link or
      // back-stack. [salonManageOwnerOnlyGuard] composes [salonManageGuard]
      // (unchanged) with an additional owner-only check — see its own doc.
      GoRoute(
        path: '/salons/:salonId/manage/settings/profile-edit',
        redirect: salonManageOwnerOnlyGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => SalonProfileEditScreen(salonId: ids[0])),
      ),
      GoRoute(
        path: '/salons/:salonId/manage/settings/address-edit',
        redirect: salonManageOwnerOnlyGuard,
        builder: (context, state) => pathIdsGuarded(state, <String>[
          'salonId',
        ], (ids) => SalonAddressEditScreen(salonId: ids[0])),
      ),
      // Phase 686 (D5) — the retired salon «Контакти» leaf redirects to settings
      // «Про салон» for one release. The owner-only guard runs FIRST.
      GoRoute(
        path: '/salons/:salonId/manage/settings/contacts-edit',
        redirect: (context, state) =>
            salonManageOwnerOnlyGuard(context, state) ??
            RouteNames.salonProfileEdit(state.pathParameters['salonId']!),
      ),
      // Phase 21.8 — the salon-scoped bottom-nav shell
      // ([RouteNames.salonShell]). Reuses [salonManageGuard] VERBATIM — it
      // already binds ownership for both SALON_OWNER (against
      // `mySalonsProvider`) and SALON_ADMIN (against `User.salonId`), the
      // exact authorization this route needs. A STANDALONE top-level route,
      // same "an ancestor's own redirect always runs" reason
      // [salonManage]/[salonManageSettings] document — nesting under
      // `/salons/:salonId` would let that route's own `clientOnlyGuard` run
      // first and bounce every owner/admin away.
      GoRoute(
        path: '/salons/:salonId/shell',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['salonId'],
          (ids) {
            // Allow-list: unknown `tab` values are ignored.
            final String? tab = state.uri.queryParameters[kSalonShellTabQuery];
            return SalonShellScreen(
              salonId: ids[0],
              initialNavTab: switch (tab) {
                kSalonShellTabTeam => kSalonTeamNavTab,
                kSalonShellTabBookings => kSalonBookingsNavTab,
                _ => null,
              },
              openReviewsTab: tab == kSalonShellTabReviews,
            );
          },
        ),
      ),
      // M509/M510 — a client's card (and «Рейтинг клієнта») from the salon
      // shell's «Клієнти» tab (owner / admin) or from owner master mode
      // (`?masterId=`). STANDALONE like the shell above, guarded by the SAME
      // [salonManageGuard]. `user` / `guest` are literal segments below the
      // already-captured `:salonId`, and `rating` is a literal below the id.
      GoRoute(
        path: '/salons/:salonId/clients/user/:userId',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['salonId', 'userId'],
          (ids) => ClientCardScreen(
            scope: salonClientScope(state, ids[0]),
            client: ClientRef.registered(ids[1]),
            cardBase: RouteNames.salonClients(ids[0]),
            bookingRoute: RouteNames.salonStaffBookingDetail,
            backFallbackRoute: RouteNames.salonShell(ids[0]),
            // M543 D3 — owner / admin book in the salon wizard.
            onBookClient: cardBookLauncher(
              RouteNames.salonStaffBookingNew,
              salonId: ids[0],
            ),
          ),
        ),
      ),
      // M625 (D1) — «Нотатки про клієнта» of the salon-wide page (owner /
      // admin), STANDALONE siblings of the card like `/rating`, guarded by the
      // SAME [salonManageGuard]. Whether the viewer may read is the server's
      // verdict; the screen sends `salonId` so the salon route is called.
      GoRoute(
        path: '/salons/:salonId/clients/user/:userId/notes',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['salonId', 'userId'],
          (ids) => ClientNotesScreen(
            client: ClientRef.registered(ids[1]),
            salonId: ids[0],
            backFallbackRoute: RouteNames.clientCardUser(
              RouteNames.salonClients(ids[0]),
              ids[1],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/salons/:salonId/clients/guest/:bookingId/notes',
        redirect: salonManageGuard,
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => pathIdsGuarded(
            state,
            <String>['salonId'],
            (ids) => ClientNotesScreen(
              client: ClientRef.guest(bookingId),
              salonId: ids[0],
              backFallbackRoute: RouteNames.clientCardGuest(
                RouteNames.salonClients(ids[0]),
                bookingId,
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/salons/:salonId/clients/user/:userId/rating',
        redirect: salonManageGuard,
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['salonId', 'userId'],
          (ids) => ClientRatingScreen(
            scope: salonClientScope(state, ids[0]),
            client: ClientRef.registered(ids[1]),
            backFallbackRoute: RouteNames.clientCardUser(
              RouteNames.salonClients(ids[0]),
              ids[1],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/salons/:salonId/clients/guest/:bookingId',
        redirect: salonManageGuard,
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => pathIdsGuarded(
            state,
            <String>['salonId'],
            (ids) => ClientCardScreen(
              scope: salonClientScope(state, ids[0]),
              client: ClientRef.guest(bookingId),
              cardBase: RouteNames.salonClients(ids[0]),
              bookingRoute: RouteNames.salonStaffBookingDetail,
              backFallbackRoute: RouteNames.salonShell(ids[0]),
              onBookClient: cardBookLauncher(
                RouteNames.salonStaffBookingNew,
                salonId: ids[0],
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/salons/:salonId/clients/guest/:bookingId/rating',
        redirect: salonManageGuard,
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => pathIdsGuarded(
            state,
            <String>['salonId'],
            (ids) => ClientRatingScreen(
              scope: salonClientScope(state, ids[0]),
              client: ClientRef.guest(bookingId),
              backFallbackRoute: RouteNames.clientCardGuest(
                RouteNames.salonClients(ids[0]),
                bookingId,
              ),
            ),
          ),
        ),
      ),
      // Phase 14.1 — booking flow Step 1 (service selection). The public
      // master profile's «Записатись до майстра» CTA pushes here with
      // the target master id (a bare String) in `extra`. CLIENT-guarded like
      // the profile route. Swaps the former `BookingNewPlaceholderScreen`
      // placeholder for the real `ServiceSelectorSheet`.
      // A missing/wrong-typed/empty `extra` (e.g. a stray direct navigation)
      // redirects to the CLIENT home shell instead of rendering the screen
      // with an empty masterId, matching the fail-safe shape already used by
      // the nested `bookingSlots`/`bookingSlots/time` routes below.
      //
      // Phase 241 — ADDITIVE second `extra` shape: a [BookingEntryArgs] for a
      // caller that already knows exactly which service to book (the
      // wish-list rebook CTA). The bare-`String` shape above is UNCHANGED and
      // every existing call site keeps working verbatim — this is the "add a
      // pre-selection argument rather than forking the flow" seam, not a
      // second route.
      //
      // Phase 350 — [BookingEntryArgs.autoAdvance] forwards straight through
      // to `ServiceSelectorSheet.autoAdvance` (additive field, default
      // `true`). The wish-list caller never sets it (stays `true`, skips Step
      // 1 exactly as before); the past-booking «Записатись знову» CTA
      // (`booking_detail_screen.dart`'s `_onRebook`) sets it `false`, landing
      // on Step 1 with the service pre-checked but editable.
      GoRoute(
        path: RouteNames.bookingNew,
        redirect: (context, state) {
          final roleRedirect = clientOnlyGuard(context, state);
          if (roleRedirect != null) return roleRedirect;
          final Object? extra = state.extra;
          final bool validExtra = switch (extra) {
            String s => s.isNotEmpty,
            BookingEntryArgs args => args.masterId.isNotEmpty,
            _ => false,
          };
          if (!validExtra) return RouteNames.clientHome;
          return null;
        },
        builder: (context, state) {
          final Object? extra = state.extra;
          if (extra is BookingEntryArgs) {
            return ServiceSelectorSheet(
              masterId: extra.masterId,
              initialServiceId: extra.preselectedServiceId,
              autoAdvance: extra.autoAdvance,
            );
          }
          if (extra is String) return ServiceSelectorSheet(masterId: extra);
          return const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome);
        },
      ),
      // Booking flow Step 2 — the single date→time picker for the WHOLE visit
      // (MO-3). The client picks ONE date then ONE start time; availability is
      // fetched for the full ordered service selection (summed-duration block)
      // and the whole visit is submitted as ONE `POST /appointments`.
      //
      //   • bookingSlots      → SlotDateScreen — «Оберіть дату»
      //   • bookingSlots/time → SlotTimeScreen — «Оберіть час»
      // Both share `slotPickerProvider` and require a `BookingSlotPickerArgs` in
      // `extra` (reached from `ServiceSelectorSheet`'s «Далі», and from the
      // reschedule surface with a non-null `rescheduleBookingId`); a missing/
      // invalid extra redirects back to [RouteNames.bookingNew] rather than
      // crashing on a bad cast.
      GoRoute(
        path: RouteNames.bookingSlots,
        redirect: (context, state) {
          // Phase 27.2 follow-up — a PROVIDER rescheduling its own booking
          // re-enters this CLIENT picker rather than forking a provider-only
          // copy of it, so the role bounce is skipped for a reschedule-shaped
          // seed only. A CREATE-shaped `BookingSlotPickerArgs` still bounces.
          // See `booking_reschedule_seed.dart` for the SEC rationale.
          if (!isBookingProviderSeed(state.extra)) {
            final roleRedirect = clientOnlyGuard(context, state);
            if (roleRedirect != null) return roleRedirect;
          }
          if (state.extra is! BookingSlotPickerArgs) {
            return RouteNames.bookingNew;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final BookingSlotPickerArgs args => SlotDateScreen(args: args),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.bookingNew),
        },
        routes: [
          GoRoute(
            path: 'time',
            redirect: (context, state) {
              // Same Phase 27.2 reschedule admission as the parent route.
              if (!isBookingProviderSeed(state.extra)) {
                final roleRedirect = clientOnlyGuard(context, state);
                if (roleRedirect != null) return roleRedirect;
              }
              if (state.extra is! BookingSlotPickerArgs) {
                return RouteNames.bookingNew;
              }
              return null;
            },
            builder: (context, state) => switch (state.extra) {
              final BookingSlotPickerArgs args => SlotTimeScreen(args: args),
              _ => const _MissingRouteExtra(
                fallbackRoute: RouteNames.bookingNew,
              ),
            },
          ),
        ],
      ),
      // Phase 14.2 — booking confirmation (final review before submit).
      // `SlotTimeScreen`'s «Підтвердити» CTA pushes here with a
      // `BookingConfirmArgs` in `extra`. Replaces the Phase 14.1
      // `BookingConfirmPlaceholderScreen` stub at this same path. A missing/
      // wrong-typed `extra` redirects to [RouteNames.bookingNew] — mirrors
      // the `bookingSlots` guard above rather than crashing on a bad cast.
      GoRoute(
        path: RouteNames.bookingConfirm,
        redirect: (context, state) {
          // Same Phase 27.2 reschedule admission as `bookingSlots` above.
          if (!isBookingProviderSeed(state.extra)) {
            final roleRedirect = clientOnlyGuard(context, state);
            if (roleRedirect != null) return roleRedirect;
          }
          if (state.extra is! BookingConfirmArgs) {
            return RouteNames.bookingNew;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final BookingConfirmArgs args => BookingConfirmScreen(args: args),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.bookingNew),
        },
      ),
      // Phase 14.2 — booking success celebration screen.
      // `BookingConfirmScreen`'s «Записатись» CTA `pushReplacement`s here
      // with a `BookingSuccessArgs` in `extra` once `POST /bookings`
      // succeeds — this REPLACES `/booking/confirm` in the nav stack rather
      // than pushing on top of it, so back/swipe from this screen can never
      // reach the confirmation screen again (there is nothing left to land
      // on but whatever was mounted BELOW confirm, and `BookingSuccessScreen`
      // additionally blocks that via `PopScope(canPop: false)` — see
      // `route_names.dart`'s doc comment). A `GoRouter.redirect` aimed at
      // "prevent back navigation to confirm after success" would therefore be
      // unreachable dead code: `redirect` only runs on a NAVIGATION
      // transition, and there is no transition left that could land back on
      // `/booking/confirm` from here for it to intercept. This route's own
      // `redirect` below only guards role + a missing/invalid `extra` (the
      // same shape every other booking route uses), same as the others.
      GoRoute(
        path: RouteNames.bookingSuccess,
        redirect: (context, state) {
          // Same Phase 27.2 reschedule admission as `bookingSlots` above —
          // keyed off `BookingSuccessArgs.isReschedule` here.
          if (!isBookingProviderSeed(state.extra)) {
            final roleRedirect = clientOnlyGuard(context, state);
            if (roleRedirect != null) return roleRedirect;
          }
          if (state.extra is! BookingSuccessArgs) {
            return RouteNames.clientHome;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final BookingSuccessArgs args => BookingSuccessScreen(args: args),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome),
        },
      ),
      // Phase 14.12 — Salon booking flow step 1 (service selection). The
      // public salon profile's «Записатись на послугу» CTA pushes here with
      // the target salon id (a bare String) in `extra` — CLOSES the reported
      // bug where that CTA pushed [RouteNames.bookingNew] with `salon.id`
      // misused as a `masterId`, 404ing server-side. CLIENT-guarded like the
      // profile route. A missing/empty/wrong-typed `extra` redirects to the
      // CLIENT home shell, mirroring [RouteNames.bookingNew]'s guard.
      GoRoute(
        path: RouteNames.salonBookingServices,
        redirect: (context, state) {
          final roleRedirect = clientOnlyGuard(context, state);
          if (roleRedirect != null) return roleRedirect;
          final Object? extra = state.extra;
          if (extra is! String || extra.isEmpty) {
            return RouteNames.clientHome;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final String salonId => SalonServiceSelectionScreen(salonId: salonId),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome),
        },
      ),
      // Phase 14.13 — Salon booking flow step 2 (master assignment).
      // `SalonServiceSelectionScreen`'s «Далі» CTA pushes here with a
      // `SalonBookingMasterSelectionArgs` in `extra`. A missing/wrong-typed
      // extra has no natural upstream salon id to chain-redirect through (the
      // preceding step's own route ALSO requires an extra), so this bounces
      // straight to the CLIENT home shell rather than the [bookingSlots]-style
      // upstream hop — mirrors [RouteNames.bookingConfirm]/[bookingSuccess]'s
      // "no natural upstream" fallback shape.
      GoRoute(
        path: RouteNames.salonBookingMasters,
        redirect: (context, state) {
          final roleRedirect = clientOnlyGuard(context, state);
          if (roleRedirect != null) return roleRedirect;
          if (state.extra is! SalonBookingMasterSelectionArgs) {
            return RouteNames.clientHome;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final SalonBookingMasterSelectionArgs args =>
            SalonMasterSelectionScreen(args: args),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome),
        },
      ),
      // MO-4 — Salon booking flow step 3 (single date/time picker).
      // `SalonMasterSelectionScreen`'s «Далі» CTA pushes here with a
      // `SalonBookingTimeArgs` (the resolved single-master visit) in `extra` —
      // same "no natural upstream extra" fallback shape as [salonBookingMasters]
      // above, since a missing/wrong-typed extra has nothing to chain-redirect
      // through.
      GoRoute(
        path: RouteNames.salonBookingTime,
        redirect: (context, state) {
          final roleRedirect = clientOnlyGuard(context, state);
          if (roleRedirect != null) return roleRedirect;
          if (state.extra is! SalonBookingTimeArgs) {
            return RouteNames.clientHome;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final SalonBookingTimeArgs args => SalonTimeScreen(args: args),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome),
        },
      ),
      // MO-4 — Salon booking flow step 4 (confirmation + submit).
      // `SalonTimeScreen`'s «Підтвердити» CTA pushes here with a
      // `SalonBookingConfirmArgs` (the single resolved visit) in `extra`; this
      // screen submits ONE `POST /appointments` via the shared
      // `AppointmentSubmit`. A missing/wrong-typed extra has no natural upstream
      // to chain through, so it bounces to the CLIENT home shell — same
      // fallback shape as [salonBookingMasters]/[salonBookingTime] above.
      GoRoute(
        path: RouteNames.salonBookingConfirm,
        redirect: (context, state) {
          final roleRedirect = clientOnlyGuard(context, state);
          if (roleRedirect != null) return roleRedirect;
          if (state.extra is! SalonBookingConfirmArgs) {
            return RouteNames.clientHome;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final SalonBookingConfirmArgs args => SalonBookingConfirmScreen(
            args: args,
          ),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome),
        },
      ),
      // Phase 14.18 — Salon booking flow step 4b (success recap). Reached ONLY
      // via `SalonBookingConfirmScreen`'s `pushReplacement` once every
      // appointment's booking succeeded, carrying a `SalonBookingSuccessArgs`
      // in `extra`. `pushReplacement` drops the confirm screen from the stack;
      // `SalonBookingSuccessScreen` additionally blocks back via
      // `PopScope(canPop: false)` — mirrors [bookingSuccess]. A missing/
      // invalid extra bounces to the CLIENT home shell.
      GoRoute(
        path: RouteNames.salonBookingSuccess,
        redirect: (context, state) {
          final roleRedirect = clientOnlyGuard(context, state);
          if (roleRedirect != null) return roleRedirect;
          if (state.extra is! SalonBookingSuccessArgs) {
            return RouteNames.clientHome;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final SalonBookingSuccessArgs args => SalonBookingSuccessScreen(
            args: args,
          ),
          _ => const _MissingRouteExtra(fallbackRoute: RouteNames.clientHome),
        },
      ),
      // Phase 4.2 — Master profile (read-only), the INDEPENDENT_MASTER's home
      // tab root (phase 752: [_tabRoot]).
      GoRoute(
        path: RouteNames.masterProfile,
        pageBuilder: _tabRoot((context, state) => const MasterProfileScreen()),
      ),
      // Phase 663 — INDEPENDENT_MASTER setup hub. A literal path, registered
      // before any dynamic `/master/:x` sibling; the `/master/` prefix fence in
      // `auth_redirect.dart` admits INDEPENDENT_MASTER only (D1).
      GoRoute(
        path: RouteNames.masterSetup,
        builder: (context, state) => SetupHubScreen(
          fromRegistration:
              state.uri.queryParameters[RouteNames.setupEntryParam] ==
              RouteNames.setupEntryRegistration,
        ),
      ),
      // Phase 669 — SALON_OWNER setup hub (SAL-57). A literal `/owner/setup`,
      // registered before any dynamic `/owner/:x` sibling (none exists); the
      // `/owner/setup` fence in `auth_redirect.dart` admits SALON_OWNER only.
      GoRoute(
        path: RouteNames.ownerSetup,
        builder: (context, state) =>
            const _OwnerSetupSalonGate(child: _SalonSetupHubRoute()),
      ),
      // Phase 671 — the salon hub's «Фото» and «Про салон» tasks. Literal
      // siblings of the hub under the same `/owner/setup` SALON_OWNER fence.
      // The owner's own-row gate supplies the salon id (and the owner's master
      // row for «Ваші роботи») exactly as the hub does, so neither page can
      // mount before both exist.
      GoRoute(
        path: RouteNames.ownerSetupPhotos,
        builder: (context, state) => _OwnerSetupSalonGate(
          child: _OwnMasterRowGate(
            role: UserRole.salonOwner,
            builder:
                (
                  BuildContext context,
                  WidgetRef ref,
                  String salonId,
                  String masterId,
                ) =>
                    SalonPhotosTaskScreen(salonId: salonId, masterId: masterId),
          ),
        ),
      ),
      GoRoute(
        path: RouteNames.ownerSetupAbout,
        builder: (context, state) => _OwnerSetupSalonGate(
          child: _OwnMasterRowGate(
            role: UserRole.salonOwner,
            builder:
                (
                  BuildContext context,
                  WidgetRef ref,
                  String salonId,
                  String masterId,
                ) => SalonAboutTaskScreen(salonId: salonId),
          ),
        ),
      ),
      // Phase 672 — the salon hub's «Команда» task (SAL-59). Same SHARED
      // no-salon gate as the pages above (outermost); the salon is the owner's
      // primary one. No master row is needed, so no `_OwnMasterRowGate`.
      GoRoute(
        path: RouteNames.ownerSetupTeam,
        builder: (context, state) =>
            const _OwnerSetupSalonGate(child: _OwnerSetupTeamRoute()),
      ),
      // Phase 666 — the hub's one «Фото» task (avatar + portfolio). A literal
      // path (no dynamic `/master/setup/:x` sibling exists); the `/master/`
      // prefix fence admits INDEPENDENT_MASTER only.
      GoRoute(
        path: RouteNames.masterSetupPhotos,
        builder: (context, state) => const PhotosTaskScreen(),
      ),
      // M509 — the independent master's «Клієнти» (tab 3 of the master bar):
      // `GET /masters/me/clients`. A flat tab root like its siblings
      // (`VelvetBottomNavBar` navigates by `context.go`); the `/master/*`
      // prefix gate already fences it to INDEPENDENT_MASTER.
      GoRoute(
        path: RouteNames.masterClients,
        pageBuilder: _tabRoot(
          (context, state) => const ClientsScreen(
            scope: ClientListScope.me(),
            cardBase: RouteNames.masterClients,
            bottomNavBar: VelvetBottomNavBar(
              activeIndex: kMasterClientsNavTab,
              showSetupHints: true,
              showBookingsBadge: true,
            ),
          ),
        ),
      ),
      // The client card + «Рейтинг клієнта» (M510).
      // STANDALONE siblings, not children of the list route: a nested child
      // would mount a second, hidden `ClientsScreen` (a duplicate fetch) under
      // the card — the reason `/master/bookings/:id/review` is a sibling too.
      // `user` / `guest` are literal segments, so neither shadows the other.
      GoRoute(
        path: '${RouteNames.masterClients}/user/:userId',
        builder: (context, state) =>
            pathIdsGuarded(state, <String>['userId'], (ids) {
              return ClientCardScreen(
                scope: const ClientListScope.me(),
                client: ClientRef.registered(ids[0]),
                cardBase: RouteNames.masterClients,
                bookingRoute: RouteNames.masterBookingDetail,
                backFallbackRoute: RouteNames.masterClients,
                // M543 D3 — the independent master's own walk-in.
                onBookClient: cardBookLauncher(
                  RouteNames.masterBookingNew,
                  servicesLocation: RouteNames.masterBookingNewServices,
                ),
              );
            }),
      ),
      GoRoute(
        path: '${RouteNames.masterClients}/user/:userId/rating',
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['userId'],
          (ids) => ClientRatingScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.registered(ids[0]),
            backFallbackRoute: RouteNames.clientCardUser(
              RouteNames.masterClients,
              ids[0],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '${RouteNames.masterClients}/guest/:bookingId',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => ClientCardScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.guest(bookingId),
            cardBase: RouteNames.masterClients,
            bookingRoute: RouteNames.masterBookingDetail,
            backFallbackRoute: RouteNames.masterClients,
            onBookClient: cardBookLauncher(
              RouteNames.masterBookingNew,
              servicesLocation: RouteNames.masterBookingNewServices,
            ),
          ),
        ),
      ),
      // M623 (D8, CLI-114) — «Нотатки про клієнта». STANDALONE siblings of the
      // card (like `/rating`), so no hidden card screen is mounted under the
      // list. The `/master/*` prefix gate in `auth_redirect.dart` fences all
      // of these to INDEPENDENT_MASTER (D4): a salon role is bounced home and
      // never reaches the screen, hence never the repository.
      // M625 (D1): the gate carves these paths out for the salon provider
      // roles ([RouteNames.isClientNotesLocation]).
      GoRoute(
        path: '${RouteNames.masterClients}/user/:userId/notes',
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['userId'],
          (ids) => ClientNotesScreen(
            client: ClientRef.registered(ids[0]),
            backFallbackRoute: RouteNames.clientCardUser(
              RouteNames.masterClients,
              ids[0],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '${RouteNames.masterClients}/guest/:bookingId/notes',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => ClientNotesScreen(
            client: ClientRef.guest(bookingId),
            backFallbackRoute: RouteNames.clientCardGuest(
              RouteNames.masterClients,
              bookingId,
            ),
          ),
        ),
      ),
      GoRoute(
        path: '${RouteNames.masterClients}/guest/:bookingId/rating',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => ClientRatingScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.guest(bookingId),
            backFallbackRoute: RouteNames.clientCardGuest(
              RouteNames.masterClients,
              bookingId,
            ),
          ),
        ),
      ),
      // Phase 7.6 — the master's «Мої записи», the bottom-nav tab-1 destination
      // that had no route until this phase (see `profile_avatar.dart`).
      //
      // Registered as a TOP-LEVEL route alongside its `/master/*` siblings
      // rather than inside a `StatefulShellBranch`: the master surface is not a
      // StatefulShellRoute at all — unlike the CLIENT shell above, the master's
      // four "tabs" are four flat routes that each render their own
      // `VelvetBottomNavBar` and navigate by `context.go` (a deliberate
      // reversal of the earlier `context.push` decision — see
      // `velvet_bottom_nav_bar.dart`'s `onTap` comment for why stacking a
      // route per tab tap grew the back stack unboundedly). The Phase 7.6
      // phase doc's "register in the master shell branch, mirroring
      // `app_router.dart:455-490`" describes a structure that does not exist
      // here; mirroring the /bookings + :bookingId NESTING (which is the part
      // that matters) is what is done instead.
      //
      // A tab root (phase 752: [_tabRoot]).
      GoRoute(
        path: RouteNames.masterBookings,
        pageBuilder: _tabRoot((context, state) => const MasterBookingsScreen()),
        routes: [
          // Phase 231 — /master/bookings/archive, the master «Архів» page.
          // Registered BEFORE the `:bookingId` sibling below so the literal
          // segment is never shadowed by the dynamic one (go_router matches
          // in declaration order among siblings). `builder:` (MaterialPage)
          // so the theme's CupertinoPageTransitionsBuilder installs the
          // left-edge swipe-back gesture, matching every other pushed
          // /master/* sub-route.
          GoRoute(
            path: 'archive',
            builder: (context, state) => const MasterArchiveScreen(),
          ),
          // Phase 247 — /master/bookings/new, the master «Новий запис» walk-in
          // booking entry point. Registered BEFORE the `:bookingId` sibling
          // below for the same reason `archive` is (go_router matches
          // literal segments before dynamic ones only by declaration order
          // among siblings) — `new` must never be shadowed by `:bookingId`.
          // `pageBuilder` + `MaterialPage(fullscreenDialog: true)` per the
          // phase doc; reached via `context.push` (never `Navigator`).
          //
          // Phase 264 — builder swapped from the retired single-screen
          // walk-in wizard to [WalkInGuestStepScreen], the first thin screen
          // of the ROUTED walk-in chain (see `route_names.dart`'s
          // [RouteNames.masterBookingNewServices] doc and phase-264's D4).
          // The old wizard screen was deleted outright in Phase 265.
          //
          // Phase 331 — gated by [independentMasterOnlyGuard]. See that
          // guard's doc for why the `/master/*` prefix gate in
          // `auth_redirect.dart` is not enough here.
          GoRoute(
            path: 'new',
            redirect: independentMasterOnlyGuard,
            // Phase 487 — the empty week-grid tap's `?at=` hint (absent on
            // the (+) path → `seed: null`, today's screen exactly).
            pageBuilder: (context, state) => MaterialPage<void>(
              fullscreenDialog: true,
              child: WalkInGuestStepScreen(
                seed: _createSeedOf(state),
                // M553 D1 — an independent master picks from own clients.
                onPickClient: walkInClientPicker(const ClientListScope.me()),
                // M543 — the client card's «Записати» prefill.
                initialPrefill: walkInPrefillOf(state),
              ),
            ),
            routes: [
              // Phase 264 — /master/bookings/new/services, the walk-in
              // chain's service multi-select step. A NESTED child of `new`,
              // never a second top-level literal — this introduces no new
              // sibling under [masterBookings], so the `archive` / `new` /
              // `:bookingId` literal-before-dynamic ordering above is
              // untouched (mirrors how `time` nests under [bookingSlots]
              // elsewhere in this file). Reached with `context.push` from
              // [WalkInGuestStepScreen]'s «Далі», carrying the minted
              // [WalkInGuest] in `extra`. A missing/wrong-typed `extra`
              // (e.g. a direct deep link) bounces back to
              // [RouteNames.masterBookingNew] — a two-hop bounce to a safe
              // place once that screen's own guard sends a non-master
              // there too (phase-264 D9, pinned by test).
              //
              // Phase 331 — [independentMasterOnlyGuard] composed FIRST,
              // mirroring how [RouteNames.bookingNew] composes
              // [clientOnlyGuard] ahead of its own `extra` validation. The
              // parent `new` route's redirect already runs for this location
              // (go_router evaluates `redirect:` for every route in the
              // matched stack, outermost first), so this is belt-and-braces
              // — but stating it here keeps the guard attached to the route
              // that would survive a future re-parenting, and ordering it
              // first means a wrong-role deep link is bounced to its OWN
              // landing rather than two-hopping through a wizard it may not
              // open.
              GoRoute(
                path: 'services',
                redirect: (context, state) {
                  final String? roleRedirect = independentMasterOnlyGuard(
                    context,
                    state,
                  );
                  if (roleRedirect != null) return roleRedirect;
                  return state.extra is WalkInGuest
                      ? null
                      : RouteNames.masterBookingNew;
                },
                // `builder:` (MaterialPage, not fullscreenDialog) — mirrors
                // how `time` nests under [bookingSlots] elsewhere in this
                // file: a normal forward push within the already-modal
                // chain, carrying the theme's swipe-back gesture.
                builder: (context, state) => switch (state.extra) {
                  final WalkInGuest guest => WalkInServiceStepScreen(
                    guest: guest,
                    // Phase 487 — `?at=` forwarded by the guest step.
                    seed: _createSeedOf(state),
                    // M569 — the walk-in confirm / done strips open the
                    // master's own client card (CLI-D20).
                    clientCardBase: RouteNames.masterClients,
                  ),
                  _ => const _MissingRouteExtra(
                    fallbackRoute: RouteNames.masterBookingNew,
                  ),
                },
              ),
            ],
          ),
          // /master/bookings/:bookingId — the PROVIDER view of «Деталі
          // запису» (Phase 7.2). The SAME `BookingDetailScreen` the client
          // route renders: one screen, role-branched off the session (locked
          // decision D5), never a second screen and never a constructor flag.
          //
          // Nested so it pushes onto the master's own navigator stack and pops
          // back to the still-scrolled list — mirroring the client's
          // `/bookings/:bookingId` nesting exactly.
          GoRoute(
            path: ':bookingId',
            builder: (context, state) => bookingIdGuarded(
              state,
              (bid) => BookingDetailScreen(
                bookingId: bid,
                onUnavailable: notificationUnavailableHandler(context, state),
                // The client strip opens the master's own client card.
                clientCardBase: (_) => RouteNames.masterClients,
                openedFromClientCard: openedFromClientCard(state),
              ),
            ),
          ),
        ],
      ),
      // Phase 250 — /salon/bookings/new, the SALON «Новий запис» wizard.
      //
      // Registered as a STANDALONE top-level route, NOT nested under a
      // `/salon/bookings` parent `GoRoute` — unlike [masterBookings]
      // (`/master/bookings`), there is no parent SCREEN yet for the bare
      // `/salon/bookings` path (that is Phase 251's Розклад entry point);
      // mirrors [RouteNames.clientReview]'s own "standalone top-level route,
      // not nested under a plain content screen" precedent (see that route's
      // registration comment further down for the full go_router-matcher
      // rationale). `salonId` travels via `extra` (a bare `String`) — this
      // route's own path carries no id, mirroring [salonBookingServices]'s
      // identical "no natural upstream salon id" shape.
      //
      // Role gate: the `/salon/*` prefix gate added to `auth_redirect.dart`
      // for this phase (SALON_OWNER / SALON_ADMIN only) — no per-route
      // `clientOnlyGuard`-style duplicate needed here, unlike the CLIENT
      // salon-booking routes above (those sit under `/booking/salon/*`,
      // which carries NO prefix gate in `auth_redirect.dart`, hence their
      // own redirect closures).
      //
      // ⚠ SHADOWING — if a future phase nests a dynamic sibling (most likely
      // `/salon/bookings/:bookingId`) under a shared `/salon/bookings`
      // parent, this literal `new` MUST be declared before it — see
      // [RouteNames.salonStaffBookingNew]'s own doc and
      // `master_bookings_route_shadowing_test.dart` for why the ordering,
      // not the path string, is what actually resolves the request.
      // `test/routing/salon_bookings_route_shadowing_test.dart` pins the
      // resolved page TYPE for this route today (no dynamic sibling exists
      // yet, so nothing can shadow it) and documents the same guard for
      // whichever phase adds one.
      //
      // `pageBuilder` + `MaterialPage(fullscreenDialog: true)`, matching
      // [masterBookingNew]. Reached via `context.push` (never `Navigator`).
      GoRoute(
        path: RouteNames.salonStaffBookingNew,
        redirect: (context, state) {
          // M543 D6 — the legacy `String` salonId or a card launch's
          // [WalkInLaunch] with a non-empty `salonId`.
          if (salonBookingNewSalonIdOf(state.extra) == null) {
            // No natural upstream to chain-redirect through — same shape as
            // [salonBookingServices]'s own missing-extra fallback, but the
            // landing is role-derived (this route's callers are staff, not
            // CLIENT) rather than a fixed `clientHome`.
            final session = ref.read(authProvider).value;
            return session is Authenticated
                ? roleHomePath(session.user.role)
                : RouteNames.login;
          }
          return null;
        },
        pageBuilder: (context, state) => MaterialPage<void>(
          fullscreenDialog: true,
          child: switch (salonBookingNewSalonIdOf(state.extra)) {
            final String salonId => SalonCreateBookingScreen(
              salonId: salonId,
              // M553 D1 — owner / admin pick from the booked salon's clients.
              onPickClient: walkInClientPicker(
                ClientListScope.salon(salonId: salonId),
              ),
              initialPrefill: walkInPrefillOf(state),
            ),
            _ => _MissingRouteExtra(fallbackRoute: _staffLanding(ref)),
          },
        ),
      ),
      // Phase 344 — /salon/bookings/archive, the salon «Архів» page reached
      // from the board header's «Архів» button.
      //
      // ⚠ DECLARED BEFORE the dynamic `:bookingId` sibling below, exactly
      // like the literal `new` above it. `/salon/bookings/:bookingId` matches
      // `/salon/bookings/archive` perfectly happily with
      // `bookingId == 'archive'`, and go_router takes the FIRST sibling hit
      // in declaration order — nothing about the path strings decides this.
      // Shadowed, the request would render a `BookingDetailScreen` that
      // fetches booking `'archive'` and fails like a backend problem.
      // `test/routing/salon_bookings_route_shadowing_test.dart` pins the
      // resolved page TYPE for all three siblings.
      //
      // ⚠ NOT DEEP-LINKABLE — the `salonId` rides `state.extra` as a bare
      // non-empty `String`, copying `salonStaffBookingNew`'s contract above
      // VERBATIM (phase 344 D2), because nothing on this route's path carries
      // it: `SalonBookingsScreen` takes its salon id by constructor from
      // `SalonShellScreen`, and there is no `/salon/bookings` parent route to
      // inherit a path parameter from. `extra` does not survive a cold link,
      // so a link-in redirects to the role home rather than rendering an
      // unscoped archive. Accepted: this screen is one tap from the board.
      //
      // The role gate is the EXISTING `/salon/*` prefix gate in
      // `auth_redirect.dart` (`location.startsWith('/salon/')`, admitting
      // SALON_OWNER + SALON_ADMIN only) — verified to be a prefix match, not
      // an exact-path list, so this route is gated by construction and
      // `/master/*` is NOT widened. `SALON_MASTER` is bounced here and keeps
      // its own unchanged archive at `/staff/bookings/archive`.
      //
      // `showServiceFilter: false` is NOT redundant with `salonId` — phase
      // 343 D1 keeps the two flags deliberately independent, and it defaults
      // to `true`. Omitted, `_query` would build a salon-scoped
      // `MasterArchiveQuery.of` with a non-empty `serviceIds` the moment the
      // owner ticked a service, which that factory rejects with an
      // `ArgumentError` thrown from `build`. Today an owner's
      // `masterServiceCatalogProvider` happens to resolve empty; that is a
      // coincidence, not a guarantee, and this flag is the actual contract.
      //
      // ⚠ DO NOT DELETE THIS FLAG AS DEAD. It is load-bearing BY CONTRACT and
      // currently UNOBSERVABLE END-TO-END, which is a combination that reads
      // like dead code and is not. Measured (phase 344 QA, 2026-09-19):
      // `serviceRepositoryProvider` builds off `masterProfileProvider`, an
      // owner has no master profile, so `masterServiceCatalogProvider` yields
      // nothing — `getServicesCalls` stayed 0 under BOTH the shipped
      // `false` and a mutated `true`. So no integration-tier arm can pin this
      // flag, and the arm in
      // `integration_test/salon_owner_bookings_board_flow_test.dart` is
      // deliberately labelled a RENDER check rather than a pin.
      //
      // The REAL pin is at the widget tier:
      // `test/features/booking/presentation/master_archive_screen_test.dart`
      // («FILTER — `showServiceFilter: false` …» + the salon-scope arms
      // around it), which drives `MasterArchiveScreen` directly with a
      // non-empty catalogue and does reach the `ArgumentError` when the flag
      // is flipped. Change this line and that suite is what will tell you.
      // `test/routing/salon_bookings_route_shadowing_test.dart` additionally
      // asserts the value this route actually passes.
      //
      // `builder:` (MaterialPage), matching both master archive mounts, so
      // the theme's `CupertinoPageTransitionsBuilder` installs the left-edge
      // swipe-back gesture every pushed sub-route here has.
      GoRoute(
        path: RouteNames.salonStaffBookingsArchive,
        redirect: (context, state) {
          final Object? extra = state.extra;
          if (extra is! String || extra.isEmpty) {
            // Copied VERBATIM from `salonStaffBookingNew` above — same
            // prefix, same `extra` contract, same role-derived landing (this
            // route's callers are staff, not CLIENT).
            final session = ref.read(authProvider).value;
            return session is Authenticated
                ? roleHomePath(session.user.role)
                : RouteNames.login;
          }
          return null;
        },
        builder: (context, state) => switch (state.extra) {
          final String salonId => MasterArchiveScreen(
            // Both route builders keep every push from this archive inside
            // the `/salon/*` subtree. Left null, a row tap would land on
            // `/master/bookings/:id`, whose INDEPENDENT_MASTER-only gate
            // bounces an owner clean out of the salon shell to `/salons/mine`.
            detailRouteBuilder: RouteNames.salonStaffBookingDetail,
            reviewRouteBuilder: RouteNames.salonStaffClientReview,
            salonId: salonId,
            backFallbackRoute: isValidIdSegment(salonId)
                ? RouteNames.salonShell(salonId, openBookings: true)
                : RouteNames.salonHome,
            // Phase 383 — forward the salon id to `/salon/bookings/:id` so a
            // write from an archive-opened detail drops this salon's board
            // dots.
            detailExtra: state.extra,
            showServiceFilter: false,
            showMasterAttribution: true,
          ),
          _ => _MissingRouteExtra(fallbackRoute: _staffLanding(ref)),
        },
      ),
      // Phase 21.12 — /salon/bookings/:bookingId. The owner/admin drill-in
      // from the salon «Записи» board.
      //
      // ⚠ DECLARED AFTER the literal `new` above — and that ordering, not the
      // path string, is the only thing that keeps `/salon/bookings/new`
      // resolving to the wizard: this dynamic route matches it just as well,
      // with `bookingId == 'new'`. This is the exact shadowing the `new`
      // route's own banner (and [RouteNames.salonStaffBookingNew]'s doc)
      // predicted a `:bookingId` sibling would create.
      // `test/routing/salon_bookings_route_shadowing_test.dart` pins the
      // resolved page TYPE for both.
      //
      // The SAME [BookingDetailScreen] the CLIENT, INDEPENDENT_MASTER and
      // SALON_MASTER routes render; the viewer side is resolved from the
      // session (`booking_viewer_role.dart`, locked decision D5), never from
      // this route. It exists only because `RouteNames.bookingDetail`
      // (`/bookings/:id`) is CLIENT-gated in `auth_redirect.dart` and bounces
      // an owner to their role home — see that RouteName's doc.
      //
      // `clientReviewRouteBuilder` re-aims the ONE push that would otherwise
      // leave the `/salon/*` subtree. It is NOT optional here. B547 /
      // REV-D06 (superseding Phase 320's "performing master only"): in a
      // salon the OWNER, the ADMIN or the SALON_MASTER who performed the
      // booking may rate its client, ONE salon-side rating per booking (first
      // writer wins, the second gets 409); the server's
      // `Booking.providerCanReviewClient` says which, and it is the only gate
      // (M548 D2 — no Dart-side role check). So an owner or admin viewing a
      // COMPLETED booking through THIS mount gets the CTA. Left null, their push
      // falls through to `/master/bookings/:id/review`, whose
      // INDEPENDENT_MASTER-only gate bounces them to `/salons/mine`.
      // `_providerActions` in `booking_detail_screen.dart` renders the CTA
      // ABOVE the `bookingTransitionsEnabledProvider` gate, so read-only-ness
      // does not suppress it either.
      GoRoute(
        path: '${RouteNames.salonStaffBookings}/:bookingId',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bid) => BookingDetailScreen(
            bookingId: bid,
            backFallbackRoute: switch (state.extra) {
              final String id when isValidIdSegment(id) =>
                RouteNames.salonShell(id, openBookings: true),
              _ => RouteNames.salonHome,
            },
            clientReviewRouteBuilder: RouteNames.salonStaffClientReview,
            onUnavailable: notificationUnavailableHandler(context, state),
            // The client strip opens the salon-scoped client card (the
            // board's salon from `extra`, else the booking's own salon).
            clientCardBase: (String? salonId) =>
                salonId == null ? null : RouteNames.salonClients(salonId),
            openedFromClientCard: openedFromClientCard(state),
            // SALON DOT SET (2026-09-19, mobile-perf MEDIUM) — the board's own
            // `widget.salonId`, carried on `extra` because NOTHING on this
            // route's path holds it (`/salon/bookings/:bookingId`) and
            // `BookingDetailResponse` carries no `salonId` either. Same
            // `extra`-carries-the-salon-id contract `RouteNames
            // .salonStaffBookingNew` already uses on this very path prefix.
            //
            // Defensively typed: a deep link, a browser reload or any push that
            // omits `extra` yields `null`, which is exactly the pre-2026-09-19
            // behaviour (the screen simply does not drop the salon dot set).
            // Never a cast — an unexpected `extra` must not crash the route.
            salonId: switch (state.extra) {
              final String id when id.isNotEmpty => id,
              _ => null,
            },
          ),
        ),
      ),
      // Phase 21.12 — /salon/bookings/:bookingId/review, «ВІДГУК ПРО КЛІЄНТА»
      // for the salon OWNER / ADMIN viewer of the salon board (B547 /
      // REV-D06; see the `:bookingId` route's comment above).
      // Mirrors the `/staff/*` twin
      // registered further down (`salonMasterClientReview`) exactly, including
      // its `extra`-carries-the-entry-point contract — see
      // [RouteNames.clientReview]'s registration for why an absent or
      // unexpected `extra` falls back to `bookingDetail`.
      //
      // A deeper path than the `:bookingId` route above, so the two cannot
      // shadow each other; the literal `new` ordering constraint is unaffected
      // (it is a `/salon/bookings` child, this is a grandchild).
      GoRoute(
        path: '${RouteNames.salonStaffBookings}/:bookingId/review',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bid) => LeaveClientFeedbackScreen(
            bookingId: bid,
            entry: switch (state.extra) {
              final ClientReviewEntry entry => entry,
              _ => ClientReviewEntry.bookingDetail,
            },
            // M569 — the compose strip opens the salon-scoped client card
            // (the booking's own salon), as on the detail route above.
            clientCardBase: (String? salonId) =>
                salonId == null ? null : RouteNames.salonClients(salonId),
          ),
        ),
      ),
      // Track 7.x Wave B — «ВІДГУК ПРО КЛІЄНТА» (leave-client-feedback).
      // Registered as a STANDALONE top-level route carrying the SAME full
      // path [RouteNames.clientReview] resolves to
      // (`/master/bookings/:bookingId/review`), rather than nested under
      // `masterBookingDetail` above — mirrors the `/masters/:masterId` +
      // `/masters/:masterId/reviews` sibling pair further up this file.
      //
      // WHY: go_router's matcher inserts every ANCESTOR route's own
      // `RouteMatch` into a pushed match list for a nested `GoRoute`
      // (`match.dart`) so it can build the full page stack in one shot. That
      // is correct when the ancestor is a shell wrapping shared chrome, but
      // `masterBookingDetail` is a plain content screen, not chrome — nesting
      // `review` under it meant EVERY push, including the one from the
      // archive list (`master_archive_screen.dart`), silently built and
      // mounted a full, invisible `BookingDetailScreen` underneath the
      // review screen. Popping then landed the user on that shadow detail
      // screen instead of back on whatever they actually came from (the
      // archive list, in that case) — a real navigation bug, not just
      // wasted work.
      //
      // As a standalone route this path produces exactly ONE match, so a
      // push here only ever adds ONE page on top of whatever is already on
      // the (shared, non-shell) master Navigator stack:
      //   • from the archive (`/master/bookings/archive` pushed) → pop
      //     returns to the archive list.
      //   • from the detail (`/master/bookings/:bookingId` pushed) → pop
      //     returns to the detail screen, which is legitimately on the
      //     stack there via the user's own navigation.
      //
      // SHELL CHECK: the master surface (`masterBookings` and everything
      // under it) is NOT a `StatefulShellRoute` — see the doc above
      // `RouteNames.masterBookings` and this file's own `masterBookings`
      // registration comment ("the master's four 'tabs' are four flat
      // routes"). So there is no shell chrome to preserve or lose here: both
      // before and after this change, `LeaveClientFeedbackScreen` renders as
      // a plain full-screen page on the root Navigator, with the master
      // bottom nav supplied by the tab-root screen itself, not by any shell.
      // Moving this route out of the nested position changes nothing about
      // that.
      //
      // `builder:` (not `pageBuilder: _instantPage`) so the default Material
      // transition + left-edge swipe-back apply, matching the detail route
      // and its CLIENT-side `review` twin ([RouteNames.bookingReview]).
      //
      // `extra` carries the ENTRY POINT ([ClientReviewEntry]) — never a path
      // or query segment, because it is not part of the resource's identity
      // and must not survive into a deep link or a shared URL. It decides one
      // thing on the destination: whether a successful submit invalidates
      // `bookingDetailProvider` before popping (required for the detail entry,
      // pure waste for the archive entry — see that enum's own doc). An absent
      // or unexpected `extra` falls back to [ClientReviewEntry.bookingDetail],
      // the direction whose failure mode is one wasted fetch rather than a
      // resurrected stale CTA.
      // M623 (D8, CLI-115/116) — the client-note view and editor: STANDALONE
      // siblings of the detail route (the `review` route's reasoning: a nested
      // child would mount a shadow `BookingDetailScreen` underneath). The
      // literal `note` / `note/edit` tails are longer than `:bookingId`, so
      // nothing shadows them. Reachable by the M625 carve-out in the `/master/*`
      // gate (`RouteNames.isClientNotesLocation`), not the prefix fence alone.
      GoRoute(
        path: '/master/bookings/:bookingId/note',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => NoteViewScreen(bookingId: bookingId),
        ),
      ),
      GoRoute(
        path: '/master/bookings/:bookingId/note/edit',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => NoteEditorScreen(bookingId: bookingId),
        ),
      ),
      GoRoute(
        path: '/master/bookings/:bookingId/review',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bid) => LeaveClientFeedbackScreen(
            bookingId: bid,
            entry: switch (state.extra) {
              final ClientReviewEntry entry => entry,
              _ => ClientReviewEntry.bookingDetail,
            },
            // M569 — the compose strip opens the master's own client card.
            clientCardBase: (_) => RouteNames.masterClients,
          ),
        ),
      ),
      // Master profile settings hub + per-section edit pages. These replace the
      // retired monolithic /master/edit form. All auth-guarded (Phase 2.9
      // redirect guard covers non-login routes when session is null). MaterialPage
      // (builder:) so the theme's CupertinoPageTransitionsBuilder installs the
      // left-edge swipe-back gesture on each push.
      GoRoute(
        path: RouteNames.masterMenu,
        // Phase 414 — INDEPENDENT_MASTER gets the «Посилання для запису» row.
        builder: (context, state) =>
            const SettingsHubScreen(showBookingLinks: true),
      ),
      GoRoute(
        path: RouteNames.masterEditPersonal,
        builder: (context, state) {
          // Phase 664 — `?from=setup&section=about`: a setup-hub task.
          // Anything else renders today's full form.
          final bool fromSetup = RouteNames.isFromSetup(state.uri);
          final PersonalInfoSection section = fromSetup
              ? switch (state.uri.queryParameters[RouteNames
                    .setupSectionParam]) {
                  RouteNames.setupSectionAbout => PersonalInfoSection.about,
                  _ => PersonalInfoSection.all,
                }
              : PersonalInfoSection.all;
          final AppLocalizations l10n = AppLocalizations.of(context);
          return PersonalInfoEditScreen(
            fromSetup: fromSetup,
            section: section,
            // M679 (R-b): Instagram lives under the title in Settings
            // «Особисті дані» (INDEPENDENT_MASTER). The setup-hub `about`
            // section always shows it regardless.
            showInstagram: !fromSetup,
            intro: switch (section) {
              PersonalInfoSection.about => SetupTaskIntro(
                title: l10n.setupHubAboutIntroTitle,
                lead: l10n.setupHubAboutIntroLead,
              ),
              PersonalInfoSection.all => null,
            },
          );
        },
      ),
      // M679 (D1) — the old «Контакти» leaf: a redirect to «Вхід і безпека»
      // for one release, then removed.
      GoRoute(
        path: RouteNames.masterEditContacts,
        redirect: (context, state) => RouteNames.settingsSignInMethods,
      ),
      GoRoute(
        path: RouteNames.masterEditLocation,
        builder: (context, state) => const LocationEditScreen(),
      ),
      // mobile-security LOW (Phase 351 audit-fix cycle 1) — the deleted
      // `/master/received-reviews` route («Мої відгуки», the old
      // `RouteNames.masterReceivedReviews` / `MasterReceivedReviewsScreen`,
      // D11) used to fall through to go_router's generic not-found page for
      // any stale bookmark / deep link / push notification carrying the old
      // path. Redirect the exact legacy literal to
      // [RouteNames.masterProfile] — the SAME screen the deleted route's
      // content now lives on inline (its «Відгуки» tab, D15). No new
      // deep-link scheme is invented: there is no existing `?tab=`
      // mechanism to pre-select a tab (`ProfileTabSelection` always opens on
      // «Про себе»), so this lands on the profile itself, not a specific
      // tab.
      //
      // A `redirect:`-only `GoRoute` (no `builder:`) is valid — go_router's
      // own assertion only requires ONE of `redirect`/`builder`/`pageBuilder`
      // (see `GoRoute`'s constructor asserts). Returning a new location
      // re-enters the FULL router redirect chain, including the top-level
      // `authRedirect` at the top of this function — so an unauthenticated
      // session still lands on `/login`, and any role OTHER than
      // INDEPENDENT_MASTER still lands on its OWN role home, exactly as it
      // already does for every other `/master/*` path. This grants no access
      // the `/master/*` prefix didn't already grant.
      GoRoute(
        path: '/master/received-reviews',
        redirect: (context, state) => RouteNames.masterProfile,
      ),
      // SALON_MASTER's own personal-profile surface — fixes the "blank home"
      // landing bug (see `role_home.dart`). This is the `roleHomePath` landing,
      // a tab root like `RouteNames.masterProfile` (phase 752: [_tabRoot]).
      // 2026-09-13 audit (M2, mobile-perf MEDIUM) — the SALON_MASTER's three
      // bottom-nav tab roots live INSIDE one [ShellRoute] so the
      // `serviceTargetProvider` override (and therefore the `keepAlive`
      // catalogue cached under it) survives a tab switch.
      //
      // `VelvetBottomNavBar` navigates with `context.go`
      // (`velvet_bottom_nav_bar.dart`), which REPLACES the stack. With
      // `/staff/services` a flat `GoRoute`, its `ProviderScope` — created
      // inside `_SalonMasterOwnServicesRoute._resolved` — unmounted on every
      // tab tap, disposing the scoped `masterServiceCatalogProvider`
      // (`keepAlive` is per-container, not global) and re-firing
      // `GET /salons/{s}/masters/{m}/services` on every return to tile 0. The
      // INDEPENDENT_MASTER paid nothing for the same journey because its
      // catalogue lives in the ROOT container.
      //
      // `ShellRoute` is the only construct whose builder genuinely wraps the
      // child Navigator — the identical reasoning (and wording) the
      // `/salons/:salonId/manage/staff/:memberId/services` shell at `:1270`
      // already documents: go_router contributes each matched route as a
      // SIBLING `Page`, so a parent `GoRoute` builder is never an ancestor of
      // its children.
      //
      // The flat-guard convention is preserved: the `ShellRoute` declares no
      // `path` and no `redirect`, so it contributes no ancestor guard, and the
      // global `authRedirect` still resolves each leaf's own `/staff/*` path
      // exactly as before. The three leaves keep their own full paths, so
      // every `RouteNames.salonMaster*` literal, every `context.go` target and
      // every deep link are unchanged.
      //
      // `/staff/settings` and `/staff/edit/*` stay OUTSIDE: they are pushed
      // drill-ins, not tabs, and the shell's page simply stays below them in
      // the stack.
      ShellRoute(
        // Phase 752 (D1) — a [TabRootPage] like the owner shell's, so the
        // login → `/staff/profile` `go` does not slide the bar.
        pageBuilder: (context, state, child) =>
            _tabRootPage(state, _SalonMasterTabsShell(child: child)),
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.salonMasterProfile,
            pageBuilder: _tabRoot(
              (context, state) => const SalonMasterProfileScreen(),
            ),
          ),
          // Phase 309 — «Графік роботи» read-only view for a SALON_MASTER.
          // Reuses [MasterScheduleScreen] VERBATIM (see `route_names.dart`'s
          // [RouteNames.salonMasterSchedule] doc). Still a top-level tab root
          // path (a `VelvetBottomNavBar` nav-tile precondition — see that
          // widget's `_routeFor` doc): the shell above adds no path segment.
          // A tab root ([_tabRoot]), like [RouteNames.masterSchedule].
          // No `?date=` handling (D2 — no producer for this role exists).
          GoRoute(
            path: RouteNames.salonMasterSchedule,
            pageBuilder: _tabRoot(
              (context, state) => const MasterScheduleScreen(),
            ),
          ),
          // Phase 321 — «Послуги» read-only view for a SALON_MASTER. Reuses
          // [ServicesListScreen] VERBATIM behind the `SalonMasterTarget`
          // scope the shell installs — see
          // [RouteNames.salonMasterServices]'s doc and
          // [_SalonMasterOwnServicesRoute] below.
          GoRoute(
            path: RouteNames.salonMasterServices,
            pageBuilder: _tabRoot(
              (context, state) => const _SalonMasterOwnServicesRoute(),
            ),
          ),
          // Phase 330 — «Записи» read-only view for a SALON_MASTER. Reuses
          // [MasterBookingsScreen] VERBATIM (see `route_names.dart`'s
          // [RouteNames.salonMasterBookings] doc): the read-only behaviour is
          // phase 328's `bookingCreationEnabledProvider` /
          // `bookingTransitionsEnabledProvider`, both session-derived, not
          // anything asserted here. The parameters passed below are purely
          // WHERE this mount's own navigation lands — every one of them is
          // additive and defaults to the `/master/*` literal, so the
          // `/master/bookings` registration further up is untouched.
          //
          // A tab root, like its three siblings: the shell adds no path
          // segment, so `/staff/bookings` is still a top-level path and
          // `VelvetBottomNavBar`'s `context.go` precondition holds.
          //
          // `canAddWorkingHours: false` — the "no working hours" empty state
          // is a COMMON landing for an invited master (the salon owns their
          // schedule), and its «Додати робочі години» CTA is a schedule WRITE
          // `scheduleEditableProvider` has denied this role since phase 309.
          // Structural, at the route, exactly like `writable: false` on
          // `/staff/services` above.
          GoRoute(
            path: RouteNames.salonMasterBookings,
            pageBuilder: _tabRoot(
              (context, state) => const MasterBookingsScreen(
                detailRouteBuilder: RouteNames.salonMasterBookingDetail,
                archiveRoute: RouteNames.salonMasterBookingsArchive,
                navServicesRoute: RouteNames.salonMasterServices,
                navScheduleRoute: RouteNames.salonMasterSchedule,
                navProfileRoute: RouteNames.salonMasterProfile,
                navBookingsRoute: RouteNames.salonMasterBookings,
                navClientsRoute: RouteNames.salonMasterClients,
                canAddWorkingHours: false,
              ),
            ),
          ),
          // M509 — «Клієнти» for a SALON_MASTER: `GET /masters/me/clients`
          // (the master's OWN clients), never the salon endpoint. A tab root
          // in the shell like its four siblings; the `/staff/*` prefix gate
          // fences it to SALON_MASTER.
          GoRoute(
            path: RouteNames.salonMasterClients,
            pageBuilder: _tabRoot(
              (context, state) => const ClientsScreen(
                scope: ClientListScope.me(),
                cardBase: RouteNames.salonMasterClients,
                bottomNavBar: VelvetBottomNavBar(
                  activeIndex: kMasterClientsNavTab,
                  servicesRoute: RouteNames.salonMasterServices,
                  scheduleRoute: RouteNames.salonMasterSchedule,
                  profileRoute: RouteNames.salonMasterProfile,
                  bookingsRoute: RouteNames.salonMasterBookings,
                  clientsRoute: RouteNames.salonMasterClients,
                ),
              ),
            ),
          ),
        ],
      ),
      // M509/M510 — the SALON_MASTER's client card + «Рейтинг клієнта». Outside
      // the tabs shell like `/staff/settings`: a pushed drill-in.
      GoRoute(
        path: '${RouteNames.salonMasterClients}/user/:userId',
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['userId'],
          (ids) => ClientCardScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.registered(ids[0]),
            cardBase: RouteNames.salonMasterClients,
            bookingRoute: RouteNames.salonMasterBookingDetail,
            backFallbackRoute: RouteNames.salonMasterClients,
          ),
        ),
      ),
      GoRoute(
        path: '${RouteNames.salonMasterClients}/user/:userId/rating',
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['userId'],
          (ids) => ClientRatingScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.registered(ids[0]),
            backFallbackRoute: RouteNames.clientCardUser(
              RouteNames.salonMasterClients,
              ids[0],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '${RouteNames.salonMasterClients}/guest/:bookingId',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => ClientCardScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.guest(bookingId),
            cardBase: RouteNames.salonMasterClients,
            bookingRoute: RouteNames.salonMasterBookingDetail,
            backFallbackRoute: RouteNames.salonMasterClients,
          ),
        ),
      ),
      GoRoute(
        path: '${RouteNames.salonMasterClients}/guest/:bookingId/rating',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bookingId) => ClientRatingScreen(
            scope: const ClientListScope.me(),
            client: ClientRef.guest(bookingId),
            backFallbackRoute: RouteNames.clientCardGuest(
              RouteNames.salonMasterClients,
              bookingId,
            ),
          ),
        ),
      ),
      // ═══════════════════════════════════════════════════════════════════
      // Phase 379 (24.1b) — the SALON_OWNER's «master mode» tab set
      // (`/owner/master/*`). The owner-as-master counterpart of the `/staff/*`
      // shell above, reusing the SAME [_SalonMasterTabsShell] with
      // `role: UserRole.salonOwner` so 380's «Послуги» tab gets the owner's
      // own `SalonMasterTarget` scope from `/masters/me` exactly as
      // `/staff/services` does. Admission is the `/owner/master/` prefix gate
      // in `auth_redirect.dart` (SALON_OWNER only).
      //
      // SYSTEM BACK is TAB-AWARE (decision 2026-10-08). A tab root here is a
      // `go` target (the nav tiles and every entry use `context.go`), so the
      // stack under it is empty and a bare system back / predictive back
      // would EXIT the app. The [PopScope] makes it do exactly what that
      // tab's top-left back does:
      //   * «Профіль» (`ownerMasterProfile`) — the labelled «‹ Салон» pill:
      //     `go(salonHome)`, the last-visited-salon resolver;
      //   * «Послуги» / «Графік» / «Записи» — the plain icon-only arrow
      //     (`popOrGo`): pop if possible, else
      //     `go(ownerMasterProfile)` — never straight to the salon.
      // `canPop` follows the router, so a genuinely pushed page underneath
      // (the archive, should a future entry ever push) still pops normally. Phase 380's
      // services setup/edit drill-ins live INSIDE this shell (they need its
      // service-target scope): pushed onto the shell's own Navigator, so back
      // pops them to the list. Later drill-ins (weekly editor, booking
      // detail) are root-navigator pages that pop past this scope untouched.
      //
      // 380/381/383 add their tabs here. The only dynamic segment is
      // `services/:serviceId/edit` (380); it cannot shadow `services/setup`
      // (different segment count) — see that registration below.
      ShellRoute(
        // Phase 752 (D1) — the shell page itself is a [TabRootPage], so the
        // salon «Профіль» tab → master mode (a `go`) does not slide the bar.
        pageBuilder: (context, state, child) => _tabRootPage(
          state,
          PopOrGoScope(
            fallback: state.uri.path == RouteNames.ownerMasterProfile
                ? RouteNames.salonHome
                : RouteNames.ownerMasterProfile,
            child: _SalonMasterTabsShell(
              role: UserRole.salonOwner,
              child: child,
            ),
          ),
        ),
        routes: <RouteBase>[
          // M509 — «Клієнти» in owner master mode: the SALON endpoint narrowed
          // to the owner's OWN master row (`masterId`, B507 D2) — never the
          // whole-salon roster the shell's «Клієнти» tab shows. Behind
          // [_OwnMasterRowGate] so the screen never mounts before the row
          // resolves. Its card routes are the salon-scoped ones
          // (`/salons/:salonId/clients/...?masterId=`).
          GoRoute(
            path: RouteNames.ownerMasterClients,
            pageBuilder: _tabRoot(
              (context, state) => _OwnMasterRowGate(
                role: UserRole.salonOwner,
                bottomNavBar: _kOwnerMasterNavBars[kMasterClientsNavTab],
                builder:
                    (
                      BuildContext context,
                      WidgetRef ref,
                      String salonId,
                      String masterId,
                    ) => ClientsScreen(
                      scope: ClientListScope.salon(
                        salonId: salonId,
                        masterId: masterId,
                      ),
                      cardBase: RouteNames.salonClients(salonId),
                      bottomNavBar: _kOwnerMasterNavBars[kMasterClientsNavTab],
                    ),
              ),
            ),
          ),
          GoRoute(
            path: RouteNames.ownerMasterProfile,
            pageBuilder: _tabRoot((context, state) {
              final AppLocalizations l10n = AppLocalizations.of(context);
              return OwnerOwnProfileScreen(
                bottomNavBar: _kOwnerMasterNavBars[kMasterProfileNavTab],
                backLabel: l10n.ownerMasterModeBack,
                backSemanticLabel: l10n.ownerMasterModeBackSemantics,
                onBack: () => context.go(RouteNames.salonHome),
              );
            }),
          ),
          // Phase 380 (24.1c) — «Послуги»: the owner's OWN master-row
          // services, read through the shell's
          // `ServiceTarget.salonMaster(primarySalonId, ownerMasterId)` scope
          // and WRITABLE (backend 345 pins owner-row writes 2xx). The SAME
          // [_SalonMasterOwnServicesRoute] `/staff/services` mounts, widened
          // additively — never a second builder.
          GoRoute(
            path: RouteNames.ownerMasterServices,
            pageBuilder: _tabRoot((context, state) {
              return _SalonMasterOwnServicesRoute(
                role: UserRole.salonOwner,
                writableIfCanManage: true,
                setupRoute: RouteNames.ownerMasterServiceSetup,
                editRouteBuilder: RouteNames.ownerMasterServiceEdit,
                // Plain icon-only arrow (decision 2026-10-08): the list's own
                // `_handleBack` pops if it can, else goes to this fallback —
                // the same pop-or-profile as the tab back arrows (`popOrGo`).
                showBack: true,
                backFallbackRoute: RouteNames.ownerMasterProfile,
                bottomNavBar: _kOwnerMasterNavBars[0],
                // Phase 388 (24.5a) — same `?expandCategory=` contract as
                // `/services`, through the ONE shared parser.
                initialExpandCategory: _expandCategoryParam(state),
              );
            }),
          ),
          // Phase 381 (24.1d) — «Графік»: the owner's OWN master-row
          // schedule (primary salon) in the SAME [MasterScheduleScreen] every
          // other mount uses, scoped `ScheduleScope.salonMaster(primarySalonId,
          // ownerMasterId)` so every read/write hits the owner's OWN master
          // row — `/api/v1/masters/{masterId}/weekly-schedules` and
          // `/api/v1/masters/{masterId}/overrides` ([HttpScheduleRepository]),
          // server-gated by backend 345's `canManageMasterSchedule` — never
          // the INDEPENDENT_MASTER "me" scope `ownScheduleScopeProvider`
          // would give an owner (an empty id).
          // Editability is the unchanged `scheduleEditable` owner arm (owner
          // manages the salon + own row is on its roster as a master). The
          // weekly editor is the screen's own push to the owner-admitted
          // `salonManageStaffScheduleWeekly` root page, so back returns here.
          // [_OwnMasterRowGate] resolves the ids (loading skeleton / error +
          // retry) exactly as the «Послуги» leaves do.
          //
          // Phase 381 audit (perf MEDIUM) — mirrors phase 380's services
          // gate: while either editability input is still pending (owner's
          // `mySalonsProvider` loading, or the roster loading with no value)
          // the SAME loading skeleton renders instead of the screen, so it
          // never mounts read-only and then flips editable. A roster ERROR
          // is a verdict, not pending: the screen renders fail-closed.
          GoRoute(
            path: RouteNames.ownerMasterSchedule,
            pageBuilder: _tabRoot((context, state) {
              return _OwnMasterRowGate(
                role: UserRole.salonOwner,
                bottomNavBar: _kOwnerMasterNavBars[2],
                builder:
                    (
                      BuildContext context,
                      WidgetRef ref,
                      String salonId,
                      String masterId,
                    ) {
                      final bool capabilityPending =
                          !ref.watch(canManageSalonProvider(salonId)) &&
                          ref.watch(canManageSalonPendingProvider);
                      final bool rosterPending = ref.watch(
                        salonManagementProfileProvider(salonId).select(
                          (AsyncValue<SalonManagementProfileData> roster) =>
                              roster.isLoading && !roster.hasValue,
                        ),
                      );
                      if (capabilityPending || rosterPending) {
                        return _GateScaffold(
                          bottomNavBar: _kOwnerMasterNavBars[2],
                          child: const LoadingSkeleton.list(
                            key: Key('owner_master_schedule_loading'),
                          ),
                        );
                      }
                      return MasterScheduleScreen(
                        scope: ScheduleScope.salonMaster(
                          salonId: salonId,
                          masterId: masterId,
                        ),
                        bottomNavBar: _kOwnerMasterNavBars[2],
                        onBack: () =>
                            context.popOrGo(RouteNames.ownerMasterProfile),
                        freeHoursRoute: RouteNames.ownerMasterFreeHours,
                        // SCH-79 — same create `ownerMasterBookings` uses.
                        onCreateBooking: () =>
                            context.pushOnce(RouteNames.ownerMasterBookingNew),
                      );
                    },
              );
            }),
            routes: <RouteBase>[
              // Phase 610 — «Вільні години» of the owner's own master mode: the
              // same [_OwnMasterRowGate] resolves the owner's salon + master row.
              GoRoute(
                path: 'free-hours',
                builder: (context, state) => _OwnMasterRowGate(
                  role: UserRole.salonOwner,
                  builder:
                      (
                        BuildContext context,
                        WidgetRef ref,
                        String salonId,
                        String masterId,
                      ) => FreeHoursScreen(
                        scope: ScheduleScope.salonMaster(
                          salonId: salonId,
                          masterId: masterId,
                        ),
                        backRoute: RouteNames.ownerMasterSchedule,
                      ),
                ),
              ),
            ],
          ),
          // Phase 383 (24.1f) — «Записи»: ONLY the owner's own master-row
          // bookings, in the SAME [MasterBookingsScreen] `/master/bookings`
          // and `/staff/bookings` mount. `asOwnerMaster: true` seeds
          // `BookingsDayQuery.of(asOwnerMaster: true)` → every day/filter
          // query and the booked-day dots carry `?asMaster=true` (backend
          // 354). Detail reuses the owner-admitted `/salon/bookings/:id`
          // (a root-navigator push, so back returns here).
          //
          // Behind [_OwnMasterRowGate] so the screen never mounts while the
          // shell's `serviceTargetProvider` is still `null`: the filter
          // sheet's «Послуга» options come from `masterServiceCatalogProvider`
          // (scoped on `serviceRepository`), which under a null target would
          // fire the INDEPENDENT_MASTER `/independent-masters/me/services`
          // for an owner. With the target resolved it lists the owner-row
          // services, so the filter stays on (no `showServiceFilter: false`).
          //
          // `canAddWorkingHours: true` — the owner edits their own row's
          // schedule (381); the CTA aims at [navScheduleRoute], i.e.
          // `/owner/master/schedule` (its `?date=` is ignored there).
          GoRoute(
            path: RouteNames.ownerMasterBookings,
            pageBuilder: _tabRoot((context, state) {
              return _OwnMasterRowGate(
                role: UserRole.salonOwner,
                bottomNavBar: _kOwnerMasterNavBars[1],
                builder:
                    (
                      BuildContext context,
                      WidgetRef ref,
                      String salonId,
                      String masterId,
                    ) => MasterBookingsScreen(
                      asOwnerMaster: true,
                      // The working-hours window + «no hours» state read the
                      // owner's OWN row schedule — the same scope «Графік»
                      // uses — never the empty own scope an owner resolves.
                      scheduleScope: ScheduleScope.salonMaster(
                        salonId: salonId,
                        masterId: masterId,
                      ),
                      // (+) — decision 2026-10-07: the independent master's
                      // walk-in chain on the owner's OWN row (no master-pick
                      // step), mounted inside this shell below. `/master/*`
                      // would bounce a SALON_OWNER.
                      onCreateBooking: () =>
                          context.pushOnce(RouteNames.ownerMasterBookingNew),
                      // Phase 487 — the empty week-grid tap: the same chain,
                      // seeded with the tapped day + time as `?at=`.
                      onCreateBookingSeeded: (BookingCreateSeed seed) =>
                          context.pushOnce(
                            seed.appendTo(RouteNames.ownerMasterBookingNew),
                          ),
                      detailExtra: salonId,
                      detailRouteBuilder: RouteNames.salonStaffBookingDetail,
                      archiveRoute: RouteNames.ownerMasterBookingsArchive,
                      navServicesRoute: RouteNames.ownerMasterServices,
                      navScheduleRoute: RouteNames.ownerMasterSchedule,
                      navProfileRoute: RouteNames.ownerMasterProfile,
                      bottomNavBar: _kOwnerMasterNavBars[1],
                      onBack: () =>
                          context.popOrGo(RouteNames.ownerMasterProfile),
                    ),
              );
            }),
          ),
          // Phase 383 (24.1f) — the owner's own-row «Архів». A literal with
          // no dynamic sibling under `/owner/master/bookings/`. Inside the
          // shell for the same scoped service catalogue as the list above.
          // Pushed from the list's header, so the screen's own `pop` back
          // returns to it.
          GoRoute(
            path: RouteNames.ownerMasterBookingsArchive,
            builder: (context, state) => _OwnMasterRowGate(
              role: UserRole.salonOwner,
              builder:
                  (
                    BuildContext context,
                    WidgetRef ref,
                    String salonId,
                    String masterId,
                  ) => MasterArchiveScreen(
                    asOwnerMaster: true,
                    backFallbackRoute: RouteNames.ownerMasterProfile,
                    detailRouteBuilder: RouteNames.salonStaffBookingDetail,
                    reviewRouteBuilder: RouteNames.salonStaffClientReview,
                    // Same `extra` contract as the «Записи» list push above:
                    // an archive-opened detail's write must drop the salon
                    // board dots too.
                    detailExtra: salonId,
                  ),
            ),
          ),
          // Phase 383 (24.1f, decision 2026-10-07) — «Новий запис» on the
          // owner's OWN master row: the SAME walk-in chain `/master/bookings/
          // new` mounts (guest → services → `/booking/slots` → confirm →
          // success), never the salon wizard's master-pick step.
          //
          // INSIDE this shell on purpose (no root `parentNavigatorKey`): the
          // service step lists `servicesListProvider`, scoped on the shell's
          // `ServiceTarget.salonMaster(salonId, ownerRowId)` override — on the
          // root navigator it would list `/independent-masters/me/services`.
          // The slot/confirm/success pages are root routes that take the
          // master id explicitly, so they need no scope.
          //
          // No role guard of its own: the `/owner/master/` prefix gate in
          // `auth_redirect.dart` (SALON_OWNER only) already covers both, and
          // `/master/bookings/new` keeps `independentMasterOnlyGuard`.
          // Literal-only: `/owner/master/bookings/` has no dynamic sibling,
          // and `ownerMasterBookings` has no children, so `new` is matched
          // here and `archive` above — `owner_master_bookings_route_
          // shadowing_test.dart` pins both.
          GoRoute(
            path: RouteNames.ownerMasterBookingNew,
            pageBuilder: (context, state) => MaterialPage<void>(
              fullscreenDialog: true,
              // M553 D1 — the owner's salon clients (never `/masters/me`,
              // which 403s for an owner). A Consumer so the picker appears
              // once the owner's profile resolves the salon id; until then
              // the step renders exactly as before (no picker).
              child: Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? _) {
                  // Select the salon id alone (not the whole
                  // [_OwnMasterIds] record) so a profile refresh's
                  // `isLoading`/error flips don't rebuild the step.
                  final String? salonId = ref.watch(
                    masterProfileProvider.select(
                      (AsyncValue<Master> async) =>
                          _selectOwnMasterIds(async).salonId,
                    ),
                  );
                  return WalkInGuestStepScreen(
                    servicesRoute: RouteNames.ownerMasterBookingNewServices,
                    // Phase 487 — see `/master/bookings/new`.
                    seed: _createSeedOf(state),
                    onPickClient: salonId == null || salonId.isEmpty
                        ? null
                        : walkInClientPicker(
                            ClientListScope.salon(salonId: salonId),
                          ),
                    // M543 D3 — typed-extra parity; not bound from a card.
                    initialPrefill: walkInPrefillOf(state),
                  );
                },
              ),
            ),
            routes: [
              // Same `extra` contract as `/master/bookings/new/services`: a
              // missing/wrong-typed `extra` (a direct deep link) bounces to
              // the guest step. Behind [_OwnMasterRowGate] so the service
              // list never builds while the shell's target is still `null`.
              GoRoute(
                path: 'services',
                redirect: (context, state) => state.extra is WalkInGuest
                    ? null
                    : RouteNames.ownerMasterBookingNew,
                builder: (context, state) {
                  final Object? extra = state.extra;
                  if (extra is! WalkInGuest) {
                    return const _MissingRouteExtra(
                      fallbackRoute: RouteNames.ownerMasterBookingNew,
                    );
                  }
                  final WalkInGuest guest = extra;
                  return _OwnMasterRowGate(
                    role: UserRole.salonOwner,
                    builder:
                        (
                          BuildContext context,
                          WidgetRef ref,
                          String salonId,
                          String masterId,
                        ) => WalkInServiceStepScreen(
                          guest: guest,
                          // Phase 487 — `?at=` forwarded by the guest step.
                          seed: _createSeedOf(state),
                          // «Готово» returns to the owner's own «Записи»;
                          // `go(masterBookings)` would bounce a SALON_OWNER.
                          returnRoute: RouteNames.ownerMasterBookings,
                        ),
                  );
                },
              ),
            ],
          ),
          // Setup + edit are SIBLINGS INSIDE this shell (not root-navigator
          // drill-ins): they must read the SAME `serviceTargetProvider`
          // override — a POST/PUT/DELETE outside it would hit the
          // INDEPENDENT_MASTER `/masters/me/services` endpoints — and an edit
          // delete's `invalidateMasterServiceCatalogues` must land in the
          // list's container. The identical reasoning as the salon-manage
          // services ShellRoute's D2 note. Pushed from the list, they stack on
          // the shell's own Navigator and pop back to it.
          //
          // `setup` (literal, 4 segments) and `:serviceId/edit` (dynamic, 5)
          // cannot shadow each other in either order — go_router matches the
          // whole pattern. Only a same-length dynamic peer (a future
          // `services/:serviceId`) would, and it must then follow `setup`.
          // `owner_master_services_route_resolution_test.dart` pins the
          // resolved screen TYPE and scope, not an ordering.
          GoRoute(
            path: RouteNames.ownerMasterServiceSetup,
            builder: (context, state) => _OwnMasterRowGate(
              role: UserRole.salonOwner,
              builder:
                  (
                    BuildContext context,
                    WidgetRef ref,
                    String salonId,
                    String masterId,
                  ) => _SalonManageServiceSetupRoute(
                    salonId: salonId,
                    exitRoute: RouteNames.ownerMasterServices,
                    // Phase 670 (D1) — `?from=setup`: the salon setup hub
                    // opened this screen; the full master page + intro, success
                    // pops `true`. Absent → byte-identical to before.
                    fromSetup: RouteNames.isFromSetup(state.uri),
                  ),
            ),
          ),
          GoRoute(
            path: '${RouteNames.ownerMasterServices}/:serviceId/edit',
            // No empty-id redirect: `:serviceId` never matches an empty
            // segment (go_router's `[^/]+`), so `services//edit` is a
            // router-level no-match -> `onException` -> role home.
            builder: (context, state) =>
                pathIdsGuarded(state, <String>['serviceId'], (ids) {
                  final String serviceId = ids[0];
                  return _OwnMasterRowGate(
                    role: UserRole.salonOwner,
                    builder:
                        (
                          BuildContext context,
                          WidgetRef ref,
                          String salonId,
                          String masterId,
                        ) => _SalonManageServiceEditRoute(
                          salonId: salonId,
                          serviceId: serviceId,
                          backFallbackRoute: RouteNames.ownerMasterProfile,
                        ),
                  );
                }),
          ),
        ],
      ),
      // ═══════════════════════════════════════════════════════════════════
      // Phase 330 / 332 — the SALON_MASTER's «Записи» DRILL-INS.
      //
      // Deliberately OUTSIDE the `ShellRoute` above, mirroring `/staff/
      // settings` and `/staff/edit/*`: these are pushed pages, not tabs. A
      // nested child of a shell leaf would be contributed to the SHELL's own
      // Navigator, which is what breaks `ModalRoute.impliesAppBarDismissal`
      // (see `_SalonManageServicesListRoute`'s `showBack` comment for the
      // concrete failure that shipped as). Registered flat, they push onto
      // the ROOT navigator and pop straight back to the tab underneath —
      // which is also what makes each one exactly ONE match, the property
      // [RouteNames.clientReview]'s own standalone registration exists for.
      //
      // ⚠ DECLARATION ORDER IS THE ONLY THING THAT RESOLVES THESE.
      // `/staff/bookings/:bookingId` matches the literal `/staff/bookings/
      // archive` perfectly happily, with `bookingId == 'archive'`. go_router
      // matches siblings in declaration order and takes the FIRST hit, so
      // `archive` MUST be declared first — the same rule `archive` / `new` /
      // `:bookingId` obey one subtree up under [RouteNames.masterBookings].
      // Pinned by `test/routing/salon_master_bookings_route_shadowing_test
      // .dart`, which asserts the resolved page TYPE (not the location
      // string — a path assertion passes while the wrong screen renders).
      // ═══════════════════════════════════════════════════════════════════
      //
      // Phase 332 — /staff/bookings/archive. Reuses [MasterArchiveScreen]
      // VERBATIM; «Виконано» is gated off `bookingTransitionsEnabledProvider`
      // inside that screen, so nothing about read-only-ness is asserted here.
      // Not optional for this track: a COMPLETED booking is where
      // `providerCanReviewClient` turns true, and the archive is where a
      // salon master's COMPLETED bookings live.
      GoRoute(
        path: RouteNames.salonMasterBookingsArchive,
        builder: (context, state) => const MasterArchiveScreen(
          backFallbackRoute: RouteNames.salonMasterBookings,
          detailRouteBuilder: RouteNames.salonMasterBookingDetail,
          reviewRouteBuilder: RouteNames.salonMasterClientReview,
        ),
      ),
      // Phase 330 — /staff/bookings/:bookingId. The SAME
      // [BookingDetailScreen] the CLIENT and INDEPENDENT_MASTER routes
      // render; the viewer side is still resolved from the session
      // (`booking_viewer_role.dart`, locked decision D5), never from this
      // route. `clientReviewRouteBuilder` only re-aims the ONE push that
      // would otherwise leave the `/staff/*` subtree.
      //
      // Declared AFTER `archive` above — see the ordering banner.
      GoRoute(
        path: '${RouteNames.salonMasterBookings}/:bookingId',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bid) => BookingDetailScreen(
            bookingId: bid,
            backFallbackRoute: RouteNames.salonMasterBookings,
            clientReviewRouteBuilder: RouteNames.salonMasterClientReview,
            onUnavailable: notificationUnavailableHandler(context, state),
            // The client strip opens the salon master's own client card.
            clientCardBase: (_) => RouteNames.salonMasterClients,
            openedFromClientCard: openedFromClientCard(state),
          ),
        ),
      ),
      // Phase 330 — /staff/bookings/:bookingId/review, the SALON_MASTER's
      // «ВІДГУК ПРО КЛІЄНТА». B547 / REV-D06: the master who performed the
      // booking rates its client when the salon has not yet (one salon-side
      // rating per booking); there is no notification (NTF-D07), so this
      // route is reached from the booking-detail CTA and the archive «Відгук»
      // slot. The `/staff/*` role gate (`auth_redirect.dart`) still applies;
      // without this counterpart the CTA would bounce off the `/master/*`
      // gate. Same `extra`-carries-the-entry-point contract as
      // [RouteNames.clientReview]'s registration — see that route's comment
      // for why an absent/unexpected `extra` falls back to `bookingDetail`.
      GoRoute(
        path: '${RouteNames.salonMasterBookings}/:bookingId/review',
        builder: (context, state) => bookingIdGuarded(
          state,
          (bid) => LeaveClientFeedbackScreen(
            bookingId: bid,
            entry: switch (state.extra) {
              final ClientReviewEntry entry => entry,
              _ => ClientReviewEntry.bookingDetail,
            },
            // M569 — the compose strip opens the salon master's own card.
            clientCardBase: (_) => RouteNames.salonMasterClients,
          ),
        ),
      ),
      // Settings hub reached from the profile's trailing `tune_rounded`
      // action. REUSE-FIRST: the SAME [SettingsHubScreen] widget
      // `RouteNames.masterMenu` renders, via its additive
      // `showLocation`/`personalInfoRoute`/`fallbackHomeRoute` params — see
      // that widget's own class doc.
      GoRoute(
        path: RouteNames.salonMasterSettings,
        builder: (context, state) => const SettingsHubScreen(
          showLocation: false,
          personalInfoRoute: RouteNames.salonMasterEditPersonal,
          fallbackHomeRoute: RouteNames.salonMasterProfile,
        ),
      ),
      // «Особисті дані» edit for a SALON_MASTER — reuses [PersonalInfoEditScreen]
      // VERBATIM (see `route_names.dart`'s [RouteNames.salonMasterEditPersonal]
      // doc for why this is a second route registration rather than a widened
      // `/master/edit/personal` guard).
      GoRoute(
        path: RouteNames.salonMasterEditPersonal,
        builder: (context, state) => const PersonalInfoEditScreen(),
      ),
      // M679 (D1) — the old SALON_MASTER «Контакти» leaf: a redirect to
      // «Вхід і безпека» for one release, then removed.
      GoRoute(
        path: RouteNames.salonMasterEditContacts,
        redirect: (context, state) => RouteNames.settingsSignInMethods,
      ),
      // CLIENT settings hub + per-section edit pages. Mirror the master
      // /master/menu + /master/edit/* block above but for the CLIENT role.
      // Pushed from the home-hub burger icon; all three edit pages PATCH
      // /users/me via ClientProfileRepository. Role-gated to CLIENT in
      // [authRedirect] (the /client/* prefix). MaterialPage (builder:) so the
      // theme's CupertinoPageTransitionsBuilder installs the swipe-back gesture.
      GoRoute(
        path: RouteNames.clientMenu,
        builder: (context, state) => const ClientSettingsHubScreen(),
      ),
      GoRoute(
        path: RouteNames.clientEditPersonal,
        builder: (context, state) => const ClientPersonalInfoEditScreen(),
      ),
      // M679 (D1) — the old CLIENT «Контакти» leaf: a redirect to «Вхід і
      // безпека» for one release, then removed.
      GoRoute(
        path: RouteNames.clientEditContacts,
        redirect: (context, state) => RouteNames.settingsSignInMethods,
      ),
      GoRoute(
        path: RouteNames.clientEditLocation,
        builder: (context, state) => const ClientLocationEditScreen(),
      ),
      // Phase 5.2 — Service catalogue (INDEPENDENT_MASTER).
      // Phase 6.x — `expandCategory` query param: when present, the matching
      // category section is pre-expanded and all others start collapsed. Passed
      // from profile category cards via context.push('/services?expandCategory=SLUG').
      // [_tabRoot]: a MaterialPage, so a push entry keeps the theme's left-edge
      // swipe-back gesture.
      GoRoute(
        path: RouteNames.services,
        pageBuilder: _tabRoot((context, state) {
          return ServicesListScreen(
            initialExpandCategory: _expandCategoryParam(state),
          );
        }),
      ),
      // Service setup (INDEPENDENT_MASTER) — the ONE "add services" surface,
      // reached from both the services-list empty state and the «Додати
      // послугу» FAB. (The Phase 5.3 single-create form at /services/create was
      // removed when the two flows collapsed onto this screen.)
      // Uses MaterialPage so swipe-back works on the push stack.
      GoRoute(
        path: RouteNames.serviceSetup,
        builder: (context, state) {
          // Phase 663 (D4) — `?from=setup`: the setup hub opened this screen;
          // success pops `true` and the hub's headline/lead sits under the bar.
          final bool fromSetup = RouteNames.isFromSetup(state.uri);
          final AppLocalizations l10n = AppLocalizations.of(context);
          return ServiceSetupScreen(
            fromSetup: fromSetup,
            intro: fromSetup
                ? SetupTaskIntro(
                    title: l10n.setupHubServicesIntroTitle,
                    lead: l10n.setupHubServicesIntroLead,
                  )
                : null,
          );
        },
      ),
      // Phase 5.4 — Service edit form (INDEPENDENT_MASTER).
      // Parameterised route — extracts `id` from the path. go_router compiles
      // `:id` to `[^/]+`, so an empty segment (`/services//edit`) never
      // matches here: it is a router-level no-match, sent to the role home by
      // `appRouter`'s `onException`. (The former empty-id redirect was dead.)
      // Uses MaterialPage so swipe-back works on the push stack.
      GoRoute(
        path: '/services/:id/edit',
        builder: (context, state) => pathIdsGuarded(
          state,
          <String>['id'],
          (ids) => ServiceEditScreen(
            id: ids[0],
            backFallbackRoute: RouteNames.services,
          ),
        ),
      ),
      // Phase 6.2 — the legacy `/master/working-hours` editor route
      // (WorkingHoursScreen) was retired: it wrote the deprecated `working_hours`
      // table (no longer bookable) and nothing in the app navigates to it. The
      // Календар tile lands on [masterSchedule] and the weekly-template edit path
      // is [scheduleWeeklyEditor] (WeeklyTemplateEditorScreen). The route was
      // orphaned but still deep-link-reachable, so it is removed here to drop a
      // dead surface. The WorkingHoursScreen widget itself is kept (its existing
      // widget tests pump it directly); the [RouteNames.workingHours] constant is
      // also retained because the SEC role-gate regression tests in
      // auth_redirect_test.dart use it as a representative `/master/*` location.
      // Phase 15.2 — Master schedule («Графік роботи»), the Календар tile's
      // destination. Auth-guarded by the global redirect.
      //
      // [_tabRoot] (phase 752): instant when reached by `go`, the theme's slide
      // and left-edge swipe-back when pushed.
      // `?date=yyyy-MM-dd` — pre-selects a date instead of today (see
      // `RouteNames.masterSchedule`'s doc). Malformed/absent → `null` →
      // [MasterScheduleScreen] opens on today, unchanged.
      GoRoute(
        path: RouteNames.masterSchedule,
        pageBuilder: _tabRoot((context, state) {
          final String? raw = state.uri.queryParameters['date'];
          DateTime? initialDate;
          if (raw != null) {
            try {
              initialDate = parseApiDate(raw);
            } on FormatException {
              initialDate = null;
            } on ArgumentError {
              // Defence in depth (mobile-security HIGH). `parseApiDate`
              // itself now bound-checks before ever constructing a
              // `DateTime`, so this branch should be unreachable — but this
              // route is reachable from an explicit, component-targeted deep
              // link an attacker fully controls (`MainActivity` is
              // `exported="true"`; see this route's doc), so a second net
              // against `DateTime`'s own `ArgumentError` costs nothing and
              // survives a future regression in that bound check.
              initialDate = null;
            }
          }
          return MasterScheduleScreen(initialDate: initialDate);
        }),
      ),
      // Phase 608 — «Вільні години» (share the free-hours picture). Reached
      // from the share icon in «Графік роботи»'s top bar; `builder:` so the
      // left-edge swipe-back works like the sibling pushed routes.
      GoRoute(
        path: RouteNames.scheduleFreeHours,
        builder: (context, state) => const FreeHoursScreen(),
      ),
      // Phase 15.5 — the REAL weekly-template editor («Робочі дні та години»),
      // graduating the Phase 15.2 [WeeklyTemplateEditorStubScreen] at the same
      // path. It saves via [WeeklyScheduleNotifier] → POST/PUT/DELETE
      // /masters/{id}/weekly-schedules — the Phase 15.5 data path the calendar's
      // effective-schedule read actually resolves against — and invalidates
      // [effectiveScheduleProvider] on success so the calendar repaints. This
      // replaces the dead-end route to the deprecated /master/working-hours
      // editor (which wrote the legacy `working_hours` table, no longer bookable).
      // Uses MaterialPage so the left-edge swipe-back gesture works when pushed
      // from MasterScheduleScreen.
      GoRoute(
        path: RouteNames.scheduleWeeklyEditor,
        builder: (context, state) => WeeklyTemplateEditorScreen(
          fromSetup: RouteNames.isFromSetup(state.uri),
        ),
      ),
      // Phase 15.4 — the per-date override surface graduated to the modal
      // [DayHoursSheet] (opened by the day pencil on `master_schedule_screen`),
      // so this route is no longer a UI destination. It is kept registered
      // (dead but auth-guarded) ONLY because the Phase 15.2 schedule-screen
      // widget test still references `PerDateOverrideStubScreen` at this path;
      // mobile-qa retires both when it authors the 15.4 sheet tests.
      GoRoute(
        path: RouteNames.scheduleDayOverride,
        pageBuilder: (context, state) =>
            _instantPage(state, const PerDateOverrideStubScreen()),
      ),
      // Phase 15.5 — the copy/propagate range surface graduated to the modal
      // [ApplyScheduleSheet] («Період дії графіка»), opened from the weekly
      // editor's tappable active-window card. So this route is no longer a
      // standalone destination: it now lands on the weekly editor (which hosts
      // the apply sheet) instead of the retired `SchedulePropagateStubScreen`,
      // mirroring how the 15.4 override route folded into the day sheet. Kept
      // registered (auth-guarded) for any external/deep-link entry.
      GoRoute(
        path: RouteNames.schedulePropagate,
        pageBuilder: (context, state) =>
            _instantPage(state, const WeeklyTemplateEditorScreen()),
      ),
    ],
  );
  attachAppLinkReplay(ref, router);
  return router;
}

/// Phase 312 (D9) — resolves the [ScheduleScope] for
/// `/salons/:salonId/manage/staff/:memberId/schedule`.
///
/// The normal in-app tap path ([SalonStaffProfileScreen]'s D3 `SettingsRow`)
/// always supplies [extra] pre-resolved as a [ScheduleScope.salonMaster] —
/// `state.extra` is threaded straight through with NO async gap, so
/// [MasterScheduleScreen] renders SYNCHRONOUSLY, no spinner, matching D1's
/// "byte-identical" screen for the common case.
///
/// Only a genuine cold deep link (`extra` absent) falls back to resolving the
/// viewed master id from the roster — [salonManagementProfileProvider]
/// (`salonId`) scanned by [findSalonStaffMember] for the route's `:memberId`,
/// the roster row's real `userId` — OQ-5,
/// ACCEPTED: edit affordances render one frame late there. D1 forbids a
/// resolver spinner (the independent master's own `/schedule` never shows
/// one), so none is added here either — the screen renders immediately with
/// whatever masterId is currently known (`''` while unresolved), and every
/// downstream provider ([scheduleEditableProvider] included) already fails
/// closed on that, exactly like an unresolved "me" session does today.
/// Phase 321 (D3) — the SALON_MASTER's OWN services surface at
/// `/staff/services`. Resolves the viewer's own `salonId` + `masters` ROW id
/// off [masterProfileProvider] — the same "me" read `own_schedule_scope.dart`
/// uses for `/staff/schedule` — and installs a [SalonMasterTarget] over
/// [serviceTargetProvider] for the [ServicesListScreen] subtree, pointing at
/// the read backend phase 310 widened
/// (`GET /salons/{salonId}/masters/{masterId}/services`) to admit a
/// SALON_MASTER reading their own row.
///
/// THE PIN — mirrors `own_schedule_scope.dart`'s header exactly: the role is
/// checked FIRST, before this ever watches [masterProfileProvider].
/// `GET /masters/me` is gated
/// `hasAnyRole('SALON_MASTER','INDEPENDENT_MASTER','SALON_OWNER')`
/// (`MasterController.java:109`), so a role outside that set would 403 the
/// instant this watched it. In practice the `/staff/*` prefix gate in
/// `auth_redirect.dart` (evaluated by `redirect:` before any route builds)
/// already excludes every role but SALON_MASTER from ever reaching this
/// widget — this check is defense-in-depth, proven unreachable rather than
/// load-bearing on its own, and kept for the SAME reason
/// `own_schedule_scope.dart` keeps its ordering: consistency with the one
/// other "resolve my own master row" call site in the app.
///
/// D3 point 3 — a SALON_MASTER always has a `salonId` by construction (a
/// `masters` row with no salon is an INDEPENDENT_MASTER or SALON_OWNER type,
/// never SALON_MASTER). An unresolved profile is a LOADING state; a resolved
/// profile with a missing/empty salonId or master row id is a broken-session
/// ERROR state — NEVER a silently empty list, and NEVER a [ServiceTarget]
/// constructed with an empty id (`HttpServiceRepository._pathSegment` rejects
/// an empty segment — phase 317 D4's identical reasoning for
/// [_SalonManageStaffServicesShell] below).
/// [_SalonMasterOwnServicesRoute]'s selected slice of
/// `AsyncValue<Master>` — only what its `build()` actually reads:
/// `salonId`/`masterId` (via the SAME retained-`.value` rule the un-narrowed
/// watch used to apply directly) plus enough of the loading/error shape to
/// reproduce the three render branches exactly. A Dart record has structural
/// `==`, so `.select` bails out of a rebuild whenever an unrelated `Master`
/// field (name, avatar, bio, …) changes but these don't — mobile-perf LOW,
/// phase 321 follow-up.
typedef _OwnMasterIds = ({
  String? salonId,
  String? masterId,
  bool isLoading,
  Object? error,
});

_OwnMasterIds _selectOwnMasterIds(AsyncValue<Master> async) {
  // `.value` (not `when`) so a same-identity REFRESH of the profile
  // (`ref.invalidate` → `isRefreshing`) keeps the last resolved salon/master
  // ids instead of dropping the scope — the same retained-value rule
  // `_SalonManageStaffServicesShell`'s F3 fix documents.
  //
  // Phase 381 audit (security LOW) — a RELOAD is different: the profile's
  // ONLY watched dependency is the session's user id
  // (`master_profile_notifier.dart`), so `isReloading` means the identity
  // changed (logout of A → login of B) and the retained value is the
  // PREVIOUS user's row. Dropping it makes every consumer (the shell's
  // service target, [_OwnMasterRowGate]) render its loading state instead of
  // scoping a frame at A's (salonId, masterId).
  final Master? retained = async.isReloading ? null : async.value;
  return (
    salonId: retained?.salonId,
    masterId: retained?.id,
    isLoading: async.isLoading,
    error: async.hasError ? async.error : null,
  );
}

/// Phase 379 (24.1b) — the owner master-mode bottom nav, one `const`
/// [VelvetBottomNavBar] per tile, indexed by `activeIndex` (0 services,
/// 1 bookings, 2 schedule, 3 clients, 4 profile — M509 inserted «Клієнти»). `const` so a route-builder pass
/// re-supplies the SAME canonical instance instead of allocating a new one.
/// All four entries live in this ONE declaration, so 380/381/383 add each
/// route override to every entry here.
///
/// Phase 380 adds [VelvetBottomNavBar.servicesRoute], phase 381
/// [VelvetBottomNavBar.scheduleRoute], phase 383
/// [VelvetBottomNavBar.bookingsRoute] — every tile now points at
/// `/owner/master/*`.
const List<VelvetBottomNavBar> _kOwnerMasterNavBars = <VelvetBottomNavBar>[
  VelvetBottomNavBar(
    activeIndex: 0,
    servicesRoute: RouteNames.ownerMasterServices,
    scheduleRoute: RouteNames.ownerMasterSchedule,
    profileRoute: RouteNames.ownerMasterProfile,
    bookingsRoute: RouteNames.ownerMasterBookings,
    clientsRoute: RouteNames.ownerMasterClients,
    showBookingsBadge: true,
    bookingsBadgeAsOwnerMaster: true,
  ),
  VelvetBottomNavBar(
    activeIndex: 1,
    servicesRoute: RouteNames.ownerMasterServices,
    scheduleRoute: RouteNames.ownerMasterSchedule,
    profileRoute: RouteNames.ownerMasterProfile,
    bookingsRoute: RouteNames.ownerMasterBookings,
    clientsRoute: RouteNames.ownerMasterClients,
    showBookingsBadge: true,
    bookingsBadgeAsOwnerMaster: true,
  ),
  VelvetBottomNavBar(
    activeIndex: 2,
    servicesRoute: RouteNames.ownerMasterServices,
    scheduleRoute: RouteNames.ownerMasterSchedule,
    profileRoute: RouteNames.ownerMasterProfile,
    bookingsRoute: RouteNames.ownerMasterBookings,
    clientsRoute: RouteNames.ownerMasterClients,
    showBookingsBadge: true,
    bookingsBadgeAsOwnerMaster: true,
  ),
  VelvetBottomNavBar(
    activeIndex: 3,
    servicesRoute: RouteNames.ownerMasterServices,
    scheduleRoute: RouteNames.ownerMasterSchedule,
    profileRoute: RouteNames.ownerMasterProfile,
    bookingsRoute: RouteNames.ownerMasterBookings,
    clientsRoute: RouteNames.ownerMasterClients,
    showBookingsBadge: true,
    bookingsBadgeAsOwnerMaster: true,
  ),
  VelvetBottomNavBar(
    activeIndex: 4,
    servicesRoute: RouteNames.ownerMasterServices,
    scheduleRoute: RouteNames.ownerMasterSchedule,
    profileRoute: RouteNames.ownerMasterProfile,
    bookingsRoute: RouteNames.ownerMasterBookings,
    clientsRoute: RouteNames.ownerMasterClients,
    showBookingsBadge: true,
    bookingsBadgeAsOwnerMaster: true,
  ),
];

/// The bar of the SALON_MASTER's «Послуги» tab, for the gate states that come
/// before [ServicesListScreen] (which builds the same one itself).
const VelvetBottomNavBar _kStaffServicesNavBar = VelvetBottomNavBar(
  activeIndex: 0,
  servicesRoute: RouteNames.salonMasterServices,
  scheduleRoute: RouteNames.salonMasterSchedule,
  profileRoute: RouteNames.salonMasterProfile,
  bookingsRoute: RouteNames.salonMasterBookings,
  clientsRoute: RouteNames.salonMasterClients,
);

/// Resolves the SALON_MASTER's OWN [ServiceTarget] from [ids], or `null` when
/// the profile has not yet produced a usable `(salonId, masterId)` pair.
///
/// ONE definition, read by BOTH [_SalonMasterTabsShell] (which installs the
/// `serviceTargetProvider` override) and [_SalonMasterOwnServicesRoute] (which
/// decides whether to mount [ServicesListScreen] at all). They must agree
/// exactly: if the leaf mounted the screen while the shell had installed no
/// override, the screen would read the ROOT target and fire the
/// INDEPENDENT_MASTER endpoint for a salon master.
///
/// D4 (phase 317, unchanged) — an empty id is a LOADING/ERROR state, never a
/// call: since phase 316 `HttpServiceRepository._pathSegment` REJECTS an empty
/// segment, so `''` would surface as an `UnknownFailure` rather than a silent
/// 404.
ServiceTarget? _ownMasterServiceTarget(_OwnMasterIds ids) {
  final String? salonId = ids.salonId;
  final String? masterId = ids.masterId;
  if (salonId == null || salonId.isEmpty) return null;
  if (masterId == null || masterId.isEmpty) return null;
  return ServiceTarget.salonMaster(salonId: salonId, masterId: masterId);
}

/// 2026-09-13 audit (M2) — the ONE [ProviderScope] shared by the
/// SALON_MASTER's three bottom-nav tab roots (`/staff/profile`,
/// `/staff/schedule`, `/staff/services`).
///
/// It exists for exactly one reason: `VelvetBottomNavBar` switches tabs with
/// `context.go`, which REPLACES the stack. While `/staff/services` created its
/// own scope, every tab tap disposed the scoped
/// `masterServiceCatalogProvider` and the next return to tile 0 re-fetched
/// `GET /salons/{s}/masters/{m}/services`. Hoisting the scope into the shell —
/// whose builder genuinely wraps the child Navigator — keeps the container
/// alive across the whole tab set, which is what makes `keepAlive` mean
/// anything here. (`keepAlive` is a per-CONTAINER guarantee; the
/// INDEPENDENT_MASTER never paid this cost because its catalogue lives in the
/// root container.)
///
/// ROLE FIRST, exactly as [_SalonMasterOwnServicesRoute] does: a session
/// whose role is not this mount's [role] (SALON_MASTER for `/staff/*`,
/// SALON_OWNER for `/owner/master/*` — phase 379) returns [child] WITHOUT ever
/// watching [masterProfileProvider].
/// Watched through [authUserRoleSettledOrNull] (the STRICT selector) — see the
/// leaf below for why.
///
/// STABLE TREE SHAPE (phase 379 perf LOW) — once the role matches, the shell
/// ALWAYS wraps [child] in the [ProviderScope], overriding with `null` (the
/// provider's own root default) until the profile resolves. Returning [child]
/// bare first and wrapping it later flipped the subtree's shape and forced a
/// rebuild of the whole tab Navigator. The only remaining flip is the role
/// gate above, constant for a settled session.
///
/// An UNRESOLVED PROFILE (`null` override) is not a hole: the only leaf that
/// reads [serviceTargetProvider] is the services tab, and its own gate
/// ([_ownMasterServiceTarget], the same function this shell calls) renders a
/// loading skeleton or an error state rather than mounting
/// [ServicesListScreen]. The other tabs never touch the provider.
///
/// Rebuilding `ProviderScope(overrides: [serviceTargetProvider
/// .overrideWithValue(...)])` does NOT churn the graph: riverpod gates on
/// `newValue != previousState.value` and [ServiceTarget] is `freezed`, so an
/// identical target re-supplied on a rebuild is a no-op.
///
/// Phase 380 (379 perf INFO) — the shell `.select`s the derived
/// [ServiceTarget] itself, not the whole [_OwnMasterIds] record. The record
/// carries `isLoading`/`error`, so a profile REFRESH (loading → data, ids
/// unchanged) used to flip it twice and rebuild this shell — and the
/// `ProviderScope` wrapping the whole tab Navigator — twice for nothing.
/// [ServiceTarget] is `freezed` (structural `==`), so the select now bails
/// out unless the target genuinely changes. Same function, same result for
/// every input: `/staff/*` behaviour is identical.
class _SalonMasterTabsShell extends ConsumerWidget {
  const _SalonMasterTabsShell({
    required this.child,
    this.role = UserRole.salonMaster,
  });

  /// The matched leaf's Navigator, supplied by [ShellRoute].
  final Widget child;

  /// Phase 379 (24.1b) — the ONE role this mount scopes for. Defaults to
  /// SALON_MASTER, so the `/staff/*` mount is unchanged; the owner's
  /// `/owner/master/*` mount passes [UserRole.salonOwner] (their `/masters/me`
  /// row is a `SALON_OWNER` row carrying the same `salonId` + row id). Any
  /// session whose role is not exactly this one gets [child] bare.
  final UserRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final UserRole? sessionRole = ref.watch(
      authProvider.select(authUserRoleSettledOrNull),
    );
    if (sessionRole != role) return child;

    final ServiceTarget? target = ref.watch(
      masterProfileProvider.select(
        (AsyncValue<Master> async) =>
            _ownMasterServiceTarget(_selectOwnMasterIds(async)),
      ),
    );
    // Phase 381 audit (perf MEDIUM) — the owner's «Графік» editability
    // (`scheduleEditable`'s owner arm) needs the salon roster, an autoDispose
    // family. Without a listener here it died on every tab leave and was
    // refetched on return while the TTL-cached schedule was already resolved
    // — a read-only frame, then editable. Holding a no-op listener for the
    // master-mode session keeps it alive across tab switches. `listen`, not
    // `watch`: a roster emission never rebuilds this shell (and the tab
    // Navigator under it). Owner only — a SALON_MASTER's roster read is
    // server-gated on `canManageSalon` and would 403; the salonId comes from
    // the SAME resolved target, so a reloading/foreign session listens to
    // nothing.
    if (role == UserRole.salonOwner && target is SalonMasterTarget) {
      ref.listen<AsyncValue<SalonManagementProfileData>>(
        salonManagementProfileProvider(target.salonId),
        (AsyncValue<SalonManagementProfileData>? _, _) {},
      );
    }
    return ProviderScope(
      overrides: <Override>[serviceTargetProvider.overrideWithValue(target)],
      child: child,
    );
  }
}

/// Phase 671 R1 — the ONE no-salon redirect for every `/owner/setup/*` route
/// (hub, «Фото», «Про салон»). A settled owner with no primary salon is sent to
/// the salon home resolver (D2) BEFORE [child] (and so its `_OwnMasterRowGate`)
/// mounts, so no page shows a master-row error. The predicate is the hub's own
/// (`primarySalonOf`), unchanged.
class _OwnerSetupSalonGate extends ConsumerWidget {
  const _OwnerSetupSalonGate({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool noSalon = ref.watch(
      mySalonsProvider.select(
        (AsyncValue<List<Salon>> s) =>
            !s.isLoading &&
            s.hasValue &&
            primarySalonOf(s.value ?? const <Salon>[]) == null,
      ),
    );
    if (noSalon) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go(RouteNames.salonHome);
      });
      return const Scaffold(backgroundColor: BrandColors.base);
    }
    return child;
  }
}

/// Phase 672 — resolves the owner's primary salon id for «Команда». Mounted
/// inside [_OwnerSetupSalonGate], which has already sent a settled owner with
/// no salon to the salon home, so the no-salon branch here only covers the one
/// frame before that redirect lands.
class _OwnerSetupTeamRoute extends ConsumerWidget {
  const _OwnerSetupTeamRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Salon>> salons = ref.watch(mySalonsProvider);
    final Salon? salon = primarySalonOf(salons.value ?? const <Salon>[]);
    if (salon != null) return SalonTeamTaskScreen(salonId: salon.id);
    if (salons.hasError && !salons.isLoading) {
      final Object error = salons.error ?? const UnknownFailure();
      return Scaffold(
        backgroundColor: BrandColors.base,
        body: ErrorState(
          key: const Key('salon-team-error'),
          failure: error is Failure ? error : UnknownFailure(cause: error),
          onRetry: () => ref.invalidate(mySalonsProvider),
        ),
      );
    }
    return const Scaffold(
      backgroundColor: BrandColors.base,
      body: Center(
        key: Key('salon-team-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      ),
    );
  }
}

/// Phase 669 — the SALON_OWNER setup hub route: resolves the owner's own master
/// row (`_OwnMasterRowGate`) and mounts the hub inside the SAME
/// `serviceTargetProvider` scope the owner's `/owner/master/*` pages use, so
/// the hub's `masterServiceCatalogProvider` reads the OWNER'S own services
/// (`GET /salons/{s}/masters/{m}/services`), never the INDEPENDENT_MASTER
/// endpoint (403 for an owner). Wrapped in [_OwnerSetupSalonGate] at the route.
class _SalonSetupHubRoute extends ConsumerWidget {
  const _SalonSetupHubRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _OwnMasterRowGate(
      role: UserRole.salonOwner,
      builder:
          (
            BuildContext context,
            WidgetRef ref,
            String salonId,
            String masterId,
          ) => ProviderScope(
            overrides: <Override>[
              serviceTargetProvider.overrideWithValue(
                ServiceTarget.salonMaster(salonId: salonId, masterId: masterId),
              ),
            ],
            child: const SalonSetupHubScreen(),
          ),
    );
  }
}

/// Phase 388 (24.5a) — the ONE `?expandCategory=` parser, shared by
/// `/services` and `/owner/master/services`: trimmed, upper-cased, and only
/// returned when [isValidCategorySlug]; otherwise `null`.
String? _expandCategoryParam(GoRouterState state) {
  final raw = state.uri.queryParameters['expandCategory']?.trim().toUpperCase();
  return (raw != null && isValidCategorySlug(raw)) ? raw : null;
}

/// Phase 487 — the ONE `?at=` parser for the walk-in create chain (the
/// empty week-grid tap's day + time hint); `null` when absent or malformed.
/// Read from the query only — the chain's `extra` contract is untouched.
BookingCreateSeed? _createSeedOf(GoRouterState state) =>
    BookingCreateSeed.fromQuery(
      state.uri.queryParameters[bookingCreateSeedQueryKey],
    );

/// The `/staff/services` and (phase 380) `/owner/master/services` leaf.
///
/// Phase 380 (24.1c) — WIDENED additively rather than duplicated for the
/// owner: every parameter defaults to today's `/staff/*` value, so
/// `const _SalonMasterOwnServicesRoute()` renders exactly what it did. The
/// role + profile resolution moved into [_OwnMasterRowGate], which the
/// owner's setup/edit leaves reuse too.
class _SalonMasterOwnServicesRoute extends StatelessWidget {
  const _SalonMasterOwnServicesRoute({
    this.role = UserRole.salonMaster,
    this.writableIfCanManage = false,
    this.setupRoute,
    this.editRouteBuilder,
    this.showBack = false,
    this.backFallbackRoute,
    this.bottomNavBar,
    this.initialExpandCategory,
  });

  /// The ONE role admitted — see [_OwnMasterRowGate.role].
  final UserRole role;

  /// Phase 388 (24.5a) — pre-expanded category slug (already validated by
  /// [_expandCategoryParam]); `null` = [ServicesListScreen]'s default.
  final String? initialExpandCategory;

  /// `false` (the `/staff/*` default) = read-only, exactly as phase 321.
  /// `true` = writable iff [canManageSalonProvider] holds for the RESOLVED
  /// row's salon — the owner mount. A flag rather than a `bool writable`
  /// value because the salonId is only known after the profile resolves.
  final bool writableIfCanManage;

  /// Forwarded verbatim to [ServicesListScreen]; `null` = its own defaults.
  final String? setupRoute;
  final String Function(String serviceId)? editRouteBuilder;
  final bool showBack;
  final String? backFallbackRoute;
  final Widget? bottomNavBar;

  /// Every forwarded parameter at its `/staff/services` default — the one
  /// mount whose list can be the `const` instance below.
  bool get _isStaffDefault =>
      !writableIfCanManage &&
      setupRoute == null &&
      editRouteBuilder == null &&
      !showBack &&
      backFallbackRoute == null &&
      bottomNavBar == null &&
      initialExpandCategory == null;

  @override
  Widget build(BuildContext context) {
    // Phase 752 (D3) — the loading / error states keep the tab's own bar; the
    // `/staff/services` mount has no [bottomNavBar] of its own, so it names
    // the SALON_MASTER bar the screen itself would build.
    final Widget? gateNavBar =
        bottomNavBar ??
        (role == UserRole.salonMaster ? _kStaffServicesNavBar : null);
    return _OwnMasterRowGate(
      role: role,
      bottomNavBar: gateNavBar,
      builder: (BuildContext context, WidgetRef ref, String salonId, String _) {
        if (_isStaffDefault) {
          // `/staff/services` — read-only, no capability watch, and the SAME
          // `const` instance phase 321 built (perf: an identical widget
          // short-circuits the subtree rebuild when the gate re-runs).
          return const ServicesListScreen(
            writable: false,
            navScheduleRoute: RouteNames.salonMasterSchedule,
            navProfileRoute: RouteNames.salonMasterProfile,
            navBookingsRoute: RouteNames.salonMasterBookings,
            navClientsRoute: RouteNames.salonMasterClients,
          );
        }
        final bool canManage =
            writableIfCanManage && ref.watch(canManageSalonProvider(salonId));
        // Same cold-deep-link window as [_SalonManageServiceSetupRoute]: a
        // still-loading `mySalonsProvider` is not a read-only verdict, so do
        // not mount the list read-only and then flip its write affordances in.
        if (writableIfCanManage &&
            !canManage &&
            ref.watch(canManageSalonPendingProvider)) {
          return _GateScaffold(
            bottomNavBar: gateNavBar,
            child: const LoadingSkeleton.list(
              key: Key('salon_master_own_services_loading'),
            ),
          );
        }
        return ServicesListScreen(
          writable: canManage,
          setupRoute: setupRoute,
          editRouteBuilder: editRouteBuilder,
          showBack: showBack,
          backFallbackRoute: backFallbackRoute,
          // Ignored when non-null: the owner mount's canonical
          // `_kOwnerMasterNavBars[0]` replaces the whole bar.
          bottomNavBar: bottomNavBar,
          initialExpandCategory: initialExpandCategory,
          // 2026-09-13 audit (M6) — the nav bar's «Графік»/«Профіль» tiles
          // are pointed at this role's OWN `/staff/*` roots. Left at their
          // defaults they targeted `/master/schedule` and `/master/profile`,
          // which `auth_redirect.dart:300` bounces back to `roleHomePath` — a
          // tap that visibly does nothing. Phase 330 completes the set with
          // tile 1 («Мої записи»), so none of the four tiles bounces for a
          // SALON_MASTER any more.
          navScheduleRoute: RouteNames.salonMasterSchedule,
          navProfileRoute: RouteNames.salonMasterProfile,
          navBookingsRoute: RouteNames.salonMasterBookings,
          navClientsRoute: RouteNames.salonMasterClients,
        );
      },
    );
  }
}

/// Resolves the session's OWN master row (`/masters/me`: `salonId` + row id)
/// for exactly one [role] and builds [builder] with the salonId only once
/// [_ownMasterServiceTarget] — the function [_SalonMasterTabsShell] installs
/// its `serviceTargetProvider` override from — yields a target. So a leaf
/// can NEVER mount a services surface while the shell's scope is still the
/// ROOT ("me" → INDEPENDENT_MASTER endpoints) target.
///
/// Extracted verbatim from [_SalonMasterOwnServicesRoute] (phase 380) so the
/// owner's list, setup and edit leaves share ONE gate instead of three
/// copies; the `/staff/services` branches, keys and failures are unchanged.
class _OwnMasterRowGate extends StatelessWidget {
  const _OwnMasterRowGate({
    required this.role,
    required this.builder,
    this.bottomNavBar,
  });

  /// Phase 752 (D3) — the bar shown under the loading / error states, so it
  /// does not blink out on a first visit. Tab roots pass theirs; drill-ins
  /// pass nothing.
  final Widget? bottomNavBar;

  /// The ONE role admitted. SALON_MASTER for `/staff/*`, SALON_OWNER for
  /// `/owner/master/*`. Any other settled role → [UnauthorizedFailure].
  final UserRole role;

  /// Builds the resolved surface. Called with the gate's own [WidgetRef] so
  /// a capability watch inside it rebuilds only this gate. [masterId] is the
  /// resolved own master-row id (phase 381 — the «Графік» tab builds its
  /// `ScheduleScope.salonMaster` from it); both ids are non-empty.
  final Widget Function(
    BuildContext context,
    WidgetRef ref,
    String salonId,
    String masterId,
  )
  builder;

  @override
  Widget build(BuildContext context) =>
      // Phase 752 — the gate's bar and the screen's bar are one arrival, so the
      // capsule does not grow again when the data lands.
      VelvetNavArrival(child: _OwnMasterRowGateBody(this));
}

/// [_OwnMasterRowGate]'s states. Its own [ConsumerWidget] so the watches run in
/// this widget's build, on its own `ref`.
class _OwnMasterRowGateBody extends ConsumerWidget {
  const _OwnMasterRowGateBody(this.gate);

  final _OwnMasterRowGate gate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget? bottomNavBar = gate.bottomNavBar;
    final UserRole role = gate.role;
    // 2026-09-13 audit (M5, mobile-security LOW) — the STRICT selector, not
    // the lenient [authUserRoleOrNull]. A `copyWithPrevious`-retained
    // `Authenticated(salonMaster)` riding a later `AsyncLoading`/`AsyncError`
    // used to admit this widget, which then read [masterProfileProvider] via
    // its own retained `.value` and could scope a read at the PREVIOUS
    // session's salonId/masterId for a frame. Read-only surface plus a server
    // 403 meant no write path, but every other capability gate on this branch
    // (`canManageSalonProvider`, `scheduleEditable`) uses the strict selector.
    // The loading branch below already renders the right skeleton for an
    // unsettled session.
    final UserRole? sessionRole = ref.watch(
      authProvider.select(authUserRoleSettledOrNull),
    );
    if (sessionRole != role) {
      // Unreachable via `/staff/*` / `/owner/master/*` (the role gates in
      // `auth_redirect.dart`) — returned WITHOUT ever watching
      // [masterProfileProvider], which is the whole point of checking the
      // role first.
      return _GateScaffold(
        bottomNavBar: bottomNavBar,
        child: const ErrorState(
          key: Key('salon_master_own_services_error'),
          failure: UnauthorizedFailure(),
        ),
      );
    }

    // NARROWED with `.select` (mobile-perf LOW, phase 321 follow-up) — see
    // [_OwnMasterIds]. The role check above still runs BEFORE this ever
    // touches [masterProfileProvider]; narrowing what is *read* from it
    // changes nothing about *when* it is watched.
    final _OwnMasterIds ids = ref.watch(
      masterProfileProvider.select(_selectOwnMasterIds),
    );
    if (ids.masterId != null) {
      // D3 point 3 — a resolved profile without a usable (salonId, masterId)
      // pair is a broken session, never a silently empty list.
      //
      // 2026-09-13 audit (M2) — the [ProviderScope] lives in
      // [_SalonMasterTabsShell]; this gate asks the very function the shell
      // uses, so the two can never disagree about whether a target exists.
      final String? salonId = ids.salonId;
      final String? masterId = ids.masterId;
      if (_ownMasterServiceTarget(ids) == null ||
          salonId == null ||
          masterId == null) {
        return _GateScaffold(
          bottomNavBar: bottomNavBar,
          child: const ErrorState(
            key: Key('salon_master_own_services_error'),
            failure: NotFoundFailure(),
          ),
        );
      }
      return gate.builder(context, ref, salonId, masterId);
    }

    if (ids.isLoading) {
      return _GateScaffold(
        bottomNavBar: bottomNavBar,
        child: const LoadingSkeleton.list(
          key: Key('salon_master_own_services_loading'),
        ),
      );
    }

    final Object error = ids.error ?? const UnknownFailure();
    return _GateScaffold(
      bottomNavBar: bottomNavBar,
      child: ErrorState(
        key: const Key('salon_master_own_services_error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () => ref.invalidate(masterProfileProvider),
      ),
    );
  }
}

/// Phase 322 (D1/D4) — the owner/admin leaf of `/salons/:salonId/manage/
/// staff/:memberId/services`. A thin [ConsumerWidget] wrapper (not a bare
/// `builder:` closure computing `writable` via `ref.read`) so that only THIS
/// widget rebuilds when [canManageSalonProvider] re-emits, never the whole
/// [appRouter] provider — mirrors [_SalonMasterOwnServicesRoute]'s own
/// "resolve via a wrapper widget, not inline in the closure" shape.
///
/// `writable:` used to default to `true` unconditionally here (Phase 317)
/// — correct in effect, since `salonManageGuard` already admits only an
/// owner or a salon-scoped admin, but implicit: nothing on this screen
/// itself expressed WHY it was safe to write. [canManageSalonProvider] (the
/// D1 predicate, PROMOTED from `schedule_capability.dart`'s former private
/// `_managesSalon`) makes it explicit and gives phase 322's role matrix a
/// widget-level seam to test directly, the same defense-in-depth shape
/// `scheduleEditable` already established for the schedule feature.
class _SalonManageServicesListRoute extends ConsumerWidget {
  const _SalonManageServicesListRoute({
    required this.salonId,
    required this.memberId,
  });

  final String salonId;
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Phase 371 (377 §1 pulled forward) — the owner's row is owner-only on
    // the backend (345), so an admin deep link opens it read-only.
    // Cold-window (cycle 3): while `mySalonsProvider` is unresolved the
    // fail-closed `writable == false` is "not known yet" — hold a loading
    // state instead of a flash of read-only list.
    if (ref.watch(canManageSalonPendingProvider)) {
      return const _SalonManagePendingScaffold(
        key: Key('salon_manage_services_pending'),
      );
    }
    final bool writable =
        ref.watch(canManageSalonProvider(salonId)) &&
        !ref.watch(ownerRowLockedForMemberProvider(salonId, memberId));
    return ServicesListScreen(
      writable: writable,
      // 2026-09-13 audit (M6) — a SALON_OWNER / SALON_ADMIN gets NO master
      // bottom nav bar. This screen hardcoded the INDEPENDENT_MASTER's 4-tile
      // bar («Послуги»/«Мої записи»/«Графік»/«Профіль»), which is chrome this
      // role does not have at all: every tile targets a `/master/*` route
      // `auth_redirect.dart` bounces for an operator. They arrive here by
      // pushing from the staff profile.
      showBottomNav: false,
      // Phase 323 — the ONE route that opts into the explicit back arrow.
      //
      // This leaf is a child of the `ShellRoute` at `:1270`, which declares no
      // `navigatorKey` and therefore gets a PRIVATE nested `Navigator`; the
      // list is page #1 inside it, so `ModalRoute.impliesAppBarDismissal`
      // walks that navigator's own history, reaches itself and returns false
      // and `AppBar.automaticallyImplyLeading` draws nothing. The operator had
      // no on-screen way out at all (Android system-back worked — the delegate
      // falls through the one-page shell navigator to the root — but that is
      // not an affordance).
      //
      // Deliberately NOT applied to the other two mounts: `/services` sits on
      // the ROOT navigator as a push, where the automatic arrow already works
      // and this flag would double it, and `/staff/services` is a bottom-nav
      // tab entered with `context.go`, which must stay bare.
      showBack: true,
      // The no-stack fallback, mirroring [_SalonManageServiceSetupRoute]'s own
      // `exitRoute:` above. `GoRouterDelegate.pop` THROWS
      // `GoError('There is nothing to pop')` in release, and an empty root
      // stack is reachable HERE specifically: `ServiceSetupScreen`'s no-stack
      // branch `go`s to `exitRoute`, which is this very route. Landing that
      // way plus `showBottomNav: false` would leave the arrow — the only exit
      // on screen — throwing. Falls back to the staff profile the operator
      // pushed from.
      backFallbackRoute: RouteNames.salonManageStaffMember(salonId, memberId),
      setupRoute: RouteNames.salonManageStaffServiceSetup(salonId, memberId),
      editRouteBuilder: (String serviceId) =>
          RouteNames.salonManageStaffServiceEdit(salonId, memberId, serviceId),
    );
  }
}

/// 2026-09-13 audit (M1) — the owner/admin leaf of `/salons/:salonId/manage/
/// staff/:memberId/services/setup`. Third sibling of
/// [_SalonManageServicesListRoute] / [_SalonManageServiceEditRoute]: SAME
/// predicate, SAME shape, applied to [ServiceSetupScreen].
///
/// [ServiceSetupScreen] takes no `writable` flag — it IS the bulk-create
/// form, there is no read-only rendering of it — so the predicate gates the
/// whole screen rather than an affordance inside it: `false` renders the
/// shared [ErrorState] with an [UnauthorizedFailure], the same copy any other
/// denied surface in this app shows.
class _SalonManageServiceSetupRoute extends ConsumerWidget {
  const _SalonManageServiceSetupRoute({
    required this.salonId,
    this.memberId = '',
    this.exitRoute,
    this.fromSetup = false,
  });

  final String salonId;
  final String memberId;

  /// Phase 670 (D1) — the salon setup hub opened the owner's own service
  /// setup (`?from=setup`): the hub's headline + lead (same full layout as the
  /// master's page), a save
  /// pops `true`. `false` (every other mount) renders exactly as before.
  final bool fromSetup;

  /// Phase 380 (24.1c) — additive no-stack fallback override. `null` (the
  /// salon-manage mount) keeps `salonManageStaffServices(salonId, memberId)`;
  /// the owner master-mode mount passes [RouteNames.ownerMasterServices] and
  /// no [memberId].
  final String? exitRoute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Cold-window (cycle 3): `mySalonsProvider` resolves AFTER the first
    // frame, and until then `viewerOwnsSalonProvider` is fail-closed `false`
    // — "not known yet", NOT "denied". So PENDING is checked FIRST and shows
    // the loading skeleton; the lock/redirect below is irreversible and must
    // only run on a RESOLVED verdict. (Both mounts — salon-manage and owner
    // master mode — share this leaf.)
    if (ref.watch(canManageSalonPendingProvider)) {
      return const Scaffold(
        backgroundColor: BrandColors.base,
        body: LoadingSkeleton.card(
          key: Key('salon_manage_service_setup_loading'),
        ),
      );
    }
    // Phase 371 — the bulk-create form has no read-only rendering, so a
    // locked (owner's) row for a non-owner is redirected to the read-only
    // list; `memberId` is '' on the owner master-mode mount (never locked).
    if (ref.watch(ownerRowLockedForMemberProvider(salonId, memberId))) {
      return _RedirectToServicesList(
        route: RouteNames.salonManageStaffServices(salonId, memberId),
      );
    }
    if (!ref.watch(canManageSalonProvider(salonId))) {
      return const Scaffold(
        backgroundColor: BrandColors.base,
        body: ErrorState(
          key: Key('salon_manage_service_setup_error'),
          failure: UnauthorizedFailure(),
        ),
      );
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    return ServiceSetupScreen(
      // D3 — the no-stack fallback. Without it a cold start on this
      // path would `go` to the OPERATOR's own `/services`.
      exitRoute:
          exitRoute ?? RouteNames.salonManageStaffServices(salonId, memberId),
      fromSetup: fromSetup,
      intro: fromSetup
          ? SetupTaskIntro(
              title: l10n.salonSetupServicesIntroTitle,
              lead: l10n.salonSetupServicesIntroLead,
            )
          : null,
    );
  }
}

/// Phase 322 (D1/D4) — the owner/admin leaf of `/salons/:salonId/manage/
/// staff/:memberId/services/:serviceId/edit`. Sibling of
/// [_SalonManageServicesListRoute] — same predicate, same reasoning, applied
/// to [ServiceEditScreen] instead of [ServicesListScreen].
class _SalonManageServiceEditRoute extends ConsumerWidget {
  const _SalonManageServiceEditRoute({
    required this.salonId,
    required this.serviceId,
    required this.backFallbackRoute,
    this.memberId = '',
  });

  final String salonId;
  final String serviceId;
  final String backFallbackRoute;

  /// The `:memberId` path segment of the salon-manage mount (the leaf's
  /// `pathParameters` are the same ones the shell resolves its member from);
  /// '' on the owner master-mode mount, which is never locked.
  final String memberId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Phase 371 (377 §1) — read-only on the owner's row for a non-owner.
    //
    // serviceId <-> memberId tie (cycle-2 LOW): the lock keys on `memberId`,
    // and the service is bound to the SAME member without a model field
    // (`MasterService` carries no masterId): this leaf sits inside
    // `_SalonManageStaffServicesShell`, whose `ProviderScope` points
    // `serviceTargetProvider` at the route member's master, so
    // `serviceByIdProvider` (cache `servicesListProvider` + `getMyService`
    // -> `listMyServices`) can only resolve a service of THAT master. A
    // serviceId belonging to another master (e.g. the owner's, under an
    // admin member's link) is a `NotFoundFailure` -> the error state, never
    // a form. Pinned in `salon_manage_services_writable_route_test.dart`.
    // Cold-window (cycle 3) — see `_SalonManageServicesListRoute`.
    if (ref.watch(canManageSalonPendingProvider)) {
      return const _SalonManagePendingScaffold(
        key: Key('salon_manage_service_edit_pending'),
      );
    }
    final bool writable =
        ref.watch(canManageSalonProvider(salonId)) &&
        !ref.watch(ownerRowLockedForMemberProvider(salonId, memberId));
    // Phase 377 (24.4) — a non-owner (admin) editing a shared service the
    // OWNER also performs: backend 345 403s the shared-definition PATCH, so the
    // identity fields lock. ONE derived provider ([serviceIdentityLockProvider],
    // salon-scoped, never the raw role). The service is watched through
    // `.select` so only its def id (not unrelated service data) rebuilds this
    // route. While the verdict is PENDING (roster / owner catalogue loading) a
    // writable viewer gets the loading scaffold — never an editable form that
    // would 403 on save. ERROR fails open (the save maps the 403 to the hint).
    final String? defId = ref.watch(
      serviceByIdProvider(
        serviceId,
      ).select((AsyncValue<MasterService> s) => s.value?.serviceDefId),
    );
    final ServiceIdentityLock lock = defId == null
        ? ServiceIdentityLock.unlocked
        : ref.watch(serviceIdentityLockProvider(salonId, defId));
    if (writable && lock == ServiceIdentityLock.pending) {
      return const _SalonManagePendingScaffold(
        key: Key('salon_manage_service_edit_identity_pending'),
      );
    }
    return ServiceEditScreen(
      id: serviceId,
      writable: writable,
      identityLocked: lock == ServiceIdentityLock.locked,
      backFallbackRoute: backFallbackRoute,
    );
  }
}

/// Phase 752 (D3/D7) — a loading / error state of a gated page. Without a bar
/// it is the plain Scaffold; with one, `extendBody` is on and the state stays
/// centred in the area above the bar.
class _GateScaffold extends StatelessWidget {
  const _GateScaffold({required this.child, this.bottomNavBar});

  final Widget child;
  final Widget? bottomNavBar;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: BrandColors.base,
    extendBody: bottomNavBar != null,
    bottomNavigationBar: bottomNavBar,
    body: bottomNavBar == null
        ? child
        : Builder(
            builder: (BuildContext context) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom,
              ),
              child: child,
            ),
          ),
  );
}

/// Cycle 3 — the loading placeholder a salon-manage leaf holds while the
/// capability predicate is still PENDING (`mySalonsProvider` unresolved).
class _SalonManagePendingScaffold extends StatelessWidget {
  const _SalonManagePendingScaffold({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: BrandColors.base,
    body: LoadingSkeleton.list(),
  );
}

/// Phase 371 — replaces a locked screen with a one-shot `go` to [route]
/// after the first frame — ALWAYS lands on [route] (the read-only list),
/// whichever page pushed the setup route: `pushReplacement` swaps only this
/// screen, so the stack beneath it is untouched (the bulk-setup form cannot
/// render read-only).
class _RedirectToServicesList extends StatefulWidget {
  const _RedirectToServicesList({required this.route});

  final String route;

  @override
  State<_RedirectToServicesList> createState() =>
      _RedirectToServicesListState();
}

class _RedirectToServicesListState extends State<_RedirectToServicesList> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.pushReplacement(widget.route);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    key: Key('salon_manage_service_setup_redirect'),
    backgroundColor: BrandColors.base,
  );
}

/// The role-derived landing the salon-staff `extra` routes
/// ([RouteNames.salonStaffBookingNew], [RouteNames.salonStaffBookingsArchive])
/// redirect to on a missing `extra` — same expression as their `redirect:`.
String _staffLanding(Ref ref) {
  final session = ref.read(authProvider).value;
  return session is Authenticated
      ? roleHomePath(session.user.role)
      : RouteNames.login;
}

/// Sentry 162160464 — what a route builder renders instead of throwing when
/// its required `extra` is missing or of the wrong type.
///
/// A route's own `redirect:` already rejects a bad `extra` on every normal
/// navigation, but go_router SKIPS redirects when a `refreshListenable` tick
/// re-parses the last reported route stack, and that restore drops every
/// non-JSON `extra` to `null` (no `extraCodec`). The builder then ran with
/// `extra == null` and crashed on `extra! as X`.
///
/// Leaves the broken page once it is the CURRENT route of its navigator:
/// pops it when there is something beneath (so a restored stack of broken
/// pages unwinds, one page per frame, back to the first page that still has
/// its arguments — the master/salon profile for the booking flows), else
/// `go`es to [fallbackRoute], the same landing the route's `redirect:` uses.
/// A non-current page waits; it leaves when a pop makes it current.
class _MissingRouteExtra extends StatefulWidget {
  const _MissingRouteExtra({required this.fallbackRoute});

  final String fallbackRoute;

  @override
  State<_MissingRouteExtra> createState() => _MissingRouteExtraState();
}

class _MissingRouteExtraState extends State<_MissingRouteExtra> {
  bool _leaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Registers a dependency on the route's current-ness, so a page sitting
    // under another one re-runs this when the page above it pops.
    if (_leaving || ModalRoute.isCurrentOf(context) != true) return;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      log(
        'route extra missing at ${GoRouter.of(context).state.matchedLocation}; leaving',
        name: 'routing.extra',
        level: 900,
      );
      context.popOrGo(widget.fallbackRoute);
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold(
    key: Key('route_missing_extra_fallback'),
    backgroundColor: BrandColors.base,
  );
}

class _SalonMasterScheduleRoute extends ConsumerWidget {
  const _SalonMasterScheduleRoute({
    required this.salonId,
    required this.memberId,
    required this.extra,
    this.screenBuilder,
  });

  final String salonId;
  final String memberId;
  final Object? extra;

  /// Phase 610 — what to build for the resolved scope; `null` = the master's
  /// «Графік» (the route's own page), a child page (free hours) reuses the
  /// SAME resolution through it.
  final Widget Function(ScheduleScope scope)? screenBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget Function(ScheduleScope scope) build =
        screenBuilder ??
        (ScheduleScope scope) => MasterScheduleScreen(
          scope: scope,
          freeHoursRoute: RouteNames.salonManageStaffFreeHours(
            salonId,
            memberId,
          ),
          // SCH-79 — «Запис» = the salon booking create the board (+) opens.
          onCreateBooking: () =>
              context.pushOnce(RouteNames.salonStaffBookingNew, extra: salonId),
        );
    if (extra is ScheduleScope) {
      return build(extra as ScheduleScope);
    }
    // Phase 317 audit F2 — reads the ROSTER directly rather than
    // `salonStaffMemberProfileProvider`, whose `build` additionally awaits
    // `getMasterServices(masterId)` (`salon_staff_member_notifier.dart:75-79`)
    // — a list this route fetches, retains for as long as it is mounted, and
    // NEVER reads. Worse, it SERIALISES the resolve: the masterId is known the
    // instant the roster lands, yet the old watch waited on the extra request
    // before this widget could hand a non-empty scope to the screen. Same scan,
    // one round trip fewer; `_SalonManageStaffServicesShell` below does the
    // same.
    //
    // `.value` (not `maybeWhen`) so a RELOAD of the roster keeps the last
    // resolved masterId instead of dropping the scope back to `''` — the same
    // retained-value rule the shell's F3 fix documents at length.
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(salonId),
    );
    final String masterId =
        findSalonStaffMember(
          async.value?.$2 ?? const <SalonStaffMember>[],
          memberId,
        )?.masterId ??
        '';
    return build(
      ScheduleScope.salonMaster(salonId: salonId, masterId: masterId),
    );
  }
}

/// Phase 317 (D2 + D4) — the ONE `ProviderScope` shared by the three
/// salon-target services leaves.
///
/// Resolves the `masters` ROW id from the roster entry's **userId** (the
/// `:memberId` path segment is a userId — see
/// [RouteNames.salonManageStaffServices]) off the salon roster, then installs
/// a [SalonMasterTarget] over [serviceTargetProvider] for the whole subtree.
/// Because the scope is a widget, it unwinds on pop: return to the roster,
/// open a different master, and the `keepAlive` services list is rebuilt from
/// scratch rather than serving the previous master's menu.
///
/// AUDIT F2 — the roster comes from [salonManagementProfileProvider] scanned
/// by [findSalonStaffMember], NOT from [salonStaffMemberProfileProvider].
/// That provider's `build` additionally awaits
/// `getMasterServices(masterId)` (`salon_staff_member_notifier.dart:75-79`) —
/// a `GET /masters/{id}/services` this subtree fetches, parses, retains for
/// its whole lifetime and NEVER reads (the shell wants `member.masterId` and
/// nothing else). It also SERIALISES the gate: the masterId is known the
/// instant the roster resolves, yet the old watch blocked first paint of
/// «Послуги» on the extra request. Cold deep link is the only reachable path
/// until phase 318's tile lands, i.e. exactly the no-warm-cache case. The
/// roster read itself is free in-app — [SalonStaffProfileScreen] has already
/// resolved the same family member.
///
/// A roster with no entry for [memberId] (a stale deep link to a removed
/// staff member) renders the SAME [NotFoundFailure] error state
/// [salonStaffMemberProfile] used to throw, so that path is unchanged.
///
/// D4 — an unresolved master id is a LOADING state, never an empty-string
/// call. This deliberately DIVERGES from [_SalonMasterScheduleRoute], which
/// passes `''` and relies on downstream providers failing closed. Two reasons
/// it must not be copied here: an empty master id is meaningless for a
/// catalogue read, and since phase 316 `HttpServiceRepository._pathSegment`
/// REJECTS an empty segment, so `''` would surface as an `UnknownFailure`
/// rather than a silent 404 — loud, but still the wrong thing to attempt.
///
/// A member whose `masterId` is null is an ADMIN roster entry: no `masters`
/// row, no services, nothing to render. That is an error state, not an empty
/// list. Reuses the shared [ErrorState] with a [NotFoundFailure] rather than
/// introducing copy — no new ARB key is in this phase's scope.
class _SalonManageStaffServicesShell extends ConsumerWidget {
  const _SalonManageStaffServicesShell({
    required this.salonId,
    required this.memberId,
    required this.child,
  });

  final String salonId;
  final String memberId;

  /// The matched leaf's Navigator, supplied by [ShellRoute].
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(salonId),
    );

    // AUDIT cycle-2 item A — a POST-LOAD failure is SURFACED, never swallowed.
    //
    // The F3 gate below returns on `value != null` regardless of `hasError`,
    // so a roster reload that FAILS after a successful load never reaches the
    // error branch: without this listener an operator whose salon access was
    // revoked mid-session would keep working against the STALE roster with no
    // signal at all, until they happened to navigate away.
    //
    // Tearing the scope down instead is NOT the fix — that is exactly the
    // mid-edit teardown F3 exists to prevent (an in-flight
    // `ServiceSetupScreen` multi-select would be thrown away by a transient
    // 502). So the remedy is deliberately NON-DESTRUCTIVE: the subtree stays
    // mounted and the failure is reported through the shared [VelvetSnack] —
    // the same `ref.listen` + `failure.userMessage(context)` shape
    // `contact_support_screen.dart:256-261` already uses. REUSE-FIRST: no new
    // widget, no new ARB key (the copy comes off the [Failure] itself), no new
    // pixels of this phase's own — phase 317 D5 forbids all three.
    //
    // Three guards, each load-bearing:
    //   • `!next.isLoading` — an `AsyncLoading(retrying: true)` produced by
    //     `beauticaProviderRetry` satisfies `hasError` while a retry is still
    //     in flight; snacking there would report a failure that is about to
    //     succeed (`project_asyncvalue_haserror_retrying_trap`).
    //   • `next.hasValue` — with NO retained value the `view` below renders
    //     the full-screen `salon_master_services_error` state, and a snack on
    //     top of it is duplicate noise. This listener owns only the case the
    //     retained-value gate would otherwise hide.
    //   • `context.mounted` — the subscription outlives the element for a
    //     tick on a pop taken in the same frame as the failure.
    ref.listen<AsyncValue<SalonManagementProfileData>>(
      salonManagementProfileProvider(salonId),
      (
        AsyncValue<SalonManagementProfileData>? _,
        AsyncValue<SalonManagementProfileData> next,
      ) {
        if (!next.hasError || next.isLoading || !next.hasValue) return;
        if (!context.mounted) return;
        final Object? cause = next.error;
        final Failure failure = cause is Failure
            ? cause
            : UnknownFailure(cause: cause);
        showErrorSnack(context, failure.userMessage(context));
      },
    );

    // AUDIT F3 — gate on the RETAINED value, not on `when`.
    //
    // `AsyncValueViewX.view` is `when` with the default
    // `skipLoadingOnReload: false`, so a RELOAD of the roster (an
    // `AsyncLoading` that still carries the previous data) would swap this
    // subtree from `ProviderScope` to `Scaffold` — disposing the child
    // container AND the leaves' nested Navigator. The whole scoped chain
    // would refetch and an in-flight `ServiceSetupScreen` multi-select would
    // be thrown away mid-edit. `.value` keeps the last resolved roster,
    // so a reload re-renders the SAME scope in place.
    //
    // D4 IS NOT WEAKENED: this is the retained-value branch only. An INITIAL
    // unresolved state has no value, falls through to `view` below, and still
    // renders the keyed loading skeleton with the scope unbuilt — the scope
    // is never constructed with `''`, and an admin entry still hits the error
    // gate with zero repository calls.
    //
    // This branch is reached on an ERROR-with-retained-value too, and that is
    // intentional — see the cycle-2 item A listener above, which reports that
    // failure without unmounting anything.
    final SalonManagementProfileData? retained = async.value;
    if (retained != null) {
      return _resolved(retained);
    }

    return async.view(
      // REUSE-FIRST: the shared [LoadingSkeleton], the same placeholder
      // `AsyncValueViewX.view` defaults to everywhere else in the app — not a
      // bespoke spinner. Keyed so D4's "no `/masters//` on the wire" test can
      // pin the LOADING STATE itself; without that pin the URI half of that
      // test is defanged by phase 316's `_pathSegment`, which rejects an empty
      // segment BEFORE any request is built.
      loading: _gated(
        const Scaffold(
          backgroundColor: BrandColors.base,
          body: LoadingSkeleton.list(key: Key('salon_master_services_loading')),
        ),
      ),
      // QA (2026-09-10) — `onRetry` is NOT optional here in practice. This is
      // the INITIAL-load failure branch, and until phase 318's tile lands the
      // ONLY way into this subtree is a deep link: with no retry the operator
      // whose roster fetch failed once has no in-screen way back, only the
      // system back gesture. 56 of the app's 60 `ErrorState` call sites carry
      // an `onRetry`; these three were among the four that did not. No new
      // pixels of this phase's own (D5): the button, its copy and its
      // placement all belong to the SHARED [ErrorState] and are already
      // approved wherever it renders.
      error: (Object e, StackTrace _) => _gated(
        Scaffold(
          backgroundColor: BrandColors.base,
          body: ErrorState(
            key: const Key('salon_master_services_error'),
            failure: e is Failure ? e : UnknownFailure(cause: e),
            onRetry: () =>
                ref.invalidate(salonManagementProfileProvider(salonId)),
          ),
        ),
      ),
      // Unreachable by construction — `view` only reaches `data` when the
      // AsyncValue HAS a value, and that case returned above. Wired to the
      // same builder anyway so the two paths can never drift.
      data: _resolved,
    );
  }

  /// M684 (DC15) — system back for the states that render without [child].
  Widget _gated(Widget scaffold) => _StaffServicesGatedBack(
    fallback: RouteNames.salonManageStaffMember(salonId, memberId),
    child: scaffold,
  );

  /// The resolved-roster branch: pick [memberId] out of the roster, then
  /// either the error gate or the one [ProviderScope].
  Widget _resolved(SalonManagementProfileData data) {
    // NB: neither branch below carries an `onRetry`, deliberately and unlike
    // the load-failure branch above. Both are reached from a roster that
    // RESOLVED successfully — the member is genuinely absent, or is genuinely
    // an admin entry with no `masters` row. Re-fetching the same roster cannot
    // change either answer, so a retry button here would be an affordance that
    // provably does nothing.
    final SalonStaffMember? member = findSalonStaffMember(data.$2, memberId);
    if (member == null) {
      // Stale deep link to a removed staff member — the same
      // [NotFoundFailure] `salonStaffMemberProfile` throws for this case, so
      // the rendered state is unchanged by F2's provider swap.
      return _gated(
        const Scaffold(
          backgroundColor: BrandColors.base,
          body: ErrorState(
            key: Key('salon_master_services_error'),
            failure: NotFoundFailure(),
          ),
        ),
      );
    }
    final String? masterId = member.masterId;
    if (masterId == null || masterId.isEmpty) {
      // Admin roster entry (or a master row that never resolved). Never
      // build the scope with `''` — see this class's D4 doc.
      return _gated(
        const Scaffold(
          backgroundColor: BrandColors.base,
          body: ErrorState(
            key: Key('salon_master_services_no_master'),
            failure: NotFoundFailure(),
          ),
        ),
      );
    }
    return ProviderScope(
      overrides: <Override>[
        serviceTargetProvider.overrideWithValue(
          ServiceTarget.salonMaster(salonId: salonId, masterId: masterId),
        ),
      ],
      child: child,
    );
  }
}

/// M684 (DC15) — system back while [_SalonManageStaffServicesShell] has not
/// mounted its nested Navigator. go_router's delegate force-unwraps that
/// Navigator's state and throws, so this claims the event BEFORE the delegate
/// (a `PopScope` is too late: the throw precedes any navigator's pop).
class _StaffServicesGatedBack extends StatelessWidget {
  const _StaffServicesGatedBack({required this.fallback, required this.child});

  final String fallback;
  final Widget child;

  @override
  Widget build(BuildContext context) => BackButtonListener(
    onBackButtonPressed: () async {
      // Claim the event only when go_router would throw, i.e. this ShellRoute
      // tops the configuration; anything pushed over it keeps its own back.
      final List<RouteMatchBase> m = GoRouter.of(
        context,
      ).routerDelegate.currentConfiguration.matches;
      if (m.isEmpty || m.last is! ShellRouteMatch) return false;
      final GoRouter router = GoRouter.of(context);
      final NavigatorState? root =
          router.routerDelegate.navigatorKey.currentState;
      if (root != null && root.canPop()) {
        await root.maybePop();
      } else {
        router.go(fallback);
      }
      return true;
    },
    child: child,
  );
}

/// Throwaway scaffold used by the home route until Phase 3+ replaces it with
/// a real screen.
class _Placeholder extends StatelessWidget {
  const _Placeholder(this.label);

  final String label;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Text(label)));
}

// M684 (DC13) — system back on a lone invalid-link page: sign-in, or the role
// home once `authRedirect` bounces a signed-in viewer.
Widget _invalidIdScaffold(Key key) => PopOrGoScope(
  fallback: RouteNames.login,
  child: Scaffold(
    backgroundColor: BrandColors.base,
    body: ErrorState(key: key, failure: const NotFoundFailure()),
  ),
);

/// Gate for every client route taking `:bookingId`: go_router decodes the
/// param, and the API client puts it in the path unencoded, so an id that is
/// not a plain `[A-Za-z0-9-]` segment (`..%2F..%2Fx`) renders the shared
/// not-found [ErrorState] and never reaches a screen / repository.
Widget bookingIdGuarded(GoRouterState state, Widget Function(String id) build) {
  final String? id = state.pathParameters['bookingId'];
  if (id == null || !isValidBookingIdSegment(id)) {
    return _invalidIdScaffold(const Key('booking_id_invalid_error'));
  }
  return build(id);
}

/// Same gate for every other id path param (`:salonId`, `:masterId`,
/// `:memberId`, `:serviceId`, `:id`): builds only when EVERY name in [names]
/// is present and a plain `[A-Za-z0-9-]` segment; otherwise the shared
/// not-found [ErrorState]. [build] receives the validated values by name.
Widget pathIdsGuarded(
  GoRouterState state,
  List<String> names,
  Widget Function(List<String> ids) build, {
  Widget Function(Widget scaffold)? wrapInvalid,
}) {
  final List<String> ids = <String>[];
  for (final String name in names) {
    final String? value = state.pathParameters[name];
    if (value == null || !isValidIdSegment(value)) {
      final Widget scaffold = _invalidIdScaffold(
        const Key('path_id_invalid_error'),
      );
      return wrapInvalid?.call(scaffold) ?? scaffold;
    }
    ids.add(value);
  }
  return build(ids);
}
