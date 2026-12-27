// [SalonCatalogService] as a [CatalogueRow], shared by the salon booking
// picker and the public salon profile's «Послуги» tab.

import 'package:beautica_mobile/features/booking/presentation/widgets/service_catalogue_accordion.dart';
import 'package:beautica_mobile/features/salon/domain/salon_service_catalog.dart';

/// Pure display projection — [SalonCatalogService] → [CatalogueRow] — so the
/// shared `service_catalogue_accordion.dart` widgets never depend on the salon
/// domain model. Phase 470: [hint] is this service's copy hint from
/// [salonCatalogNameHints] over the salon's whole catalogue.
CatalogueRow salonCatalogueRow(SalonCatalogService s, {String? hint}) =>
    CatalogueRow(
      id: s.id,
      name: s.name,
      categoryLabel: s.category ?? '',
      durationLabel: s.durationLabel,
      priceLabel: s.priceDisplay,
      hint: hint,
    );
