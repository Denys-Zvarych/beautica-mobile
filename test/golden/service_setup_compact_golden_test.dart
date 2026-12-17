// Phase 670 — `ServiceSetupScreen(compact: true)`, the salon hub's services
// task, at 360x740 (one screen, no page scroll). Mirrors the approved preview
// `docs/signup-designs/SalonOnboarding` gallery `?s=6` (no category chosen),
// `?s=7` (two services chosen) and the open duration/price sheet. The
// non-compact screen's goldens (`service_setup_category_golden_test.dart`,
// `service_setup_intro_golden_test.dart`, `service_setup_row_copy_golden_test
// .dart`) are untouched — the proof `compact` is additive.
//
// Fixtures + fakes come from the screen test harness; text is obscured in CI
// golden mode, so these pin geometry (strip, 52 dp rows, sheet height).

import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/domain/service_type_option.dart';
import 'package:beautica_mobile/features/services/presentation/service_setup_screen.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart' hide BoxConstraints, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';

import '../features/services/presentation/service_setup_test_harness.dart';
import 'helpers/golden_pump.dart';

void main() {
  const double width = 360;
  const Size size = Size(width, 740);

  List<Object> overrides() => Harness().overrides(
    categories: const AsyncData(<ServiceCategoryOption>[manicure, hair]),
    typesBySlug: <String, List<ServiceTypeOption>>{
      'MANICURE': <ServiceTypeOption>[typeClassic, typeGel, typeArt],
      'HAIR': <ServiceTypeOption>[typeCut],
    },
  );

  Widget screen() => Builder(
    builder: (BuildContext context) {
      final AppLocalizations l10n = AppLocalizations.of(context);
      return ServiceSetupScreen(
        fromSetup: true,
        compact: true,
        intro: SetupTaskIntro(
          title: l10n.salonSetupServicesIntroTitle,
          lead: l10n.salonSetupServicesIntroLead,
        ),
      );
    },
  );

  Future<void> choose(WidgetTester tester, String typeId, String price) async {
    await tester.tap(find.byKey(Key('setup_compact_toggle_$typeId')));
    await tester.pumpAndSettle();
    await fillRowFixed(tester, typeId, duration: '60', price: price);
    await tester.tap(find.byKey(const Key('btn-setup-compact-sheet-done')));
    await tester.pumpAndSettle();
  }

  goldenTest(
    'service setup compact — no category chosen (360x740)',
    fileName: 'service_setup_compact_empty_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(overrides: overrides(), width: width),
    builder: screen,
  );

  goldenTest(
    'service setup compact — two services chosen (360x740)',
    fileName: 'service_setup_compact_chosen_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(overrides: overrides(), width: width),
    whilePerforming: (WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey<String>('cat_MANICURE')));
      await tester.pumpAndSettle();
      await choose(tester, 'type-classic', '500');
      await choose(tester, 'type-gel', '650');
      return;
    },
    builder: screen,
  );

  goldenTest(
    'service setup compact — duration + price sheet open (360x740)',
    fileName: 'service_setup_compact_sheet_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(overrides: overrides(), width: width),
    whilePerforming: (WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey<String>('cat_MANICURE')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('setup_compact_toggle_type-art')));
      await tester.pumpAndSettle();
      return;
    },
    builder: screen,
  );
}
