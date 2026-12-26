// M685 — pixel lock for the CLIENT «Налаштування» hub, baselined before the
// `LogoutSettingsRow` promotion.

import 'package:beautica_mobile/features/home/presentation/client_settings_hub_screen.dart';

import 'helpers/golden_pump.dart';

void main() {
  const double width = 360;

  goldenTest(
    'client settings hub',
    fileName: 'client_settings_hub_360_1x',
    constraints: BoxConstraints.tight(const Size(width, 760)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(width: width),
    builder: () => const ClientSettingsHubScreen(),
  );
}
