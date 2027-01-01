// Phase 785 — the compact search filter page at 360 dp: nothing chosen; place,
// district, category and two services; the services sheet. Compare with the
// approved pictures of `docs/signup-designs/SearchResults/`.

import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/data/category_service_providers.dart';
import 'package:beautica_mobile/features/discovery/domain/category_service_option.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_filters_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/services_sheet.dart';
import 'package:beautica_mobile/features/home/application/client_edit_profile_notifier.dart';
import 'package:beautica_mobile/features/location/domain/city_district.dart';
import 'package:beautica_mobile/features/location/state/location_providers.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/authed_router_harness.dart'
    show SettableAuthNotifier, harnessUser;
import '../helpers/fakes/fake_auth_repository.dart';
import 'helpers/golden_pump.dart';

const double _width = 360;

const List<CategoryServiceOption> _services = <CategoryServiceOption>[
  CategoryServiceOption(key: 'a', displayName: 'Зняття без покриття'),
  CategoryServiceOption(key: 'b', displayName: 'Зняття іншого майстра'),
  CategoryServiceOption(key: 'c', displayName: 'Манікюр з покриттям'),
  CategoryServiceOption(key: 'd', displayName: 'Манікюр класичний'),
  CategoryServiceOption(key: 'e', displayName: 'Манікюр+френч'),
  CategoryServiceOption(key: 'f', displayName: 'Нарощування нігтів гелем'),
  CategoryServiceOption(key: 'g', displayName: 'Педикюр повний'),
];

class _Filters extends SearchFiltersController {
  _Filters(this.initial);

  final SearchFilters initial;

  @override
  SearchFilters build() => initial;
}

class _Labels extends SearchFilterLabelsController {
  _Labels(this.initial);

  final SearchFilterLabels initial;

  @override
  SearchFilterLabels build() => initial;
}

class _Selection extends SearchServiceSelectionController {
  _Selection(this.initial);

  final Set<String> initial;

  @override
  Set<String> build() => initial;
}

class _Profile extends ClientEditProfile {
  @override
  Future<User> build() async => harnessUser();
}

List<Object> _overrides({required bool filled}) => <Object>[
  searchFiltersControllerProvider.overrideWith(
    () => _Filters(
      filled
          ? const SearchFilters(
              cityId: 'lviv',
              districtId: 'd1',
              categoryKey: 'NAILS',
              minPrice: 500,
              maxPrice: 1500,
              minRating: 4.5,
            )
          : const SearchFilters(),
    ),
  ),
  searchFilterLabelsControllerProvider.overrideWith(
    () => _Labels(
      filled
          ? const SearchFilterLabels(
              cityName: 'м. Львів, Львівська обл.',
              districtName: 'Шевченківський',
              categoryName: 'Нігтьовий сервіс',
            )
          : const SearchFilterLabels(),
    ),
  ),
  searchServiceSelectionControllerProvider.overrideWith(
    () => _Selection(filled ? <String>{'e', 'g'} : const <String>{}),
  ),
  districtListProvider('lviv').overrideWith(
    (ref) async => const <CityDistrict>[
      CityDistrict(
        id: 'd1',
        cityId: 'lviv',
        name: 'Шевченківський',
        katotthCode: 'UA46060250000000000',
      ),
    ],
  ),
  authProvider.overrideWith(() => SettableAuthNotifier(harnessUser())),
  authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
  clientEditProfileProvider.overrideWith(_Profile.new),
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[
      ServiceCategoryOption(name: 'HAIR', displayName: 'Перукарські послуги'),
      ServiceCategoryOption(name: 'NAILS', displayName: 'Нігтьовий сервіс'),
      ServiceCategoryOption(name: 'BROWS', displayName: 'Оформлення брів'),
    ],
  ),
  categoryServiceOptionsProvider(
    'NAILS',
  ).overrideWith((ref) async => _services),
];

void _golden(
  String description,
  String fileName, {
  required bool filled,
  required double height,
  required Widget child,
}) {
  final Size size = Size(_width, height);
  goldenTest(
    description,
    fileName: fileName,
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(
      width: _width,
      overrides: _overrides(filled: filled),
    ),
    builder: () => SizedBox.fromSize(size: size, child: child),
  );
}

void main() {
  _golden(
    'compact search page, nothing chosen',
    'search_compact_empty_360',
    filled: false,
    height: 640,
    child: const ClientSearchScreen(),
  );
  _golden(
    'compact search page, place, district, category and two services',
    'search_compact_filled_360',
    filled: true,
    height: 720,
    child: const ClientSearchScreen(),
  );
  _golden(
    'services sheet with two chosen',
    'search_compact_services_sheet_360',
    filled: true,
    height: 600,
    child: const ColoredBox(
      // The dim page behind the sheet.
      color: Colors.black38,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ServicesSheet(
          title: 'Послуги · Нігтьовий сервіс',
          services: _services,
        ),
      ),
    ),
  );
}
