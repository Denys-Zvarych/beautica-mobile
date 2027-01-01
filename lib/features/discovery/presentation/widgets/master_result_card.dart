// Phase 13.4 — Master result card.
//
// A neumorphic raised card for one [MasterSearchItem], drawn by
// [ResultCardLayout] (phase 760): 56dp avatar, name, services, price and ★
// rating, address line, the work-photo row and a favourite heart. Tapping the card opens the public master profile (13.5)
// via go_router (never Navigator).
//
// Procedure-name line: `MasterSearchResult.serviceNames` (≤3 custom-preferred
// names) drives the preview's per-card "Манікюр · Педикюр" services line. When
// the list is empty (master has no active priced services) the line is omitted
// entirely — no placeholder.

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/booking_price_labels.dart';

import '../../../booking/application/pending_service_preselection_provider.dart';
import '../../../favorites/domain/favorite_target.dart';
import '../../domain/master_search_item.dart';
import '../../domain/search_filters.dart';
import '../../../master/application/public_master_portfolio_provider.dart';
import 'result_card_layout.dart';
import 'result_rating_row.dart';
import 'result_card_text.dart';
import 'search_preselection.dart';

/// A single master result card.
class MasterResultCard extends ConsumerWidget {
  const MasterResultCard({
    super.key,
    required this.master,
    this.activeFilters,
    this.onFavoriteError,
  });

  final MasterSearchItem master;

  /// The filter set the results list was fetched with. Its service filter
  /// ([SearchFilters.serviceTypeSlugs]) and first searched day are handed to the
  /// booking flow: matching services arrive pre-checked and the calendar
  /// opens on that month. With neither, nothing is carried.
  final SearchFilters? activeFilters;

  /// Forwarded to the heart so the host screen can surface a snackbar on a
  /// failed favorite toggle.
  final void Function(Failure failure)? onFavoriteError;

  /// Records the search service pre-selection and searched day for this
  /// master (if a service filter or a date is active; clears an earlier payload
  /// otherwise), then navigates to the public master profile.
  void _openProfile(WidgetRef ref) {
    final SearchFilters? filters = activeFilters;
    final PendingServicePreselectionController pending = ref.read(
      pendingServicePreselectionControllerProvider.notifier,
    );
    if (filters != null &&
        (filters.serviceTypeSlugs.isNotEmpty || filters.dateFrom != null)) {
      pending.set(
        targetId: master.masterId,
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
    final String name = _displayName(master, l10n);
    // The address is one line (see [ResultCardLayout]):
    //   1. locality = city · district, composed AT RENDER (l10n/presentation);
    //   2. street detail = the auth-gated «street, buildingNo · note» line,
    //      PRECOMPUTED at map time (MasterSearchMapper → addressLine).
    // Anonymous callers have a null street line → only the locality shows. No
    // region/oblast is ever part of either line — the search contract omits it.
    final String? locality = formatLocality(
      master.cityLabel,
      master.districtLabel,
    );
    // Pre-joined at map time (MasterSearchMapper.fromDto): the ≤3 service names
    // as one preview line, or null when the master has none (line omitted — no
    // placeholder). Never join() here — this card builds per row in a scrolling
    // list. When a per-service filter is active the backend sends the MATCHED
    // names (matchedServicesLine) — prefer those so the card surfaces the
    // service(s) that actually matched; else fall back to the generic top-3.
    final String? services = master.matchedServicesLine ?? master.servicesLine;
    final String? priceLabel = _priceLabel(
      l10n,
      master.minEffectivePrice,
      master.priceMax,
    );

    // Favourite heart, card tap, photo row and semantics: [ResultCardLayout].
    return ResultCardLayout(
      target: FavoriteTarget(
        type: FavoriteTargetType.master,
        id: master.masterId,
      ),
      cardKey: Key('master_card_${master.masterId}'),
      nameKey: const Key('master_card_name'),
      servicesKey: const Key('master_card_services'),
      isSalon: false,
      name: name,
      avatarUrl: master.avatarUrl,
      locality: locality,
      streetLine: master.addressLine,
      // D12 — one chosen service would only be repeated here.
      services: showsServicesLine(activeFilters) ? services : null,
      price: priceLabel,
      rating: ResultRatingRow(
        rating: master.avgRating,
        reviewCount: master.reviewCount,
      ),
      isFavorite: master.isFavorite,
      photos: master.photos,
      photoCount: master.photoCount,
      onFavoriteError: onFavoriteError,
      onOpenProfile: () {
        if (isFlightOpen(context)) return;
        _openProfile(ref);
        context.pushOnce(RouteNames.masterPublicProfile(master.masterId));
      },
      onPhotoTap: (int i) => openResultCardViewer(
        context,
        ref,
        photos: master.photos,
        index: i,
        photoCount: master.photoCount,
        portfolio: publicMasterPortfolioProvider(master.masterId).future,
        forgetFailed: (ProviderContainer c) =>
            forgetFailedPublicMasterPortfolio(c, master.masterId),
      ),
    );
  }

  /// Price rendering — mirrors [SalonResultCard]'s decision-5 logic, using the
  /// master's [MasterSearchItem.minEffectivePrice] as the floor and
  /// [MasterSearchItem.priceMax] as the ceiling:
  ///   floor null            → null (no priced services → hide the line)
  ///   max null / == floor    → exact fixed price «N ₴» (NO «від»)
  ///   floor < max           → «N–M ₴» range
  ///
  /// Both bounds arrive off the wire as unclamped doubles (`search_mapper.dart`
  /// passes the decoded values straight through) and the ARB placeholders here
  /// are `"type": "int"`, so each is coerced through [renderableWholePrice]
  /// rather than a bare `.round()` — see that function for why the bare call
  /// THROWS out of this `build()` on `Infinity`/`NaN` and saturates to
  /// «9223372036854775807 ₴» on a merely-large figure.
  ///
  /// An unrenderable bound is treated as ABSENT, which needs no new branch: an
  /// unrenderable ceiling lands in the `max null` case above (the exact price
  /// the card already renders correctly), and an unrenderable floor lands in
  /// the `floor null` case — the price line is omitted entirely, exactly as for
  /// a master with no priced services. Deliberately NOT [priceUnavailableLabel]:
  /// this card has an established, honest "no price known" state and shows no
  /// «—» anywhere else.
  static String? _priceLabel(
    AppLocalizations l10n,
    double? floor,
    double? max,
  ) {
    final int? lo = renderableWholePrice(floor);
    final int? hi = renderableWholePrice(max);
    if (lo == null) return null;
    if (hi == null || hi == lo) return l10n.searchResultPriceExact(lo);
    return l10n.searchResultPriceRange(lo, hi);
  }

  /// Builds a display name from first + last, falling back to a placeholder
  /// when the backend omits both.
  static String _displayName(MasterSearchItem m, AppLocalizations l10n) {
    final String name = '${m.firstName} ${m.lastName}'.trim();
    return name.isEmpty ? l10n.searchResultMasterFallbackName : name;
  }
}
