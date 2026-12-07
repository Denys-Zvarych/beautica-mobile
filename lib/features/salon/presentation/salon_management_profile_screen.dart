// Phase 21.2 — Salon Profile (Owner + Admin, editable).
//
// Structurally a mirror of the shipped read-only `public_salon_profile_screen
// .dart`: full-bleed cover + overlapping hero identity card, a 4-tab switcher
// (Про салон / Персонал / Послуги / Відгуки). Owner/admin deltas layered on
// top, per the phase doc's locked 2026-07-06 decision — **admin sees the
// identical screen as owner**, with exactly one structural difference: admin
// has no salon-delete action (owner-only, `SalonController.java:104`).
//
// REUSE-FIRST — widgets reused verbatim from
// `features/salon/presentation/widgets/`:
//   [SalonCover], [CoverIconButton], [SalonLogo] — cover/hero chrome
//   [ProfileTabBar] (Phase 351, promoted from [SalonTabBar]) — the 4-tab switcher
//   [SalonMasterCard]                             — the «Персонал» grid cards
//   [SalonServicesAccordion]                      — «Послуги» tab (unchanged)
//   [SalonReviewsSection]                         — «Відгуки» tab (unchanged)
// `ContactTile` and `PortfolioRail` (shared/widgets) for the phone/Instagram
// rows and the «Портфоліо» placeholder rail, respectively — [PortfolioRail]
// is itself promoted from the independent master's profile screen (was two
// private hand-copies) so this salon tab is its third consumer. None of
// these were forked or copied.
//
// NOT reused from `public_salon_profile_screen.dart`: its `_SalonHeroCard`/
// `_CoverAndHero` are PRIVATE to that file and bundle client-only geometry
// (an `ExpandableNote`-driven variable-height overlap, Phase 224) this screen
// doesn't need — the design source's preview `_OwnerHeroCard` is a much
// simpler fixed-content card, so this file writes its own small
// `_ManagementHeroCard` from the already-shared [SalonLogo] + [NeumorphicCard]
// rather than pulling in geometry built for a feature (the location note)
// this screen never renders.
//
// EDIT — the top-right `Icons.tune_rounded` cover control pushes
// [SalonSettingsScreen]; editing itself now lives entirely in three
// dedicated screens reached from there — `SalonProfileEditScreen` (name/
// description), `SalonContactsEditScreen` (phone/Instagram) and
// `SalonAddressEditScreen` (street/building/note). This screen's «Про салон»
// tab is read-only (see [_AboutReadView]) and never mutates state itself; the
// inline edit-mode form this comment used to describe was removed once the
// settings screen stopped popping a `true` result to trigger it (dead code,
// deleted — see git history for `_editMode` if it's ever needed again).
//
// «Про салон» also renders a read-only «Портфоліо» placeholder rail (see
// [_AboutReadView] → [PortfolioRail], promoted from the independent master's
// profile screen — same 6 gradient tiles, no «Всі фото» link, no owner "+"
// add-photo tile). Real photo upload (`POST /media/portfolio`) is deferred
// until R2 storage is wired up for this screen; the endpoint already exists
// backend-side but nothing here calls it yet.
//
// «Персонал» — Phase 21.4 (Invite Staff, form only) is BUILT: the trailing
// "+" tile pushes [InviteStaffScreen] via `RouteNames.salonInviteStaff`.
// Phase 21.5 (Master Management Profile) is BUILT too: staff-card taps push
// `RouteNames.salonManageStaffMember` (see [_openStaffMember]). The roster
// itself now lists both masters and admins — `getSalonStaff` (GET
// `/salons/{salonId}/staff`), not a masters-only endpoint — a deliberate,
// user-approved behaviour change landed alongside 21.5.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_actions.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/app_refresh_indicator.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/location/domain/resolved_locality.dart';
import 'package:beautica_mobile/features/location/presentation/saved_settlement_label.dart';
import 'package:beautica_mobile/features/location/state/resolved_locality_provider.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_role_label.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/role_home.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/address_lines.dart';
import 'package:beautica_mobile/shared/utils/instagram_url.dart';
import 'package:beautica_mobile/shared/utils/open_external_uri.dart';
import 'package:beautica_mobile/shared/widgets/add_link.dart';
import 'package:beautica_mobile/shared/widgets/contact_tile.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/expandable_note.dart';
import 'package:beautica_mobile/shared/widgets/notification_bell_button.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:beautica_mobile/shared/widgets/rating_star.dart';

import '../application/my_salons_notifier.dart';
import '../application/salon_image_patch.dart';
import '../application/salon_management_profile_notifier.dart';
import '../application/salon_service_catalog_notifier.dart';
import '../domain/salon.dart';
import '../domain/salon_service_catalog.dart';
import '../domain/salon_staff_member.dart';
import 'widgets/salon_cover_widgets.dart';
import 'widgets/salon_master_card.dart';
import 'widgets/salon_media_editors.dart';
import 'widgets/salon_reviews_section.dart';
import 'widgets/salon_services_accordion.dart';

/// Owner/admin editable profile for the salon identified by [salonId].
class SalonManagementProfileScreen extends ConsumerStatefulWidget {
  const SalonManagementProfileScreen({
    super.key,
    required this.salonId,
    this.tab,
    this.onTabSelected,
    this.embedded = false,
  });

  /// Backend Salon-row UUID of the profile being managed.
  final String salonId;

  /// CONTROLLED sub-tab index for the in-screen
  /// «Про салон»/«Команда»/«Послуги»/«Відгуки» switcher.
  ///
  /// `null` (the default, and every routed call site — `app_router.dart`'s
  /// `/salons/:salonId/manage`) leaves the switcher UNCONTROLLED: the screen
  /// keeps its own `_tab` in `State` and behaves exactly as it did before,
  /// starting on 0. Non-null hands ownership of the index to the caller —
  /// [SalonShellScreen] drives it from `salonManageTabProvider(salonId)` so
  /// the in-screen row and the shell's bottom nav stay one shared selection
  /// rather than two that silently disagree.
  ///
  /// Replaces the former `initialTab` (Phase 21.8), which was a one-way
  /// seed: it flowed shell -> screen on first build only and could never
  /// report a later in-screen tap back, which is precisely the desync this
  /// pair fixes. `initialTab: 1` becomes `tab: <watched>` +
  /// [onTabSelected].
  final int? tab;

  /// Fired on every in-screen tab tap, with the newly-selected index —
  /// including when [tab] is `null` (uncontrolled), where the screen ALSO
  /// updates its own `_tab`. `null` (the default) makes every existing
  /// routed call site behave identically to before.
  final ValueChanged<int>? onTabSelected;

  /// Phase 21.8 — `true` when this screen is mounted as one `IndexedStack`
  /// child of [SalonShellScreen] rather than as its own routed, back-
  /// navigable page. Additive, defaults to `false` so every existing call
  /// site (`app_router.dart`'s `/salons/:salonId/manage`) renders IDENTICALLY
  /// to before this phase.
  ///
  /// When `true`:
  ///   * the cover's `salon-manage-back` [CoverIconButton] is hidden — the
  ///     shell's own bottom nav is the only navigation surface, and there is
  ///     nothing on the Navigator stack to pop back to (H1a);
  ///   * [_bounceIfNotOwned] is skipped entirely (H1b) — the shell mounts
  ///     this screen TWICE (Салон + Команда) in one `IndexedStack`, so both
  ///     instances' `ref.listen` would otherwise fire on the same
  ///     `mySalonsProvider` emission and race two `context.go` calls. The
  ///     shell's own route guard (`salonManageGuard`, reused verbatim for
  ///     `/salons/:salonId/shell`) already binds ownership before this
  ///     screen ever mounts, so the second, screen-level check this bounce
  ///     exists for is redundant in the embedded context.
  final bool embedded;

  @override
  ConsumerState<SalonManagementProfileScreen> createState() =>
      _SalonManagementProfileScreenState();
}

class _SalonManagementProfileScreenState
    extends ConsumerState<SalonManagementProfileScreen> {
  static const double _coverHeight = 232;
  static const double _heroProtrusion = 116;

  /// UNCONTROLLED fallback — read ONLY when `widget.tab == null`. A
  /// controlled caller ([SalonShellScreen]) owns the index in a provider and
  /// this field is never consulted, so the two can never drift apart.
  int _tab = 0;

  void _openSettings() {
    context.pushOnce(RouteNames.salonManageSettings(widget.salonId));
  }

  void _openProfileEdit() =>
      context.pushOnce(RouteNames.salonProfileEdit(widget.salonId));

  void _openContactsEdit() =>
      context.pushOnce(RouteNames.salonContactsEdit(widget.salonId));

  /// Handles an in-screen tab tap. Updates local state only in the
  /// uncontrolled case, then ALWAYS reports upward so a controlled caller can
  /// reconcile its own (and, in the shell's case, the bottom nav's) index.
  void _onTabSelected(int index) {
    if (widget.tab == null) {
      setState(() => _tab = index);
    }
    widget.onTabSelected?.call(index);
  }

  /// Opens the destination for [member]'s roster row.
  ///
  /// The viewer's OWN row goes to their PERSONAL profile (`/profile/owner`,
  /// `/profile/admin`) — a first-person surface, not the management view of
  /// themselves. Every OTHER row keeps the Phase 21.5 destination, whose
  /// screen branches on [member.role] internally.
  void _openStaffMember(SalonStaffMember member) {
    final AuthSession? session = ref.read(authProvider).value;
    if (session is Authenticated && member.userId == session.user.id) {
      // Exhaustive over UserRole with NO wildcard, on `role_home.dart`'s own
      // precedent: a future sixth role must be a compile error here, not a
      // silent fall-through. The three null arms are unreachable —
      // `salonManageGuard` admits owner and admin only (D3, Phase 327) — and
      // fall through to the management destination rather than inventing one.
      final String? personal = switch (session.user.role) {
        UserRole.salonOwner => RouteNames.ownerOwnProfile,
        UserRole.salonAdmin => RouteNames.adminOwnProfile,
        UserRole.salonMaster ||
        UserRole.independentMaster ||
        UserRole.client => null,
      };
      if (personal != null) {
        context.pushOnce(personal);
        return;
      }
    }
    context.pushOnce(
      RouteNames.salonManageStaffMember(widget.salonId, member.userId),
    );
  }

  void _openInviteStaff() =>
      context.pushOnce(RouteNames.salonInviteStaff(widget.salonId));

  // mobile-security LOW follow-up (2026-08-28) — `salonManageGuard`'s
  // `SALON_OWNER` arm (`app_router.dart`) admits a cold deep link BEFORE
  // `mySalonsProvider` resolves (documented, synchronous-`redirect:`-only
  // design — see that guard's own comment). `GET /salons/{salonId}` (this
  // screen's own data source, `salonManagementProfileProvider`) is the SAME
  // publicly-readable endpoint `public_salon_profile_notifier.dart` uses, so
  // during that window a SALON_OWNER can see a fully-rendered shell of a
  // salon they do not own (not a privilege escalation — `PATCH`/`DELETE`
  // stay backend-gated — but a real exposure gap, same class as the
  // SALON_ADMIN one the guard already closed). Once `mySalonsProvider`
  // resolves, close the window here: bounce off this screen the instant the
  // owner's real salon list turns out not to contain [widget.salonId].
  // SALON_ADMIN is exempt — its ownership check (`User.salonId`) is already
  // synchronous in the guard, so there is no window to close, and gating on
  // role keeps this listener from ever touching `mySalonsProvider` for a
  // role that has no use for it (would otherwise reintroduce the same
  // unwanted-fetch shape the mobile-perf HIGH finding on that provider just
  // closed).
  void _bounceIfNotOwned(UserRole? role) {
    // Phase 21.8 H1b / mobile-security MEDIUM follow-up (2026-08-28) —
    // embedded (i.e. mounted inside `SalonShellScreen`'s `IndexedStack`) is
    // NOT this screen's job to ownership-bounce. The Salon Shell mounts this
    // screen TWICE in one `IndexedStack` (Салон + Команда, same `salonId`) —
    // if each instance carried its own `ref.listen` below, both would fire
    // on the SAME `mySalonsProvider` emission and race two `context.go`
    // calls (and since `roleHomePath(salonOwner)` now points at the shell's
    // own resolver, that race can loop). `SalonShellScreen` itself now owns
    // exactly ONE such listener for the whole shell instead — see its own
    // `_bounceIfNotOwned` in `salon_shell_screen.dart` — so this early
    // return just keeps this screen from adding a second, redundant one when
    // embedded. NOTE: this is NOT because the route guard already bound
    // ownership — `salonManageGuard`'s `SALON_OWNER` arm has a documented
    // "admit while `mySalonsProvider` is unresolved" window, which is
    // exactly what the shell's own listener (not the guard) closes.
    if (widget.embedded) return;
    if (role != UserRole.salonOwner) return;
    ref.listen<AsyncValue<List<Salon>>>(mySalonsProvider, (
      AsyncValue<List<Salon>>? previous,
      AsyncValue<List<Salon>> next,
    ) {
      // Concrete-subtype gate — `copyWithPrevious` keeps a stale `.value`
      // attached to a LATER `AsyncLoading`/`AsyncError` (e.g. mid-retry, or
      // right after a cross-account login on the same device), so only a
      // genuinely resolved `AsyncData` is ever trusted here — mirrors
      // `salonManageGuard`'s own gate in `app_router.dart` and
      // `SalonShellScreen`'s own `_bounceIfNotOwned`.
      if (next is! AsyncData<List<Salon>>) return;
      final List<Salon> salons = next.value;
      if (salons.any((Salon salon) => salon.id == widget.salonId)) return;
      if (context.mounted) context.go(roleHomePath(UserRole.salonOwner));
    });
  }

  /// Phase 369 — whether the owner's lost salon-photo pick probe ran.
  bool _recoveryScheduled = false;

  /// Phase 369 — resumes an Android process-death logo / cover pick for THIS
  /// salon, once per mount, post-frame (needs l10n + the editors mounted to
  /// keep the controller alive). Owner only; off Android it is a no-op. A pick
  /// for another salon / account / an avatar is drained, never resumed here.
  void _scheduleLostPickRecovery() {
    if (_recoveryScheduled) return;
    _recoveryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final double logo = SalonLogo.imageDiameter(
        _ManagementHeroCard.logoDiameter,
      );
      recoverLostSalonImage(
        host: this,
        salonId: widget.salonId,
        logoDecodeSize: Size(logo, logo),
        coverDecodeSize: Size(MediaQuery.sizeOf(context).width, _coverHeight),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // NARROWED to the role (Phase 367 audit, mobile-perf LOW) — see
    // `SalonShellScreen.build`: a bare watch rebuilt this screen on every
    // token refresh and own-avatar patch, and only the role is read here.
    final UserRole? role = ref.watch(authProvider.select(authUserRoleOrNull));
    _bounceIfNotOwned(role);
    // Same `isOwner` predicate `salon_settings_screen.dart` uses to gate its
    // owner-only rows — see [_AboutReadView.canEdit] for why the two "add"
    // links must not be offered to a SALON_ADMIN.
    final bool isOwner = role == UserRole.salonOwner;
    // Phase 369 audit (mobile-security LOW) — the logo / cover editors need
    // OWNERSHIP of THIS salon, not just the role: `salonManageGuard` admits a
    // SALON_OWNER before `mySalonsProvider` resolves, and the embedded shell
    // instance does not bounce itself. Only a SETTLED `AsyncData` that
    // contains [widget.salonId] unlocks them — [settledValueOrNull], the same
    // rule `patchImage` uses: stale `.value` on a later loading/error is
    // ignored, and so is a same-session refresh (`AsyncData` + `isLoading`,
    // e.g. after a salon was deleted or registered) whose in-flight list may
    // no longer contain this salon. Narrow select → a bool, so a list patch
    // elsewhere does not rebuild this screen; never watched for a non-owner
    // (no unwanted `/salons/mine`).
    final bool ownsSalon =
        isOwner &&
        ref.watch(
          mySalonsProvider.select(
            (AsyncValue<List<Salon>> a) =>
                settledValueOrNull(
                  a,
                )?.any((Salon s) => s.id == widget.salonId) ??
                false,
          ),
        );
    if (ownsSalon) _scheduleLostPickRecovery();
    // Phase 405 (9.10, D3) — who edits the SALON portfolio: the owner of
    // THIS salon (same settled-ownership rule as [ownsSalon]) or the salon's
    // admin (bound-salon check: `salonManageGuard`). The logo / cover stay
    // owner-only ([ownsSalon] → canEditMedia, unchanged). No uploader
    // branching anywhere (D8): a manager edits every salon photo.
    // 405 audit S2 — the admin arm checks the SESSION's bound salon too (the
    // same `canManageSalon` rule), so an admin moved to another salon
    // mid-session loses the affordances at once, not on the next navigation.
    // Narrow select → a String?, watched only for an admin; the lenient
    // selector (paired with the lenient role above) so a token refresh never
    // flips the editor off mid-upload. The backend stays the gate (D7).
    final bool canEditPortfolio = isOwner
        ? ownsSalon
        : role == UserRole.salonAdmin &&
              ref.watch(authProvider.select(authUserSalonIdOrNull)) ==
                  widget.salonId;
    if (canEditPortfolio) {
      // CONTROLLER LIFETIME — the write controller is auto-dispose and
      // disposing it cancels an in-flight upload. The «Про салон» rail
      // watches it, but unmounts on a tab switch — so the SCREEN keeps it
      // alive while an editor is here. `listen`: no screen rebuild per tick.
      ref.listen<List<PendingPortfolioUpload>>(
        portfolioEditControllerProvider(_salonPortfolioOwner(widget.salonId)),
        (_, _) {},
      );
    }
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(widget.salonId),
    );
    // Phase 414 perf — warm the «Посилання для запису» row of the salon
    // «Налаштування» (pushed from the loaded body's gear): keeping
    // [bookingLinksVisibleProvider] alive while this screen is mounted means
    // the settings row reads the SAME cached `/booking-links/mine` load on
    // arrival instead of popping in after it (shifting the rows below past
    // their entrance reveal). `listen`, not `watch`: the load never rebuilds
    // this screen. Owner / admin only — the only salon roles that may see
    // links — and only once the profile has loaded, i.e. once the gear that
    // leads to «Налаштування» exists.
    if ((isOwner || role == UserRole.salonAdmin) && async.hasValue) {
      ref.listen<bool>(bookingLinksVisibleProvider, (_, _) {});
    }
    final double topInset = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: BrandColors.base,
      // mobile-perf LOW fix (2026-09-13) — was `SingleChildScrollView` wrapping
      // a plain `Column`, which forced `_StaffTab`'s `GridView.builder` into
      // `shrinkWrap: true` + `NeverScrollableScrollPhysics` to get an
      // intrinsic extent, defeating `.builder`'s laziness (every roster row
      // built eagerly, off-screen or not). `CustomScrollView` + slivers keeps
      // the SAME single top-level scrollable (same physics/overscroll feel,
      // no new scrollbar) while letting `_StaffTab` contribute a genuinely
      // lazy `SliverGrid.builder`. Only one sub-tab is ever mounted at a time
      // (`_LoadedBody`'s `switch (tab)`, not a `TabBarView`/`IndexedStack`),
      // so there is no nested-scrollable or off-screen-tab hazard here.
      //
      // Pull-to-refresh (2026-10-05): another member may change their photo
      // (or the roster may change) while the shell keeps this screen mounted
      // — a pull refetches the salon + roster. Seamless: Riverpod 3's
      // invalidate keeps the loaded data on screen while the GETs run.
      // `parent: AlwaysScrollableScrollPhysics()` only makes a SHORT body
      // (loading / error) pullable; a body taller than the viewport scrolls
      // and bounces exactly as plain `BouncingScrollPhysics` did.
      body: AppRefreshIndicator(
        key: const Key('salon-manage-refresh'),
        edgeOffset: topInset,
        onRefresh: () async {
          final provider = salonManagementProfileProvider(widget.salonId);
          ref.invalidate(provider);
          try {
            await ref.read(provider.future);
          } on Object {
            // A failed refetch surfaces through the `error:` branch below —
            // it must not throw past the RefreshIndicator.
          }
        },
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.only(bottom: VelvetSpacing.xxl),
              sliver: async.when(
                loading: () => const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 120),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
                error: (Object e, _) => SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: topInset + VelvetSpacing.xxl),
                    child: ErrorState(
                      failure: e is Failure ? e : UnknownFailure(cause: e),
                      onRetry: () => ref.invalidate(
                        salonManagementProfileProvider(widget.salonId),
                      ),
                    ),
                  ),
                ),
                data: (SalonManagementProfileData data) {
                  final (Salon salon, List<SalonStaffMember> rawStaff) = data;
                  // NO CLIENT-SIDE FILTER — every row `GET /salons/{id}/staff`
                  // returns is rendered, the viewer's OWN row included (user
                  // decision, 2026-09-13: "each salon member can see hisself").
                  // What the roster contains is decided by the server: active
                  // masters plus active SALON_ADMIN users
                  // (`SalonService.java:721-735`) — never the owner as an owner,
                  // never an inactive member, never a pending invitee.
                  //
                  // TWO EARLIER FILTERS LIVED HERE AND BOTH ARE GONE. `314f6318`
                  // scoped an admin viewer to masters only, which hid every
                  // co-admin and made `rotateAdmin`
                  // (`PATCH /salons/{salonId}/admins/{userId}/salon`,
                  // admin-callable with no self-guard, `SalonService.java:789`)
                  // unreachable in-app — a co-admin's settings screen is only
                  // reachable from a row in this list. `41b271e5` narrowed it to
                  // self-exclusion, which the user has since overruled. DO NOT ADD
                  // A THIRD ONE: this is a roster, and a row missing from it
                  // silently removes the only route to whatever that row leads to.
                  //
                  // The audience rule the product does enforce lives on the OTHER
                  // surface — `public_salon_profile_screen.dart`, a different
                  // provider, endpoint and model (`GET /salons/{id}/masters`). That
                  // one stays master-only. Never express a client-audience rule
                  // here.
                  //
                  // The viewer's own row is not filtered but it IS routed
                  // differently — see [_openStaffMember].
                  return _LoadedBody(
                    salonId: widget.salonId,
                    salon: salon,
                    staff: rawStaff,
                    embedded: widget.embedded,
                    topInset: topInset,
                    coverHeight: _coverHeight,
                    heroProtrusion: _heroProtrusion,
                    tab: widget.tab ?? _tab,
                    onTabSelected: _onTabSelected,
                    canEdit: isOwner,
                    canEditMedia: ownsSalon,
                    canEditPortfolio: canEditPortfolio,
                    onOpenSettings: _openSettings,
                    onOpenStaffMember: _openStaffMember,
                    onInviteStaff: _openInviteStaff,
                    onAddDescription: _openProfileEdit,
                    onAddInstagram: _openContactsEdit,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab ORDER — the single semantic source of truth
// ---------------------------------------------------------------------------

/// Stable, translation-free identifiers for this screen's four sub-tabs, in
/// the order they render. Drives the tab body's `KeyedSubtree` key
/// (`salon-manage-tab-body-<key>`), so a widget test can name a tab without
/// touching Cyrillic copy.
///
/// PROMOTED (Phase 21.6 audit follow-up) from `_LoadedBody._tabKeys`, a
/// private `static const` on a private class — i.e. unreachable from any
/// test. [kSalonStaffSubTab] and the `1 =>` arm of [_LoadedBody]'s tab-body
/// switch were both bare indices into it with nothing asserting they agreed.
const List<String> kSalonManageTabKeys = <String>[
  'about',
  'staff',
  'services',
  'reviews',
];

/// The «Персонал» sub-tab index of [SalonManagementProfileScreen].
///
/// Lives HERE, beside the list it indexes, for the reason
/// [kSalonTeamNavTab]'s own doc gives: a constant naming a position in a list
/// is only reviewed alongside a re-order of that list when the two sit
/// together. Consumed by [SalonShellScreen] (nav ↔ sub-tab reconciliation),
/// [StaffSettingsScreen] and [MoveAdminSalonScreen] (post-write landing).
///
/// PINNED — `test/features/salon/presentation/staff_settings_screen_test.dart`
/// asserts BOTH `kSalonManageTabKeys[kSalonStaffSubTab] == 'staff'` and
/// `salonManageTabLabels(l10n)[kSalonStaffSubTab] == l10n.salonManageTabStaff`,
/// so re-ordering either the keys or the visible labels without moving this
/// constant fails at the unit tier instead of silently landing the viewer on
/// «Про салон».
const int kSalonStaffSubTab = 1;

/// The «Відгуки» sub-tab index of [SalonManagementProfileScreen] (phase 391).
/// Pinned like [kSalonStaffSubTab]: `salon_shell_screen_test.dart` asserts
/// `kSalonManageTabKeys[kSalonReviewsSubTab] == 'reviews'`.
const int kSalonReviewsSubTab = 3;

/// The visible tab-bar labels, in [kSalonManageTabKeys] order.
///
/// A function (not a `const` list) because the labels come from
/// [AppLocalizations] — raw Ukrainian in `lib/` is CI-fatal
/// (`no_raw_ui_strings`). Hoisted out of [_LoadedBody.build] so the pin above
/// can assert the ORDER the user actually sees, not just the key list.
List<String> salonManageTabLabels(AppLocalizations l10n) => <String>[
  l10n.salonTabAbout,
  l10n.salonManageTabStaff,
  l10n.salonTabServices,
  l10n.salonTabReviews,
];

// ---------------------------------------------------------------------------
// _LoadedBody — cover + hero + tab bar + tab body
// ---------------------------------------------------------------------------

class _LoadedBody extends StatelessWidget {
  const _LoadedBody({
    required this.salonId,
    required this.salon,
    required this.staff,
    required this.embedded,
    required this.topInset,
    required this.coverHeight,
    required this.heroProtrusion,
    required this.tab,
    required this.onTabSelected,
    required this.canEdit,
    required this.canEditMedia,
    this.canEditPortfolio = false,
    required this.onOpenSettings,
    required this.onOpenStaffMember,
    required this.onInviteStaff,
    required this.onAddDescription,
    required this.onAddInstagram,
  });

  final String salonId;
  final Salon salon;
  final List<SalonStaffMember> staff;

  /// Phase 21.8 — see [SalonManagementProfileScreen.embedded]. Hides the
  /// `salon-manage-back` cover control (H1a).
  final bool embedded;
  final double topInset;
  final double coverHeight;
  final double heroProtrusion;
  final int tab;
  final ValueChanged<int> onTabSelected;

  /// See [_AboutReadView.canEdit] — `true` only for a `SALON_OWNER`.
  final bool canEdit;

  /// Phase 369 — `true` only for a `SALON_OWNER` whose resolved
  /// `mySalonsProvider` list contains [salonId]. See
  /// [_CoverAndHero.canEditMedia].
  final bool canEditMedia;

  /// Phase 405 (D3) — see [_SalonManagePortfolioRail.editable].
  final bool canEditPortfolio;

  final VoidCallback onOpenSettings;
  final ValueChanged<SalonStaffMember> onOpenStaffMember;
  final VoidCallback onInviteStaff;
  final VoidCallback onAddDescription;
  final VoidCallback onAddInstagram;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final List<String> tabs = salonManageTabLabels(l10n);

    // mobile-perf LOW fix (2026-09-13) — this is a SLIVER now (was a
    // `Column`), since it is spliced straight into the screen's
    // `CustomScrollView.slivers` list (see that build method's own comment).
    // `SliverMainAxisGroup` composes the fixed cover/hero/tab-bar header with
    // the per-tab body sliver below into ONE sliver, exactly mirroring what
    // the old `Column`'s two children did as box widgets.
    return SliverMainAxisGroup(
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _CoverAndHero(
                coverHeight: coverHeight,
                heroProtrusion: heroProtrusion,
                topInset: topInset,
                salon: salon,
                embedded: embedded,
                onOpenSettings: onOpenSettings,
                canEditMedia: canEditMedia,
              ),
              const SizedBox(height: VelvetSpacing.lg),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: VelvetSpacing.lg,
                ),
                child: ProfileTabBar(
                  tabs: tabs,
                  selected: tab,
                  onSelect: onTabSelected,
                ),
              ),
              const SizedBox(height: VelvetSpacing.lg),
            ],
          ),
        ),
        KeyedSubtree(
          key: ValueKey<String>(
            'salon-manage-tab-body-${kSalonManageTabKeys[tab]}',
          ),
          child: switch (tab) {
            0 => SliverToBoxAdapter(
              child: _AboutReadView(
                salon: salon,
                canEdit: canEdit,
                canEditPortfolio: canEditPortfolio,
                onAddDescription: onAddDescription,
                onAddInstagram: onAddInstagram,
              ),
            ),
            1 => SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
              // Genuinely lazy — see `_StaffTab`'s own header comment.
              sliver: _StaffTab(
                salonId: salonId,
                staff: staff,
                onOpenMember: onOpenStaffMember,
                onInvite: onInviteStaff,
              ),
            ),
            // 2026-09-13 audit (M9) — `_ServicesTab` contributes SLIVERS now
            // (its own `SliverToBoxAdapter` for the loading / error / empty
            // branches, a `SliverList.builder` for the accordion), so the
            // category groups beneath it are genuinely lazy.
            //
            // NO outer horizontal padding here — same shape as tab 0 above.
            // `SalonServicesAccordion.sliver` and `SalonReviewsSection` each
            // apply `VelvetSpacing.lg` themselves (the public salon profile
            // relies on exactly that), so wrapping them again doubled the
            // gutter to 48 dp per side.
            //
            // OWNERSHIP IS PER BRANCH, NOT PER SCREEN (mobile-qa 2026-09-14 —
            // an earlier draft of this comment claimed "the gutter has ONE
            // owner: the child", which tab 1 six lines up contradicts and
            // which is the exact ambiguity that produced the doubling). The
            // real rule is weaker and checkable: EXACTLY ONE of the caller or
            // the child pads, per branch. Tabs 0/2/3 -> the child pads
            // (`_AboutReadView`:914, the accordion, the reviews section, and
            // `_ServicesTab`'s own empty branch). Tab 1 -> the CALLER pads,
            // because `_StaffTab` does not. Before changing ANY of the four,
            // check which side owns that one, and run the
            // `tab-body horizontal gutter (360 dp)` group in BOTH
            // `salon_management_profile_screen_test.dart` and
            // `public_salon_profile_screen_test.dart` — the shared children
            // have two consumers, and only that second file sees the other.
            2 => _ServicesTab(salonId: salonId),
            _ => SliverToBoxAdapter(
              child: SalonReviewsSection(salonId: salonId, reportable: true),
            ),
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Cover + hero
// ---------------------------------------------------------------------------

class _CoverAndHero extends StatelessWidget {
  const _CoverAndHero({
    required this.coverHeight,
    required this.heroProtrusion,
    required this.topInset,
    required this.salon,
    required this.embedded,
    required this.onOpenSettings,
    this.canEditMedia = false,
  });

  final double coverHeight;
  final double heroProtrusion;
  final double topInset;
  final Salon salon;

  /// Phase 21.8 H1a — when `true`, the back control is omitted: the shell has
  /// no Navigator entry to pop back to for this `IndexedStack` child.
  final bool embedded;
  final VoidCallback onOpenSettings;

  /// Phase 369 — `true` ONLY for a SALON_OWNER (locked 2026-10-04): the cover
  /// gets its upload overlays + the camera control, the hero logo its camera
  /// badge. A SALON_ADMIN gets the plain read-only marks — no badge, nothing
  /// tappable for upload (the backend 403s the endpoint anyway).
  final bool canEditMedia;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Stack(
      children: <Widget>[
        Padding(
          padding: EdgeInsets.only(bottom: heroProtrusion),
          child: canEditMedia
              ? SalonCoverEditor(
                  salonId: salon.id,
                  height: coverHeight,
                  topInset: topInset,
                  imageUrl: salon.coverImageUrl,
                )
              : SalonCover(
                  height: coverHeight,
                  topInset: topInset,
                  imageUrl: salon.coverImageUrl,
                ),
        ),
        if (!embedded)
          Positioned(
            top: topInset + VelvetSpacing.sm,
            left: VelvetSpacing.lg,
            child: CoverIconButton(
              key: const Key('salon-manage-back'),
              icon: Icons.arrow_back_ios_new_rounded,
              semanticLabel: l10n.salonProfileBackLabel,
              onTap: () => context.pop(),
            ),
          ),
        Positioned(
          top: topInset + VelvetSpacing.sm,
          right: VelvetSpacing.lg,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // Phase 369 — the owner's cover camera, first in the row.
              if (canEditMedia) ...<Widget>[
                SalonCoverEditButton(
                  salonId: salon.id,
                  coverHeight: coverHeight,
                  imageUrl: salon.coverImageUrl,
                ),
                const SizedBox(width: VelvetSpacing.sm),
              ],
              // Phase 361 — the approved design's frosted cover bell (docs/
              // signup-designs/SalonManagementDesign/lib/screens/
              // salon_profile_screen.dart:407-425), now LIVE: the dot follows
              // the GLOBAL unread flag (one per user across every owned salon
              // — this widget never reads a salon-scoped provider, so
              // switching salons never changes it) and the tap opens the feed.
              // The dot is baked into the asset — never an overlay dot.
              ConnectedNotificationBell(
                builder:
                    (
                      BuildContext context,
                      bool hasUnread,
                      String label,
                      VoidCallback onTap,
                    ) => CoverIconButton(
                      key: const Key('salon-manage-notifications'),
                      svgIcon: hasUnread
                          ? BeauticaAssetIcons.notificationUnread
                          : BeauticaAssetIcons.notificationPlain,
                      svgIconTint: hasUnread ? null : BrandColors.accentDeep,
                      semanticLabel: label,
                      onTap: onTap,
                    ),
              ),
              const SizedBox(width: VelvetSpacing.sm),
              CoverIconButton(
                key: const Key('salon-manage-settings'),
                icon: Icons.tune_rounded,
                iconColor: BrandColors.accentDeep,
                semanticLabel: l10n.salonManageSettingsSemanticLabel,
                onTap: onOpenSettings,
              ),
            ],
          ),
        ),
        Positioned(
          left: VelvetSpacing.lg,
          right: VelvetSpacing.lg,
          bottom: 0,
          child: _ManagementHeroCard(salon: salon, canEditMedia: canEditMedia),
        ),
      ],
    );
  }
}

/// The owner/admin identity card — logo + name + ★ rating · review count,
/// then the full resolved location (city → district → street + building)
/// and an optional location note. No inline edit affordances (editing lives
/// behind the settings hub → «Редагувати профіль»).
///
/// `ConsumerWidget` (Phase 21.14 — was `StatelessWidget`) so it can
/// `ref.watch` [resolvedLocalityProvider] for the city/district display
/// names (the provider also resolves the oblast, needed internally to drive
/// the cascade, but the oblast itself never renders here — product decision
/// 2026-08-29) — see [build] for the fallback chain and why
/// `salon.city`/`salon.region` are never read.
class _ManagementHeroCard extends ConsumerWidget {
  const _ManagementHeroCard({required this.salon, this.canEditMedia = false});

  final Salon salon;

  /// Phase 369 — see [_CoverAndHero.canEditMedia]. Swaps the logo for the
  /// owner's [SalonLogoEditor] (same 68 dp box, badge inside it).
  final bool canEditMedia;

  /// The hero logo's diameter, exposed for the recovery precache.
  static const double logoDiameter = _logoDiameter;

  static const double _logoDiameter = 68;

  /// Icon width (15) + the gap after it (`VelvetSpacing.xs + 1`) — the exact
  /// horizontal offset the address row's `Icon` + `SizedBox` already produce
  /// below, reused here so the location note lines up under the address
  /// TEXT, not under its leading pin icon.
  static const double _addressTextIndent = 15 + VelvetSpacing.xs + 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final String? monogram = salon.name.trim().isEmpty
        ? null
        : salon.name.trim()[0].toUpperCase();
    final String ratingLabel = salon.avgRating?.toStringAsFixed(1) ?? '—';

    // Phase 21.14 — this hero card renders the FULL resolved location
    // (city → district → street/building) rather than the legacy free-text
    // `city` + street/buildingNo it showed before. This is a DELIBERATE
    // extension beyond the approved design (`docs/signup-designs/
    // SalonManagementDesign/lib/screens/salon_profile_screen.dart:513-519`,
    // which renders only `'${salon.locality}, ${salon.address}'` — two
    // segments, no district, and no note row at all) — requested by the
    // user 2026-08-29. Do NOT "restore" the design's two-segment line.
    // The oblast (region) is deliberately excluded from this line too —
    // separate product decision, same date: a salon's oblast never renders
    // to the client, even though it is resolved below (see the doc on
    // `resolvedLocalityProvider`'s watch just above [addressLine]).
    //
    // `salon.city`/`salon.region` are never read here: both are legacy
    // free-text fields the backend stopped writing at Phase 10.6
    // (`SalonService.updateSalon` — see `Salon.city`'s own doc), so either
    // one can be stale (frozen at whatever it was before the salon's last
    // taxonomy edit) the moment a resolved oblast/city name is also on
    // screen — rendering both next to each other risks showing two
    // DIFFERENT addresses for the same salon.
    //
    // `resolvedLocalityProvider` resolves the taxonomy `oblastId`/`cityId`/
    // `districtId` UUIDs to display names via the SAME memoized
    // (`keepAlive: true`) `oblastList`/`cityList`/`districtList` provider
    // chain `SalonAddressEditScreen` uses — this scan was promoted out of
    // that screen's own private method into the shared provider (REUSE-FIRST;
    // see that provider's doc) rather than re-implemented here.
    //
    // ASYNC FALLBACK (chosen deliberately): `AsyncValue.value` is nullable in
    // Riverpod 3.x (the removed `valueOrNull` — see `auth_selectors.dart`)
    // and collapses BOTH "still loading" and "resolution failed" down to
    // `null` uniformly — no spinner, no error box ever enters this card.
    // Whatever is already known SYNCHRONOUSLY from `salon` itself
    // (street/buildingNo — plain fields, no lookup needed) renders on the
    // very first frame via [buildFullAddressLine]'s independent-per-segment
    // composition; the city/district text simply fills in on the
    // rebuild once the provider resolves. A salon whose lookup never
    // resolves (or fails) still shows its street/building line (or the
    // legacy `address` fallback below) — never nothing, never an error.
    final ResolvedLocality? resolved = ref
        .watch(
          resolvedLocalityProvider(
            oblastId: salon.oblastId,
            cityId: salon.cityId,
            districtId: salon.districtId,
          ),
        )
        .value;
    final String? addressLine =
        buildFullAddressLine(
          // A phase-330 read's own settlement label wins (the taxonomy
          // lookup resolves CITY-type settlements only — a village salon
          // rendered no locality); the lookup stays for the district and a
          // type-less read.
          cityName:
              savedSettlementShortLabel(l10n, salon.savedSettlement) ??
              resolved?.city?.name,
          districtName: resolved?.district?.name,
          street: salon.street,
          buildingNo: salon.buildingNo,
        ) ??
        // Last resort: a salon that predates Phase 10.6 (or was never
        // re-saved since) has no taxonomy fields at all — only the legacy
        // pre-composed `address` string is left. Mirrors the identical
        // fallback `public_salon_profile_screen.dart`'s `_streetLine` uses,
        // for the same reason (that field is frozen, not stale — it was
        // never overwritten because the salon was never re-saved).
        //
        // mobile-security MEDIUM fix — this used to assign `salon.address`
        // RAW, the same sanitizer bypass closed on `SalonHubCard` via
        // `buildLegacyAddressLine` (see that builder's doc). Routing through
        // it here closes the identical gap on this screen's hero card.
        buildLegacyAddressLine(salon.address);
    // Sanitization happens INSIDE `ExpandableNote` (must run on the exact
    // same string the widget measures for overflow AND renders) — mirrors
    // `public_master_profile_screen.dart`'s identical convention; not
    // pre-sanitized here.
    final String? noteText = (salon.locationNote?.trim().isNotEmpty ?? false)
        ? salon.locationNote
        : null;

    return NeumorphicCard(
      key: const Key('salon-manage-hero-card'),
      color: const Color(0xFFEDE4D5),
      padding: const EdgeInsets.all(VelvetSpacing.md + 2),
      // Logo centres against the FULL name+rating(+address) stack, not just
      // the name+rating row — a deliberate departure from
      // docs/signup-designs/SalonManagementDesign/lib/screens/
      // salon_profile_screen.dart:501-510, which keeps address in a second
      // band below an empty gutter (the logo then centres above the card's
      // true midpoint whenever an address is present). Requested by the
      // user 2026-08-29; the preview's two-band shape is intentionally NOT
      // restored.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (canEditMedia)
            SalonLogoEditor(
              salonId: salon.id,
              diameter: _logoDiameter,
              monogram: monogram,
              imageUrl: salon.avatarUrl,
            )
          else
            SalonLogo(
              diameter: _logoDiameter,
              monogram: monogram,
              imageUrl: salon.avatarUrl,
            ),
          const SizedBox(width: VelvetSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  salon.name,
                  key: const Key('salon-manage-name'),
                  style: VelvetText.displayName20,
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    RatingStar(
                      rating: salon.avgRating,
                      size: 16,
                      showLabel: false,
                    ),
                    const SizedBox(width: 4),
                    Text(ratingLabel, style: VelvetText.bodyStrong14),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '·  ${l10n.salonReviewCountLabel(salon.reviewCount)}',
                        style: VelvetText.feedbackMuted13,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (addressLine != null) ...<Widget>[
                  const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.location_on_outlined,
                          size: 15,
                          color: BrandColors.accentDeep,
                        ),
                      ),
                      const SizedBox(width: VelvetSpacing.xs + 1),
                      Expanded(
                        child: Text(
                          addressLine,
                          key: const Key('salon-manage-address'),
                          style: VelvetText.bookFeedbackSec13,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                // Phase 21.14 — `locationNote` on its own row beneath the
                // address, never folded into the address line itself
                // (mirrors `public_salon_profile_screen.dart`'s identical
                // separation). Gated independently of `addressLine != null`
                // — a salon with a note but no resolvable address (or no
                // address at all) must still show the note, not silently
                // drop it.
                if (noteText != null) ...<Widget>[
                  SizedBox(height: addressLine != null ? 2 : 5),
                  Padding(
                    padding: const EdgeInsets.only(left: _addressTextIndent),
                    child: ExpandableNote(
                      key: const Key('salon-manage-location-note'),
                      text: noteText,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Про салон tab — read-only view (editing lives in the dedicated edit
// screens reached from the settings hub — see the file-header EDIT note)
// ---------------------------------------------------------------------------

/// The ONE `PortfolioOwner.salon` construction in this file — the salon's
/// own portfolio (locked rule: salon photos belong to the salon only).
PortfolioOwner _salonPortfolioOwner(String salonId) =>
    PortfolioOwner.salon(salonId);

/// Phase 404 (9.9, D2/D3) — the salon's portfolio on «Про салон» for an
/// owner or bound admin. Loading → placeholder tiles (existing look); error →
/// inline retry line; empty → «Додайте перші фото робіт»; data → real tiles.
///
/// Phase 405 (9.10) — [editable] adds the add tile, remove badges on EVERY
/// photo (D8), pending uploads and «Портфоліо · n/30», driven by the shared
/// [PortfolioEditActions] (same flow as the master's own rail).
class _SalonManagePortfolioRail extends ConsumerStatefulWidget {
  const _SalonManagePortfolioRail({
    required this.salonId,
    this.editable = false,
  });

  final String salonId;

  /// The viewer manages this salon's portfolio — the screen's
  /// `canEditPortfolio` (D3). `false` → the 404 read-only rail.
  final bool editable;

  @override
  ConsumerState<_SalonManagePortfolioRail> createState() =>
      _SalonManagePortfolioRailState();
}

class _SalonManagePortfolioRailState
    extends ConsumerState<_SalonManagePortfolioRail> {
  /// Stored photos whose delete is in flight (optimistic hide, D5).
  final Set<String> _hidden = <String>{};

  /// Phase 613 — a gallery pick + compress is running (no pending tile yet).
  bool _picking = false;

  PortfolioOwner get _owner => _salonPortfolioOwner(widget.salonId);

  @override
  Widget build(BuildContext context) {
    final PortfolioOwner owner = _owner;
    final AsyncValue<List<PortfolioPhoto>> async = ref.watch(
      portfolioProvider(owner),
    );
    if (!widget.editable) {
      return PortfolioRail.fromAsync(
        async,
        railKey: const Key('salon-manage-portfolio'),
        onRetry: () => ref.invalidate(portfolioProvider(owner)),
        // Phase 407 (D3) — the read-only rail opens the viewer too.
        onPhotoTap: (int i) => showPortfolioPhotoViewer(
          context,
          heroTagOf: PortfolioRail.heroTag,
          async.value ?? const <PortfolioPhoto>[],
          i,
        ),
      );
    }
    final List<PendingPortfolioUpload> pending = ref.watch(
      portfolioEditControllerProvider(owner),
    );
    final PortfolioEditActions actions = PortfolioEditActions(
      host: this,
      owner: owner,
      readController: () =>
          ref.read(portfolioEditControllerProvider(_owner).notifier),
      setHidden: (String id, {required bool hidden}) {
        if (!mounted) return;
        setState(() => hidden ? _hidden.add(id) : _hidden.remove(id));
      },
      setPicking: ({required bool picking}) {
        if (!mounted) return;
        setState(() => _picking = picking);
      },
      // Snacks outlive the rail (a tab switch mid-upload): the SCREEN keeps
      // the controller alive, so its context carries the result. No
      // dependency registered (rebuild-free).
      resultHost: () =>
          context.findAncestorStateOfType<_SalonManagementProfileScreenState>(),
    );
    final AsyncValue<List<PortfolioPhoto>> shown = _hidden.isEmpty
        ? async
        : async.whenData(
            (List<PortfolioPhoto> l) => <PortfolioPhoto>[
              for (final PortfolioPhoto p in l)
                if (!_hidden.contains(p.id)) p,
            ],
          );
    return PortfolioRail.fromAsync(
      shown,
      railKey: const Key('salon-manage-portfolio'),
      onRetry: () => ref.invalidate(portfolioProvider(owner)),
      onAdd: actions.add,
      onDelete: actions.delete,
      pending: pending,
      onRetryPending: actions.retry,
      onDiscardPending: actions.discard,
      showCount: true,
      busy: _picking,
      // Phase 407 (D3/D5) — the viewer gets the list this rail SHOWS.
      onPhotoTap: (int i) => showPortfolioPhotoViewer(
        context,
        heroTagOf: PortfolioRail.heroTag,
        shown.value ?? const <PortfolioPhoto>[],
        i,
      ),
    );
  }
}

class _AboutReadView extends StatelessWidget {
  const _AboutReadView({
    required this.salon,
    required this.canEdit,
    this.canEditPortfolio = false,
    required this.onAddDescription,
    required this.onAddInstagram,
  });

  final Salon salon;

  /// Phase 405 (D3) — owner of THIS salon or its admin: the portfolio rail
  /// gets its editor affordances. Independent of [canEdit] (owner-only).
  final bool canEditPortfolio;

  /// `true` only for a `SALON_OWNER` — the two "add" links below push the
  /// `/manage/settings/{profile-edit,contacts-edit}` routes, which are gated
  /// by `salonManageOwnerOnlyGuard` (owner-only by locked design: "admins
  /// cannot edit salon info"). Offering an admin a link that would bounce
  /// them straight back is worse than not offering it, so the predicate here
  /// is deliberately the SAME `isOwner` one `salon_settings_screen.dart`
  /// already uses to gate the rows that push those very routes.
  final bool canEdit;

  final VoidCallback onAddDescription;
  final VoidCallback onAddInstagram;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final String? description = (salon.description?.trim().isNotEmpty ?? false)
        ? salon.description!.trim()
        : null;
    final String? phone = (salon.phone?.trim().isNotEmpty ?? false)
        ? salon.phone!.trim()
        : null;
    final String? instagram = (salon.instagramUrl?.isNotEmpty ?? false)
        ? salon.instagramUrl
        : null;

    // COMPOSITION — the «Контакти» section is normally gated on "at least one
    // contact exists" (the same gate `public_salon_profile_screen.dart`
    // uses). The owner's add-link needs somewhere to live when NEITHER
    // contact is on file, so it joins that gate as a third term rather than
    // being hoisted into its own section: the heading stays a real heading
    // for the rows beneath it, and a non-owner (admin) viewer still sees the
    // exact two-term behaviour — section hidden when both are empty.
    final bool showAddInstagram = canEdit && instagram == null;

    // Phase 591 — the portfolio rail is FULL-BLEED, so this tab pads its OTHER
    // sections itself (same gutter as before) and leaves the rail unpadded.
    const EdgeInsets gutter = EdgeInsets.symmetric(
      horizontal: VelvetSpacing.lg,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: gutter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (description != null)
                Text(
                  description,
                  key: const Key('salon-manage-about-text'),
                  style: VelvetText.bodyStrong(),
                )
              else if (canEdit)
                // The muted «Опис салону поки не додано» placeholder was dead
                // text on an editable screen — an empty state is an invitation to
                // act, so the owner gets the action instead of the observation.
                AddLink(
                  key: const Key('salon-manage-add-description'),
                  label: l10n.salonManageAddDescriptionLink,
                  onTap: onAddDescription,
                )
              else
                Text(
                  l10n.salonAboutEmpty,
                  key: const Key('salon-manage-about-text'),
                  style: VelvetText.feedback(BrandColors.muted),
                ),
            ],
          ),
        ),
        // Phase 404 (9.9) — the SALON's real portfolio (locked rule: salon
        // photos show only in salon contexts). Owner and bound admin alike.
        // REUSE-FIRST — [PortfolioRail] (shared/widgets/portfolio_rail.dart);
        // no «Всі фото» link (viewer = 407), no add tile yet (405).
        const SizedBox(height: VelvetSpacing.xl),
        _SalonManagePortfolioRail(
          salonId: salon.id,
          editable: canEditPortfolio,
        ),
        if (phone != null || instagram != null || showAddInstagram)
          Padding(
            padding: gutter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const SizedBox(height: VelvetSpacing.xl),
                Padding(
                  padding: const EdgeInsets.only(
                    left: 4,
                    bottom: VelvetSpacing.xs,
                  ),
                  child: Text(
                    l10n.masterContactsLabel,
                    style: VelvetText.sectionLabel(),
                  ),
                ),
                if (phone != null)
                  ContactTile(
                    key: const Key('salon-manage-contact-phone'),
                    icon: Icons.phone_outlined,
                    value: phone,
                    semanticLabel: l10n.phoneLabel,
                    // Dialing out is not in this phase's Implementation Steps —
                    // editing (not calling) is the affordance this tab offers.
                    onTap: () {},
                  ),
                if (phone != null && (instagram != null || showAddInstagram))
                  const SizedBox(height: VelvetSpacing.sm + 2),
                if (instagram != null)
                  ContactTile(
                    key: const Key('salon-manage-contact-instagram'),
                    icon: Icons.alternate_email,
                    label: l10n.masterInstagramLabel,
                    value: instagram,
                    semanticLabel: l10n.masterInstagramLabel,
                    onTap: () => _openInstagram(context, instagram),
                  )
                else if (showAddInstagram)
                  // Renders as the SAME ContactTile row shape the populated
                  // Instagram value uses (glyph well + «Instagram» caption +
                  // chevron) so the empty state reads as "this field, unset"
                  // rather than a disconnected inline link. `valueIsPlaceholder`
                  // swaps the value slot to the link-weight mocha style so
                  // «Додати посилання» still reads as an invitation, not as a
                  // real handle.
                  ContactTile(
                    key: const Key('salon-manage-add-instagram'),
                    icon: Icons.alternate_email,
                    label: l10n.masterInstagramLabel,
                    value: l10n.salonManageAddInstagramLink,
                    valueIsPlaceholder: true,
                    // Distinct from the populated tile's semantic label — a
                    // screen-reader user must hear that this ADDS a link, not
                    // that it opens an existing Instagram.
                    semanticLabel: l10n.salonManageAddInstagramLink,
                    onTap: onAddInstagram,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  static Future<void> _openInstagram(BuildContext context, String rawValue) =>
      openExternalUri(
        context,
        canonicalInstagramUri(rawValue),
        errorMessage: AppLocalizations.of(context).masterInstagramOpenError,
        logName: 'feature.salon.management',
      );
}

// `_AddLink` — PROMOTED to `lib/shared/widgets/add_link.dart` as `AddLink`
// (Phase 351, REUSE-FIRST). The Instagram empty state does NOT use it —
// it renders as a [ContactTile] instead (glyph well + «Instagram» caption +
// chevron, matching the populated row's shape) — see the `showAddInstagram`
// branch above. The master's own-profile empty-bio affordance
// (`MasterProfileScreen`, `SalonMasterProfileScreen`) is the second consumer
// that motivated the promotion.

// ---------------------------------------------------------------------------
// Персонал tab — staff management grid
// ---------------------------------------------------------------------------

class _StaffTab extends StatelessWidget {
  const _StaffTab({
    required this.salonId,
    required this.staff,
    required this.onOpenMember,
    required this.onInvite,
  });

  final String salonId;
  final List<SalonStaffMember> staff;
  final ValueChanged<SalonStaffMember> onOpenMember;
  final VoidCallback onInvite;

  // mobile-perf LOW fix (2026-09-13) — this widget is a SLIVER now (was a
  // `Column` wrapping a `GridView.builder(shrinkWrap: true, physics:
  // NeverScrollableScrollPhysics())`). `shrinkWrap: true` forces a
  // `GridView` to lay out — and therefore BUILD — every child up front to
  // compute its own intrinsic extent, which defeats `.builder`'s laziness
  // entirely: every roster row was being built eagerly regardless of
  // whether it was ever scrolled into view. `SliverGrid.builder` (a genuine
  // `SliverChildBuilderDelegate` sliver, spliced into the screen's own
  // `CustomScrollView` — see `_LoadedBody` and the screen's `build()`) has no
  // such requirement: it only builds the cells the current viewport (plus
  // `cacheExtent`) actually needs.
  //
  // Rendered content, spacing, cross-axis count, card height and the
  // trailing "invite" tile are all UNCHANGED — this is a rendering-mechanism
  // change only, verified byte-identical against
  // `test/golden/salon_management_staff_grid_golden_test.dart`'s
  // pre-refactor baseline.
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SliverMainAxisGroup(
      slivers: <Widget>[
        if (staff.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              key: const Key('salon-manage-staff-empty'),
              padding: const EdgeInsets.only(bottom: VelvetSpacing.md),
              child: Text(
                l10n.salonManageStaffEmpty,
                style: VelvetText.feedback(BrandColors.muted),
              ),
            ),
          ),
        SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: VelvetSpacing.md,
            crossAxisSpacing: VelvetSpacing.md,
            mainAxisExtent: salonMasterCardHeight(
              MediaQuery.textScalerOf(context),
            ),
          ),
          itemCount: staff.length + 1,
          itemBuilder: (BuildContext context, int i) {
            if (i == staff.length) {
              return _AddStaffTile(onTap: onInvite);
            }
            final SalonStaffMember member = staff[i];
            final bool isAdmin = member.role == SalonStaffRole.admin;
            final String? ownTitle = member.professionalTitle?.trim();
            // Phase 21.5 — the roster now includes admins (previously
            // masters-only): an admin has no professional title, so it
            // always shows the admin role label; a master falls back to the
            // generic label for their own [MasterType] when no own title is
            // set. That fallback is keyed on `masterType`, NOT on `role`:
            // the salon's OWNER is auto-enrolled as a master of their own
            // salon, so they arrive here as `role: master` with a null
            // title, and must read «Власник салону» rather than «Майстер
            // салону». A null `masterType` (an unrecognised wire role)
            // keeps the old salon-master wording.
            final String role = isAdmin
                ? l10n.salonStaffRoleAdmin
                : (ownTitle != null && ownTitle.isNotEmpty)
                ? ownTitle
                : masterRoleLabel(
                    member.masterType ?? MasterType.salonMaster,
                    l10n,
                  );
            return SalonMasterCard(
              key: Key('salon-manage-staff-card-${member.userId}'),
              name: member.firstName,
              role: role,
              // Admins take no bookings and carry no rating — the ★ row is
              // hidden on their card (user request, 2026-10-05). Masters,
              // owner-masters included, keep it.
              ratingLabel: !isAdmin && member.reviewCount > 0
                  ? (member.avgRating?.toStringAsFixed(1) ?? '—')
                  : '—',
              showRating: !isAdmin,
              avatarIndex: i,
              imageUrl: member.avatarUrl,
              onTap: () => onOpenMember(member),
            );
          },
        ),
      ],
    );
  }
}

/// The trailing "invite staff" tile, always the last cell in the «Персонал»
/// grid. Reuses [SalonMasterCard]'s exact shell dimensions
/// ([salonMasterCardHeight], `VelvetRadii.card`, `VelvetShadows.extrudedCard`)
/// so it sits flush with the real cards, but there is no existing production
/// "add tile" widget to reuse (the client-facing masters grid never has one) —
/// this is a small, genuinely new widget, private to this screen.
class _AddStaffTile extends StatefulWidget {
  const _AddStaffTile({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_AddStaffTile> createState() => _AddStaffTileState();
}

class _AddStaffTileState extends State<_AddStaffTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: l10n.salonManageAddStaffLabel,
      child: GestureDetector(
        key: const Key('salon-manage-add-staff'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: salonMasterCardHeight(MediaQuery.textScalerOf(context)),
            decoration: BoxDecoration(
              color: BrandColors.base,
              borderRadius: BorderRadius.circular(VelvetRadii.card),
              boxShadow: _pressed ? null : VelvetShadows.extrudedCard,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: VelvetSpacing.md - 2,
              vertical: VelvetSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Container(
                  height: 73,
                  width: 73,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: BrandColors.accent.withValues(alpha: 0.10),
                    border: Border.all(
                      color: BrandColors.accent.withValues(alpha: 0.55),
                      width: 1.4,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.add_rounded,
                      color: BrandColors.accentDeep,
                      size: 36,
                    ),
                  ),
                ),
                const SizedBox(height: VelvetSpacing.sm),
                Text(
                  l10n.salonManageAddStaffLabel,
                  style: VelvetText.subheading13Accent,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Послуги tab — reuses the same read the public profile uses
// ---------------------------------------------------------------------------

class _ServicesTab extends ConsumerWidget {
  const _ServicesTab({required this.salonId});

  final String salonId;

  /// Contributes SLIVERS, not a box (2026-09-13 audit, M9) — the accordion
  /// below is the tab's only unbounded content, and wrapping it in a
  /// `SliverToBoxAdapter` forced every category group to build eagerly. The
  /// three non-list branches keep their box widgets inside a
  /// `SliverToBoxAdapter`; the list branch is a real `SliverList.builder`.
  ///
  /// Each branch owns its OWN horizontal gutter — the caller adds none. The
  /// accordion self-pads, `ErrorState` self-pads, the spinner is centred, and
  /// the empty label pads here. Same split the public salon profile's
  /// `_ServicesTab` uses.
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final AsyncValue<List<SalonServiceCategoryEntry>> async = ref.watch(
      salonServiceCatalogProvider(salonId),
    );

    return async.when(
      loading: () => const SliverToBoxAdapter(
        child: Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: VelvetSpacing.xl),
            child: CircularProgressIndicator(),
          ),
        ),
      ),
      error: (Object e, _) => SliverToBoxAdapter(
        child: ErrorState(
          failure: e is Failure ? e : UnknownFailure(cause: e),
          onRetry: () => ref.invalidate(salonServiceCatalogProvider(salonId)),
        ),
      ),
      data: (List<SalonServiceCategoryEntry> categories) => categories.isEmpty
          ? SliverToBoxAdapter(
              child: Padding(
                // Same key the public salon profile's empty branch carries
                // (`public_salon_profile_screen.dart:1779`) — this branch is
                // the one that GAINED its own gutter when the outer
                // `SliverPadding` came off, so it needs a locale-independent
                // handle for the geometry pin in
                // `salon_management_profile_screen_test.dart`.
                key: const Key('salon-services-empty'),
                padding: const EdgeInsets.symmetric(
                  horizontal: VelvetSpacing.lg,
                ),
                child: Text(
                  l10n.salonServicesEmpty,
                  style: VelvetText.feedback(BrandColors.muted),
                ),
              ),
            )
          : SalonServicesAccordion.sliver(categories: categories),
    );
  }
}
