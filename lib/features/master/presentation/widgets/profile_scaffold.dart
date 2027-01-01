// Phase 4.2 — ProfileScaffold for master-profile screens.
//
// Ported verbatim from the approved preview app at
// `docs/signup-designs/MasterProfileScreen/lib/widgets/profile_scaffold.dart`.
//
// Changes from the preview:
//   • VelvetColors.* → BrandColors.*
//   • VelvetSpacing.* → VelvetSpacing.* (same constants in velvet_geometry.dart)
//   • VelvetText.* unchanged (same names in velvet_text.dart)
//   • maybePop() calls migrated to `context.pop()` (go_router)
//   • `bottomNavBar` parameter dropped — bottom nav is a later-phase shell concern

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/app_refresh_indicator.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

/// Shared chrome for master-profile screens: a safe-area aware [Scaffold] with
/// a fixed top bar (back + centred title + optional trailing action) and a
/// scrollable body.
///
/// All three AsyncValue states (loaded / loading / error) pass their content
/// through [child] so the header sits at an identical position everywhere.
///
/// When [onRefresh] is non-null the scrollable body is wrapped in an
/// [AppRefreshIndicator] so the user can pull down to reload data.  The
/// callback must return a [Future] that completes when the reload is done;
/// the spinner stays visible until the future resolves.
class ProfileScaffold extends StatelessWidget {
  const ProfileScaffold({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.showBack = true,
    this.bottomNavBar,
    this.onRefresh,
    this.backLabel,
    this.backSemanticLabel,
    this.onBack,
    this.backKey,
    this.fitWholeTitle = false,
    this.shrinkTitle = false,
    this.slivers,
    this.bodyPadding,
    this.behindBottomBar = false,
  });

  /// Phase 752 — the page sits under a FLOATING nav bar, its own
  /// [bottomNavBar] or an outer shell's: the body runs to the bottom edge and
  /// the scroll padding takes the bar's inset. Leave `false` for a pinned,
  /// opaque [bottomNavBar] (the public profile's booking shelf).
  final bool behindBottomBar;

  /// Phase 591 — the body's scroll padding. `null` (the default) → the
  /// unchanged `lg / md / lg / xxl` every pre-existing caller renders. A
  /// screen hosting a FULL-BLEED section (the portfolio rail) passes
  /// [fullBleedBodyPadding] and wraps its OTHER sections in a [ProfileGutter]
  /// (a descendant can never paint outside its ancestors' bounds, so the
  /// gutter has to leave the ancestors, not the rail).
  final EdgeInsetsGeometry? bodyPadding;

  /// The default body padding minus the horizontal gutter.
  static const EdgeInsets fullBleedBodyPadding = EdgeInsets.only(
    top: VelvetSpacing.md,
    bottom: VelvetSpacing.xxl,
  );

  /// Optional LAZY body tail (M510). When non-null the body is a
  /// [CustomScrollView] — [child] as its first box, then these slivers — with
  /// the SAME physics, padding and refresh wiring as the default
  /// [SingleChildScrollView], so a long list (e.g. a [SliverList.builder])
  /// builds only its visible rows. `null` (the default) → the unchanged
  /// [SingleChildScrollView] tree every pre-existing caller renders.
  final List<Widget>? slivers;

  /// Optional [Key] for the back button (Phase 24.1b), forwarded to
  /// [VelvetTopBar.backKey] so a test can tap it directly. `null` → no key,
  /// the byte-identical pre-existing tree.
  final Key? backKey;

  /// Forwarded to [VelvetTopBar.fitWholeTitle] (opt-in; `false` = unchanged).
  final bool fitWholeTitle;

  /// Forwarded to [VelvetTopBar.shrinkTitle] (opt-in; `false` = unchanged).
  final bool shrinkTitle;

  /// Optional visible text beside the back chevron (Phase 24.1a), forwarded
  /// to [VelvetTopBar.backLabel]. `null` → the icon-only back button.
  final String? backLabel;

  /// Optional accessible label for the back button, forwarded to
  /// [VelvetTopBar.backSemanticLabel]. `null` → that bar's default `'Назад'`.
  final String? backSemanticLabel;

  /// Optional back handler replacing the default `context.pop()` (e.g. the
  /// owner master-mode exit back to the salon). Ignored when [showBack] is
  /// `false`.
  final VoidCallback? onBack;

  final String title;
  final Widget child;

  /// Top-right action widget (the edit [NeumorphicIconButton] on the loaded
  /// state; absent during loading and error states).
  final Widget? trailing;

  /// Whether to show the back button in the top-left. Defaults to `true`.
  final bool showBack;

  /// Optional bottom navigation bar. Pass [VelvetBottomNavBar] here for the
  /// master profile shell. When null, no bottom bar is rendered.
  ///
  /// Hosted via the inner [Scaffold]'s own `bottomNavigationBar` slot — NOT
  /// as the last child of the body [Column] — so it mounts identically to
  /// every other master "tab" screen (`ServicesListScreen`,
  /// `MasterBookingsScreen`, `MasterScheduleScreen`), all of which pass
  /// [VelvetBottomNavBar] to their own `Scaffold.bottomNavigationBar`. This
  /// matters for more than tidiness: `Scaffold` only zeroes the bottom
  /// [MediaQuery] padding it hands to `body` when `bottomNavigationBar` is
  /// non-null (see `Scaffold.build`'s `removeBottomPadding` wiring), so the
  /// bar itself (its bottom margin since phase 422) is the ONE place the
  /// device's real bottom inset gets consumed. Nesting the bar inside the body's own
  /// outer `SafeArea` instead (the previous shape here) let that outer
  /// `SafeArea` strip the inset before the bar ever saw it, so this screen
  /// rendered a shorter, differently-positioned bar than the ones hosted via
  /// `bottomNavigationBar` directly — invisible at the default zero-inset
  /// `MediaQueryData` widget tests run under, but a visible seam-jump on any
  /// real device with a gesture-nav home indicator.
  final Widget? bottomNavBar;

  /// When non-null, the scrollable body is wrapped in an [AppRefreshIndicator].
  /// Call `ref.invalidate(provider)` + `await ref.read(provider.future)` here
  /// to reload remote data and dismiss the spinner.
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.base,
      // Phase 752 — only the pill is opaque: the page shows around it.
      extendBody: behindBottomBar && bottomNavBar != null,
      body: SafeArea(
        bottom: !behindBottomBar,
        child: Column(
          children: <Widget>[
            // Top bar — fixed height so the title never shifts between states.
            _topBar(context),
            // Fix 2 (PERF HIGH-2): RepaintBoundary prevents the static top bar
            // from being rasterized again during animation frames driven by the
            // entrance stagger — only the scrollable body layer is repainted.
            Expanded(
              child: RepaintBoundary(
                // Read BELOW the Scaffold, where `extendBody` publishes the
                // bar's height.
                child: Builder(
                  builder: (BuildContext context) => _buildScrollable(
                    child,
                    behindBottomBar ? MediaQuery.paddingOf(context).bottom : 0,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      // Scaffold's own slot — see the [bottomNavBar] doc comment for why this
      // must NOT be a trailing child of the body's Column/SafeArea above.
      bottomNavigationBar: bottomNavBar,
    );
  }

  /// The top bar. With every Phase 24.1a param `null` this is exactly the
  /// pre-existing `VelvetTopBar(title, onBack: pop, trailing)` — the bar's own
  /// `backSemanticLabel` default is used rather than re-stated here.
  Widget _topBar(BuildContext context) {
    final VoidCallback? back = showBack
        ? (onBack ?? () => context.pop())
        : null;
    final String? semantic = backSemanticLabel;
    if (semantic == null) {
      return VelvetTopBar(
        title: title,
        onBack: back,
        trailing: trailing,
        backLabel: backLabel,
        backKey: backKey,
        fitWholeTitle: fitWholeTitle,
        shrinkTitle: shrinkTitle,
      );
    }
    return VelvetTopBar(
      title: title,
      onBack: back,
      backSemanticLabel: semantic,
      trailing: trailing,
      backLabel: backLabel,
      backKey: backKey,
      fitWholeTitle: fitWholeTitle,
      shrinkTitle: shrinkTitle,
    );
  }

  /// Builds the scrollable body. When [onRefresh] is non-null, wraps the
  /// [SingleChildScrollView] in an [AppRefreshIndicator] so the user can pull
  /// down to reload. The [AlwaysScrollableScrollPhysics] parent ensures the
  /// scroll physics always allow the indicator to be triggered, even when
  /// content underflows the viewport.
  Widget _buildScrollable(Widget content, double barInset) {
    // AlwaysScrollableScrollPhysics ensures the RefreshIndicator gesture is
    // always interceptable, even when the content is shorter than the
    // viewport (e.g. loading skeleton or error state).
    final ScrollPhysics physics = onRefresh != null
        ? const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics())
        : const BouncingScrollPhysics();
    final EdgeInsetsGeometry padding =
        (bodyPadding ??
                const EdgeInsets.fromLTRB(
                  VelvetSpacing.lg,
                  VelvetSpacing.md,
                  VelvetSpacing.lg,
                  VelvetSpacing.xxl,
                ))
            .add(EdgeInsets.only(bottom: barInset));
    final List<Widget>? tail = slivers;
    final Widget scrollable = tail == null
        ? SingleChildScrollView(
            physics: physics,
            padding: padding,
            child: content,
          )
        : CustomScrollView(
            physics: physics,
            slivers: <Widget>[
              SliverPadding(
                padding: padding,
                sliver: SliverMainAxisGroup(
                  slivers: <Widget>[
                    SliverToBoxAdapter(child: content),
                    ...tail,
                  ],
                ),
              ),
            ],
          );

    final Future<void> Function()? refresh = onRefresh;
    if (refresh == null) return scrollable;

    // Fills the body, so a pull below short content still refreshes.
    return AppRefreshIndicator(
      onRefresh: refresh,
      child: SizedBox.expand(child: scrollable),
    );
  }
}

/// The horizontal page gutter ([VelvetSpacing.lg]) a section re-applies itself
/// when its screen passes [ProfileScaffold.fullBleedBodyPadding] — so every
/// section sits exactly where the scaffold's own padding used to put it.
class ProfileGutter extends StatelessWidget {
  const ProfileGutter({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
    child: child,
  );
}
