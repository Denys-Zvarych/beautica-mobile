// [ServiceSetupScreen] widget tests: phase 670 — the opt-in `compact` layout
// the SALON setup hub uses: one horizontal category strip, 52 dp service rows,
// duration + price in a sheet that holds the SAME `ServiceTypeRowCard`. The
// save payload, validation and the `fromSetup` pop are the non-compact ones.
// Fixtures live in `service_setup_test_harness.dart`.

import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/services/domain/master_service_input.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/domain/service_type_option.dart';
import 'package:beautica_mobile/features/services/presentation/service_setup_screen.dart';
import 'package:beautica_mobile/features/services/presentation/widgets/service_setup_widgets.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/service_price_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../../../helpers/velvet_snack_matchers.dart';
import 'service_setup_test_harness.dart';

const Key _strip = Key('setup-category-strip');
const Key _sheetDone = Key('btn-setup-compact-sheet-done');

void main() {
  late Harness h;
  late List<Object?> results;

  setUp(() {
    h = Harness();
    results = <Object?>[];
    registerFallbackValue(const <MasterServiceBulkItem>[]);
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required bool compact,
    Harness? harness,
  }) async {
    final Harness host = harness ?? h;
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final GoRouter router = GoRouter(
      initialLocation: '/hub',
      routes: <RouteBase>[
        GoRoute(
          path: '/hub',
          builder: (BuildContext context, _) => Scaffold(
            body: TextButton(
              key: const Key('hub-stub-open'),
              onPressed: () async => results.add(
                await context.push<bool>(RouteNames.serviceSetup),
              ),
              child: const Text('open'),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.serviceSetup,
          builder: (_, _) =>
              ServiceSetupScreen(fromSetup: true, compact: compact),
        ),
        GoRoute(
          path: RouteNames.services,
          builder: (_, _) => const Scaffold(body: Text('SERVICES_LIST_STUB')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: beauticaProviderRetry,
        overrides: host
            .overrides(
              categories: const AsyncData(<ServiceCategoryOption>[
                manicure,
                hair,
              ]),
              typesBySlug: <String, List<ServiceTypeOption>>{
                'MANICURE': <ServiceTypeOption>[typeClassic, typeGel],
                'HAIR': <ServiceTypeOption>[typeCut],
              },
            )
            .cast(),
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hub-stub-open')));
    await tester.pumpAndSettle();
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(ServiceSetupScreen)));

  Future<void> pickCategory(WidgetTester tester, String slug) async {
    await tester.tap(find.byKey(ValueKey<String>('cat_$slug')));
    await tester.pumpAndSettle();
  }

  Future<void> toggleCompact(WidgetTester tester, String typeId) async {
    await tester.tap(find.byKey(Key('setup_compact_toggle_$typeId')));
    await tester.pumpAndSettle();
  }

  Future<void> closeSheet(WidgetTester tester) async {
    await tester.tap(find.byKey(_sheetDone));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('btn-setup-save')));
    await tester.pumpAndSettle();
  }

  group('phase 670 — compact layout', () {
    testWidgets('categories ride ONE horizontal strip; rows are 52 dp and '
        'carry no duration/price fields', (tester) async {
      await pumpScreen(tester, compact: true);

      final ListView strip = tester.widget<ListView>(find.byKey(_strip));
      expect(strip.scrollDirection, Axis.horizontal);
      // Nothing listed until a category is chosen.
      expect(find.byKey(const Key('setup-compact-rows')), findsNothing);

      await pickCategory(tester, 'MANICURE');

      expect(
        tester
            .getSize(
              find.byKey(
                const ValueKey<String>('setup_compact_row_type-classic'),
              ),
            )
            .height,
        52,
      );
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey<String>('setup_compact_row_type-gel')),
            )
            .height,
        52,
      );
      expect(find.byKey(const Key('pricing-fixed-amount')), findsNothing);
      // The full card is NOT in the page, only in the sheet.
      expect(find.byKey(const Key('setup_row_type-classic')), findsNothing);
    });

    testWidgets('including a row opens the sheet with the SAME card (duration '
        'chips + price); Готово keeps the typed values on the row', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');

      await toggleCompact(tester, 'type-classic');

      expect(find.byKey(const Key('setup_row_type-classic')), findsOneWidget);
      expect(find.byKey(const Key('pricing-fixed-amount')), findsOneWidget);
      expect(find.byKey(_sheetDone), findsOneWidget);

      await fillRowFixed(tester, 'type-classic', duration: '60', price: '500');
      await closeSheet(tester);

      expect(find.byKey(const Key('setup_row_type-classic')), findsNothing);
      final AppLocalizations l10n = l10nOf(tester);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('setup-compact-summary-type-classic')),
            )
            .data,
        l10n.serviceSetupCompactSummary(
          60,
          ServicePriceDisplay.formatRange(500, null),
        ),
      );
    });

    testWidgets('tapping an included row re-opens its sheet with the values', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await fillRowFixed(tester, 'type-classic', duration: '45', price: '300');
      await closeSheet(tester);

      await tester.tap(
        find.byKey(const Key('btn-setup-compact-open-type-classic')),
      );
      await tester.pumpAndSettle();

      expect(durationText(tester, 'type-classic'), '45');
      expect(fixedPriceText(tester, 'type-classic'), '300');
    });

    testWidgets('no error before input: an included row without values shows '
        'the neutral prompt, not the error style', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await closeSheet(tester);

      final Text line = tester.widget<Text>(
        find.byKey(const Key('setup-compact-summary-type-classic')),
      );
      expect(line.data, l10nOf(tester).serviceSetupRowMissingPrice);
      expect(line.style?.color, isNot(BrandColors.error));
      // The sheet's own field hints are silent too.
      await tester.tap(
        find.byKey(const Key('btn-setup-compact-open-type-classic')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(l10nOf(tester).serviceSetupDurationRequired),
        findsNothing,
      );
      expect(find.text(l10nOf(tester).serviceSetupPriceRequired), findsNothing);
    });

    testWidgets('a blocked save opens the sheet on the offending row with the '
        'field errors, and the row line turns to the error style', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await closeSheet(tester);

      await save(tester);

      verifyNever(() => h.repo.bulkCreate(any()));
      expect(find.byKey(const Key('setup_row_type-classic')), findsOneWidget);
      expect(
        find.text(l10nOf(tester).serviceSetupDurationRequired),
        findsOneWidget,
      );
      expect(
        find.text(l10nOf(tester).serviceSetupPriceRequired),
        findsOneWidget,
      );
      await closeSheet(tester);
      final Text line = tester.widget<Text>(
        find.byKey(const Key('setup-compact-summary-type-classic')),
      );
      expect(line.style?.color, BrandColors.error);
    });

    testWidgets('another category keeps its chosen rows: «Також обрано» + '
        'the chip count', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await fillRowFixed(tester, 'type-classic', duration: '60', price: '500');
      await closeSheet(tester);
      expect(find.byKey(const Key('setup-compact-also-chosen')), findsNothing);

      await pickCategory(tester, 'HAIR');

      expect(
        find.byKey(const ValueKey<String>('setup_compact_row_type-cut')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('setup_compact_row_type-classic')),
        findsNothing,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('setup-compact-also-chosen')))
            .data,
        l10nOf(tester).serviceSetupCompactAlsoChosen(typeClassic.nameUk),
      );
      // Back: the row is still included with its values.
      await pickCategory(tester, 'MANICURE');
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('setup-compact-summary-type-classic')),
            )
            .data,
        isNotNull,
      );
    });
  });

  group('phase 670 — same save as the non-compact screen', () {
    Future<List<MasterServiceBulkItem>> savedItems(
      WidgetTester tester, {
      required bool compact,
    }) async {
      final Harness host = Harness();
      List<MasterServiceBulkItem> captured = const <MasterServiceBulkItem>[];
      when(() => host.repo.bulkCreate(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as List<MasterServiceBulkItem>;
        return createdService;
      });
      await pumpScreen(tester, compact: compact, harness: host);
      await pickCategory(tester, 'MANICURE');
      if (compact) {
        await toggleCompact(tester, 'type-classic');
        await fillRowFixed(
          tester,
          'type-classic',
          duration: '60',
          price: '500',
        );
        await closeSheet(tester);
      } else {
        await toggleRowOn(tester, 'type-classic');
        await fillRowFixed(
          tester,
          'type-classic',
          duration: '60',
          price: '500',
        );
      }
      await save(tester);
      await pumpPastVelvetSnack(tester);
      return captured;
    }

    testWidgets('identical bulk payload, and a save pops `true`', (
      tester,
    ) async {
      final List<MasterServiceBulkItem> plain = await savedItems(
        tester,
        compact: false,
      );
      final List<MasterServiceBulkItem> compactItems = await savedItems(
        tester,
        compact: true,
      );
      expect(plain, hasLength(1));
      expect(compactItems, plain);
      expect(results, <Object?>[true, true]);
    });

    testWidgets('R9: at 1.3x text the title stays one line clear of the '
        'close button', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpScreen(tester, compact: true);

      expect(tester.takeException(), isNull);
      final Finder title = find.text(l10nOf(tester).serviceSetupTitle);
      final Rect close = tester.getRect(
        find.byKey(const Key('btn-setup-close')),
      );
      final Rect t = tester.getRect(title);
      expect(t.overlaps(close), isFalse);
      expect(t.left, greaterThanOrEqualTo(close.right));
      expect(tester.widget<Text>(title).maxLines, 1);
    });

    testWidgets('non-compact (default) has no strip and no compact rows', (
      tester,
    ) async {
      await pumpScreen(tester, compact: false);
      await pickCategory(tester, 'MANICURE');
      expect(find.byKey(_strip), findsNothing);
      expect(find.byKey(const Key('setup-compact-rows')), findsNothing);
      expect(find.byKey(const Key('setup_row_type-classic')), findsOneWidget);
    });
  });

  group('phase 670 — compact include toggle and blocked-save reveal (QA)', () {
    testWidgets('switching an included row off drops it from the payload', (
      tester,
    ) async {
      List<MasterServiceBulkItem> captured = const <MasterServiceBulkItem>[];
      when(() => h.repo.bulkCreate(any())).thenAnswer((inv) async {
        captured = inv.positionalArguments.first as List<MasterServiceBulkItem>;
        return createdService;
      });
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      for (final String id in <String>['type-classic', 'type-gel']) {
        await toggleCompact(tester, id);
        await fillRowFixed(tester, id, duration: '60', price: '500');
        await closeSheet(tester);
      }

      await toggleCompact(tester, 'type-gel');

      // A valid row switched off must not pop the sheet again.
      expect(find.byKey(_sheetDone), findsNothing);
      await save(tester);
      await pumpPastVelvetSnack(tester);
      expect(captured, hasLength(1));
    });

    testWidgets('switching an unfilled row off does not reopen the sheet', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await closeSheet(tester);

      await toggleCompact(tester, 'type-classic');

      expect(find.byKey(_sheetDone), findsNothing);
    });

    testWidgets('switching a valid row off then on keeps its values and does '
        'not reopen the sheet', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await fillRowFixed(tester, 'type-classic', duration: '60', price: '500');
      await closeSheet(tester);

      await toggleCompact(tester, 'type-classic');
      await toggleCompact(tester, 'type-classic');

      expect(find.byKey(_sheetDone), findsNothing);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('setup-compact-summary-type-classic')),
            )
            .style
            ?.color,
        isNot(BrandColors.error),
      );
    });

    testWidgets('a blocked save switches to the category of the flagged row '
        'and opens its sheet', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'HAIR');
      await toggleCompact(tester, 'type-cut');
      await closeSheet(tester);
      await pickCategory(tester, 'MANICURE');
      expect(
        find.byKey(const ValueKey<String>('setup_compact_row_type-cut')),
        findsNothing,
      );

      await save(tester);

      verifyNever(() => h.repo.bulkCreate(any()));
      expect(find.byKey(const Key('setup_row_type-cut')), findsOneWidget);
      await closeSheet(tester);
      expect(
        find.byKey(const ValueKey<String>('setup_compact_row_type-cut')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('setup_compact_row_type-classic')),
        findsNothing,
      );
    });
  });

  group('phase 670 — audit cycle 1', () {
    testWidgets('the strip chip `selected` flag follows the tap', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      bool selected(String slug) => tester
          .widget<CategoryChip>(find.byKey(ValueKey<String>('cat_$slug')))
          .selected;
      expect(selected('MANICURE'), isFalse);
      expect(selected('HAIR'), isFalse);

      await pickCategory(tester, 'MANICURE');
      expect(selected('MANICURE'), isTrue);
      expect(selected('HAIR'), isFalse);

      await pickCategory(tester, 'HAIR');
      expect(selected('MANICURE'), isFalse);
      expect(selected('HAIR'), isTrue);
    });

    testWidgets('a chip count follows only its own category toggles', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      int count(String slug) => tester
          .widget<CategoryChip>(find.byKey(ValueKey<String>('cat_$slug')))
          .includedCount;
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await closeSheet(tester);
      expect(count('MANICURE'), 1);
      expect(count('HAIR'), 0);
    });

    testWidgets('the duration quick-pick chips work inside the sheet', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');

      final Finder chip90 = find.descendant(
        of: find.byKey(const Key('setup_row_type-classic')),
        matching: find.byKey(const Key('duration_quick_pick_90')),
      );
      expect(chip90, findsOneWidget);
      await tester.tap(chip90);
      await tester.pumpAndSettle();
      expect(durationText(tester, 'type-classic'), '90');
    });

    Future<void> fillRange(
      WidgetTester tester, {
      required String min,
      required String max,
    }) async {
      final Finder card = find.byKey(const Key('setup_row_type-classic'));
      await tester.tap(
        find.descendant(
          of: card,
          matching: find.byKey(const Key('pricing-toggle-range')),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: card,
          matching: find.byKey(const Key('pricing-range-min')),
        ),
        min,
      );
      await tester.enterText(
        find.descendant(
          of: card,
          matching: find.byKey(const Key('pricing-range-max')),
        ),
        max,
      );
      await tester.tap(
        find.descendant(
          of: card,
          matching: find.byKey(const Key('duration_quick_pick_60')),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a range price (min < max) summarises as a band', (
      tester,
    ) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await fillRange(tester, min: '300', max: '700');
      await closeSheet(tester);

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('setup-compact-summary-type-classic')),
            )
            .data,
        l10nOf(tester).serviceSetupCompactSummary(
          60,
          ServicePriceDisplay.formatRange(300, 700),
        ),
      );
    });

    testWidgets('a range with max <= min has NO summary (the prompt stays) '
        'and the save is blocked', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await fillRange(tester, min: '700', max: '300');
      await closeSheet(tester);

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('setup-compact-summary-type-classic')),
            )
            .data,
        l10nOf(tester).serviceSetupRowMissingPrice,
      );
      await save(tester);
      verifyNever(() => h.repo.bulkCreate(any()));
    });

    testWidgets('a range with max == min has NO summary (boundary of '
        'hi <= lo)', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await fillRange(tester, min: '500', max: '500');
      await closeSheet(tester);

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('setup-compact-summary-type-classic')),
            )
            .data,
        l10nOf(tester).serviceSetupRowMissingPrice,
      );
    });

    testWidgets('two fast taps on a row open ONE sheet', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      await toggleCompact(tester, 'type-classic');
      await closeSheet(tester);

      final Finder open = find.byKey(
        const Key('btn-setup-compact-open-type-classic'),
      );
      // Two taps in the same frame (the first push is not on screen yet, so
      // a real second tap would hit the barrier): fire the row's handler twice.
      final VoidCallback? onTap = tester.widget<InkWell>(open).onTap;
      onTap!();
      onTap();
      await tester.pumpAndSettle();

      expect(find.byKey(_sheetDone), findsOneWidget);
      expect(find.byKey(const Key('setup_row_type-classic')), findsOneWidget);
      await closeSheet(tester);
      expect(find.byKey(_sheetDone), findsNothing);
    });

    testWidgets('taps on TWO DIFFERENT rows in the same frame open exactly '
        'one sheet', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      for (final String id in <String>['type-classic', 'type-gel']) {
        await toggleCompact(tester, id);
        await closeSheet(tester);
      }

      VoidCallback open(String id) => tester
          .widget<InkWell>(find.byKey(Key('btn-setup-compact-open-$id')))
          .onTap!;
      open('type-classic')();
      open('type-gel')();
      await tester.pumpAndSettle();

      expect(find.byKey(_sheetDone), findsOneWidget);
      expect(find.byKey(const Key('setup_row_type-classic')), findsOneWidget);
      expect(find.byKey(const Key('setup_row_type-gel')), findsNothing);
      await closeSheet(tester);
      expect(find.byKey(_sheetDone), findsNothing);
    });

    testWidgets('compact has NO «Не знайшли» prompts; the normal screen has '
        'both', (tester) async {
      await pumpScreen(tester, compact: true);
      await pickCategory(tester, 'MANICURE');
      expect(find.byKey(const Key('btn-setup-request-category')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('suggest_type_MANICURE')),
        findsNothing,
      );

      await pumpScreen(tester, compact: false);
      await pickCategory(tester, 'MANICURE');
      expect(
        find.byKey(const Key('btn-setup-request-category')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('suggest_type_MANICURE')),
        findsOneWidget,
      );
    });
  });
}
