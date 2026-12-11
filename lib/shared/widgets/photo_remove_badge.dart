// M623 (D2) — the small raised × in a removable photo's corner: a 26 dp disc
// in a 40 dp hit box kept INSIDE the thumb (a Stack cannot hit-test outside
// its bounds). New shared widget — the app had no thumbnail-remove badge.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:flutter/material.dart';

class PhotoRemoveBadge extends StatelessWidget {
  const PhotoRemoveBadge({
    super.key,
    required this.onTap,
    required this.semanticLabel,
  });

  /// Disc diameter.
  static const double discSize = 26;

  /// Tap target side.
  static const double hitSize = 40;

  final VoidCallback onTap;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: hitSize,
          child: Center(
            child: Container(
              width: discSize,
              height: discSize,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                shape: BoxShape.circle,
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 15,
                color: BrandColors.accentDeep,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
