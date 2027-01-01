// Phase 13.4 — Widget suite for [SearchResultsScreen] + the result cards.
//
// Layered on top of the dev's compile-and-mount smoke stub. Covers the four
// AsyncValue states (skeleton / cards / empty / error), the documented contract
// field-gaps (master ★rating + «від N ₴» / «Без відгуків»; salon range /
// collapse / hide + NO rating), the applied-query chip and its clear-and-requery
// action (the screen's ONLY query affordance — the search box lives on the
// filters screen), the sort control, infinite-scroll loadMore
// (bottom spinner, no double-fetch, last-page no-op), the optimistic favorite
// heart (flip / idempotent toggle / revert + snackbar on repo error / per-heart
// rebuild scope), and the card-body navigation contract: BOTH the MASTER card
// body (Phase 13.5) and the SALON card body (Phase 13.6) navigate to their
// public-profile routes (/masters/:id and /salons/:id, both registered); in
// both cases the favourite heart stays interactive and navigates nowhere
// (isolation control); see `group('card nav guard')`.
//
// Pumping notes (mobile-backlog row 236): the screen is pumped under a plain
// `MaterialApp home:` (NOT `.router`) for the AsyncValue-state tests so the
// first error frame is captured with a single `pump()`. For the error state the
// mock throws a `StateError` (an Error, not an Exception) so the build() future
// surfaces a synchronous pure AsyncError instead of lingering in seamless
// AsyncLoading under Riverpod. The card nav-guard tests use a real `GoRouter`
// with stub /masters/:id & /salons/:id routes so each `context.push` is
// observable — both the master and salon test assert their stub IS reached.
//
// House rules honoured: ProviderScope is ALWAYS given overrides (fake search +
// fake favorite repos); finders are Key-based; UA copy is asserted via l10n
// lookups (never hardcoded strings).

import 'dart:async';

import 'package:beautica_mobile/features/location/domain/settlement.dart';

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/domain/search_suggestion.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_suggestions_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/favorites/application/favorite_toggle_notifier.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository_provider.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_target.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/rating_text.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/bottom_bar_surface.dart';
import '../../../helpers/search_date_copy.dart';
import '../../../helpers/overflow_guard.dart';
import '../../../helpers/authed_router_harness.dart'
    show SettableAuthNotifier, harnessUser;
import '../../../helpers/velvet_snack_matchers.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/features/discovery/application/search_results_notifier.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import '../../../helpers/asset_star_finder.dart';
import 'package:beautica_mobile/features/discovery/data/category_service_providers.dart';
import 'package:beautica_mobile/features/discovery/domain/category_service_option.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/results_count_row.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/results_search_header.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';

class _MockSearchRepository extends Mock implements SearchRepository {}

class _MockFavoriteRepository extends Mock implements FavoriteRepository {}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

SearchPage<T> _page<T>(List<T> items, {int page = 0, int totalPages = 1}) =>
    SearchPage<T>(
      items: items,
      page: page,
      totalPages: totalPages,
      totalElements: items.length,
    );

MasterSearchItem _master(
  String id, {
  double? avgRating = 4.8,
  int? reviewCount = 12,
  double? minEffectivePrice = 600,
  List<String> serviceNames = const <String>[],
}) => MasterSearchItem(
  masterId: id,
  firstName: 'Марія',
  lastName: 'Іванюк',
  avatarUrl: null,
  avgRating: avgRating,
  reviewCount: reviewCount,
  cityLabel: 'Львів',
  districtLabel: 'Центр',
  minEffectivePrice: minEffectivePrice,
  priceMax: null,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: serviceNames,
  // Mirror the mapper: the card reads the pre-joined `servicesLine`, so derive
  // it here from `serviceNames` instead of constructing it by hand.
  servicesLine: serviceNames.isEmpty
      ? null
      : serviceNames.join(kServiceNamesSeparator),
);

SalonSearchItem _salon(
  String id, {
  double? priceMin = 400,
  double? priceMax = 900,
  List<String> serviceNames = const <String>[],
}) => SalonSearchItem(
  salonId: id,
  name: 'Lviv Nails Studio',
  avatarUrl: null,
  avgRating: null,
  cityLabel: 'Львів',
  districtLabel: 'Центр',
  priceMin: priceMin,
  priceMax: priceMax,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: serviceNames,
  servicesLine: serviceNames.isEmpty
      ? null
      : serviceNames.join(kServiceNamesSeparator),
);

const List<ServiceCategoryOption> _categories = <ServiceCategoryOption>[
  ServiceCategoryOption(name: 'NAILS', displayName: 'Нігті'),
];

const List<CategoryServiceOption> _services = <CategoryServiceOption>[
  CategoryServiceOption(key: 'gel', displayName: 'Манікюр з покриттям'),
];

const List<LocalizationsDelegate<Object?>> _delegates =
    <LocalizationsDelegate<Object?>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ];

const List<Locale> _locales = <Locale>[Locale('uk'), Locale('en')];

/// Plain `MaterialApp home:` host (single-pump error capture).
Widget _host(
  _MockSearchRepository repo, {
  _MockFavoriteRepository? favorites,
  SearchFilters filters = const SearchFilters(),
  List<Object> extraOverrides = const <Object>[],
}) {
  return ProviderScope(
    retry: beauticaProviderRetry,
    // ProviderScope.overrides expects List<Override>; the public name is not
    // exported by riverpod 2.x, so callers pass plain override expressions and
    // we cast (the same pattern as test/helpers/pump_app.dart).
    // ignore: avoid_dynamic_calls
    overrides: <Object>[
      searchRepositoryProvider.overrideWithValue(repo),
      if (favorites != null)
        favoriteRepositoryProvider.overrideWithValue(favorites),
      // Use the REAL toggle behaviour (optimistic flip + revert) but skip the
      // production build()'s ref.watch(authProvider) so the heart tests stay
      // auth-free and synchronous.
      favoriteToggleProvider.overrideWith(_AuthFreeFavoriteToggleNotifier.new),
      // The header names the chosen category and services from these.
      approvedCategoriesProvider.overrideWith((ref) async => _categories),
      categoryServiceOptionsProvider(
        'NAILS',
      ).overrideWith((ref) async => _services),
      ...extraOverrides,
    ].cast(),
    child: MaterialApp(
      localizationsDelegates: _delegates,
      supportedLocales: _locales,
      locale: const Locale('uk'),
      home: SearchResultsScreen(initialFilters: filters),
    ),
  );
}

/// Resolves the active [AppLocalizations] from a pumped tree so assertions key
/// off the l10n value, never a hardcoded UA string.
AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(SearchResultsScreen)));

void main() {
  setUp(installOverflowGuard);

  setUpAll(() {
    registerFallbackValue(const SearchFilters());
    registerFallbackValue(
      const FavoriteTarget(type: FavoriteTargetType.master, id: 'fallback'),
    );
  });

  // -------------------------------------------------------------------------
  // 1 — the four AsyncValue states
  // -------------------------------------------------------------------------

  group('async states', () {
    testWidgets('shows the first-page skeleton while loading', (tester) async {
      final repo = _MockSearchRepository();
      final completer = Completer<SearchPage<MasterSearchItem>>();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) => completer.future);
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(_host(repo));
      await tester.pump();

      expect(find.byKey(const Key('results_skeleton')), findsOneWidget);
      completer.complete(_page<MasterSearchItem>(const []));
      await tester.pumpAndSettle();
    });

    testWidgets('renders master + salon cards on data', (tester) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>([_salon('s1')]));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_list')), findsOneWidget);
      expect(find.byType(MasterResultCard), findsOneWidget);
      expect(find.byType(SalonResultCard), findsOneWidget);
      expect(find.byKey(const Key('favorite_master_m1')), findsOneWidget);
      expect(find.byKey(const Key('favorite_salon_s1')), findsOneWidget);
    });

    testWidgets('a rated master renders before an unrated salon', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>([_salon('s1')]));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      final double masterY = tester
          .getTopLeft(find.byType(MasterResultCard))
          .dy;
      final double salonY = tester.getTopLeft(find.byType(SalonResultCard)).dy;
      expect(masterY, lessThan(salonY));
    });

    testWidgets('shows the empty state when no results match', (tester) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(_host(repo));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_empty')), findsOneWidget);
      expect(find.text(_l10n(tester).searchResultsEmptyTitle), findsOneWidget);
      expect(
        find.byKey(const Key('results_empty_edit_filters')),
        findsOneWidget,
      );
    });

    testWidgets('nothing chosen → the empty state renders two texts: the title '
        'and «Змінити фільтри», no reason', (tester) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(_host(repo));
      await tester.pumpAndSettle();

      final l10n = _l10n(tester);
      // The removed `searchResultsEmptyBody` / `searchResultsEmptyServiceBody`
      // keys are gone, so they cannot be asserted directly. Instead pin the
      // rendered shape: the empty state carries exactly TWO Text widgets — the
      // heading and the «Змінити фільтри» button label — and no third body line.
      // A reintroduced subtitle would push this to three and fail here.
      final Finder emptyTexts = find.descendant(
        of: find.byKey(const Key('results_empty')),
        matching: find.byType(Text),
      );
      expect(emptyTexts, findsNWidgets(2));
      final Iterable<String?> emptyTextData = tester
          .widgetList<Text>(emptyTexts)
          .map((Text t) => t.data);
      expect(
        emptyTextData,
        containsAll(<String>[
          l10n.searchResultsEmptyTitle,
          l10n.searchResultsEditFilters,
        ]),
      );
    });

    testWidgets('shows the error state + retry on failure', (tester) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenThrow(StateError('boom'));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(_host(repo));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_error')), findsOneWidget);
      expect(find.byKey(const Key('results_error_retry')), findsOneWidget);
    });

    testWidgets('tapping retry re-queries both endpoints', (tester) async {
      final repo = _MockSearchRepository();
      var masterCalls = 0;
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async {
        masterCalls++;
        // Fail the first attempt, succeed on the retry.
        if (masterCalls == 1) throw StateError('boom');
        return _page<MasterSearchItem>([_master('m1')]);
      });
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('results_error')), findsOneWidget);

      await tester.tap(find.byKey(const Key('results_error_retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_list')), findsOneWidget);
      expect(find.byKey(const Key('favorite_master_m1')), findsOneWidget);
      expect(masterCalls, 2);
    });
  });

  // -------------------------------------------------------------------------
  // 2 — card content + documented contract field-gaps
  // -------------------------------------------------------------------------

  group('card content', () {
    testWidgets('master card shows ★rating, «(N відгуків)» and «від N ₴»', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([
          _master(
            'm1',
            avgRating: 4.8,
            reviewCount: 12,
            minEffectivePrice: 600,
          ),
        ]),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      final l10n = _l10n(tester);
      expect(find.text('4,8'), findsOneWidget);
      expect(find.text(l10n.searchResultReviewCount(12)), findsOneWidget);
      // priceMax is null (== floor) → a single fixed price WITHOUT the «від»
      // prefix (item 2 render rule), not «від 600 ₴».
      expect(find.text(l10n.searchResultPriceExact(600)), findsOneWidget);
      expect(find.text(l10n.searchPriceFrom(600)), findsNothing);
      // Star icon present (the rating row renders it only when reviews exist).
      expect(findAssetStar(), findsOneWidget);
    });

    testWidgets('master card shows «Без відгуків» when reviewCount is 0', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([
          _master('m1', avgRating: 0, reviewCount: 0),
        ]),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.text(_l10n(tester).searchResultNoReviews), findsOneWidget);
      expect(findAssetStar(), findsNothing);
    });

    testWidgets(
      'salon card shows a price RANGE, and no star without a rating',
      (tester) async {
        final repo = _MockSearchRepository();
        when(
          () => repo.searchMasters(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
        when(
          () => repo.searchSalons(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer(
          (_) async => _page<SalonSearchItem>([
            _salon('s1', priceMin: 400, priceMax: 900),
          ]),
        );

        await tester.pumpWidget(
          _host(repo, favorites: _MockFavoriteRepository()),
        );
        await tester.pumpAndSettle();

        final l10n = _l10n(tester);
        expect(
          find.text(l10n.searchResultPriceRange(400, 900)),
          findsOneWidget,
        );
        // This salon carries no rating, so no star.
        expect(findAssetStar(), findsNothing);
      },
    );

    testWidgets('salon card shows an equal price band as a fixed price', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<SalonSearchItem>([
          _salon('s1', priceMin: 500, priceMax: 500),
        ]),
      );

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      final l10n = _l10n(tester);
      // Equal bounds ⇒ one fixed price with NO «від» prefix (item 2 render
      // rule); never «від 500 ₴» and never a degenerate 500–500 range.
      expect(find.text(l10n.searchResultPriceExact(500)), findsOneWidget);
      expect(find.text(l10n.searchPriceFrom(500)), findsNothing);
      expect(find.text(l10n.searchResultPriceRange(500, 500)), findsNothing);
    });

    testWidgets('salon card hides the price line when both bounds are null', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<SalonSearchItem>([
          _salon('s1', priceMin: null, priceMax: null),
        ]),
      );

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      // The price text style is shared; assert no «₴» bearing price text by
      // confirming neither price variant rendered.
      final l10n = _l10n(tester);
      expect(find.text(l10n.searchPriceFrom(0)), findsNothing);
      expect(find.byType(SalonResultCard), findsOneWidget);
    });

    // Item 4 — procedure-name preview line.

    testWidgets('master card renders the joined serviceNames line', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([
          _master('m1', serviceNames: const ['Манікюр', 'Педикюр']),
        ]),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      // Assert the line's content via the keyed Text widget (never find.text on
      // a Cyrillic literal — CI's forbid_cyrillic_finder gate forbids it).
      final Text servicesLine = tester.widget<Text>(
        find.byKey(const Key('master_card_services')),
      );
      expect(servicesLine.data, 'Манікюр · Педикюр');
    });

    testWidgets('master card omits the serviceNames line when empty', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([
          _master('m1', serviceNames: const <String>[]),
        ]),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MasterResultCard), findsOneWidget);
      expect(find.byKey(const Key('master_card_services')), findsNothing);
    });

    testWidgets('the serviceNames line is overflow-safe (≤2 lines, ellipsis)', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([
          _master(
            'm1',
            serviceNames: const <String>[
              'Дуже довга назва процедури манікюру',
              'Корекція та зміцнення нігтьової пластини',
              'Художній дизайн з нарощуванням',
            ],
          ),
        ]),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      // The line renders across at most two lines, then ellipsises — pin the
      // maxLines:2 + ellipsis so a future restyle can't let it grow unbounded or
      // drop back to a single clipped line. (item 3: master service name should
      // be more fully visible.) The overflow guard in setUp would also fail the
      // test on an actual RenderFlex overflow.
      final Text servicesLine = tester.widget<Text>(
        find.byKey(const Key('master_card_services')),
      );
      expect(servicesLine.maxLines, 2);
      expect(servicesLine.overflow, TextOverflow.ellipsis);
    });
  });

  // -------------------------------------------------------------------------
  // Item 5 — sort control
  // -------------------------------------------------------------------------

  group('shell bottom nav', () {
    void stub(_MockSearchRepository repo, List<MasterSearchItem> masters) {
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(masters));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
    }

    testWidgets('the last result scrolls clear of it', (tester) async {
      useBottomBarSurface(tester);
      final repo = _MockSearchRepository();
      stub(repo, <MasterSearchItem>[
        for (int i = 0; i < 10; i++) _master('m$i'),
      ]);
      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      await scrollPageToEnd(tester, find.byKey(const Key('results_list')));

      expectClearOfBottomBar(tester, find.byType(MasterResultCard).last);
    });

    testWidgets('the empty state is laid out above it', (tester) async {
      useBottomBarSurface(tester);
      final repo = _MockSearchRepository();
      stub(repo, const <MasterSearchItem>[]);
      await tester.pumpWidget(_host(repo));
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byKey(const Key('results_empty'))).bottom,
        kBottomBarTop,
      );
    });

    testWidgets('the error state is laid out above it', (tester) async {
      useBottomBarSurface(tester);
      final repo = _MockSearchRepository();
      stub(repo, const <MasterSearchItem>[]);
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => throw const UnauthorizedFailure());
      await tester.pumpWidget(_host(repo));
      await tester.pumpAndSettle();

      expect(
        tester.getRect(find.byKey(const Key('results_error'))).bottom,
        kBottomBarTop,
      );
    });
  });

  group('sort control', () {
    /// Hosts the screen with the keepAlive filters controller overridden by an
    /// auth-free seeded double so `_setSort` can read `.notifier` without
    /// touching the production auth-watch.
    Widget hostWithSort(
      _MockSearchRepository repo, {
      SearchFilters seed = const SearchFilters(),
    }) => _host(
      repo,
      favorites: _MockFavoriteRepository(),
      filters: seed,
      extraOverrides: <Object>[
        searchFiltersControllerProvider.overrideWith(
          () => _SeededFiltersController(seed),
        ),
      ],
    );

    testWidgets('the sort pill shows the short name and speaks the full one', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(hostWithSort(repo));
      await tester.pumpAndSettle();

      final l10n = _l10n(tester);
      expect(find.byKey(const Key('results_sort_button')), findsOneWidget);
      expect(find.byIcon(Icons.swap_vert_rounded), findsOneWidget);
      expect(find.text(l10n.searchSortShortRatingDesc), findsOneWidget);
      // The active sort is preserved for screen readers as the Semantics value.
      expect(
        tester.getSemantics(find.byKey(const Key('results_sort_button'))).value,
        l10n.searchSortRatingDesc,
      );
    });

    testWidgets('tapping the sort button opens a sheet with 4 options', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(hostWithSort(repo));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('results_sort_button')));
      await tester.pumpAndSettle();

      for (final SearchSort option in SearchSort.values) {
        expect(find.byKey(Key('sort_option_${option.name}')), findsOneWidget);
      }
    });

    testWidgets('under the shell bottom nav every sort option is tappable and '
        'clear of it', (tester) async {
      useBottomBarSurface(tester);
      // A short phone, where the default 9/16 sheet cap cannot hold four rows.
      const Size short = Size(360, 600);
      tester.view.physicalSize = short;
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(hostWithSort(repo));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('results_sort_button')));
      await tester.pumpAndSettle();

      for (final SearchSort option in SearchSort.values) {
        final Finder row = find.byKey(Key('sort_option_${option.name}'));
        expect(row.hitTestable(), findsOneWidget, reason: option.name);
        expect(
          tester.getRect(row).bottom,
          lessThanOrEqualTo(short.height - kBottomBarSlot),
        );
      }
    });

    testWidgets('selecting a sort option re-queries with the new sort', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      final List<SearchFilters> masterCallFilters = <SearchFilters>[];
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((invocation) async {
        masterCallFilters.add(
          invocation.namedArguments[const Symbol('filters')] as SearchFilters,
        );
        return _page<MasterSearchItem>([_master('m1')]);
      });
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(hostWithSort(repo));
      await tester.pumpAndSettle();

      expect(masterCallFilters.first.sort, SearchSort.ratingDesc);

      await tester.tap(find.byKey(const Key('results_sort_button')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(Key('sort_option_${SearchSort.priceAsc.name}')),
      );
      await tester.pumpAndSettle();

      // A re-keyed family fetch fired with the new ordering.
      expect(masterCallFilters.length, greaterThanOrEqualTo(2));
      expect(masterCallFilters.last.sort, SearchSort.priceAsc);
    });
  });

  // -------------------------------------------------------------------------
  // 2b — phase 761: the header writes to the shared controllers and the page
  // searches with what they say; the count above the first card.
  // -------------------------------------------------------------------------

  group('results header (phase 761)', () {
    const Key field = Key('search_query_field');
    const Key categoryChip = Key('results_filter_chip_category');
    const Key serviceChip = Key('results_filter_chip_service_gel');
    const Key priceChip = Key('results_filter_chip_price');
    const Key count = Key('results_count');

    late _MockSearchRepository repo;
    late List<SearchFilters> masterCalls;
    late List<SearchFilters> salonCalls;

    /// Page 0 of both endpoints; a non-null [gate] holds the answers back.
    Completer<void>? gate;
    bool fail = false;
    int masterTotal = 14;
    int salonTotal = 7;

    setUp(() {
      repo = _MockSearchRepository();
      masterCalls = <SearchFilters>[];
      salonCalls = <SearchFilters>[];
      gate = null;
      fail = false;
      masterTotal = 14;
      salonTotal = 7;
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((invocation) async {
        final SearchFilters f =
            invocation.namedArguments[#filters] as SearchFilters;
        masterCalls.add(f);
        final int total = masterTotal;
        await gate?.future;
        if (fail) throw StateError('down');
        return SearchPage<MasterSearchItem>(
          items: <MasterSearchItem>[
            _master('m1', serviceNames: <String>[f.query ?? 'Гель']),
          ],
          page: 0,
          totalPages: 1,
          totalElements: total,
        );
      });
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((invocation) async {
        salonCalls.add(invocation.namedArguments[#filters] as SearchFilters);
        final int total = salonTotal;
        await gate?.future;
        return SearchPage<SalonSearchItem>(
          items: <SalonSearchItem>[
            _salon('s1', serviceNames: const <String>['Педикюр']),
          ],
          page: 0,
          totalPages: 1,
          totalElements: total,
        );
      });
    });

    /// Pumps the screen with the REAL controllers, filled by [seed] before the
    /// screen mounts.
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      void Function(ProviderContainer c)? seed,
      bool settle = true,
      List<Object> extra = const <Object>[],
      Future<void> Function(ProviderContainer c)? ready,
    }) async {
      final ProviderContainer container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: <Object>[
          ...extra,
          searchRepositoryProvider.overrideWithValue(repo),
          favoriteRepositoryProvider.overrideWithValue(
            _MockFavoriteRepository(),
          ),
          favoriteToggleProvider.overrideWith(
            _AuthFreeFavoriteToggleNotifier.new,
          ),
          approvedCategoriesProvider.overrideWith((ref) async => _categories),
          categoryServiceOptionsProvider(
            'NAILS',
          ).overrideWith((ref) async => _services),
        ].cast(),
      );
      addTearDown(container.dispose);
      await ready?.call(container);
      seed?.call(container);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: _delegates,
            supportedLocales: _locales,
            locale: const Locale('uk'),
            home: SearchResultsScreen(
              initialFilters: container.read(composedSearchFiltersProvider),
            ),
          ),
        ),
      );
      if (settle) await tester.pumpAndSettle();
      return container;
    }

    void seedAll(ProviderContainer c) {
      final SearchFiltersController f = c.read(
        searchFiltersControllerProvider.notifier,
      );
      f.applyPlace(cityId: 'city-kyiv', cityName: 'Київ');
      f.toggleServiceType('NAILS');
      f.setMaxPrice(1500);
      c.read(searchServiceSelectionControllerProvider.notifier).toggle('gel');
    }

    int pairs() {
      expect(salonCalls.length, masterCalls.length);
      return masterCalls.length;
    }

    String countText(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(count)).data!;

    final AppLocalizations uk = lookupAppLocalizations(const Locale('uk'));
    final String short = '${uk.settlementCityPrefix} Львів';
    final String full = '$short, Львівська ${uk.settlementOblastAbbrev}';
    for (final (
          String name,
          String cityName,
          Settlement? saved,
          String? district,
          String shown,
        )
        in <(String, String, Settlement?, String?, String)>[
          ('a picked city', full, null, null, short),
          (
            'a city from the profile',
            full,
            const Settlement(
              id: 'city-lviv',
              name: 'Львів',
              oblastName: 'Львівська',
              settlementType: kSettlementTypeCity,
            ),
            null,
            short,
          ),
          ('a chosen district', full, null, 'Сихівський', 'Сихівський'),
        ]) {
      testWidgets('phase 782: $name reads «$shown» in the place field', (
        tester,
      ) async {
        await pump(
          tester,
          seed: (ProviderContainer c) => c
              .read(searchFiltersControllerProvider.notifier)
              .applyPlace(
                cityId: 'city-lviv',
                cityName: cityName,
                citySettlement: saved,
                districtId: district == null ? null : 'd-1',
                districtName: district,
              ),
        );

        // i18n-finder-ok: fixture data, the whole label
        expect(find.text(shown), findsOneWidget);
        expect(find.text(cityName), findsNothing);
      });
    }

    testWidgets('each change makes exactly one pair of requests', (
      tester,
    ) async {
      final ProviderContainer c = await pump(tester, seed: seedAll);
      expect(pairs(), 1);
      // i18n-finder-ok: fixture data
      expect(find.text('Нігті'), findsOneWidget);
      expect(find.byKey(serviceChip), findsOneWidget);
      // i18n-finder-ok: fixture data
      expect(find.text('Київ'), findsOneWidget);

      await tester.tap(find.byKey(priceChip));
      await tester.pumpAndSettle();
      expect(pairs(), 2);
      expect(masterCalls.last.maxPrice, isNull);

      await tester.tap(find.byKey(const Key('results_place_clear')));
      await tester.pumpAndSettle();
      expect(pairs(), 3);
      expect(masterCalls.last.cityId, isNull);

      c
          .read(searchFiltersControllerProvider.notifier)
          .setSort(SearchSort.priceAsc);
      await tester.pumpAndSettle();
      expect(pairs(), 4);

      await tester.tap(find.byKey(serviceChip));
      await tester.pumpAndSettle();
      expect(pairs(), 5);
      expect(masterCalls.last.serviceTypeSlugs, isEmpty);
    });

    testWidgets('the rating chip stands after the price, counts as a filter; '
        'its cross searches once without it (phase 767)', (tester) async {
      const Key ratingChip = Key('results_filter_chip_rating');
      await pump(
        tester,
        seed: (ProviderContainer c) {
          c.read(searchFiltersControllerProvider.notifier)
            ..setMaxPrice(1500)
            ..setMinRating(4.5);
        },
      );
      final AppLocalizations l10n = _l10n(tester);
      expect(pairs(), 1);
      expect(masterCalls.last.minRating, 4.5);
      expect(salonCalls.last.minRating, 4.5);
      expect(
        find.descendant(
          of: find.byKey(ratingChip),
          matching: find.text(l10n.searchRatingChip(ratingText(4.5, 'uk'))),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.byKey(ratingChip)).dx,
        greaterThan(tester.getTopRight(find.byKey(priceChip)).dx),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('results_active_filter_count')))
            .data,
        '(2)',
      );

      await tester.ensureVisible(find.byKey(ratingChip));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ratingChip));
      await tester.pumpAndSettle();

      expect(pairs(), 2);
      expect(masterCalls.last.minRating, isNull);
      expect(salonCalls.last.minRating, isNull);
      expect(masterCalls.last.maxPrice, 1500);
      expect(find.byKey(ratingChip), findsNothing);
    });

    testWidgets('the category chip removes its services, in one search', (
      tester,
    ) async {
      final ProviderContainer c = await pump(tester, seed: seedAll);

      await tester.tap(find.byKey(categoryChip));
      await tester.pumpAndSettle();

      expect(pairs(), 2);
      expect(masterCalls.last.categoryKey, isNull);
      expect(masterCalls.last.serviceTypeSlugs, isEmpty);
      expect(c.read(searchServiceSelectionControllerProvider), isEmpty);
      expect(find.byKey(serviceChip), findsNothing);
    });

    testWidgets('two changes in one step make one search with both', (
      tester,
    ) async {
      final ProviderContainer c = await pump(tester, seed: seedAll);
      final SearchFiltersController f = c.read(
        searchFiltersControllerProvider.notifier,
      );

      f.applyPlace();
      f.setPriceRange();
      await tester.pumpAndSettle();

      expect(pairs(), 2);
      expect(masterCalls.last.cityId, isNull);
      expect(masterCalls.last.maxPrice, isNull);
    });

    testWidgets('typing searches nothing, the search key searches once', (
      tester,
    ) async {
      final ProviderContainer c = await pump(tester);

      await tester.enterText(find.byKey(field), 'манікюр');
      await tester.pump();
      expect(pairs(), 1);
      expect(c.read(searchQueryDraftControllerProvider), 'манікюр');
      expect(c.read(searchFiltersControllerProvider).query, isNull);

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(pairs(), 2);
      expect(masterCalls.last.query, 'манікюр');

      // Clearing searches at once.
      await tester.tap(find.byKey(const Key('search_query_clear')));
      await tester.pumpAndSettle();
      expect(pairs(), 3);
      expect(masterCalls.last.query, isNull);
    });

    // Phase 778 D3: suggestions from the first letter, the message only after
    // the search key.
    for (final String term in <String>['м', 'ма']) {
      testWidgets('«$term»: suggestions, no message until the search key, no '
          'request', (tester) async {
        await pump(
          tester,
          extra: <Object>[
            searchSuggestionsProvider.overrideWith(_ManySuggestions.new),
          ],
        );
        const Key message = Key('search_query_min_length_hint');
        const Key list = Key('search_suggestion_list');

        await tester.showKeyboard(find.byKey(field));
        await tester.enterText(find.byKey(field), term);
        await tester.pump();
        expect(find.byKey(list), findsOneWidget);
        expect(find.byKey(message), findsNothing);

        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.byKey(message), findsOneWidget);
        // The keyboard is gone with the search key, and the list with it.
        expect(find.byKey(list), findsNothing);
        expect(pairs(), 1);

        // It comes back with the next tap in the field, under the message.
        await tester.tap(find.byKey(field));
        await tester.pumpAndSettle();
        expect(find.byKey(message), findsOneWidget);
        expect(find.byKey(list), findsOneWidget);
      });
    }

    testWidgets('two letters with nothing found: nothing while typing', (
      tester,
    ) async {
      await pump(tester);
      await tester.enterText(find.byKey(field), 'щщ');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('results_search_overlay')), findsNothing);
      expect(pairs(), 1);
    });

    testWidgets('back closes the message first', (tester) async {
      await pump(tester);
      await tester.enterText(find.byKey(field), 'щщ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('search_query_min_length_hint')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('results_back_button')));
      await tester.pump();

      expect(
        find.byKey(const Key('search_query_min_length_hint')),
        findsNothing,
      );
    });

    group('a text given up (phase 778 D10, D12)', () {
      const Key message = Key('search_query_min_length_hint');
      const Key list = Key('search_suggestion_list');

      String text(WidgetTester tester) =>
          tester.widget<TextField>(find.byKey(field)).controller!.text;

      Future<ProviderContainer> searched(
        WidgetTester tester, {
        bool suggestions = true,
        bool first = true,
      }) async {
        final ProviderContainer c = await pump(
          tester,
          extra: <Object>[
            if (suggestions)
              searchSuggestionsProvider.overrideWith(_ManySuggestions.new),
          ],
          seed: first
              ? (ProviderContainer c) => c
                    .read(searchFiltersControllerProvider.notifier)
                    .setQuery('мас')
              : null,
        );
        expect(pairs(), 1);
        return c;
      }

      Future<void> type(WidgetTester tester, String value) async {
        await tester.showKeyboard(find.byKey(field));
        await tester.enterText(find.byKey(field), value);
        await tester.pumpAndSettle();
      }

      void expectSearched(
        WidgetTester tester,
        ProviderContainer c,
        String value,
      ) {
        expect(text(tester), value);
        expect(c.read(searchQueryDraftControllerProvider), value);
        expect(find.byKey(message), findsNothing);
        expect(pairs(), 1);
      }

      Future<void> priceSort(WidgetTester tester) async {
        await tester.tap(find.byKey(const Key('results_sort_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(Key('sort_option_${SearchSort.priceAsc.name}')),
        );
        await tester.pumpAndSettle();
      }

      final Map<String, Future<void> Function(WidgetTester)> ways =
          <String, Future<void> Function(WidgetTester)>{
            'the arrow': (WidgetTester t) =>
                t.tap(find.byKey(const Key('results_back_button'))),
            'system back': (WidgetTester t) async {
              await t.binding.handlePopRoute();
            },
            'a tap beside the list': (WidgetTester t) => t.tapAt(
              t
                      .getRect(find.byKey(const Key('results_search_overlay')))
                      .bottomLeft +
                  const Offset(4, -4),
            ),
          };
      for (final MapEntry<String, Future<void> Function(WidgetTester)> way
          in ways.entries) {
        for (final bool submit in <bool>[true, false]) {
          testWidgets('«ма»${submit ? ' and the search key' : ''}, closed by '
              '${way.key}: the searched text is back, no request', (
            tester,
          ) async {
            final ProviderContainer c = await searched(tester);
            await type(tester, 'ма');
            if (submit) {
              await tester.testTextInput.receiveAction(TextInputAction.search);
              await tester.pumpAndSettle();
              expect(find.byKey(message), findsOneWidget);
            }

            await way.value(tester);
            await tester.pumpAndSettle();

            expectSearched(tester, c, 'мас');
            await priceSort(tester);
            expect(pairs(), 2);
            expect(masterCalls.last.query, 'мас');
          });
        }
      }

      testWidgets('5 letters, suggestions closed: the searched text', (
        tester,
      ) async {
        final ProviderContainer c = await searched(tester);
        await type(tester, 'масаж');

        await tester.tap(find.byKey(const Key('results_back_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(list), findsNothing);
        expectSearched(tester, c, 'мас');
      });

      testWidgets('a first search without text: the field is empty again', (
        tester,
      ) async {
        final ProviderContainer c = await searched(tester, first: false);
        await type(tester, 'ма');

        await tester.tap(find.byKey(const Key('results_back_button')));
        await tester.pumpAndSettle();

        expectSearched(tester, c, '');
      });

      testWidgets('2 letters, then the sort pill: the searched text', (
        tester,
      ) async {
        final ProviderContainer c = await searched(tester, suggestions: false);
        await type(tester, 'ма');

        await priceSort(tester);

        expect(text(tester), 'мас');
        expect(c.read(searchQueryDraftControllerProvider), 'мас');
        expect(pairs(), 2);
        expect(masterCalls.last.query, 'мас');
      });

      testWidgets('a name without suggestions, then a new sort: one search '
          'with both', (tester) async {
        final ProviderContainer c = await searched(tester, suggestions: false);
        await type(tester, 'петро');

        await priceSort(tester);

        expect(pairs(), 2);
        expect(masterCalls.last.query, 'петро');
        expect(masterCalls.last.sort, SearchSort.priceAsc);
        expect(c.read(searchFiltersControllerProvider).query, 'петро');
        expect(text(tester), 'петро');
      });

      testWidgets('the searched text typed back, then a new sort: the sort '
          'applies, one search', (tester) async {
        await searched(tester, suggestions: false);
        await type(tester, 'ма');
        await tester.enterText(find.byKey(field), 'мас');
        await tester.pump();

        await priceSort(tester);

        expect(pairs(), 2);
        expect(masterCalls.last.query, 'мас');
        expect(masterCalls.last.sort, SearchSort.priceAsc);
      });

      testWidgets('leaving with 2 letters: draft and query are the searched '
          'text', (tester) async {
        final ProviderContainer c = await searched(tester, suggestions: false);
        await type(tester, 'ма');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(c.read(searchQueryDraftControllerProvider), 'мас');
        expect(c.read(searchFiltersControllerProvider).query, 'мас');
      });

      // The draft is emptied by a session end in the same step as the close:
      // nothing of the old account may come back into it.
      for (final MapEntry<String, void Function(WidgetTester)> way
          in <String, void Function(WidgetTester)>{
            'the overlay is closed': (WidgetTester t) => t
                .widget<GestureDetector>(
                  find.byKey(const Key('results_search_overlay')),
                )
                .onTap!(),
            'the field loses focus': (WidgetTester t) => t
                .widget<ResultsSearchHeader>(find.byType(ResultsSearchHeader))
                .onQueryFocusChange(false),
          }.entries) {
        testWidgets('sign-out, then ${way.key} with 2 letters: the draft stays '
            'empty', (tester) async {
          final SettableAuthNotifier auth = SettableAuthNotifier(harnessUser());
          final ProviderContainer c = await pump(
            tester,
            extra: <Object>[
              authProvider.overrideWith(() => auth),
              searchSuggestionsProvider.overrideWith(_ManySuggestions.new),
            ],
            ready: (ProviderContainer c) => c.read(authProvider.future),
            seed: (ProviderContainer c) => c
                .read(searchFiltersControllerProvider.notifier)
                .setQuery('мас'),
          );
          await type(tester, 'ма');

          auth.signOut();
          way.value(tester);
          await tester.pumpAndSettle();

          expect(c.read(searchQueryDraftControllerProvider), isEmpty);
          expect(c.read(searchFiltersControllerProvider).query, isNull);
        });
      }

      testWidgets('the draft emptied before the carried text is written: it '
          'is not written', (tester) async {
        final ProviderContainer c = await searched(tester, suggestions: false);
        await type(tester, 'петро');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        // Registered after the page's own listener: runs between it and its
        // deferred write.
        c.listen<SearchFilters>(
          composedSearchFiltersProvider,
          (_, _) =>
              c.read(searchQueryDraftControllerProvider.notifier).setDraft(''),
        );

        c
            .read(searchFiltersControllerProvider.notifier)
            .setSort(SearchSort.priceAsc);
        await tester.pumpAndSettle();

        expect(c.read(searchQueryDraftControllerProvider), isEmpty);
        expect(c.read(searchFiltersControllerProvider).query, 'мас');
        expect(masterCalls.map((SearchFilters f) => f.query), <String>['мас']);
      });

      for (final (double width, double scale) in <(double, double)>[
        (320, 1.0),
        (360, 1.0),
        (320, 1.3),
        (360, 1.3),
      ]) {
        testWidgets('the message panel covers the pill row at '
            '${width.toInt()} dp, text $scale (D12)', (tester) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await searched(tester, suggestions: false);
          await type(tester, 'ма');
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.pumpAndSettle();

          final Finder panel = find.ancestor(
            of: find.byKey(message),
            matching: find.byType(NeumorphicCard),
          );
          expect(panel, findsOneWidget);
          final Rect covered = tester.getRect(panel);
          final Rect pill = tester.getRect(
            find.byKey(const Key('results_place')),
          );
          expect(covered.top, lessThanOrEqualTo(pill.top));
          expect(covered.bottom, greaterThanOrEqualTo(pill.bottom));
          expect(tester.takeException(), isNull);
        });
      }
    });

    testWidgets('a text not searched yet is applied when the page is left', (
      tester,
    ) async {
      final ProviderContainer c = await pump(tester);
      await tester.enterText(find.byKey(field), 'педикюр');
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(c.read(searchFiltersControllerProvider).query, 'педикюр');
    });

    testWidgets('a late answer of an older search is dropped', (tester) async {
      final ProviderContainer c = await pump(tester);
      final SearchFiltersController f = c.read(
        searchFiltersControllerProvider.notifier,
      );
      final Completer<void> slow = Completer<void>();
      gate = slow;
      masterTotal = 100;
      f.setQuery('стара');
      await tester.pump();
      await tester.pump();

      gate = null;
      masterTotal = 2;
      f.setQuery('нова');
      await tester.pumpAndSettle();
      slow.complete();
      await tester.pumpAndSettle();

      // i18n-finder-ok: fixture data
      expect(find.text('нова'), findsWidgets);
      // i18n-finder-ok: fixture data
      expect(find.text('стара'), findsNothing);
      expect(countText(tester), _l10n(tester).searchResultsFound(9));
    });

    testWidgets('a failed new search shows the retry state, no number', (
      tester,
    ) async {
      final ProviderContainer c = await pump(tester);
      fail = true;
      c
          .read(searchFiltersControllerProvider.notifier)
          .setSort(SearchSort.priceAsc);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_error')), findsOneWidget);
      expect(find.byKey(count), findsNothing);
    });

    testWidgets('the number is the sum of both totals, above the first card, '
        'and read before it', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pump(tester);
      final String text = _l10n(tester).searchResultsFound(21);

      expect(countText(tester), text);
      expect(
        tester.getRect(find.byKey(count)).bottom,
        lessThan(tester.getRect(find.byType(MasterResultCard)).top),
      );
      final List<String> read = <String>[
        for (final SemanticsNode n
            in tester.semantics.simulatedAccessibilityTraversal())
          n.getSemanticsData().label,
      ];
      expect(
        read.indexOf(text),
        allOf(
          greaterThanOrEqualTo(0),
          lessThan(read.indexWhere((String l) => l.contains('Іванюк'))),
        ),
      );
      handle.dispose();
    });

    testWidgets(
      'old number with the old cards while a new search is held back, '
      'then both new',
      (tester) async {
        final ProviderContainer c = await pump(tester);
        final Completer<void> slow = Completer<void>();
        gate = slow;
        masterTotal = 1;
        salonTotal = 2;
        c
            .read(searchFiltersControllerProvider.notifier)
            .setSort(SearchSort.priceAsc);
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const Key('results_refreshing_bar')), findsOneWidget);
        expect(countText(tester), _l10n(tester).searchResultsFound(21));

        slow.complete();
        await tester.pumpAndSettle();
        expect(countText(tester), _l10n(tester).searchResultsFound(3));
      },
    );

    testWidgets('no number in the skeleton or the empty state', (tester) async {
      final Completer<void> slow = Completer<void>();
      gate = slow;
      await pump(tester, settle: false);
      await tester.pump();
      expect(find.byKey(const Key('results_skeleton')), findsOneWidget);
      expect(find.byKey(count), findsNothing);
      slow.complete();
      await tester.pumpAndSettle();

      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      ProviderScope.containerOf(
        tester.element(find.byType(SearchResultsScreen)),
      ).invalidate(searchResultsProvider(const SearchFilters()));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('results_empty')), findsOneWidget);
      expect(find.byType(ResultsCountRow), findsNothing);
    });

    testWidgets('the number scrolls away with the list', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 360));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pump(tester);
      final double top = tester.getRect(find.byKey(count)).top;

      await tester.drag(
        find.byKey(const Key('results_list')),
        const Offset(0, -80),
      );
      await tester.pumpAndSettle();

      expect(tester.getRect(find.byKey(count)).top, lessThan(top));
    });

    // Failure case «Logout»: the next user starts empty, also when the typed
    // text was never searched and the page is left in the same step.
    for (final bool sameStep in <bool>[false, true]) {
      testWidgets('logout with a typed, unsubmitted text: draft, query and '
          'place are empty (page left '
          '${sameStep ? 'in the same step' : 'a frame later'})', (
        tester,
      ) async {
        final SettableAuthNotifier auth = SettableAuthNotifier(harnessUser());
        final ProviderContainer c = await pump(
          tester,
          extra: <Object>[authProvider.overrideWith(() => auth)],
          // The session settles first: the controllers reset when it changes.
          ready: (ProviderContainer c) => c.read(authProvider.future),
          seed: seedAll,
        );
        await tester.enterText(find.byKey(field), 'педикюр');
        await tester.pump();
        expect(c.read(searchQueryDraftControllerProvider), 'педикюр');
        expect(c.read(searchFiltersControllerProvider).cityId, 'city-kyiv');

        auth.signOut();
        if (!sameStep) await tester.pump();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(c.read(searchQueryDraftControllerProvider), isEmpty);
        expect(c.read(searchFiltersControllerProvider).query, isNull);
        expect(c.read(searchFiltersControllerProvider).cityId, isNull);
        expect(c.read(searchFilterLabelsControllerProvider).cityName, isNull);
      });
    }

    // Failure case «Keyboard open at 320 dp».
    testWidgets('320 dp with the keyboard open: the suggestions end above it '
        'and the last one can be scrolled to', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        extra: <Object>[
          searchSuggestionsProvider.overrideWith(_ManySuggestions.new),
        ],
      );
      await tester.showKeyboard(find.byKey(field));
      await tester.enterText(find.byKey(field), 'ман');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();

      const Key last = Key('search_suggestion_service_s11');
      final Finder list = find.byKey(const Key('results_search_overlay'));
      expect(tester.getRect(list).bottom, lessThanOrEqualTo(340));
      expect(tester.getRect(find.byKey(last)).bottom, greaterThan(340));
      await tester.ensureVisible(find.byKey(last));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(last)).bottom, lessThanOrEqualTo(340));
    });

    // Moved from phase 760 D14: the services line follows the SHOWN search.
    for (final (String name, Key chip) in <(String, Key)>[
      ('its chip', serviceChip),
      ('the category chip', categoryChip),
    ]) {
      testWidgets('one service removed by $name: old cards keep no services '
          'line until the answer comes', (tester) async {
        await pump(tester, seed: seedAll);
        // i18n-finder-ok: fixture data
        expect(find.text('Гель'), findsNothing);
        // i18n-finder-ok: fixture data
        expect(find.text('Педикюр'), findsNothing);
        final Completer<void> slow = Completer<void>();
        gate = slow;

        await tester.tap(find.byKey(chip));
        await tester.pump();
        await tester.pump();

        expect(find.byType(MasterResultCard), findsOneWidget);
        expect(find.byType(SalonResultCard), findsOneWidget);
        // i18n-finder-ok: fixture data
        expect(find.text('Гель'), findsNothing);
        // i18n-finder-ok: fixture data
        expect(find.text('Педикюр'), findsNothing);

        slow.complete();
        await tester.pumpAndSettle();
        // i18n-finder-ok: fixture data
        expect(find.text('Гель'), findsOneWidget);
        // i18n-finder-ok: fixture data
        expect(find.text('Педикюр'), findsOneWidget);
      });
    }
  });

  // -------------------------------------------------------------------------
  // 3 — top-bar filter button (SVG icon) + active-filter «(N)» count badge
  //
  // The applied-filters chip ROW was replaced by an SVG funnel filter button
  // (`results_filter_button`, rendering `AppIcon(BeauticaAssetIcons.filter)`
  // inside NeumorphicIconButton) and an active-filter «(N)» count badge
  // (`results_active_filter_count`) beside it. These tests pin: the SVG (not the
  // old `Icons.tune_rounded`) renders; the badge is ABSENT at 0 facets and
  // PRESENT showing the exact count + a11y label when facets are set; and the
  // button still pops back to the filters screen.
  // -------------------------------------------------------------------------

  group('top bar — filter button + active-filter badge', () {
    /// Stubs both endpoints to one master so the data state (and the top bar)
    /// settle synchronously.
    void stubOneMaster(_MockSearchRepository repo) {
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
    }

    testWidgets('the filter button renders the SVG AppIcon, not the old '
        'Icons.tune_rounded', (tester) async {
      final repo = _MockSearchRepository();
      stubOneMaster(repo);

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      // The funnel SVG lives inside the keyed filter button…
      expect(
        find.descendant(
          of: find.byKey(const Key('results_filter_button')),
          matching: find.byType(AppIcon),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('results_filter_button')),
          matching: find.byType(SvgPicture),
        ),
        findsOneWidget,
      );
      // …and the obsolete Material glyph is gone everywhere on the screen.
      expect(find.byIcon(Icons.tune_rounded), findsNothing);
    });

    testWidgets('the «(N)» count badge is ABSENT when no facets are active', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      stubOneMaster(repo);

      // Default filters → activeFilterCount == 0 → no badge.
      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('results_active_filter_count')),
        findsNothing,
      );
    });

    testWidgets('the «(N)» count badge shows the exact facet count + a11y label '
        'when facets are active', (tester) async {
      final repo = _MockSearchRepository();
      stubOneMaster(repo);

      // Three distinct facets: city + category + price band → «(3)».
      const filters = SearchFilters(
        cityId: 'city-kyiv',
        categoryKey: 'NAILS',
        minPrice: 200,
      );
      expect(
        filters.activeFilterCount,
        3,
        reason: 'guard the fixture: the three facets must total 3',
      );

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository(), filters: filters),
      );
      await tester.pumpAndSettle();

      final Finder badge = find.byKey(const Key('results_active_filter_count'));
      expect(badge, findsOneWidget);
      // The visible label is a parenthesised digit (no translatable copy).
      expect(tester.widget<Text>(badge).data, '(3)');
      // The screen-reader label routes through the pluralised l10n key. Read the
      // wrapping Semantics widget's own `label` (the merged SemanticsNode also
      // folds in the visible «(3)» digit child, so assert the source property).
      final Semantics badgeSemantics = tester.widget<Semantics>(
        find.ancestor(of: badge, matching: find.byType(Semantics)).first,
      );
      expect(
        badgeSemantics.properties.label,
        _l10n(tester).searchResultsActiveFilters(3),
      );
    });

    testWidgets('tapping the filter button pops back to the filters screen', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      stubOneMaster(repo);

      final router = GoRouter(
        initialLocation: '/filters',
        routes: <RouteBase>[
          GoRoute(
            path: '/filters',
            builder: (_, _) => const Scaffold(key: Key('filters_stub')),
          ),
          GoRoute(
            path: '/results',
            builder: (_, _) =>
                const SearchResultsScreen(initialFilters: SearchFilters()),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          retry: beauticaProviderRetry,
          // ignore: avoid_dynamic_calls
          overrides: <Object>[
            searchRepositoryProvider.overrideWithValue(repo),
            favoriteRepositoryProvider.overrideWithValue(
              _MockFavoriteRepository(),
            ),
            favoriteToggleProvider.overrideWith(
              _AuthFreeFavoriteToggleNotifier.new,
            ),
          ].cast(),
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: _delegates,
            supportedLocales: _locales,
            locale: const Locale('uk'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Push the results screen onto the filters route so a pop has somewhere
      // to land (canPop() == true). Don't await the push future (it completes
      // only when the pushed route pops) — drive the frame with pumpAndSettle.
      unawaited(router.push('/results'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('client-search-results')), findsOneWidget);

      await tester.tap(find.byKey(const Key('results_filter_button')));
      await tester.pumpAndSettle();

      // The open-filters action popped back to the still-populated filters
      // screen (the keepAlive controllers hold the selection there).
      expect(find.byKey(const Key('filters_stub')), findsOneWidget);
      expect(find.byKey(const Key('client-search-results')), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  // 4 — infinite scroll / loadMore
  // -------------------------------------------------------------------------

  group('loadMore', () {
    testWidgets('scrolling to the end fetches page 1 and appends it', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      // Page 0: a full page of masters (well past one viewport) with another
      // page available.
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>(
          List<MasterSearchItem>.generate(20, (i) => _master('m$i')),
          totalPages: 2,
        ),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      // Page 1: the second master page (last page).
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>(
          <MasterSearchItem>[_master('m99')],
          page: 1,
          totalPages: 2,
        ),
      );

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      // Page-1 has not been requested yet (only the first-page fetch fired).
      verifyNever(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      );

      // Scroll to the end → the controller crosses the load-more threshold and
      // fires loadMore(). Jump the controller straight to the bottom so the
      // _onScroll listener fires deterministically (a single drag can fall
      // short of the threshold). Pump a few discrete frames (NOT
      // pumpAndSettle: the in-flight bottom CircularProgressIndicator animates
      // forever, so a settle would time out while it is briefly on screen).
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find.descendant(
          of: find.byKey(const Key('results_list')),
          matching: find.byType(Scrollable),
        ),
      );
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      verify(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).called(1);
      // Both endpoints are now spent → the trailing spinner slot is gone.
      expect(find.byKey(const Key('results_load_more_spinner')), findsNothing);
      // Page 1's row was appended to the model — re-jump to the (new) bottom
      // to bring the lazily-built m99 card into view and assert it rendered.
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      expect(find.byKey(const Key('favorite_master_m99')), findsOneWidget);
    });

    // Phase 785 D17 — the list ends with the free space of the bottom bar, so
    // that space is added to the 320 dp lead.
    testWidgets(
      'a bottom inset of 100 moves the threshold to 420 from the end',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(800, 600);
        tester.view.padding = const FakeViewPadding(bottom: 100);
        tester.view.viewPadding = const FakeViewPadding(bottom: 100);
        addTearDown(tester.view.reset);
        final repo = _MockSearchRepository();
        when(
          () => repo.searchMasters(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer(
          (_) async => _page<MasterSearchItem>(
            List<MasterSearchItem>.generate(20, (i) => _master('m$i')),
            totalPages: 2,
          ),
        );
        when(
          () => repo.searchSalons(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
        when(
          () => repo.searchMasters(
            filters: any(named: 'filters'),
            page: 1,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer(
          (_) async =>
              _page<MasterSearchItem>(const [], page: 1, totalPages: 2),
        );

        await tester.pumpWidget(
          _host(repo, favorites: _MockFavoriteRepository()),
        );
        await tester.pumpAndSettle();
        final ScrollPosition position = tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byKey(const Key('results_list')),
                matching: find.byType(Scrollable),
              ),
            )
            .position;

        // The lazy list estimates its end: repeat until the distance holds.
        Future<void> scrollToFromEnd(double distance) async {
          for (int i = 0; i < 4; i++) {
            position.jumpTo(position.maxScrollExtent - distance);
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(position.extentAfter, closeTo(distance, 1));
        }

        void verifyPage1(int calls) {
          final verification = calls == 0 ? verifyNever : verify;
          final result = verification(
            () => repo.searchMasters(
              filters: any(named: 'filters'),
              page: 1,
              cancelToken: any(named: 'cancelToken'),
            ),
          );
          if (calls > 0) result.called(calls);
        }

        await scrollToFromEnd(440);
        verifyPage1(0);

        await scrollToFromEnd(400);
        await tester.pump(const Duration(milliseconds: 16));
        verifyPage1(1);
      },
    );

    testWidgets('a first page that does not fill the viewport loads the next '
        'page with NO scroll', (tester) async {
      final repo = _MockSearchRepository();
      // Page 0: ONE card on the default 800x600 surface (maxScrollExtent 0),
      // with another page available — no scroll can ever happen.
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>(<MasterSearchItem>[
          _master('m1'),
        ], totalPages: 2),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>(
          <MasterSearchItem>[_master('m2')],
          page: 1,
          totalPages: 2,
        ),
      );

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      // Discrete pumps (the trailing spinner animates forever) — and NO drag
      // or jumpTo anywhere in this test.
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      verify(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).called(1);
      expect(find.byKey(const Key('results_load_more_spinner')), findsNothing);
      expect(find.byKey(const Key('favorite_master_m2')), findsOneWidget);
    });

    testWidgets('a FAILED load-more does not loop: page 1 is requested exactly '
        'once', (tester) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>(<MasterSearchItem>[
          _master('m1'),
        ], totalPages: 2),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenThrow(const NetworkFailure());

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      // Discrete pumps spanning many frames/timers; no scroll anywhere.
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      verify(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).called(1);
    });

    /// Masters and salons both have a second page; [second] answers it.
    _MockSearchRepository twoPages(
      Future<SearchPage<MasterSearchItem>> Function() second,
    ) {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>(
          List<MasterSearchItem>.generate(20, (i) => _master('m$i')),
          totalPages: 2,
        ),
      );
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) => second());
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<SalonSearchItem>(const [], totalPages: 1),
      );
      return repo;
    }

    ScrollPosition listPosition(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const Key('results_list')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    testWidgets('a next page does not rebuild the header', (tester) async {
      final Completer<void> gate = Completer<void>();
      final repo = twoPages(() async {
        await gate.future;
        return _page<MasterSearchItem>(
          <MasterSearchItem>[_master('m99')],
          page: 1,
          totalPages: 2,
        );
      });
      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();
      final Widget header = tester.widget(find.byType(ResultsSearchHeader));

      final ScrollPosition position = listPosition(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      // In flight.
      expect(tester.widget(find.byType(ResultsSearchHeader)), same(header));
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_load_more_spinner')), findsNothing);
      expect(tester.widget(find.byType(ResultsSearchHeader)), same(header));
    });

    testWidgets('after a failed next page only a NEW drag asks again', (
      tester,
    ) async {
      int asked = 0;
      final repo = twoPages(() async {
        asked++;
        throw const NetworkFailure();
      });
      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();
      final ScrollPosition position = listPosition(tester);
      position.jumpTo(position.maxScrollExtent - 400);
      await tester.pump();
      expect(asked, 0);

      Future<void> frames() async {
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      final Offset middle = tester.getCenter(
        find.byKey(const Key('results_list')),
      );
      final TestGesture first = await tester.startGesture(middle);
      for (int i = 0; i < 8; i++) {
        await first.moveBy(const Offset(0, -30));
        await frames();
      }
      await first.up();
      await frames();
      expect(asked, 1);

      // Scroll ticks with no new drag behind them ask nothing.
      position.jumpTo(position.maxScrollExtent - 10);
      position.jumpTo(position.maxScrollExtent);
      await frames();
      expect(asked, 1);

      // A new drag, even one that moves nothing at the very end.
      await tester.drag(
        find.byKey(const Key('results_list')),
        const Offset(0, -60),
      );
      await frames();
      expect(asked, 2);
    });

    testWidgets('a last-page list shows no load-more spinner', (tester) async {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([_master('m1')], totalPages: 1),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_load_more_spinner')), findsNothing);
      // No page-1 fetch is ever issued on a single-page result.
      verifyNever(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 1,
          cancelToken: any(named: 'cancelToken'),
        ),
      );
    });
  });

  // -------------------------------------------------------------------------
  // 5 — favorite heart
  // -------------------------------------------------------------------------

  group('favorite heart', () {
    Future<void> pumpOneMaster(
      WidgetTester tester,
      _MockSearchRepository repo,
      _MockFavoriteRepository favorites,
    ) async {
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      await tester.pumpWidget(_host(repo, favorites: favorites));
      await tester.pumpAndSettle();
    }

    testWidgets('tapping the heart optimistically flips to filled', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      final favorites = _MockFavoriteRepository();
      when(() => favorites.add(any())).thenAnswer((_) async {});
      await pumpOneMaster(tester, repo, favorites);

      // Starts unfilled.
      expect(
        find.descendant(
          of: find.byKey(const Key('favorite_master_m1')),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('favorite_master_m1')));
      await tester.pump();

      // Optimistic flip is visible before the await settles.
      expect(
        find.descendant(
          of: find.byKey(const Key('favorite_master_m1')),
          matching: find.byIcon(Icons.favorite_rounded),
        ),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      verify(
        () => favorites.add(
          const FavoriteTarget(type: FavoriteTargetType.master, id: 'm1'),
        ),
      ).called(1);
    });

    testWidgets('a second tap removes (idempotent add→remove round-trip)', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      final favorites = _MockFavoriteRepository();
      when(() => favorites.add(any())).thenAnswer((_) async {});
      when(() => favorites.remove(any())).thenAnswer((_) async {});
      await pumpOneMaster(tester, repo, favorites);

      await tester.tap(find.byKey(const Key('favorite_master_m1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('favorite_master_m1')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('favorite_master_m1')),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
        findsOneWidget,
      );
      verify(() => favorites.add(any())).called(1);
      verify(() => favorites.remove(any())).called(1);
    });

    testWidgets('a repo failure reverts the flag and shows a snackbar', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      final favorites = _MockFavoriteRepository();
      when(() => favorites.add(any())).thenThrow(const NetworkFailure());
      await pumpOneMaster(tester, repo, favorites);

      await tester.tap(find.byKey(const Key('favorite_master_m1')));
      await tester.pump(); // optimistic fill
      await tester.pump(); // add() rejects, mounts the VelvetSnack
      await pumpVelvetSnackIn(tester); // entrance animation to completion

      // Reverted to the outlined heart.
      expect(
        find.descendant(
          of: find.byKey(const Key('favorite_master_m1')),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
        findsOneWidget,
      );
      // VelvetSnack lives on the root overlay — a SIBLING of the routed
      // screen, never a descendant (see velvet_snack_matchers.dart header).
      expect(find.byType(VelvetSnack), findsOneWidget);

      await pumpPastVelvetSnack(tester); // drain the dwell Timer
    });

    testWidgets('toggling one heart does not flip an unrelated card heart', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      final favorites = _MockFavoriteRepository();
      when(() => favorites.add(any())).thenAnswer((_) async {});
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer(
        (_) async => _page<MasterSearchItem>([_master('m1'), _master('m2')]),
      );
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      await tester.pumpWidget(_host(repo, favorites: favorites));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('favorite_master_m1')));
      await tester.pumpAndSettle();

      // m1 is now filled, m2 untouched (per-target select scope).
      expect(
        find.descendant(
          of: find.byKey(const Key('favorite_master_m1')),
          matching: find.byIcon(Icons.favorite_rounded),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('favorite_master_m2')),
          matching: find.byIcon(Icons.favorite_border_rounded),
        ),
        findsOneWidget,
      );
    });
  });

  // -------------------------------------------------------------------------
  // 6 — card-body navigation GUARD (Phase 13.5 / 13.6 routes NOT registered)
  //
  // The result-card body used to wrap NeumorphicCard in
  //   Semantics(button: true, child: GestureDetector(onTap: () => context.push(
  //     RouteNames.masterPublicProfile/salonPublicProfile(id))))
  // pushing /masters/:id and /salons/:id — routes that are NOT registered, so a
  // tap threw GoException → "Page Not Found". The guard removed that onTap: the
  // card body is now an inert, non-navigating Semantics(label: name) until the
  // public-profile routes ship.
  //
  // Master card (Phase 13.5): /masters/:id IS registered, so the card body
  // navigates on tap — the test asserts the push reaches the stub route and
  // `pushedLocation == '/masters/m1'`. The favourite heart stays interactive
  // and navigates nowhere — asserted as the isolation control so body-tap
  // navigation cannot leak through the heart.
  //
  // Salon card (TODO 13.6): /salons/:id is NOT yet registered, so the salon
  // card body must NOT navigate; that test stays guarded until 13.6 flips it.
  // -------------------------------------------------------------------------

  group('card nav guard', () {
    testWidgets(
      'tapping the master card body navigates to /masters/:id; the heart still '
      'works independently',
      (tester) async {
        final repo = _MockSearchRepository();
        when(
          () => repo.searchMasters(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => _page<MasterSearchItem>([_master('m1')]));
        when(
          () => repo.searchSalons(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => _page<SalonSearchItem>(const []));

        final favorites = _MockFavoriteRepository();
        when(() => favorites.add(any())).thenAnswer((_) async {});

        // A stub /masters/:id route records any push. Tapping the card body
        // pushes the public-profile route (Phase 13.5), reaching this stub.
        String? pushedLocation;
        final router = GoRouter(
          initialLocation: '/results',
          routes: <RouteBase>[
            GoRoute(
              path: '/results',
              builder: (_, _) =>
                  const SearchResultsScreen(initialFilters: SearchFilters()),
            ),
            GoRoute(
              path: '/masters/:id',
              builder: (BuildContext context, GoRouterState state) {
                pushedLocation = state.uri.toString();
                return const Scaffold(key: Key('master_profile_stub'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            // ignore: avoid_dynamic_calls
            overrides: <Object>[
              searchRepositoryProvider.overrideWithValue(repo),
              favoriteRepositoryProvider.overrideWithValue(favorites),
              favoriteToggleProvider.overrideWith(
                _AuthFreeFavoriteToggleNotifier.new,
              ),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: _delegates,
              supportedLocales: _locales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // POSITIVE CONTROL FIRST: the favourite heart INSIDE the card is
        // interactive and navigates nowhere — proving body-tap navigation does
        // not leak through the heart. Tap the heart before the body so the
        // results screen is still mounted.
        await tester.tap(find.byKey(const Key('favorite_master_m1')));
        await tester.pumpAndSettle();
        verify(
          () => favorites.add(
            const FavoriteTarget(type: FavoriteTargetType.master, id: 'm1'),
          ),
        ).called(1);
        // The heart tap did NOT navigate: still on the results screen.
        expect(find.byKey(const Key('master_profile_stub')), findsNothing);
        expect(pushedLocation, isNull);
        expect(find.byType(MasterResultCard), findsOneWidget);

        // Tap the card body (centre of the card = name/address column, not the
        // trailing heart). The body onTap pushes the public-profile route.
        await tester.tap(find.byType(MasterResultCard));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master_profile_stub')),
          findsOneWidget,
          reason:
              'the master card body must push /masters/:id — the public-profile '
              'route registered in Phase 13.5.',
        );
        expect(pushedLocation, '/masters/m1');
      },
    );

    testWidgets(
      'tapping the salon card body navigates to /salons/:id; the heart still '
      'works independently',
      (tester) async {
        final repo = _MockSearchRepository();
        when(
          () => repo.searchMasters(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => _page<MasterSearchItem>(const []));
        when(
          () => repo.searchSalons(
            filters: any(named: 'filters'),
            page: 0,
            cancelToken: any(named: 'cancelToken'),
          ),
        ).thenAnswer((_) async => _page<SalonSearchItem>([_salon('s1')]));

        final favorites = _MockFavoriteRepository();
        when(() => favorites.add(any())).thenAnswer((_) async {});

        String? pushedLocation;
        final router = GoRouter(
          initialLocation: '/results',
          routes: <RouteBase>[
            GoRoute(
              path: '/results',
              builder: (_, _) =>
                  const SearchResultsScreen(initialFilters: SearchFilters()),
            ),
            GoRoute(
              path: '/salons/:id',
              builder: (BuildContext context, GoRouterState state) {
                pushedLocation = state.uri.toString();
                return const Scaffold(key: Key('salon_profile_stub'));
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            retry: beauticaProviderRetry,
            // ignore: avoid_dynamic_calls
            overrides: <Object>[
              searchRepositoryProvider.overrideWithValue(repo),
              favoriteRepositoryProvider.overrideWithValue(favorites),
              favoriteToggleProvider.overrideWith(
                _AuthFreeFavoriteToggleNotifier.new,
              ),
            ].cast(),
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: _delegates,
              supportedLocales: _locales,
              locale: const Locale('uk'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // POSITIVE CONTROL FIRST: the favourite heart INSIDE the card is
        // interactive and navigates nowhere — proving body-tap navigation does
        // not leak through the heart. Tap the heart before the body so the
        // results screen is still mounted.
        await tester.tap(find.byKey(const Key('favorite_salon_s1')));
        await tester.pumpAndSettle();
        verify(
          () => favorites.add(
            const FavoriteTarget(type: FavoriteTargetType.salon, id: 's1'),
          ),
        ).called(1);
        expect(find.byKey(const Key('salon_profile_stub')), findsNothing);
        expect(pushedLocation, isNull);
        expect(find.byType(SalonResultCard), findsOneWidget);

        // Tap the card body. The body onTap pushes the public-profile route
        // (Phase 13.6).
        await tester.tap(find.byType(SalonResultCard));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon_profile_stub')),
          findsOneWidget,
          reason:
              'the salon card body must push /salons/:id — the public-profile '
              'route registered in Phase 13.6.',
        );
        expect(pushedLocation, '/salons/s1');
      },
    );
  });

  // -------------------------------------------------------------------------
  // Phase 760 — photo rows keep their place (D5), the card cache sees changed
  // photos, and the skeleton has the card's tree (D9).
  // -------------------------------------------------------------------------

  group('a new search starts at the top (phase 778 D7)', () {
    // Short cards under one sort, tall ones (a photo row) under the other.
    _MockSearchRepository repo() {
      final _MockSearchRepository r = _MockSearchRepository();
      when(
        () => r.searchMasters(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((Invocation i) async {
        final SearchFilters f =
            i.namedArguments[const Symbol('filters')] as SearchFilters;
        final int page = i.namedArguments[const Symbol('page')] as int;
        final bool tall = f.sort == SearchSort.priceAsc;
        return _page<MasterSearchItem>(
          <MasterSearchItem>[
            for (int n = page * 12; n < page * 12 + 12; n++)
              tall
                  ? _master('m$n').copyWith(
                      photos: <PortfolioPhoto>[
                        PortfolioPhoto(
                          id: 'm$n-p0',
                          url: 'https://bad.example/0.jpg',
                        ),
                      ],
                      photoCount: 1,
                    )
                  : _master('m$n'),
          ],
          page: page,
          totalPages: 2,
        );
      });
      when(
        () => r.searchSalons(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      return r;
    }

    ScrollPosition position(WidgetTester tester) => tester
        .widget<ScrollView>(find.byKey(const Key('results_list')))
        .controller!
        .position;

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(SearchResultsScreen)),
        );

    testWidgets('scrolled down in short cards, a sort with tall cards', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(repo(), favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();
      position(tester).jumpTo(900);
      await tester.pumpAndSettle();

      containerOf(tester)
          .read(searchFiltersControllerProvider.notifier)
          .setSort(SearchSort.priceAsc);
      await tester.pumpAndSettle();

      expect(position(tester).pixels, 0);
      expect(
        tester.getTopLeft(find.byKey(const Key('results_count'))).dy,
        greaterThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('results_list'))).dy,
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(position(tester).pixels, 0);
    });

    testWidgets('the next page and a heart keep the offset', (tester) async {
      final _MockFavoriteRepository favorites = _MockFavoriteRepository();
      when(() => favorites.add(any())).thenAnswer((_) async {});
      await tester.pumpWidget(_host(repo(), favorites: favorites));
      await tester.pumpAndSettle();

      final ScrollPosition p = position(tester);
      p.jumpTo(p.maxScrollExtent);
      final double offset = p.pixels;
      await tester.pumpAndSettle();
      expect(p.maxScrollExtent, greaterThan(offset));
      expect(p.pixels, offset);

      await tester.tap(find.byKey(const Key('favorite_master_m11')));
      await tester.pumpAndSettle();
      expect(p.pixels, offset);
    });
  });

  group('photo rows (phase 760)', () {
    MasterSearchItem withPhotos(String id, int n) => _master(id).copyWith(
      photos: <PortfolioPhoto>[
        for (int i = 0; i < n; i++)
          PortfolioPhoto(id: '$id-p$i', url: 'https://bad.example/$i.jpg'),
      ],
      photoCount: n,
    );

    _MockSearchRepository repoOf(List<MasterSearchItem> Function() masters) {
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<MasterSearchItem>(masters()));
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      return repo;
    }

    ScrollPosition rowPosition(WidgetTester tester, String photoId) =>
        Scrollable.of(
          tester.element(find.byKey(Key('portfolio-photo-$photoId'))),
        ).position;

    testWidgets('a row is where it was after its card left the list and came '
        'back', (tester) async {
      final repo = repoOf(
        () => <MasterSearchItem>[
          for (int i = 0; i < 12; i++) withPhotos('m$i', 8),
        ],
      );
      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('portfolio-photo-m0-p1')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      final double offset = rowPosition(tester, 'm0-p3').pixels;
      expect(offset, greaterThan(0));

      final ScrollPosition list = tester
          .widget<ScrollView>(find.byKey(const Key('results_list')))
          .controller!
          .position;
      list.jumpTo(list.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('master_card_m0')), findsNothing);
      list.jumpTo(0);
      await tester.pumpAndSettle();

      expect(rowPosition(tester, 'm0-p3').pixels, offset);
    });

    testWidgets('a refresh shows changed photos and keeps the row in place', (
      tester,
    ) async {
      int count = 8;
      final repo = repoOf(() => <MasterSearchItem>[withPhotos('m0', count)]);
      await tester.pumpWidget(
        _host(repo, favorites: _MockFavoriteRepository()),
      );
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('portfolio-photo-m0-p1')),
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
      final double offset = rowPosition(tester, 'm0-p3').pixels;

      count = 9;
      ProviderScope.containerOf(
        tester.element(find.byType(SearchResultsScreen)),
      ).invalidate(searchResultsProvider(const SearchFilters()));
      await tester.pumpAndSettle();

      expect(rowPosition(tester, 'm0-p3').pixels, offset);
      expect(
        tester.widget<PortfolioRail>(find.byType(PortfolioRail)).photos,
        hasLength(9),
      );
    });

    testWidgets('the skeleton has a 56dp avatar and a photo row', (
      tester,
    ) async {
      final repo = repoOf(() => const <MasterSearchItem>[]);
      final completer = Completer<SearchPage<MasterSearchItem>>();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) => completer.future);
      await tester.pumpWidget(_host(repo));
      await tester.pump();

      expect(
        tester.getSize(find.byKey(const Key('results_skeleton_avatar')).first),
        const Size(56, 56),
      );
      expect(find.byKey(const Key('results_skeleton_photos')), findsWidgets);
      await tester.pumpAndSettle();
    });
  });

  group('a reason when nothing is found (phase 783)', () {
    const Key field = Key('search_query_field');
    const Key action = Key('results_empty_action');
    final AppLocalizations uk = lookupAppLocalizations(const Locale('uk'));
    late List<SearchFilters> masterCalls;
    late List<SearchFilters> salonCalls;

    /// Nothing is found while [found] says no.
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      required void Function(SearchFiltersController f, ProviderContainer c)
      seed,
      bool Function(SearchFilters f)? found,
    }) async {
      masterCalls = <SearchFilters>[];
      salonCalls = <SearchFilters>[];
      final _MockSearchRepository repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((Invocation i) async {
        final SearchFilters f = i.namedArguments[#filters] as SearchFilters;
        masterCalls.add(f);
        return _page<MasterSearchItem>(<MasterSearchItem>[
          if (found?.call(f) ?? false) _master('m1'),
        ]);
      });
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((Invocation i) async {
        salonCalls.add(i.namedArguments[#filters] as SearchFilters);
        return _page<SalonSearchItem>(const <SalonSearchItem>[]);
      });
      final ProviderContainer c = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: <Object>[
          searchRepositoryProvider.overrideWithValue(repo),
          approvedCategoriesProvider.overrideWith((ref) async => _categories),
          categoryServiceOptionsProvider(
            'NAILS',
          ).overrideWith((ref) async => _services),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 30, 10)),
          authProvider.overrideWith(() => SettableAuthNotifier(harnessUser())),
        ].cast(),
      );
      addTearDown(c.dispose);
      // Signed in BEFORE the filters are written: the auth that resolves later
      // would rebuild the controllers under the seeded screen.
      await c.read(authProvider.future);
      seed(c.read(searchFiltersControllerProvider.notifier), c);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            localizationsDelegates: _delegates,
            supportedLocales: _locales,
            locale: const Locale('uk'),
            home: SearchResultsScreen(
              initialFilters: c.read(composedSearchFiltersProvider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return c;
    }

    void place(SearchFiltersController f) =>
        f.applyPlace(cityId: 'city-lviv', cityName: 'Львів');

    /// Every text of the empty state, top to bottom: no other line or button.
    void shows(WidgetTester tester, String? message, String? actionLabel) {
      expect(
        tester
            .widgetList<Text>(
              find.descendant(
                of: find.byKey(const Key('results_empty')),
                matching: find.byType(Text),
              ),
            )
            .map((Text t) => t.data),
        <String>[
          uk.searchResultsEmptyTitle,
          ?message,
          ?actionLabel,
          uk.searchResultsEditFilters,
        ],
      );
    }

    testWidgets('own text: the reason, «Очистити пошук» and the filters', (
      tester,
    ) async {
      await pump(tester, seed: (f, _) => f.setQuery('абв'));

      shows(tester, uk.searchResultsEmptyQuery, uk.searchQueryClear);
    });

    testWidgets('own text with a place, category, service and price: still the '
        'text reason', (tester) async {
      await pump(
        tester,
        seed: (f, c) {
          f.setQuery('абв');
          place(f);
          f.toggleServiceType('NAILS');
          f.setMaxPrice(1500);
          c
              .read(searchServiceSelectionControllerProvider.notifier)
              .toggle('gel');
        },
      );

      shows(tester, uk.searchResultsEmptyQuery, uk.searchQueryClear);
    });

    for (final (
          String name,
          void Function(SearchFiltersController, ProviderContainer) seed,
        )
        in <
          (String, void Function(SearchFiltersController, ProviderContainer))
        >[
          ('a place', (f, _) => place(f)),
          ('a category', (f, _) => f.toggleServiceType('NAILS')),
          (
            'a service',
            (f, c) {
              f.toggleServiceType('NAILS');
              c
                  .read(searchServiceSelectionControllerProvider.notifier)
                  .toggle('gel');
            },
          ),
          ('a price', (f, _) => f.setMaxPrice(1500)),
        ]) {
      testWidgets('only $name: the line for filters and the one button', (
        tester,
      ) async {
        await pump(tester, seed: seed);

        shows(tester, uk.searchResultsEmptyFilters, null);
        expect(find.byKey(action), findsNothing);
      });
    }

    testWidgets('a rating wins over the text; after its button the text '
        'reason', (tester) async {
      await pump(
        tester,
        seed: (f, _) {
          f.setQuery('абв');
          f.setMinRating(4.5);
        },
      );
      shows(tester, uk.searchResultsEmptyRating, uk.searchResultsRemoveRating);

      await tester.tap(find.byKey(action));
      await tester.pumpAndSettle();

      expect(masterCalls.last.minRating, isNull);
      expect(masterCalls.last.query, 'абв');
      shows(tester, uk.searchResultsEmptyQuery, uk.searchQueryClear);
    });

    testWidgets('a date wins over the text; after its button the text reason', (
      tester,
    ) async {
      await pump(
        tester,
        seed: (f, _) {
          f.setQuery('абв');
          f.setDates(DateTime(2027, 1, 5), DateTime(2027, 1, 5));
        },
      );
      shows(tester, uk.searchResultsEmptyDay, uk.searchResultsRemoveDate);

      await tester.tap(find.byKey(action));
      await tester.pumpAndSettle();

      expect(masterCalls.last.dateFrom, isNull);
      shows(tester, uk.searchResultsEmptyQuery, uk.searchQueryClear);
    });

    for (final String typed in <String>['абв', 'аб']) {
      testWidgets(
        '«Очистити пошук» ($typed in the field, keyboard open): field '
        'empty, one search without the text, the rest kept, no focus',
        (tester) async {
          final ProviderContainer c = await pump(
            tester,
            seed: (f, _) {
              f.setQuery('абв');
              place(f);
              f.toggleServiceType('NAILS');
              f.setMaxPrice(1500);
            },
            found: (SearchFilters f) => f.query == null,
          );
          await tester.showKeyboard(find.byKey(field));
          await tester.enterText(find.byKey(field), typed);
          await tester.pumpAndSettle();
          final EditableText editable = tester.widget<EditableText>(
            find.descendant(
              of: find.byKey(field),
              matching: find.byType(EditableText),
            ),
          );
          expect(editable.focusNode.hasFocus, isTrue);
          expect(masterCalls.length, 1);

          await tester.tap(find.byKey(action));
          await tester.pumpAndSettle();

          expect(masterCalls.length, 2);
          expect(salonCalls.length, 2);
          for (final SearchFilters sent in <SearchFilters>[
            masterCalls.last,
            salonCalls.last,
          ]) {
            expect(sent.query, isNull);
            expect(sent.cityId, 'city-lviv');
            expect(sent.categoryKey, 'NAILS');
            expect(sent.maxPrice, 1500);
          }
          expect(editable.controller.text, isEmpty);
          expect(c.read(searchQueryDraftControllerProvider), isEmpty);
          expect(editable.focusNode.hasFocus, isFalse);
          expect(find.byKey(const Key('results_empty')), findsNothing);
        },
      );
    }

    testWidgets('a double tap on «Очистити пошук» searches once', (
      tester,
    ) async {
      await pump(tester, seed: (f, _) => f.setQuery('абв'));

      await tester.tap(find.byKey(action));
      await tester.tap(find.byKey(action));
      await tester.pumpAndSettle();

      expect(masterCalls.length, 2);
      expect(salonCalls.length, 2);
      shows(tester, null, null);
    });

    testWidgets('the search fails after «Очистити пошук»: the error block, and '
        'retry searches again', (tester) async {
      await pump(
        tester,
        seed: (f, _) => f.setQuery('абв'),
        found: (SearchFilters f) =>
            f.query == null ? throw const UnauthorizedFailure() : false,
      );

      await tester.tap(find.byKey(action));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_error')), findsOneWidget);
      expect(find.byKey(const Key('results_empty')), findsNothing);
      expect(masterCalls.length, 2);

      await tester.tap(find.byKey(const Key('results_error_retry')));
      await tester.pumpAndSettle();

      expect(masterCalls.length, 3);
      expect(masterCalls.last.query, isNull);
    });

    testWidgets(
      'text and a place, «Очистити пошук», still nobody: the line for '
      'filters',
      (tester) async {
        await pump(
          tester,
          seed: (f, _) {
            f.setQuery('абв');
            place(f);
          },
        );

        await tester.tap(find.byKey(action));
        await tester.pumpAndSettle();

        expect(masterCalls.last.query, isNull);
        expect(masterCalls.last.cityId, 'city-lviv');
        shows(tester, uk.searchResultsEmptyFilters, null);
      },
    );

    for (final String typed in <String>['а', 'аб']) {
      testWidgets('«$typed» typed over an empty result: the message of the '
          'field, the reason unchanged, no new search', (tester) async {
        await pump(tester, seed: (f, _) => f.setQuery('абв'));

        await tester.showKeyboard(find.byKey(field));
        await tester.enterText(find.byKey(field), typed);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('search_query_min_length_hint')),
          findsOneWidget,
        );
        shows(tester, uk.searchResultsEmptyQuery, uk.searchQueryClear);
        expect(masterCalls.length, 1);
        expect(salonCalls.length, 1);
      });
    }

    for (final (String? query, String name) in <(String?, String)>[
      ('абв', 'the text reason'),
      (null, 'the filters reason'),
    ]) {
      testWidgets('320 dp, text size 1.3, $name: no overflow, the buttons '
          'whole between the header and the bottom bar', (tester) async {
        useBottomBarSurface(tester);
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pump(
          tester,
          seed: (f, _) {
            if (query != null) f.setQuery(query);
            place(f);
          },
        );
        const double barTop = 640 - kBottomBarSlot;
        final Finder edit = find.byKey(const Key('results_empty_edit_filters'));
        final Finder main = query == null ? edit : find.byKey(action);
        final double listTop = tester
            .getRect(
              find.ancestor(
                of: find.byKey(const Key('results_empty')),
                matching: find.byType(SingleChildScrollView),
              ),
            )
            .top;
        await tester.ensureVisible(edit);
        await tester.pumpAndSettle();

        expect(tester.getRect(main).top, greaterThanOrEqualTo(listTop));
        expect(tester.getRect(main).bottom, lessThanOrEqualTo(barTop));
        expect(tester.getRect(edit).bottom, lessThanOrEqualTo(barTop));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('«Коли?» (phase 762)', () {
    late DateTime now;
    late List<SearchFilters> searched;
    late List<int> pages;

    Future<ProviderContainer> pumpDated(
      WidgetTester tester, {
      String? query,
      int Function()? status,
      SettableAuthNotifier? auth,
      SearchFilters? initial,
      Object? Function(SearchFilters)? error,
      List<MasterSearchItem> items = const <MasterSearchItem>[],
      int totalPages = 1,
    }) async {
      now = DateTime.utc(2026, 12, 30, 10);
      searched = <SearchFilters>[];
      pages = <int>[];
      final repo = _MockSearchRepository();
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((Invocation i) async {
        final SearchFilters f = i.namedArguments[#filters] as SearchFilters;
        searched.add(f);
        pages.add(i.namedArguments[#page] as int);
        final Object? failure = error?.call(f);
        if (failure != null) throw failure;
        if (f.dateFrom != null && status?.call() == 503) {
          throw const SearchBusyFailure();
        }
        if (f.dateFrom != null && status?.call() == 400) {
          throw const ValidationFailure(
            fieldErrors: <String, String>{'dateTo': 'past'},
          );
        }
        return _page<MasterSearchItem>(
          items,
          page: i.namedArguments[#page] as int,
          totalPages: totalPages,
        );
      });
      when(
        () => repo.searchSalons(
          filters: any(named: 'filters'),
          page: any(named: 'page'),
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((_) async => _page<SalonSearchItem>(const []));
      await tester.pumpWidget(
        _host(
          repo,
          filters: initial ?? SearchFilters(query: query),
          extraOverrides: <Object>[
            clockProvider.overrideWithValue(() => now),
            authProvider.overrideWith(
              () => auth ?? SettableAuthNotifier(harnessUser()),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final ProviderContainer c = ProviderScope.containerOf(
        tester.element(find.byType(SearchResultsScreen)),
      );
      if (query != null) {
        c.read(searchFiltersControllerProvider.notifier).setQuery(query);
        await tester.pumpAndSettle();
      }
      return c;
    }

    Future<void> choose(
      WidgetTester tester,
      ProviderContainer c,
      DateTime from,
      DateTime to,
    ) async {
      c.read(searchFiltersControllerProvider.notifier).setDates(from, to);
      await tester.pumpAndSettle();
    }

    for (final String? query in <String?>[null, 'ніхто']) {
      testWidgets('empty with a day, then with a period (text: $query)', (
        tester,
      ) async {
        final ProviderContainer c = await pumpDated(tester, query: query);
        await choose(tester, c, DateTime(2027, 1, 5), DateTime(2027, 1, 5));
        expect(find.text(kWhenEmptyTitle), findsOneWidget);
        expect(find.text(kWhenEmptyDay), findsOneWidget);

        await choose(tester, c, DateTime(2027, 1, 5), DateTime(2027, 1, 7));
        expect(find.text(kWhenEmptyPeriod), findsOneWidget);
        expect(
          find.byKey(const Key('results_empty_edit_filters')),
          findsOneWidget,
        );

        expect(find.text(kWhenRemoveDate), findsOneWidget);
        await tester.tap(find.byKey(const Key('results_empty_action')));
        await tester.pumpAndSettle();
        expect(c.read(searchFiltersControllerProvider).dateFrom, isNull);
        expect(searched.last.dateFrom, isNull);
        expect(searched.last.query, query);
        // The date is gone; a searched text is the next reason (phase 783 D1).
        expect(
          find.text(_l10n(tester).searchResultsEmptyQuery),
          query == null ? findsNothing : findsOneWidget,
        );
        expect(
          find.byKey(const Key('results_empty_action')),
          query == null ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('empty with a rating, then with a day and with a period '
        '(phase 767 D9)', (tester) async {
      final ProviderContainer c = await pumpDated(tester);
      c.read(searchFiltersControllerProvider.notifier).setMinRating(4.5);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = _l10n(tester);

      void shows(String message) {
        expect(find.text(l10n.searchResultsEmptyTitle), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(find.text(l10n.searchResultsRemoveRating), findsOneWidget);
        expect(
          find.byKey(const Key('results_empty_edit_filters')),
          findsOneWidget,
        );
        expect(find.text(l10n.searchResultsRemoveDate), findsNothing);
      }

      shows(l10n.searchResultsEmptyRating);

      await choose(tester, c, DateTime(2027, 1, 5), DateTime(2027, 1, 5));
      shows(l10n.searchResultsEmptyRatingDay);

      await choose(tester, c, DateTime(2027, 1, 5), DateTime(2027, 1, 7));
      shows(l10n.searchResultsEmptyRatingPeriod);

      await tester.tap(find.byKey(const Key('results_empty_action')));
      await tester.pumpAndSettle();

      expect(c.read(searchFiltersControllerProvider).minRating, isNull);
      expect(searched.last.minRating, isNull);
      // The date stays, so its own empty state (M762 D9) takes over.
      expect(searched.last.dateFrom, DateTime(2027, 1, 5));
      expect(find.text(l10n.searchResultsEmptyPeriod), findsOneWidget);
      expect(find.text(l10n.searchResultsRemoveDate), findsOneWidget);
    });

    testWidgets('a day that passed is removed when the app comes back', (
      tester,
    ) async {
      final ProviderContainer c = await pumpDated(tester);
      await choose(tester, c, DateTime(2026, 12, 30), DateTime(2026, 12, 30));
      now = DateTime.utc(2026, 12, 31, 10);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(c.read(searchFiltersControllerProvider).dateFrom, isNull);
      expect(searched.last.dateFrom, isNull);
      expect(
        find.text(_l10n(tester).searchResultsDatePlaceholder),
        findsOneWidget,
      );
    });

    testWidgets('«Коли?» reaches today + 730 (phase 763)', (tester) async {
      await pumpDated(tester);

      await tester.tap(find.byKey(const Key('results_date')));
      await tester.pumpAndSettle();

      // Today is 30 December 2026.
      final PeriodRangePicker picker = tester.widget<PeriodRangePicker>(
        find.byType(PeriodRangePicker),
      );
      expect(picker.lastSelectableDay, DateTime(2028, 12, 29));
      expect(picker.monthCount, 25);
    });

    testWidgets('a period that began before today starts today', (
      tester,
    ) async {
      final ProviderContainer c = await pumpDated(tester);
      await choose(tester, c, DateTime(2026, 12, 30), DateTime(2027, 1, 3));
      now = DateTime.utc(2026, 12, 31, 10);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        c.read(searchFiltersControllerProvider).dateFrom,
        DateTime(2026, 12, 31),
      );
      expect(searched.last.dateFrom, DateTime(2026, 12, 31));
    });

    testWidgets('logout during the busy wait sends no further dated search', (
      tester,
    ) async {
      final SettableAuthNotifier auth = SettableAuthNotifier(harnessUser());
      final ProviderContainer c = await pumpDated(
        tester,
        status: () => 503,
        auth: auth,
      );
      c
          .read(searchFiltersControllerProvider.notifier)
          .setDates(DateTime(2027, 1, 5), DateTime(2027, 1, 5));
      // Not settled: that would run the clock past the wait.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      int dated() =>
          searched.where((SearchFilters f) => f.dateFrom != null).length;
      expect(dated(), 1);

      auth.signOut();
      await tester.pump();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();

      expect(dated(), 1);
    });

    testWidgets('the server says the day passed: cleared, searched, told', (
      tester,
    ) async {
      final ProviderContainer c = await pumpDated(tester, status: () => 400);
      await choose(tester, c, DateTime(2027, 1, 5), DateTime(2027, 1, 5));

      expect(c.read(searchFiltersControllerProvider).dateFrom, isNull);
      expect(searched.last.dateFrom, isNull);
      expect(find.text(kWhenDayPassed), findsOneWidget);
      expect(find.byKey(const Key('results_error')), findsNothing);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });

    final DateTime jan5 = DateTime(2027, 1, 5);
    final DateTime dec30 = DateTime(2026, 12, 30);

    testWidgets('a past day handed to the page on open is never searched', (
      tester,
    ) async {
      final DateTime past = DateTime(2026, 12, 20);
      await pumpDated(
        tester,
        initial: SearchFilters(dateFrom: past, dateTo: past),
      );

      expect(searched, isNotEmpty);
      expect(searched.where((f) => f.dateFrom != null), isEmpty);
    });

    testWidgets('retry after midnight does not send the day that passed', (
      tester,
    ) async {
      final ProviderContainer c = await pumpDated(
        tester,
        error: (f) =>
            f.dateFrom == null ? null : const ServerFailure(statusCode: 429),
      );
      await choose(tester, c, dec30, dec30);
      final int dated = searched.where((f) => f.dateFrom != null).length;
      now = DateTime.utc(2026, 12, 31, 10);
      await tester.tap(find.byKey(const Key('results_error_retry')));
      await tester.pumpAndSettle();

      expect(searched.where((f) => f.dateFrom != null).length, dated);
      expect(searched.last.dateFrom, isNull);
      expect(c.read(searchFiltersControllerProvider).dateFrom, isNull);
      expect(find.byKey(const Key('results_error')), findsNothing);
    });

    testWidgets('a drag after midnight searches again instead of paging', (
      tester,
    ) async {
      final ProviderContainer c = await pumpDated(
        tester,
        items: <MasterSearchItem>[for (int i = 0; i < 8; i++) _master('m$i')],
        totalPages: 2,
      );
      await choose(tester, c, dec30, dec30);
      pages.clear();
      searched.clear();
      now = DateTime.utc(2026, 12, 31, 10);
      await tester.drag(
        find.byKey(const Key('results_list')),
        const Offset(0, -3000),
      );
      // The next-page spinner never settles.
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(searched.where((f) => f.dateFrom != null), isEmpty);
      expect(pages.first, 0);
      expect(c.read(searchFiltersControllerProvider).dateFrom, isNull);
    });

    testWidgets('offline: error with retry, the day stays chosen', (
      tester,
    ) async {
      final ProviderContainer c = await pumpDated(
        tester,
        error: (f) => f.dateFrom == null ? null : const NetworkFailure(),
      );
      await choose(tester, c, jan5, jan5);
      // The transient failure is retried by the provider first.
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('results_error_retry')), findsOneWidget);
      expect(c.read(searchFiltersControllerProvider).dateFrom, jan5);
    });

    testWidgets('503: the old list stays under the bar, twice is an error '
        'without a count', (tester) async {
      final ProviderContainer c = await pumpDated(
        tester,
        items: <MasterSearchItem>[_master('m1')],
        error: (f) => f.dateFrom == null ? null : const SearchBusyFailure(),
      );
      expect(find.byKey(const Key('results_count')), findsOneWidget);

      c.read(searchFiltersControllerProvider.notifier).setDates(jan5, jan5);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('master_card_m1')), findsOneWidget);
      expect(find.byKey(const Key('results_refreshing_bar')), findsOneWidget);
      expect(find.byKey(const Key('results_error')), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(searched.where((f) => f.dateFrom != null).length, 2);
      expect(find.byKey(const Key('results_error_retry')), findsOneWidget);
      expect(find.byKey(const Key('results_count')), findsNothing);
      expect(c.read(searchFiltersControllerProvider).dateFrom, jan5);
    });
  });
}

/// Test double for the keepAlive filters controller — seeds a fixed filter set
/// and skips the production ref.watch(authProvider). The screen's `_setSort`
/// and `_clearQuery` paths read `.notifier`, and their mutations run against
/// this double's state via the inherited logic.
class _ManySuggestions extends SearchSuggestions {
  @override
  List<SearchSuggestion> build() => <SearchSuggestion>[
    for (int i = 0; i < 12; i++)
      SearchSuggestion(
        type: SearchSuggestionType.service,
        label: 'Манікюр $i',
        categoryKey: 'NAILS',
        serviceTypeSlug: 's$i',
      ),
  ];
}

class _SeededFiltersController extends SearchFiltersController {
  _SeededFiltersController(this._seed);

  final SearchFilters _seed;

  @override
  SearchFilters build() => _seed;
}

/// Real [FavoriteToggleNotifier] behaviour with the auth-watch stripped from
/// build(). Inherits the production toggle/primeIfAbsent/_set logic (so the
/// optimistic-flip + revert path is genuinely exercised) but never touches the
/// auth / secure-storage stack the production build() depends on.
class _AuthFreeFavoriteToggleNotifier extends FavoriteToggleNotifier {
  @override
  Map<FavoriteTarget, FavoriteEntry> build() =>
      const <FavoriteTarget, FavoriteEntry>{};
}
