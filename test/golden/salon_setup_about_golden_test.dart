// Phase 671 — the salon hub's «Про салон» task (`SalonAboutTaskScreen`) at
// 360x740, mirroring the approved preview `docs/signup-designs/SalonOnboarding`
// gallery `?s=10`. Empty (Save disabled) and filled (description + Instagram,
// Save live). NEW baselines only. Text is obscured in CI golden mode, so these
// pin geometry (intro, two fields, counter, pinned CTA).

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_about_task_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes/fake_salon_repository.dart';
import 'helpers/golden_pump.dart';

const String _salonId = 'salon-1';

class _StubAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'user-1',
      email: 'olena@beautica.ua',
      role: UserRole.salonOwner,
      firstName: 'Олена',
      lastName: 'Ковальчук',
    ),
    accessToken: 't',
  );
}

List<Object> _overrides(Salon salon) => <Object>[
  authProvider.overrideWith(_StubAuth.new),
  salonRepositoryProvider.overrideWithValue(FakeSalonRepository(salon: salon)),
];

void main() {
  const Size size = Size(360, 740);

  goldenTest(
    'salon setup about — empty (360x740)',
    fileName: 'salon_setup_about_empty_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(
      overrides: _overrides(const Salon(id: _salonId, name: 'Studio Lumière')),
      width: 360,
    ),
    builder: () => const SalonAboutTaskScreen(salonId: _salonId),
  );

  goldenTest(
    'salon setup about — filled (360x740)',
    fileName: 'salon_setup_about_filled_360',
    constraints: BoxConstraints.tight(size),
    pumpWidget: goldenPumpWidget(
      overrides: _overrides(
        const Salon(
          id: _salonId,
          name: 'Studio Lumière',
          description:
              'Студія манікюру й брів біля метро Хрещатик. Працюємо щодня '
              'з 10:00 до 20:00, приймаємо за записом.',
          instagramUrl: 'studio_lumiere',
        ),
      ),
      width: 360,
    ),
    builder: () => const SalonAboutTaskScreen(salonId: _salonId),
  );
}
