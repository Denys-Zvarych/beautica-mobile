// The salon hero card's location block — ONE definition shared by the owner's
// own profile (`salon_management_profile_screen.dart`, `_ManagementHeroCard`)
// and the client-facing public profile (`public_salon_profile_screen.dart`,
// `_SalonHeroCard`), so both render the same lines in the same order from the
// same text (user 2026-12-08, LOC-18).
//
// PROMOTED (REUSE-FIRST) out of `_ManagementHeroCard.build` with the output
// unchanged: one location pin + ONE combined line
// «місто, район, вулиця, будинок» (the district comes from the same
// `resolvedLocalityProvider` the owner screen always used; the oblast never
// renders), falling back to the frozen legacy `address` string only when no
// taxonomy part is visible; then the location note as its own
// `ExpandableNote` aligned under the address TEXT.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/location/domain/resolved_locality.dart';
import 'package:beautica_mobile/features/location/presentation/saved_settlement_label.dart';
import 'package:beautica_mobile/features/location/state/resolved_locality_provider.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/address_lines.dart';
import 'package:beautica_mobile/shared/widgets/expandable_note.dart';

import '../../domain/salon.dart';

/// The salon's hero address line (city → district → street + building), or
/// `null` when the salon has nothing visible to show.
///
/// Watches [resolvedLocalityProvider] for the city/district display names.
/// `AsyncValue.value` collapses "loading" and "failed" to `null`, so whatever
/// is known synchronously (street / building) renders on the first frame and
/// the city/district fill in on the rebuild. `Salon.city` / `Salon.region`
/// are deliberately never read (see the owner screen's history): a phase-330
/// read's own settlement label wins over the taxonomy lookup, which resolves
/// CITY-type settlements only.
String? watchSalonHeroAddressLine(
  WidgetRef ref,
  AppLocalizations l10n,
  Salon salon,
) {
  final ResolvedLocality? resolved = ref
      .watch(
        resolvedLocalityProvider(
          oblastId: salon.oblastId,
          cityId: salon.cityId,
          districtId: salon.districtId,
        ),
      )
      .value;
  return buildFullAddressLine(
        cityName:
            savedSettlementShortLabel(l10n, salon.savedSettlement) ??
            resolved?.city?.name,
        districtName: resolved?.district?.name,
        street: salon.street,
        buildingNo: salon.buildingNo,
      ) ??
      // Last resort: a salon that predates Phase 10.6 has only the frozen
      // pre-composed `address`; routed through the sanitizing builder.
      buildLegacyAddressLine(salon.address);
}

/// The salon's location note when it has visible content, else `null`.
/// Sanitization happens INSIDE [ExpandableNote], not here.
String? salonHeroNoteText(Salon salon) =>
    (salon.locationNote?.trim().isNotEmpty ?? false)
    ? salon.locationNote
    : null;

/// The pin + address text row of the salon hero card.
class SalonHeroAddressRow extends StatelessWidget {
  const SalonHeroAddressRow({
    super.key,
    required this.addressLine,
    required this.textKey,
  });

  final String addressLine;

  /// Key of the address [Text] (differs per screen).
  final Key textKey;

  /// Icon width (15) + the gap after it — the horizontal offset of the address
  /// TEXT from the row's leading edge; the note is indented by it so it lines
  /// up under the text, not under the pin.
  static const double textIndent = 15 + VelvetSpacing.xs + 1;

  @override
  Widget build(BuildContext context) {
    return Row(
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
            key: textKey,
            style: VelvetText.bookFeedbackSec13,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// The location note of the salon hero card — an [ExpandableNote] aligned
/// under the address text. [leftInset] is the extra leading offset of the
/// address row's own origin (0 when the row starts at the column's edge).
class SalonHeroLocationNote extends StatelessWidget {
  const SalonHeroLocationNote({
    super.key,
    required this.text,
    required this.noteKey,
    this.leftInset = 0,
  });

  final String text;
  final Key noteKey;
  final double leftInset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: leftInset + SalonHeroAddressRow.textIndent,
      ),
      child: ExpandableNote(key: noteKey, text: text),
    );
  }
}
