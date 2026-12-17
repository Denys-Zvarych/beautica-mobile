// Phase 664 / 666 (D3, R4) — goldens for the setup hub «Фото» task (avatar +
// portfolio grid; was «Портфоліо»).
//
// Tiles match the personal profile portfolio (user decision 2026-12-17): the
// shared `PortfolioTile` / `PortfolioAddTile` at the profile radius
// (`VelvetRadii.snackIcon`, 12 dp) with the `PortfolioRail.gap` between cells.
//
// Scenarios (each at 360 and 414 dp): empty well, and the 6-photo grid (add
// tile + 6 photos = 7 cells over three rows). Real screen; the portfolio read,
// the owner session and the profile are pinned.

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
import 'package:beautica_mobile/features/master/presentation/setup/photos_task_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fakes/fake_secure_storage.dart';
import 'helpers/golden_pump.dart';
import 'helpers/photo_state_golden.dart';

const User _user = User(
  id: 'master-1',
  email: 'olena@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Олена',
  lastName: 'Ковальчук',
);

const Master _master = Master(
  id: 'master-1',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  avgRating: 0,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

class _StubAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _user, accessToken: 't');
}

class _StubProfile extends MasterProfile {
  @override
  Future<Master> build() async => _master;
}

class _StubPortfolio extends PortfolioNotifier {
  _StubPortfolio(this._photos);
  final List<PortfolioPhoto> _photos;
  @override
  Future<List<PortfolioPhoto>> build(PortfolioOwner owner) async => _photos;
}

List<Object> _overrides(int photos) => <Object>[
  authProvider.overrideWith(_StubAuth.new),
  masterProfileProvider.overrideWith(_StubProfile.new),
  secureStorageProvider.overrideWithValue(FakeSecureStorage()),
  portfolioProvider.overrideWith2(
    (_) => _StubPortfolio(<PortfolioPhoto>[
      for (int i = 0; i < photos; i++)
        PortfolioPhoto(id: 'p$i', url: kGoldenAllowedUrl),
    ]),
  ),
];

/// Same quiesce as `photoGolden` (the fake cache needs one real-async turn),
/// parameterised on the viewport width.
PumpWidget _pump(double width, int photos) {
  final PumpWidget base = goldenPumpWidget(
    width: width,
    overrides: _overrides(photos),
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

  for (final double w in <double>[360, 414]) {
    final String suffix = '${w.toInt()}_1x';
    goldenTest(
      'photos task — empty well @${w.toInt()}',
      fileName: 'photos_task_empty_$suffix',
      constraints: BoxConstraints.tight(Size(w, kGoldenHeight)),
      pumpWidget: _pump(w, 0),
      builder: () => const PhotosTaskScreen(),
    );
    goldenTest(
      'photos task — 6-photo grid @${w.toInt()}',
      fileName: 'photos_task_six_photos_$suffix',
      constraints: BoxConstraints.tight(Size(w, kGoldenHeight)),
      pumpWidget: _pump(w, 6),
      builder: () => const PhotosTaskScreen(),
    );
  }
}
