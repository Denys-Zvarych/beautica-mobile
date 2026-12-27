// Phase 697 — the «Послуги» tab body of the client-facing public master
// profile: every service, grouped by category, each with its own book button.
//
// Made only of shared parts: [CatalogueCategoryHeader] (the booking picker's
// header), [groupMasterServices] (its grouping) and [CatalogueBookRow] (also
// the public salon profile's row). Only the expandable group is its own.
//
// Design source: `docs/signup-designs/MasterServicesBookButton/`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/catalogue_book_row.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_service_catalogue.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/service_catalogue_accordion.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// [services] grouped into expandable categories, the first one open. Renders
/// nothing for an empty list.
class MasterServicesAccordion extends ConsumerStatefulWidget {
  const MasterServicesAccordion({
    super.key,
    required this.services,
    required this.categoryKeyPrefix,
    required this.onBook,
  });

  final List<MasterService> services;

  /// Each header's `Key` is `'$categoryKeyPrefix-<slug|_none>'`.
  final String categoryKeyPrefix;

  /// Books the service with this assignment id. `null` = no row buttons.
  final ValueChanged<String>? onBook;

  @override
  ConsumerState<MasterServicesAccordion> createState() =>
      _MasterServicesAccordionState();
}

class _MasterServicesAccordionState
    extends ConsumerState<MasterServicesAccordion> {
  // Identity-equality memo, as in the booking picker: regroup only when the
  // service list or the loaded categories change.
  List<CatalogueCategoryGroup>? _cachedGroups;
  List<MasterService>? _cachedServices;
  List<ServiceCategoryOption>? _cachedOptions;
  AppLocalizations? _cachedL10n;

  List<CatalogueCategoryGroup> _groups(
    List<ServiceCategoryOption>? options,
    AppLocalizations l10n,
  ) {
    final List<CatalogueCategoryGroup>? cached = _cachedGroups;
    if (cached != null &&
        identical(_cachedServices, widget.services) &&
        identical(_cachedOptions, options) &&
        identical(_cachedL10n, l10n)) {
      return cached;
    }
    _cachedServices = widget.services;
    _cachedOptions = options;
    _cachedL10n = l10n;
    return _cachedGroups = groupMasterServices(widget.services, options, l10n);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.services.isEmpty) return const SizedBox.shrink();
    final List<CatalogueCategoryGroup> groups = _groups(
      ref.watch(approvedCategoriesProvider).value,
      AppLocalizations.of(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final (int i, CatalogueCategoryGroup group)
            in groups.indexed) ...<Widget>[
          if (i > 0) const SizedBox(height: VelvetSpacing.md),
          _CategoryGroup(
            // Keeps each group's expand state when categories come and go.
            key: ValueKey<String>(group.key),
            group: group,
            headerKey: Key(
              '${widget.categoryKeyPrefix}-'
              '${group.key.isEmpty ? '_none' : group.key}',
            ),
            initiallyExpanded: i == 0,
            onBook: widget.onBook,
          ),
        ],
      ],
    );
  }
}

class _CategoryGroup extends StatefulWidget {
  const _CategoryGroup({
    super.key,
    required this.group,
    required this.headerKey,
    required this.initiallyExpanded,
    required this.onBook,
  });

  final CatalogueCategoryGroup group;
  final Key headerKey;
  final bool initiallyExpanded;
  final ValueChanged<String>? onBook;

  @override
  State<_CategoryGroup> createState() => _CategoryGroupState();
}

class _CategoryGroupState extends State<_CategoryGroup> {
  /// 14 + 20 dp icon + 14 = a 48 dp tap target.
  static const double _headerVerticalPadding = VelvetSpacing.md - 2;

  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final CatalogueCategoryGroup group = widget.group;
    final String state = _expanded
        ? l10n.bookingCategoryExpandedState
        : l10n.bookingCategoryCollapsedState;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        CatalogueCategoryHeader(
          key: widget.headerKey,
          label: group.label,
          count: group.rows.length,
          selectedCount: 0,
          expanded: _expanded,
          onTap: () => setState(() => _expanded = !_expanded),
          semanticsLabel:
              '${l10n.servicesCategorySectionSemantics(group.label, group.rows.length)}, $state',
          verticalPadding: _headerVerticalPadding,
          slug: group.key,
          singleLine: false,
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          // A closed category builds no rows.
          child: _expanded
              // One layer for the whole category, so its rows' shadows are not
              // repainted on every frame of the opening.
              ? RepaintBoundary(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (final CatalogueRow row in group.rows)
                        Padding(
                          padding: const EdgeInsets.only(top: VelvetSpacing.md),
                          child: CatalogueBookRow(
                            row: row,
                            onBook: widget.onBook,
                            keyPrefix: 'master-service',
                          ),
                        ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity, height: 0),
        ),
      ],
    );
  }
}
