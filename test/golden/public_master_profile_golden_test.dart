// Phase 351 — First pixel coverage for PublicMasterProfileScreen (there was
// no public-master golden at all before this phase —
// `service_category_cards_golden_test.dart:14-17` documents the gap). These
// are NOT the acceptance evidence for the new visual result — acceptance is
// the Qase manual run (phase doc "Acceptance" section). They exist purely as
// a drift guard from here on.
//
// Matrix: {320, 360, 414} dp × {textScale 1.0, 1.3}, five scenarios:
//   • independent × About  (tab 0, default — bio + portfolio + Instagram)
//   • independent × Services (tab 1 — category accordion with book buttons)
//   • independent × Reviews (tab 2 — MasterReviewsBody inline)
//   • salon master × About with bio (no portfolio/Instagram — gated off)
//   • salon master × About empty (muted publicMasterAboutEmpty text)
//
// Phase 358 — Phase 351 had (unasked) narrowed the pinned «Записатись до
// майстра» booking shelf to INDEPENDENT_MASTER only; the user reported the
// regression and it was reverted, so the shelf is back in EVERY frame,
// including both salon-master scenarios above. Only the 12 salon-master
// PNGs (`*_salon_about_{bio,empty}_*`) moved; the three independent
// scenarios were unaffected (the shelf already rendered for them) and were
// NOT regenerated.

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:alchemist/alchemist.dart' show PumpWidget;
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/application/master_review_summary_notifier.dart';
import 'package:beautica_mobile/features/master/application/master_reviews_notifier.dart';
import 'package:beautica_mobile/features/master/application/public_master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_review.dart';
import 'package:beautica_mobile/features/master/presentation/public_master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/golden_pump.dart';
import '../helpers/fakes/fake_media_upload_repository.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String _kMasterId = 'master-1';

const _stubUser = User(
  id: 'client-1',
  email: 'client@beautica.ua',
  role: UserRole.client,
  firstName: 'Клієнт',
  lastName: 'Тест',
);

const _independentMaster = Master(
  id: _kMasterId,
  firstName: 'Олена',
  lastName: 'Ковальчук',
  city: 'Київ',
  bio: 'Майстер манікюру з 7-річним досвідом.',
  avgRating: 4.8,
  reviewCount: 12,
  type: MasterType.independentMaster,
  instagram: '@olena_nails',
);

const _services = <MasterService>[
  MasterService(
    id: 'svc-1',
    serviceDefId: 'def-1',
    name: 'Манікюр з покриттям',
    durationMinutes: 90,
    priceMin: 500,
    priceDisplay: '500 ₴',
    category: 'MANICURE',
  ),
];

/// Phase 697 — two categories: the first opens (one long name), the second
/// stays closed.
const _twoCategories = <MasterService>[
  MasterService(
    id: 'svc-1',
    serviceDefId: 'def-1',
    name: 'Манікюр з покриттям',
    durationMinutes: 90,
    priceMin: 500,
    priceDisplay: '500 ₴',
    category: 'MANICURE',
  ),
  MasterService(
    id: 'svc-2',
    serviceDefId: 'def-2',
    name: 'Комплексний апаратний манікюр з укріпленням гелем та дизайном',
    durationMinutes: 150,
    priceType: ServicePriceType.range,
    priceMin: 800,
    priceMax: 1200,
    priceDisplay: '800 – 1 200 ₴',
    category: 'MANICURE',
  ),
  MasterService(
    id: 'svc-3',
    serviceDefId: 'def-3',
    name: 'Корекція брів',
    durationMinutes: 30,
    priceMin: 250,
    priceDisplay: '250 ₴',
    category: 'BROWS',
  ),
];

const _salonMasterWithBio = Master(
  id: _kMasterId,
  firstName: 'Марта',
  lastName: 'Дворак',
  bio: 'Працюю з клієнтами вже 5 років.',
  avgRating: 4.6,
  reviewCount: 8,
  type: MasterType.salonMaster,
);

const _salonMasterNoBio = Master(
  id: _kMasterId,
  firstName: 'Марта',
  lastName: 'Дворак',
  avgRating: null,
  reviewCount: 0,
  type: MasterType.salonMaster,
);

/// MAS-69 — a salon master with the affiliated salon embedded. The salon
/// carries its own settlement label and no district, so no locality lookup runs.
const _salonAffiliatedMaster = Master(
  id: _kMasterId,
  firstName: 'Марта',
  lastName: 'Дворак',
  bio: 'Працюю з клієнтами вже 5 років.',
  avgRating: 4.6,
  reviewCount: 8,
  type: MasterType.salonMaster,
  salonId: 'salon-1',
  salon: Salon(
    id: 'salon-1',
    name: 'Салон краси «Лаванда»',
    cityId: 'city-1',
    city: 'Київ',
    citySettlementType: 'CITY',
    street: 'вул. Саксаганського',
    buildingNo: '7',
  ),
);

class _StubAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: _stubUser,
    accessToken: 'test-token',
  );
}

List<Object> _overrides({
  required PublicMasterProfileData data,
  bool emptyPortfolio = false,
}) => <Object>[
  // Phase 404 — portfolio held in its D2 LOADING state: placeholder tiles,
  // i.e. the pre-404 render. This baseline is the screen-level proof that
  // the rail's placeholder path is unchanged; real-photo / empty-state
  // renders are pinned in portfolio_rail_golden_test.dart.
  portfolioProvider.overrideWith2(
    (_) =>
        emptyPortfolio ? FixedPortfolioNotifier() : LoadingPortfolioNotifier(),
  ),
  authProvider.overrideWith(_StubAuthNotifier.new),
  publicMasterProfileProvider(_kMasterId).overrideWith((ref) async => data),
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[],
  ),
  masterReviewSummaryProvider(_kMasterId).overrideWith(
    (ref) async => const MasterReviewSummary(
      avgRating: 4.8,
      reviewCount: 1,
      distribution: <int>[0, 0, 0, 0, 1],
    ),
  ),
  masterReviewsProvider(_kMasterId, MasterReviewSort.newest).overrideWith(
    (ref) async => <MasterReviewItem>[
      MasterReviewItem(
        id: 'rev-1',
        clientDisplayName: 'Ірина П.',
        rating: 5,
        comment: 'Дуже задоволена!',
        createdAt: goldenReviewCreatedAt(135),
      ),
    ],
  ),
];

// ---------------------------------------------------------------------------
// Custom pumpWidget — settle, then (for Services/Reviews) tap the tab.
// ---------------------------------------------------------------------------

PumpWidget _pumpTab({
  required double width,
  required PublicMasterProfileData data,
  int? tapTabIndex,
}) {
  final PumpWidget base = goldenPumpWidget(
    overrides: _overrides(data: data),
    width: width,
  );
  if (tapTabIndex == null) return base;
  return (WidgetTester tester, Widget alchemistWidget) async {
    await base(tester, alchemistWidget);
    await tester.tap(find.byKey(Key('public-master-profile-tab-$tapTabIndex')));
    await tester.pumpAndSettle();
  };
}

// ---------------------------------------------------------------------------
// Goldens
// ---------------------------------------------------------------------------

void main() {
  // Phase 696 — the portfolio tab: with stored photos still loading, and
  // the empty text a client reads.
  goldenTest(
    'public_master_profile independent Portfolio 360_1x',
    fileName: 'public_master_profile_independent_portfolio_360_1x',
    constraints: BoxConstraints.tight(const Size(360, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: _pumpTab(
      width: 360,
      data: (_independentMaster, _services),
      tapTabIndex: MasterProfileTab.portfolio.index,
    ),
    builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
  );

  goldenTest(
    'public_master_profile Portfolio (empty) 360_1x',
    fileName: 'public_master_profile_portfolio_empty_360_1x',
    constraints: BoxConstraints.tight(const Size(360, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: (WidgetTester tester, Widget alchemistWidget) async {
      await goldenPumpWidget(
        overrides: _overrides(
          data: (_independentMaster, _services),
          emptyPortfolio: true,
        ),
        width: 360,
      )(tester, alchemistWidget);
      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.portfolio.index}'),
        ),
      );
      await tester.pumpAndSettle();
    },
    builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
  );

  // MAS-69 — salon name + salon address on the identity card.
  goldenTest(
    'public_master_profile salon-affiliated name + address 360_1x',
    fileName: 'public_master_profile_salon_affiliated_address_360_1x',
    constraints: BoxConstraints.tight(const Size(360, kGoldenHeight)),
    textScaleFactor: 1.0,
    pumpWidget: _pumpTab(
      width: 360,
      data: (_salonAffiliatedMaster, const <MasterService>[]),
    ),
    builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
  );

  // Phase 697 — the «Послуги» accordion: one category open, one closed, a long
  // service name; with the row buttons and without (MAS-39).
  for (final bool hideBookCta in <bool>[false, true]) {
    final String name =
        'public_master_profile_services_two_categories'
        '${hideBookCta ? '_no_booking' : ''}_360_1x';
    goldenTest(
      name,
      fileName: name,
      constraints: BoxConstraints.tight(const Size(360, kGoldenHeight)),
      textScaleFactor: 1.0,
      pumpWidget: _pumpTab(
        width: 360,
        data: (_independentMaster, _twoCategories),
        tapTabIndex: MasterProfileTab.services.index,
      ),
      builder: () => PublicMasterProfileScreen(
        masterId: _kMasterId,
        hideBookCta: hideBookCta,
      ),
    );
  }

  for (final width in kGoldenWidths) {
    for (final scale in kGoldenTextScales) {
      final suffix = widthScaleSuffix(width, scale);

      goldenTest(
        'public_master_profile independent About $suffix',
        fileName: 'public_master_profile_independent_about_$suffix',
        constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
        textScaleFactor: scale,
        pumpWidget: _pumpTab(
          width: width,
          data: (_independentMaster, _services),
        ),
        builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
      );

      goldenTest(
        'public_master_profile independent Services $suffix',
        fileName: 'public_master_profile_independent_services_$suffix',
        constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
        textScaleFactor: scale,
        pumpWidget: _pumpTab(
          width: width,
          data: (_independentMaster, _services),
          tapTabIndex: MasterProfileTab.services.index,
        ),
        builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
      );

      goldenTest(
        'public_master_profile independent Reviews $suffix',
        fileName: 'public_master_profile_independent_reviews_$suffix',
        constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
        textScaleFactor: scale,
        pumpWidget: _pumpTab(
          width: width,
          data: (_independentMaster, _services),
          tapTabIndex: MasterProfileTab.reviews.index,
        ),
        builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
      );

      goldenTest(
        'public_master_profile salon master About (bio) $suffix',
        fileName: 'public_master_profile_salon_about_bio_$suffix',
        constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
        textScaleFactor: scale,
        pumpWidget: _pumpTab(
          width: width,
          data: (_salonMasterWithBio, const <MasterService>[]),
        ),
        builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
      );

      goldenTest(
        'public_master_profile salon master About (empty) $suffix',
        fileName: 'public_master_profile_salon_about_empty_$suffix',
        constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
        textScaleFactor: scale,
        pumpWidget: _pumpTab(
          width: width,
          data: (_salonMasterNoBio, const <MasterService>[]),
        ),
        builder: () => const PublicMasterProfileScreen(masterId: _kMasterId),
      );
    }
  }
}
