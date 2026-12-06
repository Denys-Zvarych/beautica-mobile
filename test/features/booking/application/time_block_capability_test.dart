// Phase 612 — role matrix of timeBlockWriteEnabled / timeBlockReadEnabled.
// Write: INDEPENDENT_MASTER, SALON_OWNER, SALON_ADMIN. Read: those + SALON_MASTER
// (own notes, read-only). CLIENT and an unsettled role: neither.
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking/application/bookings_capability.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';

class _As extends AuthNotifier {
  _As(this.role);
  final UserRole? role;

  @override
  Future<AuthSession> build() async => role == null
      ? const AuthSession.unauthenticated()
      : AuthSession.authenticated(
          user: User(
            id: 'u',
            email: 'a@beautica.ua',
            role: role!,
            firstName: 'Т',
            lastName: 'Ю',
          ),
          accessToken: 'tok',
        );
}

Future<({bool write, bool read})> _caps(UserRole? role) async {
  final ProviderContainer c = ProviderContainer(
    retry: beauticaProviderRetry,
    overrides: [
      authProvider.overrideWith(() => _As(role)),
      authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
    ],
  );
  addTearDown(c.dispose);
  await c.read(authProvider.future);
  return (
    write: c.read(timeBlockWriteEnabledProvider),
    read: c.read(timeBlockReadEnabledProvider),
  );
}

void main() {
  for (final UserRole r in <UserRole>[
    UserRole.independentMaster,
    UserRole.salonOwner,
    UserRole.salonAdmin,
  ]) {
    test('${r.name}: write + read', () async {
      expect(await _caps(r), (write: true, read: true));
    });
  }

  test('SALON_MASTER: read only, no write', () async {
    expect(await _caps(UserRole.salonMaster), (write: false, read: true));
  });

  test('CLIENT: neither', () async {
    expect(await _caps(UserRole.client), (write: false, read: false));
  });

  test('unauthenticated: neither', () async {
    expect(await _caps(null), (write: false, read: false));
  });
}
