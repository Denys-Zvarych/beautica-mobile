// Search-query + filters SIMULTANEITY — E2E regression coverage.
//
// WHY THIS FILE EXISTS
// --------------------
// `client_search_flow_test.dart` proves the free-text query reaches the wire,
// and — in a SEPARATE test with its own fresh app + FakeBackend — that a picked
// city reaches the wire. Neither proves the two facets ride the SAME request
// alongside a category and a price bound. A query-handling bug that rebuilds the
// request and silently drops the other filters (or vice versa) passes both
// existing tests and still ships. This file drives ONE journey that sets all four
// facets and asserts them off a SINGLE captured query map per endpoint.
//
// Free text is entered in exactly ONE place — the Пошук screen's search box.
// The results screen hosts no field (it only echoes the applied term as a
// clearable chip), so the term this journey types is the term that must survive
// the push intact, alongside every other facet.
//
// PUMPING POLICY (measured — do not "simplify" back to pumpAndSettle)
// -------------------------------------------------------------------
// `pumpAndSettle` HANGS once the results screen is mounted: something in that
// subtree keeps the frame pipeline non-quiescent, so settling never completes and
// the test dies on its own timeout with `_pendingFrame == null`. Every wait after
// the CTA push therefore uses BOUNDED `pump(Duration)` calls via [settleResults].
// This is not the banned pump-as-sleep idiom — a bounded pump is the only
// deterministic way to advance a screen that never goes quiescent.
//
// PRICE BOUND: the MAX thumb is dragged to an absolute price, so the result does
// not depend on the screen width. The assertions still derive the expected bound
// from the filter set the screen actually received.
//
// KEY POLICY: every interaction is key-based. No content assertions — this file
// asserts wire + state only.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/slider_geometry.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  /// Hryvnias, like the slider and the sent `maxPrice`.
  const int seededMasterPrice = 1000;

  /// A multiple of the 500-₴ step, above [seededMasterPrice], below the ceiling.
  const double targetMaxPrice = 3000;

  /// Bounded replacement for `pumpAndSettle` on the results screen (see header).
  Future<void> settleResults(WidgetTester tester) async {
    for (int i = 0; i < 12; i++) {
      // pumpAndSettle HANGS here: the results-screen subtree keeps the frame
      // pipeline non-quiescent, so settling never completes (measured).
      // fixed-wait-ok: bounded step is the only way to advance this screen.
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// Reads the [SearchFilters] the results screen received via `extra`.
  SearchFilters receivedFilters(WidgetTester tester) {
    final SearchResultsScreen results = tester.widget<SearchResultsScreen>(
      find.byType(SearchResultsScreen),
    );
    final SearchFilters? filters = results.initialFilters;
    expect(
      filters,
      isNotNull,
      reason: 'the CTA must forward the assembled filter set via extra',
    );
    return filters!;
  }

  /// Scrolls [key] into view. The flutter-tester canvas is 800x600 landscape, so
  /// the category rail and price slider sit below the fold once the settlement
  /// is committed. FORWARD-ONLY: the outer ListView can unbuild a widget
  /// scrolled far outside its cache extent, so no target is ever revisited.
  Future<void> ensureVisibleByKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key), skipOffstage: false));
    await tester.pumpAndSettle();
  }

  /// Picks «Київ» through the REAL settlement autocomplete — the discovery
  /// filters screen's field keeps the retired city row's key
  /// (`search_city_value`), so this still resolves to the locality control.
  Future<void> pickCity(WidgetTester tester) async {
    await AppHarness.pickSettlement(
      tester,
      'city-kyiv',
      fieldKey: const Key('search_city_value'),
    );
  }

  /// Assembles city + Cyrillic query + NAILS category + a price bound on the
  /// Пошук screen, then pushes the results screen via the CTA.
  ///
  /// The query is typed BEFORE the settlement is picked: it sits at the top of
  /// the fold and [ensureVisibleByKey] is forward-only. Ordering is a canvas
  /// concession — the screen submits nothing until the CTA tap.
  ///
  /// mobile-qa (phase 346 conversion) — [AppHarness.pickSettlement] internally
  /// `ensureVisible`s the settlement field before opening its sheet. That is a
  /// small but real scroll of the outer `ListView` (the settlement field sits
  /// right below the query field), which leaves `search_query_field` outside
  /// the built/onstage window — `find.byKey`'s default `skipOffstage: true`
  /// then finds NOTHING for it (`WidgetTester.enterText` throws `Bad state: No
  /// element`), even though the retired oblast/city cascade rows never
  /// triggered this (they needed no `ensureVisible` — both sat at the same
  /// scroll offset as the query field). Typing the query FIRST, before the
  /// settlement pick can scroll anything, sidesteps it entirely.
  Future<void> assembleAndPush(
    WidgetTester tester, {
    required String term,
  }) async {
    await tester.enterText(find.byKey(const Key('search_query_field')), term);
    await tester.pumpAndSettle();

    await pickCity(tester);

    await ensureVisibleByKey(tester, 'search_service_type_NAILS');
    await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
    await tester.pumpAndSettle();

    await ensureVisibleByKey(tester, 'search_price_slider');
    final Finder slider = find.byKey(const Key('search_price_slider'));
    final Rect sliderRect = tester.getRect(slider);
    // Start inside the MAX thumb's hit region: from the centre both thumbs tie.
    final Offset dragStart = Offset(
      sliderRect.right - 16,
      sliderRect.center.dy,
    );
    final double targetX = sliderTargetX(
      sliderRect,
      targetMaxPrice / kSearchPriceCeiling,
    );
    await tester.dragFrom(dragStart, Offset(targetX - dragStart.dx, 0));
    await tester.pumpAndSettle();

    final double max = tester.widget<RangeSlider>(slider).values.end;
    expect(max, greaterThan(0), reason: 'the drag must leave a usable max');
    expect(
      max,
      allOf(
        greaterThanOrEqualTo(seededMasterPrice),
        lessThan(kSearchPriceCeiling),
      ),
      reason: 'the max must keep the seeded master and still be a bound',
    );

    // The CTA is a sticky footer OUTSIDE the scrollable body, so it needs no
    // ensureVisible regardless of how far the body is scrolled.
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await settleResults(tester);
  }

  /// Asserts every price bound the filter set carries reached [map] identically.
  void expectPriceBounds(
    Map<String, dynamic> map,
    SearchFilters filters,
    String endpoint,
  ) {
    expect(
      filters.minPrice != null || filters.maxPrice != null,
      isTrue,
      reason:
          'the slider drag must produce at least one finite bound, or the '
          'simultaneity assertion has nothing to check and passes vacuously',
    );
    if (filters.minPrice != null) {
      expect(
        map['minPrice'],
        filters.minPrice.toString(),
        reason:
            'the price floor must reach $endpoint as `minPrice` on the SAME '
            'request as the query — a bound silently dropped by a query change '
            'is the exact defect class this file exists to catch',
      );
    }
    if (filters.maxPrice != null) {
      expect(
        map['maxPrice'],
        filters.maxPrice.toString(),
        reason: 'the price ceiling must reach $endpoint on the SAME request',
      );
    }
  }

  /// The four-facet simultaneity assertion for one endpoint's captured query
  /// map. Everything is pulled from ONE map, so this proves the facets travelled
  /// TOGETHER rather than each having reached the wire at some point.
  void expectAllFacets(
    Map<String, dynamic>? map,
    SearchFilters filters, {
    required String endpoint,
    required String term,
  }) {
    expect(
      map,
      isNotNull,
      reason: 'the push must fire at least one $endpoint GET',
    );
    expect(
      map!['q'],
      term,
      reason:
          'the typed Cyrillic term must reach $endpoint as `q` on the SAME '
          'request that carries the other filters',
    );
    expect(
      map['location.cityId'],
      'city-kyiv',
      reason:
          'the picked city must reach $endpoint as a FLAT `location.cityId` on '
          'the SAME request as the query',
    );
    expect(
      map['category'],
      isNotNull,
      reason: 'the category must actually be set, not null on both sides',
    );
    expect(
      map['category'],
      filters.categoryKey,
      reason:
          'the selected category must reach $endpoint as the EXACT value the '
          'filter set carries, on the SAME request as the query',
    );
    expectPriceBounds(map, filters, endpoint);
  }

  testWidgets(
    'a Cyrillic term reaches BOTH endpoints together with city, category and '
    'price',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      // Real-async app boot: FakeBackend socket + secure storage + router
      // redirect, with no single settle condition to key a pump-until off.
      // fixed-wait-ok: real-async boot; no single pump-until condition exists.
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      // The shell-branch switch fans out to the real locality +
      // approved-category fetches before Пошук becomes interactive.
      // fixed-wait-ok: multi-endpoint fan-out precedes an interactive screen.
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      await assembleAndPush(tester, term: 'манікюр');

      expect(
        find.byKey(const Key('client-search-results')),
        findsOneWidget,
        reason: 'the CTA must push the results screen with the filter set',
      );

      final SearchFilters filters = receivedFilters(tester);

      expectAllFacets(
        fb.lastSearchMastersQueryMap,
        filters,
        endpoint: '/search/masters',
        term: 'манікюр',
      );
      // /search/salons is a SEPARATE call the repository fires independently —
      // a distinct regression surface, not a duplicate of the block above.
      expectAllFacets(
        fb.lastSearchSalonsQueryMap,
        filters,
        endpoint: '/search/salons',
        term: 'манікюр',
      );

      expect(
        fb.getMasterCalls,
        0,
        reason:
            'the CLIENT search journey must not touch GET /masters/me '
            '(403 decoupling regression)',
      );
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'a word without a hit: «Очистити пошук» shows results with the same filters',
    (tester) async {
      // One master that only the word «манікюр» (or no word) finds; its city,
      // category and price pass the filters below.
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedSearchCatalog(
          masters: <Map<String, dynamic>>[
            <String, dynamic>{
              'masterId': 'master-aaa',
              'firstName': 'Марія',
              'lastName': 'Іванюк',
              'minEffectivePrice': seededMasterPrice,
              '_text': 'манікюр',
              '_cityId': 'city-kyiv',
              '_category': 'NAILS',
            },
          ],
          salons: <Map<String, dynamic>>[],
        );
      await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      // fixed-wait-ok: real-async boot; no single pump-until condition exists.
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      // fixed-wait-ok: multi-endpoint fan-out precedes an interactive screen.
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await assembleAndPush(tester, term: 'абвгд');
      final SearchFilters filters = receivedFilters(tester);
      expect(
        find.text(
          lookupAppLocalizations(const Locale('uk')).searchResultsEmptyQuery,
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('results_empty_action')));
      await settleResults(tester);

      expect(find.byKey(const Key('results_empty')), findsNothing);
      expect(find.byKey(const Key('master_card_master-aaa')), findsOne);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const Key('search_query_field')),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        isEmpty,
      );
      for (final Map<String, dynamic>? sent in <Map<String, dynamic>?>[
        fb.lastSearchMastersQueryMap,
        fb.lastSearchSalonsQueryMap,
      ]) {
        expect(sent!['q'], isNull);
        expect(sent['location.cityId'], 'city-kyiv');
        expect(sent['category'], filters.categoryKey);
        expectPriceBounds(sent, filters, 'search');
      }
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
