// SALON_MASTER own-profile screen — the role's landing screen (`roleHomePath`,
// `RouteNames.salonMasterProfile`, `/staff/profile`).
//
// Fixes the "blank home" bug: an invited SALON_MASTER previously logged in and
// landed on the bare `_Placeholder('home')` (`roleHomePath`'s old `_` wildcard
// arm) — see `routing/role_home.dart` and `routing/auth_redirect.dart`.
//
// Scope (product decision, 2026-09-01 — "for now the salon master will not see
// the salon profile at all, only his personal profile"): a read-only
// first-person self-view ONLY. No salon profile, no «Команда»/team surface, no
// services/bookings/schedule tabs — those are a later increment.
//
// Bottom nav (2026-09-01, later same day — "add nav bar exactly as on
// independent master", confirmed literally when offered alternatives): this
// screen hosts the SAME [VelvetBottomNavBar] the INDEPENDENT_MASTER's
// [MasterProfileScreen] does, `activeIndex: 3` (Профіль). Since Phase 310,
// tile 2 (Графік) targets `RouteNames.salonMasterSchedule` (`/staff/schedule`,
// Phase 309) and lands on the role's own read-only «Графік роботи» — it no
// longer bounces. Since Phase 321, tile 0 (Послуги) targets
// `RouteNames.salonMasterServices` (`/staff/services`) and lands on the
// role's own read-only services list the same way. And since Phase 330, tile
// 1 (Мої записи) targets `RouteNames.salonMasterBookings` (`/staff/bookings`) and
// lands on the role's own read-only «Записи» — the LAST of the four tiles to
// stop bouncing, so the accepted-interim-state paragraph that used to stand
// here is now fully discharged and deleted rather than softened.
//
// `/master/*` itself is UNCHANGED by all four phases: `auth_redirect.dart`'s
// `/master/*` gate is still INDEPENDENT_MASTER-only, byte for byte. Each tile
// was given its own `/staff/*` counterpart instead — see
// `RouteNames.salonMasterBookings`' doc for why widening the gate was
// rejected.
//
// Identity card also carries the EMPLOYING salon's name + address, read-only
// (user requirement, 2026-09-01: "location for salon master should [be the]
// salon location", "in salon master we need somewhere to show the salon
// name"). Unlike `SettingsHubScreen`'s «Локація» row (an EDIT affordance
// pushing `RouteNames.masterEditLocation` — the MASTER's own location), this
// is a display-only row: a SALON_MASTER cannot edit the salon's address
// (`salon_settings_screen.dart`'s locked decision — "Owner-only: admins
// cannot edit salon info" — applies a fortiori to a master, who has even less
// standing than an admin), and the approved design's `master_own_profile
// _screen.dart` never wires this identity card to any location-edit
// destination in the first place. Placed on THIS screen rather than the
// settings hub because `MasterAddressBlock` — the shared widget every other
// master identity card already uses to render an address next to the
// [RoleChip] — is an identity-card composition primitive, not a settings
// row; the settings hub's own design (`master_personal_settings_screen.dart`)
// deliberately has no «Локація» row to add one to. See
// [salonMasterOwnProfileProvider]'s header for how the salon is fetched.
//
// ── REUSE-FIRST ──────────────────────────────────────────────────────────
// Composed entirely from shared building blocks already shipped for the two
// structurally adjacent screens — [MasterProfileScreen] (INDEPENDENT_MASTER's
// own profile) and `SalonStaffProfileScreen` (the owner/admin's THIRD-PERSON
// view of a staff member): [ProfileScaffold], [ProfileAvatar], [RoleChip],
// [StatTile], [ServicesStatTile], [RatingStar], [ContactTile],
// [ServiceCategoryCardList] and [SkeletonShimmerScope]/[SkeletonBlock]. None of
// those private-widget bodies were forked — this is a new COMPOSITION of
// already-shared atoms, the same way every other profile screen in this
// feature is built (see each shared widget's own file for its own reuse list).
//
// Phase 351 (U4′/U5-U7) — restructured around the SAME card→tab mechanism
// (`ProfileTabSelection`, D15) as the other two master profiles: the 3 stat
// cards (rating / reviews / services — «Досвід» removed, D9: it always
// showed «—» with no backing field) STAY under the identity card, then «Про
// майстра» / «Послуги» / «Відгуки» tabs follow. Tapping a card switches to
// the matching tab in place — no route push, no `IndexedStack`/`TabController`.
//
// Data comes from [salonMasterOwnProfileProvider] — `masterProfileProvider`
// (`GET /masters/me`, already admits SALON_MASTER) paired with the public
// `GET /masters/{masterId}/services` read; see that file's header for the full
// rationale (in particular why `servicesListProvider` would 403).
// Phase 367 — that loader ignores avatar-only changes, so the identity card's
// photo is read separately ([MasterOwnAvatar]) straight off
// `masterProfileProvider`: an upload swaps the photo in place with no
// skeleton flash and no services/salon refetch.
//
// Design source: `docs/signup-designs/SalonManagementDesign/lib/screens/
// master_own_profile_screen.dart` — ported within VelvetTouch, swapping the
// preview's `StaffIdentityCard`/`StaffStatTile`/`StaffProfileCategories`
// widget names for this codebase's already-shipped equivalents ([ProfileAvatar]
// + [RoleChip], [StatTile], [ServiceCategoryCardList]).
//
// Not portable as-is: the design's own [StaffProfileCategories] renders an
// «Усі послуги» → `MasterServicesScreen` link; that destination is
// INDEPENDENT_MASTER-only (`RouteNames.services`) and out of this scope's
// services-management surface, so the section here omits the link entirely
// and renders `ServiceCategoryCardList(interactive: false)` — the SAME
// treatment `SalonStaffProfileScreen` already gives a THIRD-PERSON viewer,
// since `/services` has no meaning for either viewer of this role's catalogue.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/theme/beautica_icons.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/reveal_transition.dart';
import 'package:beautica_mobile/features/location/domain/resolved_locality.dart';
import 'package:beautica_mobile/features/location/presentation/saved_settlement_label.dart';
import 'package:beautica_mobile/features/location/state/resolved_locality_provider.dart';
import 'package:beautica_mobile/features/master/application/salon_master_own_profile_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/address_lines.dart';
import 'package:beautica_mobile/shared/widgets/add_link.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/notification_bell_button.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_selection.dart';
import 'package:beautica_mobile/shared/widgets/rating_star.dart';
import 'package:beautica_mobile/shared/widgets/salon_affiliation_line.dart';
import 'package:beautica_mobile/shared/widgets/services_empty_state.dart';
import 'package:beautica_mobile/shared/widgets/skeleton_shimmer.dart';

import 'widgets/master_address_block.dart';
import 'widgets/master_own_avatar.dart';
import 'widgets/master_profile_tabs.dart';
import 'widgets/master_reviews_body.dart';
import 'widgets/own_portfolio_rail.dart';
import 'widgets/profile_avatar.dart';
import 'widgets/profile_scaffold.dart';
import 'widgets/service_category_cards.dart';
import 'widgets/services_stat_tile.dart';

export 'package:beautica_mobile/features/master/application/salon_master_own_profile_notifier.dart'
    show salonMasterOwnProfileProvider;

/// Read-only first-person self-view of the authenticated SALON_MASTER's own
/// profile. See this file's header for full scope + reuse rationale.
class SalonMasterProfileScreen extends ConsumerStatefulWidget {
  const SalonMasterProfileScreen({super.key});

  @override
  ConsumerState<SalonMasterProfileScreen> createState() =>
      _SalonMasterProfileScreenState();
}

class _SalonMasterProfileScreenState
    extends ConsumerState<SalonMasterProfileScreen>
    with
        SingleTickerProviderStateMixin,
        ProfileTabSelection<SalonMasterProfileScreen> {
  late final AnimationController _controller;

  // Pre-built staggered-entrance animations (mobile-perf pattern, mirrors
  // `SalonStaffProfileScreen`/`MasterProfileScreen`) so build() never
  // allocates a CurvedAnimation/Tween per frame. Phase 351 (D14) — FOUR
  // sections now (identity card / stat-card row / tab bar / tab body), down
  // from five (bio/categories/contacts stacked separately).
  late final CurvedAnimation _anim0;
  late final CurvedAnimation _anim1;
  late final CurvedAnimation _anim2;
  late final CurvedAnimation _anim3;
  late final Animation<Offset> _slide0;
  late final Animation<Offset> _slide1;
  late final Animation<Offset> _slide2;
  late final Animation<Offset> _slide3;

  // Captured in initState so dispose() never touches `ref` (Riverpod 3.x
  // throws if `ref` is used post-unmount). PII-bearing self-view screen —
  // mirrors `MasterProfileScreen`/`OwnerOwnProfileScreen`'s identical guard.
  late final ScreenProtectionManager _screenProtection;

  @override
  void initState() {
    super.initState();
    _screenProtection = ref.read(screenProtectionProvider)..acquire();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    );
    _anim0 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.00, 0.55, curve: Curves.easeOutCubic),
    );
    _anim1 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.15, 0.68, curve: Curves.easeOutCubic),
    );
    _anim2 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.28, 0.80, curve: Curves.easeOutCubic),
    );
    _anim3 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.45, 1.00, curve: Curves.easeOutCubic),
    );
    const Offset slideBegin = Offset(0, 0.04);
    _slide0 = Tween<Offset>(
      begin: slideBegin,
      end: Offset.zero,
    ).animate(_anim0);
    _slide1 = Tween<Offset>(
      begin: slideBegin,
      end: Offset.zero,
    ).animate(_anim1);
    _slide2 = Tween<Offset>(
      begin: slideBegin,
      end: Offset.zero,
    ).animate(_anim2);
    _slide3 = Tween<Offset>(
      begin: slideBegin,
      end: Offset.zero,
    ).animate(_anim3);
  }

  @override
  void dispose() {
    _screenProtection.release();
    disposeProfileTabSelection();
    _anim0.dispose();
    _anim1.dispose();
    _anim2.dispose();
    _anim3.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _startReveal() {
    if (!_controller.isAnimating && _controller.value == 0) {
      _controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<SalonMasterOwnProfileData> async = ref.watch(
      salonMasterOwnProfileProvider,
    );

    // Phase 613 — CONTROLLER LIFETIME (same as `MasterProfileScreen`): the
    // auto-dispose portfolio write controller cancels an in-flight upload when
    // disposed, and the rail unmounts on a tab switch — so the SCREEN keeps it
    // alive. `listen`, not `watch`. HOISTED above `when`: an invalidate
    // mid-queue puts `async` back to loading (value kept), which would drop a
    // listen living in the data branch and dispose the controller.
    final String? ownMasterId = async.value?.$1.id;
    if (ownMasterId != null) {
      ref.listen<List<PendingPortfolioUpload>>(
        portfolioEditControllerProvider(ownPortfolioOwner(ownMasterId)),
        (_, _) {},
      );
    }

    return ProfileScaffold(
      // Reuses the SAME title copy as the INDEPENDENT_MASTER's own profile —
      // both are first-person "my profile" landings.
      title: l10n.masterProfileTitle,
      // Phase 613 (Part C/D) — the portfolio rail is full-bleed; every other
      // section re-applies the gutter itself ([ProfileGutter]), exactly like
      // `MasterProfileScreen`.
      bodyPadding: ProfileScaffold.fullBleedBodyPadding,
      // Tab-root/landing screen — always first in its Navigator stack (the
      // `roleHomePath` target, reached only via `context.go`), so there is
      // no route to pop back to. Mirrors `MasterProfileScreen`'s identical
      // `showBack: false`.
      showBack: false,
      // Same shared bar every other master "tab" screen hosts — see this
      // file's header for the tile-3-active / other-tile-gated rationale.
      // Phase 310 — tile 3 (Профіль) is active here so `profileRoute` is
      // never read; `scheduleRoute` targets the SALON_MASTER's read-only
      // «Графік роботи» at `/staff/schedule` (Phase 309) instead of the
      // INDEPENDENT_MASTER-only default. Phase 321 — `servicesRoute` targets
      // the read-only «Послуги» at `/staff/services` the same way.
      bottomNavBar: const VelvetBottomNavBar(
        activeIndex: kMasterProfileNavTab,
        scheduleRoute: RouteNames.salonMasterSchedule,
        servicesRoute: RouteNames.salonMasterServices,
        clientsRoute: RouteNames.salonMasterClients,
        // Phase 330 — tile 1 («Мої записи») was the LAST tile on this bar with no
        // `/staff/*` counterpart; it now lands on the role's own read-only
        // «Записи» instead of bouncing back to this very screen.
        bookingsRoute: RouteNames.salonMasterBookings,
      ),
      // Phase 363 — the global notification bell sits LEFT of the settings
      // button (client top bar's `bell · action` order and gap). «Мій профіль»
      // is this role's landing tab, so it is the one header that carries it.
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const ConnectedNotificationBell(
            buttonKey: Key('salon_master_profile_bell_button'),
          ),
          const SizedBox(width: VelvetSpacing.sm + 4),
          NeumorphicIconButton(
            key: const Key('btn-menu-salon-master'),
            icon: BeauticaIcons.menuBurger,
            semanticLabel: l10n.settingsHubMenuButton,
            onTap: () => context.pushOnce(RouteNames.salonMasterSettings),
          ),
        ],
      ),
      onRefresh: () async {
        ref.invalidate(salonMasterOwnProfileProvider);
        await ref.read(salonMasterOwnProfileProvider.future);
      },
      child: async.when(
        loading: () =>
            const ProfileGutter(child: _SalonMasterProfileSkeleton()),
        error: (Object e, _) => ProfileGutter(
          child: ErrorState(
            failure: e is Failure ? e : UnknownFailure(cause: e),
            onRetry: () => ref.invalidate(salonMasterOwnProfileProvider),
          ),
        ),
        data: (SalonMasterOwnProfileData data) {
          _startReveal();
          return _SalonMasterProfileBody(
            master: data.$1,
            services: data.$2,
            salon: data.$3,
            tabNotifier: profileTabNotifier,
            onSelectTab: selectProfileTab,
            anim0: _anim0,
            anim1: _anim1,
            anim2: _anim2,
            anim3: _anim3,
            slide0: _slide0,
            slide1: _slide1,
            slide2: _slide2,
            slide3: _slide3,
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// _SalonMasterProfileBody — loaded state
// ---------------------------------------------------------------------------

class _SalonMasterProfileBody extends StatelessWidget {
  const _SalonMasterProfileBody({
    required this.master,
    required this.services,
    required this.salon,
    required this.tabNotifier,
    required this.onSelectTab,
    required this.anim0,
    required this.anim1,
    required this.anim2,
    required this.anim3,
    required this.slide0,
    required this.slide1,
    required this.slide2,
    required this.slide3,
  });

  final Master master;

  /// The master's own active services — drives the services stat tile and
  /// the read-only «Мої категорії» section.
  final List<MasterService> services;

  /// The employing salon, for the read-only salon-name + salon-address rows
  /// on the identity card. `null` omits both rows entirely — never a `—`
  /// placeholder — see [salonMasterOwnProfileProvider]'s header for when
  /// this is null (no `salonId`, or the salon read failed).
  final Salon? salon;

  /// [ProfileTabSelection.profileTabNotifier] — the active tab index (0 =
  /// Про майстра, 1 = Послуги, 2 = Відгуки), as a [ValueNotifier] so only the
  /// [ProfileTabSection] below rebuilds on a tab switch (mobile-perf LOW,
  /// Phase 351 audit-fix cycle 1) — the identity card / stat-card row above
  /// it never watches it.
  final ValueNotifier<int> tabNotifier;

  /// [ProfileTabSelection.selectProfileTab] — passed to [ProfileTabBar]'s
  /// `onSelect`, the only way to switch tabs (the stat cards are
  /// display-only, user decision 2026-09-26).
  final ValueChanged<int> onSelectTab;

  final Animation<double> anim0;
  final Animation<double> anim1;
  final Animation<double> anim2;
  final Animation<double> anim3;
  final Animation<Offset> slide0;
  final Animation<Offset> slide1;
  final Animation<Offset> slide2;
  final Animation<Offset> slide3;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String displayName = '${master.firstName} ${master.lastName}'.trim();
    final bool hasReviews = master.reviewCount > 0;
    final String? bio = (master.bio?.isNotEmpty ?? false) ? master.bio : null;
    final String? phone = (master.phoneNumber?.trim().isNotEmpty ?? false)
        ? master.phoneNumber!.trim()
        : null;
    final String? ownTitle = master.professionalTitle?.trim();
    final String roleLabel = (ownTitle != null && ownTitle.isNotEmpty)
        ? ownTitle
        : l10n.masterRoleSalonMaster;

    // The employing salon's name + address — read-only (see this file's
    // header). `salonName` gates on non-empty since [Salon.name] is
    // non-nullable but the backend can serve `""`; the address builders
    // already collapse blank/whitespace-only fields to `null` on their own
    // (`shared/formatters/address_lines.dart`).
    final Salon? affiliatedSalon = salon;
    final String? salonName =
        (affiliatedSalon != null && affiliatedSalon.name.trim().isNotEmpty)
        ? affiliatedSalon.name.trim()
        : null;

    // The employing salon's resolved address (locality + street/building) is
    // rendered by [_SalonAddressRows] below — a small `ConsumerWidget`
    // scoped to JUST those rows (Phase perf fix, 2026-09-01: this body used
    // to `ref.watch(resolvedLocalityProvider(...))` itself, rebuilding the
    // identity card / stats / bio / categories / contacts sections too on
    // every `AsyncLoading -> AsyncData` locality resolve — see that widget's
    // header for the full rationale and its `_ManagementHeroCard`
    // (`salon_management_profile_screen.dart`) precedent).

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1 — identity card.
        ProfileGutter(
          child: RevealTransition(
            key: const Key('salon-master-profile-reveal-0'),
            fade: anim0,
            slide: slide0,
            child: NeumorphicCard(
              color: const Color(0xFFEDE4D5),
              padding: const EdgeInsets.all(VelvetSpacing.md),
              clipContent: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  // Phase 367 — the OWN photo with the live camera badge (the
                  // shared own-avatar flow, same as «Особисті дані»).
                  MasterOwnAvatar(
                    initials: avatarMonogram(displayName),
                    editorKey: const Key('salon-master-profile-avatar-editor'),
                  ),
                  // No spacer: the editor carries its own badge→text gutter
                  // ([SelfAvatarEditor.textGap]).
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          displayName,
                          key: const Key('salon-master-profile-name'),
                          style: VelvetText.displayName(),
                          maxLines: 2,
                          softWrap: true,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: VelvetSpacing.xs + 2),
                        RoleChip(
                          key: const Key('salon-master-profile-role-chip'),
                          label: roleLabel,
                          icon: Icons.auto_awesome_rounded,
                        ),
                        // Employing salon's name — «I work at X» (item 3). Omitted
                        // when there is no salon to name, never rendered empty.
                        if (salonName != null) ...<Widget>[
                          const SizedBox(height: VelvetSpacing.xs),
                          SalonAffiliationLine(
                            key: const Key('salon-master-profile-salon-name'),
                            salonName: salonName,
                          ),
                        ],
                        // Employing salon's address — READ-ONLY (item 2): this
                        // role has no personal location to edit and cannot edit
                        // the salon's, so — unlike `master_profile_screen.dart`'s
                        // identical-looking block — this renders with no tap
                        // target at all. [_SalonAddressRows] renders nothing
                        // (`SizedBox.shrink()`) when neither locality nor
                        // street is visible — same gate as every other
                        // `MasterAddressBlock` call site, just moved inside the
                        // extracted widget.
                        _SalonAddressRows(salon: affiliatedSalon),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: VelvetSpacing.xl),

        // 2 — stat cards: «Рейтинг» / «Відгуки» / «Послуги» (D9 — «Досвід»
        // removed, it always showed «—» with no backing field). Display-only
        // (user decision 2026-09-26) — no tap, no ripple, no button
        // semantics. The tabs below are the only way to switch tabs.
        ProfileGutter(
          child: RevealTransition(
            key: const Key('salon-master-profile-reveal-1'),
            fade: anim1,
            slide: slide1,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      key: const Key('salon-master-profile-rating-tile'),
                      icon: Icons.star_rounded,
                      iconWidget: RatingStar(
                        rating: hasReviews ? master.displayRating : null,
                        size: 18,
                        showLabel: false,
                      ),
                      value: hasReviews
                          ? (master.displayRating?.toStringAsFixed(1) ?? '—')
                          : '—',
                      caption: l10n.masterRatingLabel,
                      valueKey: const Key('salon-master-profile-rating-value'),
                    ),
                  ),
                  const SizedBox(width: VelvetSpacing.sm),
                  Expanded(
                    child: StatTile(
                      key: const Key('salon-master-profile-reviews-tile'),
                      icon: Icons.reviews_outlined,
                      value: hasReviews ? master.reviewCount.toString() : '—',
                      caption: l10n.masterStatsReviewsLabel,
                      valueKey: const Key('salon-master-profile-reviews-value'),
                    ),
                  ),
                  const SizedBox(width: VelvetSpacing.sm),
                  Expanded(
                    child: ServicesStatTile(
                      key: const Key('salon-master-profile-services-tile'),
                      count: services.length,
                      valueKey: const Key(
                        'salon-master-profile-services-value',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: VelvetSpacing.xl),

        // 3+4 — Tab bar + tab body, isolated behind ONE `ProfileTabSection`
        // (mobile-perf LOW, Phase 351 audit-fix cycle 1) — a tab switch now
        // only rebuilds this region, never sections 1-2 above.
        ProfileTabSection(
          notifier: tabNotifier,
          builder: (BuildContext context, int tab) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 3 — Tab bar. The only way to switch tabs — the stat cards
              // above are display-only (user decision 2026-09-26).
              ProfileGutter(
                child: RevealTransition(
                  key: const Key('salon-master-profile-reveal-2'),
                  fade: anim2,
                  slide: slide2,
                  child: ProfileTabBar(
                    tabs: masterProfileTabLabels(l10n),
                    selected: tab,
                    onSelect: onSelectTab,
                    keyPrefix: 'salon-master-profile',
                  ),
                ),
              ),
              const SizedBox(height: VelvetSpacing.lg),

              // 4 — Tab body: «Про майстра» (bio + phone contact) /
              // «Послуги» (D12 — read-only, same empty state as the public
              // tab) / «Відгуки» (own reviews — «the salon master can read
              // their review texts, which are public anyway», scope table).
              RevealTransition(
                key: const Key('salon-master-profile-reveal-3'),
                fade: anim3,
                slide: slide3,
                child: KeyedSubtree(
                  key: ValueKey<int>(tab),
                  child: switch (tab) {
                    0 => _SalonMasterAboutTab(
                      masterId: master.id,
                      bio: bio,
                      phone: phone,
                    ),
                    1 => ProfileGutter(
                      child: services.isEmpty
                          // Read-only SALON_MASTER — same audience/fact as
                          // `/staff/services`'s own empty state (D12): this
                          // viewer cannot add their own services, so point
                          // them at the owner/admin rather than showing
                          // nothing at all.
                          ? ServicesEmptyState(
                              key: const Key(
                                'salon-master-profile-services-empty',
                              ),
                              title: l10n.servicesEmpty,
                              body: l10n.salonMasterServicesEmptyHint,
                            )
                          : Column(
                              key: const Key(
                                'salon-master-profile-service-categories',
                              ),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 4,
                                    bottom: VelvetSpacing.xs,
                                  ),
                                  child: Text(
                                    l10n.masterOwnCategoriesLabel,
                                    style: VelvetText.sectionLabel(),
                                  ),
                                ),
                                ServiceCategoryCardList(
                                  services: services,
                                  keyPrefix: 'salon-master-profile-category',
                                  interactive: false,
                                ),
                              ],
                            ),
                    ),
                    _ => ProfileGutter(
                      child: MasterReviewsBody(
                        masterId: master.id,
                        reportable: true,
                      ),
                    ),
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// _SalonMasterAboutTab — «Про майстра»: bio (or the AddLink empty-state) +
// phone contact.
// ---------------------------------------------------------------------------

class _SalonMasterAboutTab extends StatelessWidget {
  const _SalonMasterAboutTab({
    required this.masterId,
    required this.bio,
    required this.phone,
  });

  /// The signed-in salon master — owner of the personal portfolio rail.
  final String masterId;
  final String? bio;
  final String? phone;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Bio («Про себе», first-person). Phase 351 (U-locked "Both rows"
        // empty-state decision) — an empty bio shows the promoted [AddLink]
        // «Додати опис» (REUSE-FIRST, promoted from the salon management
        // screen's `_AddLink`) opening this master's own bio editor via
        // [RouteNames.salonMasterEditPersonal] (the SAME
        // `PersonalInfoEditScreen` the independent master's profile uses).
        ProfileGutter(
          child: Column(
            key: const Key('salon-master-profile-bio'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(
                  left: 4,
                  bottom: VelvetSpacing.xs,
                ),
                child: Text(
                  l10n.masterBioLabel,
                  style: VelvetText.sectionLabel(),
                ),
              ),
              if (bio != null)
                NeumorphicInset(
                  radius: VelvetRadii.card,
                  child: Padding(
                    padding: const EdgeInsets.all(VelvetSpacing.md + 2),
                    child: Text(bio!, style: VelvetText.bodyStrong()),
                  ),
                )
              else
                AddLink(
                  key: const Key('salon-master-profile-add-bio'),
                  label: l10n.salonManageAddDescriptionLink,
                  onTap: () =>
                      context.pushOnce(RouteNames.salonMasterEditPersonal),
                ),
            ],
          ),
        ),
        const SizedBox(height: VelvetSpacing.xl),

        // Phase 613 (Part C, MED-10) — the salon master's OWN portfolio, in
        // the same position as on `MasterProfileScreen`. REUSE-FIRST: the
        // promoted [OwnPortfolioRail]; shown on this profile only, never on
        // the salon's pages (MED-38).
        OwnPortfolioRail(
          masterId: masterId,
          resultHost: (BuildContext c) =>
              c.findAncestorStateOfType<_SalonMasterProfileScreenState>(),
        ),

        // Contacts (phone only; the design omits any other contact method
        // here). Omitted when unset.
        if (phone != null) ...<Widget>[
          const SizedBox(height: VelvetSpacing.xl),
          ProfileGutter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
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
                ContactTile(
                  key: const Key('salon-master-profile-contact-phone'),
                  icon: Icons.phone_outlined,
                  value: phone!,
                  semanticLabel: l10n.phoneLabel,
                  // Dialing out is not in this phase's scope — mirrors
                  // `SalonStaffProfileScreen`'s identical phone tile.
                  onTap: () {},
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The employing salon's resolved address rows — locality (city → district)
/// plus street/building — on the identity card.
///
/// Extracted from [_SalonMasterProfileBody] (perf fix, 2026-09-01):
/// `resolvedLocalityProvider` moves `AsyncLoading -> AsyncData` once the
/// locality lookup resolves, and watching it at BODY scope rebuilt the whole
/// five-section reveal (identity card / stats / bio / categories / contacts)
/// for a change that only ever affects these two address lines. Scoping the
/// `ConsumerWidget` to just the address rows — mirroring
/// [_ManagementHeroCard]'s (`salon_management_profile_screen.dart`) use of a
/// small `ConsumerWidget` rather than watching from the screen/body — confines
/// the rebuild to this subtree; [_SalonMasterProfileBody] itself is back to a
/// plain `StatelessWidget`.
///
/// Renders nothing (`SizedBox.shrink()`) when neither locality nor street is
/// available — same gate [MasterAddressBlock]'s own `(null, null)` arm uses,
/// just evaluated here instead of by the caller.
class _SalonAddressRows extends ConsumerWidget {
  const _SalonAddressRows({required this.salon});

  /// The employing salon, or `null` when there is none to show an address
  /// for (see [salonMasterOwnProfileProvider]'s header).
  final Salon? salon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Salon? affiliatedSalon = salon;

    // `Salon.city`/`.region` may be absent on this endpoint (the backend
    // derives `city` from `cityId` on the public salon read, but this
    // affiliated-salon payload does not guarantee it), so the address used to
    // render street-only because `buildLocalityLine(affiliatedSalon?.city)`
    // had nothing to read — the bug this block fixes. The reliable locality
    // lives behind the
    // `oblastId`/`cityId`/`districtId` taxonomy UUIDs, resolved to display
    // names via `resolvedLocalityProvider` — the SAME shared provider
    // `_ManagementHeroCard` (`salon_management_profile_screen.dart`) already
    // uses for its own salon address line. Its underlying `oblastList`/
    // `cityList`/`districtList` chain is `keepAlive: true` and memoized for
    // the app lifetime, so watching it here (one row, not a recycled list
    // item) triggers no extra network fetch beyond the app's first-ever
    // locality read.
    //
    // ASYNC FALLBACK — copied from `_ManagementHeroCard` verbatim: `.value`
    // collapses BOTH "still loading" and "resolution failed" to `null`
    // uniformly, so this card never shows a spinner or an error box for the
    // address — see that widget's own long comment for the full rationale.
    // Whatever is already known synchronously from `affiliatedSalon` itself
    // (street/buildingNo — plain fields, no lookup needed) renders on the
    // very first frame via [buildFullAddressLine]'s independent-per-segment
    // composition below; the city/district text fills in on the rebuild once
    // the provider resolves. A salon whose lookup never resolves (or fails)
    // still shows its street/building line — never nothing, never an error.
    final ResolvedLocality? resolved = ref
        .watch(
          resolvedLocalityProvider(
            oblastId: affiliatedSalon?.oblastId,
            cityId: affiliatedSalon?.cityId,
            districtId: affiliatedSalon?.districtId,
          ),
        )
        .value;

    // [MasterAddressBlock] needs three independently-composed strings
    // (locality-alone / street-alone / everything-combined) — reused
    // VERBATIM from `shared/formatters/address_lines.dart`, only fed
    // different inputs than before:
    //   - `buildStreetLine` is a generic "join two optional segments with a
    //     comma, the second rides on the first" composer — exactly the
    //     relationship a city has to its district, so it doubles as the
    //     locality-line composer here instead of only ever seeing
    //     street/buildingNo.
    //   - `buildFullAddressLine` already composes the full city -> district
    //     -> street -> building hierarchy on one line (Phase 21.14, built
    //     for this exact `resolvedLocalityProvider` pairing) — this is the
    //     same function `_ManagementHeroCard` calls for its own combined
    //     line.
    // No new formatter is added: every string below comes from a builder
    // this file already imported.
    // A phase-330 read's own settlement label wins (the taxonomy lookup
    // resolves CITY-type settlements only — a village salon rendered no
    // locality); the lookup stays for the district and a type-less read.
    final String? salonCityName =
        savedSettlementShortLabel(
          AppLocalizations.of(context),
          affiliatedSalon?.savedSettlement,
        ) ??
        resolved?.city?.name;
    final String? salonLocalityLine = buildStreetLine(
      salonCityName,
      resolved?.district?.name,
    );
    final String? salonStreetLine = buildStreetLine(
      affiliatedSalon?.street,
      affiliatedSalon?.buildingNo,
    );
    final String? salonCombinedAddressLine = buildFullAddressLine(
      cityName: salonCityName,
      districtName: resolved?.district?.name,
      street: affiliatedSalon?.street,
      buildingNo: affiliatedSalon?.buildingNo,
    );
    // Deliberately NO further fallback to the legacy `Salon.address` string
    // here (unlike `_ManagementHeroCard`, which renders one flat `Text` and
    // can afford one): `MasterAddressBlock` requires `combinedLine` to stay
    // consistent with `localityLine`/`streetLine` (its `(null, null)` arm is
    // a defensive `SizedBox.shrink()`, not a fallback), and `salon.address`
    // decomposes into neither. Per the domain model's own doc, `cityId` is
    // now DB-`NOT NULL` and backend-guaranteed on every real read, so this
    // path only matters for the odd salon whose locality lookup fails AND
    // has no street either — it falls back to `buildFullAddressLine`
    // returning `null` and the whole block being omitted, same as before
    // this fix for a salon with truly nothing to show.
    if (salonCombinedAddressLine == null) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const SizedBox(height: VelvetSpacing.xs),
        MasterAddressBlock(
          keyPrefix: 'salon-master-profile-salon',
          icon: const AppIcon(
            BeauticaAssetIcons.locationMarker,
            size: MasterAddressBlock.iconSize,
            color: BrandColors.muted,
          ),
          localityLine: salonLocalityLine,
          streetLine: salonStreetLine,
          combinedLine: salonCombinedAddressLine,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// _SalonMasterProfileSkeleton — loading state
// ---------------------------------------------------------------------------

class _SalonMasterProfileSkeleton extends StatelessWidget {
  const _SalonMasterProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SkeletonShimmerScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Identity card.
          NeumorphicCard(
            color: Color(0xFFEDE4D5),
            padding: EdgeInsets.all(VelvetSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                SkeletonBlock(width: 80, height: 80, circle: true),
                SizedBox(width: VelvetSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      SkeletonBlock(width: 140, height: 16),
                      SizedBox(height: VelvetSpacing.xs + 2),
                      SkeletonBlock(width: 100, height: 24, radius: 999),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: VelvetSpacing.xl),
          // Stat cards row — 3 tiles (rating / reviews / services; no
          // «Досвід»).
          Row(
            children: <Widget>[
              Expanded(
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 96,
                  radius: VelvetRadii.field + 2,
                ),
              ),
              SizedBox(width: VelvetSpacing.sm),
              Expanded(
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 96,
                  radius: VelvetRadii.field + 2,
                ),
              ),
              SizedBox(width: VelvetSpacing.sm),
              Expanded(
                child: SkeletonBlock(
                  width: double.infinity,
                  height: 96,
                  radius: VelvetRadii.field + 2,
                ),
              ),
            ],
          ),
          SizedBox(height: VelvetSpacing.xl),
          // Tab bar placeholder.
          SkeletonBlock(width: double.infinity, height: 44),
          SizedBox(height: VelvetSpacing.lg),
          // Tab body placeholder.
          SkeletonBlock(
            width: double.infinity,
            height: 160,
            radius: VelvetRadii.card,
          ),
        ],
      ),
    );
  }
}
