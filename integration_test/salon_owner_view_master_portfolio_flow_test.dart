// Phase 621 (MED-60 / SAL-54) — E2E: the salon OWNER and the salon ADMIN open
// a roster master from «Команда» and see that master's portfolio READ-ONLY on
// the «Портфоліо» tab of the staff profile; the admin opening the OWNER's
// row sees the owner's personal portfolio too.
//
// REAL router + shell + roster grid + `SalonStaffProfileScreen` + the
// promoted `PublicPortfolioRail` + generated clients; only the fake HTTP
// backend is faked (`wirePortfolio: true`, rows seeded through
// `staffMasterPortfolioRows` / `publicMasterPortfolioRows`).
//
// Cases:
//   1. OWNER → «Команда» → salon master row (`master-aaa`, 3 photos) → rail
//      with exactly those photos, no add tile, no delete; a photo tap opens
//      the viewer; back → a master with an EMPTY portfolio shows the empty line.
//   2. ADMIN → «Команда» → salon master row (3 photos) → same rail; back →
//      the OWNER's row → the owner's 2 photos, read-only (MED-D11).
//
// Keys and widget types only (no Cyrillic finders), settled end states only,
// bounded real-time polls. Headless:
// `flutter test integration_test/salon_owner_view_master_portfolio_flow_test.dart -d flutter-tester`.

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_staff_profile_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/portfolio_flow_support.dart' show pfOpenPortfolioTab;

const Key _rail = Key('staff-profile-portfolio');
const Key _addTile = Key('portfolio-add-tile');

Finder _photo(Object id) => find.byKey(Key('portfolio-photo-$id'));

void main() {
  ensureE2eBinding();

  setUp(() {
    installOverflowGuard();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  });
  tearDown(() async {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    await AppHarness.tearDownHarness();
  });

  /// «Команда» tab of the open salon shell → the roster card [userId] → the
  /// staff profile.
  Future<void> openStaffProfile(WidgetTester tester, String userId) async {
    final Finder card = find.byKey(Key('salon-manage-staff-card-$userId'));
    await AppHarness.revealRosterCard(tester, card);
    try {
      await tester.ensureVisible(card);
    } catch (_) {}
    await AppHarness.pumpUntilFound(
      tester,
      card.hitTestable(),
      timeout: const Duration(seconds: 20),
    );
    await tester.tap(card);
    await tester.pump();
    await AppHarness.pumpUntilFound(
      tester,
      find.byType(SalonStaffProfileScreen),
      timeout: const Duration(seconds: 20),
    );
  }

  Future<void> openRosterTab(WidgetTester tester) async {
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('salon-nav-tile-2')),
      timeout: const Duration(seconds: 20),
    );
    try {
      await tester.ensureVisible(find.byKey(const Key('salon-nav-tile-2')));
    } catch (_) {}
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(const Key('salon-nav-tile-2')).hitTestable(),
      timeout: const Duration(seconds: 20),
    );
    await tester.tap(find.byKey(const Key('salon-nav-tile-2')));
    await tester.pump();
  }

  /// Opens the «Портфоліо» tab, waits for the rail and checks the exact photo
  /// set, read-only.
  Future<void> expectReadOnlyRail(WidgetTester tester, List<Object> ids) async {
    await pfOpenPortfolioTab(tester, 'salon-staff-profile');
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(_rail),
      timeout: const Duration(seconds: 20),
    );
    try {
      await tester.ensureVisible(find.byKey(_rail));
    } catch (_) {}
    // The rail shows placeholder tiles while the read is in flight; wait for
    // the real photos.
    for (final Object id in ids) {
      await AppHarness.pumpUntilFound(
        tester,
        _photo(id),
        timeout: const Duration(seconds: 20),
      );
      expect(_photo(id), findsOneWidget, reason: 'photo $id on the rail');
    }
    expect(find.byKey(_addTile), findsNothing, reason: 'read-only (MED-60)');
    expect(
      find.byWidgetPredicate(
        (Widget w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              'portfolio-photo-delete-',
            ),
      ),
      findsNothing,
      reason: 'no delete affordance on the staff profile',
    );
  }

  Future<void> goBackToRoster(
    WidgetTester tester,
    GoRouter router,
    String userId,
  ) async {
    router.pop();
    await AppHarness.pumpUntilFound(
      tester,
      find.byKey(Key('salon-manage-staff-card-$userId')),
      timeout: const Duration(seconds: 20),
    );
  }

  testWidgets('SALON_OWNER opens a salon master from «Команда»: the master\'s '
      'photos show read-only, a tap opens the viewer, an empty portfolio '
      'shows the empty line', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true);
      final List<Map<String, dynamic>> photos = <Map<String, dynamic>>[
        for (int i = 0; i < 3; i++) fb.portfolioRow('MASTER', 'master-aaa'),
      ];
      fb.publicMasterPortfolioRows.addAll(photos);
      final List<Object> ids = <Object>[
        for (final Map<String, dynamic> r in photos) r['id'] as Object,
      ];
      // salon-xyz is not in the owner persona's default mySalons — seed it
      // BEFORE boot so the manage guard admits it.
      fb.mySalons.add(<String, dynamic>{
        'id': 'salon-xyz',
        'ownerId': 'user-owner-1',
        'name': 'Студія Краси «Камелія»',
        'city': 'Київ',
        'cityId': 'city-kyiv',
        'oblastId': 'oblast-kyiv',
        'street': 'вул. Хрещатик',
        'buildingNo': '12',
        'isActive': true,
        'isPrimary': false,
      });
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      await AppHarness.pumpUntilFound(
        tester,
        find.byType(SalonShellScreen),
        timeout: const Duration(seconds: 20),
      );
      router.go(RouteNames.salonShell('salon-xyz'));
      await openRosterTab(tester);

      await openStaffProfile(tester, 'master-aaa');
      await expectReadOnlyRail(tester, ids);
      expect(
        fb.portfolioReadUris.map((Uri u) => u.path),
        contains('/api/v1/masters/master-aaa/portfolio'),
      );

      // Tap → the usual full-screen viewer.
      await tester.tap(_photo(ids.first));
      await AppHarness.pumpUntilFound(
        tester,
        find.byType(PortfolioPhotoViewer),
        timeout: const Duration(seconds: 20),
      );
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await AppHarness.pumpUntilGone(tester, find.byType(PortfolioPhotoViewer));

      // A master with an EMPTY portfolio → the «not added yet» line.
      await goBackToRoster(tester, router, 'master-aaa');
      await openStaffProfile(tester, 'user-master-removable');
      await pfOpenPortfolioTab(tester, 'salon-staff-profile');
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(const Key('portfolio-rail-empty-public')),
        timeout: const Duration(seconds: 20),
      );
      expect(
        find.text(
          AppLocalizations.of(
            tester.element(find.byType(Scaffold).first),
          ).masterPortfolioEmptyPublic,
        ),
        findsOneWidget,
      );
      expect(find.byKey(_rail), findsNothing);
      expect(find.byKey(_addTile), findsNothing);
    });
  }, timeout: const Timeout(Duration(seconds: 180)));

  testWidgets('SALON_ADMIN sees the salon master\'s photos and, on the '
      'OWNER\'s row, the owner\'s personal portfolio — read-only', (
    tester,
  ) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..seedAdminOwnerPerforms(<String>{'svc-def-1'});
      List<Object> seed(String masterId, int n) {
        final List<Map<String, dynamic>> rows = <Map<String, dynamic>>[
          for (int i = 0; i < n; i++) fb.portfolioRow('MASTER', masterId),
        ];
        fb.staffMasterPortfolioRows[masterId] = rows;
        return <Object>[
          for (final Map<String, dynamic> r in rows) r['id'] as Object,
        ];
      }

      final List<Object> masterIds = seed('master-admin-target', 3);
      final List<Object> ownerIds = seed(FakeBackend.adminOwnerMasterId, 2);

      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonAdmin);
      await AppHarness.pumpUntilFound(
        tester,
        find.byType(SalonShellScreen),
        timeout: const Duration(seconds: 20),
      );
      await openRosterTab(tester);

      await openStaffProfile(tester, 'user-master-under-admin');
      await expectReadOnlyRail(tester, masterIds);

      await goBackToRoster(tester, router, 'user-master-under-admin');
      await openStaffProfile(tester, 'user-owner-of-admin-salon');
      await expectReadOnlyRail(tester, ownerIds);
      for (final Object id in masterIds) {
        expect(_photo(id), findsNothing, reason: 'only the owner\'s photos');
      }
      expect(
        fb.portfolioReadUris.map((Uri u) => u.path),
        containsAll(<String>[
          '/api/v1/masters/master-admin-target/portfolio',
          '/api/v1/masters/${FakeBackend.adminOwnerMasterId}/portfolio',
        ]),
      );
    });
  }, timeout: const Timeout(Duration(seconds: 180)));
}
