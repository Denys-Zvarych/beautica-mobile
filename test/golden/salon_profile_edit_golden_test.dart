// Phase 686 — settings «Про салон» (`SalonProfileEditScreen`) at 360x740: the
// filled form, and the same form with the inline Instagram error. Text is
// obscured in CI golden mode, so these pin geometry (subheading, three fields,
// counter, error line, pinned CTA).

import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_profile_edit_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/golden_pump.dart';

const String _salonId = 'salon-1';

class _StubProfile extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async => (
    const Salon(
      id: _salonId,
      name: 'Studio Lumière',
      description:
          'Студія манікюру й брів біля метро Хрещатик. Працюємо щодня '
          'з 10:00 до 20:00, приймаємо за записом.',
      instagramUrl: 'studio_lumiere',
    ),
    const <SalonStaffMember>[],
  );
}

List<Object> _overrides() => <Object>[
  salonManagementProfileProvider(_salonId).overrideWith(_StubProfile.new),
];

void main() {
  const Size size = Size(360, 740);

  goldenTest(
    'salon profile edit — filled (360x740)',
    fileName: 'salon_profile_edit_filled_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(overrides: _overrides(), width: 360),
    builder: () => const SalonProfileEditScreen(salonId: _salonId),
  );

  goldenTest(
    'salon profile edit — Instagram error (360x740)',
    fileName: 'salon_profile_edit_error_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: (WidgetTester tester, Widget widget) async {
      await goldenPumpWidget(overrides: _overrides(), width: 360)(
        tester,
        widget,
      );
      await tester.enterText(
        find.byKey(const Key('salon_instagram')),
        'bad handle!',
      );
      await tester.pumpAndSettle();
    },
    builder: () => const SalonProfileEditScreen(salonId: _salonId),
  );
}
