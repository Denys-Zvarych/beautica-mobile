// The salon address rows skip the locality lookup when its result cannot be
// shown (own settlement label and no district).

import 'package:beautica_mobile/features/location/domain/city.dart';
import 'package:beautica_mobile/features/location/domain/city_district.dart';
import 'package:beautica_mobile/features/location/domain/oblast.dart';
import 'package:beautica_mobile/features/location/state/location_providers.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/salon_address_rows.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const Salon _labelled = Salon(
  id: 'salon-1',
  name: 'Velvet Studio',
  oblastId: 'oblast-1',
  cityId: 'city-1',
  city: 'Львів',
  citySettlementType: 'CITY',
  street: 'вул. Зелена',
);

void main() {
  late int oblastReads;
  late int cityReads;

  Future<void> pumpRows(WidgetTester tester, Salon salon) async {
    oblastReads = 0;
    cityReads = 0;
    await tester.pumpApp(
      Scaffold(
        body: SalonAddressRows(salon: salon, keyPrefix: 'rows'),
      ),
      overrides: [
        oblastListProvider.overrideWith((ref) async {
          oblastReads++;
          return const <Oblast>[
            Oblast(id: 'oblast-1', name: 'Oblast', katotthCode: 'o'),
          ];
        }),
        cityListProvider('oblast-1').overrideWith((ref) async {
          cityReads++;
          return const <City>[
            City(
              id: 'city-1',
              oblastId: 'oblast-1',
              name: 'Lookupcity',
              katotthCode: 'c',
              hasDistricts: true,
            ),
          ];
        }),
        districtListProvider('city-1').overrideWith(
          (ref) async => const <CityDistrict>[
            CityDistrict(
              id: 'district-1',
              cityId: 'city-1',
              name: 'Lookupdistrict',
              katotthCode: 'd',
            ),
          ],
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('own label and no district — no lookup', (tester) async {
    await pumpRows(tester, _labelled);

    expect(oblastReads, 0);
    expect(cityReads, 0);
    // i18n-finder-ok: fixture data, not UI copy
    expect(find.textContaining('Львів'), findsOneWidget);
  });

  testWidgets('own label with a district — district is looked up', (
    tester,
  ) async {
    await pumpRows(tester, _labelled.copyWith(districtId: 'district-1'));

    expect(oblastReads, 1);
    expect(cityReads, 1);
    // i18n-finder-ok: fixture data, not UI copy
    expect(find.textContaining('Lookupdistrict'), findsOneWidget);
  });

  testWidgets('no own label — city name is looked up', (tester) async {
    await pumpRows(tester, _labelled.copyWith(citySettlementType: null));

    expect(oblastReads, 1);
    expect(cityReads, 1);
    // i18n-finder-ok: fixture data, not UI copy
    expect(find.textContaining('Lookupcity'), findsOneWidget);
  });
}
