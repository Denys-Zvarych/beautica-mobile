// Phase 762 (D1–D4) — the «Коли?» sheet, opened from the results header.

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository.dart';
import 'package:beautica_mobile/features/discovery/data/search_repository_provider.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/authed_router_harness.dart'
    show SettableAuthNotifier, harnessUser;
import '../../../helpers/search_date_copy.dart';

class _MockSearchRepository extends Mock implements SearchRepository {}

// 30 December 2026 in Kyiv: the last bookable day is 29 December 2028.
final DateTime _now = DateTime.utc(2026, 12, 30, 10);

const Key _apply = Key('btn-range-picker-save');
const Key _reset = Key('btn-range-picker-clear');

late List<SearchFilters> _searched;

late DateTime _clock;

Future<ProviderContainer> _pump(WidgetTester tester, {DateTime? now}) async {
  _clock = now ?? _now;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 2600);
  addTearDown(tester.view.reset);
  _searched = <SearchFilters>[];
  final _MockSearchRepository repo = _MockSearchRepository();
  when(
    () => repo.searchMasters(
      filters: any(named: 'filters'),
      page: any(named: 'page'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).thenAnswer((Invocation i) async {
    _searched.add(i.namedArguments[#filters] as SearchFilters);
    return const SearchPage<MasterSearchItem>(
      items: <MasterSearchItem>[],
      page: 0,
      totalPages: 0,
      totalElements: 0,
    );
  });
  when(
    () => repo.searchSalons(
      filters: any(named: 'filters'),
      page: any(named: 'page'),
      cancelToken: any(named: 'cancelToken'),
    ),
  ).thenAnswer(
    (_) async => const SearchPage<SalonSearchItem>(
      items: <SalonSearchItem>[],
      page: 0,
      totalPages: 0,
      totalElements: 0,
    ),
  );
  final GoRouter router = GoRouter(
    routes: <RouteBase>[
      GoRoute(
        path: '/',
        builder: (_, _) =>
            const SearchResultsScreen(initialFilters: SearchFilters()),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Object>[
        searchRepositoryProvider.overrideWithValue(repo),
        clockProvider.overrideWithValue(() => _clock),
        authProvider.overrideWith(() => SettableAuthNotifier(harnessUser())),
        approvedCategoriesProvider.overrideWith(
          (ref) async => const <ServiceCategoryOption>[],
        ),
      ].cast(),
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('uk'),
        supportedLocales: const <Locale>[Locale('uk'), Locale('en')],
        localizationsDelegates: const <LocalizationsDelegate<Object?>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(SearchResultsScreen)),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('results_date')));
  await tester.pumpAndSettle();
}

Future<void> _tapDay(WidgetTester tester, DateTime day) async {
  await tester.tap(find.byKey(periodDayCellKey(day)));
  await tester.pump();
}

Future<void> _applyNow(WidgetTester tester) async {
  await tester.tap(find.byKey(_apply));
  await tester.pumpAndSettle();
}

(DateTime?, DateTime?) _chosen(ProviderContainer c) {
  final SearchFilters f = c.read(searchFiltersControllerProvider);
  return (f.dateFrom, f.dateTo);
}

String _fieldText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('results_date'))).data!;

void main() {
  setUpAll(() => registerFallbackValue(const SearchFilters()));

  testWidgets('one tap chooses a day, and one search starts', (tester) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    expect(find.byKey(_reset), findsNothing);
    await _tapDay(tester, DateTime(2027, 1, 5));
    expect(find.byKey(_reset), findsOneWidget);
    await tester.tap(find.byKey(_apply));
    await tester.tap(find.byKey(_apply), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(_chosen(c), (DateTime(2027, 1, 5), DateTime(2027, 1, 5)));
    expect(_fieldText(tester), '5 січ 2027');
    expect(_searched.where((SearchFilters f) => f.dateFrom != null).length, 1);
    expect(find.byType(SearchResultsScreen), findsOneWidget);
  });

  testWidgets('two taps in reverse order make a period', (tester) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2027, 1, 10));
    await _tapDay(tester, DateTime(2027, 1, 5));
    await _applyNow(tester);

    expect(_chosen(c), (DateTime(2027, 1, 5), DateTime(2027, 1, 10)));
    expect(_fieldText(tester), '5 – 10 січ 2027');
  });

  testWidgets('31 days fit, the 32nd cannot be tapped', (tester) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2027, 1, 1));
    await _tapDay(tester, DateTime(2027, 2, 1));
    await _tapDay(tester, DateTime(2027, 1, 31));
    await _applyNow(tester);

    expect(_chosen(c), (DateTime(2027, 1, 1), DateTime(2027, 1, 31)));
  });

  testWidgets('the last bookable day is selectable, the next is not', (
    tester,
  ) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    // Today + 730 days, the 25th month of the list.
    final DateTime last = DateTime(2028, 12, 29);
    await tester.scrollUntilVisible(
      find.byKey(periodDayCellKey(last)),
      600,
      scrollable: find
          .descendant(
            of: find.byType(PeriodRangePicker),
            matching: find.byType(Scrollable),
          )
          .first,
      maxScrolls: 100,
    );
    await tester.pumpAndSettle();
    // The month after the horizon is not drawn at all.
    expect(find.byKey(periodDayCellKey(DateTime(2029, 1, 1))), findsNothing);
    await _tapDay(tester, last);
    await tester.tap(
      find.byKey(periodDayCellKey(DateTime(2028, 12, 30))),
      warnIfMissed: false,
    );
    await tester.pump();
    await _applyNow(tester);

    expect(_chosen(c), (last, last));
  });

  testWidgets('a day before today takes no tap', (tester) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2026, 12, 29));
    expect(find.byKey(_reset), findsNothing);
    expect(_chosen(c), (null, null));
  });

  testWidgets('«Скинути» clears, closes and searches without a date', (
    tester,
  ) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2027, 1, 5));
    await _applyNow(tester);
    await _open(tester);
    await tester.tap(find.byKey(_reset));
    await tester.pumpAndSettle();

    expect(find.byKey(_apply), findsNothing);
    expect(_chosen(c), (null, null));
    expect(_fieldText(tester), kWhenTitle);
  });

  testWidgets('closing the sheet changes nothing', (tester) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2027, 1, 5));
    await tester.tap(find.byKey(const Key('btn-range-picker-back')));
    await tester.pumpAndSettle();

    expect(_chosen(c), (null, null));
    expect(_searched.where((SearchFilters f) => f.dateFrom != null), isEmpty);
  });

  testWidgets('the sheet carries the wording of D1', (tester) async {
    await _pump(tester);
    expect(_fieldText(tester), kWhenTitle);
    await _open(tester);
    // The title and the field under the sheet.
    expect(find.text(kWhenTitle), findsNWidgets(2));
    expect(find.text(kWhenHint), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(_apply), matching: find.text(kWhenApply)),
      findsOneWidget,
    );
    await _tapDay(tester, DateTime(2027, 1, 5));
    expect(find.text(kWhenHint), findsNothing);
    expect(
      find.descendant(of: find.byKey(_reset), matching: find.text(kWhenReset)),
      findsOneWidget,
    );
  });

  testWidgets('midnight passes with the sheet open: «Застосувати» clamps', (
    tester,
  ) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2026, 12, 30));
    await _tapDay(tester, DateTime(2027, 1, 3));
    _clock = DateTime.utc(2026, 12, 31, 10);
    await _applyNow(tester);

    expect(_chosen(c), (DateTime(2026, 12, 31), DateTime(2027, 1, 3)));
    expect(
      _searched.where(
        (SearchFilters f) => f.dateFrom == DateTime(2026, 12, 30),
      ),
      isEmpty,
    );
  });

  testWidgets('midnight passes over a single day: the date is dropped', (
    tester,
  ) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2026, 12, 30));
    _clock = DateTime.utc(2026, 12, 31, 10);
    await _applyNow(tester);

    expect(_chosen(c), (null, null));
    expect(_fieldText(tester), kWhenTitle);
    expect(_searched.where((SearchFilters f) => f.dateFrom != null), isEmpty);
  });

  testWidgets('29 February can be chosen and reads right', (tester) async {
    final ProviderContainer c = await _pump(
      tester,
      now: DateTime.utc(2027, 12, 30, 10),
    );
    await _open(tester);
    await _tapDay(tester, DateTime(2028, 2, 29));
    await _applyNow(tester);

    expect(_chosen(c), (DateTime(2028, 2, 29), DateTime(2028, 2, 29)));
    expect(_fieldText(tester), '29 лют 2028');
  });

  testWidgets('the cross in the field removes the date', (tester) async {
    final ProviderContainer c = await _pump(tester);
    await _open(tester);
    await _tapDay(tester, DateTime(2027, 1, 5));
    await _applyNow(tester);
    await tester.tap(find.byKey(const Key('results_date_clear')));
    await tester.pumpAndSettle();

    expect(_chosen(c), (null, null));
    expect(_searched.last.dateFrom, isNull);
    expect(_fieldText(tester), kWhenTitle);
  });
}
