// Phase 672 (QA gap 3) — the PRODUCTION `InviteStaffScreen` at 360x740.
//
// Guards the promotion `_RoleToggle` -> `SalonRoleToggle` (D1: "InviteStaffScreen
// byte-identical"). The baselines were generated from the COMMITTED (HEAD)
// screen + its private toggle, then re-run unchanged against the promoted
// widget — see the QA report. Two states: default («Майстер» selected) and
// «Адмін» selected (the toggle's animated thumb moved). Text is obscured in CI
// golden mode, so these pin geometry (toggle track, thumb, field, CTA, strip).

import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/invite_status.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_invite.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/invite_staff_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes/fake_salon_repository.dart';
import 'helpers/golden_pump.dart';

const String _salonId = 'salon-1';

FakeSalonRepository _repo() => FakeSalonRepository(
  salon: const Salon(id: _salonId, name: 'Studio Lumière'),
  salonInvites: <SalonInvite>[
    SalonInvite(
      inviteId: 'i-1',
      recipientPhone: '+380671234501',
      role: SalonStaffRole.master,
      status: InviteStatus.pending,
      createdAt: goldenReviewCreatedAt(1),
      expiresAt: goldenReviewCreatedAt(1).add(const Duration(hours: 48)),
    ),
  ],
);

List<Object> _overrides() => <Object>[
  salonRepositoryProvider.overrideWithValue(_repo()),
  screenProtectionProvider.overrideWithValue(ScreenProtectionManager()),
];

void main() {
  const Size size = Size(360, 740);

  goldenTest(
    'invite staff screen — master selected (360x740)',
    fileName: 'invite_staff_master_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(overrides: _overrides(), width: 360),
    builder: () => const InviteStaffScreen(salonId: _salonId),
  );

  goldenTest(
    'invite staff screen — admin selected (360x740)',
    fileName: 'invite_staff_admin_360',
    constraints: BoxConstraints.tight(size),
    whilePerforming: (WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('invite_role_admin')));
      await tester.pumpAndSettle();
      return null;
    },
    pumpWidget: goldenPumpWidget(overrides: _overrides(), width: 360),
    builder: () => const InviteStaffScreen(salonId: _salonId),
  );
}
