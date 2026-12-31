// Phase 13.5 — Widget tests for PublicMasterProfileScreen.
//
// Covers the three AsyncValue states plus the client-facing affordances that
// distinguish this screen from the master's own profile:
//   1. Loading  — skeleton blocks present, name absent.
//   2. Data     — master name shown; favourite heart + «Записатись» CTA present;
//                 NO edit/menu button (Key('btn-menu-master')) anywhere.
//   3. Error    — ErrorState widget rendered.
//   4. Booking  — tapping the «Записатись» CTA navigates to RouteNames.bookingNew.
//
// Strategy: override the [publicMasterProfileProvider] family for the target id
// with the desired AsyncValue, and stub [authProvider] as an authenticated
// CLIENT so the favourite heart's notifier resolves without touching storage.
// mobile-qa deepens this suite after the screen ships.

import 'package:beautica_mobile/features/auth/presentation/auth_selectors.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/features/moderation/presentation/widgets/report_sheet.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/shared/widgets/salon_affiliation_line.dart';
import 'package:beautica_mobile/features/moderation/presentation/widgets/content_actions_sheet.dart';
import 'package:beautica_mobile/features/moderation/domain/content_report.dart';
import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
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
import 'package:beautica_mobile/features/master/presentation/public_master_reviews_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_reviews_body.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_avatar.dart';
import 'package:beautica_mobile/features/booking/domain/booking_entry_args.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_services_accordion.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/add_link.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/skeleton_shimmer.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:beautica_mobile/features/favorites/data/favorite_repository_provider.dart';
import 'package:beautica_mobile/features/moderation/application/my_reported_targets_notifier.dart';
import 'package:beautica_mobile/features/moderation/data/content_report_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../../helpers/fakes/fake_favorite_repository.dart';
import '../../moderation/support/fake_content_report_repository.dart';
import '../../../helpers/no_reported_targets.dart';
import '../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/rendered_image_url.dart';
import '../../../helpers/back_router.dart';

/// UA copy resolved from the ARB (no Cyrillic literals in finders).
final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

/// Mock [UrlLauncherPlatform] — `url_launcher` 6.x routes every
/// `launchUrl(uri, mode: ...)` through `UrlLauncherPlatform.instance.launchUrl`,
/// so swapping the platform instance lets us assert the EXACT (canonicalised)
/// URL the screen handed to the launcher without firing a real intent.
/// [MockPlatformInterfaceMixin] satisfies the `PlatformInterface.verify` token.
class _MockUrlLauncher extends Mock
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {}

// ---------------------------------------------------------------------------
// Stub data
// ---------------------------------------------------------------------------

const String _kMasterId = 'master-1';

// Multi-category + uncategorized fixture for the service-categories section
// tests below — distinct from `_stubServices` (used by the pre-existing
// suite) so those tests' single-service assumptions are untouched.
const List<MasterService> _multiCategoryServices = <MasterService>[
  MasterService(
    id: 'svc-cat-1',
    serviceDefId: 'def-cat-1',
    name: 'Манікюр з покриттям',
    durationMinutes: 90,
    priceMin: 500,
    priceDisplay: '500 ₴',
    category: 'MANICURE',
  ),
  MasterService(
    id: 'svc-cat-2',
    serviceDefId: 'def-cat-2',
    name: 'Ще манікюр',
    durationMinutes: 60,
    priceMin: 400,
    priceDisplay: '400 ₴',
    category: 'MANICURE',
  ),
  MasterService(
    id: 'svc-cat-3',
    serviceDefId: 'def-cat-3',
    name: 'Корекція брів',
    durationMinutes: 30,
    priceMin: 250,
    priceDisplay: '250 ₴',
    category: 'BROWS',
  ),
];

const List<MasterService> _uncategorizedOnlyServices = <MasterService>[
  MasterService(
    id: 'svc-none-1',
    serviceDefId: 'def-none-1',
    name: 'Без категорії',
    durationMinutes: 20,
    priceMin: 100,
    priceDisplay: '100 ₴',
    // category deliberately absent → "_none" bucket.
  ),
];

const _stubUser = User(
  id: 'client-1',
  email: 'client@beautica.ua',
  role: UserRole.client,
  firstName: 'Клієнт',
  lastName: 'Тест',
);

const _stubMaster = Master(
  id: _kMasterId,
  firstName: 'Олена',
  lastName: 'Ковальчук',
  city: 'Київ',
  bio: 'Майстер манікюру з 7-річним досвідом.',
  avgRating: 4.8,
  reviewCount: 47,
  type: MasterType.independentMaster,
  instagram: '@olena_nails',
);

const _stubServices = <MasterService>[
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

PublicMasterProfileData get _stubData => (_stubMaster, _stubServices);

/// Stub [AuthNotifier] — always an authenticated CLIENT, no storage/network.
class _StubAuthNotifier extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: _stubUser,
    accessToken: 'test-token',
  );
}

/// Phase 428 — a fixed session for the reported-set gate tests: anonymous
/// ([session] unauthenticated) or a signed-in PROVIDER.
class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this.session);
  final AuthSession session;

  @override
  Future<AuthSession> build() async => session;
}

// ---------------------------------------------------------------------------
// Overrides
// ---------------------------------------------------------------------------

/// Phase 404 — the independent master's portfolio (one photo by default so
/// an independent master's section renders, as it always has).
const List<PortfolioPhoto> _kPortfolio = <PortfolioPhoto>[
  PortfolioPhoto(id: 'ph-1', url: 'https://media.test/1.webp'),
];

List<Object> _overrides(
  FutureOr<PublicMasterProfileData> Function(Ref ref) create, {
  FakeMediaUploadRepository? media,
  AuthSession? session,
}) => <Object>[
  mediaUploadRepositoryProvider.overrideWithValue(
    media ?? FakeMediaUploadRepository(masterPortfolio: _kPortfolio),
  ),
  // ADDITIVE (phase 428): [session] swaps the default signed-in CLIENT.
  if (session == null)
    authProvider.overrideWith(_StubAuthNotifier.new)
  else
    authProvider.overrideWith(() => _FixedAuthNotifier(session)),
  publicMasterProfileProvider(_kMasterId).overrideWith(create),
  // The read-only service-categories section (MasterServicesAccordion) watches
  // approvedCategoriesProvider for category-label resolution. Left
  // unoverridden it falls through to the real HTTP-backed provider and hangs
  // pumpAndSettle() on a real Dio call — see the approvedCategoriesProvider
  // override footgun noted for ServiceForm/SearchableSelectField tests. An
  // empty list is fine here: label resolution falls back to
  // humanizeCategorySlug, and none of these tests assert on category labels.
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[],
  ),
];

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Phase 696 — the portfolio lives in its own tab: open it.
Future<void> _openPortfolio(WidgetTester tester) async {
  final Finder tab = find.byKey(
    Key('public-master-profile-tab-${MasterProfileTab.portfolio.index}'),
  );
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

/// Pulls down from [from]. The indicator arms in proportion to the scroll
/// area's height (the whole body), so the pull is half of it on any surface.
Future<void> _pullToRefresh(WidgetTester tester, Finder from) => tester.fling(
  from,
  Offset(
    0,
    tester.getSize(find.byType(SingleChildScrollView).first).height / 2,
  ),
  1000,
);

void main() {
  group('loading state', () {
    testWidgets('shows skeleton blocks while loading', (tester) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides(
          (ref) => Completer<PublicMasterProfileData>().future,
        ),
      );

      expect(find.byType(SkeletonBlock), findsWidgets);
      expect(find.byKey(const Key('public-master-profile-name')), findsNothing);
    });
  });

  group('data state', () {
    testWidgets('renders the master name + favourite heart + booking CTA, '
        'and NO edit button', (tester) async {
      // Tall surface so the pinned booking shelf + body all lay out.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('public-master-profile-name')),
        findsOneWidget,
      );
      // i18n-finder-ok: master's display name is fixture data, not UI copy
      expect(find.text('Олена Ковальчук'), findsOneWidget);

      // Client affordances present.
      expect(
        find.byKey(const Key('public-master-favorite-toggle')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('public-master-book-cta')), findsOneWidget);

      // This is the read-only client view — the master's edit/menu button must
      // NOT appear anywhere.
      expect(find.byKey(const Key('btn-menu-master')), findsNothing);
    });

    // Phase 351 — the «Досвід» stat tile is gone; «Рейтинг» / «Послуги» /
    // «Відгуки» STAY as cards, now switching tabs instead of pushing a
    // route. See the "stat cards (Phase 351)" and "card → tab switching
    // (Phase 351)" groups below.
  });

  // ── Location lines (Phase 219/220 A + C) ──────────────────────────────────
  //
  // Mirrors the own-profile screen's location-line coverage: an explicit
  // `maxLines` budget on every address/note site (219 A) and locality (city)
  // + street/building split onto independent lines (220 C).
  group('location lines — split address + long note', () {
    const Master masterWithFullAddress = Master(
      id: _kMasterId,
      firstName: 'Олена',
      lastName: 'Ковальчук',
      city: 'Київ',
      street: 'вул. Хрещатик',
      buildingNo: '22',
      locationNote: 'кв. 3, 2 поверх',
      avgRating: 4.8,
      reviewCount: 47,
      type: MasterType.independentMaster,
    );

    /// Phase 224 — a city + street + building whose COLLAPSED form is too wide
    /// for the identity card's right-hand column at a narrow-phone width, so
    /// the block must fall back to the Phase 220 two-row split. Keeps
    /// split-path coverage alive on this screen now that the short fixture
    /// above takes the collapsed path.
    const Master masterWithLongAddress = Master(
      id: _kMasterId,
      firstName: 'Олена',
      lastName: 'Ковальчук',
      city: "Кам'янець-Подільський",
      street: 'вул. Академіка Володимира Філатова',
      buildingNo: '145-Б',
      avgRating: 4.8,
      reviewCount: 47,
      type: MasterType.independentMaster,
    );

    // WHY THIS CASE PASSES AN EXPLICIT `width`
    // -----------------------------------------
    // Surface width is THE INPUT the collapse decision consumes:
    // `MasterAddressBlock` measures the combined string against the width its
    // column actually gets. Relying on `pumpApp`'s implicit 800dp default meant
    // a change to that default would flip this case onto the SPLIT path, where
    // it would keep passing while asserting the opposite of what it asserts
    // here. The split-path case below already states its width (320); this one
    // now does too, on the other side of the same crossover.
    //
    // 400dp is measured, not guessed — the identity card's fixed chrome leaves
    // the address column `surface - 200`, and "Київ, вул. Хрещатик, 22" needs
    // ~148dp including the pin and its gap, so the crossover sits near a 348dp
    // surface. 400dp clears it by ~35 % while staying a realistic modern-phone
    // width, so the collapse is proven where it has to work.
    const double collapsingWidth = 400;

    // Phase-330 — the settlement reads as the «Населений пункт» picker
    // labels it, in the collapsed line as well as the split one.
    testWidgets('a typed saved settlement renders the PICKER label', (
      tester,
    ) async {
      final AppLocalizations uk = lookupAppLocalizations(const Locale('uk'));
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides(
          (ref) => (
            masterWithFullAddress.copyWith(
              city: 'Бориспіль',
              region: 'Київська',
              citySettlementType: 'CITY',
            ),
            _stubServices,
          ),
        ),
        width: 800,
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(
                const Key('public-master-profile-address-combined-text'),
              ),
            )
            .data,
        '${uk.settlementCityPrefix} Бориспіль, Київська ${uk.settlementOblastAbbrev}, вул. Хрещатик, 22',
      );
    });

    testWidgets(
      'collapses city + street + building onto ONE line when it fits, and '
      'still renders the note beneath it (Phase 224)',
      (tester) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides(
            (ref) => (masterWithFullAddress, _stubServices),
          ),
          width: collapsingWidth,
        );
        await tester.pumpAndSettle();

        final Finder combinedAddress = find.byKey(
          const Key('public-master-profile-address-combined-text'),
        );
        expect(combinedAddress, findsOneWidget);
        expect(
          tester.widget<Text>(combinedAddress).data,
          'Київ, вул. Хрещатик, 22',
        );
        // The split rows must NOT also render — the two paths are exclusive.
        expect(
          find.byKey(const Key('public-master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('public-master-profile-address-text')),
          findsNothing,
        );
        // The pre-220 street-first order must never come back.
        // i18n-finder-ok: same fixture data as above, negated
        expect(find.text('вул. Хрещатик, 22, Київ'), findsNothing);
        // i18n-finder-ok: master.locationNote is fixture data, not UI copy
        expect(find.text('кв. 3, 2 поверх'), findsOneWidget);
      },
    );

    testWidgets(
      'falls back to the Phase 220 two-row split when the collapsed address '
      'cannot fit on one line at a narrow width',
      (tester) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides(
            (ref) => (masterWithLongAddress, _stubServices),
          ),
          width: 320,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-address-combined-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('public-master-profile-locality-text')),
          findsOneWidget,
        );
        // i18n-finder-ok: master.city is fixture data, not localised UI copy
        expect(find.text("Кам'янець-Подільський"), findsOneWidget);
        final Finder streetLine = find.byKey(
          const Key('public-master-profile-address-text'),
        );
        expect(streetLine, findsOneWidget);
        // Phase 219 (A) regression guard — an explicit 2-line budget, not
        // ellipsis-without-maxLines.
        final Text street = tester.widget<Text>(streetLine);
        expect(street.data, 'вул. Академіка Володимира Філатова, 145-Б');
        expect(street.maxLines, 2);
        expect(street.overflow, TextOverflow.ellipsis);
      },
    );

    testWidgets(
      'promotes the street line to the address-text key when there is no '
      'locality',
      (tester) async {
        const Master streetOnly = Master(
          id: _kMasterId,
          firstName: 'Олена',
          lastName: 'Ковальчук',
          street: 'вул. Хрещатик',
          avgRating: 4.8,
          reviewCount: 47,
          type: MasterType.independentMaster,
        );
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (streetOnly, _stubServices)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('public-master-profile-address-text')),
          findsOneWidget,
        );
        // i18n-finder-ok: master.street is fixture data, not localised UI copy
        expect(find.text('вул. Хрещатик'), findsOneWidget);
      },
    );

    // ── mobile-qa gap-fill: buildingNo ALONE (no city, no street) ───────────
    //
    // Mirrors the same edge-matrix gap closed on the own-profile screen
    // (master_profile_screen_test.dart, group "location line — edge-matrix
    // gap-fill") — a building number must never render as its own line, even
    // on the read-only public profile. The exhaustive pure-function matrix
    // lives in test/shared/formatters/address_lines_test.dart; this pins the wiring on THIS
    // screen's production Row/Text tree too.
    testWidgets(
      'buildingNo ALONE (no city, no street): the whole location row is '
      'hidden on the public profile too',
      (tester) async {
        const Master buildingOnly = Master(
          id: _kMasterId,
          firstName: 'Олена',
          lastName: 'Ковальчук',
          buildingNo: '22',
          avgRating: 4.8,
          reviewCount: 47,
          type: MasterType.independentMaster,
        );
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (buildingOnly, _stubServices)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('public-master-profile-address-text')),
          findsNothing,
        );
        expect(find.text('22'), findsNothing);
      },
    );

    // ── Phase 221 audit fix (mobile-security MEDIUM) — bidi/zero-width strip
    testWidgets(
      'a locationNote containing a RLO (U+202E) override renders with the '
      'control character stripped, not the raw payload',
      (tester) async {
        // U+202E = Right-to-Left Override. Backend validation on
        // `locationNote` is `@Size(max = 1000)` only — no character-class
        // check — so a hostile master could push this into a client-facing
        // note. Built via `String.fromCharCode` (rather than a literal
        // character in this source file) so the test file itself never
        // embeds the raw control byte it exists to strip.
        final String rlo = String.fromCharCode(0x202E);
        final String rawNote = 'кв. 3$rlo, 2 поверх';
        const String sanitizedNote = 'кв. 3, 2 поверх';
        final Master noteMaster = masterWithFullAddress.copyWith(
          locationNote: rawNote,
        );

        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (noteMaster, _stubServices)),
        );
        await tester.pumpAndSettle();

        expect(
          find.text(sanitizedNote),
          findsOneWidget,
          reason: 'the rendered Text must carry the SANITIZED string',
        );
        expect(
          find.text(rawNote),
          findsNothing,
          reason:
              'the raw string (with the RLO control char) must never '
              'reach the Text widget',
        );
      },
    );

    testWidgets('a long note clamps to 3 lines instead of collapsing to 1', (
      tester,
    ) async {
      const String longNote =
          'Вхід у двір з боку вулиці Хрещатик, повз кав\'ярню на розі — не '
          'плутайте з сусіднім під\'їздом, там кодовий замок не працює. '
          'Тримайтеся правої стіни, минаєте дитячий майданчик, підіймаєтесь '
          'трьома сходинками до скляних дверей із синьою наклейкою. '
          'Домофон код 45В, дзвоніть двічі коротко. Якщо домофон не '
          'відповідає — телефонуйте адміністратору, номер вказано на '
          'вивісці біля дверей. Кабінет на другому поверсі, одразу '
          'ліворуч від сходів, третій номер за рахунком.';
      final Master longNoteMaster = masterWithFullAddress.copyWith(
        locationNote: longNote,
      );
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (longNoteMaster, _stubServices)),
      );
      await tester.pumpAndSettle();

      final Finder noteFinder = find.text(longNote);
      expect(noteFinder, findsOneWidget);

      final Size actual = tester.getSize(noteFinder);
      final TextPainter oneLine = TextPainter(
        text: TextSpan(text: longNote, style: VelvetText.feedbackMutedNote),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: actual.width);
      final double oneLineHeight = oneLine.size.height;
      oneLine.dispose();

      final TextPainter fullWrap = TextPainter(
        text: TextSpan(text: longNote, style: VelvetText.feedbackMutedNote),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: actual.width);
      final double fullWrapHeight = fullWrap.size.height;
      fullWrap.dispose();

      // Sanity: the fixture needs more than 3 lines at the measured width.
      expect(fullWrapHeight, greaterThan(oneLineHeight * 3));
      // The fix: clamped well short of the full height, but taller than 1
      // line — proving it wraps up to its 3-line budget instead of
      // collapsing.
      expect(actual.height, greaterThan(oneLineHeight * 1.5));
      expect(actual.height, lessThan(fullWrapHeight));
    });

    // `pumpApp`'s `textScaleFactor` knob + the suite-wide overflow guard turn
    // any RenderFlex overflow at this stress scale into a hard test failure
    // via tearDown — no explicit overflow assertion needed.
    testWidgets(
      'full address + long note produces no overflow at textScaler 2.0 on a '
      'narrow (320dp) surface',
      (tester) async {
        const String longNote =
            'Вхід у двір з боку вулиці Хрещатик, повз кав\'ярню на розі — не '
            'плутайте з сусіднім під\'їздом, там кодовий замок не працює. '
            'Тримайтеся правої стіни, минаєте дитячий майданчик, підіймаєтесь '
            'трьома сходинками до скляних дверей із синьою наклейкою. '
            'Домофон код 45В, дзвоніть двічі коротко.';
        final Master longNoteMaster = masterWithFullAddress.copyWith(
          locationNote: longNote,
        );
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (longNoteMaster, _stubServices)),
          width: 320,
          textScaleFactor: 2.0,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-locality-text')),
          findsOneWidget,
        );
      },
    );
  });

  // ── mobile-qa gap-fill: Phase 222's tap-to-expand affordance was UNTESTED
  // on this screen — the "location lines" group above only pins the 3-line
  // CLAMP (a leftover from the pre-222 direct-TextPainter test, never updated
  // for the `ExpandableNote` swap), never the toggle itself. The owner-side
  // `MasterProfileScreen` has had this exact coverage since Phase 221 B
  // (`master_profile_screen_test.dart`, group "location note — tap-to-expand
  // toggle") — this mirrors it here so the read-only public profile's
  // affordance is provably wired too, not just assumed identical.
  group('location note — tap-to-expand toggle (Phase 222)', () {
    const Master masterShortNote = Master(
      id: _kMasterId,
      firstName: 'Олена',
      lastName: 'Ковальчук',
      city: 'Київ',
      street: 'вул. Хрещатик',
      buildingNo: '22',
      locationNote: 'кв. 3, 2 поверх',
      avgRating: 4.8,
      reviewCount: 47,
      type: MasterType.independentMaster,
    );

    const String kLongLocationNote =
        'Вхід у двір з боку вулиці Хрещатик, повз кав\'ярню на розі — не '
        'плутайте з сусіднім під\'їздом, там кодовий замок не працює. '
        'Тримайтеся правої стіни, минаєте дитячий майданчик, підіймаєтесь '
        'трьома сходинками до скляних дверей із синьою наклейкою. Домофон '
        'код 45В, дзвоніть двічі коротко. Якщо домофон не відповідає — '
        'телефонуйте адміністратору, номер вказано на вивісці біля дверей. '
        'Кабінет на другому поверсі, одразу ліворуч від сходів, третій '
        'номер за рахунком.';
    const Master masterLongNote = Master(
      id: _kMasterId,
      firstName: 'Олена',
      lastName: 'Ковальчук',
      city: 'Київ',
      street: 'вул. Хрещатик',
      buildingNo: '22',
      locationNote: kLongLocationNote,
      avgRating: 4.8,
      reviewCount: 47,
      type: MasterType.independentMaster,
    );

    testWidgets(
      'a SHORT note (fits within maxLines: 3) shows NO toggle affordance',
      (tester) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (masterShortNote, _stubServices)),
        );
        await tester.pumpAndSettle();

        // i18n-finder-ok: master.locationNote fixture data, not UI copy.
        expect(find.text('кв. 3, 2 поверх'), findsOneWidget);
        expect(
          find.byKey(const Key('expandable-note-toggle')),
          findsNothing,
          reason:
              'an inert toggle on a note that already fits is a small lie '
              '— it must not render at all',
        );
      },
    );

    testWidgets(
      'a LONG note (overflows maxLines: 3) shows the «більше» toggle, '
      'collapsed by default',
      (tester) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (masterLongNote, _stubServices)),
        );
        await tester.pumpAndSettle();

        final Finder toggle = find.byKey(const Key('expandable-note-toggle'));
        expect(toggle, findsOneWidget);
        final l10n = AppLocalizations.of(tester.element(toggle));
        expect(find.text(l10n.expandableNoteShowMore), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowLess), findsNothing);
      },
    );

    testWidgets(
      'tapping «більше» expands the note to its FULL text and flips the '
      'toggle to «згорнути»; tapping again re-collapses it',
      (tester) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (masterLongNote, _stubServices)),
        );
        await tester.pumpAndSettle();

        final Finder toggle = find.byKey(const Key('expandable-note-toggle'));
        expect(toggle, findsOneWidget);
        final l10n = AppLocalizations.of(tester.element(toggle));

        final Size collapsedSize = tester.getSize(find.text(kLongLocationNote));

        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(find.text(l10n.expandableNoteShowLess), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowMore), findsNothing);
        final Size expandedSize = tester.getSize(find.text(kLongLocationNote));
        expect(
          expandedSize.height,
          greaterThan(collapsedSize.height),
          reason:
              'expanding must grow the note to its full untruncated '
              'height',
        );

        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(find.text(l10n.expandableNoteShowMore), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowLess), findsNothing);
        final Size reCollapsedSize = tester.getSize(
          find.text(kLongLocationNote),
        );
        expect(
          reCollapsedSize.height,
          moreOrLessEquals(collapsedSize.height, epsilon: 0.5),
        );
      },
    );
  });

  group('error state', () {
    testWidgets('renders ErrorState on failure', (tester) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides(
          (ref) => Future<PublicMasterProfileData>.error(
            const NetworkFailure(),
            StackTrace.empty,
          ),
        ),
        // Disable Riverpod's retry so the AsyncError settles (no pending Timer).
        retry: (_, _) => null,
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorState), findsOneWidget);
      expect(find.byKey(const Key('public-master-profile-name')), findsNothing);

      // The typed NetworkFailure must surface its NETWORK-SPECIFIC copy — NOT
      // the generic UnknownFailure copy. This pins the end-to-end chain the
      // notifier's `.wait`-unwrap fix exists for (mobile-qa MEDIUM): a backend
      // error reaches the screen as a typed Failure, so the screen renders the
      // precise message instead of a catch-all. l10n is resolved from the pumped
      // tree (never a hardcoded UA string).
      final l10n = AppLocalizations.of(tester.element(find.byType(ErrorState)));
      expect(find.text(l10n.errNetwork), findsOneWidget);
      expect(
        find.text(l10n.errUnknown),
        findsNothing,
        reason:
            'a typed NetworkFailure must NOT degrade to the generic '
            'UnknownFailure copy — the regression the unwrap fix guards.',
      );
      // Error state offers a retry affordance.
      expect(find.byKey(const Key('error_state_retry_button')), findsOneWidget);
    });
  });

  group('booking navigation', () {
    testWidgets('tapping «Записатись» pushes the booking route', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = GoRouter(
        initialLocation: '/masters/$_kMasterId',
        routes: <RouteBase>[
          GoRoute(
            path: '/masters/:masterId',
            builder: (context, state) => PublicMasterProfileScreen(
              masterId: state.pathParameters['masterId']!,
            ),
          ),
          GoRoute(
            path: RouteNames.bookingNew,
            builder: (_, _) => const Scaffold(body: Text('booking-stub')),
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      final cta = find.byKey(const Key('public-master-book-cta'));
      expect(cta, findsOneWidget);

      await tester.tap(cta);
      await tester.pumpAndSettle();

      expect(find.text('booking-stub'), findsOneWidget);
    });

    // MAS-39 — opened from a booking card, the profile hides the book CTA.
    // Same pump as above (paired: the default renders the CTA), so the
    // `findsNothing` is pinned to `hideBookCta`, not to a missing shelf.
    testWidgets('hideBookCta: true renders the loaded profile WITHOUT the '
        '«Записатись» shelf (MAS-39)', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(
          masterId: _kMasterId,
          hideBookCta: true,
        ),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('public-master-profile-name')),
        findsOneWidget,
        reason: 'the profile itself still renders',
      );
      expect(find.byKey(const Key('public-master-book-cta')), findsNothing);
      // Reviews stay reachable from inside the profile.
      expect(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.reviews.index}'),
        ),
        findsOneWidget,
      );
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 351 — identity-card inline rating stays absent (unchanged from
  // before). The rating value now renders once, on the «Рейтинг» stat CARD
  // (U5) below the identity card, not inside it and not on a
  // `RatingSummaryLine`.
  // ──────────────────────────────────────────────────────────────────────────
  group('identity-card inline rating removed', () {
    testWidgets(
      'the identity card has no rating row of its own — the rating value '
      'renders once, on the stat card below it',
      (tester) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => _stubData),
        );
        await tester.pumpAndSettle();

        final Finder identityCard = find.ancestor(
          of: find.byKey(const Key('public-master-profile-name')),
          matching: find.byType(NeumorphicCard),
        );
        expect(identityCard, findsOneWidget);
        expect(
          find.descendant(
            of: identityCard,
            matching: find.byKey(
              const Key('public-master-profile-rating-value'),
            ),
          ),
          findsNothing,
          reason: 'the identity card must not render its own inline rating',
        );
        expect(
          find.byKey(const Key('public-master-profile-rating-value')),
          findsOneWidget,
        );
      },
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 351 — stat cards: «Рейтинг» / «Послуги» / «Відгуки» (D9 — no
  // «Досвід»). Value keys unchanged from the pre-351 StatTile row, so
  // pre-existing finders survive.
  // ──────────────────────────────────────────────────────────────────────────
  group('stat cards (Phase 351)', () {
    testWidgets('null rating + 0 reviews renders «—» / «—» / «0»', (
      tester,
    ) async {
      final Master noRatingMaster = _stubMaster.copyWith(
        avgRating: null,
        reviewCount: 0,
      );
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (noRatingMaster, _stubServices)),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('public-master-profile-rating-value')),
            )
            .data,
        '—',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('public-master-profile-reviews-value')),
            )
            .data,
        '—',
      );
    });

    testWidgets('a real rating + review count renders «4.8» / «12»', (
      tester,
    ) async {
      final Master ratedMaster = _stubMaster.copyWith(
        avgRating: 4.8,
        reviewCount: 12,
      );
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (ratedMaster, _stubServices)),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('public-master-profile-rating-value')),
            )
            .data,
        '4,8',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('public-master-profile-reviews-value')),
            )
            .data,
        '12',
      );
    });

    testWidgets('the services card shows the seeded services count', (
      tester,
    ) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('public-master-profile-services-value')),
            )
            .data,
        '${_stubServices.length}',
      );
    });

    testWidgets('no «Досвід» card renders anywhere on the screen (D9)', (
      tester,
    ) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(PublicMasterProfileScreen)),
      );
      expect(find.text(l10n.publicMasterExperienceLabel), findsNothing);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // User decision 2026-11-17 (MAS-08/MAS-09) — on this CLIENT view the stat
  // cards are tappable and switch tabs in place through `onSelectTab`, the
  // same path a tab-bar tap takes: «Рейтинг» / «Відгуки» → «Відгуки» tab,
  // «Послуги» → «Послуги» tab. No route push. (Own-profile screens keep the
  // cards display-only — pinned in their own test files.)
  // ──────────────────────────────────────────────────────────────────────────
  group('stat cards switch tabs (user decision 2026-11-17)', () {
    List<Object> overridesWithReviews() => <Object>[
      ..._overrides((ref) => _stubData),
      masterReviewSummaryProvider(_kMasterId).overrideWith(
        (ref) async => const MasterReviewSummary(
          avgRating: 4.8,
          reviewCount: 47,
          distribution: <int>[0, 0, 0, 0, 0],
        ),
      ),
      masterReviewsProvider(
        _kMasterId,
        MasterReviewSort.newest,
      ).overrideWith((ref) async => const <MasterReviewItem>[]),
    ];

    // cardKey → (expected tab index, expected body is reviews?)
    const Map<String, MasterProfileTab> cardToTab = <String, MasterProfileTab>{
      'public-master-profile-rating-tile': MasterProfileTab.reviews,
      'public-master-profile-reviews-tile': MasterProfileTab.reviews,
      'public-master-profile-services-tile': MasterProfileTab.services,
    };

    for (final MapEntry<String, MasterProfileTab> entry in cardToTab.entries) {
      final String cardKey = entry.key;
      final int expectedTab = entry.value.index;
      final bool toReviews = expectedTab == MasterProfileTab.reviews.index;

      testWidgets('tapping $cardKey switches to the '
          '${toReviews ? '«Відгуки»' : '«Послуги»'} tab, route unchanged', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: overridesWithReviews(),
        );
        await tester.pumpAndSettle();

        // Default tab «Про себе» — neither tab body mounted yet.
        expect(
          find.byKey(const Key('public-master-profile-about-tab')),
          findsOneWidget,
        );
        expect(find.byType(MasterReviewsBody), findsNothing);
        expect(find.byType(MasterServicesAccordion), findsNothing);

        // Default warnIfMissed: the tap MUST land on a real target.
        await tester.tap(find.byKey(Key(cardKey)));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-about-tab')),
          findsNothing,
          reason: 'a card tap must leave the «Про себе» tab',
        );
        expect(
          find.byType(MasterReviewsBody),
          toReviews ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(MasterServicesAccordion),
          toReviews ? findsNothing : findsOneWidget,
        );
        // Same mechanism as the tab bar: the bar's own selection follows.
        final ProfileTabBar bar = tester.widget<ProfileTabBar>(
          find.byType(ProfileTabBar),
        );
        expect(bar.selected, expectedTab);
        // In place — no route push.
        expect(find.byType(PublicMasterProfileScreen), findsOneWidget);
        expect(find.byType(PublicMasterReviewsScreen), findsNothing);
      });

      testWidgets('$cardKey exposes button semantics with a tab tap hint', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final SemanticsHandle handle = tester.ensureSemantics();

        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: overridesWithReviews(),
        );
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(PublicMasterProfileScreen)),
        );
        final String tabLabel = toReviews
            ? l10n.salonTabReviews
            : l10n.salonTabServices;
        expect(
          tester.getSemantics(find.byKey(Key(cardKey))),
          isSemantics(
            isButton: true,
            hasTapAction: true,
            onTapHint: l10n.statTileOpenTabHint(tabLabel),
          ),
        );
        // ≥ 48 dp touch target.
        final Size size = tester.getSize(find.byKey(Key(cardKey)));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));

        handle.dispose();
      });
    }

    testWidgets('a card tap after a tab-bar switch still lands on its tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: overridesWithReviews(),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.services.index}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MasterServicesAccordion), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('public-master-profile-reviews-tile')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MasterReviewsBody), findsOneWidget);
      expect(find.byType(MasterServicesAccordion), findsNothing);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 351 — tab switching. Default tab is «Про себе» (index 0). No
  // `IndexedStack`/`TabController` — the salon's own `switch (tab)` +
  // `KeyedSubtree` mechanism, reused verbatim via `ProfileTabBar`.
  // ──────────────────────────────────────────────────────────────────────────
  group('tab switching (Phase 351)', () {
    testWidgets('default tab is «Про себе» — bio visible, no portfolio, no '
        'category cards, no MasterReviewsBody', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('public-master-profile-about-tab')),
        findsOneWidget,
      );
      expect(find.byType(PortfolioRail), findsNothing);
      expect(find.byType(MasterServicesAccordion), findsNothing);
      expect(find.byType(MasterReviewsBody), findsNothing);
    });

    testWidgets('four tabs in MasterProfileTab order, the first «Про себе»; '
        'the portfolio is requested only once its tab opens', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final FakeMediaUploadRepository media = FakeMediaUploadRepository();

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData, media: media),
      );
      await tester.pumpAndSettle();

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(PublicMasterProfileScreen)),
      );
      final ProfileTabBar bar = tester.widget<ProfileTabBar>(
        find.byType(ProfileTabBar),
      );
      expect(bar.tabs, <String>[
        l10n.publicMasterTabAbout,
        l10n.masterPortfolioLabel,
        l10n.salonTabServices,
        l10n.salonTabReviews,
      ]);
      expect(bar.fitLabels, isTrue);
      expect(media.masterPortfolioReads, isEmpty);

      await _openPortfolio(tester);

      expect(media.masterPortfolioReads, <String>[_kMasterId]);
      expect(find.text(l10n.masterPortfolioEmptyPublic), findsOneWidget);
    });

    testWidgets('tapping «Послуги» shows the category cards, hides the About '
        'tab body', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.services.index}'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('public-master-profile-category-MANICURE')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('public-master-profile-about-tab')),
        findsNothing,
      );
      expect(find.byType(MasterReviewsBody), findsNothing);
    });

    testWidgets('tapping «Відгуки» renders MasterReviewsBody inline and '
        'pushes NOTHING (no masterPublicReviews navigation)', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = GoRouter(
        initialLocation: '/masters/$_kMasterId',
        routes: <RouteBase>[
          GoRoute(
            path: '/masters/:masterId',
            builder: (context, state) => PublicMasterProfileScreen(
              masterId: state.pathParameters['masterId']!,
            ),
          ),
          GoRoute(
            path: '/masters/:masterId/reviews',
            builder: (context, state) => PublicMasterReviewsScreen(
              masterId: state.pathParameters['masterId']!,
            ),
          ),
        ],
      );

      const MasterReviewSummary summary = MasterReviewSummary(
        avgRating: 4.8,
        reviewCount: 1,
        distribution: <int>[1, 0, 0, 0, 0],
      );
      final MasterReviewItem review = MasterReviewItem(
        id: 'rev-1',
        clientDisplayName: 'Client A',
        rating: 5,
        comment: 'Great!',
        createdAt: DateTime.utc(2026, 6, 1),
      );

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._overrides((ref) => _stubData),
          masterReviewSummaryProvider(
            _kMasterId,
          ).overrideWith((ref) => summary),
          masterReviewsProvider(
            _kMasterId,
            MasterReviewSort.newest,
          ).overrideWith((ref) => <MasterReviewItem>[review]),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.reviews.index}'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MasterReviewsBody), findsOneWidget);
      expect(
        find.byKey(const Key('master-review-rev-1')),
        findsOneWidget,
        reason: 'the review renders INLINE, in the tab, not on a pushed screen',
      );
      // No navigation happened — still the same screen instance, no
      // PublicMasterReviewsScreen anywhere in the tree.
      expect(find.byType(PublicMasterProfileScreen), findsOneWidget);
      expect(find.byType(PublicMasterReviewsScreen), findsNothing);
    });

    testWidgets('tab selection survives an in-screen push/pop (booking → '
        'back stays on the selected tab)', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = GoRouter(
        initialLocation: '/masters/$_kMasterId',
        routes: <RouteBase>[
          GoRoute(
            path: '/masters/:masterId',
            builder: (context, state) => PublicMasterProfileScreen(
              masterId: state.pathParameters['masterId']!,
            ),
          ),
          GoRoute(
            path: RouteNames.bookingNew,
            builder: (_, _) => const Scaffold(body: Text('booking-stub')),
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.services.index}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('public-master-profile-category-MANICURE')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('public-master-book-cta')));
      await tester.pumpAndSettle();
      expect(find.text('booking-stub'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('public-master-profile-category-MANICURE')),
        findsOneWidget,
        reason: 'still on «Послуги» after back — the State was kept',
      );
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Loading-skeleton structure (M3) — the loading frame shows the shimmer scope
  // and the favourite toggle (a top-bar action, always present), but NOT the
  // resolved body name nor the booking shelf (gated on data via maybeWhen).
  // ──────────────────────────────────────────────────────────────────────────
  group('loading skeleton structure', () {
    testWidgets('shimmer scope + favourite toggle present, name + booking shelf '
        'absent while loading', (tester) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides(
          (ref) => Completer<PublicMasterProfileData>().future,
        ),
      );
      await tester.pump();

      // The shimmer skeleton wraps the loading body.
      expect(find.byType(SkeletonShimmerScope), findsOneWidget);
      expect(find.byType(SkeletonBlock), findsWidgets);

      // Top-bar favourite action renders even before data resolves.
      expect(
        find.byKey(const Key('public-master-favorite-toggle')),
        findsOneWidget,
      );

      // The resolved identity name and the data-gated booking shelf are absent.
      expect(find.byKey(const Key('public-master-profile-name')), findsNothing);
      expect(find.byKey(const Key('public-master-book-cta')), findsNothing);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Booking-shelf empty state — the pinned camel-wash shelf renders ONLY the
  // «Записатись до майстра» CTA once the master resolves. Both the «Послуги та
  // ціни» section label and the «Оберіть послугу» empty prompt were removed
  // from THIS screen (the label still renders on the salon booking shelf; the
  // prompt on the service-selector sheet reached after tapping the CTA).
  // ──────────────────────────────────────────────────────────────────────────
  group('booking shelf empty state', () {
    testWidgets('renders the CTA alone once data resolves, without the section '
        'label or the empty prompt', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));

      // The section label was removed from this shelf — the CTA stands alone.
      // Resolved via l10n (never raw literals — M2/M11) so an l10n rename moves
      // it in lockstep. The ARB key itself stays: the salon booking shelf
      // (`selected_services_shelf.dart`) still renders it.
      expect(find.text(l10n.publicMasterBookingSectionLabel), findsNothing);

      // The empty prompt no longer renders on THIS screen — it moved
      // exclusively to the service-selector sheet reached after tapping the
      // CTA. Regression pin: never let it silently reappear here.
      expect(find.text(l10n.publicMasterBookingEmptyPrompt), findsNothing);

      // The CTA is keyed (M2) — its label resolves via l10n on the live tree.
      expect(find.byKey(const Key('public-master-book-cta')), findsOneWidget);
      expect(find.text(l10n.publicMasterBookingCta), findsOneWidget);
    });

    // Structural pin for the label deletion. `findsNothing` on a localized
    // string is a WEAK pin on its own: it also passes vacuously if the whole
    // shelf stopped rendering, if the l10n lookup silently changed, or if the
    // label came back as something other than a `Text` (an icon+label Row, a
    // RichText). So assert the shelf's ACTUAL composition — the Column that
    // survived the deletion must hold exactly one child, the CTA.
    testWidgets(
      'the shelf column holds the CTA as its only child, stretched to the '
      'full shelf width',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => _stubData),
        );
        await tester.pumpAndSettle();

        const Key ctaKey = Key('public-master-book-cta');
        final Finder cta = find.byKey(ctaKey);

        // Closest Column ancestor of the CTA == the shelf's own Column.
        final Column shelfColumn = tester.widget<Column>(
          find.ancestor(of: cta, matching: find.byType(Column)).first,
        );

        // Single-child: any accidental re-add of the section label — or of ANY
        // sibling widget — fails here even if it is not a `Text`.
        expect(shelfColumn.children, hasLength(1));
        expect(shelfColumn.children.single.key, ctaKey);

        // `crossAxisAlignment: stretch` is load-bearing now that the Column has
        // one child: it is the only thing giving the CTA the full shelf width.
        // Asserted on the RENDERED width (800 view − 2 × VelvetSpacing.lg of
        // horizontal shelf padding) rather than on the enum, so a refactor that
        // drops the Column for a narrower layout fails too.
        expect(tester.getSize(cta).width, 800 - 2 * VelvetSpacing.lg);
      },
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Instagram contact tile — tapping it hands the VALIDATED canonical URL to the
  // launcher (the canonicalInstagramUri gate ran). The platform launcher is
  // mocked so no real intent fires and the exact URL string is asserted (M5-ish:
  // an external-launch side effect must be observed, not assumed).
  // ──────────────────────────────────────────────────────────────────────────
  // ──────────────────────────────────────────────────────────────────────────
  // Salon-affiliation gating — Instagram + portfolio are an INDEPENDENT_MASTER
  // -only affordance. Salon-affiliated masters (salonMaster / salonOwner) must
  // NOT show either, even when the underlying data (instagram handle) is
  // populated; independent masters keep the existing behaviour.
  // ──────────────────────────────────────────────────────────────────────────
  group('affiliated salon on the identity card', () {
    // No oblast/city ids: the district lookup short-circuits, no network.
    const Salon salon = Salon(
      id: 'salon-1',
      name: 'Velvet Studio',
      city: 'Львів',
      citySettlementType: 'CITY',
      region: 'Львівська',
      street: 'вул. Зелена',
      buildingNo: '7',
    );
    const Key nameKey = Key('public-master-profile-salon-name');
    final Finder addressRows = find.byWidgetPredicate((Widget w) {
      final Key? key = w.key;
      return key is ValueKey<String> &&
          key.value.startsWith('public-master-profile-salon-') &&
          key.value.endsWith('-text');
    });

    Future<void> pumpWith(
      WidgetTester tester,
      MasterType type,
      Salon? affiliated, {
      bool ownAddress = false,
    }) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // As the backend serves it: a salon-affiliated master's own city,
      // street and building are masked.
      final Master master = Master(
        id: _kMasterId,
        firstName: 'Марта',
        lastName: 'Дворак',
        reviewCount: 0,
        type: type,
        salon: affiliated,
        city: ownAddress ? 'Owncity' : null,
        street: ownAddress ? 'Own Street' : null,
        locationNote: ownAddress ? 'Own note' : null,
      );
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (master, _stubServices)),
      );
      await tester.pumpAndSettle();
    }

    String addressText(WidgetTester tester) => tester
        .widgetList<Text>(addressRows)
        .map((Text t) => t.data ?? '')
        .join(' ');

    for (final MasterType type in <MasterType>[
      MasterType.salonMaster,
      MasterType.salonOwner,
    ]) {
      testWidgets('${type.name} — salon name and address, no oblast', (
        tester,
      ) async {
        await pumpWith(tester, type, salon);

        expect(
          tester.widget<SalonAffiliationLine>(find.byKey(nameKey)).salonName,
          'Velvet Studio',
        );
        // i18n-finder-ok: salon name is fixture data, not UI copy
        expect(find.text('Velvet Studio'), findsOneWidget);
        final String address = addressText(tester);
        expect(address, contains('Львів'));
        expect(address, contains('вул. Зелена, 7'));
        expect(address, isNot(contains('Львівська')));
      });
    }

    testWidgets('salonMaster with own address — only the salon address', (
      tester,
    ) async {
      await pumpWith(tester, MasterType.salonMaster, salon, ownAddress: true);

      expect(addressText(tester), contains('вул. Зелена, 7'));
      // i18n-finder-ok: fixture data, not UI copy
      expect(find.textContaining('Own'), findsNothing);
      expect(
        find.byKey(const Key('public-master-profile-location-note')),
        findsNothing,
      );
    });

    testWidgets('invisible-only salon name — no name line', (tester) async {
      await pumpWith(
        tester,
        MasterType.salonMaster,
        const Salon(id: 'salon-1', name: '\u200B\u202E'),
      );

      expect(find.byType(SalonAffiliationLine), findsNothing);
    });

    testWidgets('independentMaster — no salon rows even with a salon', (
      tester,
    ) async {
      await pumpWith(tester, MasterType.independentMaster, salon);

      expect(find.byKey(nameKey), findsNothing);
      expect(addressRows, findsNothing);
    });

    testWidgets('no salon — no salon rows', (tester) async {
      await pumpWith(tester, MasterType.salonMaster, null);

      expect(find.byType(SalonAffiliationLine), findsNothing);
      expect(addressRows, findsNothing);
    });

    testWidgets('blank name and no address — no rows', (tester) async {
      await pumpWith(
        tester,
        MasterType.salonOwner,
        const Salon(id: 'salon-1', name: '  '),
      );

      expect(find.byType(SalonAffiliationLine), findsNothing);
      expect(addressRows, findsNothing);
    });
  });

  group('salon affiliation gating — instagram + portfolio', () {
    Future<void> pumpFor(WidgetTester tester, MasterType type) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final Master master = _stubMaster.copyWith(type: type);
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (master, _stubServices)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'salonMaster with instagram set — Instagram tile does NOT render',
      (tester) async {
        await pumpFor(tester, MasterType.salonMaster);

        expect(
          find.byKey(const Key('public-master-contact-instagram')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'salonOwner with instagram set — Instagram tile does NOT render',
      (tester) async {
        await pumpFor(tester, MasterType.salonOwner);

        expect(
          find.byKey(const Key('public-master-contact-instagram')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'independentMaster with instagram set — Instagram tile DOES render',
      (tester) async {
        await pumpFor(tester, MasterType.independentMaster);

        expect(
          find.byKey(const Key('public-master-contact-instagram')),
          findsOneWidget,
        );
      },
    );

    testWidgets('salonMaster — portfolio section DOES render (phase 613, '
        'MED-10)', (tester) async {
      await pumpFor(tester, MasterType.salonMaster);

      await _openPortfolio(tester);

      expect(
        find.byKey(const Key('public-master-profile-portfolio')),
        findsOneWidget,
      );
    });

    testWidgets('salonOwner — portfolio section DOES render (phase 621, '
        'MED-10)', (tester) async {
      await pumpFor(tester, MasterType.salonOwner);

      await _openPortfolio(tester);

      expect(
        find.byKey(const Key('public-master-profile-portfolio')),
        findsOneWidget,
      );
    });

    testWidgets('independentMaster — portfolio section DOES render', (
      tester,
    ) async {
      await pumpFor(tester, MasterType.independentMaster);

      await _openPortfolio(tester);

      expect(
        find.byKey(const Key('public-master-profile-portfolio')),
        findsOneWidget,
      );
    });

    // Phase 404 — real photos + the locked context rule.
    Future<FakeMediaUploadRepository> pumpWithMedia(
      WidgetTester tester,
      MasterType type,
      FakeMediaUploadRepository media, {
      List<Object> extra = const <Object>[],
      AuthSession? session,
    }) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final Master master = _stubMaster.copyWith(type: type);
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: <Object>[
          ..._overrides(
            (ref) => (master, _stubServices),
            media: media,
            session: session,
          ),
          ...extra,
        ],
      );
      await tester.pumpAndSettle();
      await _openPortfolio(tester);
      return media;
    }

    // Phase 428 — the hide-once-reported check follows who may REPORT: any
    // signed-in viewer (backend 395 — providers included). Only an ANONYMOUS
    // viewer skips it, so they never read the reported set.
    testWidgets('phase 428 — an anonymous viewer does not fetch the reported '
        'set', (tester) async {
      // RED WHEN `isReported` is passed to the viewer without the signed-in
      // gate.
      const List<PortfolioPhoto> photos = <PortfolioPhoto>[
        PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
      ];
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
      final FakeContentReportRepository reports = FakeContentReportRepository();
      await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(masterPortfolio: photos),
        session: const AuthSession.unauthenticated(),
        extra: <Object>[
          contentReportRepositoryProvider.overrideWithValue(reports),
        ],
      );
      await tester.ensureVisible(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
      expect(reports.mineCalls, 0);
      // Stronger than the call count (the provider itself short-circuits a
      // signed-out session): the reported set is never even CREATED.
      expect(
        ProviderScope.containerOf(
          tester.element(find.byType(PortfolioPhotoViewer)),
        ).exists(myReportedTargetsProvider),
        isFalse,
      );
    });

    testWidgets('phase 428 — a signed-in PROVIDER who reported a photo no '
        'longer sees its flag', (tester) async {
      // RED WHEN the viewer's `isReported` is gated on the CLIENT role: a
      // provider (who may report — backend 395) would keep the flag.
      const List<PortfolioPhoto> photos = <PortfolioPhoto>[
        PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
      ];
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
      await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(masterPortfolio: photos),
        session: const AuthSession.authenticated(
          user: User(
            id: 'master-9',
            email: 'm9@beautica.ua',
            role: UserRole.independentMaster,
          ),
          accessToken: 't9',
        ),
        extra: <Object>[
          reportedTargetsOverride(<ReportedTarget>{
            (type: ReportTargetType.portfolioPhoto, id: 'a'),
          }),
        ],
      );
      await tester.ensureVisible(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
      expect(find.byKey(PortfolioPhotoViewer.closeKey), findsOneWidget);
      expect(find.byKey(PortfolioPhotoViewer.reportKey), findsNothing);
    });

    // Phase 428 add-on — a photo the client already reported shows no flag
    // in the viewer (report once, ever).
    testWidgets('phase 428 — an ALREADY-reported photo has no report flag in '
        'the viewer', (tester) async {
      // RED WHEN the profile stops passing `isReported:` to the viewer.
      const List<PortfolioPhoto> photos = <PortfolioPhoto>[
        PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
      ];
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
      await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(masterPortfolio: photos),
        extra: <Object>[
          reportedTargetsOverride(<ReportedTarget>{
            (type: ReportTargetType.portfolioPhoto, id: 'a'),
          }),
        ],
      );
      await tester.ensureVisible(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
      expect(find.byKey(PortfolioPhotoViewer.closeKey), findsOneWidget);
      expect(find.byKey(PortfolioPhotoViewer.reportKey), findsNothing);
    });

    testWidgets('salonOwner (owner-as-master) — the rail shows the owner\'s '
        'photos, read by the master id, no '
        'editor affordance (phase 621, MED-10 / MED-38)', (tester) async {
      final FakeMediaUploadRepository media = await pumpWithMedia(
        tester,
        MasterType.salonOwner,
        FakeMediaUploadRepository(masterPortfolio: _kPortfolio),
      );

      expect(media.masterPortfolioReads, isNotEmpty);
      expect(media.masterPortfolioReads, everyElement(_kMasterId));
      expect(find.byType(PortfolioRail), findsOneWidget);
      for (final PortfolioPhoto p in _kPortfolio) {
        expect(find.byKey(Key('portfolio-photo-${p.id}')), findsOneWidget);
      }
      expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);
    });

    testWidgets('salonMaster with photos — the read-only rail shows them, '
        'read by the master id, no editor affordance (phase 613)', (
      tester,
    ) async {
      final FakeMediaUploadRepository media = await pumpWithMedia(
        tester,
        MasterType.salonMaster,
        FakeMediaUploadRepository(masterPortfolio: _kPortfolio),
      );

      expect(media.masterPortfolioReads, isNotEmpty);
      expect(media.masterPortfolioReads, everyElement(_kMasterId));
      expect(find.byType(PortfolioRail), findsOneWidget);
      for (final PortfolioPhoto p in _kPortfolio) {
        expect(find.byKey(Key('portfolio-photo-${p.id}')), findsOneWidget);
      }
      expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);
    });

    testWidgets('independentMaster with photos — one real tile per photo, '
        'in order, read by the public master id', (tester) async {
      const List<PortfolioPhoto> photos = <PortfolioPhoto>[
        PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
        PortfolioPhoto(id: 'b', url: 'https://media.test/b.webp'),
        PortfolioPhoto(id: 'c', url: 'https://media.test/c.webp'),
      ];
      final FakeMediaUploadRepository media = await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(masterPortfolio: photos),
      );

      expect(media.masterPortfolioReads, isNotEmpty);
      expect(media.masterPortfolioReads, everyElement(_kMasterId));
      expect(
        tester
            .widgetList<PortfolioTile>(find.byType(PortfolioTile))
            .map((PortfolioTile t) => t.imageUrl),
        photos.map((PortfolioPhoto p) => p.url),
      );
      for (final PortfolioPhoto p in photos) {
        expect(find.byKey(Key('portfolio-photo-${p.id}')), findsOneWidget);
        // Phase 405 — a client-facing rail never carries a write affordance.
        expect(find.byKey(Key('portfolio-photo-delete-${p.id}')), findsNothing);
      }
      expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);
      expect(find.byType(PortfolioAddTile), findsNothing);
      expect(
        find.text(_l10n.masterPortfolioLabel),
        findsOneWidget,
        reason: 'no counter',
      );
    });

    // Phase 407 (9.12, D3/D5) — the client opens THIS master's photos.
    testWidgets('independentMaster: tapping a photo opens the viewer on it, '
        'paging only this master\'s photos', (tester) async {
      const List<PortfolioPhoto> photos = <PortfolioPhoto>[
        PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
        PortfolioPhoto(id: 'b', url: 'https://media.test/b.webp'),
      ];
      // Let RemoteImage build its Image (allow-listed host, no network).
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
      await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(masterPortfolio: photos),
      );

      await tester.ensureVisible(find.byKey(const Key('portfolio-photo-b')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-photo-b')));
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
      // Q1 — the SHOWN page renders the tapped photo (not a field assert).
      final Finder page = find.byKey(PortfolioPhotoViewer.pageKey('b'));
      expect(page.hitTestable(), findsOneWidget);
      expect(renderedImageUrls(tester, within: page), <String>[photos[1].url]);
      expect(
        find.descendant(
          of: find.byKey(PortfolioPhotoViewer.indicatorKey),
          matching: find.text(_l10n.portfolioViewerCounter(2, 2)),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioPhotoViewer), findsNothing);
    });

    testWidgets('independentMaster with an EMPTY portfolio — no section at '
        'all (a client never sees an empty portfolio)', (tester) async {
      final FakeMediaUploadRepository media = await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(),
      );

      // The read DID happen — the section is hidden because it came back
      // empty, not because it was never requested.
      expect(media.masterPortfolioReads, isNotEmpty);
      expect(media.masterPortfolioReads, everyElement(_kMasterId));
      expect(
        find.byKey(const Key('public-master-profile-portfolio')),
        findsNothing,
      );
      expect(find.byKey(const Key('portfolio-rail-empty')), findsNothing);
      expect(find.byType(PortfolioTile), findsNothing);
    });

    testWidgets('independentMaster whose portfolio read FAILS — error '
        'line + retry, never the empty text; retry shows the photos', (
      tester,
    ) async {
      final FakeMediaUploadRepository media = await pumpWithMedia(
        tester,
        MasterType.independentMaster,
        FakeMediaUploadRepository(masterPortfolioError: const NetworkFailure()),
      );

      // The read DID happen (and failed) — not a never-fired read.
      expect(media.masterPortfolioReads, isNotEmpty);
      expect(media.masterPortfolioReads, everyElement(_kMasterId));
      expect(find.byKey(const Key('portfolio-rail-error')), findsOneWidget);
      expect(
        find.byKey(const Key('portfolio-rail-empty-public')),
        findsNothing,
      );

      media
        ..masterPortfolioError = null
        ..masterPortfolio = _kPortfolio;
      await tester.tap(find.byKey(const Key('portfolio-rail-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
      expect(find.byType(PortfolioTile), findsNWidgets(_kPortfolio.length));
    });

    // mobile-qa (404 re-check) — the RETRY WINDOW. A transient failure is
    // retried once (`beauticaProviderRetry`); while that retry is in flight
    // the state is `AsyncLoading(error:, retrying)`, NOT `AsyncError`. Phase
    // 696: the tab shows the placeholder tiles (never the empty text), then
    // the real tiles once the retry succeeds.
    testWidgets('independentMaster — while a failed read is being RETRIED the '
        'tab shows placeholders; a successful retry then shows the photos', (
      tester,
    ) async {
      final _RetryingMediaRepository media = _RetryingMediaRepository();
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final Master master = _stubMaster.copyWith(
        type: MasterType.independentMaster,
      );
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (master, _stubServices), media: media),
      );
      // Inside the first-retry backoff (200 ms): every read so far failed.
      await tester.pump();
      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.portfolio.index}'),
        ),
      );
      await tester.pump();
      // fixed-wait-ok: fake clock; must stay INSIDE the 200 ms retry backoff.
      await tester.pump(const Duration(milliseconds: 50));
      final int failedReads = media.masterPortfolioReads.length;
      expect(failedReads, greaterThan(0));
      expect(
        find.byKey(const Key('portfolio-rail-empty-public')),
        findsNothing,
      );

      // Past the backoff: the retry is now IN FLIGHT (hangs).
      media.hangFromNow = true;
      // fixed-wait-ok: fake clock; must cross the 200 ms retry backoff.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(media.masterPortfolioReads, hasLength(failedReads + 1));
      expect(media.masterPortfolioReads, everyElement(_kMasterId));
      expect(
        find.byKey(const Key('portfolio-rail-empty-public')),
        findsNothing,
      );
      expect(find.byKey(const Key('portfolio-rail-error')), findsNothing);
      expect(
        tester
            .widgetList<PortfolioTile>(find.byType(PortfolioTile))
            .every((PortfolioTile t) => t.imageUrl == null),
        isTrue,
      );

      media.secondAttempt.complete(const <PortfolioPhoto>[
        PortfolioPhoto(id: 'r1', url: 'https://media.test/r1.webp'),
      ]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('portfolio-photo-r1')), findsOneWidget);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Skeleton portfolio placeholder — regression. The skeleton renders BEFORE
  // `master.type` is known, so it must never show a portfolio placeholder: for
  // a salon-affiliated master (whose real body correctly hides the portfolio,
  // see the salon-affiliation-gating group above) a skeleton placeholder would
  // "pop out" the instant real data lands. This group pins: the key is absent
  // during loading regardless of eventual type, stays absent for salon types
  // (no pop-out), and only appears once independent-master data resolves (the
  // normal pop-in, unaffected by this fix).
  // ──────────────────────────────────────────────────────────────────────────
  group('skeleton portfolio placeholder — no pop-in/pop-out (regression)', () {
    testWidgets('portfolio key absent during loading (type not yet known)', (
      tester,
    ) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides(
          (ref) => Completer<PublicMasterProfileData>().future,
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('public-master-profile-portfolio')),
        findsNothing,
      );
    });

    testWidgets(
      'salonMaster — portfolio key absent while loading, PRESENT after data '
      'resolves (phase 613, MED-10)',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final completer = Completer<PublicMasterProfileData>();
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => completer.future),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('public-master-profile-portfolio')),
          findsNothing,
          reason: 'the skeleton never renders a portfolio placeholder',
        );

        completer.complete((
          _stubMaster.copyWith(type: MasterType.salonMaster),
          _stubServices,
        ));
        await tester.pumpAndSettle();
        await _openPortfolio(tester);

        expect(
          find.byKey(const Key('public-master-profile-portfolio')),
          findsOneWidget,
          reason: 'a salon master has a personal portfolio (MED-10)',
        );
      },
    );

    testWidgets(
      'independentMaster — portfolio key absent while loading, PRESENT '
      'after data resolves (normal pop-in preserved)',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final completer = Completer<PublicMasterProfileData>();
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => completer.future),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('public-master-profile-portfolio')),
          findsNothing,
        );

        completer.complete((
          _stubMaster.copyWith(type: MasterType.independentMaster),
          _stubServices,
        ));
        await tester.pumpAndSettle();
        await _openPortfolio(tester);

        expect(
          find.byKey(const Key('public-master-profile-portfolio')),
          findsOneWidget,
        );
      },
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // professionalTitle display — rendered only when the field is non-null and
  // non-empty; absent when null. Regression pin for the new headline field.
  // ──────────────────────────────────────────────────────────────────────────
  group('professionalTitle display', () {
    testWidgets(
      'renders the professionalTitle below the master name when set',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final Master masterWithTitle = _stubMaster.copyWith(
          professionalTitle: 'Колорист-стиліст',
        );

        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => (masterWithTitle, _stubServices)),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-professional-title')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'does NOT render the professional-title widget when professionalTitle is null',
      (tester) async {
        // _stubMaster has no professionalTitle (null by default).
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => _stubData),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('public-master-profile-professional-title')),
          findsNothing,
        );
      },
    );
  });

  group('instagram contact tile — launch behaviour', () {
    late _MockUrlLauncher launcher;
    late UrlLauncherPlatform originalPlatform;

    setUp(() {
      originalPlatform = UrlLauncherPlatform.instance;
      launcher = _MockUrlLauncher();
      UrlLauncherPlatform.instance = launcher;
      registerFallbackValue(const LaunchOptions());
    });

    tearDown(() {
      UrlLauncherPlatform.instance = originalPlatform;
    });

    testWidgets('tapping the tile launches the canonical '
        'https://instagram.com/<handle> URL', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      when(
        () => launcher.launchUrl(any(), any()),
      ).thenAnswer((_) async => true);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      // _stubMaster.instagram == '@olena_nails' → the contacts section renders.
      final tile = find.byKey(const Key('public-master-contact-instagram'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();

      await tester.tap(tile);
      await tester.pumpAndSettle();

      // launchUrl invoked exactly once with the canonical URL — the leading "@"
      // stripped and the canonical host composed (the validation gate ran).
      final captured = verify(
        () => launcher.launchUrl(captureAny(), any()),
      ).captured;
      expect(captured, hasLength(1));
      expect(captured.single, 'https://instagram.com/olena_nails');
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // RoleChip label-switching — the chip is now unconditional. When
  // professionalTitle is set it carries the key and shows the title as its
  // label; when null/empty the key is absent and it shows the role label.
  // ──────────────────────────────────────────────────────────────────────────
  group(
    'RoleChip visibility — label switches between professionalTitle and role label',
    () {
      testWidgets(
        'shows professionalTitle text inside RoleChip when professionalTitle is set',
        (tester) async {
          final Master masterWithTitle = _stubMaster.copyWith(
            professionalTitle: 'Стиліст',
          );

          await tester.pumpApp(
            const PublicMasterProfileScreen(masterId: _kMasterId),
            overrides: _overrides((ref) => (masterWithTitle, _stubServices)),
          );
          await tester.pumpAndSettle();

          // The chip carries the professional-title key when professionalTitle is set.
          expect(
            find.byKey(const Key('public-master-profile-professional-title')),
            findsOneWidget,
          );
          // The chip is always present (unconditional).
          expect(find.byType(RoleChip), findsOneWidget);
          // The title text is rendered inside the chip, not as a standalone Text.
          expect(
            find.descendant(
              of: find.byType(RoleChip),
              // i18n-finder-ok: professionalTitle is user-entered data, not localised UI copy — identical in every locale
              matching: find.text('Стиліст'),
            ),
            findsOneWidget,
            reason:
                'professionalTitle text must be shown inside RoleChip as its label, '
                'not as a separate Text widget outside the chip',
          );
        },
      );

      testWidgets('shows the RoleChip when professionalTitle is null', (
        tester,
      ) async {
        // _stubMaster has no professionalTitle (null) — RoleChip shows the role label.
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => _stubData),
        );
        await tester.pumpAndSettle();

        // The title key is null when showing the role label — so absent from the tree.
        expect(
          find.byKey(const Key('public-master-profile-professional-title')),
          findsNothing,
        );
        // The RoleChip is always present (unconditional).
        expect(
          find.byType(RoleChip),
          findsOneWidget,
          reason:
              'RoleChip is always rendered — when professionalTitle is null it shows '
              'the master-type role label instead',
        );
      });
    },
  );

  // ──────────────────────────────────────────────────────────────────────────
  // Service-categories section — read-only client view. Mirrors the master's
  // own profile section (master_profile_screen_test.dart group 14), minus the
  // owner-only navigation, PLUS the mobile-security LOW fail-open guard: this
  // screen's call site (public_master_profile_screen.dart) passes
  // `interactive: false` to `MasterServicesAccordion`. `interactive` is now a
  // REQUIRED named param (no more `= true` default) so the compiler blocks a
  // call site that forgets it entirely — but a future edit could still flip
  // an explicit `false` to `true` by mistake, so this group keeps testing
  // against the REAL screen.
  //
  // Phase 351 — the section now lives under the «Послуги» TAB (index 1), not
  // stacked below the stats row — every test here taps that tab first.
  //
  // service_category_cards_test.dart pins the SAME contract at the shared-
  // widget level (in isolation); THIS group pins it at the actual production
  // call site, which is what would actually go red if someone deleted
  // `interactive: false` from public_master_profile_screen.dart.
  // ──────────────────────────────────────────────────────────────────────────
  group('services section (phase 697)', () {
    Finder header(String slug) =>
        find.byKey(Key('public-master-profile-category-$slug'));
    Finder row(String id) => find.byKey(Key('master-service-row-$id'));
    Finder book(String id) => find.byKey(Key('master-service-book-$id'));

    Future<void> tapServicesTab(WidgetTester tester) async {
      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.services.index}'),
        ),
      );
      await tester.pumpAndSettle();
    }

    void surface(WidgetTester tester, {double width = 800}) {
      tester.view.physicalSize = Size(width, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    /// Pumps the screen behind a router whose booking and `/services` routes
    /// are stubs; every `bookingNew` extra lands in [pushed].
    Future<GoRouter> pumpRouted(
      WidgetTester tester, {
      required List<Object?> pushed,
      Master master = _stubMaster,
      bool hideBookCta = false,
      List<Object>? overrides,
    }) async {
      surface(tester);
      final GoRouter router = GoRouter(
        initialLocation: '/masters/$_kMasterId',
        routes: <RouteBase>[
          GoRoute(
            path: '/masters/:masterId',
            builder: (context, state) => PublicMasterProfileScreen(
              masterId: state.pathParameters['masterId']!,
              hideBookCta: hideBookCta,
            ),
          ),
          GoRoute(
            path: RouteNames.bookingNew,
            builder: (_, state) {
              if (!pushed.contains(state.extra)) pushed.add(state.extra);
              return const Scaffold(body: Text('booking-page'));
            },
          ),
          GoRoute(
            path: RouteNames.services,
            builder: (_, _) => const Scaffold(body: Text('services-page')),
          ),
        ],
      );
      await tester.pumpRoutedApp(
        router,
        overrides:
            overrides ?? _overrides((ref) => (master, _multiCategoryServices)),
      );
      await tester.pumpAndSettle();
      await tapServicesTab(tester);
      return router;
    }

    testWidgets('first category open, the other closed', (tester) async {
      await pumpRouted(tester, pushed: <Object?>[]);

      expect(header('MANICURE'), findsOneWidget);
      expect(header('BROWS'), findsOneWidget);
      expect(row('svc-cat-1'), findsOneWidget);
      expect(row('svc-cat-2'), findsOneWidget);
      expect(row('svc-cat-3'), findsNothing);
    });

    testWidgets('services with no category sit under the _none header', (
      tester,
    ) async {
      await pumpRouted(
        tester,
        pushed: <Object?>[],
        overrides: _overrides(
          (ref) => (_stubMaster, _uncategorizedOnlyServices),
        ),
      );
      expect(header('_none'), findsOneWidget);
      expect(row('svc-none-1'), findsOneWidget);
    });

    testWidgets('no active services leaves the tab body blank', (tester) async {
      await pumpRouted(
        tester,
        pushed: <Object?>[],
        overrides: _overrides((ref) => (_stubMaster, const <MasterService>[])),
      );
      final Finder accordion = find.byType(MasterServicesAccordion);
      expect(accordion, findsOneWidget);
      expect(tester.getSize(accordion).height, 0);
    });

    testWidgets('nothing on this tab opens /services (SECURITY GUARD)', (
      tester,
    ) async {
      final List<Object?> pushed = <Object?>[];
      await pumpRouted(tester, pushed: pushed);

      await tester.tap(row('svc-cat-1'));
      await tester.pumpAndSettle();
      await tester.tap(header('MANICURE'));
      await tester.pumpAndSettle();
      await tester.tap(header('MANICURE'));
      await tester.pumpAndSettle();

      expect(find.text('services-page'), findsNothing);
      expect(find.text('booking-page'), findsNothing);
      expect(pushed, isEmpty);
    });

    testWidgets('the SECOND row button pushes its own id and the route '
        'master id', (tester) async {
      final List<Object?> pushed = <Object?>[];
      // A master whose payload id differs from the route id.
      await pumpRouted(
        tester,
        pushed: pushed,
        master: _stubMaster.copyWith(id: 'payload-master-id'),
      );

      await tester.tap(book('svc-cat-2'));
      await tester.pumpAndSettle();

      expect(find.text('booking-page'), findsOneWidget);
      expect(pushed, <Object?>[
        const BookingEntryArgs(
          masterId: _kMasterId,
          preselectedServiceId: 'svc-cat-2',
        ),
      ]);
    });

    testWidgets('two rows tapped in one frame open one flow', (tester) async {
      final List<Object?> pushed = <Object?>[];
      final GoRouter router = await pumpRouted(tester, pushed: pushed);

      await tester.tap(book('svc-cat-1'));
      await tester.tap(book('svc-cat-2'));
      await tester.pumpAndSettle();

      expect(router.routerDelegate.currentConfiguration.matches, hasLength(2));
      expect(pushed, hasLength(1));
    });

    testWidgets('hideBookCta lists the services without buttons', (
      tester,
    ) async {
      await pumpRouted(tester, pushed: <Object?>[], hideBookCta: true);

      expect(row('svc-cat-1'), findsOneWidget);
      expect(book('svc-cat-1'), findsNothing);
      expect(book('svc-cat-2'), findsNothing);
      expect(find.byKey(const Key('public-master-book-cta')), findsNothing);
    });

    for (final MasterType type in MasterType.values) {
      testWidgets('${type.name} shows the row buttons', (tester) async {
        await pumpRouted(
          tester,
          pushed: <Object?>[],
          master: _stubMaster.copyWith(type: type),
        );
        expect(book('svc-cat-1'), findsOneWidget);
        expect(book('svc-cat-2'), findsOneWidget);
      });
    }

    testWidgets('leaving the tab resets to the first category open', (
      tester,
    ) async {
      await pumpRouted(tester, pushed: <Object?>[]);
      await tester.tap(header('BROWS'));
      await tester.pumpAndSettle();
      await tester.tap(header('MANICURE'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.about.index}'),
        ),
      );
      await tester.pumpAndSettle();
      await tapServicesTab(tester);

      expect(row('svc-cat-1'), findsOneWidget);
      expect(row('svc-cat-3'), findsNothing);
    });

    testWidgets('open state is kept across return from booking', (
      tester,
    ) async {
      final GoRouter router = await pumpRouted(tester, pushed: <Object?>[]);
      await tester.tap(header('BROWS'));
      await tester.pumpAndSettle();

      await tester.tap(book('svc-cat-3'));
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();

      expect(row('svc-cat-1'), findsOneWidget);
      expect(row('svc-cat-3'), findsOneWidget);
    });

    testWidgets('open state is kept across pull-to-refresh', (tester) async {
      int loads = 0;
      await pumpRouted(
        tester,
        pushed: <Object?>[],
        overrides: _overrides((ref) {
          loads++;
          return (_stubMaster, List<MasterService>.of(_multiCategoryServices));
        }),
      );
      await tester.tap(header('BROWS'));
      await tester.pumpAndSettle();
      final int before = loads;

      await _pullToRefresh(tester, find.byType(SingleChildScrollView).first);
      await tester.pumpAndSettle();

      expect(loads, greaterThan(before), reason: 'the refresh must have run');
      expect(row('svc-cat-1'), findsOneWidget);
      expect(row('svc-cat-3'), findsOneWidget);
    });

    for (final (double width, double scale) in <(double, double)>[
      (320, 1.0),
      (320, 1.3),
      (360, 1.3),
    ]) {
      testWidgets('D11: whole title at ${width.toInt()} dp / $scale', (
        tester,
      ) async {
        await tester.pumpApp(
          const PublicMasterProfileScreen(masterId: _kMasterId),
          overrides: _overrides((ref) => _stubData),
          width: width,
          textScaleFactor: scale,
        );
        await tester.pumpAndSettle();

        final Finder title = find.text(_l10n.publicMasterProfileTitle);
        final RenderParagraph paragraph = tester.renderObject(title);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicWidth(double.infinity) - 0.01,
          ),
          reason: 'the whole title is laid out, not ellipsized',
        );
        final Rect rect = tester.getRect(title);
        expect(
          rect.left,
          greaterThanOrEqualTo(
            tester.getRect(find.byKey(const Key('public-master-back'))).right,
          ),
        );
        expect(
          rect.right,
          lessThanOrEqualTo(
            tester
                .getRect(find.byKey(PublicMasterProfileScreen.reportKey))
                .left,
          ),
        );
      });
    }

    testWidgets('R2: whole title on an already reported profile at '
        '320 dp / 1.3', (tester) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: <Object>[
          ..._overrides((ref) => _stubData),
          reportedTargetsOverride(<ReportedTarget>{
            (type: ReportTargetType.masterProfile, id: _kMasterId),
          }),
        ],
        width: 320,
        textScaleFactor: 1.3,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(PublicMasterProfileScreen.reportKey), findsNothing);
      final Finder title = find.text(_l10n.publicMasterProfileTitle);
      final RenderParagraph paragraph = tester.renderObject(title);
      expect(
        paragraph.size.width,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicWidth(double.infinity) - 0.01,
        ),
      );
      final Rect rect = tester.getRect(title);
      final Rect back = tester.getRect(
        find.byKey(const Key('public-master-back')),
      );
      final Rect heart = tester.getRect(
        find.byKey(const Key('public-master-favorite-toggle')),
      );
      expect(rect.left, greaterThanOrEqualTo(back.right));
      expect(rect.right, lessThanOrEqualTo(heart.left));
    });

    testWidgets('D11: the shelf label keeps 16 dp from the button edges at '
        '320 dp / 1.3', (tester) async {
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
        width: 320,
        textScaleFactor: 1.3,
      );
      await tester.pumpAndSettle();

      final Finder cta = find.byKey(const Key('public-master-book-cta'));
      final Rect button = tester.getRect(cta);
      final Rect icon = tester.getRect(
        find.descendant(of: cta, matching: find.byIcon(Icons.add_rounded)),
      );
      final Rect label = tester.getRect(
        find.descendant(
          of: cta,
          matching: find.text(_l10n.publicMasterBookingCta),
        ),
      );
      expect(icon.left - button.left, greaterThanOrEqualTo(16 - 0.01));
      expect(button.right - label.right, greaterThanOrEqualTo(16 - 0.01));
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 351 — About tab empty state. Client is always read-only on this
  // screen — an empty bio shows the muted placeholder, never the master's own
  // `AddLink`.
  // ──────────────────────────────────────────────────────────────────────────
  group('About tab bio has no duplicate heading', () {
    testWidgets('with a bio, the tab panel shows the bio and no inner '
        '«Про себе» section heading (the tab label is the only one)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => _stubData),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(PublicMasterProfileScreen)),
      );
      final Finder aboutTab = find.byKey(
        const Key('public-master-profile-about-tab'),
      );
      expect(aboutTab, findsOneWidget);
      // The bio itself renders inside the tab panel.
      expect(
        find.descendant(of: aboutTab, matching: find.text(_stubMaster.bio!)),
        findsOneWidget,
      );
      // No inner heading repeating the tab label inside the panel.
      expect(
        find.descendant(
          of: aboutTab,
          matching: find.text(l10n.publicMasterTabAbout),
        ),
        findsNothing,
      );
      // The tab label itself is still there, exactly once on screen.
      expect(find.text(l10n.publicMasterTabAbout), findsOneWidget);
      expect(
        find.byKey(const Key('public-master-profile-about-empty')),
        findsNothing,
      );
    });
  });

  group('About tab empty state (Phase 351)', () {
    testWidgets('empty bio shows the muted publicMasterAboutEmpty text', (
      tester,
    ) async {
      final Master noBioMaster = _stubMaster.copyWith(bio: null);
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (noBioMaster, _stubServices)),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(PublicMasterProfileScreen)),
      );
      expect(
        find.byKey(const Key('public-master-profile-about-empty')),
        findsOneWidget,
      );
      expect(find.text(l10n.publicMasterAboutEmpty), findsOneWidget);
      // Never the master's own «Додати опис» affordance on THIS screen.
      expect(find.byType(AddLink), findsNothing);
    });
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 358 (was Phase 351) — booking shelf presence is NOT gated by master
  // type; it shows on EVERY tab for EVERY resolved master. Phase 351 had
  // narrowed this to INDEPENDENT_MASTER only, unasked — a regression the user
  // reported ("why u remove the button to book directly from salon master
  // profile? add it pls") and Phase 358 reverted.
  // ──────────────────────────────────────────────────────────────────────────
  group('booking shelf tab gating (Phase 358)', () {
    Future<void> pumpFor(WidgetTester tester, MasterType type) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final Master master = _stubMaster.copyWith(type: type);
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: _overrides((ref) => (master, _stubServices)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('independent master — shelf present on all 4 tabs', (
      tester,
    ) async {
      await pumpFor(tester, MasterType.independentMaster);

      for (final int i in MasterProfileTab.values.map((t) => t.index)) {
        await tester.tap(find.byKey(Key('public-master-profile-tab-$i')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('public-master-book-cta')),
          findsOneWidget,
          reason: 'tab $i must still show the booking shelf',
        );
      }
    });

    testWidgets('salon master — shelf present on all 4 tabs', (tester) async {
      await pumpFor(tester, MasterType.salonMaster);

      for (final int i in MasterProfileTab.values.map((t) => t.index)) {
        await tester.tap(find.byKey(Key('public-master-profile-tab-$i')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('public-master-book-cta')),
          findsOneWidget,
          reason:
              'tab $i must show the booking shelf for a salon master too '
              '(Phase 358)',
        );
      }
    });

    testWidgets('salonOwner — shelf present on all 4 tabs', (tester) async {
      await pumpFor(tester, MasterType.salonOwner);

      for (final int i in MasterProfileTab.values.map((t) => t.index)) {
        await tester.tap(find.byKey(Key('public-master-profile-tab-$i')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('public-master-book-cta')),
          findsOneWidget,
          reason:
              'tab $i must show the booking shelf for a salon owner too '
              '(Phase 358)',
        );
      }
    });

    testWidgets(
      'salon master — shelf present AND Instagram still hidden, portfolio shown (613), '
      'on the SAME resolved profile (Phase 358 must not have widened the '
      'independent-only gates it left alone)',
      (tester) async {
        await pumpFor(tester, MasterType.salonMaster);
        // The default tab is where Instagram would render if the
        // independent-only gate had regressed.

        expect(
          find.byKey(const Key('public-master-book-cta')),
          findsOneWidget,
          reason: 'the Phase 358 fix — shelf present for a salon master',
        );
        expect(
          find.byKey(const Key('public-master-contact-instagram')),
          findsNothing,
          reason:
              'Instagram stays independent-only — Phase 358 must not have '
              'touched this pre-existing gate',
        );
        await _openPortfolio(tester);
        expect(
          find.byKey(const Key('public-master-profile-portfolio')),
          findsOneWidget,
          reason: 'phase 613 (MED-10): the portfolio shows for a salon master',
        );
      },
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Phase 358 — the CTA opens the real booking flow for a SALON master too,
  // carrying the correct masterId. `RouteNames.bookingNew` never branches on
  // `MasterType` (Phase 350 D4): services load via the public, type-agnostic
  // `GET /masters/{id}/services`, and `CreateAppointmentRequest` needs only
  // `masterId` + `masterServiceIds`.
  // ──────────────────────────────────────────────────────────────────────────
  group('booking navigation — salon master (Phase 358)', () {
    testWidgets(
      'tapping «Записатись» on a salon master profile pushes bookingNew '
      'with THAT master id',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Object? capturedExtra;
        final Master salonMaster = _stubMaster.copyWith(
          type: MasterType.salonMaster,
        );
        final router = GoRouter(
          initialLocation: '/masters/$_kMasterId',
          routes: <RouteBase>[
            GoRoute(
              path: '/masters/:masterId',
              builder: (context, state) => PublicMasterProfileScreen(
                masterId: state.pathParameters['masterId']!,
              ),
            ),
            GoRoute(
              path: RouteNames.bookingNew,
              builder: (_, state) {
                capturedExtra = state.extra;
                return const Scaffold(body: Text('booking-stub'));
              },
            ),
          ],
        );

        await tester.pumpRoutedApp(
          router,
          overrides: _overrides((ref) => (salonMaster, _stubServices)),
        );
        await tester.pumpAndSettle();

        final cta = find.byKey(const Key('public-master-book-cta'));
        expect(cta, findsOneWidget);

        await tester.tap(cta);
        await tester.pumpAndSettle();

        expect(find.text('booking-stub'), findsOneWidget);
        expect(
          capturedExtra,
          _kMasterId,
          reason:
              'the salon master booking CTA must carry the SAME masterId '
              'as the profile being viewed, as a bare String — the '
              'existing ServiceSelectorSheet(masterId:) contract, no '
              'salonId needed (Phase 350 D4).',
        );
      },
    );
  });

  // -------------------------------------------------------------------------
  // Phase 425 D1 — «⋯» report entry in the top bar
  // -------------------------------------------------------------------------

  group('phase 425 — profile «⋯» report', () {
    Future<void> pumpLoaded(WidgetTester tester, {UserRole? role}) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: <Object>[
          ..._overrides((ref) => _stubData),
          // The viewer's role only matters through `isClientProvider`.
          if (role != null)
            isClientProvider.overrideWith((ref) => role == UserRole.client),
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('client: «⋯» sits far right with the heart to its left', (
      tester,
    ) async {
      await pumpLoaded(tester);
      final Finder more = find.byKey(PublicMasterProfileScreen.reportKey);
      final Finder heart = find.byKey(
        const Key('public-master-favorite-toggle'),
      );
      expect(more, findsOne);
      expect(heart, findsOne);
      expect(tester.getCenter(heart).dx, lessThan(tester.getCenter(more).dx));
      expect(
        tester.getTopRight(more).dx,
        greaterThan(tester.getTopRight(heart).dx),
      );
    });

    testWidgets('client: «⋯» opens the report sheet DIRECTLY for the '
        'MASTER_PROFILE (no actions sheet, no block)', (tester) async {
      await pumpLoaded(tester);
      await tester.tap(find.byKey(PublicMasterProfileScreen.reportKey));
      await tester.pumpAndSettle();

      final ReportSheet sheet = tester.widget(find.byType(ReportSheet));
      expect(sheet.targetType, ReportTargetType.masterProfile);
      expect(sheet.targetId, _kMasterId);
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(ReportSheet)),
      );
      expect(sheet.subject, l10n.reportSubjectProfile('Олена Ковальчук'));
      expect(find.byType(ClientActionsSheet), findsNothing);
    });

    testWidgets('phase 428 — a profile the client ALREADY reported has no '
        '«⋯»; the heart stays', (tester) async {
      // RED WHEN the screen stops checking the reported set.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: <Object>[
          ..._overrides((ref) => _stubData),
          reportedTargetsOverride(<ReportedTarget>{
            (type: ReportTargetType.masterProfile, id: _kMasterId),
          }),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byKey(PublicMasterProfileScreen.reportKey), findsNothing);
      expect(find.byKey(const Key('public-master-favorite-toggle')), findsOne);
    });

    testWidgets('a non-client session (own profile) gets no «⋯», '
        'heart unchanged', (tester) async {
      await pumpLoaded(tester, role: UserRole.independentMaster);
      expect(find.byKey(PublicMasterProfileScreen.reportKey), findsNothing);
      expect(find.byKey(const Key('public-master-favorite-toggle')), findsOne);
    });
  });

  // isFavorite (backend 6d1fcbc9) — the profile seeds the heart from
  // `MasterDetailResponse.isFavorite` once the master has loaded.
  group('server isFavorite seeds the heart', () {
    testWidgets('isFavorite: true → filled heart; one tap sends a DELETE', (
      tester,
    ) async {
      // RED WHEN the screen stops passing `initialIsFavorite` from the loaded
      // master: the heart reads empty and the tap POSTs an ADD.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final FakeFavoriteRepository repo = FakeFavoriteRepository();
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: <Object>[
          ..._overrides(
            (ref) => (_stubMaster.copyWith(isFavorite: true), _stubServices),
          ),
          favoriteRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.pumpAndSettle();

      final Finder heart = find.byKey(
        const Key('public-master-favorite-toggle'),
      );
      expect(
        find.descendant(
          of: heart,
          matching: find.byIcon(Icons.favorite_rounded),
        ),
        findsOneWidget,
      );

      await tester.tap(heart);
      await tester.pumpAndSettle();

      expect(repo.addCalls, isEmpty);
      expect(repo.removeCalls, hasLength(1));
      expect(repo.removeCalls.single.id, _kMasterId);
    });
  });

  // Pull-to-refresh — a moderated review/photo must not stay on screen until
  // restart: pulling down reloads the profile and every section it shows.
  group('pull-to-refresh', () {
    testWidgets('pulling down refetches the profile, the portfolio, the review '
        'summary and the loaded reviews', (tester) async {
      // RED WHEN `onRefresh: _refreshAll` is dropped (no pull at all) or a
      // section is left out of `_refreshAll`.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int profileCalls = 0;
      int summaryCalls = 0;
      int reviewsCalls = 0;
      final FakeMediaUploadRepository media = FakeMediaUploadRepository(
        masterPortfolio: _kPortfolio,
      );
      await tester.pumpApp(
        const PublicMasterProfileScreen(masterId: _kMasterId),
        overrides: <Object>[
          ..._overrides((ref) {
            profileCalls++;
            return _stubData;
          }, media: media),
          masterReviewSummaryProvider(_kMasterId).overrideWith((ref) async {
            summaryCalls++;
            return const MasterReviewSummary(
              avgRating: 4.8,
              reviewCount: 1,
              distribution: <int>[0, 0, 0, 0, 1],
            );
          }),
          masterReviewsProvider(
            _kMasterId,
            MasterReviewSort.newest,
          ).overrideWith((ref) async {
            reviewsCalls++;
            return const <MasterReviewItem>[];
          }),
        ],
      );
      await tester.pumpAndSettle();
      await _openPortfolio(tester);
      final int profileBefore = profileCalls;
      final int portfolioBefore = media.masterPortfolioReads.length;
      expect(profileBefore, greaterThan(0));
      expect(portfolioBefore, greaterThan(0));

      // Pull on «Про себе»: profile + portfolio.
      await _pullToRefresh(
        tester,
        find.byKey(const Key('public-master-profile-name')),
      );
      await tester.pumpAndSettle();
      expect(
        profileCalls,
        greaterThan(profileBefore),
        reason: 'the profile was not refetched',
      );
      expect(
        media.masterPortfolioReads.length,
        greaterThan(portfolioBefore),
        reason: 'the portfolio was not refetched',
      );

      // Pull on «Відгуки»: summary + the loaded review list.
      await tester.tap(
        find.byKey(
          Key('public-master-profile-tab-${MasterProfileTab.reviews.index}'),
        ),
      );
      await tester.pumpAndSettle();
      final int profileMid = profileCalls;
      final int summaryBefore = summaryCalls;
      final int reviewsBefore = reviewsCalls;
      expect(reviewsBefore, greaterThan(0));
      await _pullToRefresh(tester, find.byType(MasterReviewsBody));
      await tester.pumpAndSettle();
      expect(profileCalls, greaterThan(profileMid));
      expect(
        summaryCalls,
        greaterThan(summaryBefore),
        reason: 'summary not refetched',
      );
      expect(
        reviewsCalls,
        greaterThan(reviewsBefore),
        reason: 'reviews not refetched',
      );
    });
  });

  // Audit cycle 1 (heart priming) — a refresh that brings `isFavorite: false`
  // EMPTIES a heart that an earlier load filled (unfavourited elsewhere).
  testWidgets('a pull whose profile now says isFavorite: false empties the '
      'heart', (tester) async {
    // RED WHEN the heart only ever ADDS (primeIfAbsent) or does not re-sync
    // when the refreshed profile's flag changes.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool serverFavorite = true;
    await tester.pumpApp(
      const PublicMasterProfileScreen(masterId: _kMasterId),
      overrides: <Object>[
        ..._overrides(
          (ref) =>
              (_stubMaster.copyWith(isFavorite: serverFavorite), _stubServices),
        ),
        favoriteRepositoryProvider.overrideWithValue(FakeFavoriteRepository()),
      ],
    );
    await tester.pumpAndSettle();
    final Finder heart = find.byKey(const Key('public-master-favorite-toggle'));
    expect(
      find.descendant(of: heart, matching: find.byIcon(Icons.favorite_rounded)),
      findsOneWidget,
    );

    serverFavorite = false; // unfavourited on another device
    await _pullToRefresh(
      tester,
      find.byKey(const Key('public-master-profile-name')),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: heart,
        matching: find.byIcon(Icons.favorite_border_rounded),
      ),
      findsOneWidget,
    );
  });

  // M684 (C5).
  group('lone page back (M684)', () {
    lonePageBackCases(
      backKey: const Key('public-master-back'),
      fallback: RouteNames.clientHome,
      pump: (tester, lone) async {
        final GoRouter router = backRouter(
          location: '/masters/$_kMasterId',
          path: '/masters/:masterId',
          lone: lone,
          fallbacks: <String>[RouteNames.clientHome],
          builder: (_, _) =>
              const PublicMasterProfileScreen(masterId: _kMasterId),
        );
        await tester.pumpWithRouter(
          router,
          push: lone ? null : '/masters/$_kMasterId',
          overrides: _overrides((ref) => _stubData),
        );
        return router;
      },
    );
  });
}

/// First portfolio read fails with a transient [NetworkFailure] (so the
/// production retry policy schedules one retry); the retry hangs on
/// [secondAttempt] until the test completes it.
class _RetryingMediaRepository extends FakeMediaUploadRepository {
  _RetryingMediaRepository()
    : super(masterPortfolioError: const NetworkFailure());

  /// Set by the test once the initial reads have failed: the NEXT read (the
  /// retry) hangs on [secondAttempt] instead of failing.
  bool hangFromNow = false;

  final Completer<List<PortfolioPhoto>> secondAttempt =
      Completer<List<PortfolioPhoto>>();

  @override
  Future<List<PortfolioPhoto>> getMasterPortfolio(String masterId) {
    if (!hangFromNow) return super.getMasterPortfolio(masterId);
    masterPortfolioReads.add(masterId);
    return secondAttempt.future;
  }
}
