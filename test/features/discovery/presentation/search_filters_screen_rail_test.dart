// Phase 13.x (Variant A «Рейка + послуги»), phase 785 — the second level under
// the category rail: one services row that opens the services sheet.
//
// The sibling search_filters_screen_test.dart proves the sections and the
// rail's loading/loaded/empty/error states. THIS file drills the row:
//   • every row of the phase 785 D9 table (no category, loading, failed, no
//     services, none / one / two chosen, no name known);
//   • the row's cross clears the services and keeps the category;
//   • switching or removing the category clears the services;
//   • a change made elsewhere (the results page) changes the row.
//
// All finders are key/type-based (locale-invariant); category/service NAMES are
// backend/placeholder data, asserted only as rendered content.
//
// SERVICES SOURCE: the chips come from the now-ASYNC categoryServiceOptionsProvider
// (a keepAlive FutureProvider.family backed by CategoryServiceRepository →
// `GET /api/v1/service-types?categoryName={slug}` — see
// lib/features/discovery/data/category_service_providers.dart). The sync
// placeholder map is gone, so each test OVERRIDES the family per slug with a
// resolved fake list (`categoryServiceOptionsProvider(<slug>).overrideWith(...)`).
// The fakes are keyed `manicure` / `haircut` so the existing chip-key
// assertions (`search_service_chip_manicure` / `_haircut`) stay valid — the
// chip key is `search_service_chip_${option.key}` (see ServicesSheet).

import 'dart:async';

import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/data/category_service_providers.dart';
import 'package:beautica_mobile/features/discovery/data/category_service_repository.dart';
import 'package:beautica_mobile/features/discovery/domain/category_service_option.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_filters_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/locality_tap_row.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/services_sheet.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/field_focus.dart';
import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/overflow_guard.dart';
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

const _testUser = User(
  id: 'u-client-1',
  email: 'client@beautica.ua',
  role: UserRole.client,
  firstName: 'Дмитро',
  lastName: 'Клієнт',
);

const _authenticated = AsyncData<AuthSession>(
  AuthSession.authenticated(user: _testUser, accessToken: 'tok'),
);

// Two distinct categories with two distinct service families. Two families let
// the category-switch-clears-services test prove the selection does not leak.
const _categories = <ServiceCategoryOption>[
  ServiceCategoryOption(name: 'NAILS', displayName: 'Манікюр'),
  ServiceCategoryOption(name: 'HAIR', displayName: 'Волосся'),
];

// Per-slug service-option fakes the async categoryServiceOptionsProvider is
// overridden to return. Keyed `manicure` / `haircut` so the rendered chips key
// to `search_service_chip_manicure` / `_haircut` (ServicesSheet builds the
// key from `option.key`), keeping the existing assertions valid.
const _nailsServices = <CategoryServiceOption>[
  CategoryServiceOption(key: 'manicure', displayName: 'Манікюр'),
  CategoryServiceOption(key: 'pedicure', displayName: 'Педикюр'),
];
const _hairServices = <CategoryServiceOption>[
  CategoryServiceOption(key: 'haircut', displayName: 'Стрижка'),
];

class _FixedAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async {
    state = _authenticated;
    return const AuthSession.authenticated(user: _testUser, accessToken: 'tok');
  }
}

class _MockServiceRepository extends Mock implements ServiceRepository {}

class _MockCategoryServiceRepository extends Mock
    implements CategoryServiceRepository {}

/// Default per-slug async overrides for the services row: NAILS / HAIR
/// each resolve to their fake family. Pass [serviceOverrides] to [_pumpScreen]
/// to replace these (e.g. drive a single slug into loading / error / empty).
///
/// Typed as `List<Object>` (not the internal `Override` type, which
/// flutter_riverpod does not re-export from its barrel) — `ProviderScope`
/// accepts the cast list, mirroring `test/helpers/pump_app.dart`.
List<Object> _defaultServiceOverrides() => <Object>[
  categoryServiceOptionsProvider(
    'NAILS',
  ).overrideWith((ref) async => _nailsServices),
  categoryServiceOptionsProvider(
    'HAIR',
  ).overrideWith((ref) async => _hairServices),
];

Future<void> _pumpScreen(
  WidgetTester tester, {
  List<Object>? serviceOverrides,
}) async {
  installOverflowGuard();
  // Tall surface so the rail + row + sheet all lay out on-screen for
  // hit-testing.
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  // Built as List<Object> then cast at the ProviderScope boundary (the internal
  // Override type is not re-exported) — see _defaultServiceOverrides.
  final List<Object> overrides = <Object>[
    authProvider.overrideWith(_FixedAuthNotifier.new),
    authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
    secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
    serviceRepositoryProvider.overrideWithValue(_MockServiceRepository()),
    approvedCategoriesProvider.overrideWith((ref) async => _categories),
    // The category→services drawer is now async; resolve each slug to its fake
    // family so the data state (chips) renders deterministically with no real
    // network. Per-state tests pass [serviceOverrides] instead.
    ...(serviceOverrides ?? _defaultServiceOverrides()),
  ];

  await tester.pumpWidget(
    ProviderScope(
      retry: beauticaProviderRetry,
      overrides: overrides.cast(),
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('uk'),
        home: ClientSearchScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ClientSearchScreen)));

const Key _row = Key('search_services_value');
const Key _rowClear = Key('search_services_value_clear');
const Key _done = Key('services_sheet_done');

Future<AppLocalizations> _uk() =>
    AppLocalizations.delegate.load(const Locale('uk'));

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

String _rowText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_row)).data!;

void _toggle(WidgetTester tester, String key) => _container(
  tester,
).read(searchServiceSelectionControllerProvider.notifier).toggle(key);

Set<String> _selected(WidgetTester tester) =>
    _container(tester).read(searchServiceSelectionControllerProvider);

void main() {
  group('ClientSearchScreen — rail → services row', () {
    testWidgets('no category: no row', (tester) async {
      await _pumpScreen(tester);

      expect(find.byKey(_row), findsNothing);
    });

    testWidgets('a category reveals the row; a tap opens the list of its '
        'services', (tester) async {
      await _pumpScreen(tester);
      final AppLocalizations l10n = await _uk();

      await _tap(tester, const Key('search_service_type_NAILS'));
      expect(_rowText(tester), l10n.searchServicesPlaceholder);
      expect(find.byKey(_rowClear), findsNothing);

      await _tap(tester, _row);
      expect(
        find.text(l10n.searchServicesDrawerLabel('Манікюр')),
        findsOneWidget,
      );
      await _tap(tester, const Key('search_service_chip_manicure'));
      await _tap(tester, _done);

      expect(_selected(tester), <String>{'manicure'});
      expect(_rowText(tester), 'Манікюр');
    });

    testWidgets('tapping the active category again removes the row and the '
        'services', (tester) async {
      await _pumpScreen(tester);
      await _tap(tester, const Key('search_service_type_NAILS'));
      _toggle(tester, 'manicure');
      await tester.pumpAndSettle();

      await _tap(tester, const Key('search_service_type_NAILS'));

      expect(
        _container(tester).read(searchFiltersControllerProvider).categoryKey,
        isNull,
      );
      expect(find.byKey(_row), findsNothing);
      expect(_selected(tester), isEmpty);
    });

    testWidgets('two chosen: the number first, names in the order of the '
        'list; the cross clears the services and keeps the category', (
      tester,
    ) async {
      await _pumpScreen(tester);
      final AppLocalizations l10n = await _uk();
      await _tap(tester, const Key('search_service_type_NAILS'));

      // Chosen in the reverse order of the list.
      _toggle(tester, 'pedicure');
      _toggle(tester, 'manicure');
      await tester.pumpAndSettle();
      expect(
        _rowText(tester),
        l10n.searchServicesSelectedNames(2, 'Манікюр, Педикюр'),
      );

      await _tap(tester, _rowClear);

      expect(_selected(tester), isEmpty);
      expect(
        _container(tester).read(searchFiltersControllerProvider).categoryKey,
        'NAILS',
      );
      expect(_rowText(tester), l10n.searchServicesPlaceholder);
    });

    testWidgets('no name known: «Обрано N» with a cross', (tester) async {
      await _pumpScreen(tester);
      final AppLocalizations l10n = await _uk();
      await _tap(tester, const Key('search_service_type_NAILS'));

      _toggle(tester, 'gone');
      await tester.pumpAndSettle();

      expect(_rowText(tester), l10n.searchServicesSelectedCount(1));
      expect(find.byKey(_rowClear), findsOneWidget);
    });

    testWidgets('a removal from outside changes the row', (tester) async {
      await _pumpScreen(tester);
      await _tap(tester, const Key('search_service_type_NAILS'));
      _toggle(tester, 'manicure');
      _toggle(tester, 'pedicure');
      await tester.pumpAndSettle();

      // The results page removes one chip through the same controller.
      _toggle(tester, 'manicure');
      await tester.pumpAndSettle();

      expect(_rowText(tester), 'Педикюр');
    });

    testWidgets('switching the category clears the services and shows the '
        'other list', (tester) async {
      await _pumpScreen(tester);
      final AppLocalizations l10n = await _uk();
      await _tap(tester, const Key('search_service_type_NAILS'));
      _toggle(tester, 'manicure');
      await tester.pumpAndSettle();

      await _tap(tester, const Key('search_service_type_HAIR'));

      expect(_selected(tester), isEmpty);
      expect(_rowText(tester), l10n.searchServicesPlaceholder);
      await _tap(tester, _row);
      expect(
        find.byKey(const Key('search_service_chip_haircut')),
        findsOneWidget,
      );
    });
    testWidgets('spoken as «Послуги · category» with the chosen names as its '
        'value', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pumpScreen(tester);
      final AppLocalizations l10n = await _uk();
      await _tap(tester, const Key('search_service_type_NAILS'));
      _toggle(tester, 'manicure');
      _toggle(tester, 'pedicure');
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(
          find.bySemanticsLabel(l10n.searchServicesDrawerLabel('Манікюр')),
        ),
        isSemantics(
          value: l10n.searchServicesSelectedNames(2, 'Манікюр, Педикюр'),
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets(
      '«Скинути фільтри» clears the chosen services and the row goes',
      (tester) async {
        await _pumpScreen(tester);
        await _tap(tester, const Key('search_service_type_NAILS'));
        _toggle(tester, 'manicure');
        await tester.pumpAndSettle();

        await _tap(tester, const Key('search_clear_filters'));

        expect(_selected(tester), isEmpty);
        expect(find.byKey(_row), findsNothing);
      },
    );

    testWidgets('opening the list drops the focus: the keyboard does not come '
        'back', (tester) async {
      await _pumpScreen(tester);
      await _tap(tester, const Key('search_service_type_NAILS'));
      await _tap(tester, const Key('search_query_field'));
      expect(tester.testTextInput.isVisible, isTrue);

      await _tap(tester, _row);
      await _tap(tester, _done);

      expect(
        fieldHasFocus(tester, find.byKey(const Key('search_query_field'))),
        isFalse,
      );
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('two activations of the row open one sheet', (tester) async {
      await _pumpScreen(tester);
      await _tap(tester, const Key('search_service_type_NAILS'));

      // The callback itself: the barrier swallows a second pointer, but not a
      // second activation (screen reader, keyboard).
      final VoidCallback open = tester
          .widget<LocalityTapRow>(
            find.ancestor(
              of: find.byKey(_row),
              matching: find.byType(LocalityTapRow),
            ),
          )
          .onTap!;
      open();
      open();
      await tester.pumpAndSettle();

      expect(find.byType(ServicesSheet), findsOneWidget);
      await _tap(tester, _done);
      expect(find.byType(ServicesSheet), findsNothing);
    });
  });

  group('ClientSearchScreen — services row async states', () {
    testWidgets('LOADING → a disabled row; with a choice it counts it', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pumpScreen(
        tester,
        serviceOverrides: <Object>[
          categoryServiceOptionsProvider('NAILS').overrideWith(
            (ref) => Completer<List<CategoryServiceOption>>().future,
          ),
        ],
      );
      final AppLocalizations l10n = await _uk();
      await _tap(tester, const Key('search_service_type_NAILS'));

      expect(_rowText(tester), l10n.searchServicesPlaceholder);
      expect(
        tester.getSemantics(
          find.bySemanticsLabel(l10n.searchServicesDrawerLabel('Манікюр')),
        ),
        isSemantics(hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(find.byKey(_row), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byKey(_done), findsNothing);

      _toggle(tester, 'manicure');
      await tester.pumpAndSettle();
      expect(_rowText(tester), l10n.searchServicesSelectedCount(1));
      expect(find.byKey(_rowClear), findsNothing);
      handle.dispose();
    });

    testWidgets('ERROR → the message and retry stand in place of the row; the '
        'choice stays', (tester) async {
      var fetches = 0;
      var shouldSucceed = false;

      await _pumpScreen(
        tester,
        serviceOverrides: <Object>[
          categoryServiceOptionsProvider('NAILS').overrideWith((ref) {
            fetches++;
            if (shouldSucceed) {
              return Future<List<CategoryServiceOption>>.value(_nailsServices);
            }
            return Future<List<CategoryServiceOption>>.error(
              StateError('services boom'),
            );
          }),
        ],
      );
      final AppLocalizations l10n = await _uk();

      await tester.tap(find.byKey(const Key('search_service_type_NAILS')));
      for (var i = 0; i < 6; i++) {
        if (find.text(l10n.searchServicesLoadError).evaluate().isNotEmpty) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text(l10n.searchServicesLoadError), findsOneWidget);
      expect(find.byKey(const Key('search_categories_retry')), findsOneWidget);
      expect(find.byKey(_row), findsNothing);
      expect(fetches, 1, reason: 'the first reveal fetched once');
      _toggle(tester, 'manicure');
      await tester.pumpAndSettle();

      shouldSucceed = true;
      await _tap(tester, const Key('search_categories_retry'));

      expect(
        fetches,
        2,
        reason: 'retry must re-run the provider (a 2nd fetch)',
      );
      expect(find.text(l10n.searchServicesLoadError), findsNothing);
      expect(_rowText(tester), 'Манікюр');
      expect(_selected(tester), <String>{'manicure'});
    });

    testWidgets('a category without services has no row', (tester) async {
      await _pumpScreen(
        tester,
        serviceOverrides: <Object>[
          categoryServiceOptionsProvider(
            'NAILS',
          ).overrideWith((ref) async => const <CategoryServiceOption>[]),
        ],
      );
      final AppLocalizations l10n = await _uk();

      await _tap(tester, const Key('search_service_type_NAILS'));

      expect(find.byKey(_row), findsNothing);
      expect(find.text(l10n.searchServicesLoadError), findsNothing);
    });
  });

  // ── categoryServiceOptionsProvider behaviour (keyed by slug + keepAlive) ────
  group('categoryServiceOptionsProvider', () {
    test('returns the repo-mapped list for the queried slug', () async {
      final repo = _MockCategoryServiceRepository();
      when(
        () => repo.fetchServices('NAILS'),
      ).thenAnswer((_) async => _nailsServices);

      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [categoryServiceRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      final result = await container.read(
        categoryServiceOptionsProvider('NAILS').future,
      );

      expect(result, _nailsServices);
      verify(() => repo.fetchServices('NAILS')).called(1);
    });

    test(
      'different slugs are independent (each queries its own slug)',
      () async {
        final repo = _MockCategoryServiceRepository();
        when(
          () => repo.fetchServices('NAILS'),
        ).thenAnswer((_) async => _nailsServices);
        when(
          () => repo.fetchServices('HAIR'),
        ).thenAnswer((_) async => _hairServices);

        final container = ProviderContainer(
          retry: beauticaProviderRetry,
          overrides: [
            categoryServiceRepositoryProvider.overrideWithValue(repo),
          ],
        );
        addTearDown(container.dispose);

        final nails = await container.read(
          categoryServiceOptionsProvider('NAILS').future,
        );
        final hair = await container.read(
          categoryServiceOptionsProvider('HAIR').future,
        );

        expect(nails, _nailsServices);
        expect(hair, _hairServices);
        verify(() => repo.fetchServices('NAILS')).called(1);
        verify(() => repo.fetchServices('HAIR')).called(1);
      },
    );

    test('keepAlive caches: a second read of the same slug does not re-invoke '
        'the repo', () async {
      final repo = _MockCategoryServiceRepository();
      when(
        () => repo.fetchServices('NAILS'),
      ).thenAnswer((_) async => _nailsServices);

      final container = ProviderContainer(
        retry: beauticaProviderRetry,
        overrides: [categoryServiceRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(categoryServiceOptionsProvider('NAILS').future);
      // Second read of the SAME slug — the keepAlive family must serve the cached
      // value, not re-run the provider body.
      await container.read(categoryServiceOptionsProvider('NAILS').future);

      verify(() => repo.fetchServices('NAILS')).called(1);
    });
  });
}
