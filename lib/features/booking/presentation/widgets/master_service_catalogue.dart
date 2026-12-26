// The booking catalogue projection of a master's services: grouping by
// category, category labels, copy hints, price and duration text. Moved out of
// `service_selector_sheet.dart` (phase 697) so the public master profile's
// «Послуги» tab shows exactly what booking Step 1 shows.
import 'package:beautica_mobile/features/services/domain/category_slug.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/domain/service_name_hint.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/duration_minutes.dart';
import 'package:beautica_mobile/shared/formatters/service_price_display.dart';

import 'service_catalogue_accordion.dart';

/// Groups [services] into category buckets in first-appearance order,
/// mirroring `services_list_screen.dart`'s `_LoadedBodyState._group`.
/// [categories] is the loaded category list, or `null` while it is loading or
/// after it failed (labels then come from the slug).
List<CatalogueCategoryGroup> groupMasterServices(
  List<MasterService> services,
  List<ServiceCategoryOption>? categories,
  AppLocalizations l10n,
) {
  // Phase 470 — copy hints over the master's WHOLE list (D1), once per memo
  // pass (callers memoize the result).
  final Map<String, String> hints = masterServiceNameHints(services);
  final Map<String, List<MasterService>> buckets =
      <String, List<MasterService>>{};
  for (final MasterService s in services) {
    final String key = (s.category ?? '').trim().toUpperCase();
    (buckets[key] ??= <MasterService>[]).add(s);
  }
  return buckets.entries
      .map((MapEntry<String, List<MasterService>> entry) {
        final bool isUncategorized = entry.key.isEmpty;
        final String label = isUncategorized
            ? l10n.serviceCategoryUncategorized
            : _resolveCategoryLabel(entry.key, categories) ??
                  l10n.serviceCategoryUncategorized;
        return CatalogueCategoryGroup(
          key: entry.key,
          label: label,
          rows: <CatalogueRow>[
            for (final MasterService s in entry.value)
              _toCatalogueRow(s, hint: hints[s.id]),
          ],
        );
      })
      .toList(growable: false);
}

String? _resolveCategoryLabel(
  String slug,
  List<ServiceCategoryOption>? options,
) {
  if (options != null) {
    for (final ServiceCategoryOption option in options) {
      if (categorySlugMatches(slug, option.name)) return option.displayName;
    }
  }
  return humanizeCategorySlug(slug);
}

/// Pure display projection — [MasterService] → [CatalogueRow] — so the
/// shared `widgets/service_catalogue_accordion.dart` widgets never depend on
/// this feature's domain model. Preserves the pre-existing name-fallback
/// (custom name, else the platform service-type's Ukrainian name) and the
/// server-formatted duration/price strings. Phase 470: [hint] is this
/// service's copy hint from [masterServiceNameHints] over the master's whole
/// list (computed once per [groupMasterServices] pass).
CatalogueRow _toCatalogueRow(MasterService s, {String? hint}) {
  final String typeName = (s.serviceTypeNameUk ?? '').trim();
  final String customName = s.name.trim();
  final String name = customName.isNotEmpty ? customName : typeName;
  return CatalogueRow(
    id: s.id,
    name: name,
    categoryLabel: s.category ?? '',
    durationLabel: DurationMinutes.format(s.durationMinutes),
    priceLabel: ServicePriceDisplay.format(s),
    hint: hint,
  );
}
