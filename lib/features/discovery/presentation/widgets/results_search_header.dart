// Phase 761 — the fixed header of the results page, in place of the shell's top
// bar and the old title row. Ported from `docs/signup-designs/SearchResults/
// lib/widgets/results_search_header.dart`. Only the arrangement is new: every
// control is a shipped widget, and the host owns all state.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/icons/app_icon.dart';
import '../../../../core/icons/beautica_asset_icons.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../core/theme/velvet_geometry.dart';
import '../../../../core/theme/velvet_text.dart';
import '../../../../core/widgets/neumorphic.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/search_query_field.dart';
import '../../domain/search_filters.dart';
import 'locality_tap_row.dart';
import 'service_chip_drawer.dart';
import 'sort_options_sheet.dart';

/// An active filter with a chip: [id] names its key, [onRemove] drops it.
typedef ResultsFilterChip = ({String id, String label, VoidCallback onRemove});

/// The short sort name on the pill (D16); the sheet and the screen reader keep
/// the full one ([sortLabel]).
String shortSortLabel(AppLocalizations l10n, SearchSort sort) => switch (sort) {
  SearchSort.ratingDesc => l10n.searchSortShortRatingDesc,
  SearchSort.priceAsc => l10n.searchSortShortPriceAsc,
  SearchSort.priceDesc => l10n.searchSortShortPriceDesc,
  SearchSort.reviewsDesc => l10n.searchSortShortReviewsDesc,
};

class ResultsSearchHeader extends StatelessWidget {
  const ResultsSearchHeader({
    super.key,
    required this.queryController,
    this.queryErrorGate,
    required this.onQueryChanged,
    required this.onQuerySubmitted,
    required this.onQueryCleared,
    required this.onQueryFocusChange,
    required this.placeLabel,
    required this.onPickPlace,
    required this.onClearPlace,
    this.onPickDate,
    this.dateLabel,
    this.onClearDate,
    required this.activeSort,
    required this.onSort,
    required this.filterChips,
    required this.activeFilterCount,
    required this.onBack,
    required this.onFilter,
  });

  final TextEditingController queryController;

  /// Phase 778 D4: the field's error ring shows only while this is true.
  final ValueListenable<bool>? queryErrorGate;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onQuerySubmitted;
  final VoidCallback onQueryCleared;
  final ValueChanged<bool> onQueryFocusChange;
  final String? placeLabel;
  final VoidCallback onPickPlace;
  final VoidCallback onClearPlace;

  /// Opens the «Коли?» sheet (phase 762). Null leaves the field inert.
  final VoidCallback? onPickDate;

  /// The chosen day or period; null shows «Коли?».
  final String? dateLabel;
  final VoidCallback? onClearDate;
  final SearchSort activeSort;
  final ValueChanged<SearchSort> onSort;

  /// Active filters without a field of their own: no place, date or query.
  final List<ResultsFilterChip> filterChips;

  /// The «(N)» at the funnel; hidden at 0. Counts the place too, so it can
  /// differ from the number of chips.
  final int activeFilterCount;
  final VoidCallback onBack;
  final VoidCallback onFilter;

  /// Three rows of 48 dp tap targets. The visible controls are slimmer; the rest
  /// of each target is the free space around them.
  static const double height = 144;

  /// The free space under the pills: here the header fades into the list, which
  /// starts this much higher.
  static const double fade = 6;
  static const double _fieldHeight = 42;
  static const double _pillHeight = 36;

  /// Where the suggestion list starts: right under the search field.
  static const double suggestionsTop = 48;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const <double>[1 - fade / height, 1],
            colors: <Color>[
              BrandColors.base,
              BrandColors.base.withValues(alpha: 0),
            ],
          ),
        ),
        child: Column(
          children: <Widget>[
            Padding(
              // The arrow and the funnel sit near the page gutter; their tap
              // boxes reach past it.
              padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.xs),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: <Widget>[
                    NeumorphicIconButton(
                      key: const Key('results_back_button'),
                      flat: true,
                      iconWidget: const Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 20,
                        color: BrandColors.textSecondary,
                      ),
                      semanticLabel: l10n.searchResultsBack,
                      onTap: onBack,
                    ),
                    Expanded(
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        onFocusChange: onQueryFocusChange,
                        child: SearchQueryField(
                          controller: queryController,
                          errorGate: queryErrorGate,
                          hintText: l10n.searchResultsFieldHint,
                          minLengthError: l10n.searchQueryMinLengthError,
                          onChanged: onQueryChanged,
                          // D17 — both constant, so the field is never rebuilt
                          // while the user types.
                          slimHeight: _fieldHeight,
                          onClear: onQueryCleared,
                          onSubmitted: onQuerySubmitted,
                        ),
                      ),
                    ),
                    _FilterButton(count: activeFilterCount, onTap: onFilter),
                  ],
                ),
              ),
            ),
            Padding(
              // Each pill brings its own free space at the end.
              padding: const EdgeInsets.only(
                left: VelvetSpacing.lg,
                right: VelvetSpacing.lg - LocalityTapRow.pillGap,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: LocalityTapRow(
                      fieldKey: const Key('results_place'),
                      icon: Icons.place_outlined,
                      value: placeLabel,
                      placeholder: l10n.searchResultsPlacePlaceholder,
                      enabled: true,
                      pillHeight: _pillHeight,
                      onTap: onPickPlace,
                      onClear: placeLabel == null ? null : onClearPlace,
                    ),
                  ),
                  Expanded(
                    child: LocalityTapRow(
                      fieldKey: const Key('results_date'),
                      icon: Icons.calendar_month_outlined,
                      value: dateLabel,
                      placeholder: l10n.searchResultsDatePlaceholder,
                      enabled: true,
                      pillHeight: _pillHeight,
                      onTap: onPickDate,
                      onClear: dateLabel == null ? null : onClearDate,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                key: const Key('results_chips'),
                scrollDirection: Axis.horizontal,
                // The pill shadows are wider than the row.
                clipBehavior: Clip.none,
                padding: const EdgeInsets.symmetric(
                  horizontal: VelvetSpacing.lg,
                ),
                children: <Widget>[
                  SortPillButton(
                    activeSort: activeSort,
                    onSelected: onSort,
                    label: shortSortLabel(l10n, activeSort),
                    faceSize: _pillHeight,
                  ),
                  for (final ResultsFilterChip f in filterChips) ...<Widget>[
                    const SizedBox(width: VelvetSpacing.sm),
                    ServiceChip(
                      key: Key('results_filter_chip_${f.id}'),
                      label: f.label,
                      selected: true,
                      slimHeight: _pillHeight,
                      onTap: f.onRemove,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The plain funnel with «(N)» in its bottom end corner. The number takes no
/// width of its own and lets taps through, so the whole 48 dp box is one button.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return MergeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          NeumorphicIconButton(
            key: const Key('results_filter_button'),
            flat: true,
            // Centred, or the button's 48 dp box would stretch the SVG.
            iconWidget: const Center(
              child: AppIcon(
                BeauticaAssetIcons.filter,
                size: 20,
                color: BrandColors.textSecondary,
              ),
            ),
            semanticLabel: l10n.searchResultsOpenFilters,
            onTap: onTap,
          ),
          if (count > 0)
            Positioned(
              right: 3,
              bottom: 1,
              child: IgnorePointer(
                child: Semantics(
                  label: l10n.searchResultsActiveFilters(count),
                  excludeSemantics: true,
                  child: Text(
                    // Parenthesised digit only — no translatable copy here.
                    '($count)',
                    key: const Key('results_active_filter_count'),
                    style: VelvetText.discResultCount,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
