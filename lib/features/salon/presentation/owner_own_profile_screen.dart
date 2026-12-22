// Phase 21.14 — Owner Own Profile Screen.
//
// The `SALON_OWNER`'s own FIRST-PERSON profile — "me", as distinct from every
// salon-management surface (which manages a salon or another staff member) and
// from `SalonStaffProfileScreen` (Phase 21.5, which views SOMEONE ELSE). It is
// the «Профіль» tab of `SalonShellScreen`'s owner branch, and is also reachable
// stand-alone at [RouteNames.ownerOwnProfile].
//
// Design source: `docs/signup-designs/SalonManagementDesign/lib/screens/
// owner_own_profile_screen.dart` — the approved preview, transcribed onto the
// shipped widgets rather than onto the preview's own `staff_profile_widgets
// .dart` (which exists only in the preview app). See REUSE below.
//
// ── BODY ──────────────────────────────────────────────────────────────────
//   1 identity — avatar, name, «Власник салону» [RoleChip], optional
//     `professionalTitle` sub-line. NO rating row: an owner's identity card
//     stays the owner's own even when they also work as a master; the rating
//     surfaces in the stats row below instead (the preview passes
//     `hasReviews: false` here for exactly this reason).
//   2 stats — MASTER ONLY (see THE MASTER GATE).
//   3 tabs — MASTER ONLY. The SAME tab bar as the independent master's own
//     profile: «Про майстра» (bio + contacts) / «Послуги»
//     ([ProfileServicesTab], editable, routing within owner master mode) /
//     «Відгуки» ([MasterReviewsBody]). Without a master row there are no tabs:
//     the page is identity + contacts, as before.
//
// ── REUSE ─────────────────────────────────────────────────────────────────
// Every leaf here is an already-shipped widget, used verbatim, exactly as
// `salon_staff_profile_screen.dart` (Phase 21.5) established for this screen
// family: [ProfileScaffold] chrome, [ProfileAvatar], [RoleChip], [StatTile],
// [ServicesStatTile], [RatingStar], [NeumorphicInset], [ContactTile],
// [ProfileTabBar]/[ProfileTabSelection]/[ProfileTabSection],
// [ProfileServicesTab], [MasterReviewsBody], [SkeletonShimmerScope]/
// [SkeletonBlock]. Nothing was forked, copied, or promoted for this screen —
// the shared set already covered it.
//
// ── THREE STAT TILES, NOT FOUR ────────────────────────────────────────────
// The preview's stats row has a fourth «Досвід» tile. There is no tenure /
// experience field on [Master], on `MasterDetailResponse`, or on any other
// DTO, so a fourth tile could only ever print a permanent em-dash or a
// fabricated number. It is dropped. The three surviving captions are the
// SHIPPED ones, already proven to fit at the NARROWER 4-up tile width on
// `master_profile_screen.dart`, so a 3-up row cannot regress them;
// `IntrinsicHeight` + `CrossAxisAlignment.stretch` and the
// `VelvetSpacing.sm` gutter are kept unchanged so this row keeps the same
// rhythm as every other stats row in the app — the width freed by the dropped
// tile goes into the TILES, not into the gutters.
//
// ── «ПОСЛУГИ» TAB ─────────────────────────────────────────────────────────
// The owner self-edits like an independent master (phase 380 gave them
// `/owner/master/services`), so the tab is interactive. Every tap `go`es to a
// sibling master-mode tab rather than stacking a screen.
//
// ── THE MASTER GATE ───────────────────────────────────────────────────────
// Owned entirely by [ownerOwnProfileProvider] — see that file for the
// `hasMasterProfile` tri-state and for why a `/masters/me` 404 degrades the
// section to ABSENT instead of erroring the whole tab.
//
// ── THE TRAILING TUNE ─────────────────────────────────────────────────────
// Live (Phase 137 / 21.15): pushes `RouteNames.ownerSettings`, the Owner
// Settings Hub (the shared `SettingsHubScreen` in its owner configuration).
// The same tune serves `/profile/owner` and master-mode `/owner/master/profile`
// because both build this screen.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/theme/beautica_icons.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/reveal_transition.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/review/presentation/review_surface_invalidation.dart';
import 'package:beautica_mobile/features/services/domain/category_slug.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/notification_bell_button.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_selection.dart';
import 'package:beautica_mobile/shared/widgets/rating_star.dart';
import 'package:beautica_mobile/shared/widgets/skeleton_shimmer.dart';
import 'package:beautica_mobile/shared/widgets/staff_identity_card.dart';

import '../../master/presentation/widgets/own_portfolio_rail.dart';
import '../../master/presentation/widgets/profile_avatar.dart';
import '../../master/presentation/widgets/profile_scaffold.dart';
import '../../master/presentation/widgets/master_profile_tabs.dart';
import '../../master/presentation/widgets/master_reviews_body.dart';
import '../../master/presentation/widgets/profile_services_tab.dart';
import '../../master/presentation/widgets/services_stat_tile.dart';
import '../application/owner_own_profile_notifier.dart';

/// The signed-in `SALON_OWNER`'s own profile.
class OwnerOwnProfileScreen extends ConsumerStatefulWidget {
  const OwnerOwnProfileScreen({
    super.key,
    this.embedded = false,
    this.visible = true,
    this.bottomNavBar,
    this.backLabel,
    this.backSemanticLabel,
    this.onBack,
  });

  /// Phase 379 (24.1b) — the owner «master mode» mount
  /// ([RouteNames.ownerMasterProfile]) passes the independent-master
  /// `VelvetBottomNavBar` here, forwarded to [ProfileScaffold.bottomNavBar].
  /// `null` (the stand-alone `/profile/owner` route and the salon shell slot)
  /// renders the byte-identical pre-existing tree.
  final Widget? bottomNavBar;

  /// Phase 379 — visible text beside the back chevron («Салон»), forwarded
  /// to [ProfileScaffold.backLabel]. `null` → the icon-only back.
  final String? backLabel;

  /// Phase 379 — the back button's accessible label, forwarded to
  /// [ProfileScaffold.backSemanticLabel]. `null` → that bar's default.
  final String? backSemanticLabel;

  /// Phase 379 — replaces the default `context.pop()` back. When non-null the
  /// back button renders regardless of [embedded] (master mode is a `go`
  /// tab root with nothing to pop, yet must still offer «‹ Салон»).
  final VoidCallback? onBack;

  /// `true` when hosted as the owner shell's «Профіль» tab root, where there
  /// is nothing to pop — the back chevron is dropped and the shell supplies
  /// its own `SalonBottomNav`. `false` for the stand-alone
  /// [RouteNames.ownerOwnProfile] push, which keeps a working back button.
  final bool embedded;

  /// Whether this instance is the one the user is actually looking at.
  ///
  /// Defaults to `true`, so the stand-alone route and every test that pumps
  /// this screen directly behave exactly as before. `SalonShellScreen` passes
  /// `stackSlot == 2` (mobile-perf MEDIUM + LOW, 2026-08-31) because a raw
  /// `IndexedStack` gives its off-screen children NO signal of their own:
  /// Flutter wraps them in `Visibility(maintainState/Animation/Size/
  /// Interactivity: true)` (`basic.dart`), which — unlike a covered go_router
  /// route — sets neither `Offstage` nor `TickerMode`, so an off-screen child
  /// still builds, still lays out, and still TICKS. `master_profile_screen
  /// .dart` never needed this flag only because it is always a routed page.
  ///
  /// Two concrete defects this closes, both of them for the shell's slot 2:
  ///
  ///  • THE ENTRANCE. Tap «Профіль», then tap away before the loader resolves.
  ///    The screen stays mounted, so the `data:` branch still runs off-screen,
  ///    `_startReveal()` played the whole 950 ms staggered entrance on an
  ///    unpainted subtree AND burned its one-shot `_controller.value == 0`
  ///    guard — so the user's FIRST REAL VIEW of the tab had no entrance at
  ///    all. The reveal is now gated on this flag and fires on the first
  ///    VISIBLE build instead.
  ///  • THE PII GUARD. `IndexedStack` never disposes a visited child, so an
  ///    `initState`-acquire / `dispose`-release pair meant one visit to
  ///    «Профіль» latched the iOS app-switcher blur across every other salon
  ///    tab for the rest of the shell visit (the refcount only cleared on
  ///    logout's `reset()`). Protection now tracks visibility, so it is held
  ///    exactly while this screen's PII is on screen.
  final bool visible;

  @override
  ConsumerState<OwnerOwnProfileScreen> createState() =>
      _OwnerOwnProfileScreenState();
}

class _OwnerOwnProfileScreenState extends ConsumerState<OwnerOwnProfileScreen>
    with
        SingleTickerProviderStateMixin,
        ProfileTabSelection<OwnerOwnProfileScreen> {
  late final AnimationController _controller;

  // Pre-built staggered-entrance animations (the shipped mobile-perf pattern —
  // see `master_profile_screen.dart`'s own note) so build() never allocates a
  // CurvedAnimation/Tween per frame. Five reveal slots: identity / stats / tab
  // bar / tab body / contacts (no-master degrade).
  late final CurvedAnimation _anim0;
  late final CurvedAnimation _anim1;
  late final CurvedAnimation _anim2;
  late final CurvedAnimation _anim3;
  late final CurvedAnimation _anim4;
  late final Animation<Offset> _slide0;
  late final Animation<Offset> _slide1;
  late final Animation<Offset> _slide2;
  late final Animation<Offset> _slide3;
  late final Animation<Offset> _slide4;

  // Captured in initState so dispose() never touches `ref` — under Riverpod
  // 3.x using `ref` in dispose() throws.
  late final ScreenProtectionManager _screenProtection;

  /// Whether THIS instance currently holds a [ScreenProtectionManager]
  /// reference. Tracked explicitly so acquire/release stay strictly paired
  /// across any number of visibility flips and one final [dispose].
  bool _protectionHeld = false;

  @override
  void initState() {
    super.initState();
    // This screen renders the owner's own phone / Instagram — the same PII
    // class every other profile screen guards. Held for as long as this
    // screen is VISIBLE rather than as long as it is MOUNTED — see
    // [OwnerOwnProfileScreen.visible] for why the two differ inside an
    // `IndexedStack`.
    _screenProtection = ref.read(screenProtectionProvider);
    _syncScreenProtection();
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
      curve: const Interval(0.40, 0.90, curve: Curves.easeOutCubic),
    );
    _anim4 = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.50, 1.0, curve: Curves.easeOutCubic),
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
    _slide4 = Tween<Offset>(
      begin: slideBegin,
      end: Offset.zero,
    ).animate(_anim4);
  }

  @override
  void didUpdateWidget(covariant OwnerOwnProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible == oldWidget.visible) return;
    _syncScreenProtection();
    // Becoming visible is also the moment the entrance is allowed to run: the
    // loader may well have resolved while this tab was off-screen, in which
    // case `build()`'s `data:` branch already ran (and was refused) at least
    // once. `build()` runs again on this same frame — the shell rebuilt to
    // change `visible` — so the reveal is started from there, not here, where
    // `_controller` may not have a frame to animate into yet.
    //
    // Going the OTHER way, though, has to be handled here (mobile-perf, Phase
    // 21.16 follow-up). [_startReveal] only guards the START of the entrance;
    // it says nothing about one already IN FLIGHT. Tap «Профіль», then tap
    // away inside the 950 ms entrance and the controller kept ticking — a
    // `Ticker` scheduling a frame every vsync for up to ~950 ms, driving five
    // `FadeTransition`/`SlideTransition` pairs on a subtree an
    // `IndexedStack` is not painting (it sets neither `Offstage` nor
    // `TickerMode` — see [OwnerOwnProfileScreen.visible]). `stop()` freezes it
    // mid-reveal WITHOUT resetting `value`, which is what keeps the one-shot
    // semantics intact: the guard in [_startReveal] is `value == 0`, so a
    // partially-run entrance stays spent and simply resumes from where it was
    // when the tab comes back, rather than replaying from the top.
    if (!widget.visible) _controller.stop();
  }

  /// Brings the [ScreenProtectionManager] refcount in line with
  /// [OwnerOwnProfileScreen.visible]. Idempotent: a repeated call in the same
  /// visibility state is a no-op, so the acquire/release pair can never drift.
  void _syncScreenProtection() {
    if (widget.visible == _protectionHeld) return;
    if (widget.visible) {
      _screenProtection.acquire();
    } else {
      _screenProtection.release();
    }
    _protectionHeld = widget.visible;
  }

  @override
  void dispose() {
    // Only if still held — an instance disposed while off-screen released its
    // reference at the visibility flip and must not double-release. (The
    // manager itself floors at zero, but relying on that would let a real
    // imbalance hide.)
    if (_protectionHeld) _screenProtection.release();
    disposeProfileTabSelection();
    _anim0.dispose();
    _anim1.dispose();
    _anim2.dispose();
    _anim3.dispose();
    _anim4.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _startReveal() {
    // The one-shot entrance must be spent on a VISIBLE frame. Off-screen this
    // is a no-op, so the `value == 0` start survives until the tab is actually
    // shown — see [OwnerOwnProfileScreen.visible].
    //
    // `isCompleted`, not `value == 0` (Phase 21.16): [didUpdateWidget] now
    // `stop()`s a reveal that is still running when the tab goes off-screen,
    // which parks the controller at a fractional value with `isAnimating`
    // false. Under the old guard that state could never be left — the entrance
    // would freeze half-faded for the rest of the shell visit. Reading
    // "already finished" instead lets a paused reveal RESUME from where it
    // stopped, while keeping both original properties: a completed entrance
    // never replays, and an untouched one still starts from 0 on the first
    // visible frame rather than jumping.
    if (!widget.visible) return;
    if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<OwnerOwnProfileData> async = ref.watch(
      ownerOwnProfileProvider,
    );

    // Phase 621 (D7) — CONTROLLER LIFETIME, same as `master_profile_screen`:
    // the portfolio write controller is auto-dispose and disposing it cancels
    // an in-flight upload; the rail unmounts on a tab switch, so the SCREEN
    // keeps it alive. `listen`, not `watch` (no rebuild per progress tick),
    // hoisted above `when` so an invalidate mid-queue does not drop it.
    final Master? ownMaster = async.value?.master?.$1;
    if (ownMaster != null && ownMaster.type.hasPersonalPortfolio) {
      ref.listen<List<PendingPortfolioUpload>>(
        portfolioEditControllerProvider(ownPortfolioOwner(ownMaster.id)),
        (_, _) {},
      );
    }

    return ProfileScaffold(
      title: l10n.ownerOwnProfileTitle,
      // The personal-portfolio rail is full-bleed (it pads itself), exactly as
      // on the independent master's own profile; every other section re-applies
      // the gutter itself ([ProfileGutter]). The default body padding would
      // inset the rail a second time and shift it to the right.
      bodyPadding: ProfileScaffold.fullBleedBodyPadding,
      showBack: widget.onBack != null || !widget.embedded,
      bottomNavBar: widget.bottomNavBar,
      backLabel: widget.backLabel,
      fitWholeTitle: widget.backLabel != null,
      backSemanticLabel: widget.backSemanticLabel,
      onBack: widget.onBack,
      backKey: widget.onBack == null
          ? null
          : const Key('owner-master-mode-back'),
      // Phase 365 addendum — the global notification bell sits LEFT of the
      // tune button, the same `bell · button` order and gap as the master
      // «Мій профіль» header.
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const ConnectedNotificationBell(buttonKey: Key('owner-profile-bell')),
          const SizedBox(width: VelvetSpacing.sm + 4),
          NeumorphicIconButton(
            key: const Key('btn-owner-own-profile-settings'),
            icon: BeauticaIcons.menuBurger,
            semanticLabel: l10n.settingsHubMenuButton,
            // Phase 137 (21.15) — opens the Owner Settings Hub.
            onTap: () => context.pushOnce(RouteNames.ownerSettings),
          ),
        ],
      ),
      // Pull-to-refresh. Invalidating [ownerOwnProfileProvider] alone would
      // NOT refetch anything: both reads it composes are `keepAlive`
      // singletons, so a rebuilt body would simply re-await their retained
      // values. The two upstreams are therefore the invalidation targets, and
      // the downstream rebuild follows from the `ref.watch` edges.
      //
      // Riverpod 3.x: `invalidate` retains `.value`, so the previous profile
      // stays on screen through the refetch — never gate this UI on
      // `value == null`.
      onRefresh: () async {
        // Review providers are `keepAlive` (5 min) families keyed on the
        // master id, so a pull on «Відгуки» would otherwise show stale rows.
        // Read the id BEFORE invalidating; null (no master row) → nothing to do.
        final String? masterId = ref
            .read(ownerOwnProfileProvider)
            .value
            ?.master
            ?.$1
            .id;
        if (masterId != null) {
          invalidateMasterReviewSurfaces(ref, masterId);
        }
        ref.invalidate(clientEditProfileProvider);
        ref.invalidate(masterProfileProvider);
        // Phase 621 (D7) — the personal portfolio is an auto-dispose family
        // the profile reads do not reach: re-read it only when the rail is
        // mounted (exists), never a cold fetch.
        final PortfolioOwner? portfolioOwner = masterId == null
            ? null
            : PortfolioOwner.masterSelf(masterId);
        final Future<Object?> portfolioRefresh =
            portfolioOwner != null &&
                ref.exists(portfolioProvider(portfolioOwner))
            ? ref
                  .refresh(portfolioProvider(portfolioOwner).future)
                  .then<Object?>((_) => null, onError: (_) => null)
            : Future<Object?>.value();
        await ref.read(ownerOwnProfileProvider.future);
        await portfolioRefresh;
      },
      // mobile-perf LOW (2026-09-05) — [OwnerOwnProfileScreen.visible] gated the
      // ENTRANCE controller only, which this State owns and stops itself. It
      // did NOT reach the LOADING state: [SkeletonShimmerScope] owns its own
      // `..repeat(reverse: true)` controller, and a raw `IndexedStack` inserts
      // neither `Offstage` nor `TickerMode`, so tapping «Профіль» and away
      // again before `GET /users/me` returns left a shimmer scheduling a vsync
      // frame every ~16 ms on a subtree the stack never paints. `TickerMode`
      // mutes every ticker BELOW it — the skeleton's shimmer today, and any
      // future implicit animation in the loaded body — without touching
      // `_controller`, whose ticker is created by this State ABOVE this point
      // and stays under [didUpdateWidget]'s explicit `stop()`/resume control.
      child: TickerMode(
        enabled: widget.visible,
        child: async.when(
          loading: () => const ProfileGutter(child: _OwnerProfileSkeleton()),
          error: (Object e, _) => ProfileGutter(
            child: ErrorState(
              failure: e is Failure ? e : UnknownFailure(cause: e),
              // Only the `/users/me` read can land here (see the provider), so
              // that is the one upstream retry has to clear.
              onRetry: () => ref.invalidate(clientEditProfileProvider),
            ),
          ),
          data: (OwnerOwnProfileData data) {
            _startReveal();
            return _OwnerProfileBody(
              owner: data.owner,
              master: data.master,
              anim0: _anim0,
              anim1: _anim1,
              anim2: _anim2,
              anim3: _anim3,
              anim4: _anim4,
              slide0: _slide0,
              slide1: _slide1,
              slide2: _slide2,
              slide3: _slide3,
              slide4: _slide4,
              tabNotifier: profileTabNotifier,
              onSelectTab: selectProfileTab,
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// _OwnerProfileBody — loaded state
// ---------------------------------------------------------------------------

class _OwnerProfileBody extends StatelessWidget {
  const _OwnerProfileBody({
    required this.owner,
    required this.master,
    required this.anim0,
    required this.anim1,
    required this.anim2,
    required this.anim3,
    required this.anim4,
    required this.slide0,
    required this.slide1,
    required this.slide2,
    required this.slide3,
    required this.slide4,
    required this.tabNotifier,
    required this.onSelectTab,
  });

  final User owner;

  /// The owner-as-master section, or `null` when the owner does not perform
  /// services (or their master row could not be resolved — see
  /// `owner_own_profile_notifier.dart`).
  final OwnerMasterSection? master;

  final Animation<double> anim0;
  final Animation<double> anim1;
  final Animation<double> anim2;
  final Animation<double> anim3;
  final Animation<double> anim4;
  final Animation<Offset> slide0;
  final Animation<Offset> slide1;
  final Animation<Offset> slide2;
  final Animation<Offset> slide3;
  final Animation<Offset> slide4;

  /// [ProfileTabSelection.profileTabNotifier] — the active tab index.
  final ValueNotifier<int> tabNotifier;

  /// [ProfileTabSelection.selectProfileTab] — [ProfileTabBar]'s `onSelect`.
  final ValueChanged<int> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);

    final String displayName = <String?>[owner.firstName, owner.lastName]
        .whereType<String>()
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .join(' ');
    final String? title = owner.professionalTitle?.trim();
    final String? professionalTitle = (title != null && title.isNotEmpty)
        ? title
        : null;

    final String? instagram = owner.instagram?.trim();
    final String? instagramValue = (instagram != null && instagram.isNotEmpty)
        ? instagram
        : null;

    final OwnerMasterSection? section = master;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1 — identity. No rating row here even when the owner works as a
        // master (see the file header) — the chip stays «Власник салону».
        //
        // The card itself is the PROMOTED [StaffIdentityCard]
        // (`shared/widgets/staff_identity_card.dart`, Phase 21.16): this tree
        // used to be written out inline here AND, minus the title sub-line,
        // inline again in `salon_staff_profile_screen.dart`. Both now call the
        // one widget; the keys below are unchanged, and the extraction is
        // pixel-proven by `test/golden/staff_identity_card_golden_test.dart`
        // against baselines generated from THIS file's pre-promotion markup.
        ProfileGutter(
          child: RevealTransition(
            key: const Key('owner-own-profile-reveal-0'),
            fade: anim0,
            slide: slide0,
            child: StaffIdentityCard(
              displayName: displayName,
              roleLabel: l10n.masterRoleSalonOwner,
              professionalTitle: professionalTitle,
              nameKey: const Key('owner-own-profile-name'),
              roleChipKey: const Key('owner-own-profile-role-chip'),
              professionalTitleKey: const Key(
                'owner-own-profile-professional-title',
              ),
              // Phase 367 — the OWN photo with the live camera badge (the shared
              // own-avatar flow); the URL comes from the session user, patched
              // in place on upload / remove.
              avatar: SelfAvatarEditor(
                initials: avatarMonogram(displayName),
                editorKey: const Key('owner-own-profile-avatar-editor'),
              ),
            ),
          ),
        ),
        const SizedBox(height: VelvetSpacing.xl),

        // 2/3 — the owner-as-master sections: stats + tabs. Absent entirely
        // when the owner performs no services (identity + contacts only).
        if (section != null) ...<Widget>[
          ProfileGutter(
            child: RevealTransition(
              key: const Key('owner-own-profile-reveal-1'),
              fade: anim1,
              slide: slide1,
              child: _OwnerStatsRow(master: section.$1, services: section.$2),
            ),
          ),
          const SizedBox(height: VelvetSpacing.xl),
          // Tab bar + body behind ONE `ProfileTabSection` — same structure as
          // `master_profile_screen.dart`; a tab switch rebuilds only this.
          ProfileTabSection(
            notifier: tabNotifier,
            builder: (BuildContext context, int tab) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ProfileGutter(
                  child: RevealTransition(
                    key: const Key('owner-own-profile-reveal-2'),
                    fade: anim2,
                    slide: slide2,
                    child: ProfileTabBar(
                      tabs: masterProfileTabLabels(l10n),
                      selected: tab,
                      onSelect: onSelectTab,
                      keyPrefix: 'owner-own-profile',
                    ),
                  ),
                ),
                const SizedBox(height: VelvetSpacing.lg),
                RevealTransition(
                  key: const Key('owner-own-profile-reveal-3'),
                  fade: anim3,
                  slide: slide3,
                  child: KeyedSubtree(
                    key: ValueKey<int>(tab),
                    child: switch (tab) {
                      0 => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          for (final Widget w in _buildBio(
                            context,
                            l10n,
                            section.$1,
                          ))
                            ProfileGutter(child: w),
                          // Phase 621 (MAS-48 / D6) — the owner's own
                          // personal portfolio, same slot as the independent
                          // master's About tab (bio → rail → contacts).
                          if (section.$1.type.hasPersonalPortfolio) ...<Widget>[
                            OwnPortfolioRail(
                              masterId: section.$1.id,
                              resultHost: (BuildContext c) => c
                                  .findAncestorStateOfType<
                                    _OwnerOwnProfileScreenState
                                  >(),
                            ),
                            const SizedBox(height: VelvetSpacing.xl),
                          ],
                          ProfileGutter(
                            child: _buildContacts(l10n, instagramValue),
                          ),
                        ],
                      ),
                      1 => ProfileGutter(
                        child: ProfileServicesTab(
                          key: const Key('owner-own-profile-categories'),
                          services: AsyncData<List<MasterService>>(section.$2),
                          keyPrefix: 'owner-profile-category',
                          onAllServices: () =>
                              context.go(RouteNames.ownerMasterServices),
                          onAddServices: () =>
                              context.go(RouteNames.ownerMasterServiceSetup),
                          onCategoryTap: (BuildContext ctx, String? slug) =>
                              ctx.go(
                                slug == null || !isValidCategorySlug(slug)
                                    ? RouteNames.ownerMasterServices
                                    : RouteNames.ownerMasterServicesExpanded(
                                        slug,
                                      ),
                              ),
                        ),
                      ),
                      _ => ProfileGutter(
                        child: MasterReviewsBody(
                          masterId: section.$1.id,
                          reportable: true,
                        ),
                      ),
                    },
                  ),
                ),
              ],
            ),
          ),
        ] else
          // No master row: identity + contacts, no tab bar (nothing to show in
          // «Послуги»/«Відгуки»).
          ProfileGutter(
            child: RevealTransition(
              key: const Key('owner-own-profile-reveal-4'),
              fade: anim4,
              slide: slide4,
              child: _buildContacts(l10n, instagramValue),
            ),
          ),
      ],
    );
  }

  /// Contacts — phone always (em-dash when unset, matching every other
  /// profile screen); Instagram only when the owner set one.
  Widget _buildContacts(AppLocalizations l10n, String? instagramValue) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: VelvetSpacing.xs),
          child: Text(
            l10n.masterContactsLabel,
            style: VelvetText.sectionLabel(),
          ),
        ),
        ContactTile(
          key: const Key('owner-own-profile-contact-phone'),
          icon: Icons.phone_outlined,
          value: owner.phoneNumber ?? StatTile.noDataGlyph,
          semanticLabel: l10n.masterPhoneSemantics,
          // Dialling out is not in this phase's scope — mirrors the
          // identical phone tile on `salon_staff_profile_screen.dart`.
          onTap: () {},
        ),
        if (instagramValue != null) ...<Widget>[
          const SizedBox(height: VelvetSpacing.sm),
          ContactTile(
            key: const Key('owner-own-profile-contact-instagram'),
            icon: Icons.alternate_email,
            label: l10n.masterInstagramLabel,
            value: instagramValue,
            semanticLabel: l10n.masterInstagramLabel,
            onTap: () {},
          ),
        ],
      ],
    );
  }

  /// The «Про мене» block, or nothing when the owner wrote no bio.
  ///
  /// Returned as a list so the caller can splat it and keep the trailing
  /// spacer inside the same conditional — an empty bio must not leave a gap.
  List<Widget> _buildBio(
    BuildContext context,
    AppLocalizations l10n,
    Master master,
  ) {
    final String? raw = master.bio?.trim();
    if (raw == null || raw.isEmpty) return const <Widget>[];
    return <Widget>[
      Column(
        key: const Key('owner-own-profile-bio'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: VelvetSpacing.xs),
            child: Text(
              l10n.ownerOwnProfileBioLabel,
              style: VelvetText.sectionLabel(),
            ),
          ),
          NeumorphicInset(
            radius: VelvetRadii.card,
            child: Padding(
              padding: const EdgeInsets.all(VelvetSpacing.md + 2),
              child: Text(raw, style: VelvetText.bodyStrong()),
            ),
          ),
        ],
      ),
      const SizedBox(height: VelvetSpacing.xl),
    ];
  }
}

// ---------------------------------------------------------------------------
// _OwnerStatsRow
// ---------------------------------------------------------------------------

/// Rating / reviews / services — THREE tiles, not the preview's four. See the
/// file header for why «Досвід» is dropped.
///
/// All three tiles are non-interactive here, unlike the master's own profile
/// where the rating and reviews tiles push «Мої відгуки»: that screen is the
/// INDEPENDENT_MASTER's, and this phase ships no owner-scoped reviews
/// destination, so a tappable tile would be a dead affordance.
class _OwnerStatsRow extends StatelessWidget {
  const _OwnerStatsRow({required this.master, required this.services});

  final Master master;
  final List<MasterService> services;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // `displayRating` folds all three "no rating yet" shapes (null average, a
    // stale 0.0, zero reviews) onto null, so the star and the readout cannot
    // disagree. See its own doc on [Master].
    final double? rating = master.displayRating;

    return IntrinsicHeight(
      // Kept from the 4-up rows: a caption that wraps on a narrow device or at
      // a large text scale must not leave the row ragged.
      child: Row(
        key: const Key('owner-own-profile-stats'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: StatTile(
              icon: Icons.star_rounded,
              iconWidget: RatingStar(
                rating: rating,
                size: 18,
                showLabel: false,
              ),
              value: rating?.toStringAsFixed(1) ?? StatTile.noDataGlyph,
              caption: l10n.masterRatingLabel,
              valueKey: const Key('owner-own-profile-rating-value'),
            ),
          ),
          const SizedBox(width: VelvetSpacing.sm),
          Expanded(
            child: StatTile(
              icon: Icons.reviews_outlined,
              value: master.reviewCount == 0
                  ? StatTile.noDataGlyph
                  : master.reviewCount.toString(),
              caption: l10n.masterStatsReviewsLabel,
              valueKey: const Key('owner-own-profile-reviews-value'),
            ),
          ),
          const SizedBox(width: VelvetSpacing.sm),
          Expanded(
            child: ServicesStatTile(
              // Already resolved by the time this row builds — the provider
              // awaited the catalogue before emitting, so there is no
              // unresolved (`null`) or failed (`hasError`) state to model here.
              count: services.length,
              valueKey: const Key('owner-own-profile-services-value'),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// _OwnerProfileSkeleton — loading state
// ---------------------------------------------------------------------------

/// Neumorphic shimmer skeleton matching [_OwnerProfileBody]'s layout.
///
/// It renders the MASTER-SECTION shape (stats + bio + categories) because that
/// is the common case for an existing owner — the backend auto-creates the
/// owner's master row on first-salon registration — so the skeleton settles
/// into the real layout instead of collapsing upward on arrival.
class _OwnerProfileSkeleton extends StatelessWidget {
  const _OwnerProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SkeletonShimmerScope(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 1 — identity card.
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
                      SkeletonBlock(width: 120, height: 24, radius: 999),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: VelvetSpacing.xl),

          // 2 — stats row: THREE equal tiles.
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

          // 3 — bio label + block.
          Padding(
            padding: EdgeInsets.only(left: 4, bottom: VelvetSpacing.xs),
            child: SkeletonBlock(width: 90, height: 13),
          ),
          SkeletonBlock(
            width: double.infinity,
            height: 92,
            radius: VelvetRadii.card,
          ),
          SizedBox(height: VelvetSpacing.xl),

          // 4 — categories label + 2 cards.
          Padding(
            padding: EdgeInsets.only(left: 4, bottom: VelvetSpacing.xs),
            child: SkeletonBlock(width: 110, height: 13),
          ),
          SkeletonBlock(
            width: double.infinity,
            height: 60,
            radius: VelvetRadii.field,
          ),
          SizedBox(height: VelvetSpacing.xs + 4),
          SkeletonBlock(
            width: double.infinity,
            height: 60,
            radius: VelvetRadii.field,
          ),
          SizedBox(height: VelvetSpacing.xl),

          // 5 — contacts label + 1 tile.
          Padding(
            padding: EdgeInsets.only(left: 4, bottom: VelvetSpacing.xs),
            child: SkeletonBlock(width: 90, height: 13),
          ),
          SkeletonBlock(
            width: double.infinity,
            height: 60,
            radius: VelvetRadii.field,
          ),
        ],
      ),
    );
  }
}
