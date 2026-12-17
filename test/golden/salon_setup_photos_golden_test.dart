// Phase 671 — the salon hub's «Фото» task (`SalonPhotosTaskScreen`) at 360x740,
// one screen with no page scroll. Mirrors the approved preview
// `docs/signup-designs/SalonOnboarding` gallery `?s=8` (empty) and `?s=9`
// (filled: cover, logo, owner avatar, two strips with photos).
//
// NEW baselines only — the master «Фото» goldens (`photos_task_golden_test`),
// the salon logo / cover and avatar-editor ones are untouched: the proof the
// additive `tileExtent` / `ringDiameter` params change nothing for them.
// Text is obscured in CI golden mode, so these pin geometry (cover + overlapping
// logo, 64 dp strips and avatar, section cards).

import 'package:alchemist/alchemist.dart' show PumpWidget;
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_photos_task_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes/fake_salon_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import 'helpers/golden_pump.dart';
import 'helpers/photo_state_golden.dart';

const String _salonId = 'salon-1';
const String _masterId = 'master-1';

const User _user = User(
  id: 'user-1',
  email: 'olena@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Олена',
  lastName: 'Ковальчук',
);

class _StubAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _user, accessToken: 't');
}

class _StubProfile extends MasterProfile {
  _StubProfile(this._avatarUrl);
  final String? _avatarUrl;

  @override
  Future<Master> build() async => Master(
    id: _masterId,
    salonId: _salonId,
    firstName: 'Олена',
    lastName: 'Ковальчук',
    avgRating: 0,
    reviewCount: 0,
    type: MasterType.salonOwner,
    avatarUrl: _avatarUrl,
  );
}

class _StubPortfolio extends PortfolioNotifier {
  _StubPortfolio(this._photos);
  final List<PortfolioPhoto> _photos;
  @override
  Future<List<PortfolioPhoto>> build(PortfolioOwner owner) async => _photos;
}

List<Object> _overrides({required bool filled}) => <Object>[
  authProvider.overrideWith(_StubAuth.new),
  masterProfileProvider.overrideWith(
    () => _StubProfile(filled ? kGoldenAllowedUrl : null),
  ),
  secureStorageProvider.overrideWithValue(FakeSecureStorage()),
  salonRepositoryProvider.overrideWithValue(
    FakeSalonRepository(
      salon: Salon(
        id: _salonId,
        name: 'Studio Lumière',
        avatarUrl: filled ? kGoldenAllowedUrl : null,
        coverImageUrl: filled ? kGoldenAllowedUrl : null,
      ),
    ),
  ),
  portfolioProvider.overrideWith2(
    (_) => _StubPortfolio(<PortfolioPhoto>[
      if (filled)
        for (int i = 0; i < 6; i++)
          PortfolioPhoto(id: 'p$i', url: kGoldenAllowedUrl),
    ]),
  ),
];

/// [goldenPumpWidget] plus a real-time wait so the fake-cache images finish
/// their off-fake-clock decode (see `photos_task_golden_test`).
PumpWidget _pump({required bool filled}) {
  final PumpWidget base = goldenPumpWidget(
    width: 360,
    overrides: _overrides(filled: filled),
  );
  return (WidgetTester tester, Widget child) async {
    await base(tester, child);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
  };
}

void main() {
  registerPhotoGoldenMedia();

  goldenTest(
    'salon setup photos — empty (360x740)',
    fileName: 'salon_setup_photos_empty_360',
    constraints: BoxConstraints.tight(const Size(360, 740)),
    pumpWidget: _pump(filled: false),
    builder: () =>
        const SalonPhotosTaskScreen(salonId: _salonId, masterId: _masterId),
  );

  goldenTest(
    'salon setup photos — filled (360x740)',
    fileName: 'salon_setup_photos_filled_360',
    constraints: BoxConstraints.tight(const Size(360, 740)),
    pumpWidget: _pump(filled: true),
    builder: () =>
        const SalonPhotosTaskScreen(salonId: _salonId, masterId: _masterId),
  );
}
