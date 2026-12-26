// M685 — E2E: the salon «Налаштування» path, through the REAL router and the
// fake backend.
//
//  1/2. Admin / owner: salon «Налаштування» → «Акаунт» → «Вхід і безпека»
//       shows the viewer's OWN number, never the salon's public `salonPhone`
//       (UD1, user 2026-12-22).
//  3.   Owner: salon «Контакти» opens with «Зберегти» disabled, an edit
//       enables it, save returns to the salon settings.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/settings_row.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/ua_phone_input_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

const String _kAdminSalonId = 'salon-admin-1';
const String _kOwnerSalonId = 'salon-xyz';

/// The owner persona's own `/users/me` number in `support/fake_backend.dart`.
const String _kOwnerPhone = '+380502222222';

FakeBackend _ownerBackend() => FakeBackend()
  ..currentRole = UserRole.salonOwner
  ..mePhoneVerified = true
  ..mySalons = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': _kOwnerSalonId,
      'ownerId': 'user-owner-1',
      'name': 'Студія Краси «Камелія»',
      'city': 'Київ',
      'cityId': 'city-kyiv',
      'oblastId': 'oblast-kyiv',
      'street': 'Хрещатик',
      'buildingNo': '12',
      'isActive': true,
      'isPrimary': true,
    },
  ];

Future<GoRouter> _openSalonSettings(
  WidgetTester tester,
  FakeBackend fb,
  UserRole role,
  String salonId,
) async {
  final GoRouter router = await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, role);
  await AppHarness.settle(tester);
  router.go(RouteNames.salonManageSettings(salonId));
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.salonManageSettings(salonId));
  return router;
}

Future<void> _expectOwnPhoneInSignInSecurity(
  WidgetTester tester,
  FakeBackend fb,
  GoRouter router,
  String ownPhone,
) async {
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('row-salon-general')),
  );
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.settings);
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('row-sign-in-security')),
  );
  await AppHarness.settle(tester);
  AppHarness.expectLocation(router, RouteNames.settingsSignInMethods);

  await AppHarness.pumpUntilFound(
    tester,
    find.byKey(const Key('row-contact-phone')),
  );
  expect(
    tester
        .widget<SettingsRow>(find.byKey(const Key('row-contact-phone')))
        .value,
    UaPhoneInputFormatter.display(ownPhone),
  );
  final String salonPhone = fb.salonPhone!;
  for (final String shown in <String>[
    salonPhone,
    UaPhoneInputFormatter.display(salonPhone),
  ]) {
    expect(
      find.textContaining(shown),
      findsNothing,
      reason: 'the salon public number must never reach this screen',
    );
  }
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('admin: salon settings → «Акаунт» → «Вхід і безпека» shows the '
      "admin's own number only", (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.salonAdmin
        ..mePhoneVerified = true;
      final GoRouter router = await _openSalonSettings(
        tester,
        fb,
        UserRole.salonAdmin,
        _kAdminSalonId,
      );
      await _expectOwnPhoneInSignInSecurity(tester, fb, router, fb.adminPhone!);
    });
  });

  testWidgets("owner: the same path shows the owner's own number only", (
    tester,
  ) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _ownerBackend();
      final GoRouter router = await _openSalonSettings(
        tester,
        fb,
        UserRole.salonOwner,
        _kOwnerSalonId,
      );
      await _expectOwnPhoneInSignInSecurity(tester, fb, router, _kOwnerPhone);
    });
  });

  testWidgets('owner: salon «Про салон» — Instagram change → save → salon '
      'settings → reopen shows it', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _ownerBackend();
      final GoRouter router = await _openSalonSettings(
        tester,
        fb,
        UserRole.salonOwner,
        _kOwnerSalonId,
      );
      expect(find.byKey(const Key('row-salon-contacts')), findsNothing);
      final Finder about = find.byKey(const Key('row-salon-about'));
      await AppHarness.tapVisible(tester, about);
      await AppHarness.settle(tester);

      final Finder save = find.byKey(const Key('save_salon_profile'));
      final Finder saveGesture = find.descendant(
        of: save,
        matching: find.byType(GestureDetector),
      );
      await AppHarness.pumpUntilFound(tester, save);
      expect(
        tester.getSemantics(saveGesture),
        isSemantics(hasEnabledState: true, isEnabled: false),
      );

      final Finder instagram = find.byKey(const Key('salon_instagram'));
      await tester.ensureVisible(instagram);
      await tester.enterText(instagram, 'parity_handle');
      await tester.pump();
      expect(
        tester.getSemantics(saveGesture),
        isSemantics(hasEnabledState: true, isEnabled: true),
      );

      await AppHarness.tapVisible(tester, save);
      await AppHarness.settle(tester);
      // fixed-wait-ok: lets the real async PATCH round-trip + pop land.
      await tester.pump(const Duration(milliseconds: 500));
      await AppHarness.settle(tester);

      expect(fb.updateSalonCalls, 1);
      expect(fb.lastUpdateSalonBody!['instagramUrl'], 'parity_handle');
      expect(fb.lastUpdateSalonBody!['phone'], isNull);
      AppHarness.expectLocation(
        router,
        RouteNames.salonManageSettings(_kOwnerSalonId),
      );

      await AppHarness.tapVisible(tester, about);
      await AppHarness.settle(tester);
      await AppHarness.pumpUntilFound(tester, instagram);
      expect(
        tester.widget<TextField>(instagram).controller!.text,
        'parity_handle',
      );
    });
  });
}
