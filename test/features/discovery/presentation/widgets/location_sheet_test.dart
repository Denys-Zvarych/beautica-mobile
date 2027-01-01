// Phase 761 D8 — the location sheet of the results header.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/location_sheet.dart';
import 'package:beautica_mobile/features/location/domain/city_district.dart';
import 'package:beautica_mobile/features/location/domain/settlement.dart';
import 'package:beautica_mobile/features/location/state/location_providers.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/overflow_guard.dart';

const LocationChoice _kyiv = LocationChoice(
  cityId: 'kyiv',
  cityName: 'м. Київ',
  districtId: 'obolon',
  districtName: 'Оболонський',
  cityHasDistricts: true,
);

/// Opens the sheet; the returned list receives its result (once, on close).
Future<List<LocationChoice?>> _open(
  WidgetTester tester, {
  LocationChoice initial = _kyiv,
  bool districtsFail = false,
  List<Object> overrides = const <Object>[],
}) async {
  final List<LocationChoice?> result = <LocationChoice?>[];
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: <Object>[
        districtListProvider('kyiv').overrideWith((ref) async {
          if (districtsFail) throw StateError('down');
          return const <CityDistrict>[
            CityDistrict(
              id: 'obolon',
              name: 'Оболонський',
              cityId: 'kyiv',
              katotthCode: 'x',
            ),
          ];
        }),
        ...overrides,
      ].cast(),
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async =>
                result.add(await showLocationSheet(context, initial: initial)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byType(TextButton));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  setUp(installOverflowGuard);

  const Key apply = Key('location_sheet_apply');
  const Key district = Key('search_district_value');

  testWidgets('apply returns the edited place', (tester) async {
    final List<LocationChoice?> result = await _open(tester);
    // i18n-finder-ok: fixture district name
    expect(find.text('Оболонський'), findsOneWidget);

    await tester.tap(find.byKey(const Key('search_district_value_clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(apply));
    await tester.pumpAndSettle();

    expect(result.single!.cityId, 'kyiv');
    expect(result.single!.districtId, isNull);
  });

  testWidgets('two taps on apply in one frame close only the sheet', (
    tester,
  ) async {
    final List<LocationChoice?> result = await _open(tester);

    // The callback itself: the navigator swallows a second pointer, but not a
    // second activation (screen reader, keyboard).
    final VoidCallback press = tester
        .widget<NeumorphicButton>(find.byKey(apply))
        .onPressed!;
    press();
    press();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(result, hasLength(1));
    expect(find.byType(TextButton), findsOneWidget);
    expect(find.byKey(apply), findsNothing);
  });

  testWidgets('closing the sheet drops the edit', (tester) async {
    final List<LocationChoice?> result = await _open(tester);
    await tester.tap(find.byKey(const Key('search_district_value_clear')));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(result, <LocationChoice?>[null]);
  });

  testWidgets('a new city clears the district', (tester) async {
    const Settlement lviv = Settlement(
      id: 'lviv',
      name: 'Львів',
      oblastName: 'Львівська',
      settlementType: 'CITY',
    );
    final List<LocationChoice?> result = await _open(
      tester,
      overrides: <Object>[
        settlementSearchProvider(
          '',
        ).overrideWith((ref) async => const <Settlement>[lviv]),
        districtListProvider(
          'lviv',
        ).overrideWith((ref) async => const <CityDistrict>[]),
      ],
    );

    await tester.tap(find.byKey(const Key('search_city_value')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Львів').last);
    await tester.pumpAndSettle();
    expect(find.byKey(district), findsNothing);
    await tester.tap(find.byKey(apply));
    await tester.pumpAndSettle();

    expect(result.single!.cityId, 'lviv');
    expect(result.single!.districtId, isNull);
    expect(result.single!.districtName, isNull);
  });

  testWidgets('districts fail to load: the row stays and the city alone can be '
      'applied', (tester) async {
    final List<LocationChoice?> result = await _open(
      tester,
      initial: const LocationChoice(cityId: 'kyiv', cityName: 'м. Київ'),
      districtsFail: true,
    );

    await tester.tap(find.byKey(district));
    await tester.pumpAndSettle();
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byKey(district, skipOffstage: false)),
    );
    expect(find.text(l10n.localityRetry), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(apply));
    await tester.pumpAndSettle();
    expect(result.single!.cityId, 'kyiv');
    expect(result.single!.districtId, isNull);
  });
}
