// Phase 761 — goldens of the results page header: empty, filled, suggestions
// open; each also shows the found count above the first card.

import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/domain/search_suggestion.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_suggestions_provider.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/favorites/application/favorite_toggle_notifier.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_target.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/golden_pump.dart';

const double _width = 360;
const double _height = 420;

class _OneMaster implements SearchRepository {
  @override
  Future<SearchPage<MasterSearchItem>> searchMasters({
    required SearchFilters filters,
    required int page,
    int size = kSearchPageSize,
    CancelToken? cancelToken,
  }) async => const SearchPage<MasterSearchItem>(
    items: <MasterSearchItem>[
      MasterSearchItem(
        masterId: 'm1',
        firstName: 'Марія',
        lastName: 'Іванюк',
        avatarUrl: null,
        avgRating: 4.8,
        reviewCount: 12,
        cityLabel: 'Київ',
        districtLabel: 'Оболонський',
        minEffectivePrice: 600,
        priceMax: null,
        street: null,
        buildingNo: null,
        locationNote: null,
        serviceNames: <String>['Манікюр з покриттям'],
        servicesLine: 'Манікюр з покриттям',
      ),
    ],
    page: 0,
    totalPages: 1,
    totalElements: 21,
  );

  @override
  Future<SearchPage<SalonSearchItem>> searchSalons({
    required SearchFilters filters,
    required int page,
    int size = kSearchPageSize,
    CancelToken? cancelToken,
  }) async => const SearchPage<SalonSearchItem>(
    items: <SalonSearchItem>[],
    page: 0,
    totalPages: 1,
    totalElements: 0,
  );
}

class _Filled extends SearchFiltersController {
  @override
  SearchFilters build() => const SearchFilters(
    query: 'манікюр',
    cityId: 'kyiv',
    categoryKey: 'NAILS',
    maxPrice: 1500,
    sort: SearchSort.priceAsc,
  );
}

class _Empty extends SearchFiltersController {
  @override
  SearchFilters build() => const SearchFilters();
}

class _Labels extends SearchFilterLabelsController {
  @override
  SearchFilterLabels build() => const SearchFilterLabels(cityName: 'Київ');
}

class _NoFavorites extends FavoriteToggleNotifier {
  @override
  Map<FavoriteTarget, FavoriteEntry> build() =>
      const <FavoriteTarget, FavoriteEntry>{};
}

class _Suggestions extends SearchSuggestions {
  @override
  List<SearchSuggestion> build() => const <SearchSuggestion>[
    SearchSuggestion(
      type: SearchSuggestionType.service,
      label: 'Манікюр з покриттям',
      categoryKey: 'NAILS',
      serviceTypeSlug: 'gel',
    ),
    SearchSuggestion(
      type: SearchSuggestionType.service,
      label: 'Манікюр класичний',
      categoryKey: 'NAILS',
      serviceTypeSlug: 'classic',
    ),
  ];
}

List<Object> _overrides({required bool filled}) => <Object>[
  searchRepositoryProvider.overrideWithValue(_OneMaster()),
  searchFiltersControllerProvider.overrideWith(
    filled ? _Filled.new : _Empty.new,
  ),
  if (filled) searchFilterLabelsControllerProvider.overrideWith(_Labels.new),
  favoriteToggleProvider.overrideWith(_NoFavorites.new),
  searchSuggestionsProvider.overrideWith(_Suggestions.new),
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[
      ServiceCategoryOption(name: 'NAILS', displayName: 'Нігтьовий сервіс'),
    ],
  ),
];

Widget _screen() => const SizedBox(
  width: _width,
  height: _height,
  child: SearchResultsScreen(initialFilters: null),
);

void main() {
  goldenTest(
    'results header empty, count above the first card',
    fileName: 'results_header_empty_360',
    constraints: BoxConstraints.tight(const Size(_width, _height)),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(filled: false),
    ),
    builder: _screen,
  );

  goldenTest(
    'results header filled',
    fileName: 'results_header_filled_360',
    constraints: BoxConstraints.tight(const Size(_width, _height)),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(filled: true),
    ),
    builder: _screen,
  );

  goldenTest(
    'results header with the suggestions open',
    fileName: 'results_header_suggestions_360',
    constraints: BoxConstraints.tight(const Size(_width, _height)),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(filled: false),
    ),
    pumpBeforeTest: (WidgetTester tester) async {
      await tester.enterText(
        find.byKey(const Key('search_query_field')),
        'ман',
      );
      await tester.pumpAndSettle();
    },
    builder: _screen,
  );

  // Phase 778 D12: the «too short» message on its panel, over the pill row.
  goldenTest(
    'results header with the too short message',
    fileName: 'results_header_message_360',
    constraints: BoxConstraints.tight(const Size(_width, _height)),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(filled: false),
    ),
    pumpBeforeTest: (WidgetTester tester) async {
      await tester.enterText(find.byKey(const Key('search_query_field')), 'ма');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    },
    builder: _screen,
  );
}
