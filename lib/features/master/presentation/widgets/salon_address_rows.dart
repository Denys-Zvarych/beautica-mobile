import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/location/domain/resolved_locality.dart';
import 'package:beautica_mobile/features/location/presentation/saved_settlement_label.dart';
import 'package:beautica_mobile/features/location/state/resolved_locality_provider.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/address_lines.dart';
import 'master_address_block.dart';

/// The employing salon's resolved address rows — locality (city → district)
/// plus street/building — on a master profile's identity card. Display only,
/// and never the oblast (LOC-15, LOC-20).
///
/// Shared by the SALON_MASTER's own profile (`salon_master_profile_screen.dart`)
/// and the public profile of a salon-affiliated master
/// (`public_master_profile_screen.dart`).
///
/// A small `ConsumerWidget` scoped to JUST the address rows:
/// `resolvedLocalityProvider` moves `AsyncLoading -> AsyncData` once the
/// locality lookup resolves, and watching it at screen-body scope would rebuild
/// every section for a change that only affects these two lines.
///
/// Renders nothing (`SizedBox.shrink()`) when neither locality nor street is
/// available — same gate [MasterAddressBlock]'s own `(null, null)` arm uses,
/// just evaluated here instead of by the caller.
class SalonAddressRows extends ConsumerWidget {
  const SalonAddressRows({
    super.key,
    required this.salon,
    required this.keyPrefix,
  });

  /// The employing salon, or `null` when there is none to show an address
  /// for (see [salonMasterOwnProfileProvider]'s header).
  final Salon? salon;

  /// Forwarded to [MasterAddressBlock.keyPrefix], so each screen's finders
  /// read as its own.
  final String keyPrefix;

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
    // A phase-330 read's own settlement label wins (the taxonomy lookup
    // resolves CITY-type settlements only — a village salon rendered no
    // locality); the lookup stays for the district and a type-less read.
    final String? savedCityName = savedSettlementShortLabel(
      AppLocalizations.of(context),
      affiliatedSalon?.savedSettlement,
    );
    // No lookup (up to 2 GETs) when nothing it returns could be shown: the
    // city name is already known and there is no district to resolve.
    final ResolvedLocality? resolved =
        savedCityName != null && affiliatedSalon?.districtId == null
        ? null
        : ref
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
    // this file already imports.
    final String? salonCityName = savedCityName ?? resolved?.city?.name;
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
          keyPrefix: keyPrefix,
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
