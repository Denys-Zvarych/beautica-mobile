// M685 — pixel lock for the salon «Налаштування» hub, owner and admin.

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_settings_screen.dart';
import 'package:mocktail/mocktail.dart';

import 'helpers/golden_pump.dart';

const String _salonId = 'salon-1';

class _MockLinksRepo extends Mock implements BookingLinksRepository {}

class _StubAuth extends AuthNotifier {
  _StubAuth(this._role);

  final UserRole _role;

  @override
  Future<AuthSession> build() async => AuthSession.authenticated(
    user: User(
      id: 'user-1',
      email: 'user@beautica.ua',
      role: _role,
      firstName: 'Оксана',
      lastName: 'Швець',
    ),
    accessToken: 'tok',
  );
}

class _StubProfile extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async => (
    const Salon(id: _salonId, name: 'Velvet Studio'),
    const <SalonStaffMember>[],
  );
}

List<Object> _overrides(UserRole role) {
  final _MockLinksRepo links = _MockLinksRepo();
  when(links.getMine).thenAnswer(
    (_) async =>
        const BookingLinks(shareEnabled: false, links: <BookingLink>[]),
  );
  return <Object>[
    authProvider.overrideWith(() => _StubAuth(role)),
    salonManagementProfileProvider(_salonId).overrideWith(_StubProfile.new),
    bookingLinksRepositoryProvider.overrideWithValue(links),
  ];
}

void main() {
  const double width = 360;

  goldenTest(
    'salon settings — owner',
    fileName: 'salon_settings_owner_360_1x',
    constraints: BoxConstraints.tight(const Size(width, 900)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(
      width: width,
      overrides: _overrides(UserRole.salonOwner),
    ),
    builder: () => const SalonSettingsScreen(salonId: _salonId),
  );

  goldenTest(
    'salon settings — admin',
    fileName: 'salon_settings_admin_360_1x',
    constraints: BoxConstraints.tight(const Size(width, 900)),
    textScaleFactor: 1.0,
    pumpWidget: goldenPumpWidget(
      width: width,
      overrides: _overrides(UserRole.salonAdmin),
    ),
    builder: () => const SalonSettingsScreen(salonId: _salonId),
  );
}
