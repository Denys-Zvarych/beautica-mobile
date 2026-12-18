// Phase 672 — the salon hub's «Команда» task (`SalonTeamTaskScreen`) at
// 360x740, mirroring the approved preview gallery `?s=11` (empty), `?s=12`
// (two joined + two sent invites) and `?s=13` (three rows, one with an inline
// error, «Надіслати запрошення (3)»). NEW baselines only. Text is obscured in
// CI golden mode, so these pin geometry (rows, toggles, strip, pinned CTA).

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_invite_batch_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/invite_draft_row.dart';
import 'package:beautica_mobile/features/salon/domain/invite_status.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_invite.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_team_task_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes/fake_salon_repository.dart';
import 'helpers/golden_pump.dart';

const String _salonId = 'salon-1';

class _StubAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'owner-1',
      email: 'olena@beautica.ua',
      role: UserRole.salonOwner,
      firstName: 'Олена',
      lastName: 'Ковальчук',
    ),
    accessToken: 't',
  );
}

/// The page with three seeded rows (preview `?s=13`).
class _ThreeRows extends SalonInviteBatch {
  @override
  SalonInviteBatchState build(String salonId) => const SalonInviteBatchState(
    rows: <InviteDraftRow>[
      InviteDraftRow(id: 'a', phone: '+380 67 455 12 90'),
      InviteDraftRow(
        id: 'b',
        phone: '+380 93 41',
        clientError: InviteRowClientError.notUaMobile,
      ),
      InviteDraftRow(
        id: 'c',
        phone: '+380 50 777 31 08',
        role: UserRole.salonAdmin,
      ),
    ],
  );
}

SalonInvite _invite(String id, String phone, SalonStaffRole role) =>
    SalonInvite(
      inviteId: id,
      recipientPhone: phone,
      role: role,
      status: InviteStatus.pending,
      createdAt: goldenReviewCreatedAt(1),
      expiresAt: goldenReviewCreatedAt(1).add(const Duration(hours: 48)),
    );

const Salon _salon = Salon(id: _salonId, name: 'Studio Lumière');

/// «2 joined, 2 sent» (preview `_filled()`).
FakeSalonRepository _filledRepo() => FakeSalonRepository(
  salon: _salon,
  staff: const <SalonStaffMember>[
    SalonStaffMember(
      userId: 'm-1',
      masterId: 'm-1',
      role: SalonStaffRole.master,
      firstName: 'Олена',
      lastName: 'Т',
    ),
    SalonStaffMember(
      userId: 'm-2',
      masterId: 'm-2',
      role: SalonStaffRole.master,
      firstName: 'Ірина',
      lastName: 'К',
    ),
  ],
  salonInvites: <SalonInvite>[
    _invite('i-1', '+380671234501', SalonStaffRole.master),
    _invite('i-2', '+380501234502', SalonStaffRole.admin),
  ],
);

List<Object> _overrides(
  FakeSalonRepository repo, {
  bool threeRows = false,
}) => <Object>[
  authProvider.overrideWith(_StubAuth.new),
  salonRepositoryProvider.overrideWithValue(repo),
  if (threeRows) salonInviteBatchProvider.overrideWith2((_) => _ThreeRows()),
];

void main() {
  const Size size = Size(360, 740);

  goldenTest(
    'salon setup team — empty (360x740)',
    fileName: 'salon_setup_team_empty_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(
      overrides: _overrides(FakeSalonRepository(salon: _salon)),
      width: 360,
    ),
    builder: () => const SalonTeamTaskScreen(salonId: _salonId),
  );

  goldenTest(
    'salon setup team — sent invites (360x740)',
    fileName: 'salon_setup_team_sent_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(
      overrides: _overrides(_filledRepo()),
      width: 360,
    ),
    builder: () => const SalonTeamTaskScreen(salonId: _salonId),
  );

  goldenTest(
    'salon setup team — three rows, one error (360x740)',
    fileName: 'salon_setup_team_rows_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(
      overrides: _overrides(_filledRepo(), threeRows: true),
      width: 360,
    ),
    builder: () => const SalonTeamTaskScreen(salonId: _salonId),
  );
}
