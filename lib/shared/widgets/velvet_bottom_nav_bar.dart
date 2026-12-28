// Phase 4.2 — VelvetBottomNavBar (originally authored alongside ProfileAvatar
// in `features/master/presentation/widgets/profile_avatar.dart`).
//
// Moved here (Phase 7.14) so it can be reused across features — the master
// profile screen AND the master «Мої записи» screen both render this exact
// bar — without a cross-feature `presentation/`-to-`presentation/` import,
// which the architecture's layering rule forbids (booking/presentation may
// import shared/, never master/presentation/ directly). Mirrors the Phase
// 13.6 move of `ContactTile` to this same directory for the identical
// reason. `features/master/presentation/widgets/profile_avatar.dart` now
// re-exports this file so its existing import sites (master_profile_screen
// .dart, the nav-bar navigation/routing tests) keep working unchanged.
//
// Ported verbatim from
// `docs/signup-designs/MasterProfileScreen/lib/widgets/profile_widgets.dart`.
// `VelvetColors.*` → `BrandColors.*`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/pending_booking_actions_count.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/shared/widgets/count_badge.dart';
import 'package:beautica_mobile/shared/widgets/nav_selection_capsule.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';

/// Resolves one tile's localised label. A top-level function reference is a
/// compile-time constant in Dart, so [_navItems] stays `const` — the labels
/// move to ARB without the list losing its const-ness or any tile gaining a
/// per-frame allocation.
typedef _NavLabel = String Function(AppLocalizations l10n);

String _servicesLabel(AppLocalizations l10n) => l10n.masterNavTabServices;
String _bookingsLabel(AppLocalizations l10n) => l10n.masterNavTabBookings;
String _scheduleLabel(AppLocalizations l10n) => l10n.masterNavTabSchedule;
String _clientsLabel(AppLocalizations l10n) => l10n.providerNavClients;
String _profileLabel(AppLocalizations l10n) => l10n.masterNavTabProfile;

class _NavItem {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;

  /// Localised label resolver — see [_NavLabel]. Was a raw `String` holding a
  /// hardcoded Ukrainian literal until the 2026-09-13 audit: a literal inside
  /// a `const _NavItem(...)` record is exactly the helper-indirection shape
  /// the `no_raw_ui_strings` CI gate cannot see statically.
  final _NavLabel label;
}

/// Full left→right layout: [Послуги(0)] [Мої записи(1)] [Графік(2)]
/// [Клієнти(3)] [Профіль(4)] (M509 inserted «Клієнти» before «Профіль»).
const List<_NavItem> _navItems = <_NavItem>[
  _NavItem(
    icon: Icons.design_services_outlined,
    activeIcon: Icons.design_services_rounded,
    label: _servicesLabel,
  ),
  _NavItem(
    icon: Icons.event_note_outlined,
    activeIcon: Icons.event_note_rounded,
    label: _bookingsLabel,
  ),
  _NavItem(
    icon: Icons.calendar_month_outlined,
    activeIcon: Icons.calendar_month_rounded,
    label: _scheduleLabel,
  ),
  _NavItem(
    // M509 (approved design): `contacts`, not `group` — see
    // `SalonBottomNav.ownerAdminItems` for the same pick.
    icon: Icons.contacts_outlined,
    activeIcon: Icons.contacts_rounded,
    label: _clientsLabel,
  ),
  _NavItem(
    icon: Icons.person_outline,
    activeIcon: Icons.person_rounded,
    label: _profileLabel,
  ),
];

/// The «Клієнти» tile's index in [_navItems] (M509).
const int kMasterClientsNavTab = 3;

/// The «Профіль» tile's index in [_navItems] (3 before M509).
const int kMasterProfileNavTab = 4;

/// One arrival at a page whose bar can be replaced while the user looks at it
/// (a gate's loading / error scaffold, then the screen with its own bar).
/// Only the FIRST bar mounted under it grows its capsule in.
class VelvetNavArrival extends StatefulWidget {
  const VelvetNavArrival({super.key, required this.child});

  final Widget child;

  @override
  State<VelvetNavArrival> createState() => _VelvetNavArrivalState();
}

class _VelvetNavArrivalState extends State<VelvetNavArrival> {
  bool _barShown = false;

  @override
  Widget build(BuildContext context) =>
      _NavArrivalMarker(state: this, child: widget.child);
}

class _NavArrivalMarker extends InheritedWidget {
  const _NavArrivalMarker({required this.state, required super.child});

  final _VelvetNavArrivalState state;

  @override
  bool updateShouldNotify(_NavArrivalMarker oldWidget) => false;
}

/// Neumorphic bottom navigation bar for the master surface. The bar is
/// extruded from the surface — a top-facing light highlight raises it above the
/// content, the dark shadow anchors it to the page floor.
///
/// [activeIndex] selects the highlighted item (0 = Послуги, 1 = Мої записи,
/// 2 = Графік, 3 = Клієнти, 4 = Профіль). A camel accent pill floats above the active icon.
///
/// Every master "tab" screen renders its OWN instance of this bar (the master
/// surface has no `StatefulShellRoute` — see `app_router.dart`'s
/// `RouteNames.masterBookings` registration comment) with `activeIndex` set to
/// that screen's own tile: `MasterProfileScreen` (through `ProfileScaffold`),
/// `MasterBookingsScreen` (wrapping `BookingsDiscoveryView`),
/// `ServicesListScreen`, and `MasterScheduleScreen` all pass this bar to their
/// own `Scaffold.bottomNavigationBar` — one convention, applied identically on
/// all four, never inlined into a scrollable body or nested inside the body's
/// own `SafeArea` (either breaks the inset accounting this bar's bottom
/// margin relies on — see `ProfileScaffold.bottomNavBar`'s doc
/// comment for the concrete failure mode this shipped as).
///
/// Ported verbatim from
/// `docs/signup-designs/MasterProfileScreen/lib/widgets/profile_widgets.dart`.
/// `VelvetColors.*` → `BrandColors.*`.
class VelvetBottomNavBar extends StatelessWidget {
  const VelvetBottomNavBar({
    super.key,
    required this.activeIndex,
    this.scheduleRoute,
    this.profileRoute,
    this.servicesRoute,
    this.bookingsRoute,
    this.clientsRoute,
    this.showSetupHints = false,
    this.showBookingsBadge = false,
    this.bookingsBadgeAsOwnerMaster = false,
  });

  final int activeIndex;

  /// 2026-11-05 — additive, default `false` (every caller that does not pass
  /// it renders exactly as before: no `Consumer`, no provider watch, no
  /// badge). `true` puts the red «Архів» pending-actions count on tile 1
  /// («Записи») — the same [CountBadgeAnchor] spec, the same
  /// [pendingBookingActionsCountProvider] family key the «Архів» icon reads
  /// (so both share one request and every existing invalidation refreshes
  /// both). The scope is resolved from the SESSION ROLE by
  /// [pendingActionsScopeForRole]; any role it maps to `null` (SALON_MASTER,
  /// a SALON_OWNER without [bookingsBadgeAsOwnerMaster], a still-settling
  /// session) gets no badge and NO request — so `true` is safe on a
  /// role-shared screen, but the SALON_MASTER bars leave it off regardless.
  final bool showBookingsBadge;

  /// With [showBookingsBadge]: `true` on the owner master-mode bars
  /// (`_kOwnerMasterNavBars`), so a SALON_OWNER reads its own-row
  /// `.me(asMaster: true)` count. Ignored when [showBookingsBadge] is off.
  final bool bookingsBadgeAsOwnerMaster;

  /// 2026-10-30 — additive, default `false` (every caller that does not pass
  /// it renders exactly as before: no `Consumer`, no provider watch, no dot).
  /// `true` lets tiles 0 («Послуги») and 2 («Графік») show a small mocha
  /// [CountBadge.dot] plus a semantics hint while that setup step is missing,
  /// driven by [masterNavSetupHintsProvider] (the phase 416 booking-link
  /// readiness rule). That provider is itself INDEPENDENT_MASTER-only and
  /// "nothing missing" while loading or errored, so passing `true` on a
  /// role-shared screen is safe. The owner master-mode bars
  /// (`_kOwnerMasterNavBars`) deliberately leave it off — the owner's own
  /// catalogue/schedule are not what that provider reads.
  final bool showSetupHints;

  /// Phase 310 D1 — additive override for tile 2's («Графік») destination.
  /// `null` (every current caller) means `RouteNames.masterSchedule`,
  /// byte-identical to before this param existed. Any override MUST also be
  /// a top-level tab root — see [_VelvetNavTile._routeFor]'s doc for why
  /// `context.go` relies on that.
  final String? scheduleRoute;

  /// Phase 310 D2 — additive override for tile 3's («Профіль») destination.
  /// `null` (every current caller except `master_schedule_screen.dart`)
  /// means `RouteNames.masterProfile`, byte-identical to before this param
  /// existed. Same top-level-tab-root precondition as [scheduleRoute].
  final String? profileRoute;

  /// Phase 321 D1 — additive override for tile 0's («Послуги») destination.
  /// `null` (every current caller except `salon_master_profile_screen.dart`
  /// and `master_schedule_screen.dart`) means `RouteNames.services`,
  /// byte-identical to before this param existed. Same top-level-tab-root
  /// precondition as [scheduleRoute] / [profileRoute].
  final String? servicesRoute;

  /// 2026-09-13 audit (M6) — additive override for tile 1's («Мої записи»)
  /// destination, completing the four-tile override set. `null` (the
  /// INDEPENDENT_MASTER call sites) means [RouteNames.masterBookings],
  /// byte-identical to before this param existed. Same top-level-tab-root
  /// precondition as [scheduleRoute] / [profileRoute] / [servicesRoute].
  ///
  /// Phase 330 — the three SALON_MASTER call sites now pass
  /// [RouteNames.salonMasterBookings]. Tile 1 was the last tile on that
  /// role's bar with no `/staff/*` counterpart; with this wired, none of the
  /// four bounces for a SALON_MASTER any more.
  final String? bookingsRoute;

  /// M509 — additive override for tile 3's («Клієнти») destination. `null`
  /// (the INDEPENDENT_MASTER call sites) means [RouteNames.masterClients].
  /// The SALON_MASTER bars pass [RouteNames.salonMasterClients], the owner
  /// master-mode bars [RouteNames.ownerMasterClients]. Same
  /// top-level-tab-root precondition as the other overrides.
  final String? clientsRoute;

  static const BorderRadius _pillRadius = BorderRadius.all(Radius.circular(28));

  _VelvetNavTile _buildTile(
    int i, {
    bool setupHint = false,
    int pendingCount = 0,
    bool growOnMount = false,
  }) => _VelvetNavTile(
    key: Key('master-nav-tile-$i'),
    item: _navItems[i],
    index: i,
    active: i == activeIndex,
    scheduleRoute: scheduleRoute,
    profileRoute: profileRoute,
    servicesRoute: servicesRoute,
    bookingsRoute: bookingsRoute,
    clientsRoute: clientsRoute,
    setupHint: setupHint,
    pendingCount: pendingCount,
    growOnMount: growOnMount,
  );

  /// Tiles 0 and 2 watch their setup-hint provider ONLY when
  /// [showSetupHints] is on; every other tile — and every tile when it is
  /// off — is the plain pre-2026-10-30 tile.
  ///
  /// Tile 1 watches the pending-actions count ONLY when [showBookingsBadge]
  /// is on AND the session role resolves a scope (never for SALON_MASTER).
  Widget _tile(int i, bool grow) {
    if (i == 1 && showBookingsBadge) {
      return Consumer(
        builder: (BuildContext context, WidgetRef ref, Widget? _) {
          final PendingActionsScope? scope = pendingActionsScopeForRole(
            ref.watch(authProvider.select(authUserRoleSettledOrNull)),
            asOwnerMaster: bookingsBadgeAsOwnerMaster,
          );
          if (scope == null) return _buildTile(i, growOnMount: grow);
          return _buildTile(
            i,
            growOnMount: grow,
            pendingCount:
                ref.watch(
                  pendingBookingActionsCountProvider(
                    scope,
                  ).select(pendingActionsBadgeCount),
                ) ??
                0,
          );
        },
      );
    }
    if (!showSetupHints || (i != 0 && i != 2)) {
      return _buildTile(i, growOnMount: grow);
    }
    return Consumer(
      builder: (BuildContext context, WidgetRef ref, Widget? _) => _buildTile(
        i,
        growOnMount: grow,
        setupHint: ref.watch(
          masterNavSetupHintsProvider.select(
            (BookingLinkSetupHints h) => i == 0 ? h.services : h.schedule,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Phase 422 D2 — edge-to-edge: the floating pill sits ABOVE the system
    // navigation bar (the outer margin grows by the bottom inset) instead of
    // stretching under it. The pill's inner `SafeArea(top: false,
    // bottom: false)` keeps only the side (cutout) padding; the bottom inset
    // is consumed by the outer margin. Only `paddingOf` is read here (no
    // `MediaQuery.removePadding`, which calls `MediaQuery.of` and would
    // rebuild this bar on every keyboard `viewInsets` frame). A zero inset
    // (API <= 34, every test surface) gives the exact pre-422 geometry.
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    final _VelvetNavArrivalState? arrival = context
        .getInheritedWidgetOfExactType<_NavArrivalMarker>()
        ?.state;
    // Read before marking: only the arrival's first bar gets `true`. A tile
    // reads it once, when it mounts. Every tab builds its own bar, so the
    // capsule grows in on mount — once per arrival ([VelvetNavArrival]).
    final bool grow = !(arrival?._barShown ?? false);
    arrival?._barShown = true;
    return RepaintBoundary(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          VelvetSpacing.md,
          0,
          VelvetSpacing.md,
          VelvetSpacing.md + bottomInset,
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: BrandColors.base,
            borderRadius: _pillRadius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: BrandColors.shadowLightStrong,
                offset: Offset(-6, -6),
                blurRadius: 16,
              ),
              BoxShadow(
                color: BrandColors.shadowDarkCard,
                offset: Offset(6, 6),
                blurRadius: 16,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: _pillRadius,
            clipper: const NavPillClipper(),
            child: CustomPaint(
              painter: const NavRimPainter(radius: 28),
              child: SafeArea(
                top: false,
                bottom: false,
                // ConstrainedBox (minHeight, not a fixed SizedBox height) so the bar
                // grows with the tile's intrinsic content at large text scales
                // (textScale 1.3 pushed the icon + pill + label past a fixed 62 dp
                // and overflowed the nav tile column by 5 px). IntrinsicHeight keeps
                // all four tiles the same height as the tallest one.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 62),
                  child: IntrinsicHeight(
                    child: Row(
                      children: <Widget>[
                        for (int i = 0; i < _navItems.length; i++)
                          Expanded(child: _tile(i, grow)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VelvetNavTile extends StatelessWidget {
  const _VelvetNavTile({
    super.key,
    required this.item,
    required this.index,
    required this.active,
    this.scheduleRoute,
    this.profileRoute,
    this.servicesRoute,
    this.bookingsRoute,
    this.clientsRoute,
    this.setupHint = false,
    this.pendingCount = 0,
    this.growOnMount = false,
  });

  final _NavItem item;
  final int index;
  final bool active;
  final String? scheduleRoute;
  final String? profileRoute;
  final String? servicesRoute;
  final String? bookingsRoute;
  final String? clientsRoute;

  /// Show the setup-hint dot + semantics hint (tiles 0 and 2 only).
  final bool setupHint;

  /// Pending-actions count for the red badge (tile 1 only); `0` = no badge.
  final int pendingCount;

  /// Grow the capsule in when the tile mounts already selected.
  final bool growOnMount;

  static final TextStyle _labelActive = VelvetText.navTabLabel.copyWith(
    color: BrandColors.text,
    fontWeight: FontWeight.w800,
  );

  /// Resolves the go_router path for a nav-bar [index]. Every index maps to
  /// its real destination; tapping the already-active tile resolves to
  /// `null` via the guard above so we never issue a redundant navigation to
  /// the current location. Do not special-case any index to `null` here —
  /// the `active` guard is the single source of "no-op because we're
  /// already here".
  ///
  /// Every branch below is a TOP-LEVEL tab root (registered as a flat
  /// `GoRoute` in `app_router.dart`, never nested under another tab) — that
  /// is what makes `context.go` in [build] safe here specifically: see that
  /// call site's comment for why. An override passed via [scheduleRoute] /
  /// [profileRoute] (Phase 310 D1/D2) / [servicesRoute] (Phase 321 D1) MUST
  /// also be a top-level tab root for the same reason.
  String? _routeFor(int index) {
    if (active) return null;
    return switch (index) {
      0 => servicesRoute ?? RouteNames.services, // Послуги
      1 => bookingsRoute ?? RouteNames.masterBookings, // Мої записи → Phase 7.6
      2 => scheduleRoute ?? RouteNames.masterSchedule, // Графік
      3 => clientsRoute ?? RouteNames.masterClients, // Клієнти (M509)
      _ => profileRoute ?? RouteNames.masterProfile, // Профіль
    };
  }

  @override
  Widget build(BuildContext context) {
    final Color color = active ? BrandColors.accentDeep : BrandColors.muted;
    final String? route = _routeFor(index);
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String label = item.label(l10n);
    final String? hint = !setupHint
        ? null
        : switch (index) {
            0 => l10n.masterNavSetupHintServices,
            2 => l10n.masterNavSetupHintSchedule,
            _ => null,
          };
    // The red badge is excluded from semantics; the hint announces it.
    final String? semanticsHint = pendingCount > 0
        ? l10n.navBookingsPendingHint(pendingCount)
        : hint;
    final Widget icon = NavSelectionCapsule(
      selected: active,
      growOnMount: growOnMount,
      icon: (Color iconColor) => Icon(
        active ? item.activeIcon : item.icon,
        size: 22,
        color: iconColor,
      ),
    );

    return Semantics(
      label: label,
      hint: semanticsHint,
      selected: active,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // `context.go`, NOT `context.push` — a DELIBERATE reversal of the
        // earlier push decision (see `profile_nav_bar_navigation_test.dart`'s
        // header for that decision's own history). `push` stacked a new tab
        // route on top of the previous one on every tab tap, so hopping
        // between the five tabs grew the back stack unboundedly (4 tabs
        // visited → 4 deep). `go` replaces the whole stack with the tapped
        // tab's single route instead, so tab-switching never grows the stack.
        //
        // This is SAFE here specifically because every `_routeFor` target is
        // a top-level tab root (see that method's doc comment), and because
        // the original `go`-strands-the-user failure this reverses required
        // BOTH (a) `go` wiping the back button/swipe-back AND (b) the
        // destination screen rendering no other way to navigate — condition
        // (b) doesn't hold anywhere any more now that every one of the four
        // tab screens renders this exact bar (Part 1 of the same fix this
        // comment describes): whichever tab `go` lands on, this bar is right
        // there to leave it again. The two screens that still show a back
        // affordance after a stack-replacing `go` degrade gracefully instead
        // of dead-ending: `ServicesListScreen`'s plain `AppBar` back button is
        // `canPop`-gated (hides itself, exactly like `MasterProfileScreen`'s
        // `showBack: false` tab-root already does) and
        // `MasterScheduleScreen`'s `VelvetTopBar.onBack` already falls back to
        // `context.go(RouteNames.masterProfile)` when nothing is left to pop
        // — a pattern `app_router.dart`'s `RouteNames.masterSchedule`
        // registration comment confirms is already used elsewhere in this
        // router (the weekly editor's save/cancel return) for the exact same
        // reason. `MasterBookingsScreen` never shows a back affordance at all
        // (`onBack: null`) regardless of push or go. Nested drill-in routes
        // pushed from WITHIN a tab (service create/edit, booking detail,
        // schedule day editors, the settings hub) are untouched by this
        // change — they call `context.push` at their own call sites, not
        // through this bar, and keep their own back stack exactly as before.
        onTap: route == null ? null : () => context.go(route),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            // The room of the pre-752 indicator line, so no icon moves.
            const SizedBox(height: 3 + VelvetSpacing.xs),
            // Always anchored, so the capsule under it never remounts (and grows
            // again) when the badge or the dot comes and goes. With no count
            // and no dot the anchor paints nothing.
            CountBadgeAnchor(
              count: pendingCount,
              dot: pendingCount == 0 && hint != null,
              // The mocha dot would vanish on the capsule: camel there.
              badgeColor: pendingCount > 0
                  ? BrandColors.notificationBadge
                  : active
                  ? BrandColors.accent
                  : null,
              maxCount: 99,
              badgeKey: pendingCount > 0
                  ? const Key('master-nav-bookings-badge')
                  : Key('master-nav-setup-dot-$index'),
              child: icon,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              // M-1 fix: pre-composed base; one copyWith for the dynamic color
              // instead of two allocations (feedback() + copyWith) per frame.
              style: active
                  ? _labelActive
                  : VelvetText.navTabLabel.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
