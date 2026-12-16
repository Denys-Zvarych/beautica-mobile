// Phase 4.2 — Widget tests for MasterProfileScreen.
//
// Covers all four AsyncValue states:
//   1. Loading  — [_ProfileSkeleton] tree rendered; [SkeletonBlock] visible.
//   2. Data     — master name and bio shown; rating + reviews stat keys present.
//   3. Error    — [ErrorState] widget rendered.
//   4. Retry (standalone) — tapping the retry button calls onRetry callback.
//   5. Retry (screen)     — tapping retry in [MasterProfileScreen] causes the
//                            provider to be invalidated and content reloads.
//   6. Empty bio — bio section key absent from tree when bio is null.
//
// Strategy:
//   • Override [masterProfileProvider] with a stub [MasterProfile] notifier
//     whose [build()] writes the desired [AsyncValue] to state immediately.
//   • Override [authProvider] with a stub that always returns [Authenticated].
//   • Override [masterRepositoryProvider] with a mocktail mock.
//   • Use [pumpApp] from `test/helpers/pump_app.dart` for l10n + Riverpod.

// Phase 4.2 — Widget tests for MasterProfileScreen.
//
// Covers all four AsyncValue states:
//   1. Loading  — [_ProfileSkeleton] tree rendered; [SkeletonBlock] visible.
//   2. Data     — master name and bio shown; rating + reviews stat keys present.
//   3. Error    — [ErrorState] widget rendered.
//   4. Retry (standalone) — tapping the retry button calls onRetry callback.
//   5. Retry (screen)     — tapping retry in [MasterProfileScreen] causes the
//                            provider to be invalidated and content reloads.
//   6. Empty bio — bio section key absent from tree when bio is null.
//   7. Contacts section — ContactTile keys present in the loaded data state.
//   8. Bottom nav bar — VelvetBottomNavBar rendered in the data state.
//
// Strategy:
//   • Override [masterProfileProvider] with a stub [MasterProfile] notifier
//     whose [build()] writes the desired [AsyncValue] to state immediately.
//   • Override [authProvider] with a stub that always returns [Authenticated].
//   • Override [masterRepositoryProvider] with a mocktail mock.
//   • Use [pumpApp] from `test/helpers/pump_app.dart` for l10n + Riverpod.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/master/data/setup_hub_hidden_store.dart';
import 'package:beautica_mobile/features/master/domain/setup_hub.dart';
import 'package:beautica_mobile/features/master/presentation/setup/setup_hub_provider.dart';
import 'package:beautica_mobile/features/master/presentation/setup/widgets/setup_hub_home_slot.dart';
import 'package:beautica_mobile/features/master/presentation/setup/widgets/setup_hub_compact_card.dart';
import 'package:beautica_mobile/features/schedule/application/own_schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/icons/app_icon.dart';
import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/notifications/presentation/unread_notifications_notifier.dart';
import 'package:beautica_mobile/shared/widgets/notification_bell_button.dart';
import '../../../helpers/setup_hub_overrides.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/application/master_review_summary_notifier.dart';
import 'package:beautica_mobile/features/master/application/master_reviews_notifier.dart';
import 'package:beautica_mobile/features/master/data/master_repository.dart';
import 'package:beautica_mobile/core/storage/storage_keys.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_review.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_address_block.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_reviews_body.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_avatar.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/service_category_cards.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/services_stat_tile.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:go_router/go_router.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/shared/widgets/skeleton_shimmer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../../core/media/pick/scripted_pick_gateway.dart';
import '../../../helpers/fakes/fake_diagnostics_store.dart';
import '../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../helpers/fakes/scripted_portfolio_media.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';

import '../../../helpers/avatar_badge_geometry.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/scratch_dir.dart';
import '../../../helpers/velvet_snack_matchers.dart';

// ---------------------------------------------------------------------------
// Finders
// ---------------------------------------------------------------------------

/// Locale/asset-invariant finder for the location-line pin, now rendered as an
/// [AppIcon] SVG (`BeauticaAssetIcons.locationMarker`) rather than a Material
/// `Icons.location_on_outlined`.
final Finder _locationIcon = find.byWidgetPredicate(
  (w) => w is AppIcon && w.asset == BeauticaAssetIcons.locationMarker,
);

/// Phase 363 — a global unread count of two, so the header bell shows its dot.
class _TwoUnread extends UnreadNotifications {
  @override
  FutureOr<int> build() => 2;
}

// ---------------------------------------------------------------------------
// Style matchers
// ---------------------------------------------------------------------------

/// Asserts [text] carries the address style [MasterAddressBlock] actually
/// renders: `VelvetText.feedbackMutedXs` MERGED over the ambient
/// `DefaultTextStyle` (the `Material` above installs `theme.textTheme
/// .bodyMedium`, which contributes `letterSpacing` among other things).
///
/// These assertions used to pin the RAW `VelvetText.feedbackMutedXs`. That was
/// never what the pixels used — a `Text` with an `inherit: true` style always
/// renders `DefaultTextStyle.of(context).style.merge(style)` — and pinning the
/// raw static is precisely what let the block MEASURE one style while
/// RENDERING another, collapsing addresses that then got ellipsized (Phase 224
/// mobile-perf MEDIUM). The block now resolves the merge once and hands the
/// same `TextStyle` to both the measurement and every `Text`, so the
/// expectation here is the merged style — with the `VelvetText` identity
/// (size / weight / colour) asserted explicitly so a regression that dropped
/// the brand style entirely could not pass by merging into whatever ambient
/// default happened to be installed.
///
/// The merge-agreement contract itself is covered at the widget tier in
/// `widgets/master_address_block_test.dart`, against the real
/// `RenderParagraph`.
void _expectEffectiveAddressStyle(WidgetTester tester, Text text) {
  final TextStyle ambient = DefaultTextStyle.of(
    tester.element(find.byType(MasterAddressBlock)),
  ).style;
  expect(text.style, ambient.merge(VelvetText.feedbackMutedXs));
  expect(text.style?.fontSize, VelvetText.feedbackMutedXs.fontSize);
  expect(text.style?.fontWeight, VelvetText.feedbackMutedXs.fontWeight);
  expect(text.style?.color, VelvetText.feedbackMutedXs.color);
}

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class _MockMasterRepository extends Mock implements MasterRepository {}

class _MockServiceRepository extends Mock implements ServiceRepository {}

/// Mock [UrlLauncherPlatform] for the Instagram-launch tests.
///
/// `url_launcher` 6.3.x routes every `launchUrl(uri, mode: ...)` call through
/// `UrlLauncherPlatform.instance.launchUrl(String url, LaunchOptions options)`.
/// We swap the platform instance for this mocktail double so no real intent /
/// browser is ever fired, and so we can assert the exact URL string that the
/// screen handed to the launcher (proving the canonicalization gate ran).
///
/// `MockPlatformInterfaceMixin` lets `UrlLauncherPlatform.instance =` accept a
/// mock without throwing the `PlatformInterface.verify` token assertion.
class _MockUrlLauncher extends Mock
    with MockPlatformInterfaceMixin
    implements UrlLauncherPlatform {}

// ---------------------------------------------------------------------------
// Stub data
// ---------------------------------------------------------------------------

const _stubUser = User(
  id: 'user-1',
  email: 'test@beautica.ua',
  role: UserRole.independentMaster,
  firstName: 'Тест',
  lastName: 'Майстер',
);

const _stubMaster = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: 'Київ',
  bio: 'Досвідчений майстер манікюру.',
  avgRating: 4.8,
  reviewCount: 42,
  type: MasterType.independentMaster,
);

const _stubMasterNoBio = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// City-only — no street, no buildingNo, no locationNote.
/// Expected locationLine: "Київ".
const _stubMasterCityOnly = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: 'Київ',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// Street + city, no buildingNo, no locationNote.
///
/// Phase 224: SHORT enough that "Київ, вул. Хрещатик" fits on one line at the
/// default 800dp test surface — takes the COLLAPSED path
/// (`master-profile-address-combined-text`).
const _stubMasterStreetAndCity = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: 'Київ',
  street: 'вул. Хрещатик',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// Street + buildingNo + city + locationNote — full address.
///
/// Phase 224: "Київ, вул. Хрещатик, 22" fits on one line at the default 800dp
/// test surface — takes the COLLAPSED path.
/// Expected note row: "кв. 3, 2 поверх".
const _stubMasterFullAddress = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: 'Київ',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  locationNote: 'кв. 3, 2 поверх',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// Phase 224 — a city + street + building combination whose COLLAPSED form
/// («Кам'янець-Подільський, вул. Академіка Володимира Філатова, 145-Б») cannot
/// fit on one line in the identity card's right-hand column at a narrow-phone
/// width, so the block must fall back to the Phase 220 two-row split.
///
/// This fixture is the split path's only guard: without it every remaining
/// two-field fixture takes the collapsed path and a regression that made the
/// collapse unconditional would go unnoticed.
const _stubMasterLongAddress = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: "Кам'янець-Подільський",
  street: 'вул. Академіка Володимира Філатова',
  buildingNo: '145-Б',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// Street only, no city, no buildingNo — Phase 220 (C) promotion case: with
/// no locality, the street line is promoted to the primary (icon-bearing)
/// row and keyed `master-profile-address-text`, matching the promotion rule
/// in `result_address_block.dart`.
const _stubMasterStreetOnly = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  street: 'вул. Хрещатик',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// No city, no street — location row must be hidden entirely.
const _stubMasterNoLocation = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

// ---------------------------------------------------------------------------
// mobile-qa gap-fill (Phase 219/220 QA audit) — three edge-matrix combos the
// widget tier never exercised: city+buildingNo with NO street, street+
// buildingNo with NO city (promotion WITH a building number), and buildingNo
// ALONE. The pure-function matrix lives in
// `test/shared/formatters/address_lines_test.dart`;
// these three pin the same combos through the REAL production Row/Text tree.
// ---------------------------------------------------------------------------

/// City + buildingNo, NO street — the building number must be dropped
/// entirely (never leaked beside the city with a dangling comma).
/// Expected: locality line "Київ" only; no address-text line at all.
const _stubMasterCityAndBuildingNoStreet = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: 'Київ',
  buildingNo: '22',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// Street + buildingNo, NO city — promotion path WITH a building number
/// attached. Expected: no locality line; the promoted address line reads
/// "вул. Хрещатик, 22".
const _stubMasterStreetAndBuildingNoCity = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// buildingNo ALONE — no city, no street. The whole location row (icon +
/// both lines) must be hidden; a building number must never render on its
/// own.
const _stubMasterBuildingNoOnly = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  buildingNo: '22',
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

/// A ~400-character [locationNote] — a realistic long entrance-instructions
/// note within the backend's `@Size(max = 1000)` bound. Phase 219 reproduction
/// fixture: proves the `maxLines: null` + `overflow: ellipsis` combination
/// collapses the note instead of wrapping it across its available width.
const String _kLongLocationNote =
    'Вхід у двір з боку вулиці Хрещатик, повз кав\'ярню на розі — не '
    'плутайте з сусіднім під\'їздом, там кодовий замок не працює. Тримайтеся '
    'правої стіни, минаєте дитячий майданчик, підіймаєтесь трьома сходинками '
    'до скляних дверей із синьою наклейкою. Домофон код 45В, дзвоніть двічі '
    'коротко. Якщо домофон не відповідає — телефонуйте адміністратору, номер '
    'вказано на вивісці біля дверей. Кабінет на другому поверсі, одразу '
    'ліворуч від сходів, третій номер за рахунком.';

const _stubMasterLongNote = Master(
  id: 'user-1',
  firstName: 'Тест',
  lastName: 'Майстер',
  city: 'Київ',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  locationNote: _kLongLocationNote,
  avgRating: 4.5,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

// ---------------------------------------------------------------------------
// Stub notifiers
// ---------------------------------------------------------------------------

/// Stub [MasterProfile] notifier — resolves immediately to [_target].
///
/// For the loading-state test, [_target] is [AsyncLoading]; [build()] returns
/// a never-completing [Future] so the test can inspect the loading frame.
/// For data / error states, [build()] posts the state via [Future.microtask]
/// before returning, so a single [pumpAndSettle] transitions past loading.
class _StubMasterProfileNotifier extends MasterProfile {
  _StubMasterProfileNotifier(this._target);

  final AsyncValue<Master> _target;

  @override
  Future<Master> build() {
    if (!_target.isLoading) {
      // Post the desired state asynchronously so the screen sees a single
      // loading frame followed by the target state on the next microtask.
      Future<void>.microtask(() => state = _target);
    }
    // Return a Completer that never completes — the state is managed above.
    return Completer<Master>().future;
  }
}

/// Stub [AuthNotifier] — always returns [Authenticated] without touching
/// SecureStorage or the network.
class _StubAuthNotifier extends AuthNotifier {
  _StubAuthNotifier(this._user);

  final User _user;

  @override
  Future<AuthSession> build() async =>
      AuthSession.authenticated(user: _user, accessToken: 'test-token');
}

// ---------------------------------------------------------------------------
// Helper: build override list
// ---------------------------------------------------------------------------

List<Object> _buildOverrides({
  required AsyncValue<Master> masterState,
  required _MockMasterRepository repo,
  required _MockServiceRepository serviceRepo,
  List<ServiceCategoryOption> categories = const <ServiceCategoryOption>[],
  FakeMediaUploadRepository? media,
  // Phase 665 — the setup card's hub + hidden-flag overrides. Default: the hub
  // never settles (loading → NO card), so every pre-existing test stays free of
  // the real schedule / catalogue / portfolio reads behind `setupHubProvider`.
  List<Object>? hubOverrides,
}) {
  return <Object>[
    ...(hubOverrides ?? pendingSetupHubOverrides()),
    // The master nav's setup-hint dots (2026-10-30) are covered by
    // `velvet_bottom_nav_bar_setup_hints_test.dart`; pinned off here so this
    // screen suite never reaches the real schedule/catalogue APIs through them.
    masterNavSetupHintsProvider.overrideWithValue(BookingLinkSetupHints.none),
    // Phase 404 — the «Про майстра» tab reads the master's own portfolio.
    mediaUploadRepositoryProvider.overrideWithValue(
      media ?? FakeMediaUploadRepository(),
    ),
    authProvider.overrideWith(() => _StubAuthNotifier(_stubUser)),
    masterProfileProvider.overrideWith(
      () => _StubMasterProfileNotifier(masterState),
    ),
    masterRepositoryProvider.overrideWithValue(repo),
    serviceRepositoryProvider.overrideWithValue(serviceRepo),
    // The profile's services section watches approvedCategoriesProvider (which
    // now sources categories straight from categoryRequestApiProvider, not the
    // repository). Override it directly so the section resolves with no pending
    // Timer / real API hit.
    approvedCategoriesProvider.overrideWith((ref) async => categories),
  ];
}

// ---------------------------------------------------------------------------
// Phase 665 — setup-card helpers
// ---------------------------------------------------------------------------

FakeDiagnosticsStore _hiddenKv({required bool hidden}) {
  final FakeDiagnosticsStore kv = FakeDiagnosticsStore();
  if (hidden) {
    kv.values[StorageKeys.setupHubHidden] = '{"user-1":{"hidden":true}}';
  }
  return kv;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late _MockMasterRepository repo;
  late _MockServiceRepository mockServiceRepo;

  setUp(() {
    repo = _MockMasterRepository();
    mockServiceRepo = _MockServiceRepository();
    // Default stub: services list returns empty list so MasterProfileScreen's
    // servicesListProvider Consumer widget resolves without hanging.
    when(
      () => mockServiceRepo.listMyServices(),
    ).thenAnswer((_) async => const <MasterService>[]);
    registerFallbackValue('');
  });

  // ── 1. Loading state ─────────────────────────────────────────────────────

  group('loading state', () {
    testWidgets('shows SkeletonBlock widgets while AsyncLoading', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncLoading<Master>(),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      // First frame is AsyncLoading — skeleton should be present.
      expect(find.byType(SkeletonBlock), findsWidgets);
      expect(find.byKey(const Key('master-profile-name')), findsNothing);
    });
  });

  // ── 2. Data state ────────────────────────────────────────────────────────

  group('data state', () {
    testWidgets('renders master name and bio', (tester) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-profile-name')), findsOneWidget);
      expect(find.text('Тест Майстер'), findsOneWidget);
      expect(find.byKey(const Key('master-profile-bio')), findsOneWidget);
      expect(find.text(_stubMaster.bio!), findsOneWidget);
    });

    // Phase 404 (9.9) — the own rail now renders the master's REAL portfolio
    // (`PortfolioOwner.masterSelf(master.id)`), and D4 removed the no-op
    // «Всі фото» stub.
    group('portfolio rail (phase 404)', () {
      const List<PortfolioPhoto> photos = <PortfolioPhoto>[
        PortfolioPhoto(id: 'p1', url: 'https://media.test/1.webp'),
        PortfolioPhoto(id: 'p2', url: 'https://media.test/2.webp'),
        PortfolioPhoto(id: 'p3', url: 'https://media.test/3.webp'),
      ];

      testWidgets('with photos: one real tile per photo, in order, read for '
          'the own master id; no «Всі фото» link (D4)', (tester) async {
        final FakeMediaUploadRepository media = FakeMediaUploadRepository(
          masterPortfolio: photos,
        );
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            media: media,
          ),
        );
        await tester.pumpAndSettle();

        // Read for the OWN id only (the auth stub settling may re-key the
        // read once — every read is still this master's id).
        expect(media.masterPortfolioReads, isNotEmpty);
        expect(media.masterPortfolioReads, everyElement(_stubMaster.id));
        expect(find.byType(PortfolioRail), findsOneWidget);
        final List<PortfolioTile> tiles = tester
            .widgetList<PortfolioTile>(
              find.byType(PortfolioTile, skipOffstage: false),
            )
            .toList();
        // Phase 591 — a lazy row of 3 squares per screen: tiles in the cache
        // extent are built (possibly off-screen), the rest are one swipe away.
        expect(
          tiles.map((PortfolioTile t) => t.imageUrl),
          photos.map((PortfolioPhoto p) => p.url),
        );
        for (final PortfolioPhoto p in photos) {
          expect(
            find.byKey(Key('portfolio-photo-${p.id}'), skipOffstage: false),
            findsOneWidget,
          );
        }
      });

      testWidgets('empty: label + «Додайте перші фото робіт», no tiles (D3)', (
        tester,
      ) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('portfolio-rail-empty')), findsOneWidget);
        expect(find.byType(PortfolioTile), findsNothing);
      });

      // Phase 407 (9.12) — the EDITOR rail opens the viewer on a photo body
      // tap; the delete badge stays the only delete affordance.
      testWidgets('tapping a photo opens the full-screen viewer at that '
          'photo; the delete badge opens the delete dialog, not the viewer', (
        tester,
      ) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            media: FakeMediaUploadRepository(masterPortfolio: photos),
          ),
        );
        await tester.pumpAndSettle();
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(MasterProfileScreen)),
        );

        await tester.ensureVisible(find.byKey(const Key('portfolio-photo-p1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('portfolio-photo-delete-p1')));
        await tester.pumpAndSettle();
        expect(find.byType(PortfolioPhotoViewer), findsNothing);
        expect(find.text(l10n.portfolioDeleteDialogTitle), findsOneWidget);
        await tester.tap(find.byKey(const Key('portfolio-delete-dismiss')));
        await tester.pumpAndSettle();

        await tester.tapAt(
          tester.getBottomLeft(find.byKey(const Key('portfolio-photo-p2'))) +
              const Offset(12, -12),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
        expect(
          find.text(l10n.portfolioViewerCounter(2, photos.length)),
          findsOneWidget,
        );
        await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
        await tester.pumpAndSettle();
        expect(find.byType(PortfolioPhotoViewer), findsNothing);
      });

      testWidgets('read failure: inline retry line; tapping it re-reads', (
        tester,
      ) async {
        final FakeMediaUploadRepository media = FakeMediaUploadRepository(
          masterPortfolioError: const NetworkFailure(),
        );
        await tester.pumpApp(
          const MasterProfileScreen(),
          retry: (_, _) => null,
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            media: media,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('portfolio-rail-error')), findsOneWidget);
        expect(find.byType(PortfolioTile), findsNothing);

        final int readsBeforeRetry = media.masterPortfolioReads.length;
        media
          ..masterPortfolioError = null
          ..masterPortfolio = photos;
        await tester.ensureVisible(
          find.byKey(const Key('portfolio-rail-retry')),
        );
        await tester.tap(find.byKey(const Key('portfolio-rail-retry')));
        await tester.pumpAndSettle();

        expect(
          media.masterPortfolioReads.length,
          greaterThan(readsBeforeRetry),
        );
        expect(
          find.byType(PortfolioTile, skipOffstage: false),
          findsNWidgets(3),
        );
      });

      testWidgets('loading: the existing placeholder tiles', (tester) async {
        final Completer<void> never = Completer<void>();
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            media: _HangingMedia(never.future),
          ),
        );
        await tester.pump();

        // Lazy row: the 6 placeholders are the list's items.
        expect(
          tester
              .widget<ListView>(
                find.descendant(
                  of: find.byType(PortfolioRail),
                  matching: find.byType(ListView),
                ),
              )
              .childrenDelegate
              .estimatedChildCount,
          6 * 2 - 1,
        );
        expect(
          tester
              .widgetList<PortfolioTile>(find.byType(PortfolioTile))
              .every((PortfolioTile t) => t.imageUrl == null),
          isTrue,
        );
      });

      // Phase 621 (MED-10) — an independent master and a salon master keep an
      // EDITABLE personal portfolio on their own master profile.
      // `salonOwner` is deliberately absent: an owner never reaches
      // `MasterProfileScreen` (D6) — their rail lives on
      // `OwnerOwnProfileScreen` (owner_own_profile_screen_test.dart).
      for (final MasterType type in <MasterType>[
        MasterType.independentMaster,
        MasterType.salonMaster,
      ]) {
        testWidgets('${type.name}: the own rail is editable (add tile + a '
            'remove badge per photo) and reads the master\'s own portfolio '
            '(phase 621)', (tester) async {
          final FakeMediaUploadRepository media = FakeMediaUploadRepository(
            masterPortfolio: photos,
          );
          await tester.pumpApp(
            const MasterProfileScreen(),
            overrides: _buildOverrides(
              masterState: AsyncData<Master>(_stubMaster.copyWith(type: type)),
              repo: repo,
              serviceRepo: mockServiceRepo,
              media: media,
            ),
          );
          await tester.pumpAndSettle();

          expect(media.masterPortfolioReads, <String>[_stubMaster.id]);
          expect(find.byType(PortfolioRail), findsOneWidget);
          expect(find.byKey(const Key('portfolio-add-tile')), findsOneWidget);
          for (final PortfolioPhoto p in photos) {
            expect(
              find.byKey(Key('portfolio-photo-delete-${p.id}')),
              findsOneWidget,
            );
          }
        });
      }
    });

    // ── Qase defect #25: «Записів місяця» tile ────────────────────────────
    //
    // This tile rendered a hardcoded '—' until the field existed on the DTO.
    // Three states, because two of them look identical if the mapper is sloppy:
    // a real 0 (an empty month) and a null (the endpoint does not report it).

    testWidgets('renders the monthly bookings count when supplied', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(
            Master(
              id: 'user-1',
              firstName: 'Тест',
              lastName: 'Майстер',
              avgRating: 4.8,
              reviewCount: 42,
              type: MasterType.independentMaster,
              bookingsThisMonth: 17,
            ),
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('17'),
        findsOneWidget,
        reason: 'the tile must show the count, not the legacy hardcoded «—»',
      );
    });

    testWidgets('renders a real ZERO as "0", not as the «—» placeholder', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(
            Master(
              id: 'user-1',
              firstName: 'Тест',
              lastName: 'Майстер',
              avgRating: 4.8,
              reviewCount: 42,
              type: MasterType.independentMaster,
              bookingsThisMonth: 0,
            ),
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('0'),
        findsOneWidget,
        reason:
            'an empty month is a FACT the master should see. Rendering it as '
            '«—» would make it indistinguishable from "not reported".',
      );
    });

    testWidgets('falls back to «—» when the count is null', (tester) async {
      // _stubMaster carries no bookingsThisMonth — the public-endpoint shape.
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('—'),
        findsWidgets,
        reason:
            'null means the endpoint did not supply it; coalescing to 0 would '
            'tell a master with a full calendar that they have none',
      );
    });

    testWidgets('shows correct rating and reviews values', (tester) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('master-profile-rating-value')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('master-profile-reviews-value')),
        findsOneWidget,
      );
      // Rating formatted to 1 decimal place.
      expect(find.text('4.8'), findsOneWidget);
      // Review count as integer string.
      expect(find.text('42'), findsOneWidget);
    });

    testWidgets(
      'shows dash placeholder for rating and reviews when reviewCount is 0',
      (tester) async {
        // _stubMasterNoBio has reviewCount: 0 — both stat tiles must show '—'.
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterNoBio),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // valueKey is placed on the Text widget itself (StatTile.build line 583).
        // Read the rendered string directly — no descendant lookup needed.
        final ratingText = tester.widget<Text>(
          find.byKey(const Key('master-profile-rating-value')),
        );
        final reviewsText = tester.widget<Text>(
          find.byKey(const Key('master-profile-reviews-value')),
        );

        expect(
          ratingText.data,
          '—',
          reason: 'Rating tile must show dash when reviewCount == 0',
        );
        expect(
          reviewsText.data,
          '—',
          reason: 'Reviews tile must show dash when reviewCount == 0',
        );

        // Confirm no numeric rating or review count leaked into the rating/reviews
        // tiles. Note: the services stat tile may legitimately show '0' when
        // listMyServices() returns an empty list — narrow the check to those tiles.
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('master-profile-rating-value')),
              )
              .data,
          isNot('0'),
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('master-profile-reviews-value')),
              )
              .data,
          isNot('0'),
        );
        expect(find.text('0.0'), findsNothing);
      },
    );

    testWidgets(
      'shows real rating and reviews when reviewCount is greater than 0',
      (tester) async {
        // Explicit non-zero fixture — reviewCount: 3, avgRating: 4.5.
        const stubWithRatings = Master(
          id: 'user-2',
          firstName: 'Аня',
          lastName: 'Коваль',
          avgRating: 4.5,
          reviewCount: 3,
          type: MasterType.independentMaster,
        );

        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(stubWithRatings),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final ratingText = tester.widget<Text>(
          find.byKey(const Key('master-profile-rating-value')),
        );
        final reviewsText = tester.widget<Text>(
          find.byKey(const Key('master-profile-reviews-value')),
        );

        expect(
          ratingText.data,
          '4.5',
          reason: 'Rating tile must show formatted value when reviewCount > 0',
        );
        expect(
          reviewsText.data,
          '3',
          reason: 'Reviews tile must show count string when reviewCount > 0',
        );
      },
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // User decision 2026-09-26 — the stat cards are DISPLAY-ONLY. Superseded
  // Phase 351's card → tab mechanism (U6/U7, D15/D16): a card tap must leave
  // the selected tab and route unchanged, and expose no button semantics.
  // The bookings card was already non-interactive; the other three now match
  // it. The «Про майстра» / «Послуги» / «Відгуки» tabs are the only way to
  // switch tabs.
  // ──────────────────────────────────────────────────────────────────────────
  group('stat cards are display-only (user decision 2026-09-26)', () {
    List<Object> overridesWithReviews() => <Object>[
      ..._buildOverrides(
        masterState: const AsyncData<Master>(_stubMaster),
        repo: repo,
        serviceRepo: mockServiceRepo,
      ),
      masterReviewSummaryProvider(_stubMaster.id).overrideWith(
        (ref) async => MasterReviewSummary(
          avgRating: _stubMaster.avgRating,
          reviewCount: _stubMaster.reviewCount,
          distribution: const <int>[0, 0, 0, 0, 0],
        ),
      ),
      masterReviewsProvider(
        _stubMaster.id,
        MasterReviewSort.newest,
      ).overrideWith((ref) async => const <MasterReviewItem>[]),
    ];

    Future<void> pumpTall(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: overridesWithReviews(),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('default tab is «Про майстра» — bio visible, no category '
        'cards, no MasterReviewsBody', (tester) async {
      await pumpTall(tester);

      expect(find.byKey(const Key('master-profile-bio')), findsOneWidget);
      expect(find.byType(ServiceCategoryCardList), findsNothing);
      expect(find.byType(MasterReviewsBody), findsNothing);
    });

    for (final String cardKey in <String>[
      'master-profile-rating-tile',
      'master-profile-reviews-tile',
      'master-profile-services-tile',
    ]) {
      testWidgets(
        'tapping $cardKey leaves the «Про майстра» tab and route unchanged',
        (tester) async {
          await pumpTall(tester);

          expect(find.byKey(const Key('master-profile-bio')), findsOneWidget);
          expect(find.byType(MasterReviewsBody), findsNothing);

          // No InkWell/GestureDetector on the card — warnIfMissed would flag
          // a real interactive target the tap failed to land on.
          await tester.tap(find.byKey(Key(cardKey)), warnIfMissed: false);
          await tester.pumpAndSettle();

          expect(
            find.byKey(const Key('master-profile-bio')),
            findsOneWidget,
            reason: 'a card tap must never switch the screen\'s own tab',
          );
          expect(find.byType(MasterReviewsBody), findsNothing);
          expect(find.byType(MasterProfileScreen), findsOneWidget);
        },
      );

      testWidgets('$cardKey exposes no button semantics', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        await pumpTall(tester);

        expect(
          tester.getSemantics(find.byKey(Key(cardKey))),
          isNot(isSemantics(isButton: true)),
        );

        handle.dispose();
      });
    }

    testWidgets('the bookings card has no tap handler (non-interactive)', (
      tester,
    ) async {
      await pumpTall(tester);

      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(MasterProfileScreen)),
      );
      final Finder bookingsTile = find.ancestor(
        of: find.text(l10n.masterStatsBookingsLabel),
        matching: find.byType(StatTile),
      );
      expect(bookingsTile, findsOneWidget);
      expect(
        find.descendant(of: bookingsTile, matching: find.byType(InkWell)),
        findsNothing,
      );

      await tester.tap(bookingsTile, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-profile-bio')), findsOneWidget);
      expect(find.byType(MasterReviewsBody), findsNothing);
    });

    // mobile-perf LOW (Phase 351 audit-fix cycle 1) — `selectProfileTab` used
    // to call `setState` on the WHOLE screen `State`, so a tab switch
    // rebuilt the identity card (avatar/name/RoleChip/address) and the
    // stat-card row along with the tab bar/body that actually changed.
    // `ProfileTabSelection` now drives the switch through a `ValueNotifier`,
    // and `_ProfileBody` wraps ONLY the tab-bar + tab-body region in a
    // `ProfileTabSection` (`ValueListenableBuilder`) — this proves the
    // isolation actually confines the rebuild, via Flutter's own
    // `debugPrintRebuildDirtyWidgets` diagnostic rather than a build-counter
    // hand-rolled into `lib/` (not allowed there). The cards are display-only
    // now (user decision 2026-09-26), so the tap that exercises the switch is
    // on the TAB itself — the only remaining entry point.
    //
    // HOW THIS FAILS PRE-FIX: with `selectProfileTab` restored to a plain
    // `setState(() => profileTab = i)` (no `ValueNotifier`/`ProfileTabSection`
    // isolation), the ancestor `_MasterProfileScreenState` rebuilds on every
    // tab switch, which reconstructs `_ProfileBody`'s entire widget tree —
    // including the identity card's `RoleChip` (not `const`: its `label`
    // depends on runtime `master` data). Flutter's element diffing then
    // re-invokes `RoleChip`'s `build()` (an `Element.update` + `rebuild()`
    // cascade, since the new `RoleChip` instance is never `identical()` to
    // the old one), which prints `Rebuilding RoleChip` — flipping the second
    // `expect` below to red. Manually confirmed by reverting
    // `profile_tab_selection.dart`'s `selectProfileTab` to the old
    // `setState`-only body; restored immediately, not committed.
    testWidgets(
      'tapping the «Відгуки» tab does not rebuild the identity card — only '
      'the isolated tab-bar/tab-body region does',
      (tester) async {
        await pumpTall(tester);

        final List<String> rebuiltLines = <String>[];
        final originalDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) rebuiltLines.add(message);
        };
        debugPrintRebuildDirtyWidgets = true;
        addTearDown(() {
          debugPrintRebuildDirtyWidgets = false;
          debugPrint = originalDebugPrint;
        });

        await tester.tap(find.byKey(const Key('master-profile-tab-2')));
        // ONE frame — enough for `Element.rebuild()` to run (and log) for
        // every element the tap actually marks dirty; a `pumpAndSettle`
        // would also capture the entrance `AnimationController`'s remaining
        // frames, adding unrelated noise to the exact same widgets either
        // way (the reveal sections are already fully settled by `pumpTall`).
        await tester.pump();

        debugPrintRebuildDirtyWidgets = false;
        debugPrint = originalDebugPrint;

        final String rebuilt = rebuiltLines.join('\n');
        // Sanity: the isolated subtree DOES rebuild — proves this run
        // actually captured the tap's effect rather than silently matching
        // on empty output (e.g. a debugPrint wiring failure).
        expect(
          rebuilt,
          contains('ProfileTabBar'),
          reason:
              'sanity check: the tab bar is INSIDE the isolated '
              'ProfileTabSection and must rebuild when the tab changes',
        );
        // The identity card must NOT rebuild.
        expect(
          rebuilt,
          isNot(contains('RoleChip')),
          reason:
              'the identity card (RoleChip lives inside it, non-const since '
              'its label depends on runtime master data) must not rebuild '
              'on a tab switch — only the ProfileTabSection subtree may',
        );
      },
    );

    testWidgets('the selected tab survives a push/pop through the category '
        'editor', (tester) async {
      final router = GoRouter(
        initialLocation: RouteNames.masterProfile,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (context, state) => const MasterProfileScreen(),
          ),
          GoRoute(
            path: RouteNames.serviceSetup,
            builder: (context, state) =>
                const Scaffold(body: Text('service-setup-stub')),
          ),
        ],
      );
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpRoutedApp(router, overrides: overridesWithReviews());
      await tester.pumpAndSettle();

      // The cards are display-only (user decision 2026-09-26) — reach
      // «Послуги» via the tab itself.
      await tester.tap(find.byKey(const Key('master-profile-tab-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn-master-add-services')), findsOneWidget);

      await tester.tap(find.byKey(const Key('btn-master-add-services')));
      await tester.pumpAndSettle();
      expect(find.text('service-setup-stub'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('btn-master-add-services')),
        findsOneWidget,
        reason: 'still on «Послуги» after back — the tab State was kept',
      );
    });
  });

  // ── 3. Error state ───────────────────────────────────────────────────────

  group('error state', () {
    testWidgets('renders ErrorState widget on NetworkFailure', (tester) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncError<Master>(
            NetworkFailure(),
            StackTrace.empty,
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorState), findsOneWidget);
      // Master content should NOT be visible.
      expect(find.byKey(const Key('master-profile-name')), findsNothing);
    });
  });

  // ── 4. Retry ─────────────────────────────────────────────────────────────

  group('retry', () {
    testWidgets('tapping retry button triggers the onRetry callback', (
      tester,
    ) async {
      var retryCalled = false;

      // Build a standalone error state where we control the onRetry callback
      // directly — this tests the Error widget flow without the notifier layer.
      await tester.pumpApp(
        Scaffold(
          body: ErrorState(
            failure: const NetworkFailure(),
            onRetry: () => retryCalled = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final retryBtn = find.byKey(const Key('error_state_retry_button'));
      expect(retryBtn, findsOneWidget);

      await tester.tap(retryBtn);
      await tester.pump();

      expect(retryCalled, isTrue);
    });
  });

  // ── 5. Empty bio ─────────────────────────────────────────────────────────

  group('empty bio', () {
    // Phase 351 (U-locked "Both rows" empty-state decision) — an empty bio on
    // the master's OWN profile no longer omits the section outright: the
    // section (heading + either the bio card or the promoted `AddLink`
    // «Додати опис») always renders now. Tapping the link opens this
    // master's own bio editor.
    testWidgets(
      'bio section shows the «Додати опис» AddLink (not omitted) when bio '
      'is null, and tapping it opens the personal-info editor',
      (tester) async {
        final router = GoRouter(
          initialLocation: RouteNames.masterProfile,
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.masterProfile,
              builder: (context, state) => const MasterProfileScreen(),
            ),
            GoRoute(
              path: RouteNames.masterEditPersonal,
              builder: (context, state) =>
                  const Scaffold(body: Text('edit-personal-stub')),
            ),
          ],
        );

        await tester.pumpRoutedApp(
          router,
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterNoBio),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // The section itself is present (heading survives) — only the bio
        // card is swapped for the AddLink.
        expect(find.byKey(const Key('master-profile-bio')), findsOneWidget);
        final Finder addLink = find.byKey(const Key('master-profile-add-bio'));
        expect(addLink, findsOneWidget);
        // Name should still render correctly.
        expect(find.byKey(const Key('master-profile-name')), findsOneWidget);

        await tester.ensureVisible(addLink);
        await tester.tap(addLink);
        await tester.pumpAndSettle();

        expect(find.text('edit-personal-stub'), findsOneWidget);
      },
    );

    testWidgets('bio section shows the bio card (no AddLink) when bio is set', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-profile-bio')), findsOneWidget);
      expect(find.byKey(const Key('master-profile-add-bio')), findsNothing);
      expect(find.text(_stubMaster.bio!), findsOneWidget);
    });
  });

  // ── 6. Retry — screen-level wiring ───────────────────────────────────────

  /// Verifies that the retry tap in [MasterProfileScreen] reaches the
  /// retry callback and that [ref.invalidate] is accepted by Riverpod.
  ///
  /// The stub notifier always re-enters [AsyncError] via a microtask, so we
  /// assert the FINAL state that results after a full settle: the error banner
  /// is shown again (invalidation happened and the notifier rebuilt).
  ///
  /// What this proves: the tap reached [ErrorState.onRetry] AND Riverpod
  /// accepted the [ref.invalidate] call without throwing — i.e. the wiring
  /// between the screen and the provider is correct. The companion standalone
  /// retry test (group 4) already verified the [onRetry] callback fires.
  group('retry — screen wiring', () {
    testWidgets('tapping retry does not crash and notifier rebuilds', (
      tester,
    ) async {
      // Start in error state.
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncError<Master>(
            NetworkFailure(),
            StackTrace.empty,
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Confirm we start in the error state.
      expect(find.byType(ErrorState), findsOneWidget);

      // Tap retry — ref.invalidate(masterProfileProvider) fires.
      final retryBtn = find.byKey(const Key('error_state_retry_button'));
      expect(retryBtn, findsOneWidget);

      // This must not throw (proves invalidate wiring compiles + runs).
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();

      // The stub re-enters AsyncError via a microtask (by design), so the
      // error banner is visible again — but no exception was thrown and the
      // widget tree is still valid. Data must not have appeared.
      expect(find.byKey(const Key('master-profile-name')), findsNothing);
      expect(find.byType(ErrorState), findsOneWidget);
    });
  });

  // ── 7. Contacts section — design-alignment regression ────────────────────
  //
  // Regression tests for the Phase 4.2 contacts-skeleton addition:
  // verifies that both ContactTile widgets with Keys
  // 'master-contact-phone' and 'master-contact-instagram' appear in the
  // widget tree when the data state is loaded.

  group('contacts section', () {
    testWidgets('phone ContactTile is present in the loaded data state', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-contact-phone')), findsOneWidget);
    });

    testWidgets('instagram ContactTile is present in the loaded data state', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('master-contact-instagram')), findsOneWidget);
    });

    testWidgets('both contact tiles show dash placeholder value', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Instagram tile renders '—' until Phase 13 wires real contact fields;
      // phone tile now reads from master.phoneNumber.
      //
      // TIGHTENED (2026-07-22 vacuous-assertion audit): was
      // `expect(find.text('—'), findsWidgets)`, which passes on 1 dash as
      // readily as on 2 — so a dropped contact tile (exactly the regression
      // this test names) could not fail it.
      //
      // Tightening it to `findsNWidgets(2)` went RED at 3: the screen also
      // renders '—' in the Bookings STAT tile (master_profile_screen.dart:447),
      // which this test never meant to count. That is a finder-scope defect,
      // not a screen defect — an unanchored `find.text` was standing in for
      // "the two contact tiles". Each tile is now asserted through its OWN key,
      // so the assertion is both exact and immune to unrelated dashes
      // appearing elsewhere on the screen.
      for (final String tileKey in const <String>[
        'master-contact-phone',
        'master-contact-instagram',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(Key(tileKey)),
            matching: find.text('—'),
          ),
          findsOneWidget,
          reason: '$tileKey must render the dash placeholder',
        );
      }
    });

    testWidgets('phone ContactTile shows real value when phoneNumber is set', (
      tester,
    ) async {
      final masterWithPhone = _stubMaster.copyWith(
        phoneNumber: '+380501111111',
      );
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: AsyncData<Master>(masterWithPhone),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('master-contact-phone')),
          matching: find.text('+380501111111'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('phone ContactTile shows dash when phoneNumber is null', (
      tester,
    ) async {
      // _stubMaster has no phoneNumber set (null) — dash expected.
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('master-contact-phone')),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'instagram ContactTile shows real value when instagram is set',
      (tester) async {
        final masterWithInstagram = _stubMaster.copyWith(
          instagram: '@beauty_ua',
        );
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: AsyncData<Master>(masterWithInstagram),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('master-contact-instagram')),
            matching: find.text('@beauty_ua'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('instagram ContactTile shows dash when instagram is null', (
      tester,
    ) async {
      // _stubMaster has no instagram set (null) — dash expected.
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('master-contact-instagram')),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );
    });
  });

  // ── 8. Bottom navigation bar ──────────────────────────────────────────────

  group('bottom nav bar', () {
    testWidgets('VelvetBottomNavBar is rendered in the data state', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(VelvetBottomNavBar), findsOneWidget);
    });
  });

  // ── 9. Location line — city-only ──────────────────────────────────────────
  //
  // Regression tests for the Phase 4.2 location row (street/buildingNo/city
  // fields on Master).  Tests cover all _buildLocationLine composition branches
  // by pumping the real _ProfileBody through MasterProfileScreen with different
  // Master fixtures.

  group('location line — city only', () {
    testWidgets('renders city name when only city is set', (tester) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMasterCityOnly),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Location icon must be present (the locationMarker AppIcon is in the Row).
      expect(_locationIcon, findsOneWidget);
      // Phase 220 (C): city-only renders on the LOCALITY line (no street
      // line at all — there is nothing to promote).
      expect(find.text('Київ'), findsOneWidget);
      expect(
        find.byKey(const Key('master-profile-locality-text')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('master-profile-address-text')),
        findsNothing,
      );
    });

    testWidgets('does not render a note row when locationNote is null', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMasterCityOnly),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // No indented note row must appear for a city-only master.
      expect(find.text('кв. 3, 2 поверх'), findsNothing);
    });

    testWidgets('locality text widget renders VelvetText.feedbackMutedXs '
        'merged over the ambient DefaultTextStyle', (tester) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMasterCityOnly),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Phase 220 (C): city-only renders on `master-profile-locality-text`
      // — `master-profile-address-text` is reserved for the street line.
      final addressText = tester.widget<Text>(
        find.byKey(const Key('master-profile-locality-text')),
      );
      _expectEffectiveAddressStyle(tester, addressText);
    });
  });

  // ── 10. Location line — street + city ─────────────────────────────────────

  // WHY EVERY COLLAPSE-PATH TEST BELOW PASSES AN EXPLICIT `width`
  // -------------------------------------------------------------
  // Surface width is not incidental setup here — it is THE INPUT the decision
  // under test consumes. `MasterAddressBlock` measures the combined string
  // against the width its column actually receives and collapses only if it
  // fits, so a test asserting "collapsed" is asserting something about a width.
  // Leaving that width to `pumpApp`'s implicit 800dp default meant a change to
  // the default surface would flip these cases onto the SPLIT path, where they
  // would keep passing while asserting the opposite of what they were written
  // to assert. The split-path cases already state their width (320); these now
  // do too.
  //
  // WHY 400 — measured, not guessed. The identity card's chrome takes a fixed
  // 200dp, so the address column gets `surface - 200`. The longest fixture on
  // this path ("Київ, вул. Хрещатик, 22") needs ~148dp including the pin and
  // its gap, putting the collapse/split crossover at a ~348dp surface. 400dp
  // gives the column 200dp against that 148dp requirement — ~35 % headroom, far
  // more than any plausible font-metric drift — while staying a realistic
  // modern-phone logical width, so the collapse is proven where it has to work
  // rather than only on a tablet-scale surface. 320dp (the split-path cases)
  // sits on the other side of the same crossover, so the two groups now bracket
  // the real boundary.
  const double collapsingWidth = 400;

  group('location line — street and city, no building', () {
    testWidgets(
      'collapses city + street onto ONE line when the combined string fits '
      '(Phase 224)',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterStreetAndCity),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          width: collapsingWidth,
        );
        await tester.pumpAndSettle();

        // Phase 224: "Київ, вул. Хрещатик" fits on one line at a 400dp
        // surface, so the block collapses to the single combined row.
        expect(
          find.byKey(const Key('master-profile-address-combined-text')),
          findsOneWidget,
        );
        expect(find.text('Київ, вул. Хрещатик'), findsOneWidget);
        // The split rows must NOT also render — the two paths are exclusive.
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-profile-address-text')),
          findsNothing,
        );
        // The pre-220 street-first order must never come back.
        expect(find.text('вул. Хрещатик, Київ'), findsNothing);
        // One pin, on the one row.
        expect(_locationIcon, findsOneWidget);
      },
    );

    testWidgets(
      'the combined line renders VelvetText.feedbackMutedXs merged over the '
      'ambient DefaultTextStyle and is clamped to a single line',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterStreetAndCity),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          // Explicit: this case only reaches the combined row on the collapse
          // side of the crossover — see the note above group 10.
          width: collapsingWidth,
        );
        await tester.pumpAndSettle();

        final Text combined = tester.widget<Text>(
          find.byKey(const Key('master-profile-address-combined-text')),
        );
        _expectEffectiveAddressStyle(tester, combined);
        expect(combined.maxLines, 1);
      },
    );
  });

  // ── 10a. Location line — long address falls back to the 220 split ─────────

  group('location line — combined string does NOT fit', () {
    testWidgets(
      'falls back to the Phase 220 two-row split when the collapsed address '
      'cannot fit on one line at a narrow width',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongAddress),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          width: 320,
        );
        await tester.pumpAndSettle();

        // No collapsed row — the measurement rejected it.
        expect(
          find.byKey(const Key('master-profile-address-combined-text')),
          findsNothing,
        );
        // Exactly today's split: locality beside the pin, street indented.
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsOneWidget,
        );
        expect(find.text("Кам'янець-Подільський"), findsOneWidget);
        expect(
          find.byKey(const Key('master-profile-address-text')),
          findsOneWidget,
        );
        expect(
          find.text('вул. Академіка Володимира Філатова, 145-Б'),
          findsOneWidget,
        );
        expect(_locationIcon, findsOneWidget);
      },
    );

    testWidgets(
      'the split path keeps the street line on a 2-line budget (Phase 219 A '
      'regression guard)',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongAddress),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          width: 320,
        );
        await tester.pumpAndSettle();

        final Text street = tester.widget<Text>(
          find.byKey(const Key('master-profile-address-text')),
        );
        expect(street.maxLines, 2);
        expect(street.overflow, TextOverflow.ellipsis);
        _expectEffectiveAddressStyle(tester, street);
      },
    );

    testWidgets(
      'the SAME long address collapses onto one line once the column is wide '
      'enough — the decision is width, not content',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongAddress),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          width: 1200,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-profile-address-combined-text')),
          findsOneWidget,
        );
        expect(
          find.text(
            "Кам'янець-Подільський, вул. Академіка Володимира Філатова, 145-Б",
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsNothing,
        );
      },
    );
  });

  // ── 10b. Location line — street only, no city (promotion) ─────────────────

  group('location line — street only, no city', () {
    testWidgets(
      'promotes the street line to the icon-bearing row when there is no '
      'locality',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterStreetOnly),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // No locality at all — the street line is promoted to the primary
        // (icon-bearing) row and keyed as the address line, not orphaned
        // under a blank locality line.
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-profile-address-text')),
          findsOneWidget,
        );
        expect(find.text('вул. Хрещатик'), findsOneWidget);
        // The pin icon must still be present beside the promoted line.
        expect(_locationIcon, findsOneWidget);
      },
    );
  });

  // ── 11. Location line — full address (street + building + city + note) ─────

  group('location line — full address', () {
    testWidgets(
      'collapses city + street + building onto ONE line and still renders the '
      'note beneath it (Phase 224)',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterFullAddress),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          // Explicit: this case only reaches the combined row on the collapse
          // side of the crossover — see the note above group 10.
          width: collapsingWidth,
        );
        await tester.pumpAndSettle();

        // Phase 224: the whole address fits on one line at a 400dp surface, so
        // it renders city-first on the single combined row.
        expect(
          find.byKey(const Key('master-profile-address-combined-text')),
          findsOneWidget,
        );
        expect(find.text('Київ, вул. Хрещатик, 22'), findsOneWidget);
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-profile-address-text')),
          findsNothing,
        );
        // The pre-220 street-first order must never come back.
        expect(find.text('вул. Хрещатик, 22, Київ'), findsNothing);
        // Note row must still render beneath the address, on either path.
        expect(find.text('кв. 3, 2 поверх'), findsOneWidget);
      },
    );

    testWidgets('location icon is present with full address', (tester) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMasterFullAddress),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(_locationIcon, findsOneWidget);
    });
  });

  // ── 12. Location line — hidden when no city and no street ─────────────────

  group('location line — hidden when location absent', () {
    testWidgets('location icon absent when city and street are null', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMasterNoLocation),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // No location row should appear — the conditional is `if (locationLine != null)`.
      expect(_locationIcon, findsNothing);
    });

    testWidgets('note row absent when city and street are null', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMasterNoLocation),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Master name must still render — only the location row is suppressed.
      expect(find.byKey(const Key('master-profile-name')), findsOneWidget);
      expect(_locationIcon, findsNothing);
    });
  });

  // ── 12a. Location line — edge-matrix gap-fill (mobile-qa audit) ───────────
  //
  // Three combinations the widget tier never exercised before this audit:
  // city+buildingNo with NO street, street+buildingNo with NO city
  // (promotion WITH a building number), and buildingNo ALONE. Mirrors the
  // exhaustive pure-function matrix in
  // `test/shared/formatters/address_lines_test.dart`, but through the REAL production
  // Row/Text tree so a wiring regression (e.g. the caller's `if` gate or key
  // assignment) is caught here even if the pure function stays correct.

  group('location line — edge-matrix gap-fill', () {
    // Phase-330 — the locality line reads as the «Населений пункт» picker
    // labels it, not the bare city name.
    testWidgets('a typed saved settlement renders the PICKER label', (
      tester,
    ) async {
      final AppLocalizations uk = lookupAppLocalizations(const Locale('uk'));
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: AsyncData<Master>(
            _stubMasterCityAndBuildingNoStreet.copyWith(
              city: 'Іванівка',
              region: 'Полтавська',
              citySettlementType: 'VILLAGE',
              cityHromadaName: 'Шишацька',
            ),
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          '${uk.settlementVillagePrefix} Іванівка, Шишацька ${uk.settlementHromadaWord}, Полтавська ${uk.settlementOblastAbbrev}',
        ),
        findsOneWidget,
      );
      expect(find.text('Іванівка'), findsNothing);
    });

    testWidgets('city + buildingNo, NO street: building is dropped — only the '
        'locality line renders, no address-text line, no dangling comma', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(
            _stubMasterCityAndBuildingNoStreet,
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(_locationIcon, findsOneWidget);
      expect(
        find.byKey(const Key('master-profile-locality-text')),
        findsOneWidget,
      );
      expect(find.text('Київ'), findsOneWidget);
      expect(
        find.byKey(const Key('master-profile-address-text')),
        findsNothing,
        reason:
            'a building number with no street must never render its own '
            'line, even when a city is present',
      );
      // The lone buildingNo value must never leak onto the locality line.
      expect(find.text('Київ, 22'), findsNothing);
      expect(find.textContaining(', 22'), findsNothing);
    });

    testWidgets('street + buildingNo, NO city: promotes the combined "street, '
        'building" line to the icon-bearing row with no locality line', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(
            _stubMasterStreetAndBuildingNoCity,
          ),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(_locationIcon, findsOneWidget);
      expect(
        find.byKey(const Key('master-profile-locality-text')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('master-profile-address-text')),
        findsOneWidget,
      );
      expect(find.text('вул. Хрещатик, 22'), findsOneWidget);
      // No stray leading/trailing comma variant renders instead.
      expect(find.text(', вул. Хрещатик, 22'), findsNothing);
      expect(find.text('вул. Хрещатик, 22,'), findsNothing);
    });

    testWidgets(
      'buildingNo ALONE (no city, no street): the whole location row is '
      'hidden — a building number never renders on its own',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterBuildingNoOnly),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(_locationIcon, findsNothing);
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('master-profile-address-text')),
          findsNothing,
        );
        expect(find.text('22'), findsNothing);
        // Name still renders — only the location row is suppressed.
        expect(find.byKey(const Key('master-profile-name')), findsOneWidget);
      },
    );
  });

  // ── 12b. Location note — long-text reproduction (Phase 219) ───────────────
  //
  // ORIGINALLY opened this fix with a reproduction test pinning the PRE-FIX
  // rendering of a long `locationNote`: the widget then had `maxLines: null`
  // + `overflow: ellipsis`, and the measured rendered height came back
  // near-single-line (well under `oneLineHeight * 1.5`) versus a
  // `fullWrapHeight` more than 7x taller — proving the paragraph collapsed
  // instead of wrapping, confirming the diagnosis rather than assuming it.
  //
  // Now flipped to the CORRECTED expectation (Phase 219 A): `maxLines: 3` +
  // `overflow: ellipsis` clamps the note to (at most) 3 lines — taller than
  // one line, but still well short of the full ~400-char height.
  group('location note — long text (maxLines: 3 clamp)', () {
    testWidgets(
      'AFTER FIX: a ~400-char note renders at ~3-line height, not 1 line '
      'and not its full unclamped height',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongNote),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final Finder noteFinder = find.text(_kLongLocationNote);
        expect(
          noteFinder,
          findsOneWidget,
          reason:
              'The Text widget always carries the full string as its `data` '
              'regardless of visual clipping — this only proves the widget '
              'exists, not that it is fully VISIBLE.',
        );

        final Size actual = tester.getSize(noteFinder);

        // Reference layout #1: capped to exactly one line.
        final TextPainter oneLine = TextPainter(
          text: TextSpan(
            text: _kLongLocationNote,
            style: VelvetText.feedbackMutedNote,
          ),
          maxLines: 1,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: actual.width);
        final double oneLineHeight = oneLine.size.height;
        oneLine.dispose();

        // Reference layout #2: capped to exactly 3 lines — what the fixed
        // widget's `maxLines: 3` should produce.
        final TextPainter threeLines = TextPainter(
          text: TextSpan(
            text: _kLongLocationNote,
            style: VelvetText.feedbackMutedNote,
          ),
          maxLines: 3,
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: actual.width);
        final double threeLineHeight = threeLines.size.height;
        threeLines.dispose();

        // Reference layout #3: NO cap at all — the height the paragraph
        // would need to show the full ~400-char note with zero clipping.
        final TextPainter fullWrap = TextPainter(
          text: TextSpan(
            text: _kLongLocationNote,
            style: VelvetText.feedbackMutedNote,
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: actual.width);
        final double fullWrapHeight = fullWrap.size.height;
        fullWrap.dispose();

        // Fixture sanity check: _kLongLocationNote must need more than 3
        // lines at the measured width for this test to exercise the clamp.
        expect(fullWrapHeight, greaterThan(threeLineHeight));

        // The fix: rendered height matches the 3-line reference layout —
        // more than a single line, but clamped well short of the full
        // unclipped paragraph.
        expect(actual.height, moreOrLessEquals(threeLineHeight, epsilon: 0.5));
        expect(actual.height, greaterThan(oneLineHeight * 1.5));
        expect(actual.height, lessThan(fullWrapHeight));
      },
    );
  });

  // ── 12c. Location note — tap-to-expand (Phase 221 B) ───────────────────────

  group('location note — tap-to-expand toggle', () {
    testWidgets(
      'a SHORT note (fits within maxLines: 3) shows NO toggle affordance',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            // "кв. 3, 2 поверх" — well under 3 lines at any reasonable width.
            masterState: const AsyncData<Master>(_stubMasterFullAddress),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const Key('master-profile-name'))),
        );
        expect(find.text('кв. 3, 2 поверх'), findsOneWidget);
        expect(
          find.byKey(const Key('expandable-note-toggle')),
          findsNothing,
          reason:
              'An inert toggle on a note that already fits is a small lie — '
              'it must not render at all.',
        );
        expect(find.text(l10n.expandableNoteShowMore), findsNothing);
      },
    );

    testWidgets(
      'a LONG note (overflows maxLines: 3) shows the «більше» toggle, '
      'collapsed by default',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongNote),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const Key('master-profile-name'))),
        );
        expect(find.byKey(const Key('expandable-note-toggle')), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowMore), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowLess), findsNothing);
      },
    );

    testWidgets(
      'tapping «більше» expands the note to its FULL text and flips the '
      'toggle to «згорнути»; tapping again re-collapses it',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongNote),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byKey(const Key('master-profile-name'))),
        );
        final Finder toggle = find.byKey(const Key('expandable-note-toggle'));
        expect(toggle, findsOneWidget);

        // Collapsed: the note Text renders with maxLines: 3 — its measured
        // height must be far shorter than the fully-expanded height (proven
        // in the group above). Expand it.
        final Size collapsedSize = tester.getSize(
          find.text(_kLongLocationNote),
        );

        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(find.text(l10n.expandableNoteShowLess), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowMore), findsNothing);

        final Size expandedSize = tester.getSize(find.text(_kLongLocationNote));
        expect(
          expandedSize.height,
          greaterThan(collapsedSize.height),
          reason:
              'Expanding must grow the note to its full untruncated height.',
        );

        // Collapse it back.
        await tester.tap(toggle);
        await tester.pumpAndSettle();

        expect(find.text(l10n.expandableNoteShowMore), findsOneWidget);
        expect(find.text(l10n.expandableNoteShowLess), findsNothing);
        final Size reCollapsedSize = tester.getSize(
          find.text(_kLongLocationNote),
        );
        expect(
          reCollapsedSize.height,
          moreOrLessEquals(collapsedSize.height, epsilon: 0.5),
        );
      },
    );
  });

  // ── 12d. Location block — large text scale (textScaler 2.0) ───────────────
  //
  // `pumpApp`'s `textScaleFactor` knob + `installOverflowGuard()` (armed by
  // `pumpApp` for every test) together turn any `RenderFlex` overflow at a
  // stress scale into a hard test failure via `tearDown` — no manual
  // assertion needed beyond letting the scenario pump/settle/interact.
  group('location block — textScaler 2.0 stress', () {
    testWidgets(
      'full address + long note + expand/collapse produces no overflow at '
      'textScaler 2.0 on a narrow (320dp) surface',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMasterLongNote),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          width: 320,
          textScaleFactor: 2.0,
        );
        await tester.pumpAndSettle();

        // Sanity: the screen actually rendered the location block at this
        // stress scale (not skipped/short-circuited).
        expect(
          find.byKey(const Key('master-profile-locality-text')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('expandable-note-toggle')), findsOneWidget);

        // Exercise the expand/collapse toggle too — the widest content state
        // this block can be in.
        final Finder toggle = find.byKey(const Key('expandable-note-toggle'));
        await tester.ensureVisible(toggle);
        await tester.tap(toggle, warnIfMissed: false);
        await tester.pumpAndSettle();
        await tester.tap(toggle, warnIfMissed: false);
        await tester.pumpAndSettle();

        // No explicit overflow assertion needed here — installOverflowGuard()
        // (wired into pumpApp) fails this test in tearDown if any
        // RenderFlex overflow was reported during the pump/tap/settle above.
      },
    );
  });

  // ── 12e. Identity card — avatar badge vs text column (Phase 367 fix) ─────
  //
  // The own-avatar camera badge (and its 12 dp shadow blur) ran into the
  // pin row at 320/360 dp once the column grew down to it. A long address at
  // 320 × 1.3 is the tallest-column, narrowest-width case.
  group('identity card — avatar badge clears the text column', () {
    for (final ({String label, Master master}) c
        in <({String label, Master master})>[
          (label: 'long address', master: _stubMasterLongAddress),
          (label: 'full address + long note', master: _stubMasterLongNote),
        ]) {
      testWidgets('${c.label} at 320dp × textScaler 1.3', (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: AsyncData<Master>(c.master),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          width: 320,
          textScaleFactor: 1.3,
        );
        await tester.pumpAndSettle();

        expect(
          find
                  .byKey(const Key('master-profile-locality-text'))
                  .evaluate()
                  .isNotEmpty ||
              find
                  .byKey(const Key('master-profile-address-combined-text'))
                  .evaluate()
                  .isNotEmpty ||
              find
                  .byKey(const Key('master-profile-address-text'))
                  .evaluate()
                  .isNotEmpty,
          isTrue,
          reason:
              'the address rows must render, or the column is too short '
              'to reach the badge and the guard is vacuous',
        );
        expectBadgeClearsTextColumn(
          tester,
          editorKey: const Key('master-profile-avatar-editor'),
          nameKey: const Key('master-profile-name'),
        );
      });
    }
  });

  // ── 12f. Avatar patch rebuilds the avatar only (Phase 367 audit, L2) ──────
  //
  // The screen watches the profile through `MasterProfileIgnoringAvatar`;
  // `MasterOwnAvatar` watches the photo itself. An upload/remove patches
  // `masterProfileProvider` in place — only the avatar may rebuild. The name
  // Text is created in `_ProfileBody.build()`, so its widget instance stays
  // identical only when the body did not rebuild.
  testWidgets('an avatar patch rebuilds the avatar only, not the body', (
    tester,
  ) async {
    const String url = 'https://media.test/avatars/u1/1.jpg';
    await tester.pumpApp(
      const MasterProfileScreen(),
      overrides: _buildOverrides(
        masterState: AsyncData<Master>(_stubMaster.copyWith(avatarUrl: url)),
        repo: repo,
        serviceRepo: mockServiceRepo,
      ),
    );
    await tester.pumpAndSettle();
    NeumorphicAvatarEditor editor() => tester.widget<NeumorphicAvatarEditor>(
      find.byKey(const Key('master-profile-avatar-editor')),
    );
    expect(editor().imageUrl, url);
    final Widget nameBefore = tester.widget(
      find.byKey(const Key('master-profile-name')),
    );

    ProviderScope.containerOf(
      tester.element(find.byType(MasterProfileScreen)),
    ).read(masterProfileProvider.notifier).patchAvatarUrl(null);
    await tester.pump();

    expect(editor().imageUrl, isNull, reason: 'the avatar follows');
    expect(
      identical(
        tester.widget(find.byKey(const Key('master-profile-name'))),
        nameBefore,
      ),
      isTrue,
      reason: 'the profile body must not rebuild for an avatar patch',
    );
  });

  // ── 12f-2. One photo behaviour everywhere (2026-11-21): the OWN photo tap
  // opens the shared viewer with «Змінити фото» (no report) → the change
  // sheet; no photo (monogram) → the sheet directly.
  for (final String? url in <String?>[
    'https://media.test/avatars/u1/1.jpg',
    null,
  ]) {
    testWidgets('own photo ${url == null ? 'monogram' : 'photo'} tap -> '
        '${url == null ? 'the change sheet' : 'viewer + «Змінити фото»'}', (
      tester,
    ) async {
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: AsyncData<Master>(_stubMaster.copyWith(avatarUrl: url)),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('master-profile-avatar-editor')),
          matching: find.byKey(NeumorphicAvatarEditor.photoTapKey),
        ),
      );
      await tester.pumpAndSettle();
      if (url != null) {
        expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
        expect(find.byKey(PortfolioPhotoViewer.reportKey), findsNothing);
        await tester.tap(find.byKey(PortfolioPhotoViewer.changePhotoKey));
        await tester.pumpAndSettle();
      }
      expect(find.byType(PortfolioPhotoViewer), findsNothing);
      expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
      expect(
        find.byKey(const Key('image-source-remove')),
        url == null ? findsNothing : findsOneWidget,
      );
    });
  }

  // ── 12g. A non-avatar change still rebuilds the body (Phase 369, 367 perf
  // INFO a) — the counterpart of 12f: `MasterProfileIgnoringAvatar` must
  // ignore ONLY the photo. Were it to compare too little, a name edit would
  // never reach the screen; this pins that it does.
  testWidgets('a non-avatar change (firstName) still rebuilds the body', (
    tester,
  ) async {
    const String url = 'https://media.test/avatars/u1/1.jpg';
    await tester.pumpApp(
      const MasterProfileScreen(),
      overrides: _buildOverrides(
        masterState: AsyncData<Master>(_stubMaster.copyWith(avatarUrl: url)),
        repo: repo,
        serviceRepo: mockServiceRepo,
      ),
    );
    await tester.pumpAndSettle();
    final Widget nameBefore = tester.widget(
      find.byKey(const Key('master-profile-name')),
    );
    expect(find.textContaining('Тест'), findsWidgets);

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(MasterProfileScreen)),
    );
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    container.read(masterProfileProvider.notifier).state = AsyncData<Master>(
      _stubMaster.copyWith(avatarUrl: url, firstName: 'Оновлена'),
    );
    await tester.pump();

    expect(
      identical(
        tester.widget(find.byKey(const Key('master-profile-name'))),
        nameBefore,
      ),
      isFalse,
      reason: 'a firstName change must rebuild the profile body',
    );
    expect(find.textContaining('Оновлена'), findsWidgets);
    expect(
      tester
          .widget<NeumorphicAvatarEditor>(
            find.byKey(const Key('master-profile-avatar-editor')),
          )
          .imageUrl,
      url,
      reason: 'the photo is unchanged',
    );
  });

  // ── 13. Services section states ──────────────────────────────────────────

  /// Four sub-tests exercise all three [servicesListProvider] states rendered
  /// inside [_ProfileBody]'s services section, plus the data/count path.
  ///
  /// [serviceRepositoryProvider] is overridden via [_buildOverrides] so the
  /// real HTTP stack is never touched.
  group('services section', () {
    // ── A. Loading state — two skeleton rows visible ────────────────────────

    testWidgets('A. services loading state shows SkeletonBlock rows', (
      tester,
    ) async {
      // Override so listMyServices() never completes — provider stays loading.
      when(
        () => mockServiceRepo.listMyServices(),
      ).thenAnswer((_) => Completer<List<MasterService>>().future);

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      // Advance past the 1100 ms entrance animation without calling pumpAndSettle —
      // pumpAndSettle would block forever because listMyServices() never completes.
      await tester.pump(const Duration(milliseconds: 1200));

      // Phase 351 — the categories section (and its own loading skeleton)
      // lives under the «Послуги» tab now; it is not built at all on the
      // default «Про майстра» tab.
      await tester.tap(find.byKey(const Key('master-profile-tab-1')));
      await tester.pump();

      // The services section renders two SkeletonBlock rows while loading.
      // The profile skeleton (AsyncLoading for master) also emits SkeletonBlocks
      // but here master is AsyncData so only the services skeleton contributes.
      //
      // TIGHTENED (2026-07-22 vacuous-assertion audit): was `findsWidgets`,
      // which cannot distinguish the documented two-row skeleton from one row
      // — or from the profile skeleton leaking in and contributing extras,
      // which is the very thing the comment above claims does not happen.
      expect(find.byType(SkeletonBlock), findsNWidgets(2));
    });

    // ── B. Error state — errUnknown text rendered ───────────────────────────

    testWidgets('B. services error state shows errUnknown text', (
      tester,
    ) async {
      // ASYNCHRONOUS throw — the only shape a Dio-backed repository can
      // produce. `thenThrow` fails synchronously out of the provider build,
      // which bypasses Riverpod's retry machinery entirely: the element goes
      // straight to a terminal AsyncError after ONE attempt. That is a path
      // production cannot take, so the old stub reached this assertion through
      // a mechanism that does not exist.
      //
      // The retry predicate is deliberately left at `pumpApp`'s default (the
      // production `beauticaProviderRetry`), so this now asserts the terminal
      // error surface the user actually lands on — AFTER the full 10-attempt /
      // ~38 s transient-failure curve, which `pumpAndSettle` burns on the fake
      // clock. Measured: no wall-clock difference against disabling retry
      // (9.77 s vs 9.85 s for this file), so there is no reason to trade the
      // fidelity away. B4 below pins the window BEFORE this state.
      when(
        () => mockServiceRepo.listMyServices(),
      ).thenAnswer((_) async => throw const NetworkFailure());

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Phase 351 — the categories section (and its own error text) lives
      // under the «Послуги» tab now.
      await tester.tap(find.byKey(const Key('master-profile-tab-1')));
      await tester.pumpAndSettle();

      // Resolve l10n from the widget tree — no raw Ukrainian strings.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(MasterProfileScreen)),
      );
      expect(find.text(l10n.errUnknown), findsOneWidget);
    });

    // ── B2. Error state — stat tile shows '?', never the empty-state dash ────
    //
    // SECURITY REGRESSION GUARD (mobile-security LOW, closed). The services
    // stat tile collapses BOTH an unresolved (loading) catalogue and a
    // genuinely empty one onto '—'. A failed /services load must NOT join
    // them: an attacker who can suppress that call would otherwise make a
    // master with a populated catalogue render as "0 services" with no UI
    // signal. The failed branch renders '?' instead. Goes RED if the error
    // branch is ever folded back onto the dash.
    testWidgets('B2. services error state shows "?" in the stat tile', (
      tester,
    ) async {
      // Async throw, production retry predicate — same reasoning as case B
      // above. The security contract under test is the POST-EXHAUSTION failed
      // state; B4 below pins the mid-retry window on the same stub shape, so
      // the pair spans the whole curve between them.
      when(
        () => mockServiceRepo.listMyServices(),
      ).thenAnswer((_) async => throw const NetworkFailure());

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      final Text servicesValue = tester.widget<Text>(
        find.byKey(const Key('master-profile-services-value')),
      );
      expect(
        servicesValue.data,
        '?',
        reason:
            'a failed catalogue load must stay distinguishable from an empty '
            'catalogue, which renders the em-dash',
      );
    });

    // ── B3. Loading state — stat tile keeps the em-dash placeholder ──────────
    //
    // Pins the other half of the B2 contract: '?' is reserved for FAILURE.
    // An in-flight load still renders '—', identical to an empty catalogue.
    testWidgets('B3. services loading state shows the dash in the stat tile', (
      tester,
    ) async {
      when(
        () => mockServiceRepo.listMyServices(),
      ).thenAnswer((_) => Completer<List<MasterService>>().future);

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      // pumpAndSettle would hang — listMyServices() never completes.
      await tester.pump(const Duration(milliseconds: 1200));

      final Text servicesValue = tester.widget<Text>(
        find.byKey(const Key('master-profile-services-value')),
      );
      expect(
        servicesValue.data,
        '—',
        reason: 'an in-flight catalogue load must render the dash, not "?"',
      );
    });

    // ── B4. MID-RETRY window — tile and section must agree ──────────────────
    //
    // B2 above pins only the POST-EXHAUSTION state: `pumpAndSettle` runs the
    // fake clock through every retry `_kMaxTransientRetries`
    // (`failure_retry_policy.dart`) allows (SkeletonShimmerScope's
    // `..repeat(reverse: true)` keeps frames scheduled, so settle never
    // returns early) and lands on the terminal AsyncError. The brief window
    // BEFORE that was pinned by nothing — and it is the entire reason the
    // screen derives `hasError` from the `when` arms rather than from
    // `servicesAsync.hasError`.
    //
    // The mechanism: `NetworkFailure` is transient (failure_retry_policy.dart)
    // so `beauticaProviderRetry` — which `pumpApp` installs by default, the
    // same predicate main.dart installs in production — delegates to
    // Riverpod's `defaultRetry` curve, but BOUNDED to `_kMaxTransientRetries
    // = 1` (2026-08 fix for a real stuck-skeleton bug — see that constant's
    // own doc): **two attempts in total, ~200 ms apart**, not ten attempts
    // over ~38 s. While the one retry is pending, Riverpod emits
    // `AsyncLoading(error: …, retrying: true)`: runtime type AsyncLoading,
    // but `hasError == true`. `AsyncValue.when` routes that to its
    // `loading()` arm; `.hasError` would report `true`.
    //
    // So reading `.hasError` (or passing `skipLoadingOnReload: true`) would
    // flip THIS tile to '?' while `_ProfileCategoriesSection` — deriving from
    // the SAME AsyncValue via its own `when` — still rendered shimmer
    // skeletons. A screen contradicting itself: "failed" in the stat row,
    // "loading" 400 px below. This test asserts the two agree, not merely that
    // the glyph is a dash, so the contradiction is what fails it.
    //
    // THE WINDOW IS NOW NARROW, AND THAT CHANGES HOW THIS IS PUMPED
    // ---------------------------------------------------------------
    // Measured timeline under the 1-retry bound: call #1 lands at t≈0 (tile
    // shows the dash); the one retry fires at t≈200 ms and fails too,
    // landing on a TERMINAL AsyncError — the tile flips to '?' from ~300 ms
    // on. So "still retrying" is only true inside `[0, ~200 ms)`, with
    // EXACTLY ONE call made so far — not "more than one", which is now
    // self-contradictory: the moment a 2nd call has fired and failed, the
    // 1-retry budget is spent and the element is already terminal.
    testWidgets(
      'B4. while transient-failure retries are still in flight the stat tile '
      'keeps the dash AND the categories section keeps its skeletons',
      (tester) async {
        // NOTE — the failure must be ASYNCHRONOUS. A `thenThrow` stub throws
        // SYNCHRONOUSLY, and a synchronous build throw bypasses Riverpod's
        // retry machinery entirely: the element goes straight to a terminal
        // AsyncError after ONE call, so no retrying state ever exists to
        // observe. A Dio-backed repository never fails that way — it returns a
        // Future that completes with an error, which is what this stub models
        // and what makes the retry curve engage.
        // (Measured: sync throw = 1 call; async throw = 6 calls by t≈8.4 s.)
        //
        // B and B2 now use this same async shape under the same production
        // predicate. What separates this case from those is only how far the
        // curve is pumped: they settle to exhaustion, this one stops inside the
        // window on a bounded frame count.
        when(
          () => mockServiceRepo.listMyServices(),
        ).thenAnswer((_) async => throw const NetworkFailure());

        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        // Deliberately NOT pumpAndSettle: settling would burn the retry
        // budget entirely and land on the terminal AsyncError — i.e. re-test
        // B2. Pump ONE bounded frame landing INSIDE the retrying window
        // instead.
        //
        // A single 100 ms pump — not the four 400 ms frames this test used
        // to pump under the old 10-attempt/~38 s curve. That loop was sized
        // to clear the 1100 ms entrance animation while staying "far short
        // of the 10 attempts that would exhaust the curve"; under the
        // current 1-retry bound, 1600 ms (4×400 ms) is 5-8x PAST the ~300 ms
        // point the element already turns terminal, so it could only ever
        // observe the post-exhaustion state B2 already covers. 100 ms sits
        // inside the true `[0, ~200 ms)` retrying window (call #1 at t≈0, the
        // one retry at t≈200 ms) with room to spare before the terminal flip
        // at ~300 ms.
        await tester.pump(const Duration(milliseconds: 100));

        // Precondition: the ONE call this bound allows before the retry has
        // genuinely fired (not zero — a still-in-flight FIRST attempt, which
        // B3 already covers, would prove nothing about the retrying state
        // this case exists for). `called(1)`, not `called(greaterThan(1))`:
        // under `_kMaxTransientRetries = 1` a 2nd call means the retry has
        // ALREADY fired and failed, which is the terminal AsyncError case —
        // "more than one call" and "still retrying" can no longer both be
        // true at once, so asserting the old `greaterThan(1)` here would be
        // self-contradictory against the very state this test targets.
        verify(() => mockServiceRepo.listMyServices()).called(1);

        // Phase 351 — the categories section (and its own skeleton) lives
        // under the «Послуги» tab now. `pump()` with no duration advances
        // zero fake-clock time, so this does not touch the retry timing
        // above or below.
        await tester.tap(find.byKey(const Key('master-profile-tab-1')));
        await tester.pump();

        // (a) The stat tile shows the unresolved placeholder, NOT the failure
        // glyph — the load has not failed yet, it is still being attempted.
        final Text servicesValue = tester.widget<Text>(
          find.byKey(const Key('master-profile-services-value')),
        );
        expect(
          servicesValue.data,
          '—',
          reason:
              'mid-retry is an UNRESOLVED state, not a failed one — "?" here '
              'would declare defeat while the fetch is still being retried',
        );

        // (b) …and the categories section, reading the same AsyncValue, is in
        // its loading branch. This is the half that makes the test about
        // AGREEMENT rather than about one glyph.
        expect(
          find.byType(SkeletonBlock),
          findsNWidgets(2),
          reason:
              'the categories section must still show its two skeleton rows — '
              'if the tile says "?" while this shows shimmer, the screen is '
              'contradicting itself',
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(MasterProfileScreen)),
        );
        expect(
          find.text(l10n.errUnknown),
          findsNothing,
          reason:
              'the section must NOT have entered its error branch while '
              'retries are still pending',
        );
      },
    );

    // ── C. Empty state — "Додати послуги" CTA replaces the old empty text ────
    //
    // The zero-services empty branch of [_ProfileCategoriesSection] no longer
    // renders the old «Послуг ще немає» body text or the «Усі послуги» header
    // link. It now renders a single primary CTA (Key('btn-master-add-services'))
    // labelled l10n.masterAddServices that opens the bulk service-setup flow.
    // This is the DISCRIMINATING replacement for the previously-stale
    // `servicesEmpty` assertion: it fails if the empty branch reverts to the
    // old header + text, and it fails if the CTA is dropped.

    testWidgets(
      'C. services empty state shows the masterAddServices CTA and drops the '
      'old empty text + all-services link',
      (tester) async {
        when(
          () => mockServiceRepo.listMyServices(),
        ).thenAnswer((_) async => const <MasterService>[]);

        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // Phase 351 — the empty-state CTA lives under the «Послуги» tab now.
        await tester.tap(find.byKey(const Key('master-profile-tab-1')));
        await tester.pumpAndSettle();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(MasterProfileScreen)),
        );

        // NEW affordance — the single primary CTA is present and labelled.
        expect(
          find.byKey(const Key('btn-master-add-services')),
          findsOneWidget,
          reason:
              'the zero-services empty state must render the add-services CTA',
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('btn-master-add-services')),
            matching: find.text(l10n.masterAddServices),
          ),
          findsOneWidget,
          reason:
              'the CTA must show the masterAddServices label «Додати послуги»',
        );

        // OLD affordances — must be gone from the empty state.
        expect(
          find.text(l10n.servicesEmpty),
          findsNothing,
          reason:
              'the old «Послуг ще немає» empty body must no longer render in '
              'the zero-services empty state',
        );
        expect(
          find.text(l10n.masterAllServices),
          findsNothing,
          reason:
              'the «Усі послуги» header link is dropped in the empty state — '
              'the CTA stands alone',
        );
      },
    );

    // ── D. Data state — category card rendered + count stat tile ──────────
    //
    // The profile no longer renders flat service tiles. Instead it renders one
    // [_ProfileCategoryCard] per non-empty category bucket. A service with no
    // category goes into the '_none' bucket (key: 'profile-category-_none').
    // The stat tile (Key('master-profile-services-value')) still shows the
    // total live count.

    testWidgets('D. services data state renders category card and count stat', (
      tester,
    ) async {
      const stubServices = <MasterService>[
        MasterService(
          id: 'svc-1',
          serviceDefId: 'def-1',
          name: 'Манікюр',
          durationMinutes: 30,
          priceMin: 500,
          priceDisplay: '500 ₴',
          // no category → _none bucket
        ),
      ];
      when(
        () => mockServiceRepo.listMyServices(),
      ).thenAnswer((_) async => stubServices);

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Phase 351 — the category card lives under the «Послуги» tab now; the
      // stat tile checked below stays on the always-visible cards row.
      await tester.tap(find.byKey(const Key('master-profile-tab-1')));
      await tester.pumpAndSettle();

      // The uncategorized bucket card must be present (no category on svc-1).
      expect(
        find.byKey(const Key('profile-category-_none')),
        findsOneWidget,
        reason:
            'a service with no category must render under profile-category-_none',
      );

      // The services stat tile must display the count '1'.
      expect(
        find.byKey(const Key('master-profile-services-value')),
        findsOneWidget,
      );
      final countText = tester.widget<Text>(
        find.byKey(const Key('master-profile-services-value')),
      );
      expect(
        countText.data,
        '1',
        reason: 'Services stat tile must show the live service count',
      );
    });

    // ── E. Empty catalogue — stat tile shows '—', NOT a bare '0' ────────────
    //
    // THE requested behaviour, on THE screen it was requested for: "if an
    // independent master or salon master doesn't have services, in profile
    // services card show '-' instead of '0'".
    //
    // Test C above already pumps the same zero-services state, but asserts
    // only the categories section's CTA — the stat tile's value was never
    // read on the OWN profile, so the entire user-visible point of the change
    // was unpinned here (the public profile got the assertion; this side did
    // not). Distinct from B3: B3 covers UNRESOLVED (null count), this covers
    // RESOLVED-AND-EMPTY (data: []), which reaches the '0' arm of the switch.
    // Goes RED the moment the empty branch reverts to `list.length.toString()`.
    testWidgets(
      'E. services empty state shows the em-dash in the stat tile, not "0"',
      (tester) async {
        when(
          () => mockServiceRepo.listMyServices(),
        ).thenAnswer((_) async => const <MasterService>[]);

        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final Text servicesValue = tester.widget<Text>(
          find.byKey(const Key('master-profile-services-value')),
        );
        expect(
          servicesValue.data,
          '—',
          reason:
              'a master with no services must see the em-dash on their OWN '
              'profile — a bare "0" is the regression this change removed',
        );
        expect(
          find.descendant(
            of: find.byType(ServicesStatTile),
            matching: find.text('0'),
          ),
          findsNothing,
          reason: 'no "0" may survive inside the tile for an empty catalogue',
        );
      },
    );

    // ── F. Consolidation guard — the OWN profile builds the SHARED tile ──────
    //
    // The two profiles previously hand-rolled this tile independently, which
    // is precisely how they drifted ('0' here vs '0' there, then a fix landing
    // on one side only). Pinning the shared widget TYPE at both call sites
    // (the public side asserts the same in
    // public_master_profile_screen_test.dart) makes a re-divergence — someone
    // inlining a bare StatTile again to tweak one screen — fail the build
    // instead of silently shipping two different empty states. Without this,
    // every value assertion above could keep passing against a re-forked copy.
    testWidgets(
      'F. the own profile renders the shared ServicesStatTile, not an inline '
      'StatTile copy',
      (tester) async {
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        final Finder tile = find.byType(ServicesStatTile);
        expect(
          tile,
          findsOneWidget,
          reason:
              'the services stat must come from the shared widget so a change '
              'to the empty/error rule reaches BOTH profiles at once',
        );
        // …and it is the widget carrying THIS screen's value key, not some
        // unrelated instance elsewhere in the tree.
        expect(
          find.descendant(
            of: tile,
            matching: find.byKey(const Key('master-profile-services-value')),
          ),
          findsOneWidget,
        );
      },
    );
  });

  // ── 13a. Empty-state CTA navigation — pushes serviceSetup ─────────────────
  //
  // The zero-services CTA (Key('btn-master-add-services')) must push
  // RouteNames.serviceSetup ('/services/setup') — the SAME entry point the
  // services-list empty state uses (services_list_screen.dart onCreate →
  // _openAndRefresh(RouteNames.serviceSetup)). Pump inside a 2-route GoRouter
  // and assert (a) the setup route content is reached, (b) the router location
  // is exactly RouteNames.serviceSetup, and (c) canPop() is true — proving the
  // call used context.push (not context.go) so the swipe-back gesture works.

  group('empty-state CTA pushes serviceSetup', () {
    testWidgets(
      'tapping btn-master-add-services navigates to RouteNames.serviceSetup '
      'and leaves the back stack poppable (canPop true)',
      (tester) async {
        when(
          () => mockServiceRepo.listMyServices(),
        ).thenAnswer((_) async => const <MasterService>[]);

        // Tall surface so the categories section (section 5, near the bottom of
        // the SingleChildScrollView) is laid out and the CTA is hittable
        // without fighting the default 800×600 viewport fold.
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        // Observer records the pushed route name so the destination can be
        // pinned by route string. NOTE: go_router's currentConfiguration.uri
        // does NOT update after an imperative context.push (it keeps the base
        // location — see the group-13b note), so the pushed route is asserted
        // via the observer + the rendered stub, not via the router uri.
        final pushedRoutes = <String>[];
        final router = GoRouter(
          initialLocation: RouteNames.masterProfile,
          routes: <RouteBase>[
            GoRoute(
              path: RouteNames.masterProfile,
              builder: (_, _) => const MasterProfileScreen(),
            ),
            GoRoute(
              path: RouteNames.serviceSetup,
              builder: (_, _) =>
                  const Scaffold(body: Text('service-setup-stub')),
            ),
          ],
          observers: <NavigatorObserver>[_ProfilePushObserver(pushedRoutes)],
        );

        await tester.pumpRoutedApp(
          router,
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // Phase 351 — the empty-state CTA lives under the «Послуги» tab now.
        await tester.tap(find.byKey(const Key('master-profile-tab-1')));
        await tester.pumpAndSettle();

        final cta = find.byKey(const Key('btn-master-add-services'));
        expect(cta, findsOneWidget);
        await tester.ensureVisible(cta);
        await tester.pumpAndSettle();

        await tester.tap(cta);
        await tester.pumpAndSettle();

        // (a) The setup route content is visible — navigation reached it.
        expect(
          find.text('service-setup-stub'),
          findsOneWidget,
          reason:
              'tapping the CTA must navigate to the serviceSetup route '
              '(${RouteNames.serviceSetup})',
        );
        // (b) The observer captured a push to exactly RouteNames.serviceSetup —
        // pins the destination the services-list empty state also opens.
        expect(
          pushedRoutes,
          contains(contains(RouteNames.serviceSetup)),
          reason:
              'CTA must push /services/setup (RouteNames.serviceSetup), the '
              'same route the services-list empty state opens',
        );
        // (c) canPop() must be true — proves context.push (not go); the profile
        // stays on the back stack so left-edge swipe-back can return to it.
        expect(
          router.canPop(),
          isTrue,
          reason:
              'the CTA must use context.push so the profile remains on the '
              'back stack; if this fails the call reverted to context.go which '
              'replaces the stack and breaks swipe-back',
        );
      },
    );
  });

  // ── 13c. Section header — title removed, «Усі послуги» link right-aligned ──
  //
  // The standalone «Послуги» section-title (`masterProfileCategoriesLabel`) was
  // removed from the categories header; the header now renders ONLY the
  // right-aligned «Усі послуги» link. With services present the header renders;
  // assert the link is shown, the section-title is gone, and the pre-rename
  // «Категорії послуг» wording is gone from the whole screen.
  //
  // Discriminating count guard: `masterProfileCategoriesLabel` and the services
  // stat-tile caption `masterServicesLabel` share the same «Послуги» value.
  // With the header title removed, the stat-tile caption is the ONLY «Послуги»
  // on screen → findsOneWidget. If the section-title regresses (re-added to the
  // header), this becomes findsNWidgets(2) and fails.

  group('services section header title removed + link right-aligned', () {
    testWidgets('non-empty state drops the «Послуги» section-title, keeps the '
        '«Усі послуги» link, and never shows the old «Категорії послуг»', (
      tester,
    ) async {
      when(() => mockServiceRepo.listMyServices()).thenAnswer(
        (_) async => const <MasterService>[
          MasterService(
            id: 'svc-1',
            serviceDefId: 'def-1',
            name: 'Манікюр',
            durationMinutes: 30,
            priceMin: 500,
            priceDisplay: '500 ₴',
            category: 'MANICURE',
          ),
        ],
      );

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
          categories: const <ServiceCategoryOption>[
            ServiceCategoryOption(name: 'MANICURE', displayName: 'Манікюр'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Phase 351 — the categories section lives under the «Послуги» tab now.
      await tester.tap(find.byKey(const Key('master-profile-tab-1')));
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(MasterProfileScreen)),
      );

      // The right-aligned «Усі послуги» link is the sole header affordance in
      // the has-services state — it must render.
      expect(
        find.text(l10n.masterAllServices),
        findsOneWidget,
        reason:
            'the categories header must render the «Усі послуги» link in the '
            'has-services state',
      );
      // The standalone «Послуги» section-title was removed from the header.
      // Structural guard (value «Послуги» collides with the stat-tile caption
      // and the nav-bar tile, so a screen-wide count is not discriminating):
      // scope to the header Row — the nearest Row ancestor of the «Усі послуги»
      // link — and assert it contains no «Послуги» section-title sibling. A
      // regression that re-adds the title into the header Row fails here.
      final Finder headerLinkTap = find
          .ancestor(
            of: find.text(l10n.masterAllServices),
            matching: find.byType(GestureDetector),
          )
          .first;
      final Finder headerRow = find
          .ancestor(of: headerLinkTap, matching: find.byType(Row))
          .first;
      expect(
        find.descendant(
          of: headerRow,
          matching: find.text(l10n.masterProfileCategoriesLabel),
        ),
        findsNothing,
        reason:
            'the «Послуги» section-title must be gone from the categories '
            'header Row; only the right-aligned link may render there',
      );
      // The OLD wording must be gone from the entire screen.
      expect(
        find.text('Категорії послуг'),
        findsNothing,
        reason:
            'the pre-rename «Категорії послуг» header must no longer appear '
            'anywhere on the profile screen',
      );
    });
  });

  // ── 13b. Menu button — push-not-go regression guard ─────────────────────────
  //
  // The monolithic edit screen was replaced by a settings hub: the profile's
  // top-right button changed from btn-edit-master (→ masterEdit) to
  // btn-menu-master (→ masterMenu), and the onTap uses `context.push(...)` not
  // `context.go(...)`. `push` stacks the destination on top of the current
  // route; `go` replaces the stack. The swipe-back gesture REQUIRES a poppable
  // stack — if the call reverts to `go`, `canPop()` returns false on the hub
  // and the back gesture silently breaks.
  //
  // Strategy: pump inside a 2-route GoRouter (/master/profile + /master/menu).
  // After tapping the menu button, assert:
  //   (a) the router has navigated to RouteNames.masterMenu; AND
  //   (b) `router.canPop()` is true — proving push (not go) was used.

  group('menu button pushes masterMenu (swipe-back regression guard)', () {
    // NOTE on go_router path inspection in tests:
    // `routeInformationProvider.value.uri.path` reflects the initial location
    // and does NOT update after a `context.push(...)`. Use `find` assertions and
    // `router.canPop()` instead — `canPop()` is true only when a back-stack entry
    // exists, which proves `push` (not `go`) was used.

    testWidgets('tapping the menu button renders the hub and leaves back stack '
        'poppable (canPop true)', (tester) async {
      final router = GoRouter(
        initialLocation: RouteNames.masterProfile,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (_, _) => const MasterProfileScreen(),
          ),
          GoRoute(
            path: RouteNames.masterMenu,
            builder: (_, _) => const Scaffold(body: Text('hub-screen-stub')),
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Confirm the menu button is present (data state rendered).
      final menuBtn = find.byKey(const Key('btn-menu-master'));
      expect(
        menuBtn,
        findsOneWidget,
        reason:
            'menu button (Key btn-menu-master) must be present in the data state',
      );

      await tester.tap(menuBtn);
      await tester.pumpAndSettle();

      // (a) The hub stub content must be visible — confirms navigation
      // reached the /master/menu route.
      expect(
        find.text('hub-screen-stub'),
        findsOneWidget,
        reason:
            'tapping the menu button must navigate to the masterMenu screen '
            '(${RouteNames.masterMenu})',
      );

      // (b) canPop() must be true — proves push was used, not go.
      // With go() the navigator stack is replaced: canPop() returns false.
      // With push() the profile is still on the stack: canPop() returns true.
      expect(
        router.canPop(),
        isTrue,
        reason:
            'after tapping the menu button, canPop() must be true — '
            'the profile screen must remain on the back stack so the '
            'left-edge swipe-back gesture can return to it. '
            'If this fails, the call reverted to context.go() which '
            'replaces the stack and breaks swipe-back.',
      );
    });

    testWidgets('navigating back from masterMenu returns to masterProfile', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: RouteNames.masterProfile,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (_, _) => const MasterProfileScreen(),
          ),
          GoRoute(
            path: RouteNames.masterMenu,
            builder: (_, _) => const Scaffold(body: Text('hub-screen-stub')),
          ),
        ],
      );

      await tester.pumpRoutedApp(
        router,
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      // Push onto the hub screen.
      await tester.tap(find.byKey(const Key('btn-menu-master')));
      await tester.pumpAndSettle();
      // Verify we are on the hub screen.
      expect(find.text('hub-screen-stub'), findsOneWidget);

      // Pop back (simulates swipe-back / system back).
      router.pop();
      await tester.pumpAndSettle();

      // The profile screen content must be visible again — confirms the
      // back-stack was restored after pop.
      expect(
        find.text('hub-screen-stub'),
        findsNothing,
        reason: 'hub screen must be gone after pop',
      );
      expect(
        find.byKey(const Key('master-profile-name')),
        findsOneWidget,
        reason:
            'popping the masterEdit screen must return to masterProfile — '
            'confirms a true back-stack exists after the push',
      );
    });
  });

  // ── 13c. Phase 363 — the global notification bell, left of the burger ──────
  //
  // «Мій профіль» is this role's landing tab and the ONE master header that
  // carries the bell. It sits left of the burger with the client top bar's
  // 12 dp gap, and nothing else on the header moves: the burger stays pinned
  // right and the Stack-centred title stays centred.

  group('notification bell in the header (phase 363)', () {
    GoRouter bellRouter() => GoRouter(
      initialLocation: RouteNames.masterProfile,
      routes: <RouteBase>[
        GoRoute(
          path: RouteNames.masterProfile,
          builder: (_, _) => const MasterProfileScreen(),
        ),
        GoRoute(
          path: RouteNames.notifications,
          builder: (_, _) => const Scaffold(body: Text('feed-stub')),
        ),
      ],
    );

    Future<void> pumpBell(
      WidgetTester tester,
      GoRouter router, {
      List<Object> extra = const <Object>[],
    }) async {
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
          ...extra,
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('should_sitLeftOfTheBurger_with12dpGap_andNothingElseMoves', (
      tester,
    ) async {
      final GoRouter router = bellRouter();
      addTearDown(router.dispose);
      await pumpBell(tester, router);

      final Rect bell = tester.getRect(
        find.byKey(const Key('master_profile_bell_button')),
      );
      final Rect burger = tester.getRect(
        find.byKey(const Key('btn-menu-master')),
      );
      final double width = tester.getSize(find.byType(MaterialApp)).width;

      expect(bell.right, lessThan(burger.left));
      expect(burger.left - bell.right, VelvetSpacing.sm + 4);
      // The burger stays pinned to the right gutter, as it was before.
      expect(burger.right, width - VelvetSpacing.lg);
      // The Stack-centred title does not shift for the wider trailing slot.
      final String title = AppLocalizations.of(
        tester.element(find.byType(MasterProfileScreen)),
      ).masterProfileTitle;
      expect(tester.getCenter(find.text(title)).dx, closeTo(width / 2, 1));
    });

    testWidgets('should_showTheUnreadDot_fromTheGlobalCount', (tester) async {
      final GoRouter router = bellRouter();
      addTearDown(router.dispose);
      await pumpBell(
        tester,
        router,
        extra: <Object>[
          unreadNotificationsProvider.overrideWith(_TwoUnread.new),
        ],
      );

      expect(
        tester
            .widget<AppIcon>(find.byKey(NotificationBellButton.bellIconKey))
            .asset,
        BeauticaAssetIcons.notificationUnread,
      );
    });

    testWidgets('should_showThePlainBell_whenNothingIsUnread', (tester) async {
      final GoRouter router = bellRouter();
      addTearDown(router.dispose);
      await pumpBell(tester, router);

      expect(
        tester
            .widget<AppIcon>(find.byKey(NotificationBellButton.bellIconKey))
            .asset,
        BeauticaAssetIcons.notificationPlain,
      );
    });

    testWidgets('should_pushTheFeed_andKeepABackStack_whenTheBellIsTapped', (
      tester,
    ) async {
      final GoRouter router = bellRouter();
      addTearDown(router.dispose);
      await pumpBell(tester, router);

      await tester.tap(find.byKey(const Key('master_profile_bell_button')));
      await tester.pumpAndSettle();

      expect(find.text('feed-stub'), findsOneWidget);
      expect(router.canPop(), isTrue, reason: 'push, never go');
    });
  });

  // ── 14. Services section — category cards (profile-category-cards feature) ──
  //
  // The profile screen no longer renders a flat tile list or a bounded
  // scroller. Instead it groups the master's services by category and renders
  // one [_ProfileCategoryCard] per non-empty bucket. Each card has a stable
  // Key('profile-category-<UPPER_SLUG>') (or 'profile-category-_none' for
  // uncategorized services). Tapping a card navigates to
  // RouteNames.services?expandCategory=<slug>.

  group('services section — category cards', () {
    // Minimal router that hosts MasterProfileScreen at /profile and
    // accepts pushes to /services without throwing "no route found".
    // Uses flat single-segment paths to avoid go_router nesting ambiguity.
    GoRouter buildRouter({required List<String> pushedRoutes}) => GoRouter(
      initialLocation: '/profile',
      routes: <RouteBase>[
        GoRoute(
          path: '/profile',
          builder: (context, _) => const MasterProfileScreen(),
        ),
        GoRoute(
          path: RouteNames.services,
          builder: (context, _) => const Scaffold(body: Text('services-page')),
        ),
      ],
      observers: <NavigatorObserver>[_ProfilePushObserver(pushedRoutes)],
    );

    // ── 1. One card per non-empty category rendered ───────────────────────────

    testWidgets('1. renders one profile-category card per non-empty category', (
      tester,
    ) async {
      when(() => mockServiceRepo.listMyServices()).thenAnswer(
        (_) async => const <MasterService>[
          MasterService(
            id: 'svc-1',
            serviceDefId: 'def-1',
            name: 'Манікюр',
            durationMinutes: 30,
            priceMin: 500,
            priceDisplay: '500 ₴',
            category: 'MANICURE',
          ),
          MasterService(
            id: 'svc-2',
            serviceDefId: 'def-2',
            name: 'Брови',
            durationMinutes: 30,
            priceMin: 300,
            priceDisplay: '300 ₴',
            category: 'BROWS',
          ),
        ],
      );
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
          categories: const <ServiceCategoryOption>[
            ServiceCategoryOption(name: 'MANICURE', displayName: 'Манікюр'),
            ServiceCategoryOption(name: 'BROWS', displayName: 'Брови'),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Phase 351 — category cards live under the «Послуги» tab now.
      await tester.tap(find.byKey(const Key('master-profile-tab-1')));
      await tester.pumpAndSettle();

      // One card per non-empty category — keys use the upper-cased slug.
      expect(
        find.byKey(const Key('profile-category-MANICURE')),
        findsOneWidget,
        reason: 'MANICURE category must render a profile card',
      );
      expect(
        find.byKey(const Key('profile-category-BROWS')),
        findsOneWidget,
        reason: 'BROWS category must render a profile card',
      );
    });

    // ── 2. Categories with zero services are not rendered ─────────────────────

    testWidgets(
      '2. empty categories produce no card (only non-empty buckets shown)',
      (tester) async {
        // Only one service → MANICURE bucket has 1 entry, BROWS bucket absent.
        when(() => mockServiceRepo.listMyServices()).thenAnswer(
          (_) async => const <MasterService>[
            MasterService(
              id: 'svc-1',
              serviceDefId: 'def-1',
              name: 'Манікюр',
              durationMinutes: 30,
              priceMin: 500,
              priceDisplay: '500 ₴',
              category: 'MANICURE',
            ),
          ],
        );
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            categories: const <ServiceCategoryOption>[
              ServiceCategoryOption(name: 'MANICURE', displayName: 'Манікюр'),
              ServiceCategoryOption(name: 'BROWS', displayName: 'Брови'),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Phase 351 — category cards live under the «Послуги» tab now.
        await tester.tap(find.byKey(const Key('master-profile-tab-1')));
        await tester.pumpAndSettle();

        // MANICURE card present; BROWS has no services so no card rendered.
        expect(
          find.byKey(const Key('profile-category-MANICURE')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('profile-category-BROWS')),
          findsNothing,
          reason: 'a category with zero services must produce no profile card',
        );
      },
    );

    // ── 3. Uncategorized services land in the _none bucket ────────────────────

    testWidgets(
      '3. services without a category render under profile-category-_none',
      (tester) async {
        when(() => mockServiceRepo.listMyServices()).thenAnswer(
          (_) async => const <MasterService>[
            MasterService(
              id: 'svc-z',
              serviceDefId: 'def-z',
              name: 'Без категорії',
              durationMinutes: 20,
              priceMin: 100,
              priceDisplay: '100 ₴',
              // no category → empty string → _none bucket
            ),
          ],
        );
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // Phase 351 — category cards live under the «Послуги» tab now.
        await tester.tap(find.byKey(const Key('master-profile-tab-1')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('profile-category-_none')),
          findsOneWidget,
          reason:
              'services without a category must land in the _none bucket card',
        );
      },
    );

    // ── 4. Tapping a card navigates to /services?expandCategory=<slug> ────────
    //
    // Strategy: pump inside a full GoRouter context. After tapping the card,
    // assert that the router's current URI contains the services path and the
    // expandCategory query param — no observer needed.

    testWidgets(
      '4. tapping a category card navigates to /services?expandCategory=<slug>',
      (tester) async {
        when(() => mockServiceRepo.listMyServices()).thenAnswer(
          (_) async => const <MasterService>[
            MasterService(
              id: 'svc-1',
              serviceDefId: 'def-1',
              name: 'Манікюр',
              durationMinutes: 30,
              priceMin: 500,
              priceDisplay: '500 ₴',
              category: 'MANICURE',
            ),
          ],
        );
        final pushedRoutes = <String>[];
        final router = buildRouter(pushedRoutes: pushedRoutes);

        // Use a tall test surface so the category card section (section 5)
        // is visible without needing to scroll (avoids hittability issues
        // with SingleChildScrollView in the 800×600 default test viewport).
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpRoutedApp(
          router,
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            categories: const <ServiceCategoryOption>[
              ServiceCategoryOption(name: 'MANICURE', displayName: 'Манікюр'),
            ],
          ),
        );
        // Settle all microtasks (master data, services data, categories data)
        // and the 1100 ms entrance animation. pumpAndSettle is safe here
        // because the data state renders no repeating animations.
        await tester.pumpAndSettle();

        // Phase 351 — category cards live under the «Послуги» tab now.
        await tester.tap(find.byKey(const Key('master-profile-tab-1')));
        await tester.pumpAndSettle();

        // The card must be in the tree and on-screen (tall viewport ensures
        // the category section is fully visible without scrolling).
        final cardFinder = find.byKey(const Key('profile-category-MANICURE'));
        expect(
          cardFinder,
          findsOneWidget,
          reason: 'MANICURE card must be rendered after data resolves',
        );

        await tester.tap(cardFinder);
        await tester.pumpAndSettle();

        // The observer records the pushed route name (go_router sets this to
        // the path, e.g. '/services'). Verify navigation happened and that
        // the observer captured the services route.
        expect(
          pushedRoutes,
          contains(contains(RouteNames.services)),
          reason:
              'tapping a category card must push the services route '
              '(/services path)',
        );
      },
    );
  });

  // ── 15. Instagram contact tile — launch / no-launch behavior ───────────────
  //
  // The Instagram ContactTile (Key('master-contact-instagram')) onTap funnels
  // through _openInstagram → canonicalInstagramUri → launchUrl. These tests
  // assert the OBSERVABLE security contract:
  //   • a valid handle → launchUrl invoked with the canonical
  //     `https://instagram.com/<handle>` URL.
  //   • a full canonical URL → launchUrl invoked with that exact URL.
  //   • null / '—' → NO launch + localized masterInstagramOpenError
  //     error VelvetSnack.
  //
  // The platform launcher is mocked (UrlLauncherPlatform.instance) so no real
  // intent/browser fires and the URL string handed to it can be captured.
  // Widget lookups use the tile Key, never raw Ukrainian finders; the
  // VelvetSnack text is resolved via l10n from the live tree (no hardcoded
  // string). VelvetSnack renders on the ROOT overlay (a sibling of the
  // screen, never a descendant) — see test/helpers/velvet_snack_matchers.dart.

  group('instagram contact tile — launch behavior', () {
    late _MockUrlLauncher launcher;
    late UrlLauncherPlatform originalPlatform;

    setUp(() {
      originalPlatform = UrlLauncherPlatform.instance;
      launcher = _MockUrlLauncher();
      UrlLauncherPlatform.instance = launcher;
      registerFallbackValue(const LaunchOptions());
    });

    tearDown(() {
      // Restore the real platform so other test files are unaffected.
      UrlLauncherPlatform.instance = originalPlatform;
    });

    /// Pumps the screen on a tall viewport so the contacts section (the last
    /// staggered reveal, section 6) is laid out, then scrolls the Instagram
    /// tile into view so [WidgetTester.tap] lands on it. The default 800×600
    /// surface leaves the tile below the fold → tap misses the hit-test.
    Future<Finder> pumpAndRevealInstagramTile(
      WidgetTester tester, {
      required Master master,
    }) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: AsyncData<Master>(master),
          repo: repo,
          serviceRepo: mockServiceRepo,
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byKey(const Key('master-contact-instagram'));
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      return tile;
    }

    testWidgets(
      'tapping the instagram tile with a valid handle launches the canonical '
      'https://instagram.com/<handle> URL',
      (tester) async {
        // Stub the launcher to report success — captures the URL via the
        // when() matcher so we can assert the exact string.
        when(
          () => launcher.launchUrl(any(), any()),
        ).thenAnswer((_) async => true);

        final tile = await pumpAndRevealInstagramTile(
          tester,
          master: _stubMaster.copyWith(instagram: '@olena_nails'),
        );

        await tester.tap(tile);
        await tester.pumpAndSettle();

        // launchUrl must have been called exactly once with the canonical URL —
        // the leading "@" stripped and the canonical host composed.
        final captured = verify(
          () => launcher.launchUrl(captureAny(), any()),
        ).captured;
        expect(captured, hasLength(1));
        expect(captured.single, 'https://instagram.com/olena_nails');
      },
    );

    testWidgets(
      'tapping the instagram tile with a full canonical URL launches it as-is',
      (tester) async {
        when(
          () => launcher.launchUrl(any(), any()),
        ).thenAnswer((_) async => true);

        final tile = await pumpAndRevealInstagramTile(
          tester,
          master: _stubMaster.copyWith(
            instagram: 'https://instagram.com/olena_nails',
          ),
        );

        await tester.tap(tile);
        await tester.pumpAndSettle();

        final captured = verify(
          () => launcher.launchUrl(captureAny(), any()),
        ).captured;
        expect(captured.single, 'https://instagram.com/olena_nails');
      },
    );

    testWidgets(
      'tapping the instagram tile when instagram is null does NOT launch and '
      'shows the masterInstagramOpenError error VelvetSnack',
      (tester) async {
        when(
          () => launcher.launchUrl(any(), any()),
        ).thenAnswer((_) async => true);

        // _stubMaster has instagram == null → value renders as '—'.
        final tile = await pumpAndRevealInstagramTile(
          tester,
          master: _stubMaster,
        );

        await tester.tap(tile);
        await pumpVelvetSnackIn(tester); // let the VelvetSnack insert + settle.

        // No launch attempt — canonicalInstagramUri(null) returned null.
        verifyNever(() => launcher.launchUrl(any(), any()));

        // The localized error VelvetSnack must be shown (resolved via l10n,
        // not a hardcoded Ukrainian literal).
        final l10n = AppLocalizations.of(
          tester.element(find.byType(MasterProfileScreen)),
        );
        expectVelvetSnack(
          l10n.masterInstagramOpenError,
          variant: VelvetSnackVariant.error,
        );

        await pumpPastVelvetSnack(tester); // drain the dwell Timer
      },
    );

    testWidgets(
      'tapping the instagram tile when value is the "—" sentinel does NOT '
      'launch and shows the error VelvetSnack',
      (tester) async {
        when(
          () => launcher.launchUrl(any(), any()),
        ).thenAnswer((_) async => true);

        final tile = await pumpAndRevealInstagramTile(
          tester,
          master: _stubMaster.copyWith(instagram: '—'),
        );

        await tester.tap(tile);
        await pumpVelvetSnackIn(tester);

        verifyNever(() => launcher.launchUrl(any(), any()));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(MasterProfileScreen)),
        );
        expectVelvetSnack(
          l10n.masterInstagramOpenError,
          variant: VelvetSnackVariant.error,
        );

        await pumpPastVelvetSnack(tester); // drain the dwell Timer
      },
    );

    testWidgets('when the launcher reports failure (returns false) the error '
        'VelvetSnack is shown', (tester) async {
      // Valid handle so the URL passes the allow-list, but the platform
      // launcher fails — the screen must surface the localized error.
      when(
        () => launcher.launchUrl(any(), any()),
      ).thenAnswer((_) async => false);

      final tile = await pumpAndRevealInstagramTile(
        tester,
        master: _stubMaster.copyWith(instagram: 'olena_nails'),
      );

      await tester.tap(tile);
      await tester.pumpAndSettle();

      // launch was attempted with the canonical URL...
      final captured = verify(
        () => launcher.launchUrl(captureAny(), any()),
      ).captured;
      expect(captured.single, 'https://instagram.com/olena_nails');

      // ...but failed, so the error VelvetSnack appears. pumpAndSettle
      // above already drove it through its full lifecycle, so a plain
      // find.text (not expectVelvetSnack) is enough here.
      final l10n = AppLocalizations.of(
        tester.element(find.byType(MasterProfileScreen)),
      );
      expect(find.text(l10n.masterInstagramOpenError), findsOneWidget);
    });
  });

  // ── professionalTitle rendering (feat/provider-professional-title) ─────────

  group('professionalTitle rendering', () {
    testWidgets(
      'renders the professionalTitle below the master name when set',
      (tester) async {
        const masterWithTitle = Master(
          id: 'user-1',
          firstName: 'Тест',
          lastName: 'Майстер',
          professionalTitle: 'Майстер манікюру',
          avgRating: 4.8,
          reviewCount: 10,
          type: MasterType.independentMaster,
        );

        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(masterWithTitle),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-profile-professional-title')),
          findsOneWidget,
          reason:
              'the professional-title widget must be present in the tree when '
              'Master.professionalTitle is non-null and non-empty',
        );
        expect(find.text('Майстер манікюру'), findsOneWidget);
      },
    );

    testWidgets(
      'does NOT render the professional-title widget when professionalTitle '
      'is null',
      (tester) async {
        // _stubMaster has no professionalTitle (null by default).
        await tester.pumpApp(
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('master-profile-professional-title')),
          findsNothing,
          reason:
              'the professional-title widget must be absent when '
              'Master.professionalTitle is null',
        );
        // The name row must still be present.
        expect(find.byKey(const Key('master-profile-name')), findsOneWidget);
      },
    );
  });

  // ── 16. RoleChip label-switching ──────────────────────────────────────────
  //
  // The chip is now unconditional. When professionalTitle is set it carries the
  // 'master-profile-professional-title' key and shows the title as its label;
  // when null/empty the key is absent and the chip shows the master-type role
  // label instead. These tests pin both branches of that contract.

  group(
    'RoleChip visibility — label switches between professionalTitle and role label',
    () {
      testWidgets(
        'shows professionalTitle text inside RoleChip when professionalTitle is set',
        (tester) async {
          const masterWithTitle = Master(
            id: 'user-1',
            firstName: 'Тест',
            lastName: 'Майстер',
            professionalTitle: 'Стиліст',
            avgRating: 4.8,
            reviewCount: 10,
            type: MasterType.independentMaster,
          );

          await tester.pumpApp(
            const MasterProfileScreen(),
            overrides: _buildOverrides(
              masterState: const AsyncData<Master>(masterWithTitle),
              repo: repo,
              serviceRepo: mockServiceRepo,
            ),
          );
          await tester.pumpAndSettle();

          // The chip carries the professional-title key when professionalTitle is set.
          expect(
            find.byKey(const Key('master-profile-professional-title')),
            findsOneWidget,
          );
          // The chip is always present (unconditional).
          expect(find.byType(RoleChip), findsOneWidget);
          // The title text is rendered inside the chip, not as a standalone Text.
          expect(
            find.descendant(
              of: find.byType(RoleChip),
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
          const MasterProfileScreen(),
          overrides: _buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
          ),
        );
        await tester.pumpAndSettle();

        // The title key is null when showing the role label — so absent from the tree.
        expect(
          find.byKey(const Key('master-profile-professional-title')),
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

  // ── Phase 405 (9.10) — the independent master EDITS their portfolio ─────
  group('portfolio editing (phase 405)', () {
    const List<PortfolioPhoto> photos = <PortfolioPhoto>[
      PortfolioPhoto(id: 'p1', url: 'https://media.test/1.webp'),
      PortfolioPhoto(id: 'p2', url: 'https://media.test/2.webp'),
    ];
    const PortfolioPhoto fresh = PortfolioPhoto(
      id: 'fresh',
      url: 'https://media.test/fresh.webp',
    );
    const PortfolioOwner own = PortfolioOwner.masterSelf('user-1');
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('uk'));
    late Directory scratch;
    late Directory outside;
    late ScriptedPickGateway gw;
    late ScriptedPortfolioMedia media;

    setUp(() {
      scratch = Directory.systemTemp.createTempSync('master_portfolio_scr');
      outside = Directory.systemTemp.createTempSync('master_portfolio_out');
      gw = ScriptedPickGateway(scratch: scratch, outside: outside)
        ..multiPickCount = 1;
      media = ScriptedPortfolioMedia(photos);
    });
    tearDown(() {
      deleteScratchDir(scratch);
      deleteScratchDir(outside);
    });

    Future<void> pumpOwn(WidgetTester tester) async {
      await tester.pumpApp(
        // Phase 617: the gallery batch summary is the top pill's job; the app
        // mounts its host in `main.dart`'s builder, the test here.
        const Stack(
          fit: StackFit.expand,
          children: <Widget>[MasterProfileScreen(), PhotoUploadPillHost()],
        ),
        overrides: <Object>[
          ..._buildOverrides(
            masterState: const AsyncData<Master>(_stubMaster),
            repo: repo,
            serviceRepo: mockServiceRepo,
            media: media,
          ),
          secureStorageProvider.overrideWithValue(FakeSecureStorage()),
          mediaPickServiceProvider.overrideWithValue(
            MediaPickService(gw, tempDir: () async => scratch),
          ),
        ],
      );
      await tester.pumpAndSettle();
    }

    Future<void> realTurnsUntil(
      WidgetTester tester,
      bool Function() cond,
    ) async {
      final Stopwatch clock = Stopwatch()..start();
      while (!cond() && clock.elapsed < const Duration(seconds: 5)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        // fixed-wait-ok: one frame per real-async turn inside a bounded poll.
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        cond(),
        isTrue,
        reason: 'condition never held (${clock.elapsedMilliseconds} ms)',
      );
    }

    testWidgets('own profile: add tile, a remove badge per photo, '
        '«Портфоліо · 2/30»', (tester) async {
      await pumpOwn(tester);
      expect(find.byKey(const Key('portfolio-add-tile')), findsOneWidget);
      for (final PortfolioPhoto p in photos) {
        expect(
          find.byKey(Key('portfolio-photo-delete-${p.id}')),
          findsOneWidget,
        );
      }
      expect(
        find.text(l10n.portfolioLabelWithCount(2, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
    });

    Future<void> startUpload(WidgetTester tester) async {
      final Finder add = find.byKey(const Key('portfolio-add-tile'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('image-source-gallery')));
      await realTurnsUntil(tester, () => media.uploaded.isNotEmpty);
      await tester.pump();
    }

    /// Phase 617 — waits for the pill to show the gallery batch RESULT
    /// [text], checks its variant and that no batch snack was shown.
    Future<void> awaitPillResult(
      WidgetTester tester,
      String text,
      VelvetSnackVariant variant,
    ) async {
      await realTurnsUntil(tester, () => find.text(text).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 250)); // fade in
      expect(find.byType(VelvetSnack), findsNothing, reason: 'the pill');
      expect(
        tester
            .widget<PhotoUploadPill>(find.byType(PhotoUploadPill))
            .progress
            .result
            ?.variant,
        variant,
      );
    }

    /// Plays the pill's dwell + fade-out so no timer outlives the test
    /// (explicit `pump(Duration)`: `pumpAndSettle` never fires a Timer).
    Future<void> drainPill(WidgetTester tester) async {
      await tester.pump(kPhotoUploadPillProblemDwell);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> awaitSnack(WidgetTester tester) async {
      await realTurnsUntil(
        tester,
        () => find.byType(VelvetSnack).evaluate().isNotEmpty,
      );
      await pumpVelvetSnackIn(tester);
    }

    /// Scrolls [f] into view, taps it, settles.
    Future<void> tapSettled(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    /// Switches to profile tab [index]. The tab bar sits under the sticky
    /// header after the rail scroll — centre it first.
    Future<void> switchTab(WidgetTester tester, int index) async {
      final Finder tab = find.byKey(Key('master-profile-tab-$index'));
      await Scrollable.ensureVisible(tester.element(tab), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
    }

    /// Ten 16 ms frames — frames DURING the upload / while the rail is
    /// unmounted are the point of the lifetime test.
    Future<void> pumpFrames(WidgetTester tester) async {
      for (int i = 0; i < 10; i++) {
        // fixed-wait-ok: bounded frame run, the frames themselves are tested.
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    /// Delete badge of photo [id] → the confirm dialog's confirm button.
    Future<void> confirmDelete(WidgetTester tester, String id) async {
      await tapSettled(tester, find.byKey(Key('portfolio-photo-delete-$id')));
      await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
      await tester.pumpAndSettle();
    }

    /// Add tile → the source sheet → dismissed via its modal barrier.
    Future<void> openAndCloseSourceSheet(WidgetTester tester) async {
      await tapSettled(tester, find.byKey(const Key('portfolio-add-tile')));
      expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
      await tester.tapAt(const Offset(8, 8)); // the modal barrier
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('image-source-gallery')), findsNothing);
    }

    /// Delete badge of photo [id] → the dialog → dismissed.
    Future<void> openAndDismissDeleteDialog(
      WidgetTester tester,
      String id,
    ) async {
      await tapSettled(tester, find.byKey(Key('portfolio-photo-delete-$id')));
      expect(find.byKey(const Key('portfolio-delete-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('portfolio-delete-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('portfolio-delete-dialog')), findsNothing);
    }

    testWidgets('Q5 — a failed add keeps a failed tile with retry + the '
        'failure pill', (tester) async {
      await pumpOwn(tester);
      await startUpload(tester);
      media.result.completeError(const UploadNetworkFailure());
      // Phase 613 — a gallery batch ends in ONE summary (617: on the pill).
      await awaitPillResult(
        tester,
        l10n.portfolioPhotosAddFailed(1, 1),
        VelvetSnackVariant.error,
      );
      expect(find.byType(UploadFailedOverlay), findsOneWidget);
      expect(find.byKey(const Key('upload-retry')), findsOneWidget);
      expect(
        find.text(l10n.portfolioLabelWithCount(3, kPortfolioMaxPhotos)),
        findsOneWidget,
        reason: 'the failed upload still counts toward the cap',
      );
      await drainPill(tester);
    });

    testWidgets('Q5 — a server 409 limit → the limit ERROR pill (MED-39)', (
      tester,
    ) async {
      await pumpOwn(tester);
      await startUpload(tester);
      media.result.completeError(const PortfolioLimitReachedFailure());
      await awaitPillResult(
        tester,
        l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
        VelvetSnackVariant.error,
      );
      await drainPill(tester);
    });

    testWidgets('MED-39 — at 30 photos the add tile shows; a tap opens no '
        'sheet and shows the limit error', (tester) async {
      media = ScriptedPortfolioMedia(<PortfolioPhoto>[
        for (int i = 0; i < kPortfolioMaxPhotos; i++)
          PortfolioPhoto(id: 'c$i', url: 'https://media.test/c$i.webp'),
      ]);
      await pumpOwn(tester);
      final Finder add = find.byKey(const Key('portfolio-add-tile'));
      expect(add, findsOneWidget);
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pump();
      await awaitSnack(tester);
      expect(find.byKey(const Key('image-source-gallery')), findsNothing);
      expect(gw.lastMultiLimit, isNull);
      expect(media.uploaded, isEmpty);
      expectVelvetSnack(
        l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('Q5 — optimistic: the photo hides while the delete is in '
        'flight; a failure brings it back with the delete-failed snack', (
      tester,
    ) async {
      final Completer<void> hold = Completer<void>();
      media
        ..holdDelete = hold
        ..deleteFailure = const UploadNetworkFailure();
      await pumpOwn(tester);
      await confirmDelete(tester, 'p2');
      expect(media.deletes, <(PortfolioOwner, String)>[(own, 'p2')]);
      expect(
        find.byKey(const Key('portfolio-photo-p2')),
        findsNothing,
        reason: 'hidden while the delete is in flight',
      );

      hold.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('portfolio-photo-p2')), findsOneWidget);
      expectVelvetSnack(
        l10n.portfolioDeleteFailed,
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('Q1 — an upload that lands while «Послуги» is open (the rail '
        'is unmounted) still shows «Фото додано» on the pill', (tester) async {
      await pumpOwn(tester);
      await startUpload(tester);
      await switchTab(tester, 1);
      expect(find.byType(PortfolioRail), findsNothing);

      media.result.complete(fresh);
      await awaitPillResult(
        tester,
        l10n.portfolioPhotoAdded,
        VelvetSnackVariant.success,
      );
      expect(find.byType(PortfolioRail), findsNothing, reason: 'still away');
      await drainPill(tester);
    });

    testWidgets('delete: badge → confirm → request for the OWN portfolio → '
        'tile gone', (tester) async {
      await pumpOwn(tester);
      await confirmDelete(tester, 'p2');
      expect(media.deletes, <(PortfolioOwner, String)>[(own, 'p2')]);
      expect(find.byKey(const Key('portfolio-photo-p2')), findsNothing);
      expect(find.byKey(const Key('portfolio-photo-p1')), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('perf (cycle 2) — after a delete, pushing / popping the add '
        'sheet and the delete dialog does NOT rebuild the rail (the result '
        'sink registers no route-status dependency)', (tester) async {
      await pumpOwn(tester);
      // `_OwnPortfolioRailState.build` returns a fresh PortfolioRail every
      // time: the SAME instance afterwards means the rail state never rebuilt.
      Widget rail() => tester.widget(find.byType(PortfolioRail));

      // A completed delete runs the result sink (`resultHost` resolved).
      await confirmDelete(tester, 'p2');
      expect(media.deletes, <(PortfolioOwner, String)>[(own, 'p2')]);
      await pumpPastVelvetSnack(tester);

      final Widget before = rail();
      await openAndCloseSourceSheet(tester);
      expect(rail(), same(before), reason: 'sheet push / pop rebuilt the rail');

      await openAndDismissDeleteDialog(tester, 'p1');
      expect(
        rail(),
        same(before),
        reason: 'dialog push / pop rebuilt the rail',
      );
      expect(media.deletes, hasLength(1), reason: 'dismiss deletes nothing');
    });

    testWidgets('CONTROLLER LIFETIME — an in-flight upload survives frames '
        'and a switch to «Послуги» and back; never cancelled, then lands', (
      tester,
    ) async {
      await pumpOwn(tester);
      await startUpload(tester);
      expect(media.uploaded.single, own);
      media.progress.add(0.5);
      await pumpFrames(tester);
      expect(find.byType(UploadProgressOverlay), findsOneWidget);
      expect(media.cancelCalls, 0);

      await switchTab(tester, 1);
      expect(find.byType(PortfolioRail), findsNothing);
      await pumpFrames(tester);
      expect(media.cancelCalls, 0, reason: 'the screen keeps it alive');

      await switchTab(tester, 0);
      expect(find.byType(UploadProgressOverlay), findsOneWidget);
      media.result.complete(fresh);
      await realTurnsUntil(
        tester,
        () => find
            .byKey(const Key('portfolio-photo-fresh'))
            .evaluate()
            .isNotEmpty,
      );
      expect(media.cancelCalls, 0);
      await pumpPastVelvetSnack(tester);
    });
  });

  // ── Phase 665 — compact setup card (MAS-52) ──────────────────────────────

  group('setup card (phase 665)', () {
    Future<void> pumpScreen(
      WidgetTester tester,
      List<Object> hubOverrides, {
      bool tall = true,
    }) async {
      if (tall) {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      }
      await tester.pumpApp(
        const MasterProfileScreen(),
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
          hubOverrides: hubOverrides,
        ),
      );
      await tester.pumpAndSettle();
    }

    final Finder card = find.byKey(const Key('setup-hub-compact'));
    final Finder hide = find.byKey(const Key('setup-hub-hide'));

    testWidgets('not bookable + hidden=false: card, no «Сховати»', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(),
          kv: _hiddenKv(hidden: false),
        ),
      );
      expect(card, findsOneWidget);
      expect(hide, findsNothing);
    });

    testWidgets('not bookable + hidden=true: card, no «Сховати» (required '
        'tasks cannot be hidden)', (tester) async {
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(),
          kv: _hiddenKv(hidden: true),
        ),
      );
      expect(card, findsOneWidget);
      expect(hide, findsNothing);
    });

    testWidgets('bookable + hidden=false: card with «Сховати»', (tester) async {
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(schedule: true, services: true),
          kv: _hiddenKv(hidden: false),
        ),
      );
      expect(card, findsOneWidget);
      expect(hide, findsOneWidget);
    });

    testWidgets('bookable + hidden=true: no card', (tester) async {
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(schedule: true, services: true),
          kv: _hiddenKv(hidden: true),
        ),
      );
      expect(card, findsNothing);
    });

    testWidgets('5/5: no card', (tester) async {
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(
            schedule: true,
            services: true,
            photo: true,
            about: true,
            portfolio: true,
          ),
          kv: _hiddenKv(hidden: false),
        ),
      );
      expect(card, findsNothing);
    });

    testWidgets('hub loading: no card', (tester) async {
      await pumpScreen(tester, pendingSetupHubOverrides());
      expect(card, findsNothing);
    });

    testWidgets('hub error: no card, no error state on the home', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        setupHubOverrides(fail: true, kv: _hiddenKv(hidden: false)),
      );
      expect(card, findsNothing);
      expect(find.byType(ErrorState), findsNothing);
    });

    testWidgets('«Сховати» writes the per-user flag and the card goes away', (
      tester,
    ) async {
      final FakeDiagnosticsStore kv = _hiddenKv(hidden: false);
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(schedule: true, services: true),
          kv: kv,
        ),
      );

      await tester.tap(hide);
      await tester.pumpAndSettle();

      expect(card, findsNothing);
      expect(kv.values[StorageKeys.setupHubHidden], contains('"user-1"'));
      expect(kv.values[StorageKeys.setupHubHidden], contains('"hidden":true'));
    });

    testWidgets('«Сховати» under disableAnimations removes the card at once', (
      tester,
    ) async {
      final FakeDiagnosticsStore kv = _hiddenKv(hidden: false);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(schedule: true, services: true),
          kv: kv,
        ),
      );

      await tester.tap(hide);
      await tester.pump();
      await tester.pump();

      expect(card, findsNothing);
    });

    testWidgets('tap on the card pushes the hub route', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final GoRouter router = GoRouter(
        initialLocation: RouteNames.masterProfile,
        routes: <RouteBase>[
          GoRoute(
            path: RouteNames.masterProfile,
            builder: (_, _) => const MasterProfileScreen(),
          ),
          GoRoute(
            path: RouteNames.masterSetup,
            builder: (_, _) =>
                const Scaffold(body: SizedBox(key: Key('stub-setup-hub'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: _buildOverrides(
          masterState: const AsyncData<Master>(_stubMaster),
          repo: repo,
          serviceRepo: mockServiceRepo,
          hubOverrides: setupHubOverrides(
            state: setupHubStateFixture(),
            kv: _hiddenKv(hidden: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('setup-hub-compact-open')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('stub-setup-hub')), findsOneWidget);
    });

    testWidgets('pull-to-refresh refreshes the hub provider once', (
      tester,
    ) async {
      final List<int> builds = <int>[];
      await pumpScreen(
        tester,
        setupHubOverrides(
          state: setupHubStateFixture(),
          kv: _hiddenKv(hidden: false),
          builds: builds,
        ),
        // Default 800x600: the page must overflow for the pull to register.
        tall: false,
      );
      expect(builds.length, 1);

      await tester.fling(
        find
            .descendant(
              of: find.byType(Scaffold),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, 400),
        800,
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(builds.length, 2);
    });

    // R11 — pull-to-refresh re-reads every source the card derives from: the
    // readiness window and the hints family, each rebuilt exactly once.
    testWidgets('pull-to-refresh re-reads the readiness window and the hints '
        'exactly once each', (tester) async {
      int hintsBuilds = 0;
      int readinessBuilds = 0;
      await pumpScreen(
        tester,
        <Object>[
          ...setupHubOverrides(
            state: setupHubStateFixture(),
            kv: _hiddenKv(hidden: false),
          ),
          bookingLinkSetupHintsProvider.overrideWith2(
            (_) => _CountingHints(() => hintsBuilds++),
          ),
          effectiveScheduleProvider.overrideWith2(
            (_) => _CountingSchedule(() => readinessBuilds++),
          ),
        ],
        // Default 800x600: the page must overflow for the pull to register.
        tall: false,
      );
      // The hub is overridden, so nothing else watches the two sources: pin
      // them the way the nav bar and the real hub do.
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(MasterProfileScreen)),
      );
      final ScheduleScope scope = container.read(ownScheduleScopeProvider);
      final ScheduleRange window = masterReadinessRange(
        kyivToday(container.read(clockProvider)),
      );
      final ProviderSubscription<Object?> hintsSub = container.listen(
        bookingLinkSetupHintsProvider(BookingLinkKind.master, '', 'user-1'),
        (_, _) {},
      );
      final ProviderSubscription<Object?> windowSub = container.listen(
        effectiveScheduleProvider(scope, window),
        (_, _) {},
      );
      addTearDown(hintsSub.close);
      addTearDown(windowSub.close);
      await tester.pumpAndSettle();
      final int hintsBefore = hintsBuilds;
      final int readinessBefore = readinessBuilds;
      expect(hintsBefore, greaterThan(0));
      expect(readinessBefore, greaterThan(0));

      await tester.fling(
        find
            .descendant(
              of: find.byType(Scaffold),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, 400),
        800,
      );
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(hintsBuilds, hintsBefore + 1);
      expect(readinessBuilds, readinessBefore + 1);
    });

    // R12 — the card appears instantly and only the exit animates.
    group('slot animation', () {
      final Finder slot = find.byType(SetupHubHomeSlot);

      testWidgets('first hub load: full height after a single pump()', (
        tester,
      ) async {
        final Completer<SetupHubState> hub = Completer<SetupHubState>();
        await pumpScreen(tester, <Object>[
          setupHubProvider.overrideWith((Ref ref, String userId) => hub.future),
          setupHubHiddenStoreProvider.overrideWithValue(
            SetupHubHiddenStore(_hiddenKv(hidden: false)),
          ),
        ]);
        expect(card, findsNothing);

        hub.complete(setupHubStateFixture());
        await tester.idle(); // deliver the value to the provider
        await tester.pump(); // the single frame that builds the card

        expect(card, findsOneWidget);
        final double first = tester.getSize(slot).height;
        await tester.pumpAndSettle();
        expect(tester.getSize(slot).height, first);
        expect(first, greaterThan(0));
      });

      testWidgets(
        '«Сховати» halfway: slot height strictly between 0 and full',
        (tester) async {
          await pumpScreen(
            tester,
            setupHubOverrides(
              state: setupHubStateFixture(schedule: true, services: true),
              kv: _hiddenKv(hidden: false),
            ),
          );
          final double full = tester.getSize(slot).height;
          expect(full, greaterThan(0));

          await tester.tap(hide);
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 140));

          final double mid = tester.getSize(slot).height;
          expect(mid, greaterThan(0));
          expect(mid, lessThan(full));

          await tester.pumpAndSettle();
          expect(card, findsNothing);
        },
      );

      testWidgets(
        '«Сховати»: the card element is not remounted when the exit starts',
        (tester) async {
          await pumpScreen(
            tester,
            setupHubOverrides(
              state: setupHubStateFixture(schedule: true, services: true),
              kv: _hiddenKv(hidden: false),
            ),
          );
          final Element before = tester.element(
            find.byType(SetupHubCompactCard),
          );

          await tester.tap(hide);
          await tester.pump();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 140));

          expect(
            identical(tester.element(find.byType(SetupHubCompactCard)), before),
            isTrue,
          );
          await tester.pumpAndSettle();
        },
      );

      testWidgets('disableAnimations: the card is gone after one pump()', (
        tester,
      ) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await pumpScreen(
          tester,
          setupHubOverrides(
            state: setupHubStateFixture(schedule: true, services: true),
            kv: _hiddenKv(hidden: false),
          ),
        );

        await tester.tap(hide);
        await tester.pump();

        expect(card, findsNothing);
      });
    });
  });
}

/// Counts how often the hints family member is (re)built.
class _CountingHints extends BookingLinkSetupHintsNotifier {
  _CountingHints(this._onBuild);
  final void Function() _onBuild;

  @override
  BookingLinkSetupHints build(
    BookingLinkKind kind,
    String salonId,
    String userId,
  ) {
    _onBuild();
    return BookingLinkSetupHints.none;
  }
}

/// Counts how often an effective-schedule window is (re)built.
class _CountingSchedule extends EffectiveScheduleNotifier {
  _CountingSchedule(this._onBuild);
  final void Function() _onBuild;

  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async {
    _onBuild();
    return const <EffectiveDay>[];
  }
}

// ---------------------------------------------------------------------------
// Navigation observer for profile-category-cards tests (group 14)
// ---------------------------------------------------------------------------

/// Records all pushed route names for nav-assertion tests.
class _ProfilePushObserver extends NavigatorObserver {
  _ProfilePushObserver(this.routes);
  final List<String> routes;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final String? name = route.settings.name;
    if (name != null) routes.add(name);
  }
}

/// A media repository whose portfolio read never settles (loading state).
class _HangingMedia extends FakeMediaUploadRepository {
  _HangingMedia(this._never);

  final Future<void> _never;

  @override
  Future<List<PortfolioPhoto>> getMasterPortfolio(String masterId) async {
    await _never;
    return const <PortfolioPhoto>[];
  }
}
