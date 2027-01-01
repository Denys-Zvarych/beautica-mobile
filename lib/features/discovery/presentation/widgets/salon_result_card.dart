// Phase 13.4 — Salon result card.
//
// A neumorphic raised card for one [SalonSearchItem], drawn by
// [ResultCardLayout] (phase 760), the same tree as the master card.
//
// CONTRACT:
//   • Price range follows decision 5: render `priceMin`–`priceMax`; collapse to
//     a single exact «N ₴» (no prefix) when the two are equal; render the
//     open end of the surviving DIRECTION when only one bound is known
//     («від N ₴» for a floor, «до N ₴» for a ceiling — never substituted for
//     each other); hide the price line when both are null.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/booking_price_labels.dart';

import '../../../booking/application/pending_service_preselection_provider.dart';
import '../../../favorites/domain/favorite_target.dart';
import '../../domain/salon_search_item.dart';
import '../../domain/search_filters.dart';
import '../../../salon/application/salon_portfolio_notifier.dart';
import 'result_card_layout.dart';
import 'result_rating_row.dart';
import 'result_card_text.dart';
import 'search_preselection.dart';

/// A single salon result card.
class SalonResultCard extends ConsumerWidget {
  const SalonResultCard({
    super.key,
    required this.salon,
    this.activeFilters,
    this.onFavoriteError,
  });

  final SalonSearchItem salon;

  /// The filter set the results list was fetched with. Its service filter
  /// ([SearchFilters.serviceTypeSlugs]) and first searched day are handed to the
  /// salon booking flow: matching services arrive pre-checked and the calendar
  /// opens on that month. With neither, nothing is carried.
  final SearchFilters? activeFilters;

  final void Function(Failure failure)? onFavoriteError;

  /// Records the search service pre-selection and searched day for this
  /// salon (if a service filter or a date is active; clears an earlier payload
  /// otherwise), then navigates to the public salon profile.
  void _openProfile(WidgetRef ref) {
    final SearchFilters? filters = activeFilters;
    final PendingServicePreselectionController pending = ref.read(
      pendingServicePreselectionControllerProvider.notifier,
    );
    if (filters != null &&
        (filters.serviceTypeSlugs.isNotEmpty || filters.dateFrom != null)) {
      pending.set(
        targetId: salon.salonId,
        serviceTypeSlugs: filters.serviceTypeSlugs,
        serviceTypeLabels: resolveServiceTypeLabels(ref, filters),
        searchedDay: filters.dateFrom,
      );
    } else {
      // Nothing to carry — a payload from an earlier search must not survive.
      pending.clear();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final String name = salon.name.isEmpty
        ? l10n.searchResultSalonFallbackName
        : salon.name;
    // The address is one line (see [ResultCardLayout]):
    //   1. locality = city · district, composed AT RENDER (l10n/presentation);
    //   2. street detail = the auth-gated «street, buildingNo · note» line,
    //      PRECOMPUTED at map time (SalonSearchMapper → addressLine).
    // Anonymous callers have a null street line → only the locality shows. No
    // region/oblast is ever part of either line — the search contract omits it.
    final String? locality = formatLocality(
      salon.cityLabel,
      salon.districtLabel,
    );
    // When a per-service filter is active the backend sends the MATCHED names
    // (matchedServicesLine) — prefer those so the card surfaces the service(s)
    // that actually matched; else fall back to the generic top-3.
    final String? services = salon.matchedServicesLine ?? salon.servicesLine;
    final String? price = _priceLabel(l10n, salon.priceMin, salon.priceMax);

    // Favourite heart, card tap, photo row and semantics: [ResultCardLayout].
    return ResultCardLayout(
      target: FavoriteTarget(type: FavoriteTargetType.salon, id: salon.salonId),
      cardKey: Key('salon_card_${salon.salonId}'),
      nameKey: const Key('salon_card_name'),
      servicesKey: const Key('salon_card_services'),
      isSalon: true,
      name: name,
      avatarUrl: salon.avatarUrl,
      locality: locality,
      streetLine: salon.addressLine,
      // D12 — one chosen service would only be repeated here.
      services: showsServicesLine(activeFilters) ? services : null,
      price: price,
      rating: ResultRatingRow(
        rating: salon.avgRating,
        reviewCount: salon.reviewCount,
      ),
      isFavorite: salon.isFavorite,
      // The salon's OWN photos only (MED-09, MED-38).
      photos: salon.photos,
      photoCount: salon.photoCount,
      onFavoriteError: onFavoriteError,
      onOpenProfile: () {
        if (isFlightOpen(context)) return;
        _openProfile(ref);
        context.pushOnce(RouteNames.salonPublicProfile(salon.salonId));
      },
      onPhotoTap: (int i) => openResultCardViewer(
        context,
        ref,
        photos: salon.photos,
        index: i,
        photoCount: salon.photoCount,
        portfolio: salonPortfolioProvider(salon.salonId).future,
        forgetFailed: (ProviderContainer c) =>
            forgetFailedSalonPortfolio(c, salon.salonId),
      ),
    );
  }

  /// Decision 5 price rendering. An open-ended prefix shows ONLY when the two
  /// bounds differ; an equal (or single) bound renders one fixed price with no
  /// prefix:
  ///   both null      → null (hide the line)
  ///   equal bounds   → exact fixed price «N ₴» (NO prefix)
  ///   floor only     → «від N ₴» (open-ended ABOVE the known floor)
  ///   ceiling only   → «до N ₴»  (open-ended BELOW the known ceiling)
  ///   min < max      → «N–M ₴» range
  ///
  /// The two single-bound directions are NOT interchangeable, and picking the
  /// wrong one is a false claim rather than a cosmetic slip. «від N ₴» asserts
  /// N is the salon's CHEAPEST service; «до N ₴» asserts N is its dearest. A
  /// missing floor with a known ceiling must therefore render «до», never
  /// «від» — the latter would quote the ceiling as the minimum, inflating the
  /// advertised entry price (a salon with `priceMax` 800 would read «від
  /// 800 ₴»). Each label states only the bound it actually has.
  ///
  /// Both bounds arrive off the wire as unclamped doubles (`search_mapper.dart`
  /// passes the decoded values straight through) and the ARB placeholders here
  /// are `"type": "int"`, so each is coerced through [renderableWholePrice]
  /// rather than a bare `.round()` — see that function for why the bare call
  /// THROWS out of this `build()` on `Infinity`/`NaN` and saturates to
  /// «9223372036854775807 ₴» on a merely-large figure.
  ///
  /// An unrenderable bound is treated as ABSENT, which needs no new branch —
  /// "this bound is not known" is already first-class here: one unrenderable
  /// bound leaves the open-ended label of the DIRECTION that survived, and two
  /// land in the `both null` case that omits the price line entirely.
  /// Deliberately NOT [priceUnavailableLabel]: this card has an established,
  /// honest "no price known" state and shows no «—» anywhere else.
  static String? _priceLabel(AppLocalizations l10n, double? min, double? max) {
    final int? lo = renderableWholePrice(min);
    final int? hi = renderableWholePrice(max);
    // Only one bound known → genuinely open-ended → prefix it in the direction
    // that bound actually constrains. Never substitute the other bound: a
    // ceiling quoted as «від» would state an inflated, false minimum.
    if (lo == null) return hi == null ? null : l10n.searchPriceUpTo(hi);
    if (hi == null) return l10n.searchPriceFrom(lo);
    // Both known: equal ⇒ single fixed price (no «від»); else a range.
    if (hi == lo) return l10n.searchResultPriceExact(lo);
    return l10n.searchResultPriceRange(lo, hi);
  }
}
