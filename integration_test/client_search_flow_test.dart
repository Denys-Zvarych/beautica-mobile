// Phase 13.3 — E2E: CLIENT Пошук (Search) filter → results-handoff journey.
//
// WHY THIS FILE EXISTS
// --------------------
// The widget tier (test/features/discovery/presentation/search_filters_screen_test.dart)
// proves ClientSearchScreen in isolation, and the controller tier proves the
// SearchFilters state machine. Neither exercises the REAL journey: a CLIENT
// logging in, tapping the elevated center «Пошук» nav disc to reach the real
// ClientSearchScreen branch, picking a city through the REAL settlement
// autocomplete (phase 346's replacement for the retired Область → Місто
// cascade), selecting a category in the Variant A rail (which reveals the
// second-level service-chip drawer), dragging the price slider, and tapping
// «Показати майстрів» to push /search/results with the assembled SearchFilters
// in `extra`.
//
// VARIANT A («Рейка + послуги») COVERAGE: the rail tile reveals a service-chip
// drawer sourced from the REAL async categoryServiceOptionsProvider →
// CategoryServiceRepository → `GET /api/v1/service-types?categoryName=NAILS`
// (served by the fake backend). The fake's NAILS slice is a single
// PlatformServiceTypeResponse { slug: CLASSIC_MANICURE, nameUk: «Класичний
// манікюр» }, so the drawer renders one keyed chip whose key is
// `search_service_chip_CLASSIC_MANICURE` (chip key = `option.key` = slug). This
// exercises the real repository→provider→drawer path end to end. The selected
// service set is still INERT (SearchFilters has no service-key field — future
// wiring), so the E2E asserts what is rendered/carried and does NOT assert a
// service key on the filters.
//
// This boots the REAL app via AppHarness (FakeBackend socket, FakeSecureStorage,
// fixed clock, overflow guard) and drives the whole flow against the fake
// backend's seeded taxonomy:
//   • GET /service-categories/approved → NAILS («Нігті») + BROWS («Брови»)
//   • GET /api/v1/settlements → «Київ» (city-kyiv, no districts)
//
// KEY POLICY: navigation taps are key-based (client-nav-search-center,
// search_service_type_NAILS, search_show_masters_cta, settlement_option_*).
// Raw find.text(...) is used only for content assertions (city/category names
// are backend data). See integration_test/support/app_harness.dart.

import 'dart:convert';

import 'package:beautica_mobile/core/icons/category_icon_store.dart';
import 'package:beautica_mobile/core/icons/category_icons.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart'
    show MediaHttpClient;
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/services/presentation/category_icon_urls_provider.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/services_sheet.dart';
import 'package:beautica_mobile/features/shell/presentation/client_shell.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/slider_geometry.dart';
import 'support/app_harness.dart';
import 'support/e2e_boot_policy.dart' show E2eHarnessApp;

/// Phase 348 — `/users/me` carries `citySettlementType` (backend Phase 330),
/// so the saved Kyiv prefill is composed like a picked row: «м. Київ» (Kyiv's
/// region is the city itself — no oblast segment).
late AppLocalizations _uk;
String _savedKyivLabel() => '${_uk.settlementCityPrefix} Київ';

void main() {
  setUpAll(() async {
    _uk = await AppLocalizations.delegate.load(const Locale('uk'));
  });
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  /// Reads the SearchFilters the results screen received via `extra`.
  SearchFilters? receivedFilters(WidgetTester tester) {
    final SearchResultsScreen results = tester.widget<SearchResultsScreen>(
      find.byType(SearchResultsScreen),
    );
    return results.initialFilters;
  }

  /// Scrolls the Пошук filters screen's outer (vertical) [ListView] until
  /// [key] is inflated AND visible.
  ///
  /// Delegates to the shared [AppHarness.scrollFilterFieldIntoView] — see its
  /// doc comment for why the jump-to-0-then-drag recipe is needed on this
  /// screen. Kept as a thin local alias so every call site below reads
  /// unqualified, matching the rest of this file's style.
  Future<void> scrollFilterFieldIntoView(WidgetTester tester, Key key) =>
      AppHarness.scrollFilterFieldIntoView(tester, key);

  /// Picks «Київ» through the REAL settlement autocomplete — phase 346's
  /// replacement for the retired Область → Місто cascade. The discovery
  /// filters screen's field keeps the retired city row's key
  /// (`search_city_value`), so this still resolves to the locality control.
  /// The seeded «Київ» has no districts, so the District row stays absent and
  /// the (optional) district step is correctly skipped.
  ///
  /// Defensively scrolls the field into view before tapping it: a caller that
  /// already scrolled down to the category/price sections (below the fold)
  /// would otherwise find it un-inflated. When it is already visible (the
  /// common case — nothing has scrolled yet) this is a cheap no-op.
  Future<void> pickCity(WidgetTester tester) async {
    await scrollFilterFieldIntoView(tester, const Key('search_city_value'));
    await AppHarness.pickSettlement(
      tester,
      'city-kyiv',
      fieldKey: const Key('search_city_value'),
    );
  }

  /// Boots as a CLIENT, opens Пошук and submits with no filters (browse all),
  /// returning once page 0 of the results list is on screen.
  Future<({FakeBackend fb, GoRouter router})> openBrowseAllResults(
    WidgetTester tester,
  ) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);

    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // ── Reach the search screen + submit with no filters (browse all) ───────
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
    // (FakeBackend's masters fixture always leaves a page pending on first
    // load, so the trailing indeterminate spinner never lets pumpAndSettle
    // observe quiescence).
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('results_list')),
    );
    return (fb: fb, router: router);
  }

  testWidgets(
    'CLIENT taps the search disc, picks a city + service type + price, and '
    '«Показати майстрів» pushes /search/results carrying the filters',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      // ── Log in as CLIENT → land on the client shell at /home ──────────────
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(find.byType(ClientShell), findsOneWidget);

      // ── Tap the elevated center «Пошук» disc → real ClientSearchScreen ────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      AppHarness.expectLocation(router, RouteNames.clientSearch);
      expect(
        find.byKey(const Key('client-branch-search')),
        findsOneWidget,
        reason: 'the search disc must mount the real ClientSearchScreen branch',
      );
      // All five filter sections are present (Variant A — category RAIL).
      expect(find.byKey(const Key('search_query_field')), findsOneWidget);
      expect(find.byKey(const Key('search_city_value')), findsOneWidget);
      // `_CategorySection` sits below the fold at the flutter-tester's short,
      // wide Size(800, 600) — scroll it into view before asserting anything
      // inside it (see [scrollFilterFieldIntoView]'s doc comment).
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_category_rail'),
      );
      expect(find.byKey(const Key('search_category_rail')), findsOneWidget);
      // The rail now renders EVERY approved category (no `take(6)` cap) and the
      // «Всі категорії» more-tile + its sheet are DELETED — so it is absent.
      expect(
        find.byKey(const Key('search_all_categories_tile')),
        findsNothing,
        reason: 'the «Всі категорії» more-tile was removed from the rail',
      );
      // Both seeded categories render real, tappable tiles (NAILS «Нігті» +
      // BROWS «Брови»). At least one real tile being present (and tapped below)
      // proves the rail is populated, not a single more-tile.
      expect(
        find.byKey(const Key('search_service_type_NAILS')),
        findsOneWidget,
        reason: 'every approved category renders a real, tappable rail tile',
      );
      // Пошук no longer passes onBurger to the shared ClientTopBar → no burger.
      // The bell stays; the burger key the screen used to pass is gone.
      expect(find.byKey(const Key('search_bell_button')), findsOneWidget);
      expect(
        find.byKey(const Key('btn-menu-search')),
        findsNothing,
        reason: 'the search top bar omits the burger (redundant settings hub)',
      );
      // `_PriceSection` sits further below the fold than the category rail —
      // scroll again before asserting on it.
      await scrollFilterFieldIntoView(tester, const Key('search_price_slider'));
      expect(find.byKey(const Key('search_price_slider')), findsOneWidget);
      // The sticky CTA is OUTSIDE the scrollable body (a fixed footer pinned by
      // the screen's own Column — see search_filters_screen.dart), so it is
      // always mounted and visible regardless of the ListView's scroll offset.
      expect(find.byKey(const Key('search_show_masters_cta')), findsOneWidget);

      // ── Pick a city through the REAL settlement autocomplete ───────────────
      await pickCity(tester);

      // The settlement field now shows the chosen city's composed label — a
      // CITY takes «м.», and Kyiv (its own region) takes no «обл.».
      // `search_city_value` resolves to the field's GestureDetector, not a
      // Text — the display text is a keyless descendant.
      final Text cityValue = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('search_city_value')),
          matching: find.byType(Text),
        ),
      );
      expect(cityValue.data, 'м. Київ');

      // ── Select a category in the rail (NAILS) → reveals the services row ───
      // pickCity's scroll left the viewport on the locality block — scroll
      // back down to the rail before tapping it.
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_service_type_NAILS'),
      );
      await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
      await tester.pumpAndSettle();

      // Second level: the services row opens the sheet with the NAILS family
      // fetched from the fake backend's GET /service-types?categoryName=NAILS
      // slice (slug CLASSIC_MANICURE).
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_services_value'),
      );
      await tester.tap(find.byKey(const Key('search_services_value')));
      await tester.pumpAndSettle();
      expect(
        find.byType(ServicesSheet),
        findsOneWidget,
        reason: 'the services row must open the list of the category',
      );
      expect(
        find.byKey(const Key('search_service_chip_CLASSIC_MANICURE')),
        findsOneWidget,
        reason:
            'the NAILS service-types endpoint slice renders a keyed chip '
            '(key = slug CLASSIC_MANICURE)',
      );
      await tester.tap(
        find.byKey(const Key('search_service_chip_CLASSIC_MANICURE')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('services_sheet_done')));
      await tester.pumpAndSettle();

      // ── Drag the price slider down from the «будь-яка» ceiling ────────────
      await scrollFilterFieldIntoView(tester, const Key('search_price_slider'));
      // TWO independent facts govern this drag; both matter.
      //
      // (1) WHICH thumb moves. A `RangeSlider` starts with BOTH thumbs at the
      //     extremes (min at 0, max at the ceiling), so a drag started at the
      //     WIDGET's geometric CENTER is exactly equidistant from either thumb
      //     — an ambiguous tie that can grab the MIN thumb instead of the
      //     intended MAX one. Starting near the RIGHT edge, unambiguously
      //     inside the max thumb's hit region, resolves that.
      //
      // (2) WHERE it lands. This is what a fixed `Offset(-160, 0)` got wrong.
      //     `_RenderRangeSlider._handleDragUpdate` derives the new value from
      //     the ABSOLUTE final pointer x
      //     (`_getValueFromGlobalPosition(details.globalPosition)`) — NOT from
      //     the accumulated delta. So the drag distance carries no meaning at
      //     all; only the x-coordinate the pointer ends on does. A relative
      //     `-160` therefore landed on whatever value that absolute x mapped
      //     to (measured: 15500), not "160px worth of price lower".
      //
      // So: compute the target x from the value we want. The track is inset
      // from the widget rect by the `RoundSliderOverlayShape` radius on each
      // side, and `kSearchPriceDivisions` (40) quantises the ceiling into
      // 500-₴ steps, so a multiple of 500 snaps exactly.
      // [kSliderOverlayInset] is SHARED with the widget-tier pin in
      // `test/features/discovery/presentation/search_filters_price_slider_drag_test.dart`
      // via `test/helpers/slider_geometry.dart` — it used to be a second
      // hand-copied `24` here, kept honest only by a comment. If the slider
      // geometry ever drifts, that widget pin goes red first and names itself;
      // do not re-inline the literal.
      const double targetMax = 3000; // multiple of 500 → snaps exactly
      final Rect sliderRect = tester.getRect(
        find.byKey(const Key('search_price_slider')),
      );
      final double trackLeft = sliderRect.left + kSliderOverlayInset;
      final double trackWidth = sliderRect.width - 2 * kSliderOverlayInset;
      final Offset dragStart = Offset(
        sliderRect.right - 16,
        sliderRect.center.dy,
      );
      final double targetX =
          trackLeft + (targetMax / kSearchPriceCeiling) * trackWidth;
      await tester.dragFrom(dragStart, Offset(targetX - dragStart.dx, 0));
      await tester.pumpAndSettle();

      // ── Tap «Показати майстрів» → push /search/results ────────────────────
      // NOT `pumpAndSettle()`: FakeBackend's /search/masters fixture seeds
      // `totalPages: 2`, so the results screen mounts a trailing INDETERMINATE
      // `_LoadMoreSpinner` the instant page 0 loads — its repeating
      // AnimationController keeps a frame perpetually scheduled, so
      // `pumpAndSettle` would never observe quiescence. Pump-until-found
      // instead (see [AppHarness.pumpUntilFound]).
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );

      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(
        find.byKey(const Key('client-search-results')),
        findsOneWidget,
        reason: 'the CTA must push the results screen onto the search branch',
      );

      // ── Assert the placeholder received the assembled filter set ──────────
      final SearchFilters? filters = receivedFilters(tester);
      expect(filters, isNotNull, reason: 'filters must be forwarded via extra');
      expect(
        filters!.cityId,
        'city-kyiv',
        reason: 'the picked city id must be carried to the results screen',
      );
      expect(
        filters.categoryKey,
        'NAILS',
        reason: 'the selected service-type slug must be carried',
      );
      expect(
        filters.maxPrice,
        isNotNull,
        reason: 'a dragged-down slider must carry a finite max price',
      );
      // The computed drag lands the max thumb on an exact division boundary.
      expect(filters.maxPrice, targetMax);

      // ── Regression (Step 2.7 Rule 3b) — CLIENT 403 decoupling ─────────────
      // A CLIENT walking the entire search journey must NEVER hit the
      // master-only `GET /api/v1/masters/me`. The buggy
      // approvedCategoriesProvider → serviceRepositoryProvider →
      // masterProfileProvider chain would have called it (and against the real
      // backend it 403s, then Riverpod retries ~4×). The fake backend counts
      // every hit on that route, so a zero count proves the public
      // listApproved() sourcing kept the master profile out of the path.
      expect(
        fb.getMasterCalls,
        0,
        reason:
            'the CLIENT search journey must not touch GET /masters/me '
            '(403 decoupling regression)',
      );
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Settlement autocomplete — E2E: picking «Київ» (no districts) scopes the
  // wire to location.cityId; leaving the field UNSET is a legitimate
  // nationwide search that still reaches the wire.
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // Phase 346 retired the three-field gated funnel («Область» → «Місто» →
  // «Район») this test used to pin end to end — a Region-without-a-City
  // half-state, and the CTA-disabling gate built around it, no longer exist:
  // `search_filters_screen.dart`'s CTA is disabled ONLY by `queryTooShort`
  // now, never by locality. The widget tier
  // (`search_filters_screen_test.dart:1272`, "NO location at all (cityId
  // null) → CTA stays enabled") already pins that CTA-enablement contract in
  // isolation. What the widget tier CANNOT prove — because it mocks the
  // repository — is that an UNSET settlement actually reaches the real wire
  // with no `location.cityId` param at all (rather than, say, an empty
  // string), and that a PICKED settlement still scopes correctly through the
  // real settlement autocomplete + the live SearchResultsNotifier →
  // HttpSearchRepository. This flow proves both halves against the real
  // (fake) backend.
  //
  // DELETIONS (mobile-qa, phase 346 conversion) — every assertion below is
  // NEW or rewritten, not carried over, because the retired concepts have no
  // replacement:
  //   • "tapping City before Region opens no picker" — there is only one
  //     field now; it is never gated on anything.
  //   • "region-only disables the CTA" — a region without a city is not a
  //     reachable state anymore (there is no region step), and an UNSET
  //     settlement is now a valid, ENABLED nationwide search by design (see
  //     the widget-tier pin cited above) — the opposite of the retired
  //     contract, not a variant of it.
  //
  // Step 2.7 Rule 3b: the real picker sheet + navigation + provider→repository
  // + the exact `location.cityId` (present-or-absent) query contract — the
  // widget tier cannot prove this composes end to end against the real
  // backend.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT search with NO settlement picked reaches the wire with no '
    'location.cityId (nationwide); picking «Київ» scopes to it instead',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // ── Reach the search screen ─────────────────────────────────────────────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      NeumorphicButton ctaButton() => tester.widget<NeumorphicButton>(
        find.byKey(const Key('search_show_masters_cta')),
      );
      expect(
        ctaButton().onPressed,
        isNotNull,
        reason:
            'phase 346: an UNSET settlement no longer disables the CTA — '
            'nationwide search is a legitimate first-class scope now',
      );

      // ── Submit with NO settlement picked → nationwide, no location.cityId ───
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );
      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(fb.lastSearchMastersCityId, isNull);
      expect(fb.lastSearchSalonsCityId, isNull);

      // ── Back to Пошук, pick «Київ», submit again → scopes to location.cityId ─
      router.pop();
      await tester.pumpAndSettle();
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      await pickCity(tester);
      final Text cityValue = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('search_city_value')),
          matching: find.byType(Text),
        ),
      );
      expect(cityValue.data, 'м. Київ');

      // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
      // (FakeBackend's masters fixture always leaves a page pending on first
      // load, so the trailing indeterminate spinner never lets pumpAndSettle
      // observe quiescence).
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_show_masters_cta'),
      );
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );

      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);

      // The settlement pick reached the wire as location.cityId on BOTH
      // endpoints; with no district picked, location.districtId is OMITTED
      // (district-optional) — null, not empty.
      expect(fb.lastSearchMastersCityId, 'city-kyiv');
      expect(fb.lastSearchSalonsCityId, 'city-kyiv');
      expect(
        fb.lastSearchMastersDistrictId,
        isNull,
        reason: 'a city with no districts skips the optional district step',
      );
      expect(fb.lastSearchSalonsDistrictId, isNull);

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 13.4 — E2E: results render REAL cards → favorite POST → loadMore.
  //
  // The first flow stops at the /search/results handoff. THIS flow continues
  // into the live results screen: with /search/masters + /search/salons now
  // wired in the fake backend, the family-keyed SearchResultsNotifier fires
  // BOTH endpoints, merges (masters-first), and renders real cards. Then it taps
  // the master heart (drives the optimistic toggle → POST /favorites) and
  // scrolls to fetch page 1 (loadMore → second master appended).
  //
  // Step 2.7 Rule 3b: this is the real user journey (screen + navigation +
  // provider→repository + API contract + favorites write) the widget tier
  // cannot prove end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets('CLIENT search results render real cards, tapping a heart POSTs a '
      'favorite, and scrolling appends page 2', (tester) async {
    final (:fb, :router) = await openBrowseAllResults(tester);

    AppHarness.expectNestedPushLocation(router, RouteNames.clientSearchResults);
    expect(find.byKey(const Key('client-search-results')), findsOneWidget);

    // ── Page 0 fetched BOTH endpoints and rendered the merged cards ─────────
    expect(find.byKey(const Key('results_list')), findsOneWidget);
    expect(
      fb.searchMastersCalls,
      greaterThanOrEqualTo(1),
      reason: 'the results screen must query /search/masters',
    );
    expect(
      fb.searchSalonsCalls,
      greaterThanOrEqualTo(1),
      reason: 'the results screen must query /search/salons',
    );
    // The seeded page-0 master + salon both rendered (key = backend id).
    expect(find.byKey(const Key('favorite_master_master-aaa')), findsOneWidget);
    // D14: the salon has no reviews, so it sorts after the loaded master while
    // masters still have a page — it is held back until page 1 arrives (the
    // screen asks for it by itself, the first page does not fill the view).
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('favorite_salon_salon-xyz')),
    );
    expect(fb.lastSearchMastersPage, 1);
    expect(find.byKey(const Key('favorite_salon_salon-xyz')), findsOneWidget);
    // Master price. `master-aaa` seeds a floor (450) and NO ceiling, so the
    // card takes MasterResultCard._priceLabel's `hi == null` branch and renders
    // the EXACT price — «450 ₴», with NO «від» prefix (b550428 dropped the
    // prefix for a fixed master price). The SALON card still prefixes an
    // open-ended floor via `searchPriceFrom`, which is why the two cards read
    // differently — that asymmetry is intentional, not a gap.
    //
    // This string is CLIENT-rendered from l10n (`searchResultPriceExact`), NOT
    // a raw backend `priceDisplay` — it always carries the mobile client's own
    // current currency glyph («₴»), independent of the backend's formatting.
    // Resolved off the PUMPED TREE rather than hard-coded: this flow runs only
    // on CI's emulator job, so a literal that drifts from the ARB can rot
    // unnoticed for weeks (it did — the old «від 450 ₴» literal outlived the
    // b550428 render change by a long way).
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(SearchResultsScreen)),
    );
    expect(find.text(l10n.searchResultPriceExact(450)), findsOneWidget);

    // ── Tap the master heart → optimistic flip → POST /favorites ────────────
    expect(fb.addFavoriteCalls, 0);
    // `pumpUntilFound(results_list)` returns when the DATA lands, which is
    // unrelated to the route transition: /search/results is a plain
    // MaterialPage (app_router.dart:441) and the app pins
    // CupertinoPageTransitionsBuilder for every platform (app_theme.dart:37),
    // so the page slides in from the right over 500 ms. Mid-slide the heart is
    // in the TREE (findsOneWidget passes) but its global centre can sit past
    // the right edge of the 800x600 flutter-tester view — measured at x=898.6
    // on a red run, vs. a resting 746.0 with only 54 px of spare room. tap()
    // then hits NOTHING, onTap never runs, and the wait below can never
    // succeed. Gate on the widget being genuinely hit-testable.
    final Finder heart = find.byKey(const Key('favorite_master_master-aaa'));
    await AppHarness.pumpUntilFound(tester, heart.hitTestable());
    await tester.tap(heart);
    // Not `pumpAndSettle()` — page 0 already left the trailing indeterminate
    // spinner mounted (masterHasMore is still true; only the loadMore below
    // clears it), so pumpAndSettle still can't observe quiescence here. Wait
    // on the POST itself landing instead (see [AppHarness.pumpUntilCondition]).
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.addFavoriteCalls >= 1,
      description: 'POST /favorites to land',
    );

    expect(
      fb.addFavoriteCalls,
      1,
      reason: 'tapping an empty heart must POST exactly one favorite',
    );
    expect(fb.lastAddFavoriteBody?['targetType'], 'MASTER');
    expect(fb.lastAddFavoriteBody?['targetId'], 'master-aaa');

    // ── Scroll to the end → loadMore fetches page 1 (second master) ─────────
    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('results_list')),
        matching: find.byType(Scrollable),
      ),
    );
    // Page 0 (1 master + 1 salon + trailing spinner) can undershoot a tall
    // viewport, so `maxScrollExtent == pixels == 0` and a bare
    // `jumpTo(maxScrollExtent)` is a no-op (no listener notification) —
    // `_onScroll` would never call `loadMore()`. Force a real pixel delta
    // first (same idiom as salon_booking_flow_test.dart); pixels 1 >= max 0 -
    // threshold, so `_onScroll` fires.
    scrollable.position.jumpTo(scrollable.position.pixels + 1);
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    // loadMore fires and fetches the last masters page. Wait on the request
    // itself, not pumpAndSettle: the trailing spinner / pending page can keep
    // the tree from ever settling.
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.lastSearchMastersPage == 1,
      description: 'loadMore to request masters page 1',
    );

    expect(
      fb.lastSearchMastersPage,
      1,
      reason: 'scrolling to the end must request the next masters page',
    );
    // The second page's master row is now in the model; jump again to surface
    // the lazily-built card and assert it rendered.
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('favorite_master_master-bbb')),
    );
    expect(find.byKey(const Key('favorite_master_master-bbb')), findsOneWidget);

    // The CLIENT results journey still never touched GET /masters/me.
    expect(fb.getMasterCalls, 0);
  }, timeout: const Timeout(Duration(seconds: 90)));

  // Regression guard for the device-only hang: on a tall viewport page 0 does
  // not fill the screen (maxScrollExtent == 0), so no scroll can ever fire
  // `_onScroll`. The screen's post-page fill check must request page 2 on its
  // own — this test deliberately never scrolls.
  testWidgets('CLIENT results page 0 shorter than a tall viewport still '
      'auto-loads page 2 without any scroll', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final (:fb, router: _) = await openBrowseAllResults(tester);

    final ScrollableState scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('results_list')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(
      scrollable.position.maxScrollExtent,
      0,
      reason: 'precondition: page 0 must not fill the tall viewport',
    );

    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.lastSearchMastersPage == 1,
      description: 'the fill check to request masters page 1 unprompted',
    );
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('favorite_master_master-bbb')),
    );
    expect(find.byKey(const Key('favorite_master_master-bbb')), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ──────────────────────────────────────────────────────────────────────────
  // mobile-security MEDIUM (heart tap-target) — E2E: the 48×48 heart overlay
  // and the card's own navigate-on-tap gesture do not steal each other's taps.
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The fix moved `FavoriteHeartButton` OUT of each result card's `Row` and
  // into a `Stack` overlay (`FavoriteHeartOverlay`) that paints LAST, so it
  // wins hit-tests inside its own 48×48 box and the card body wins everywhere
  // else. Both halves of that are behaviour a `Stack` can silently break: a
  // z-order slip makes the heart untappable, and an over-expanded box makes
  // the card untappable.
  //
  // The widget tier now pins the geometry precisely
  // (`test/features/discovery/presentation/widgets/{master,salon}_result_card_
  // favorite_heart_tap_target_test.dart`), but it pumps ONE card in isolation.
  // It cannot prove the same holds in the real screen — inside
  // `SearchResultsScreen`'s scrolling `ListView.separated`, on a card built
  // from a live `/search/masters` payload, with the real `favoriteToggle` →
  // `FavoriteRepository` → `POST /favorites` chain and the real go_router
  // push behind the card body. Step 2.7 Rule 3b: a screen + navigation +
  // provider→repository + API-contract change needs a fake-backed flow.
  //
  // `public_master_profile_flow_test.dart` reaches that profile by
  // `router.push(...)` directly (its own comment says driving real cards was
  // "non-deterministic"), so until now NO flow proved a real card TAP opens
  // the profile at all. This one does — and proves the heart does not hijack
  // it.
  //
  // MUTATION PROOF (run 2026-08-11; overlay restored byte-for-byte after,
  // 12/12 green again): inverting `FavoriteHeartOverlay.build()`'s `Stack`
  // z-order — painting the heart FIRST and `body` LAST, so the card's own
  // `GestureDetector` covers the heart — took this flow RED at half one
  // (`AppHarness.pumpUntilFound timed out after 0:00:10 waiting for … POST
  // /favorites to land`), i.e. the heart became untappable in the real
  // screen. The pre-existing "results render real cards" flow above went RED
  // with it. Green run: `+12`, mutated run: `+10 -2`. The two widget-tier
  // files' geometry pins do NOT catch this — the box measures 48×48 in both
  // trees; only a real hit test through the composed screen does.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets('CLIENT tapping the heart on a result card favourites WITHOUT '
      'navigating, and tapping the card body still opens the master profile', (
    tester,
  ) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);

    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // ── Reach the live results screen (browse-all, no filters) ──────────────
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    // Not `pumpAndSettle()` — FakeBackend seeds `totalPages: 2`, so the
    // trailing indeterminate `_LoadMoreSpinner` never lets the tree quiesce
    // (see [AppHarness.pumpUntilFound]).
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('results_list')),
    );
    AppHarness.expectNestedPushLocation(router, RouteNames.clientSearchResults);

    // ── HALF ONE — the heart favourites and does NOT navigate ──────────────
    expect(fb.addFavoriteCalls, 0);
    // Gate on hit-testability, not mere presence: /search/results rides in on
    // a 500 ms Cupertino slide, and mid-slide the heart's centre can sit past
    // the right edge of the 800x600 flutter-tester view — `tap()` would then
    // hit nothing and the wait below could never succeed.
    final Finder heart = find.byKey(const Key('favorite_master_master-aaa'));
    await AppHarness.pumpUntilFound(tester, heart.hitTestable());
    await tester.tap(heart);
    await AppHarness.pumpUntilCondition(
      tester,
      () => fb.addFavoriteCalls >= 1,
      description: 'POST /favorites to land',
    );

    expect(
      fb.addFavoriteCalls,
      1,
      reason: 'the heart must reach the favourites API exactly once',
    );
    expect(fb.lastAddFavoriteBody?['targetType'], 'MASTER');
    expect(fb.lastAddFavoriteBody?['targetId'], 'master-aaa');

    // …and the CARD's own gesture must NOT have fired underneath it. This is
    // the half a z-order/hit-test regression breaks: the overlay paints last
    // precisely so the card's `GestureDetector` never sees a tap inside the
    // heart's box.
    expect(
      find.byKey(const Key('public-master-profile-name')),
      findsNothing,
      reason: 'favouriting must not also open the public master profile',
    );
    expect(
      find.byKey(const Key('client-search-results')),
      findsOneWidget,
      reason: 'the client must still be standing on the results screen',
    );
    AppHarness.expectNestedPushLocation(router, RouteNames.clientSearchResults);
    expect(
      fb.getPublicMasterCalls,
      0,
      reason:
          'no profile fetch may have fired — the strongest evidence the card '
          'gesture stayed silent, independent of what is currently rendered',
    );

    // ── HALF TWO — the card BODY still navigates ───────────────────────────
    // The name `Text` is inside the `Expanded` column, far outside the
    // heart's 48×48 box (which sits 4dp in from the card's trailing edge).
    // The card is now the ONLY thing between this tap and the profile: a
    // regression that over-expands the heart's box, or that drops the card's
    // gesture while wiring the overlay, strands the user here.
    final Finder cardName = find.byKey(const Key('master_card_name')).first;
    await AppHarness.pumpUntilFound(tester, cardName.hitTestable());
    await tester.tap(cardName);
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('public-master-profile-name')),
    );

    AppHarness.expectNestedPushLocation(
      router,
      RouteNames.masterPublicProfile('master-aaa'),
    );
    expect(
      fb.getPublicMasterCalls,
      greaterThanOrEqualTo(1),
      reason:
          'the card tap must resolve the profile via public GET /masters/{id}',
    );
    expect(fb.lastGetPublicMasterId, 'master-aaa');
    // The body tap must NOT have also toggled the favourite (the mirror
    // hijack: a card gesture swallowing taps meant for the heart would show
    // up as an extra POST here, and an overlay that leaked its own gesture
    // across the card would show up as a second one).
    expect(
      fb.addFavoriteCalls,
      1,
      reason: 'tapping the card body must not fire the favourite again',
    );

    expect(fb.getMasterCalls, 0);
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 19.x — E2E: free-text query + sort selection reach the wire.
  //
  // Types a name/service query on the Пошук screen, submits to the results
  // screen, opens the sort sheet, and picks «Спочатку дешевші» (PRICE_ASC). The
  // fake backend captures the `q` + `sort` carried on the most recent
  // /search/masters AND /search/salons request, proving Items 2 + 5 reach the
  // wire end to end (controller → SearchFilters → repository → request DTO).
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT query + sort selection reach BOTH search endpoints',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // ── Reach the search screen, type a query, submit ───────────────────────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await tester.enterText(
        find.byKey(const Key('search_query_field')),
        'Манікюр',
      );
      await tester.pumpAndSettle();

      // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
      // (FakeBackend's masters fixture always leaves a page pending on first
      // load, so the trailing indeterminate spinner never lets pumpAndSettle
      // observe quiescence).
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );

      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);

      // Item 2 — the free-text query reached the wire on both endpoints with the
      // default ordering applied.
      expect(fb.lastSearchMastersQuery, 'Манікюр');
      expect(fb.lastSearchSalonsQuery, 'Манікюр');
      expect(fb.lastSearchMastersSort, 'RATING_DESC');

      // ── Open the sort sheet, pick «Спочатку дешевші» (PRICE_ASC) ─────────────
      // Same mid-transition hazard as the heart tap above: `pumpUntilFound(
      // results_list)` returns on DATA, not on the 500 ms Cupertino slide that
      // /search/results (a plain MaterialPage) rides in on, so a bare tap here
      // can land off the right edge of the 800x600 view and hit nothing. Gate
      // on the button being genuinely hit-testable — a no-op once the page has
      // finished sliding home.
      final Finder sortBtn = find.byKey(const Key('results_sort_button'));
      await AppHarness.pumpUntilFound(tester, sortBtn.hitTestable());
      await tester.tap(sortBtn);
      // NOT `pumpAndSettle()` — the results screen UNDERNEATH the sheet still
      // has `data.hasMore` true (FakeBackend seeds `totalPages: 2`), so its
      // trailing `_LoadMoreSpinner` keeps an indeterminate
      // `CircularProgressIndicator` (no `value:` → `repeat()`ing controller)
      // mounted for the whole sheet-open animation. Quiescence is therefore
      // never reached and this settle hangs until the test's own timeout fires
      // mid-pump — which trips `!_expectingFrame` in
      // `LiveTestWidgetsFlutterBinding.postTest` and kills every LATER test in
      // the file with `!inTest`. Wait for the sheet's option row instead.
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(Key('sort_option_${SearchSort.priceAsc.name}')),
      );
      await tester.tap(
        find.byKey(Key('sort_option_${SearchSort.priceAsc.name}')),
      );
      // Re-keys the results notifier to a fresh family member (fresh page 0) —
      // same trailing-spinner hazard as the initial submit above, so a bounded
      // pump-until is needed rather than a raw `pumpAndSettle()`. Wait on
      // the wire-captured sort value actually flipping (the list/spinner Finder
      // stays non-empty across the re-key, so it cannot serve as the "did the
      // new page land" signal the way it does right after the first submit).
      await AppHarness.pumpUntilCondition(
        tester,
        () => fb.lastSearchMastersSort == 'PRICE_ASC',
        description: 'the re-keyed search to carry sort=PRICE_ASC',
      );

      // Item 5 — the new ordering re-queried both endpoints; the query persists.
      expect(fb.lastSearchMastersSort, 'PRICE_ASC');
      expect(fb.lastSearchSalonsSort, 'PRICE_ASC');
      expect(fb.lastSearchMastersQuery, 'Манікюр');

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 13.x — E2E REGRESSION: a picked city must SCOPE the search (the
  // all-regions wire-format bug).
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The original bug: filtering by city returned masters from ALL regions. The
  // OpenAPI-generated client serialised the whole search DTO as ONE object query
  // param → Dio bracket-nested it (`request[location][cityId]=…`) → Spring's
  // @ModelAttribute binder could not read the bracketed keys → the backend bound
  // an all-null request → an unfiltered all-regions 200. The unit tier
  // (search_repository_test.dart) pins the FLAT wire at the repository seam; THIS
  // flow proves the same end to end: a CLIENT picking «Київ» through the REAL
  // settlement autocomplete and submitting drives the live SearchResultsNotifier →
  // HttpSearchRepository → GET /search/{masters,salons}, and the fake backend
  // captures `location.cityId` as a FLAT key on BOTH endpoints. A reverted
  // object-query encoding would leave that capture null (bracketed keys never
  // bind), failing this flow.
  //
  // Step 2.7 Rule 3b: this is the real user journey (screen + settlement
  // autocomplete + navigation + provider→repository + the exact API query
  // contract) the widget tier cannot prove end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets('CLIENT picks a city → the search scopes to location.cityId on BOTH '
      'endpoints (all-regions wire-format regression)', (tester) async {
    final fb = FakeBackend()..currentRole = UserRole.client;
    final GoRouter router = await AppHarness.boot(tester, fb);

    await AppHarness.loginAs(tester, fb, UserRole.client);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    // ── Reach the search screen ─────────────────────────────────────────────
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientSearch);

    // ── Pick «Київ» through the REAL settlement autocomplete ────────────────
    await pickCity(tester);

    final Text cityValue = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('search_city_value')),
        matching: find.byType(Text),
      ),
    );
    expect(cityValue.data, 'м. Київ');

    // ── Submit → results screen fires BOTH endpoints with the city scope ────
    // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
    // (FakeBackend's masters fixture always leaves a page pending on first
    // load, so the trailing indeterminate spinner never lets pumpAndSettle
    // observe quiescence).
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('results_list')),
    );

    AppHarness.expectNestedPushLocation(router, RouteNames.clientSearchResults);
    expect(find.byKey(const Key('client-search-results')), findsOneWidget);
    expect(fb.searchMastersCalls, greaterThanOrEqualTo(1));
    expect(fb.searchSalonsCalls, greaterThanOrEqualTo(1));

    // ── REGRESSION ASSERTION — the city reached the wire as a FLAT key ──────
    // The fake backend reads `location.cityId` straight off the FLAT query
    // map. A null here means the city scope never bound (the reverted
    // object-query / bracket-nested encoding) → an all-regions result.
    expect(
      fb.lastSearchMastersCityId,
      'city-kyiv',
      reason:
          'the picked city must scope /search/masters via the FLAT '
          'location.cityId key (not a bracket-nested request[...])',
    );
    expect(
      fb.lastSearchSalonsCityId,
      'city-kyiv',
      reason: 'the picked city must scope /search/salons too',
    );
    // No district was picked (the seeded city has none) → omitted, not empty.
    expect(fb.lastSearchMastersDistrictId, isNull);
    expect(fb.lastSearchSalonsDistrictId, isNull);

    expect(fb.getMasterCalls, 0);
  }, timeout: const Timeout(Duration(seconds: 90)));

  // ──────────────────────────────────────────────────────────────────────────
  // Search-page change (items 4, 5, 6, 7) — E2E: a settlement filter scopes
  // the results, the results screen shows the active-filter «(N)» count badge,
  // and the salon card renders its price RANGE + services line + full address.
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The unit + widget tiers pin each piece in isolation (the controller state
  // machine, the salon card's price/services/address rendering, the mapper's
  // addressLine join). This flow proves they compose end to end: a CLIENT
  // picking «Київ» through the REAL settlement autocomplete, submitting, and
  // seeing the results screen render the active-filter «(N)» count badge AND a
  // salon card whose price/services/address all come from the (authenticated)
  // /search/salons response. The seeded salon-xyz now carries street/buildingNo
  // (auth-gated) and serviceNames, so the card's `addressLine` + `servicesLine`
  // are live.
  //
  // Step 2.7 Rule 3b: this is the real user journey (settlement autocomplete +
  // navigation + provider→repository + the rendered result card + count badge)
  // the widget tier cannot prove end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT settlement filter → results show the «(N)» active-filter badge + a '
    'salon card with price range, services line, and full address',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // ── Reach the search screen ─────────────────────────────────────────────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      // ── Pick «Київ» through the REAL settlement autocomplete ────────────────
      await pickCity(tester);

      final Text cityValue = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('search_city_value')),
          matching: find.byType(Text),
        ),
      );
      expect(cityValue.data, 'м. Київ');

      // ── Submit → results screen fires the scoped search ─────────────────────
      // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
      // (FakeBackend's masters fixture always leaves a page pending on first
      // load, so the trailing indeterminate spinner never lets pumpAndSettle
      // observe quiescence).
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );

      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);
      expect(find.byKey(const Key('results_list')), findsOneWidget);

      // ── Item 4 — the city scoped the wire AND the top-bar badge reflects it ─
      expect(fb.lastSearchSalonsCityId, 'city-kyiv');
      // The applied-filters chip ROW was replaced by an SVG funnel filter button
      // plus an active-filter «(N)» count badge.
      //
      // `SearchFilters.activeFilterCount` counts `cityId` / `districtId` as
      // separate facets (`search_filters.dart:213` — pinned by
      // test/features/discovery/domain/search_filters_test.dart). Phase 346
      // retired `oblastId` from the model entirely (`selectSettlement` sets
      // ONLY `cityId`), so picking «Київ» (no district) now sets exactly ONE
      // facet and the badge reads «(1)». It used to read «(2)» when the
      // retired cascade set `oblastId` and `cityId` together — see this test's
      // git history for that value if the count ever needs re-deriving.
      expect(
        find.byKey(const Key('results_filter_button')),
        findsOneWidget,
        reason: 'the results top bar carries the SVG funnel filter button',
      );
      final Finder activeBadge = find.byKey(
        const Key('results_active_filter_count'),
      );
      expect(
        activeBadge,
        findsOneWidget,
        reason: 'a picked locality must surface the «(N)» count badge',
      );
      expect(
        tester.widget<Text>(activeBadge).data,
        '(1)',
        reason: 'a picked settlement (no district) is a single facet → «(1)»',
      );

      // ── The seeded salon card rendered (keyed by backend id) ────────────────
      // D14: the salon has no reviews, so it sorts after the loaded master while
      // masters still have a page — it is held back until page 1 arrives (the
      // screen asks for it by itself, the first page does not fill the view).
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('favorite_salon_salon-xyz')),
      );
      expect(fb.lastSearchMastersPage, 1);
      expect(find.byKey(const Key('favorite_salon_salon-xyz')), findsOneWidget);

      // Item 5 — the salon price RANGE renders (priceMin 300, priceMax 1200).
      // CLIENT-rendered from l10n (`searchResultPriceRange`), NOT a raw backend
      // `priceDisplay` — it always carries the mobile client's own current
      // currency glyph («₴»), independent of the backend's formatting.
      expect(
        find.text('300–1200 ₴'),
        findsOneWidget,
        reason: 'salon-xyz has priceMin<priceMax → a «N–M ₴» range renders',
      );

      // Item 7 — the salon services preview line renders.
      final Finder servicesLine = find.byKey(const Key('salon_card_services'));
      expect(servicesLine, findsOneWidget);
      expect(
        tester.widget<Text>(servicesLine).data,
        'Манікюр · Стрижка',
        reason: 'the salon serviceNames join into the « · » preview line',
      );

      // Item 6 — ONE address line per card (phase 760): «district, city»,
      // then « · » and the auth-gated «street, buildingNo · note» when the
      // server sent one. The salon row has a street, the master row does not.
      // Backend fixture data joined by the mapper / card, no AppLocalizations,
      // so identical under EN.
      expect(
        // i18n-finder-ok: locale-invariant backend data (see comment above)
        find.text('Печерський, Київ · вул. Хрещатик, 12 · 2 поверх'),
        findsOneWidget,
        reason:
            'an authenticated search carries the Bearer token, so the backend '
            'returns street/buildingNo/locationNote and the salon card joins '
            'them after the locality on one line.',
      );
      expect(
        // i18n-finder-ok: locale-invariant backend data (see comment above)
        find.text('Печерський, Київ'),
        findsOneWidget,
        reason: 'the master row has no street: the locality stands alone',
      );
      // The region/oblast is never rendered (it is not in the search contract).
      expect(find.textContaining('область'), findsNothing);

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 13.11–13.13 — E2E: per-service filter reaches the wire AND the matched
  // services surface on the result card.
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The unit tier pins each piece in isolation: the repository emits a SORTED
  // repeated `serviceTypeSlugs` param (search_repository_transport_test.dart),
  // the mapper joins `matchedServiceNames` → `matchedServicesLine`
  // (search_repository_test.dart), and the card prefers the matched line
  // (master_result_card_test.dart). NONE of them proves the real journey: a
  // CLIENT opening the category drawer, tapping specific SERVICE chips, applying,
  // and the live SearchResultsNotifier → HttpSearchRepository → GET
  // /search/{masters,salons} carrying those exact slugs — then the rendered card
  // showing the backend's matched-service line built FROM those slugs.
  //
  // The fake backend echoes `matchedServiceNames` derived from whatever
  // `serviceTypeSlugs` it received, so the rendered line is NOT a fixture
  // constant — a broken wire (no slugs) would yield NO matched line (the master
  // row carries no generic serviceNames, so the line would be absent entirely).
  // The flow therefore asserts BOTH the captured wire param AND the rendered
  // line, locking the full chip → wire → response → card chain.
  //
  // Step 2.7 Rule 3b: the category rail + async service drawer + chip multi-select
  // + navigation + provider→repository + the exact repeated-param API contract +
  // the rendered matched-service card — the widget tier cannot prove this
  // composes end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT selects TWO service chips → both slugs reach BOTH endpoints AND the '
    'result card shows the matched-service line',
    (tester) async {
      // Tall device-like screen: page 1 auto-loads several master cards, so
      // the matched-service line must be scoped to one card.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      // ── Reach the search screen ─────────────────────────────────────────────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      // Before selecting a category there is no services row.
      expect(find.byKey(const Key('search_services_value')), findsNothing);

      // ── Select the NAILS category → the services row appears ────────────────
      // `_CategorySection` sits below the fold at the flutter-tester's short,
      // wide Size(800, 600) — scroll it into view before tapping into it.
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_service_type_NAILS'),
      );
      await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
      await tester.pumpAndSettle();

      // ── Select TWO services in the sheet (multi-select) ─────────────────────
      await AppHarness.pickSearchServices(tester, <String>[
        'CLASSIC_MANICURE',
        'GEL_MANICURE',
      ]);
      final AppLocalizations rowL10n = await AppLocalizations.delegate.load(
        const Locale('uk'),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('search_services_value')))
            .data,
        rowL10n.searchServicesSelectedNames(
          2,
          'Класичний манікюр, Манікюр гель-лак',
        ),
        reason: 'the row must name both chosen services',
      );

      // ── Apply → push /search/results, firing the scoped search ──────────────
      // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
      // (FakeBackend's masters fixture always leaves a page pending on first
      // load, so the trailing indeterminate spinner never lets pumpAndSettle
      // observe quiescence).
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );

      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);

      // ── WIRE ASSERTION — BOTH selected slugs reached BOTH endpoints ─────────
      // A null/short list here means a chip selection never reached the request
      // (the per-service filter would be silently dropped).
      expect(
        fb.lastSearchMastersServiceTypeSlugs,
        isNotNull,
        reason: 'the selected service chips must reach /search/masters',
      );
      expect(
        fb.lastSearchMastersServiceTypeSlugs,
        containsAll(<String>['CLASSIC_MANICURE', 'GEL_MANICURE']),
        reason: 'both selected slugs must be carried (AND semantics)',
      );
      expect(fb.lastSearchMastersServiceTypeSlugs, hasLength(2));
      expect(
        fb.lastSearchSalonsServiceTypeSlugs,
        containsAll(<String>['CLASSIC_MANICURE', 'GEL_MANICURE']),
        reason: 'the salon endpoint must carry the same per-service filter',
      );

      // ── RENDER ASSERTION — the card shows the backend matched-service line ──
      // The fake echoed matchedServiceNames built from the slugs above; the
      // master row carries NO generic serviceNames, so a present line proves the
      // matched-service path (not a fallback) is what rendered.
      // Scoped to master-aaa's card: on a tall screen the auto-load renders
      // page 1 (several cards), each with its own services line.
      final Finder matchedLine = find.descendant(
        of: find.ancestor(
          of: find.byKey(const Key('favorite_master_master-aaa')),
          matching: find.byType(MasterResultCard),
        ),
        matching: find.byKey(const Key('master_card_services')),
      );
      expect(matchedLine, findsOneWidget);
      expect(
        tester.widget<Text>(matchedLine).data,
        'Класичний манікюр · Манікюр гель-лак',
        reason:
            'the card must surface the matched-service line derived from the '
            'two slugs it sent on the wire (not a fixture constant)',
      );

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 13.11 — E2E REGRESSION: switching category DROPS the prior service
  // selection (no stale cross-category slug on the wire).
  //
  // The per-service selection is scoped to the chosen category; the rail's
  // `_toggle` clears [SearchServiceSelectionController] on any category change,
  // and `_onShowMasters` snapshots the (now-empty) set. This flow proves the
  // whole chain: a CLIENT selects a NAILS service, then switches to BROWS, and
  // the applied search carries NO `serviceTypeSlugs` param — the stale
  // CLASSIC_MANICURE slug never reaches the request. The widget tier cannot
  // prove the rail-toggle → controller-clear → push-snapshot → wire composition.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT switching category drops the prior service selection — no stale '
    'slug reaches the wire',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      // ── Select NAILS + a NAILS service chip ─────────────────────────────────
      // `_CategorySection` sits below the fold at the flutter-tester's short,
      // wide Size(800, 600) — scroll it into view before tapping into it.
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_service_type_NAILS'),
      );
      await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
      await tester.pumpAndSettle();
      await AppHarness.pickSearchServices(tester, <String>['CLASSIC_MANICURE']);
      final AppLocalizations rowL10n = await AppLocalizations.delegate.load(
        const Locale('uk'),
      );
      String rowText() => tester
          .widget<Text>(find.byKey(const Key('search_services_value')))
          .data!;
      expect(rowText(), 'Класичний манікюр');

      // ── Switch the category to BROWS → the prior selection must clear ───────
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_service_type_BROWS'),
      );
      await tester.tap(find.byKey(const Key('search_service_type_BROWS')));
      await tester.pumpAndSettle();

      // The row is back to its placeholder (selection cleared) and the sheet
      // offers the BROWS services only.
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_services_value'),
      );
      expect(rowText(), rowL10n.searchServicesPlaceholder);
      await tester.tap(find.byKey(const Key('search_services_value')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('search_service_chip_BROW_CORRECTION')),
        findsOneWidget,
        reason: 'the sheet must list the new category services',
      );
      expect(
        find.byKey(const Key('search_service_chip_CLASSIC_MANICURE')),
        findsNothing,
        reason: 'the prior category service chip must no longer be offered',
      );
      await tester.tap(find.byKey(const Key('services_sheet_done')));
      await tester.pumpAndSettle();

      // ── Apply with NO BROWS service picked → NO serviceTypeSlugs on the wire ─
      // Not `pumpAndSettle()` — see [AppHarness.pumpUntilFound]'s doc comment
      // (FakeBackend's masters fixture always leaves a page pending on first
      // load, so the trailing indeterminate spinner never lets pumpAndSettle
      // observe quiescence).
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );

      AppHarness.expectNestedPushLocation(
        router,
        RouteNames.clientSearchResults,
      );
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);

      // The stale CLASSIC_MANICURE slug never reached the request — the param is
      // omitted entirely on BOTH endpoints.
      expect(
        fb.lastSearchMastersServiceTypeSlugs,
        isNull,
        reason:
            'a category switch must drop the prior service slug — no '
            'serviceTypeSlugs param may reach /search/masters',
      );
      expect(fb.lastSearchSalonsServiceTypeSlugs, isNull);

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 785 — the compact page end to end: a place with districts, a category
  // and two services; one chip removed on the results page; the row follows and
  // its cross leaves a search without services.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT chooses two services, removes one on the results and clears the '
    'rest from the row',
    (tester) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      final AppLocalizations l10n = await AppLocalizations.delegate.load(
        const Locale('uk'),
      );
      const Key row = Key('search_services_value');
      String rowText() => tester.widget<Text>(find.byKey(row)).data!;
      Future<void> showResults() async {
        await tester.tap(find.byKey(const Key('search_show_masters_cta')));
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(const Key('results_list')),
        );
      }

      await AppHarness.pickSettlement(
        tester,
        'city-with-districts',
        fieldKey: const Key('search_city_value'),
      );
      expect(
        find.byKey(const Key('search_district_value')),
        findsOneWidget,
        reason: 'a city with districts shows «Район» beside the place',
      );

      await scrollFilterFieldIntoView(
        tester,
        const Key('search_service_type_NAILS'),
      );
      await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
      await tester.pumpAndSettle();
      await AppHarness.pickSearchServices(tester, <String>[
        'CLASSIC_MANICURE',
        'GEL_MANICURE',
      ]);

      await showResults();
      expect(
        fb.lastSearchMastersServiceTypeSlugs,
        unorderedEquals(<String>['CLASSIC_MANICURE', 'GEL_MANICURE']),
      );
      final Finder chip = find.byKey(
        const Key('results_filter_chip_service_CLASSIC_MANICURE'),
      );
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('results_list')),
      );
      await AppHarness.settle(tester);
      expect(fb.lastSearchMastersServiceTypeSlugs, <String>['GEL_MANICURE']);
      router.pop();
      await AppHarness.settle(tester);

      await scrollFilterFieldIntoView(tester, row);
      expect(rowText(), 'Манікюр гель-лак');
      await tester.tap(find.byKey(const Key('search_services_value_clear')));
      await tester.pumpAndSettle();
      expect(rowText(), l10n.searchServicesPlaceholder);

      await showResults();
      expect(fb.lastSearchMastersServiceTypeSlugs, isNull);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Search-page saved-location PREFILL — E2E: a CLIENT with a saved profile
  // location lands on Пошук with the locality filter ALREADY pre-filled from
  // GET /users/me; clearing it then re-entering the tab keeps the edit (no
  // re-seed).
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The widget tier (search_filters_profile_prefill_test.dart) proves the
  // controller's prefill + one-shot + anti-clobber guards in isolation with a
  // STUBBED clientEditProfileProvider. It cannot prove the REAL chain: the CLIENT
  // logging in, the screen's initState firing prefillFromProfileIfNeeded(), the
  // real ClientEditProfile → GET /users/me carrying the denormalised cityId/
  // cityName, and the settlement field rendering the saved city on FIRST open.
  // This flow drives exactly that against the fake backend's seeded taxonomy
  // (city-kyiv «Київ», no districts), with the profile's saved location
  // injected via the FakeBackend's mutable client state.
  //
  // Phase 346 — `prefillFromProfileIfNeeded` no longer resolves an oblast at
  // all (`search_filters_controller.dart:388-393`): `/users/me` already
  // carries the settlement's display name denormalised as `cityName`, so
  // there is no taxonomy round trip left to prove here beyond the profile
  // read itself. `clientOblastId`/`clientOblastName` are therefore dropped
  // from this fixture — the prefill never reads them.
  //
  // Step 2.7 Rule 3b: this is the real user journey (auth → screen → initState →
  // provider→repository (/users/me) → rendered settlement field + a
  // branch-switch keepAlive survival) the widget tier cannot prove end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT with a saved location opens Пошук → the city filter shows the saved '
    'city on first open; clearing it then re-entering the tab keeps the edit',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        // Saved profile location: Київ (no district — city-kyiv has no
        // districts). GET /users/me echoes these so the prefill can seed the
        // settlement field straight from the denormalised name.
        ..clientCityId = 'city-kyiv'
        ..clientCityName = 'Київ';

      final GoRouter router = await AppHarness.boot(tester, fb);

      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientHome);

      // ── Open the search tab → the prefill fires from initState ──────────────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);
      expect(find.byKey(const Key('client-branch-search')), findsOneWidget);

      // ── PREFILL ASSERTION — the saved locality is rendered on FIRST open ────
      // No tap on the picker happened; the settlement field carries the saved
      // name because the prefill resolved it through the REAL /users/me read.
      // A broken prefill would leave the placeholder.
      Text cityRowText() => tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('search_city_value')),
          matching: find.byType(Text),
        ),
      );
      expect(
        cityRowText().data,
        _savedKyivLabel(),
        reason: 'the saved-profile city must pre-fill the city filter on open',
      );
      // A pre-filled city is a searchable scope → the CTA is enabled.
      expect(
        tester
            .widget<NeumorphicButton>(
              find.byKey(const Key('search_show_masters_cta')),
            )
            .onPressed,
        isNotNull,
        reason: 'a pre-filled city makes the search CTA enabled',
      );
      // The saved location came off GET /users/me (the prefill source).
      expect(
        fb.getMeCalls,
        greaterThanOrEqualTo(1),
        reason: 'the prefill must read the profile via GET /users/me',
      );

      // ── EDIT — clear the settlement via its own inline «×» affordance ───────
      await tester.tap(find.byKey(const Key('search_settlement_clear')));
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      expect(
        cityRowText().data,
        l10n.settlementPlaceholder,
        reason: 'clearing the settlement returns the field to its placeholder',
      );

      // ── Re-enter the tab (Home → Search) → the edit MUST persist ───────────
      // The keepAlive filter/labels controllers survive a branch switch, and the
      // one-shot guard prevents the prefill from re-seeding the profile location
      // over the user's clear. So the city must STILL be the placeholder — never
      // re-seeded back to «Київ».
      await tester.tap(find.byKey(const Key('client-nav-tile-0')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientHome);

      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      expect(
        cityRowText().data,
        l10n.settlementPlaceholder,
        reason:
            're-entering the search tab must NOT re-seed the saved location '
            'over a manual clear (one-shot + anti-clobber guard)',
      );
      expect(
        cityRowText().data,
        isNot(_savedKyivLabel()),
        reason:
            "the user's cleared edit must not be reverted to the profile city",
      );

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Search-page saved-location PREFILL — E2E REGRESSION: a mid-session profile
  // locality CHANGE (no logout) reaches Пошук on the very next open.
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The reported bug: a CLIENT who changed their saved locality on the
  // Location edit screen kept seeing the OLD city on Пошук until a full app
  // restart. Root cause (search_filters_controller.dart): a one-shot
  // `_seededFromProfile` latch that seeded the filter at most once per session
  // and never re-checked the profile again. The fix replaced it with
  // `_userTouchedLocality` (set ONLY by a manual pick) plus
  // `_lastSeeded{Oblast,City,District}Id` tracking, so
  // `prefillFromProfileIfNeeded()` re-reads the profile on EVERY call and
  // re-seeds whenever it drifts from what was last seeded.
  //
  // The prior flow in this file (above) proves the FIRST-open prefill + the
  // anti-clobber guard when the CLIENT edits the locality through Пошук's OWN
  // picker. It does NOT prove the actual reported journey: the CLIENT changes
  // their locality on a DIFFERENT screen (Location edit, reached via the
  // profile settings hub) and comes back to Пошук — the widget/unit tiers
  // (search_filters_profile_prefill_test.dart) call
  // `prefillFromProfileIfNeeded()` directly against a stubbed profile
  // provider; they cannot prove the real chain: real navigation to the
  // settings hub, the real Location edit screen's locality cascade + Save
  // (PATCH /users/me + the screen's own `ref.invalidate(...)` calls), and the
  // real Пошук screen's `initState` re-firing the prefill against the
  // now-current profile — all inside ONE authenticated session.
  //
  // Step 2.7 Rule 3b: screen + navigation + provider→repository (PATCH + GET
  // /users/me) + the keepAlive controller's cross-screen re-sync — the
  // widget/unit tier cannot prove this composes end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT changes their saved city on the Location edit screen mid-session '
    '(no logout) → returning to Пошук shows the NEW city, not the stale one',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        // Saved profile location starts at Київ — the ORIGINAL locality that
        // must NOT survive the in-session edit below.
        ..clientOblastId = 'oblast-kyiv'
        ..clientOblastName = 'Київська'
        ..clientCityId = 'city-kyiv'
        ..clientCityName = 'Київ';

      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientHome);

      // ── 1. Open Пошук → the prefill shows the ORIGINAL saved city ──────────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const Key('search_city_value')),
                matching: find.byType(Text),
              ),
            )
            .data,
        _savedKyivLabel(),
        reason: 'the first open must prefill from the saved Київ',
      );

      // ── 2. Home → burger → settings hub → Location edit ────────────────────
      await tester.tap(find.byKey(const Key('client-nav-tile-0')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientHome);

      await tester.tap(find.byKey(const Key('btn-menu-client')));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      AppHarness.expectLocation(router, RouteNames.clientMenu);

      await tester.tap(find.byKey(const Key('row-location')));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      AppHarness.expectLocation(router, RouteNames.clientEditLocation);

      // ── 3. Change the settlement to Львів → Save ──────────────────────────
      await AppHarness.pickSettlement(tester, 'city-lviv');

      await tester.ensureVisible(find.byKey(const Key('btn-save-location')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-save-location')));
      await tester.pumpAndSettle(const Duration(seconds: 2));

      AppHarness.expectLocation(router, RouteNames.clientHome);
      expect(
        fb.clientCityId,
        'city-lviv',
        reason: 'the location save must persist the new city',
      );

      // ── 4. Re-enter Пошук in the SAME session (no logout) ──────────────────
      // THE REGRESSION ASSERTION. Pre-fix, the one-shot `_seededFromProfile`
      // latch would already be true from step 1 and never re-arm, so this
      // second open would still render the STALE Київ — exactly the reported
      // bug (fixed only by a full app restart, which re-creates the provider
      // graph from scratch).
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const Key('search_city_value')),
                matching: find.byType(Text),
              ),
            )
            .data,
        // Phase 346: a PICKED city labels as «м. name, oblast обл.» — the same
        // label client_profile_location_save_overrides_search_touch pins.
        'м. Львів, Львівська обл.',
        reason:
            'a mid-session profile locality change must reach Пошук on the '
            'very next open — no app restart required',
      );

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ──────────────────────────────────────────────────────────────────────────
  // «Скинути фільтри» (Clear filters) — E2E: a CLIENT applies a filter then
  // taps the reset link; the non-location filter clears but the prefilled saved
  // location SURVIVES.
  //
  // WHY THIS FLOW EXISTS
  // --------------------
  // The controller tier proves clearFilters() preserves the locality ids in
  // isolation; the widget tier proves the reset link's visibility + the
  // location-preservation against a STUBBED prefill. Neither proves the REAL
  // journey: a CLIENT with a saved profile location logging in, the screen's
  // initState firing prefillFromProfileIfNeeded() against the live GET /users/me
  // + oblast/city taxonomy so the row renders «Київ» on open, then applying a
  // category and tapping «Скинути фільтри» — with the keepAlive controllers
  // driving the real rebuild — and the locality row STILL showing the saved
  // «Київ» afterward (never re-resolved, never wiped).
  //
  // Step 2.7 Rule 3b: screen + navigation + provider→repository (/users/me +
  // taxonomy) + the reset action + the prefill-preservation contract — the
  // widget/unit tier cannot prove this composes end to end.
  // ──────────────────────────────────────────────────────────────────────────
  testWidgets(
    'CLIENT applies a category then taps «Скинути фільтри» → the filter clears '
    'but the prefilled saved location survives',
    (tester) async {
      final fb = FakeBackend()
        ..currentRole = UserRole.client
        // Saved profile location: Київська обл. → Київ (city-kyiv has
        // hasDistricts:false → no district step). GET /users/me echoes these so
        // the prefill resolves the saved cascade on first open.
        ..clientOblastId = 'oblast-kyiv'
        ..clientOblastName = 'Київська'
        ..clientCityId = 'city-kyiv'
        ..clientCityName = 'Київ';

      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientHome);

      // ── Open Пошук → the prefill renders the saved city on first open ───────
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      AppHarness.expectLocation(router, RouteNames.clientSearch);

      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const Key('search_city_value')),
                matching: find.byType(Text),
              ),
            )
            .data,
        _savedKyivLabel(),
        reason: 'the saved-profile city must prefill the locality row on open',
      );
      // With only the prefilled location, the reset link is hidden.
      expect(
        find.byKey(const Key('search_clear_filters')),
        findsNothing,
        reason: 'a location-only state never surfaces «Скинути фільтри»',
      );

      // ── Apply a category (NAILS) → the row appears + the reset link shows ──
      // `_CategorySection` is below the fold at the flutter-tester's
      // Size(800, 600) (query field + three-field locality block + the sticky
      // footer eat the budget), and the body's `SliverChildListDelegate` never
      // inflates it un-scrolled — an un-scrolled tap throws `Bad state: No
      // element`. See [scrollFilterFieldIntoView].
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_service_type_NAILS'),
      );
      await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('search_services_value')), findsOneWidget);
      // The link is the last row of the list.
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_clear_filters'),
      );
      expect(
        find.byKey(const Key('search_clear_filters')),
        findsOneWidget,
        reason: 'an active category must surface the reset link',
      );

      // ── Tap «Скинути фільтри» ────────────────────────────────────────────────
      await tester.ensureVisible(find.byKey(const Key('search_clear_filters')));
      await tester.tap(find.byKey(const Key('search_clear_filters')));
      await tester.pumpAndSettle();

      // The category cleared → the row goes and the reset link hides.
      expect(
        find.byKey(const Key('search_services_value')),
        findsNothing,
        reason: 'clearing the category removes its services row',
      );
      expect(find.byKey(const Key('search_clear_filters')), findsNothing);

      // ── REGRESSION — the prefilled location is UNTOUCHED ────────────────────
      // Scrolling down to the category rail pushed the locality rows out of
      // the viewport, so they are no longer inflated — scroll BACK to them
      // before reading their Text widgets (the same
      // `SliverChildListDelegate` inflation rule that required the scroll
      // down, applied in reverse).
      await scrollFilterFieldIntoView(tester, const Key('search_city_value'));
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: find.byKey(const Key('search_city_value')),
                matching: find.byType(Text),
              ),
            )
            .data,
        _savedKyivLabel(),
        reason: 'clearing filters must never wipe the prefilled saved location',
      );
      // Phase 346 retired the «Область» field — the settlement label is the
      // whole prefilled locality, so it must survive as exactly one label.
      // Read each Text's `.data` rather than `find.text('<Cyrillic>')`, which
      // `forbid_cyrillic_finder.sh` forbids — same shape as the assertion
      // above, counting the matches so "exactly one label" still holds.
      expect(
        tester
            .widgetList<Text>(
              find.descendant(
                of: find.byKey(const Key('search_city_value')),
                matching: find.byType(Text),
              ),
            )
            .where((Text t) => t.data == _savedKyivLabel()),
        hasLength(1),
        reason: 'the prefilled settlement survives the clear too',
      );
      // The pre-filled city keeps the search CTA enabled (a searchable scope
      // remains after the clear).
      expect(
        tester
            .widget<NeumorphicButton>(
              find.byKey(const Key('search_show_masters_cta')),
            )
            .onPressed,
        isNotNull,
        reason: 'a preserved city means the CTA stays enabled after a clear',
      );

      expect(fb.getMasterCalls, 0);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  // ── M542 — remote category icons (SVC-04 / SVC-58) on the REAL rail ───────
  //
  // The approved-categories rows carry `iconUrl`; `categoryIconUrlsProvider`
  // (listened to from the app root in production — `BeauticaApp`; mirrored
  // here by `E2eHarnessApp.mountCategoryIconPrefetch`) prefetches
  // each URL through a REAL `CacheManager` + `HttpFileService` +
  // `MediaHttpClient` (no-redirect, 16 KiB streaming cap) over an in-memory
  // origin, and the rail tile's `CategoryIconGlyph` swaps to the remote bytes.
  // Assertions read the SvgPicture actually mounted under the tile (its
  // loader = the picture's source): exactly one picture, so a parse-failure
  // fallback (memory picture + bundled child) cannot pass as "remote".
  group('M542 remote category icons on the search rail', () {
    const String okSvg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
        '<path d="M2 2h20v20H2z" fill="currentColor"/></svg>';
    const String iconBase = 'https://media.test/catalog/category-icons';
    const String browsOk = '$iconBase/BROWS/aaaaaaaaaaaaaaaa.svg';

    late List<http.BaseRequest> originRequests;

    // A well-formed SVG padded past the cap, sent WITHOUT Content-Length so
    // only the streaming cap (not the declared-length check) can stop it.
    final String oversizeSvg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
        // 16 KiB (SVC-59) pinned as a literal, not kMaxCategoryIconBytes, so
        // a raised cap cannot move the fixture with it.
        '<!--${'x' * (16 * 1024 + 512)}-->'
        '<path d="M2 2h20v20H2z" fill="currentColor"/></svg>';

    /// The in-memory icon origin. `/redirect/` answers 302 when redirects are
    /// disabled; a client that FOLLOWS redirects gets the landed-on body (a
    /// valid SVG) — so only the no-redirect guard keeps it off screen.
    MockClient origin() =>
        MockClient.streaming((http.BaseRequest req, _) async {
          originRequests.add(req);
          final String path = req.url.path;
          http.StreamedResponse ok(String body, {bool declareLength = true}) {
            final List<int> bytes = utf8.encode(body);
            return http.StreamedResponse(
              Stream<List<int>>.fromIterable(<List<int>>[
                for (int i = 0; i < bytes.length; i += 1024)
                  bytes.sublist(i, (i + 1024).clamp(0, bytes.length)),
              ]),
              200,
              contentLength: declareLength ? bytes.length : null,
              headers: <String, String>{'content-type': 'image/svg+xml'},
              request: req,
            );
          }

          if (path.contains('/redirect/')) {
            if (!req.followRedirects) {
              return http.StreamedResponse(
                const Stream<List<int>>.empty(),
                302,
                headers: <String, String>{
                  'location': 'https://evil.example/landed.svg',
                },
                request: req,
              );
            }
            return ok(okSvg);
          }
          if (path.contains('/oversize/')) {
            return ok(oversizeSvg, declareLength: false);
          }
          return ok(okSvg);
        });

    int cacheSeq = 0;
    Object iconCacheOverride() =>
        categoryIconCacheManagerProvider.overrideWithValue(
          CacheManager(
            Config(
              'categoryIconsE2e${cacheSeq++}',
              stalePeriod: const Duration(days: 365),
              repo: NonStoringObjectProvider(),
              fileSystem: MemoryCacheSystem(),
              // Production composition (`categoryIconDiskCache`): the capped
              // media client, here over the in-memory origin.
              fileService: HttpFileService(
                httpClient: MediaHttpClient(
                  origin(),
                  maxResponseBytes: kMaxCategoryIconBytes,
                ),
              ),
            ),
          ),
        );

    setUp(() {
      originRequests = <http.BaseRequest>[];
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
    });
    tearDown(() => MediaConfig.debugAllowedHosts = null);

    /// The harness's container (the prefetch itself is mounted by
    /// `E2eHarnessApp.mountCategoryIconPrefetch`, as `BeauticaApp` does).
    ProviderContainer harnessContainer(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(E2eHarnessApp)));

    void seedIcons(FakeBackend fb, String nailsUrl) {
      fb.approvedCategories
        ..clear()
        ..addAll(<Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'NAILS',
            'displayName': 'Нігті',
            'iconUrl': nailsUrl,
          },
          <String, dynamic>{
            'name': 'BROWS',
            'displayName': 'Брови',
            'iconUrl': browsOk,
          },
        ]);
    }

    /// The source of the ONE SvgPicture painted inside [slug]'s rail tile.
    BytesLoader glyphSource(WidgetTester tester, String slug) {
      final Finder pics = find.descendant(
        of: find.byKey(Key('search_service_type_$slug')),
        matching: find.byType(SvgPicture),
      );
      expect(pics, findsOneWidget, reason: '$slug: exactly one painted glyph');
      return tester.widget<SvgPicture>(pics).bytesLoader;
    }

    Future<void> openRail(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await scrollFilterFieldIntoView(
        tester,
        const Key('search_category_rail'),
      );
    }

    /// Pumps until BROWS (the allow-listed positive control) renders its
    /// remote bytes — proves the prefetch pipeline ran in this boot, so a
    /// bundled NAILS afterwards is the guard's doing, not a dead pipeline.
    Future<void> pumpUntilBrowsRemote(WidgetTester tester) async {
      // instant-ok: elapsed-wall-time poll deadline
      final DateTime deadline = DateTime.now().add(const Duration(seconds: 10));
      while (true) {
        await tester.pump(const Duration(milliseconds: 100));
        final Iterable<SvgPicture> pics = tester.widgetList<SvgPicture>(
          find.descendant(
            of: find.byKey(const Key('search_service_type_BROWS')),
            matching: find.byType(SvgPicture),
          ),
        );
        if (pics.length == 1 && pics.single.bytesLoader is SvgBytesLoader) {
          break;
        }
        // instant-ok: elapsed-wall-time poll deadline
        if (DateTime.now().isAfter(deadline)) {
          fail('BROWS never rendered its remote icon');
        }
      }
      // Let the NAILS attempt (queued in the same ≤2 batch) finish too.
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void expectRemote(WidgetTester tester, String slug) {
      final BytesLoader src = glyphSource(tester, slug);
      expect(src, isA<SvgBytesLoader>(), reason: '$slug must paint remote');
      expect(
        utf8.decode((src as SvgBytesLoader).bytes),
        okSvg,
        reason: '$slug paints the served bytes',
      );
    }

    void expectBundled(WidgetTester tester, String slug, String name) {
      final BytesLoader src = glyphSource(tester, slug);
      expect(src, isA<SvgAssetLoader>(), reason: '$slug must paint bundled');
      expect(
        (src as SvgAssetLoader).assetName,
        categoryIconOrNullFor(categoryKey: slug, categoryName: name),
      );
    }

    Future<void> runHostileCase(
      WidgetTester tester, {
      required String nailsUrl,
      required bool expectNailsRequested,
    }) async {
      final fb = FakeBackend()..currentRole = UserRole.client;
      seedIcons(fb, nailsUrl);
      await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[iconCacheOverride()],
        mountCategoryIconPrefetch: true,
      );
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await openRail(tester);
      await pumpUntilBrowsRemote(tester);

      expectRemote(tester, 'BROWS');
      expectBundled(tester, 'NAILS', 'Нігті');
      expect(
        originRequests.map((r) => r.url.toString()),
        expectNailsRequested ? contains(nailsUrl) : isNot(contains(nailsUrl)),
      );
      expect(
        originRequests.every((r) => !r.followRedirects),
        isTrue,
        reason: 'no icon request may follow redirects',
      );
    }

    testWidgets(
      'M542 an allow-listed iconUrl renders the REMOTE bytes on the rail',
      (tester) async {
        final fb = FakeBackend()..currentRole = UserRole.client;
        seedIcons(fb, '$iconBase/NAILS/0123456789abcdef.svg');
        await AppHarness.boot(
          tester,
          fb,
          extraOverrides: <Object>[iconCacheOverride()],
          mountCategoryIconPrefetch: true,
        );
        await AppHarness.loginAs(tester, fb, UserRole.client);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await openRail(tester);
        await pumpUntilBrowsRemote(tester);

        expectRemote(tester, 'NAILS');
        expectRemote(tester, 'BROWS');
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );

    testWidgets(
      'M542 a non-allow-listed iconUrl is never fetched → bundled icon',
      (tester) async {
        await runHostileCase(
          tester,
          nailsUrl: 'https://evil.example/catalog/NAILS/x.svg',
          expectNailsRequested: false,
        );
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );

    testWidgets(
      'M542 an oversized (streamed, undeclared length) icon → bundled icon',
      (tester) async {
        await runHostileCase(
          tester,
          nailsUrl: '$iconBase/oversize/NAILS/x.svg',
          expectNailsRequested: true,
        );
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );

    testWidgets(
      'M542 a redirecting icon URL is not followed → bundled icon',
      (tester) async {
        await runHostileCase(
          tester,
          nailsUrl: '$iconBase/redirect/NAILS/x.svg',
          expectNailsRequested: true,
        );
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );

    testWidgets(
      'M542 signed out → no categories fetch and no icon fetch; login then '
      'prefetches',
      (tester) async {
        final fb = FakeBackend()..currentRole = UserRole.client;
        seedIcons(fb, '$iconBase/NAILS/0123456789abcdef.svg');
        await AppHarness.boot(
          tester,
          fb,
          extraOverrides: <Object>[iconCacheOverride()],
          mountCategoryIconPrefetch: true,
        );
        final ProviderContainer c = harnessContainer(tester);
        for (int i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }

        expect(c.read(categoryIconUrlsProvider), isEmpty);
        expect(fb.getApprovedCategoriesCalls, 0);
        expect(originRequests, isEmpty);

        // Positive control: the same listener prefetches once signed in.
        await AppHarness.loginAs(tester, fb, UserRole.client);
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await openRail(tester);
        await pumpUntilBrowsRemote(tester);
        expectRemote(tester, 'NAILS');
      },
      timeout: const Timeout(Duration(seconds: 90)),
    );
  });
}
