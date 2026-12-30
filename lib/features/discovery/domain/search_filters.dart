// Phase 13.2 — Discovery search filters + paged result envelope.
//
// [SearchFilters] is the pure-Dart filter set the UI builds and the repository
// translates into the generated `MasterSearchRequest` / `SalonSearchRequest`
// query params. [SearchPage] is a generic immutable page envelope returned by
// the repository (the data layer maps the wrapped `PageResponse…` DTO into it).
//
// Generic-freezed note: a generic `@freezed class SearchPage<T>` is brittle with
// the current freezed/build_runner toolchain (the generated mixin trips on the
// type parameter). [SearchPage] is therefore a HAND-WRITTEN immutable generic
// class with explicit `==`/`hashCode`/`copyWith`, per the phase doc's stated
// fallback. [SearchFilters] (non-generic) stays on freezed.
//
// Pure Dart: no Flutter imports in this file.

import 'package:freezed_annotation/freezed_annotation.dart';

// The search-bound constants moved to `shared/`; re-exported for callers.
export 'package:beautica_mobile/shared/search/search_query_bounds.dart';

part 'search_filters.freezed.dart';

/// What `SearchFiltersController.setQuery` did with a raw term.
///
/// The three cases are deliberately distinguishable at the call site, because
/// the wire invariant on [SearchFilters.query] (null, or a term the backend will
/// honour) collapses [cleared] and [belowMinimum] into the same `null` — and the
/// UI must treat them very differently: an empty box is a perfectly valid
/// filters-only search, while a 1–2 character box is an error that blocks.
enum SearchQueryOutcome {
  /// The term was blank (or null) — [SearchFilters.query] is now null and the
  /// `q` param is omitted. NOT an error: searching on the other facets alone is
  /// legitimate.
  cleared,

  /// The term normalised to 1 … [kSearchMinQueryLength] - 1 characters — below
  /// what the backend honours. [SearchFilters.query] is CLEARED (an applied
  /// query must never outlive the term that produced it), the raw term is kept
  /// on `searchQueryDraftControllerProvider`, and the UI must surface a blocking
  /// error.
  belowMinimum,

  /// The term normalised to [kSearchMinQueryLength] or more characters and is
  /// now applied on [SearchFilters.query].
  applied,
}

/// Allow-listed sort orderings for the discovery endpoints.
///
/// Maps 1:1 onto the backend `SearchSort` enum
/// (`com.beautica.search.dto.SearchSort`). The [wireValue] is the exact enum
/// constant name the `?sort=` query param binds to — caller text never reaches
/// an `ORDER BY` server-side (the enum binding is the injection control).
///
/// Both endpoints sort their own pages by it; the app joins the two streams
/// with the same order (`mergeSearchResults`).
enum SearchSort {
  /// Highest average rating first. The default ordering.
  ratingDesc('RATING_DESC'),

  /// Cheapest effective price first.
  priceAsc('PRICE_ASC'),

  /// Most expensive effective price first.
  priceDesc('PRICE_DESC'),

  /// Most-reviewed first.
  reviewsDesc('REVIEWS_DESC');

  const SearchSort(this.wireValue);

  /// The backend enum constant name this option binds to on the wire.
  final String wireValue;
}

/// The rating floors the client can choose (phase 767, D1); null = any rating.
const List<double> kSearchRatingFloors = <double>[4, 4.5];

/// The discovery filter set built by the search UI.
///
/// All fields are nullable — a null field means "no constraint" and is omitted
/// from the request the repository sends.
@freezed
abstract class SearchFilters with _$SearchFilters {
  const factory SearchFilters({
    /// The APPLIED free-text name / service query — trimmed, and either null
    /// ("no term") or at least [kSearchMinQueryLength] characters long. Never
    /// holds a 1–2 character term: `SearchFiltersController.setQuery` CLEARS
    /// this field for those and reports [SearchQueryOutcome.belowMinimum]
    /// instead (the backend answers a below-minimum `q` with an empty page + a
    /// "type at least 3 characters" message, so sending it is a pointless round
    /// trip — and keeping the PREVIOUS term applied would leave stale results
    /// and a stale chip on screen under a term the user has already shortened).
    /// The raw text the user is mid-way through typing lives in the field's
    /// `TextEditingController` and, cross-screen, on
    /// `searchQueryDraftControllerProvider` — never here.
    ///
    /// Forwarded to the backend `q` param by the repository (null → omitted).
    String? query,

    /// Platform category key/slug to filter by (e.g. "HAIR"), or null for all.
    String? categoryKey,

    /// Platform service-type slugs the provider must offer, or empty for "no
    /// per-service constraint". Each entry is a `CategoryServiceOption.key`
    /// (a service-type slug) the second-level drawer chips key off.
    ///
    /// **OR / union semantics** — a provider is kept when it offers ANY of the
    /// slugs in the set (backend `serviceTypeSlugs` multi-valued param, enforced
    /// server-side; the client just sends the whole set). Emitted as repeated
    /// `serviceTypeSlugs=<slug>` query params by the repository; omitted entirely
    /// when empty.
    ///
    /// Order-insensitive in the [searchResultsProvider] family key: a [Set]
    /// participates in freezed's `==`/`hashCode` via `DeepCollectionEquality`,
    /// which hashes/compares sets WITHOUT regard to insertion order — so toggling
    /// the chips in a different order never re-keys or re-fetches the results.
    /// (The repository additionally sorts the slugs before emitting them so the
    /// assembled wire URI is deterministic.) Scoped to [categoryKey]; cleared
    /// whenever the category changes so a stale cross-category slug never reaches
    /// the wire.
    @Default(<String>{}) Set<String> serviceTypeSlugs,

    /// Settlement id to scope results to, or null for a nationwide search. Sent
    /// flat as `location.cityId`.
    ///
    /// Phase 346 — the `oblastId` that used to sit above this is GONE. It was
    /// never sent to the backend; it existed only to re-open the right city list
    /// in the cascade and to label a region chip. With the cascade replaced by a
    /// flat settlement autocomplete there is no city list to scope and no region
    /// step to label, so persisting it would be persisting nothing.
    String? cityId,

    /// District id to scope results to, or null for all districts. Only
    /// meaningful alongside [cityId].
    String? districtId,

    /// Minimum average rating filter, or null for no rating floor.
    double? minRating,

    /// Minimum price filter, or null for no lower bound.
    double? minPrice,

    /// Maximum price filter, or null for no upper bound.
    double? maxPrice,

    /// Result ordering. Defaults to [SearchSort.ratingDesc] (the backend
    /// default), so it is always forwarded — never null.
    @Default(SearchSort.ratingDesc) SearchSort sort,

    /// Phase 762 (D4) — the chosen Kyiv days, both or neither: plain date
    /// tokens without time. One day is `dateFrom == dateTo`. Part of the
    /// provider key, so every period has its own list.
    DateTime? dateFrom,

    DateTime? dateTo,
  }) = _SearchFilters;

  const SearchFilters._();

  /// Number of distinct active filter facets, used for the «(N)» at the filter
  /// icon of the results header.
  ///
  /// Each facet contributes at most 1: city, district, category, the
  /// per-service selection (any number of slugs counts once), the price band
  /// (a min and/or a max counts once) and the rating floor. The badge says how much is set on
  /// the filters page behind the icon, so [query] and [sort] (both always
  /// visible in the header) are not counted.
  int get activeFilterCount {
    var count = 0;
    if (cityId != null) count++;
    if (districtId != null) count++;
    if (categoryKey != null) count++;
    if (serviceTypeSlugs.isNotEmpty) count++;
    if (minPrice != null || maxPrice != null) count++;
    if (minRating != null) count++;
    return count;
  }

  /// Phase 762 (D7) — these filters as they stand on [today] (a Kyiv date
  /// token): a period wholly past is removed, one that began before today
  /// starts today. `this` when nothing has to change.
  SearchFilters withDatesFrom(DateTime today) {
    final DateTime? from = dateFrom;
    final DateTime? to = dateTo;
    if (from == null || to == null) return this;
    if (to.isBefore(today)) return copyWith(dateFrom: null, dateTo: null);
    if (from.isBefore(today)) return copyWith(dateFrom: today);
    return this;
  }
}

/// An immutable, generic page of search results.
///
/// Hand-written (not freezed) because the current toolchain does not reliably
/// generate a freezed mixin for a generic data class. Carries the items plus the
/// paging metadata the infinite-scroll controller (13.3) needs to decide
/// whether more pages remain.
@immutable
class SearchPage<T> {
  const SearchPage({
    required this.items,
    required this.page,
    required this.totalPages,
    required this.totalElements,
  });

  /// The results on this page. Empty for a no-match query (still a valid page).
  final List<T> items;

  /// Zero-based index of this page.
  final int page;

  /// Total number of pages available for the query.
  final int totalPages;

  /// Total number of matching elements across all pages.
  final int totalElements;

  /// Whether a subsequent page exists (`page < totalPages - 1`).
  bool get hasMore => page < totalPages - 1;

  SearchPage<T> copyWith({
    List<T>? items,
    int? page,
    int? totalPages,
    int? totalElements,
  }) {
    return SearchPage<T>(
      items: items ?? this.items,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      totalElements: totalElements ?? this.totalElements,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchPage<T> &&
        _listEquals(other.items, items) &&
        other.page == page &&
        other.totalPages == totalPages &&
        other.totalElements == totalElements;
  }

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(items), page, totalPages, totalElements);

  @override
  String toString() =>
      'SearchPage<$T>(items: ${items.length}, page: $page, '
      'totalPages: $totalPages, totalElements: $totalElements)';
}

/// Order-sensitive element-wise list equality used by [SearchPage].
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
