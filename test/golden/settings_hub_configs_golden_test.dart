// Phase 137 (21.15) — pixel lock for the three `SettingsHubScreen`
// configurations: default (INDEPENDENT_MASTER), SALON_ADMIN and SALON_OWNER.
//
// M679 (R-a): the baselines were regenerated without the «Контакти» row and the
// «Email для сповіщень» card (both moved into «Вхід і безпека»).

import 'package:beautica_mobile/features/master/presentation/settings_hub_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';

import 'helpers/golden_pump.dart';

void main() {
  const double width = 360;

  goldenTest(
    'settings hub — default (master) config',
    fileName: 'settings_hub_master_360_1x',
    constraints: BoxConstraints.tight(const Size(width, 760)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: width),
    builder: () => const SettingsHubScreen(),
  );

  goldenTest(
    'settings hub — admin config',
    fileName: 'settings_hub_admin_360_1x',
    constraints: BoxConstraints.tight(const Size(width, 760)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: width),
    builder: () => const SettingsHubScreen(
      showLocation: false,
      personalInfoRoute: RouteNames.adminEditPersonal,
      fallbackHomeRoute: RouteNames.adminOwnProfile,
    ),
  );

  goldenTest(
    'settings hub — owner config',
    fileName: 'settings_hub_owner_360_1x',
    constraints: BoxConstraints.tight(const Size(width, 760)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: width),
    builder: () => const SettingsHubScreen(
      showLocation: false,
      personalInfoRoute: RouteNames.ownerEditPersonal,
      fallbackHomeRoute: RouteNames.ownerMasterProfile,
    ),
  );
}
