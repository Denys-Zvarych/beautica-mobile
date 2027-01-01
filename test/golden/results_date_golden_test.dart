// Phase 762 — goldens of «Коли?»: the calendar sheet with a period, the header
// with a date, the empty list with a date.

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/favorites/application/favorite_toggle_notifier.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_target.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/authed_router_harness.dart'
    show SettableAuthNotifier, harnessUser;
import 'helpers/golden_pump.dart';

const double _width = 360;

// 28 December 2026 in Kyiv, as the approved preview shows.
final DateTime _now = DateTime.utc(2026, 12, 28, 10);

final SearchFilters _period = SearchFilters(
  dateFrom: DateTime(2026, 12, 28),
  dateTo: DateTime(2027, 1, 3),
);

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

class _Dated extends SearchFiltersController {
  @override
  SearchFilters build() => _period;
}

class _NoFavorites extends FavoriteToggleNotifier {
  @override
  Map<FavoriteTarget, FavoriteEntry> build() =>
      const <FavoriteTarget, FavoriteEntry>{};
}

List<Object> _overrides({required bool found}) => <Object>[
  searchRepositoryProvider.overrideWithValue(_Repo(found: found)),
  searchFiltersControllerProvider.overrideWith(_Dated.new),
  favoriteToggleProvider.overrideWith(_NoFavorites.new),
  clockProvider.overrideWithValue(() => _now),
  authProvider.overrideWith(() => SettableAuthNotifier(harnessUser())),
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[],
  ),
];

/// Its own navigator, so the sheet opens inside the captured area.
Widget _screen(double height) => SizedBox(
  width: _width,
  height: height,
  child: Navigator(
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      builder: (_) => const SearchResultsScreen(initialFilters: null),
    ),
  ),
);

void _golden(
  String description,
  String fileName, {
  required double height,
  bool found = true,
  Future<void> Function(WidgetTester)? before,
}) {
  goldenTest(
    description,
    fileName: fileName,
    constraints: BoxConstraints.tight(Size(_width, height)),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(found: found),
    ),
    pumpBeforeTest: before ?? onlyPumpAndSettle,
    builder: () => _screen(height),
  );
}

void main() {
  _golden(
    'calendar sheet with a period',
    'results_date_sheet_360',
    height: kGoldenHeight,
    before: (WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('results_date')));
      await tester.pumpAndSettle();
    },
  );

  _golden('header with a date', 'results_date_header_360', height: 420);

  _golden(
    'nothing found with a period',
    'results_date_empty_360',
    height: 640,
    found: false,
  );
}
