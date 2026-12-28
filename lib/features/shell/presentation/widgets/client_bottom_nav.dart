// Phase 13.1 — CLIENT 5-tab neumorphic bottom navigation bar.
//
// Ported verbatim from the approved preview app
// `docs/signup-designs/ClientShell/lib/widgets/client_bottom_nav.dart`.
// `VelvetColors.*` → `BrandColors.*`; `VelvetText`/`VelvetSpacing` resolve to
// the project tokens. The hard-coded Ukrainian labels in the preview's
// `clientNavItems` are replaced by l10n strings supplied by the caller (the
// shell), except "BEAUTY PASSPORT" which stays an untranslated brand constant.
//
// The client adapter over the shared [FloatingNavBar] (phase 752); all five
// tabs are SVG assets from [BeauticaAssetIcons].

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/shared/widgets/floating_nav_bar/floating_nav_bar.dart';

/// The untranslated 5th-tab brand label. Product decision: "BEAUTY PASSPORT" is
/// never translated, so it is a const and intentionally NOT an l10n key.
// ignore: constant_identifier_names — brand constant, kept verbatim.
const String kBeautyPassportLabel = 'BEAUTY PASSPORT';

/// The five CLIENT tabs, in left→right index order. Index 2 (Пошук) is the
/// raised centre disc, not an equal tile.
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

  @override
  Widget build(BuildContext context) {
    return FloatingNavBar(
      items: <FloatingNavItem>[
        FloatingNavItem(
          label: homeLabel,
          svgIcon: BeauticaAssetIcons.homeOutline,
          svgActiveIcon: BeauticaAssetIcons.homeFilled,
        ),
        FloatingNavItem(
          label: favoritesLabel,
          svgIcon: BeauticaAssetIcons.heartOutline,
          svgActiveIcon: BeauticaAssetIcons.heartFilled,
        ),
        FloatingNavItem(label: searchLabel),
        FloatingNavItem(
          label: bookingsLabel,
          svgIcon: BeauticaAssetIcons.noteOutline,
          svgActiveIcon: BeauticaAssetIcons.noteFilled,
        ),
        const FloatingNavItem(
          label: kBeautyPassportLabel,
          svgIcon: BeauticaAssetIcons.passportOutline,
          svgActiveIcon: BeauticaAssetIcons.passportFilled,
        ),
      ],
      currentIndex: activeIndex,
      discIndex: kClientSearchBranch,
      discKey: const Key('client-nav-search-center'),
      tileKeyFor: (int i) => Key('client-nav-tile-$i'),
      tapFor: (int i) =>
          () => onTap(i),
    );
  }
}
