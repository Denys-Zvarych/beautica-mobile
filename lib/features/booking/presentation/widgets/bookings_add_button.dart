// The 40 px mocha (+) affordance of the «Записи» header, promoted out of the
// private `_Header` (phase 612 follow-up, SCH-79) so «Графік» reuses the same
// widget. Decoration, extent, icon and `Semantics` are unchanged.

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

class BookingsAddButton extends StatelessWidget {
  const BookingsAddButton({
    required Key super.key,
    required this.onTap,
    this.semanticLabel,
  });

  final VoidCallback onTap;

  /// `null` keeps [AppLocalizations.masterBookingsAddSemantics].
  final String? semanticLabel;

  /// The (+) affordance's square side.
  static const double extent = 40;

  static final BoxDecoration _decoration = BoxDecoration(
    color: BrandColors.accentDeep,
    // A rounded-rect, NOT `shape: BoxShape.circle` — the Impeller-GLES
    // circle+shadow artifact (resolved 34db74f / the guarded avatars in
    // `impeller_circle_shadow_guard_test.dart`) is specifically triggered by
    // pairing `BoxShape.circle` with a `boxShadow`. A `BorderRadius.circular`
    // of half the side length renders visually identical on a square box
    // while routing through Impeller's correct RRect blur path.
    borderRadius: BorderRadius.circular(20),
    boxShadow: const <BoxShadow>[
      BoxShadow(color: Color(0x506A4A28), offset: Offset(0, 3), blurRadius: 8),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label:
          semanticLabel ??
          AppLocalizations.of(context).masterBookingsAddSemantics,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: extent,
          width: extent,
          decoration: _decoration,
          child: const Icon(
            Icons.add_rounded,
            color: BrandColors.white,
            size: 22,
          ),
        ),
      ),
    );
  }
}
