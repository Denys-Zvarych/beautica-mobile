// Phase 697 — `groupMasterServices`, the grouping shared by booking Step 1 and
// the public master profile.

import 'package:beautica_mobile/features/booking/presentation/widgets/master_service_catalogue.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/service_catalogue_accordion.dart';
import 'package:beautica_mobile/features/services/domain/category_slug.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/duration_minutes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

MasterService _service(
  String id, {
  String? category,
  String name = 'Service',
  String? typeName,
  int minutes = 60,
}) => MasterService(
  id: id,
  serviceDefId: 'def-$id',
  name: name,
  serviceTypeNameUk: typeName,
  durationMinutes: minutes,
  priceMin: 500,
  priceDisplay: '500 ₴',
  category: category,
);

void main() {
  test('categories keep first-appearance order and rows their order', () {
    final List<CatalogueCategoryGroup> groups = groupMasterServices(
      <MasterService>[
        _service('a', category: 'nails'),
        _service('b', category: 'BROWS', name: 'B'),
        _service('c', category: ' NAILS ', name: 'C'),
      ],
      null,
      _l10n,
    );
    expect(groups.map((g) => g.key), <String>['NAILS', 'BROWS']);
    expect(groups.first.rows.map((r) => r.id), <String>['a', 'c']);
  });

  test('a blank category goes to the uncategorized group', () {
    final List<CatalogueCategoryGroup> groups = groupMasterServices(
      <MasterService>[_service('a'), _service('b', category: '  ', name: 'B')],
      null,
      _l10n,
    );
    expect(groups.single.key, '');
    expect(groups.single.label, _l10n.serviceCategoryUncategorized);
  });

  test('label comes from the loaded options, else from the slug', () {
    final List<MasterService> services = <MasterService>[
      _service('a', category: 'NAIL_CARE'),
    ];
    final CatalogueCategoryGroup fromOptions = groupMasterServices(
      services,
      const <ServiceCategoryOption>[
        ServiceCategoryOption(name: 'NAIL_CARE', displayName: 'Нігті'),
      ],
      _l10n,
    ).single;
    expect(fromOptions.label, 'Нігті');

    for (final List<ServiceCategoryOption>? options
        in <List<ServiceCategoryOption>?>[null, const []]) {
      expect(
        groupMasterServices(services, options, _l10n).single.label,
        humanizeCategorySlug('NAIL_CARE'),
      );
    }
  });

  test('row text: name fallback, duration, price and copy hints', () {
    final List<CatalogueRow> rows = groupMasterServices(
      <MasterService>[
        _service('a', name: 'Манікюр', minutes: 30),
        _service('b', name: 'Манікюр', minutes: 90),
        _service('c', name: '', typeName: 'Педикюр'),
      ],
      null,
      _l10n,
    ).single.rows;
    expect(rows[0].hint, DurationMinutes.format(30));
    expect(rows[1].hint, DurationMinutes.format(90));
    expect(rows[2].name, 'Педикюр');
    expect(rows[2].hint, isNull);
    expect(rows[0].priceLabel, contains('500'));
    expect(rows[0].durationLabel, DurationMinutes.format(30));
  });
}
