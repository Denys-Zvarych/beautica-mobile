// Phase 667 (R7) — rewire proof for the master «Контакти» Instagram field.
//
// The field block + validator were PROMOTED out of `ContactsEditScreen` into
// `MasterInstagramField` / `validateMasterInstagram`. These baselines were
// generated from the PRE-promotion screen and re-run, unchanged (no
// --update-goldens), against the rewired screen. Text renders as Ahem bars:
// this proves layout, not copy.
//
// Scenario: prefilled valid handle (error rendering is covered by the
// contacts widget tests).

import 'package:alchemist/alchemist.dart' show PumpWidget;
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/contacts_edit_screen.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/fakes/fake_secure_storage.dart';
import 'helpers/golden_pump.dart';

class _MockMasterRepository extends Mock implements MasterRepository {}

const User _user = User(
  id: 'user-1',
  email: 'olena@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Олена',
  lastName: 'Ковальчук',
);

Master _master(String instagram) => Master(
  id: 'user-1',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  phoneNumber: '+380 50 123 45 67',
  instagram: instagram,
  avgRating: 4.8,
  reviewCount: 10,
  type: MasterType.independentMaster,
);

class _StubAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _user, accessToken: 't');
}

class _StubProfile extends MasterProfile {
  _StubProfile(this._m);
  final Master _m;
  @override
  Future<Master> build() async => _m;
}

PumpWidget _pump(String instagram) => goldenPumpWidget(
  width: 360,
  overrides: <Object>[
    authProvider.overrideWith(_StubAuth.new),
    masterProfileProvider.overrideWith(() => _StubProfile(_master(instagram))),
    masterRepositoryProvider.overrideWithValue(_MockMasterRepository()),
    secureStorageProvider.overrideWithValue(FakeSecureStorage()),
  ],
);

void main() {
  goldenTest(
    'master contacts — instagram prefilled',
    fileName: 'contacts_edit_instagram_360_1x',
    constraints: BoxConstraints.tight(const Size(360, kGoldenHeight)),
    pumpWidget: _pump('@olena_nails'),
    builder: () => const ContactsEditScreen(),
  );
}
