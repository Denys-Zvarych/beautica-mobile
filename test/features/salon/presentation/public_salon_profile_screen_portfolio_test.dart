// Phase 613 (MED-38) — a salon master's personal photos show ONLY on their own
// profile, never on a salon surface. The public salon profile's «Про салон»
// rail reads `PortfolioOwner.salon(salonId)` and nothing else: with master
// portfolio photos available AND salon photos present, the rail renders only
// the salon photos and never reads `portfolioProvider(masterSelf(...))`.

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository_provider.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_master_summary.dart';
import 'package:beautica_mobile/features/salon/presentation/public_salon_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/fakes/fake_favorite_repository.dart';
import '../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../helpers/fakes/fake_salon_repository.dart';
import '../../../helpers/pump_app.dart';

const String _kSalonId = 'salon-pin';

class _ClientAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(id: 'client-1', email: 'c@beautica.ua', role: UserRole.client),
    accessToken: 'test-token',
  );
}

void main() {
  setUp(() {
    MediaConfig.debugAllowedHosts = <String>{'cdn.beautica.ua'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  });
  tearDown(() {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
  });

  testWidgets('MED-38: the salon rail shows only SALON photos and never reads '
      'a master\'s personal portfolio', (tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const List<PortfolioPhoto> salonPhotos = <PortfolioPhoto>[
      PortfolioPhoto(
        id: 'salon-a',
        url: 'https://cdn.beautica.ua/portfolio/salon/a.jpg',
      ),
      PortfolioPhoto(
        id: 'salon-b',
        url: 'https://cdn.beautica.ua/portfolio/salon/b.jpg',
      ),
    ];
    const List<PortfolioPhoto> masterPhotos = <PortfolioPhoto>[
      PortfolioPhoto(
        id: 'master-x',
        url: 'https://cdn.beautica.ua/portfolio/master/x.jpg',
      ),
    ];
    final FakeSalonRepository salons = FakeSalonRepository(
      salon: const Salon(id: _kSalonId, name: 'Салон'),
      masters: const <SalonMasterSummary>[
        SalonMasterSummary(
          masterId: 'master-1',
          firstName: 'Олена',
          lastName: 'Ковальчук',
          type: MasterType.salonMaster,
        ),
      ],
    )..salonPortfolio = salonPhotos;
    final FakeMediaUploadRepository media = FakeMediaUploadRepository(
      masterPortfolio: masterPhotos,
    );

    await mockNetworkImagesFor(() async {
      await tester.pumpApp(
        const PublicSalonProfileScreen(salonId: _kSalonId),
        overrides: <Object>[
          authProvider.overrideWith(_ClientAuth.new),
          salonRepositoryProvider.overrideWithValue(salons),
          mediaUploadRepositoryProvider.overrideWithValue(media),
          favoriteRepositoryProvider.overrideWithValue(
            FakeFavoriteRepository(),
          ),
        ],
      );
      await tester.pumpAndSettle();
    });

    expect(find.byKey(const Key('portfolio-photo-salon-a')), findsOneWidget);
    expect(find.byKey(const Key('portfolio-photo-salon-b')), findsOneWidget);
    expect(find.byKey(const Key('portfolio-photo-master-x')), findsNothing);
    expect(salons.salonPortfolioReads, <String>[_kSalonId]);
    expect(
      media.masterPortfolioReads,
      isEmpty,
      reason: 'portfolioProvider(masterSelf(...)) is never read here',
    );
  });
}
