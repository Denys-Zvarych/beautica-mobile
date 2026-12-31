// Phase 767 — goldens of the rating filter: the filter page with nothing and
// with «від 4,5», the results header with its chip, the empty list. Phase 783
// adds the empty list with a reason for a text and for filters.

import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_filters_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/favorites/application/favorite_toggle_notifier.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_target.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/authed_router_harness.dart'
    show SettableAuthNotifier, harnessUser;
import '../helpers/fakes/fake_auth_repository.dart';
import 'helpers/golden_pump.dart';

const double _width = 360;

class _Repo implements SearchRepository {
  _Repo({required this.found});

  final bool found;

  @override
  Future<SearchPage<MasterSearchItem>> searchMasters({
    required SearchFilters filters,
    required int page,
    int size = kSearchPageSize,
    CancelToken? cancelToken,
  }) async => SearchPage<MasterSearchItem>(
    items: <MasterSearchItem>[
      if (found)
        const MasterSearchItem(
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
    totalElements: found ? 1 : 0,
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

class _Filters extends SearchFiltersController {
  _Filters(this.initial);

  final SearchFilters initial;

  @override
  SearchFilters build() => initial;
}

class _NoFavorites extends FavoriteToggleNotifier {
  @override
  Map<FavoriteTarget, FavoriteEntry> build() =>
      const <FavoriteTarget, FavoriteEntry>{};
}

class _Profile extends ClientEditProfile {
  @override
  Future<User> build() async => harnessUser();
}

List<Object> _overrides(SearchFilters filters, {bool found = true}) => <Object>[
  searchRepositoryProvider.overrideWithValue(_Repo(found: found)),
  searchFiltersControllerProvider.overrideWith(() => _Filters(filters)),
  favoriteToggleProvider.overrideWith(_NoFavorites.new),
  authProvider.overrideWith(() => SettableAuthNotifier(harnessUser())),
  authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
  clientEditProfileProvider.overrideWith(_Profile.new),
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[
      ServiceCategoryOption(name: 'NAILS', displayName: 'Манікюр'),
      ServiceCategoryOption(name: 'BROWS', displayName: 'Брови'),
    ],
  ),
];

void _golden(
  String description,
  String fileName, {
  required SearchFilters filters,
  required double height,
  required Widget screen,
  bool found = true,
  Future<void> Function(WidgetTester)? before,
}) {
  goldenTest(
    description,
    fileName: fileName,
    constraints: BoxConstraints.tight(Size(_width, height)),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(filters, found: found),
    ),
    pumpBeforeTest: before ?? onlyPumpAndSettle,
    builder: () => SizedBox(width: _width, height: height, child: screen),
  );
}

/// The rating section is the last one of the page.
Future<void> _toEnd(WidgetTester tester) async {
  await tester.pumpAndSettle();
  final ScrollPosition position = tester
      .state<ScrollableState>(find.byType(Scrollable).first)
      .position;
  position.jumpTo(position.maxScrollExtent);
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('search_rating_note')), findsOneWidget);
}

void main() {
  _golden(
    'filter page, any rating',
    'search_rating_any_360',
    filters: const SearchFilters(),
    height: kGoldenHeight,
    screen: const ClientSearchScreen(),
    before: _toEnd,
  );

  _golden(
    'filter page, from 4.5',
    'search_rating_chosen_360',
    filters: const SearchFilters(minRating: 4.5),
    height: kGoldenHeight,
    screen: const ClientSearchScreen(),
    before: _toEnd,
  );

  _golden(
    'results header with the rating chip',
    'search_rating_header_360',
    filters: const SearchFilters(minRating: 4.5),
    height: 420,
    screen: const SearchResultsScreen(initialFilters: null),
  );

  _golden(
    'nothing found with a rating',
    'search_rating_empty_360',
    filters: const SearchFilters(minRating: 4.5),
    height: 640,
    found: false,
    screen: const SearchResultsScreen(initialFilters: null),
  );

  _golden(
    'reason: nothing found for a text',
    'search_empty_query_360',
    filters: const SearchFilters(query: 'абв'),
    height: 640,
    found: false,
    screen: const SearchResultsScreen(initialFilters: null),
  );

  _golden(
    'reason: nothing found with filters',
    'search_empty_filters_360',
    filters: const SearchFilters(categoryKey: 'NAILS', maxPrice: 1500),
    height: 640,
    found: false,
    screen: const SearchResultsScreen(initialFilters: null),
  );
}
