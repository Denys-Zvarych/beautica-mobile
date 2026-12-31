// Phase 761 — fake-backed E2E: the header of the results page over the REAL
// router, controllers, screens, repositories and generated clients.
//
// Results → a new text by suggestion → the place sheet → a removed chip → a new
// sort → the filter icon → the filters page holds the same values → results
// again. The count line follows the list at every step.
//
// Runs headless: `flutter test integration_test/search_results_header_flow_test.dart
// -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_suggestions_provider.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/locality_tap_row.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/fake_backend.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const Key _queryField = Key('search_query_field');
const Key _priceChip = Key('results_filter_chip_price');
const Key _cityField = Key('search_city_value');
const Key _minPrice = Key('search_price_min_field');
const Key _maxPrice = Key('search_price_max_field');

/// The category the fake's «бров» suggestion names.
const String _brows = 'Брови';
const String _nails = 'Манікюр';
final String _kyiv = kSeededSettlementNames['city-kyiv']!;

Map<String, dynamic> _master(String id, String text, String city, int price) =>
    <String, dynamic>{
      'masterId': id,
      'firstName': 'M',
      'lastName': id,
      'minEffectivePrice': price,
      '_text': text,
      '_cityId': city,
    };

Map<String, dynamic> _salon(String id, String text, String city, int price) =>
    <String, dynamic>{
      'salonId': id,
      'name': id,
      'priceMin': price,
      'priceMax': price,
      '_text': text,
      '_cityId': city,
    };

Future<void> _expectFound(WidgetTester tester, int total) async {
  await AppHarness.pumpUntilFound(
    tester,
    find.text(_l10n.searchResultsFound(total)),
  );
  await AppHarness.settle(tester);
}

/// The text of [key]'s field on screen.
String _fieldText(WidgetTester tester, Key key) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(key),
        matching: find.byType(EditableText),
        matchRoot: true,
      ),
    )
    .controller
    .text;

Finder _inside(Key key, String text) =>
    find.descendant(of: find.byKey(key), matching: find.textContaining(text));

/// [text] in the header's place pill (the key sits on the pill's tap box).
Finder _placePill(String text, {bool exact = false}) => find.descendant(
  of: find.ancestor(
    of: find.byKey(const Key('results_place')),
    matching: find.byType(LocalityTapRow),
  ),
  matching: exact ? find.text(text) : find.textContaining(text),
);

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('CLIENT: change text, place, chips and sort on the results; the '
      'filters page holds the same values and searches the same', (
    tester,
  ) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.client
      ..seedSearchCatalog(
        masters: <Map<String, dynamic>>[
          _master('a', _brows, 'city-kyiv', 400),
          _master('b', _nails, 'city-kyiv', 500),
          _master('c', _brows, 'city-lviv', 450),
          _master('g', _brows, 'city-kyiv', 5000),
        ],
        salons: <Map<String, dynamic>>[
          _salon('e', _brows, 'city-kyiv', 600),
          _salon('f', _nails, 'city-kyiv', 300),
        ],
      );
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await AppHarness.settle(tester);

    // ── A price ceiling on the filters page, then the results. ──
    await AppHarness.scrollFilterFieldIntoView(tester, _maxPrice);
    await tester.enterText(find.byKey(_maxPrice), '1000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await _expectFound(tester, 5);
    expect(find.byKey(_priceChip), findsOneWidget);

    // ── A new text, by tapping a suggestion. ──
    await tester.enterText(find.byKey(_queryField), 'бров');
    await tester.pump(kSearchSuggestionDebounce);
    const Key suggestion = Key('search_suggestion_category_BROWS');
    await AppHarness.pumpUntilFound(tester, find.byKey(suggestion));
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(suggestion));
    await _expectFound(tester, 3);
    expect(_fieldText(tester, _queryField), _brows);
    expect(fb.lastSearchSalonsQuery, _brows);

    // ── The place sheet: nothing is searched before «Застосувати». ──
    await tester.tap(find.byKey(const Key('results_place')));
    await AppHarness.settle(tester);
    final int calls = fb.searchMastersCalls;
    await AppHarness.pickSettlement(tester, 'city-kyiv', fieldKey: _cityField);
    expect(fb.searchMastersCalls, calls);
    await tester.tap(find.byKey(const Key('location_sheet_apply')));
    await _expectFound(tester, 2);
    expect(_placePill(_kyiv), findsOneWidget);

    // ── The price chip is removed: the dear one comes back. ──
    await tester.tap(find.byKey(_priceChip));
    await _expectFound(tester, 3);
    expect(find.byKey(_priceChip), findsNothing);

    // ── Another sort: the dearest is first. ──
    await tester.tap(find.byKey(const Key('results_sort_button')));
    await AppHarness.settle(tester);
    await tester.tap(
      find.byKey(Key('sort_option_${SearchSort.priceDesc.name}')),
    );
    await AppHarness.settle(tester);
    expect(fb.lastSearchMastersSort, SearchSort.priceDesc.wireValue);
    final double dear = tester
        .getTopLeft(find.byKey(const Key('master_card_g')))
        .dy;
    final double middle = tester
        .getTopLeft(find.byKey(const Key('salon_card_e')))
        .dy;
    expect(dear, lessThan(middle));
    expect(
      tester
          .widget<Text>(find.byKey(const Key('results_active_filter_count')))
          .data,
      // The city is the one filter left.
      '(1)',
    );

    // ── The filter icon: the filters page holds the same values. ──
    await tester.tap(find.byKey(const Key('results_filter_button')));
    await AppHarness.settle(tester);
    AppHarness.expectLocation(router, RouteNames.clientSearch);
    expect(find.byType(MasterResultCard), findsNothing);
    await AppHarness.scrollFilterFieldIntoView(tester, _queryField);
    expect(_fieldText(tester, _queryField), _brows);
    await AppHarness.scrollFilterFieldIntoView(tester, _cityField);
    expect(_inside(_cityField, _kyiv), findsOneWidget);
    await AppHarness.scrollFilterFieldIntoView(tester, _maxPrice);
    expect(_fieldText(tester, _maxPrice), isNot('1000'));

    // ── Results again: the same search. ──
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await _expectFound(tester, 3);
    expect(_fieldText(tester, _queryField), _brows);
    expect(_placePill(_kyiv), findsOneWidget);
    expect(find.text(_l10n.searchSortShortPriceDesc), findsOneWidget);
    expect(find.byKey(_priceChip), findsNothing);
    expect(find.byType(MasterResultCard), findsWidgets);
    expect(find.byType(SalonResultCard), findsWidgets);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('CLIENT: a picked city reads short in the header; the cross on '
      'the filters page empties the text', (tester) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.client
      ..seedSearchCatalog(
        masters: <Map<String, dynamic>>[_master('c', _brows, 'city-lviv', 450)],
        salons: <Map<String, dynamic>>[],
      );
    await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await AppHarness.settle(tester);

    await AppHarness.scrollFilterFieldIntoView(tester, _queryField);
    await tester.enterText(find.byKey(_queryField), _brows);
    await tester.pump(kSearchSuggestionDebounce);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('results_place')),
    );
    await AppHarness.settle(tester);
    expect(fb.lastSearchMastersQuery, _brows);

    await tester.tap(find.byKey(const Key('results_place')));
    await AppHarness.settle(tester);
    await AppHarness.pickSettlement(tester, 'city-lviv', fieldKey: _cityField);
    final String short =
        '${_l10n.settlementCityPrefix} ${kSeededSettlementNames['city-lviv']}';
    // The sheet keeps the full label; only the header is short.
    expect(_inside(_cityField, '$short, '), findsOneWidget);
    await tester.tap(find.byKey(const Key('location_sheet_apply')));
    await _expectFound(tester, 1);
    expect(_placePill(short, exact: true), findsOneWidget);

    await tester.tap(find.byKey(const Key('results_filter_button')));
    await AppHarness.settle(tester);
    await AppHarness.scrollFilterFieldIntoView(tester, _cityField);
    expect(_inside(_cityField, '$short, '), findsOneWidget);
    await AppHarness.scrollFilterFieldIntoView(tester, _queryField);
    await tester.tap(find.byKey(const Key('search_query_clear')));
    await AppHarness.settle(tester);
    expect(_fieldText(tester, _queryField), isEmpty);

    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await _expectFound(tester, 1);
    expect(fb.lastSearchMastersQuery, isNull);
  }, timeout: const Timeout(Duration(seconds: 120)));

  // Phase 778 D11: typed digit by digit, «Від» stays; a pair in the wrong order
  // reaches the search swapped, straight from the focused field.
  testWidgets(
    'CLIENT: prices typed digit by digit reach the search in order',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedSearchCatalog(
          masters: <Map<String, dynamic>>[
            _master('a', _brows, 'city-kyiv', 1200),
          ],
          salons: <Map<String, dynamic>>[],
        );
      await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await AppHarness.settle(tester);

      Future<void> digits(Key key, String value) async {
        await AppHarness.scrollFilterFieldIntoView(tester, key);
        await tester.tap(find.byKey(key));
        await tester.pump();
        // One keystroke per entry, not a wait.
        final List<String> typed = <String>[
          for (int i = 1; i <= value.length; i++) value.substring(0, i),
        ];
        for (final String so in typed) {
          await tester.enterText(find.byKey(key), so);
          await tester.pump();
        }
      }

      Future<void> search() async {
        final int calls = fb.searchMastersCalls;
        await tester.tap(find.byKey(const Key('search_show_masters_cta')));
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(const Key('results_filter_button')),
        );
        await AppHarness.settle(tester);
        expect(fb.searchMastersCalls, greaterThan(calls));
      }

      void expectAsked(int min, int max) {
        final Map<String, dynamic> query = fb.lastSearchMastersQueryMap!;
        expect(num.parse('${query['minPrice']}'), min);
        expect(num.parse('${query['maxPrice']}'), max);
      }

      Future<void> back() async {
        await tester.tap(find.byKey(const Key('results_filter_button')));
        await AppHarness.settle(tester);
      }

      await digits(_minPrice, '1000');
      await digits(_maxPrice, '1500');
      expect(_fieldText(tester, _minPrice), '1000');
      await search();
      expectAsked(1000, 1500);

      await back();
      await digits(_maxPrice, '150');
      expect(_fieldText(tester, _minPrice), '1000');
      await search();
      expectAsked(150, 1000);

      await back();
      await AppHarness.scrollFilterFieldIntoView(tester, _minPrice);
      expect(_fieldText(tester, _minPrice), '150');
      await AppHarness.scrollFilterFieldIntoView(tester, _maxPrice);
      expect(_fieldText(tester, _maxPrice), '1000');
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
