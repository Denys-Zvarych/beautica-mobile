// Phase 13.4 / 760 — Discovery result-card goldens: [MasterResultCard] and
// [SalonResultCard] (one tree, `ResultCardLayout`) plus the skeleton card.
//
// Scenes: no photos (master, master without services, salon — all with the
// placeholder picture, salon with a rating), the photo row, «+N» at the row's
// end, one chosen service (services line hidden), skeleton. Widths 320 / 360 /
// 414 inside the list's real 24dp page padding; each card at its natural height.
//
// Photos: the fake media cache of `helpers/photo_state_golden.dart` serves a
// solid image for the allow-listed host.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:alchemist/alchemist.dart' show PumpWidget;
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/results_states.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/golden_pump.dart';
import 'helpers/photo_state_golden.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const MasterSearchItem _master = MasterSearchItem(
  masterId: 'master-1',
  firstName: 'Олена',
  lastName: 'Коваленко',
  avatarUrl:
      null, // null → ResultThumbnail renders its placeholder (no network).
  avgRating: 4.8,
  reviewCount: 124,
  cityLabel: 'Київ',
  districtLabel: 'Печерський район',
  minEffectivePrice: 350,
  priceMax: null,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: <String>['Манікюр', 'Педикюр', 'Нарощування'],
  // Built directly (not via the mapper), so supply the pre-joined preview line
  // the mapper would compute — the card reads `servicesLine`, not serviceNames.
  servicesLine: 'Манікюр · Педикюр · Нарощування',
);

/// Same master, but with NO active priced services — the card must render no
/// services line at all (the empty-serviceNames branch). Pins the no-line layout
/// so a regression that injects a placeholder line, or leaks the previous
/// fixture's line, reads as a pixel diff.
const MasterSearchItem _masterNoServices = MasterSearchItem(
  masterId: 'master-2',
  firstName: 'Ірина',
  lastName: 'Мельник',
  avatarUrl: null,
  avgRating: 4.5,
  reviewCount: 31,
  cityLabel: 'Київ',
  districtLabel: 'Печерський район',
  minEffectivePrice: 280,
  priceMax: null,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: <String>[],
);

const SalonSearchItem _salon = SalonSearchItem(
  salonId: 'salon-1',
  name: 'Beauty Studio «Камелія»',
  avatarUrl: null,
  avgRating: 4.6,
  reviewCount: 57,
  cityLabel: 'Львів',
  districtLabel: 'Галицький район',
  priceMin: 200,
  priceMax: 800,
  street: null,
  buildingNo: null,
  locationNote: null,
  serviceNames: <String>[],
);

/// Fixed authenticated session so [authProvider] settles synchronously.
class _FixedAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'u1',
      email: 'client@example.com',
      role: UserRole.client,
      firstName: 'Test',
      lastName: 'Client',
    ),
    accessToken: 'token',
  );
}

List<Object> _overrides() => <Object>[
  authProvider.overrideWith(_FixedAuthNotifier.new),
];

/// Hosts [child] on the brand base with the discovery list's horizontal page
/// padding so the card lays out as it does on screen.
Widget _host(double width, Widget child) => ColoredBox(
  color: BrandColors.base,
  child: SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: child,
    ),
  ),
);

final List<PortfolioPhoto> _tenPhotos = <PortfolioPhoto>[
  for (int i = 0; i < 10; i++)
    PortfolioPhoto(id: 'p$i', url: kGoldenAllowedUrl),
];

/// [goldenPumpWidget] plus a real-time wait for the fake-cache image decode.
PumpWidget _pumpWithPhotos(double width) {
  final PumpWidget base = goldenPumpWidget(
    overrides: _overrides(),
    width: width,
  );
  return (WidgetTester tester, Widget child) async {
    await base(tester, child);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pumpAndSettle();
  };
}

void _golden(
  String fileName,
  double width,
  Widget Function() build, {
  Future<void> Function(WidgetTester tester)? before,
}) {
  goldenTest(
    fileName.replaceAll('_', ' '),
    fileName: fileName,
    constraints: BoxConstraints.tightFor(width: width),
    textScaleFactor: 1.0,
    pumpWidget: _pumpWithPhotos(width),
    pumpBeforeTest: before == null
        ? onlyPumpAndSettle
        : (WidgetTester tester) async {
            await before(tester);
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 150)),
            );
            await tester.pumpAndSettle();
          },
    builder: () => _host(width, build()),
  );
}

void main() {
  registerPhotoGoldenMedia();

  for (final double width in kGoldenWidths) {
    final String w = width.toInt().toString();
    _golden(
      'discovery_master_card_${w}_1x',
      width,
      () => const MasterResultCard(master: _master),
    );
    _golden(
      'discovery_master_card_no_services_${w}_1x',
      width,
      () => const MasterResultCard(master: _masterNoServices),
    );
    _golden(
      'discovery_salon_card_${w}_1x',
      width,
      () => const SalonResultCard(salon: _salon),
    );
    _golden(
      'discovery_master_card_photos_${w}_1x',
      width,
      () => MasterResultCard(
        master: _master.copyWith(photos: _tenPhotos, photoCount: 14),
      ),
    );
  }

  _golden(
    'discovery_master_card_photos_more_360_1x',
    360,
    () => MasterResultCard(
      master: _master.copyWith(photos: _tenPhotos, photoCount: 14),
    ),
    before: (WidgetTester tester) async {
      await tester.drag(
        find.byKey(const Key('portfolio-photo-p1')),
        const Offset(-2000, 0),
      );
      await tester.pumpAndSettle();
    },
  );
  _golden(
    'discovery_salon_card_two_photos_360_1x',
    360,
    () => SalonResultCard(
      salon: _salon.copyWith(photos: _tenPhotos.sublist(0, 2), photoCount: 2),
    ),
  );
  _golden(
    'discovery_master_card_one_service_chosen_360_1x',
    360,
    () => MasterResultCard(
      master: _master.copyWith(photos: _tenPhotos, photoCount: 10),
      activeFilters: const SearchFilters(serviceTypeSlugs: <String>{'a'}),
    ),
  );

  goldenTest(
    'discovery skeleton 360dp x1.0',
    fileName: 'discovery_skeleton_360_1x',
    constraints: BoxConstraints.tight(const Size(360, 520)),
    pumpWidget: goldenPumpWidget(width: 360),
    builder: () =>
        const ColoredBox(color: BrandColors.base, child: ResultsSkeleton()),
  );
}
