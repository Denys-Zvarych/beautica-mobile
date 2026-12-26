// Phase 13.1 — CLIENT 5-tab neumorphic bottom navigation bar.
//
// Ported verbatim from the approved preview app
// `docs/signup-designs/ClientShell/lib/widgets/client_bottom_nav.dart`.
// `VelvetColors.*` → `BrandColors.*`; `VelvetText`/`VelvetSpacing` resolve to
// the project tokens. The hard-coded Ukrainian labels in the preview's
// `clientNavItems` are replaced by l10n strings supplied by the caller (the
// shell), except "BEAUTY PASSPORT" which stays an untranslated brand constant.
//
// This is a NEW widget — NOT a parametrisation of the master shell's 4-tile
// `VelvetBottomNavBar` (profile_avatar.dart ~L459), which has no center-disc
// support.
//
// Icon source model (Phase 13.7 — all five tabs now SVG):
//   All flanking tabs (0,1,3,4) and the center disc (2) use SVG asset paths
//   from [BeauticaAssetIcons] rendered via [AppIcon]. The [ClientNavItem]
//   IconData fields are retained for backwards-compatibility but are unused
//   in the current implementation (all items supply svgIcon/svgActiveIcon).

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/routing/app_router.dart';

/// The untranslated 5th-tab brand label. Product decision: "BEAUTY PASSPORT" is
/// never translated, so it is a const and intentionally NOT an l10n key.
// ignore: constant_identifier_names — brand constant, kept verbatim.
const String kBeautyPassportLabel = 'BEAUTY PASSPORT';

/// One flanking tab in the client bottom nav (the 4 non-center items).
///
/// Supports two icon sources:
///   - **Material** (default): supply [icon] and [activeIcon] as [IconData].
///     The tile renders `Icon(iconData)`.
///   - **SVG asset** (gradual migration): supply [svgIcon] and [svgActiveIcon]
///     as paths from [BeauticaAssetIcons]. The tile renders `AppIcon(path)`.
///     When SVG paths are non-null they take precedence over the nullable
///     [IconData] fields. When both SVG paths and IconData are absent, a
///     fallback `Icons.circle` placeholder renders (should not occur in prod).
///
/// Exactly one source should be provided per item. Mixed configs are valid
/// during migration but [svgIcon] always wins when non-null.
class ClientNavItem {
  const ClientNavItem({
    this.icon,
    this.activeIcon,
    this.svgIcon,
    this.svgActiveIcon,
    required this.label,
  });

  /// Material glyph for the inactive state. Ignored when [svgIcon] is set.
  final IconData? icon;

  /// Material glyph for the active/selected state. Ignored when [svgActiveIcon]
  /// is set.
  final IconData? activeIcon;

  /// SVG asset path (from [BeauticaAssetIcons]) for the inactive state.
  /// When non-null, [AppIcon] is rendered instead of [Icon].
  final String? svgIcon;

  /// SVG asset path (from [BeauticaAssetIcons]) for the active/selected state.
  /// When non-null, [AppIcon] is rendered instead of [Icon].
  final String? svgActiveIcon;

  /// Whether this item uses SVG rather than Material [IconData].
  bool get isSvg => svgIcon != null;

  final String label;
}

/// The five CLIENT tabs, in left→right index order. Index 2 (Пошук) is the
/// elevated center item and is rendered specially — it is NOT one of the
/// flanking tiles.
///
/// "BEAUTY PASSPORT" is intentionally left untranslated (product decision); the
/// other four labels are localised and threaded in by the caller.
class ClientBottomNav extends StatelessWidget {
  const ClientBottomNav({
    super.key,
    required this.activeIndex,
    required this.onTap,
    required this.homeLabel,
    required this.favoritesLabel,
    required this.searchLabel,
    required this.bookingsLabel,
  });

  /// 0=Головна, 1=Улюблені, 2=Пошук (center), 3=Записи, 4=BEAUTY PASSPORT.
  final int activeIndex;
  final ValueChanged<int> onTap;

  // Localised labels supplied by the shell (no raw UI strings in the widget).
  final String homeLabel;
  final String favoritesLabel;
  final String searchLabel;
  final String bookingsLabel;

  static const double _barHeight = 64;
  static const double _centerSize = 52;

  /// Fixed footprint for each flanking tile and the uniform gap between every
  /// item. The cluster is centered (not edge-to-edge), so these drive how
  /// close the buttons sit; the same gap brackets the center reservation to
  /// keep the disc equidistant from its neighbors.
  static const double _tileWidth = 60;
  static const double _itemGap = 4;
  static const BorderRadius _barRadius = BorderRadius.all(Radius.circular(28));

  /// Symmetric inner horizontal padding INSIDE the bar, between the rounded
  /// border and the tile cluster. Without it the outermost tiles (Home left,
  /// BEAUTY PASSPORT right) sit flush against the 28px-radius corners with no
  /// breathing room. 12px reads balanced against the corner radius and stays
  /// OUTSIDE the FittedBox so it is preserved (not scaled away); the FittedBox
  /// still receives a bounded width = bar width − 2×_innerPad, so it keeps
  /// absorbing narrow widths without introducing overflow.
  static const double _innerPad = 12;

  static const List<BoxShadow> _barShadow = <BoxShadow>[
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
  ];

  @override
  Widget build(BuildContext context) {
    // Item descriptors are constructed inline. Each is a value-type bag of
    // const IconData / const String references — no heap cost beyond the four
    // ClientNavItem stack-allocated objects. The SVG asset path strings are
    // interned const literals (BeauticaAssetIcons._base is const), so
    // flutter_svg's PictureCache keyed on the path string always hits.
    final ClientNavItem homeItem = ClientNavItem(
      svgIcon: BeauticaAssetIcons.homeOutline,
      svgActiveIcon: BeauticaAssetIcons.homeFilled,
      label: homeLabel,
    );
    final ClientNavItem favItem = ClientNavItem(
      svgIcon: BeauticaAssetIcons.heartOutline,
      svgActiveIcon: BeauticaAssetIcons.heartFilled,
      label: favoritesLabel,
    );
    final ClientNavItem bookItem = ClientNavItem(
      svgIcon: BeauticaAssetIcons.noteOutline,
      svgActiveIcon: BeauticaAssetIcons.noteFilled,
      label: bookingsLabel,
    );
    const ClientNavItem passItem = ClientNavItem(
      svgIcon: BeauticaAssetIcons.passportOutline,
      svgActiveIcon: BeauticaAssetIcons.passportFilled,
      label: kBeautyPassportLabel,
    );

    // Phase 422 D2 — edge-to-edge: the floating pill sits ABOVE the system
    // navigation bar (the outer margin grows by the bottom inset) instead of
    // stretching under it. The pill's inner `SafeArea(top: false,
    // bottom: false)` keeps only the side (cutout) padding; the bottom inset
    // is consumed by the outer margin. Only `paddingOf` is read here (no
    // `MediaQuery.removePadding`, which calls `MediaQuery.of` and would
    // rebuild this bar on every keyboard `viewInsets` frame). A zero inset
    // (API <= 34, every test surface) gives the exact pre-422 geometry.
    final double bottomInset = MediaQuery.paddingOf(context).bottom;
    // The shell's body runs behind this whole slot; the page may show only
    // ABOVE the bar. The backdrop hides it from the pill's top edge to the
    // bottom of the screen (side margins, rounded corners, system inset) and
    // absorbs taps there. The strip beside the raised half of the disc is not
    // covered, so the page shows and stays tappable there. Painted first, so
    // the bar's shadows draw over it.
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: _barHeight + VelvetSpacing.md + bottomInset,
          child: const ColoredBox(
            key: Key('client-nav-backdrop'),
            color: BrandColors.base,
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            VelvetSpacing.md,
            0,
            VelvetSpacing.md,
            VelvetSpacing.md + bottomInset,
          ),
          // The center disc overflows the bar's top edge, so the stack is taller
          // than the bar and clipping is disabled.
          child: SizedBox(
            height: _barHeight + _centerSize / 2,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.bottomCenter,
              children: <Widget>[
                // ── The raised taupe bar ───────────────────────────────────────
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: BrandColors.base,
                      borderRadius: _barRadius,
                      boxShadow: _barShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: _barRadius,
                      child: SafeArea(
                        top: false,
                        bottom: false,
                        child: SizedBox(
                          height: _barHeight,
                          // Tighter layout: instead of spreading four Expanded
                          // tiles edge-to-edge, the items are a centered cluster of
                          // fixed-width tiles separated by a small uniform gap. The
                          // same gap sits on both sides of the center reservation,
                          // so the floating disc stays centered over its notch and
                          // visually equidistant from its two neighbors.
                          //
                          // The cluster's natural width is fixed (312px =
                          // 4×_tileWidth(60) + (_centerSize(52)+_itemGap(4)) +
                          // 4×_itemGap(4) = 240 + 56 + 16). Symmetric inner padding
                          // of _innerPad(12) on each side insets the cluster from
                          // the rounded border, so the bar's natural width is
                          // 312 + 2×_innerPad = 336px. On wide phones (≥390dp the
                          // bar offers ≥358px after the 32px outer padding) the
                          // cluster renders at natural size with the full inset and
                          // looks balanced. On narrow phones (360/320dp) the bar is
                          // given a TIGHT width; the padding is honoured first and
                          // the FittedBox receives a bounded width = bar width −
                          // 2×_innerPad, so FittedBox.scaleDown shrinks the whole
                          // cluster just enough to fit, leaving wider screens
                          // untouched and introducing no overflow. The padding is
                          // OUTSIDE the FittedBox so the inset is preserved (not
                          // scaled away). Because the padding is symmetric, the
                          // cluster is symmetric, and FittedBox scales about its
                          // center, the center reservation stays horizontally
                          // centered — so the floating disc (centered independently
                          // by the outer Stack) keeps aligning over the notch at
                          // every width.
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: _innerPad,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.center,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  _tile(homeItem, kClientHomeBranch),
                                  const SizedBox(width: _itemGap),
                                  _tile(favItem, kClientFavoritesBranch),
                                  const SizedBox(width: _itemGap),
                                  // Center gap reserved for the floating disc.
                                  const SizedBox(width: _centerSize + _itemGap),
                                  _tile(bookItem, kClientBookingsBranch),
                                  const SizedBox(width: _itemGap),
                                  _tile(passItem, kClientPassportBranch),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // ── The elevated center Пошук disc ─────────────────────────────
                Positioned(
                  top: 0,
                  child: _CenterSearchButton(
                    key: const Key('client-nav-search-center'),
                    size: _centerSize,
                    active: activeIndex == kClientSearchBranch,
                    semanticLabel: searchLabel,
                    onTap: () => onTap(kClientSearchBranch),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tile(ClientNavItem item, int index) {
    return SizedBox(
      width: _tileWidth,
      child: _ClientNavTile(
        key: Key('client-nav-tile-$index'),
        item: item,
        active: index == activeIndex,
        onTap: () => onTap(index),
      ),
    );
  }
}

/// A flanking tab: a camel indicator pill animates in above the active icon;
/// the icon swaps to its filled variant and warms to mocha. Unselected glyphs
/// stay muted. Depresses slightly on tap for tactile feedback.
class _ClientNavTile extends StatefulWidget {
  const _ClientNavTile({
    super.key,
    required this.item,
    required this.active,
    required this.onTap,
  });

  final ClientNavItem item;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_ClientNavTile> createState() => _ClientNavTileState();
}

class _ClientNavTileState extends State<_ClientNavTile> {
  bool _pressed = false;

  /// Uniform height reserved for the label of every tile so a two-line wrap of
  /// "BEAUTY PASSPORT" never clips while shorter labels keep a shared baseline.
  /// Two lines at fontSize 9 / line-height 1.1 ≈ 19.8px, rounded up.
  static const double _labelBoxHeight = 22;

  // Hoisted label styles (one per active/inactive color) — computed once at
  // class-load time so no TextStyle is allocated per build/tap.
  static final TextStyle _labelActive = VelvetText.shellNavLabelActive;
  static final TextStyle _labelInactive = VelvetText.shellNavLabelInactive;

  static const LinearGradient _pillGradient = LinearGradient(
    colors: <Color>[BrandColors.accentDeep, BrandColors.accent],
  );

  // Hoisted indicator pill decorations — BoxDecoration is not const because
  // LinearGradient (though const here) is embedded in a non-const class
  // hierarchy, so static final is the next-best: allocated once at class-load,
  // never re-created per build or per tap.
  static final BoxDecoration _pillActiveDecoration = BoxDecoration(
    gradient: _pillGradient,
    borderRadius: BorderRadius.circular(2),
  );
  static const BoxDecoration _pillInactiveDecoration = BoxDecoration(
    borderRadius: BorderRadius.all(Radius.circular(2)),
  );

  @override
  Widget build(BuildContext context) {
    final Color color = widget.active
        ? BrandColors.accentDeep
        : BrandColors.muted;

    return Semantics(
      label: widget.item.label,
      selected: widget.active,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.92 : 1,
          duration: const Duration(milliseconds: 110),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: widget.active ? 24 : 0,
                height: 3,
                margin: const EdgeInsets.only(bottom: VelvetSpacing.xs),
                decoration: widget.active
                    ? _pillActiveDecoration
                    : _pillInactiveDecoration,
              ),
              if (widget.item.isSvg)
                AppIcon(
                  widget.active
                      ? (widget.item.svgActiveIcon ??
                            BeauticaAssetIcons.homeFilled)
                      : (widget.item.svgIcon ?? BeauticaAssetIcons.homeOutline),
                  size: 22,
                  color: color,
                )
              else
                Icon(
                  (widget.active ? widget.item.activeIcon : widget.item.icon) ??
                      Icons.circle,
                  size: 22,
                  color: color,
                ),
              const SizedBox(height: 2),
              // Every tile reserves the same two-line label box so the long
              // "BEAUTY PASSPORT" label can wrap to two lines without clipping
              // while the short single-line labels stay vertically centered on
              // the shared baseline (no tile-to-tile jumping).
              SizedBox(
                height: _labelBoxHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Center(
                    // The tile's Semantics already speaks the label; the box is
                    // fixed, so the text ignores the system text scale.
                    child: ExcludeSemantics(
                      child: Text(
                        widget.item.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: widget.active ? _labelActive : _labelInactive,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The elevated center search disc — a camel→mocha gradient circle that floats
/// above the bar with its own accent extruded shadow. Lifts a touch higher and
/// loses its shadow when active/pressed (depresses into the surface) for a
/// tactile pressed feel. Rendered with raw containers (NOT a Material FAB) so it
/// stays inside the soft-UI metaphor.
class _CenterSearchButton extends StatefulWidget {
  const _CenterSearchButton({
    super.key,
    required this.size,
    required this.active,
    required this.semanticLabel,
    required this.onTap,
  });

  final double size;
  final bool active;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  State<_CenterSearchButton> createState() => _CenterSearchButtonState();
}

class _CenterSearchButtonState extends State<_CenterSearchButton> {
  bool _pressed = false;

  // Hoisted disc decorations — avoids allocating a new BoxDecoration on every
  // AnimatedContainer build tick (fires at 60 fps during the press animation).
  // Two variants cover the two states: elevated (shadow visible) vs depressed
  // (no shadow). AnimatedContainer interpolates between them.
  //
  // Face gradient, bevel gradient and shadow are PROMOTED shared tokens
  // (`VelvetShadows.extrudedDiscAccent` / `VelvetGradients.accentDiscFace` /
  // `VelvetGradients.accentDiscBevel` in `core/theme/velvet_geometry.dart`)
  // — this disc used to own private copies; the BEAUTY TIMELINE rail's
  // medallion circles (`beauty_timeline_section.dart`) now consume the same
  // tokens so both surfaces read as one material (REUSE-FIRST, 2026-08-26).
  // NOT `shape: BoxShape.circle`: a blurred BoxShadow on a circle shape
  // rasterizes as a hard-edged square under Impeller-GLES (the shadow's
  // bounding box) — see
  // `test/features/booking/impeller_circle_shadow_guard_test.dart` header.
  // The established remedy is an RRect at half the box side (26 = 52 / 2),
  // visually identical and routed through Impeller's correct RRect blur
  // path. Both variants below use the same `borderRadius`, not just the
  // elevated one: `AnimatedContainer` lerps between these two decorations on
  // every press, and `BoxDecoration.lerp` needs matching `shape` to
  // interpolate cleanly — mixing `shape: BoxShape.circle` on one side with
  // `borderRadius` on the other would reintroduce a shape mismatch mid-tween.
  //
  // `static final`, not `static const`: `BorderRadius.circular` is not a
  // const constructor (`this.all(Radius.circular(radius))` is a redirecting
  // non-const ctor), so a `const BoxDecoration` referencing it fails to
  // compile — matches the established precedent in `master_avatar_badge.dart`.
  // `static final` still hoists the allocation to once per app run, same as
  // the `const` it replaces for this purpose.
  static final BoxDecoration _discElevatedDecoration = BoxDecoration(
    borderRadius: BorderRadius.circular(26),
    gradient: VelvetGradients.accentDiscFace,
    boxShadow: VelvetShadows.extrudedDiscAccent,
  );
  static final BoxDecoration _discDepressedDecoration = BoxDecoration(
    borderRadius: BorderRadius.circular(26),
    gradient: VelvetGradients.accentDiscFace,
  );

  // Hoisted bevel DecoratedBox — shared across all builds so the sheen layer
  // is never re-created per frame.
  static final Widget _bevelSheen = IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: VelvetGradients.accentDiscBevel,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bool depressed = _pressed || widget.active;

    return Semantics(
      label: widget.semanticLabel,
      selected: widget.active,
      button: true,
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap();
        },
        // Icon-only elevated disc — no caption beneath it. The disc is sized
        // to [widget.size]; vertical placement is handled by the bar's Stack.
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          height: widget.size,
          width: widget.size,
          decoration: depressed
              ? _discDepressedDecoration
              : _discElevatedDecoration,
          child: Stack(
            children: <Widget>[
              const Center(
                child: AppIcon(
                  BeauticaAssetIcons.searchFilled,
                  size: 22,
                  color: BrandColors.white,
                ),
              ),
              // Inner bevel sheen so the disc reads as a physical pillow —
              // hidden while depressed to sell the pressed-in feel.
              if (!depressed) Positioned.fill(child: _bevelSheen),
            ],
          ),
        ),
      ),
    );
  }
}
