import 'dart:ui' as ui;

// [ServiceSetupScreen] widget tests: phase 662 — duration quick-pick chips
// on the add-services rows (SVC-66). Fixtures live in
// `service_setup_test_harness.dart`.

import 'package:beautica_mobile/features/services/domain/master_service_input.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/domain/service_type_option.dart';
import 'package:beautica_mobile/features/services/presentation/widgets/duration_quick_picks.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'service_setup_test_harness.dart';

void main() {
  late Harness h;

  setUp(() {
    h = Harness();
    registerFallbackValue(const <MasterServiceBulkItem>[]);
  });

  const String classic = 'type-classic';
  const String copy1 = 'type-classic_copy_1';

  Future<void> pumpSetup(WidgetTester tester) async {
    await pump(
      tester,
      h,
      surfaceSize: const Size(414, 2000),
      overrides: h.overrides(
        categories: const AsyncData(<ServiceCategoryOption>[manicure]),
        typesBySlug: <String, List<ServiceTypeOption>>{
          'MANICURE': <ServiceTypeOption>[typeClassic, typeGel],
        },
      ),
    );
    await expand(tester, 'MANICURE');
    await toggleRowOn(tester, classic);
  }

  Finder chip(String keyId, int m) => find.descendant(
    of: find.byKey(Key('setup_row_$keyId')),
    matching: find.byKey(Key('duration_quick_pick_$m')),
  );

  bool selected(WidgetTester tester, String keyId, int m) =>
      tester
          .getSemantics(chip(keyId, m))
          .getSemanticsData()
          .flagsCollection
          .isSelected ==
      ui.Tristate.isTrue;

  Future<void> tapChip(WidgetTester tester, String keyId, int m) async {
    await tester.ensureVisible(chip(keyId, m));
    await tester.pumpAndSettle();
    await tester.tap(chip(keyId, m));
    await tester.pumpAndSettle();
  }

  group('phase 662 — duration quick-pick chips on the setup row', () {
    testWidgets('a new included row: empty duration, chips shown, none '
        'selected (M472)', (tester) async {
      await pumpSetup(tester);

      expect(durationText(tester, classic) ?? '', isEmpty);
      for (final int m in kDurationQuickPickMinutes) {
        expect(chip(classic, m), findsOneWidget);
        expect(selected(tester, classic, m), isFalse);
      }
    });

    testWidgets('chip «1,5 год» + a price completes the row; the bulk body '
        'carries durationMinutes 90', (tester) async {
      final captured = <List<MasterServiceBulkItem>>[];
      when(() => h.repo.bulkCreate(any())).thenAnswer((inv) async {
        captured.add(
          inv.positionalArguments.first as List<MasterServiceBulkItem>,
        );
        return createdService;
      });
      await pumpSetup(tester);
      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      expect(find.text(l10n.durationQuickPick90), findsOneWidget);

      await tapChip(tester, classic, 90);
      expect(durationText(tester, classic), '90');
      expect(selected(tester, classic, 90), isTrue);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('setup_row_$classic')),
          matching: find.byKey(const Key('pricing-fixed-amount')),
        ),
        '500',
      );
      await tester.pumpAndSettle();
      expect(saveOnPressed(tester), isNotNull);

      await tester.tap(find.byKey(const Key('btn-setup-save')));
      await tester.pumpAndSettle();
      expect(captured.single.single.durationMinutes, 90);
    });

    testWidgets('two rows of one type both set to 60 by chip hit the same '
        'inline pair-rule error as typing (SVC-12)', (tester) async {
      await pumpSetup(tester);
      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      await tapChip(tester, classic, 60);
      await tester.ensureVisible(
        find.byKey(const Key('btn-setup-row-add-copy-$classic')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('btn-setup-row-add-copy-$classic')),
      );
      await tester.pumpAndSettle();
      expect(durationText(tester, copy1) ?? '', isEmpty);

      await tapChip(tester, copy1, 60);

      expect(
        find.descendant(
          of: find.byKey(const Key('setup_row_$copy1')),
          matching: find.text(l10n.serviceSetupCopyCollision),
        ),
        findsOneWidget,
      );
    });
  });
}
