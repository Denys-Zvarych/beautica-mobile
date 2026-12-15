// Phase 663 (D4) — `ServiceSetupScreen` with the additive `intro` the setup
// hub passes («Що ви пропонуєте?» + lead under the top bar). The screen's own
// goldens (`service_setup_category_golden_test.dart`) have no `intro` and stay
// green without an update — that is the proof the additive param changed
// nothing for existing callers.
//
// Fixtures + fakes come from the screen test harness; text is obscured in CI
// golden mode, so this pins the intro block's position/size under the bar.

import 'package:beautica_mobile/features/master/presentation/setup/widgets/setup_task_intro.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/presentation/service_setup_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart' hide BoxConstraints, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;

import '../features/services/presentation/service_setup_test_harness.dart';
import 'helpers/golden_pump.dart';

void main() {
  const double width = 360;

  goldenTest(
    'service setup — with the hub intro (360 dp)',
    fileName: 'service_setup_intro_360',
    constraints: BoxConstraints.tight(const Size(width, 900)),
    pumpWidget: goldenPumpWidget(
      width: width,
      overrides: Harness().overrides(
        categories: const AsyncData(<ServiceCategoryOption>[manicure]),
      ),
    ),
    builder: () => Builder(
      builder: (BuildContext context) {
        final AppLocalizations l10n = AppLocalizations.of(context);
        return ServiceSetupScreen(
          fromSetup: true,
          intro: SetupTaskIntro(
            title: l10n.setupHubServicesIntroTitle,
            lead: l10n.setupHubServicesIntroLead,
          ),
        );
      },
    ),
  );
}
