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

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:beautica_mobile/shared/widgets/search_query_field.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/favorites/application/favorite_toggle_notifier.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository_provider.dart';
import 'package:beautica_mobile/features/favorites/domain/favorite_target.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/bottom_bar_surface.dart';
import '../../../helpers/overflow_guard.dart';
import '../../../helpers/velvet_snack_matchers.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/features/discovery/application/search_results_notifier.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import '../../../helpers/asset_star_finder.dart';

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

    testWidgets('masters render before salons (merge order)', (tester) async {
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

    testWidgets('the empty state renders ONLY the title — no subtitle body '
        'line (copy-only removal regression guard)', (tester) async {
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
      expect(find.text('4.8'), findsOneWidget);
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

    testWidgets('the sort button is icon-only with the active sort as a11y '
        'value', (tester) async {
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
      // Item 1: the control is now icon-only (swap-vert icon) so the top bar
      // never wraps to a second row — the sort label is NOT painted inline.
      expect(find.byIcon(Icons.swap_vert_rounded), findsOneWidget);
      expect(find.text(l10n.searchSortRatingDesc), findsNothing);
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
  // 2b — the applied-query chip, and the ABSENCE of a search field
  //
  // The results screen used to host a live copy of [SearchQueryField]. It was
  // removed: free-text entry belongs to the filters screen alone, so this screen
  // has exactly ONE query affordance left — the chip echoing the applied term,
  // whose tap clears it. These tests pin both halves, because "the field is
  // gone" is silent (the screen still renders and still shows results) and
  // "clearing still works" is the behaviour the removal could plausibly break.
  // -------------------------------------------------------------------------

  group('applied-query chip', () {
    const Key chip = Key('results_query_chip');

    /// Stubs both endpoints, recording the filter set every masters call rides.
    void stubRecording(
      _MockSearchRepository repo,
      List<SearchFilters> recorded,
    ) {
      when(
        () => repo.searchMasters(
          filters: any(named: 'filters'),
          page: 0,
          cancelToken: any(named: 'cancelToken'),
        ),
      ).thenAnswer((invocation) async {
        recorded.add(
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
    }

    /// Hosts the screen with the keepAlive filters controller overridden by an
    /// auth-free seeded double, so `_clearQuery` can read `.notifier`.
    Widget hostWithQuery(_MockSearchRepository repo, SearchFilters seed) =>
        _host(
          repo,
          favorites: _MockFavoriteRepository(),
          filters: seed,
          extraOverrides: <Object>[
            searchFiltersControllerProvider.overrideWith(
              () => _SeededFiltersController(seed),
            ),
          ],
        );

    testWidgets('there is NO search field on the results screen', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      stubRecording(repo, <SearchFilters>[]);

      await tester.pumpWidget(
        hostWithQuery(repo, const SearchFilters(query: 'манікюр')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byType(SearchQueryField),
        findsNothing,
        reason:
            'the search box lives on the FILTERS screen only — a second copy '
            'here is what let a below-minimum term be typed against a filter '
            'set the backend had already answered',
      );
      // Key-independent backstop: any text input at all, however it is keyed.
      expect(
        find.descendant(
          of: find.byKey(const Key('client-search-results')),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      // …and the results are still on screen (isolation control — the removal
      // must not have taken the list with it).
      expect(find.byKey(const Key('results_list')), findsOneWidget);
    });

    testWidgets('the chip renders the applied term', (tester) async {
      final repo = _MockSearchRepository();
      stubRecording(repo, <SearchFilters>[]);

      await tester.pumpWidget(
        hostWithQuery(repo, const SearchFilters(query: 'манікюр')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(chip),
        findsOneWidget,
        reason:
            'with no field on the page the chip is the ONLY indication of '
            'which term produced these results',
      );
    });

    testWidgets('the chip is absent on a query-less (filters-only) search', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      stubRecording(repo, <SearchFilters>[]);

      await tester.pumpWidget(
        hostWithQuery(repo, const SearchFilters(cityId: 'city-kyiv')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(chip), findsNothing);
    });

    testWidgets('tapping the chip clears the query and re-queries without it', (
      tester,
    ) async {
      final repo = _MockSearchRepository();
      final recorded = <SearchFilters>[];
      stubRecording(repo, recorded);

      const seed = SearchFilters(query: 'манікюр', cityId: 'city-kyiv');
      await tester.pumpWidget(hostWithQuery(repo, seed));
      await tester.pumpAndSettle();
      expect(recorded.single.query, 'манікюр');

      await tester.tap(find.byKey(chip));
      await tester.pumpAndSettle();

      expect(find.byKey(chip), findsNothing);
      expect(
        recorded.length,
        2,
        reason: 'clearing the term must re-key the family for a fresh page 0',
      );
      expect(recorded.last.query, isNull);
      expect(
        recorded.last.cityId,
        'city-kyiv',
        reason:
            'clearing the QUERY must not drop the other facets — that is the '
            '"search resets my filters" regression class',
      );
    });

    testWidgets('the chip clear empties the shared draft, so the filters '
        'screen comes back with an empty box', (tester) async {
      final repo = _MockSearchRepository();
      stubRecording(repo, <SearchFilters>[]);

      const seed = SearchFilters(query: 'манікюр');
      await tester.pumpWidget(hostWithQuery(repo, seed));
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SearchResultsScreen)),
      );
      container
          .read(searchQueryDraftControllerProvider.notifier)
          .setDraft('манікюр');

      await tester.tap(find.byKey(chip));
      await tester.pumpAndSettle();

      expect(
        container.read(searchFiltersControllerProvider).query,
        isNull,
        reason: 'the clear must go through the one setQuery funnel',
      );
      expect(
        container.read(searchQueryDraftControllerProvider),
        '',
        reason:
            'the filters screen re-seeds its box from this draft — leaving '
            '«манікюр» here would restore the term the user just cleared',
      );
    });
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
          .widget<ListView>(find.byKey(const Key('results_list')))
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
}

/// Test double for the keepAlive filters controller — seeds a fixed filter set
/// and skips the production ref.watch(authProvider). The screen's `_setSort`
/// and `_clearQuery` paths read `.notifier`, and their mutations run against
/// this double's state via the inherited logic.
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
