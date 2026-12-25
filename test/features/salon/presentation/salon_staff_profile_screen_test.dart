// Phase 21.5 QA gap-closure (mobile-qa) — widget tests for
// [SalonStaffProfileScreen].
//
// Before this file: `grep -rln "SalonStaffProfileScreen"` matched only the
// production source and the router — ZERO test files. This screen renders
// TWO structurally different bodies from the SAME data source depending on
// [SalonStaffMember.role]:
//   • MASTER — identity card + RoleChip + stats row (rating/reviews/
//     services/experience) + bio + ServiceCategoryCardList + phone contact.
//   • ADMIN  — identity card + RoleChip + phone contact ONLY. The admin
//     contract is largely ABSENCE (no stats, no bio, no categories), so
//     every admin case below asserts absence explicitly rather than only
//     asserting what IS present — a screen that silently regressed to
//     always rendering the master body would otherwise pass every
//     "admin renders SOMETHING" style check.
//
// Strategy: override [salonStaffMemberProfileProvider] directly (a plain
// FutureProvider family — `.overrideWith((ref) async => data)`, the SAME
// pattern `public_master_profile_screen_test.dart` uses for its own sibling
// family provider) with the desired [SalonStaffMemberProfileData]. No router
// needed — this screen takes `salonId`/`memberId` as constructor params and
// does no in-body navigation of its own (the ContactTile's phone tap is a
// documented no-op — see the screen's own header doc).
//
// `approvedCategoriesProvider` is stubbed to an empty list for every case —
// same "real Dio call hangs pumpAndSettle" footgun
// `public_master_profile_screen_test.dart` documents; the master-role tests
// below assert on category KEYS/counts, never on resolved category display
// labels, so the empty stub costs nothing.

import 'dart:async';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/fakes/fake_media_upload_repository.dart';
import '../../../helpers/fakes/fake_salon_repository.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/application/master_review_summary_notifier.dart';
import 'package:beautica_mobile/features/master/application/master_reviews_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/domain/master_review.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/management_action_card.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_reviews_body.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_avatar.dart';
import 'package:beautica_mobile/features/review/presentation/widgets/rating_summary_card.dart';
import 'package:beautica_mobile/features/salon/application/salon_staff_member_notifier.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_staff_profile_screen.dart';
import 'package:beautica_mobile/features/salon/presentation/staff_settings_screen.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/features/services/data/service_repository.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/features/services/domain/service_category_option.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:beautica_mobile/shared/widgets/skeleton_shimmer.dart';
import 'package:beautica_mobile/features/services/presentation/service_catalogue_revision.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../helpers/pump_app.dart';
import '../../../helpers/back_router.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String _kSalonId = 'salon-1';
const String _kMasterId = 'staff-master-1';
const String _kAdminId = 'staff-admin-1';

const _masterMember = SalonStaffMember(
  userId: _kMasterId,
  masterId: 'master-row-1',
  role: SalonStaffRole.master,
  firstName: 'Олена',
  lastName: 'Ковальчук',
  professionalTitle: 'Майстер манікюру',
  phoneNumber: '+380671112233',
  bio: 'Досвідчений майстер з 5-річним стажем роботи.',
  avgRating: 4.8,
  reviewCount: 32,
  // Deliberately DIFFERENT from `_masterServices.length` (2) — the services
  // stat tile must read `services.length`, not this field (mobile-qa
  // fixture-drift-avoidance: a matching value here could pass for the wrong
  // reason).
  serviceCount: 99,
);

/// A master entry with NO bio and NO services — proves both sections are
/// OMITTED (not rendered empty) when the data is genuinely absent, mirroring
/// how the production screen treats them as optional, not always-present.
const _masterMemberNoExtras = SalonStaffMember(
  userId: _kMasterId,
  masterId: 'master-row-1',
  role: SalonStaffRole.master,
  firstName: 'Марія',
  lastName: 'Іванова',
  avgRating: 4.2,
  reviewCount: 5,
);

/// Phase 318 (mobile-qa) — a MASTER-role entry with NO `masterId` (the
/// data-anomaly case `salon_staff_profile_screen.dart`'s D2-mirror comment on
/// both the schedule AND services rows guards against). `masterId` is
/// omitted, defaulting to null — deliberately DISTINCT from
/// [_masterMemberNoExtras] above, whose `masterId` IS set (that fixture pins
/// the omitted-bio/omitted-categories contract, an unrelated case).
const _masterMemberNoMasterId = SalonStaffMember(
  userId: _kMasterId,
  role: SalonStaffRole.master,
  firstName: 'Ганна',
  lastName: 'Петренко',
  avgRating: 4.0,
  reviewCount: 2,
);

const _adminMember = SalonStaffMember(
  userId: _kAdminId,
  role: SalonStaffRole.admin,
  firstName: 'Ірина',
  lastName: 'Ковальська',
  phoneNumber: '+380509998877',
);

// ---------------------------------------------------------------------------
// Phase 312 (D3/D11) — the «Графік роботи» schedule row fixtures.
// `_masterMember.masterId` ('master-row-1') is what the row's provider watch
// keys on — DELIBERATELY different from `_masterMember.userId`
// ('staff-master-1'), mirroring the real id split `salon_staff_member.dart`'s
// header documents.
// ---------------------------------------------------------------------------

final ScheduleScope _scheduleRowScope = ScheduleScope.salonMaster(
  salonId: _kSalonId,
  masterId: _masterMember.masterId!,
);

/// An open-ended, always-"active" Mon–Fri 09:00–18:00 template — the
/// AsyncData-non-empty case.
final List<WeeklySchedule> _weekdayTemplate = <WeeklySchedule>[
  WeeklySchedule(
    id: 'wt-1',
    validFrom: DateTime(2020, 1, 1),
    validTo: null,
    days: <TemplateDay>[
      for (int day = 1; day <= 7; day++)
        TemplateDay(
          dayOfWeek: day,
          label: 'day-$day',
          intervals: day <= 5
              ? <WorkInterval>[
                  WorkInterval(
                    start: const TimeOfDay(hour: 9, minute: 0),
                    end: const TimeOfDay(hour: 18, minute: 0),
                  ),
                ]
              : <WorkInterval>[],
        ),
    ],
  ),
];

const List<MasterService> _masterServices = <MasterService>[
  MasterService(
    id: 'svc-1',
    serviceDefId: 'def-1',
    name: 'Манікюр з покриттям',
    durationMinutes: 90,
    priceMin: 500,
    priceDisplay: '500 ₴',
    category: 'NAILS',
  ),
  MasterService(
    id: 'svc-2',
    serviceDefId: 'def-2',
    name: 'Корекція брів',
    durationMinutes: 30,
    priceMin: 250,
    priceDisplay: '250 ₴',
    category: 'BROWS',
  ),
];

/// Phase 318 (mobile-qa) — [_masterServices] plus a THIRD row, standing in for
/// "the master added a service in the salon-target services subtree". Used
/// ONLY by the D4 refresh test below to prove a genuine REFETCH renders a
/// CHANGED count, never a fixture that never moves.
const List<MasterService> _masterServicesPlusOne = <MasterService>[
  ..._masterServices,
  MasterService(
    id: 'svc-3',
    serviceDefId: 'def-3',
    name: 'Педикюр класичний',
    durationMinutes: 60,
    priceMin: 400,
    priceDisplay: '400 ₴',
    category: 'NAILS',
  ),
];

// ---------------------------------------------------------------------------
// Overrides
// ---------------------------------------------------------------------------

List<Object> _overrides(
  String memberId,
  FutureOr<SalonStaffMemberProfileData> Function(Ref ref) create,
) => <Object>[
  salonStaffMemberProfileProvider(_kSalonId, memberId).overrideWith(create),
  approvedCategoriesProvider.overrideWith(
    (ref) async => const <ServiceCategoryOption>[],
  ),
];

// ---------------------------------------------------------------------------
// Phase 307 — the trailing management gear (ADMIN, unchanged; MASTER, new).
// ---------------------------------------------------------------------------

const User _kOwner = User(
  id: 'owner-1',
  email: 'owner@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Оксана',
  lastName: 'Швець',
);

/// Reaches the route (e.g. a stale deep link) but is not the salon owner.
const User _kAdminViewer = User(
  id: 'admin-viewer-1',
  email: 'admin-viewer@beautica.ua',
  role: UserRole.salonAdmin,
  firstName: 'Ірина',
  lastName: 'Бойко',
);

/// The owner, but ALSO the master roster entry under test — same id as
/// [_kMasterId].
const User _kOwnerAsMaster = User(
  id: _kMasterId,
  email: 'owner-master@beautica.ua',
  role: UserRole.salonOwner,
  firstName: 'Олена',
  lastName: 'Ковальчук',
);

/// A settled `mySalonsProvider` containing [_kSalonId] — proves the viewer
/// owns THIS salon (`viewerOwnsSalonProvider`, Phase 371).
class _SettledMySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    Salon(id: _kSalonId, name: 'Салон'),
  ];
}

/// A `mySalonsProvider` the test releases by hand (cold-window driver).
class _GatedMySalons extends MySalons {
  static Completer<List<Salon>> gate = Completer<List<Salon>>();

  @override
  Future<List<Salon>> build() => gate.future;
}

class _StubAuthNotifier extends AuthNotifier {
  _StubAuthNotifier(this._user);

  final User _user;

  @override
  Future<AuthSession> build() async =>
      AuthSession.authenticated(user: _user, accessToken: 'tok');
}

/// A router rooted at [SalonStaffProfileScreen] for [memberId], with the REAL
/// [StaffSettingsScreen] mounted as the settings destination — so a push
/// assertion pins the resolved PAGE TYPE, not merely a matched path string.
GoRouter _profileRouter(String memberId) => GoRouter(
  initialLocation: RouteNames.salonManageStaffMember(_kSalonId, memberId),
  routes: <RouteBase>[
    GoRoute(path: '/base', builder: (_, _) => const Scaffold()),
    GoRoute(
      path: '/salons/:salonId/manage/staff/:memberId',
      builder: (context, state) => SalonStaffProfileScreen(
        salonId: state.pathParameters['salonId']!,
        memberId: state.pathParameters['memberId']!,
      ),
    ),
    GoRoute(
      path: '/salons/:salonId/manage/staff/:memberId/settings',
      builder: (context, state) => StaffSettingsScreen(
        salonId: state.pathParameters['salonId']!,
        memberId: state.pathParameters['memberId']!,
      ),
    ),
  ],
);

/// Pumps [SalonStaffProfileScreen] for [memberId] inside a real [GoRouter],
/// with an optional signed-in [user] (defaults to unauthenticated — a
/// non-owner, non-admin viewer, e.g. every pre-existing test in this file
/// that never touches auth).
Future<GoRouter> _pumpRouted(
  WidgetTester tester,
  String memberId,
  FutureOr<SalonStaffMemberProfileData> Function(Ref ref) create, {
  User? user,
  List<Object> extraOverrides = const <Object>[],
}) async {
  final GoRouter router = _profileRouter(memberId);
  addTearDown(router.dispose);
  await tester.pumpRoutedApp(
    router,
    overrides: <Object>[
      ..._overrides(memberId, create),
      if (user != null)
        authProvider.overrideWith(() => _StubAuthNotifier(user)),
      ...extraOverrides,
    ],
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  group('loading state', () {
    testWidgets('shows skeleton blocks while loading, no identity yet', (
      tester,
    ) async {
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) => Completer<SalonStaffMemberProfileData>().future,
        ),
      );

      expect(find.byType(SkeletonBlock), findsWidgets);
      expect(find.byKey(const Key('salon-staff-profile-name')), findsNothing);
    });
  });

  group('error state', () {
    testWidgets('renders ErrorState, and retry re-invokes the provider', (
      tester,
    ) async {
      var attempt = 0;
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(_kMasterId, (ref) {
          attempt++;
          if (attempt == 1) throw const ServerFailure(statusCode: 500);
          return (_masterMember, _masterServices);
        }),
        retry: (_, _) => null,
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorState), findsOneWidget);
      expect(find.byKey(const Key('error_state_retry_button')), findsOneWidget);
      expect(find.byKey(const Key('salon-staff-profile-name')), findsNothing);

      await tester.tap(find.byKey(const Key('error_state_retry_button')));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorState), findsNothing);
      expect(find.byKey(const Key('salon-staff-profile-name')), findsOneWidget);
    });
  });

  // Phase 694 (D12) — the pages above take a removed person off the roster at
  // once, so this page's read fails while it is leaving.
  group('694 — a later error over a loaded page', () {
    bool removed = false;

    Future<GoRouter> loaded(WidgetTester tester) async {
      removed = false;
      return _pumpRouted(tester, _kMasterId, (ref) {
        if (removed) throw const NotFoundFailure();
        return (_masterMember, _masterServices);
      });
    }

    void remove(WidgetTester tester) {
      removed = true;
      ProviderScope.containerOf(
        tester.element(find.byType(SalonStaffProfileScreen)),
      ).invalidate(salonStaffMemberProfileProvider(_kSalonId, _kMasterId));
    }

    testWidgets('a closing page keeps what it showed', (tester) async {
      final GoRouter router = await loaded(tester);
      final String location = RouteNames.salonManageStaffMember(
        _kSalonId,
        _kMasterId,
      );
      router.go('/base');
      await tester.pumpAndSettle();
      unawaited(router.push(location));
      await tester.pumpAndSettle();

      router.pop();
      await tester.pump();
      remove(tester);
      await tester.pump();
      // fixed-wait-ok: samples a frame inside the closing transition
      await tester.pump(const Duration(milliseconds: 25));

      expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
      expect(find.byType(ErrorState), findsNothing);
      expect(find.byKey(const Key('salon-staff-profile-name')), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('a current page with a real error shows ErrorState', (
      tester,
    ) async {
      await loaded(tester);

      remove(tester);
      await tester.pumpAndSettle();

      expect(find.byType(ErrorState), findsOneWidget);
      expect(find.byKey(const Key('salon-staff-profile-name')), findsNothing);
    });
  });

  // ── Gap 1 (build-verifier FAIL) — MASTER branch: stats + bio + categories
  // + phone must ALL be present. ─────────────────────────────────────────
  group('MASTER role — full render', () {
    testWidgets(
      'renders identity, RoleChip, full stats row, bio, service categories '
      'and phone contact',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: _overrides(
            _kMasterId,
            (ref) async => (_masterMember, _masterServices),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        expect(find.text(l10n.salonStaffProfileMasterTitle), findsOneWidget);

        // Identity.
        final Finder nameFinder = find.byKey(
          const Key('salon-staff-profile-name'),
        );
        expect(nameFinder, findsOneWidget);
        expect(tester.widget<Text>(nameFinder).data, 'Олена Ковальчук');

        final Finder roleChipFinder = find.byKey(
          const Key('salon-staff-profile-role-chip'),
        );
        expect(roleChipFinder, findsOneWidget);
        expect(
          tester.widget<RoleChip>(roleChipFinder).label,
          'Майстер манікюру',
          reason:
              "a master's OWN professionalTitle wins over the generic "
              'salon-master label',
        );

        // Stats row — all four tiles present, rating/reviews reflect the
        // fixture, services reflect `services.length` (2), NOT
        // `member.serviceCount` (99, deliberately mismatched — see fixture
        // doc).
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-rating-value')),
              )
              .data,
          '4.8',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-reviews-value')),
              )
              .data,
          '32',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-services-value')),
              )
              .data,
          '2',
          reason:
              'must read services.length (the real fetched list), not the '
              'roster entry\'s own serviceCount field',
        );

        // Phase 696 — four tabs in order, fitted widths.
        final AppLocalizations tabL10n = lookupAppLocalizations(
          const Locale('uk'),
        );
        final ProfileTabBar bar = tester.widget<ProfileTabBar>(
          find.byType(ProfileTabBar),
        );
        expect(bar.tabs, <String>[
          tabL10n.publicMasterTabAbout,
          tabL10n.masterPortfolioLabel,
          tabL10n.salonTabServices,
          tabL10n.salonTabReviews,
        ]);
        expect(bar.fitLabels, isTrue);

        // Phase 354 — tab bar present, default tab «Про себе» (0) active.
        expect(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.about.index}'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.reviews.index}'),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).selected,
          0,
        );

        // Bio + phone contact — under the default «Про себе» tab, no tap
        // needed.
        expect(
          find.byKey(const Key('salon-staff-profile-bio')),
          findsOneWidget,
        );
        expect(
          // i18n-finder-ok: member.bio is fixture data, not UI copy.
          find.text('Досвідчений майстер з 5-річним стажем роботи.'),
          findsOneWidget,
        );

        final Finder phoneFinder = find.byKey(
          const Key('salon-staff-profile-contact-phone'),
        );
        expect(phoneFinder, findsOneWidget);
        expect(tester.widget<ContactTile>(phoneFinder).value, '+380671112233');

        // Service categories now sit behind the «Послуги» tab.
        expect(
          find.byKey(const Key('salon-staff-profile-service-categories')),
          findsNothing,
          reason: 'not visible before the «Послуги» tab is selected',
        );
        await tester.ensureVisible(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
          ),
        );
        await tester.tap(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-staff-profile-service-categories')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('staff-profile-category-NAILS')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('staff-profile-category-BROWS')),
          findsOneWidget,
        );
      },
    );

    testWidgets('falls back to the generic salon-master role label when no own '
        'professionalTitle is set', (tester) async {
      const noTitle = SalonStaffMember(
        userId: _kMasterId,
        masterId: 'master-row-1',
        role: SalonStaffRole.master,
        firstName: 'Марія',
        lastName: 'Іванова',
      );
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) async => (noTitle, const <MasterService>[]),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      expect(
        tester
            .widget<RoleChip>(
              find.byKey(const Key('salon-staff-profile-role-chip')),
            )
            .label,
        l10n.masterRoleSalonMaster,
      );
    });

    // -----------------------------------------------------------------
    // The SECOND display site of the «Власник салону» roster-label bug
    // (2026-09-16): an owner/admin tapping the OWNER's «Команда» row lands
    // HERE. `SalonService.java:140` auto-enrols the owner as a master of
    // their first salon, so the wire says `SALON_OWNER` and the mapper
    // resolves `role: master` with `masterType: salonOwner` and a null
    // `professionalTitle` — the exact shape that used to read «Майстер
    // салону» on this chip.
    //
    // The page TITLE is deliberately not asserted to change: it names the
    // KIND of page, and the owner's entry genuinely IS their master
    // profile. Identity lives on the chip alone.
    // -----------------------------------------------------------------
    testWidgets('an OWNER entry (role: master, masterType: salonOwner, no own '
        'title) labels the RoleChip «Власник салону»', (tester) async {
      const SalonStaffMember ownerEntry = SalonStaffMember(
        userId: _kMasterId,
        masterId: 'master-row-owner-1',
        role: SalonStaffRole.master,
        masterType: MasterType.salonOwner,
        firstName: 'Оксана',
        lastName: 'Швець',
      );
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) async => (ownerEntry, const <MasterService>[]),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      expect(
        tester
            .widget<RoleChip>(
              find.byKey(const Key('salon-staff-profile-role-chip')),
            )
            .label,
        l10n.masterRoleSalonOwner,
      );
      expect(find.text(l10n.masterRoleSalonMaster), findsNothing);
    });

    testWidgets('an OWNER entry WITH an own professionalTitle still shows the '
        'title — identity never outranks the master\'s own wording', (
      tester,
    ) async {
      const SalonStaffMember titledOwner = SalonStaffMember(
        userId: _kMasterId,
        masterId: 'master-row-owner-1',
        role: SalonStaffRole.master,
        masterType: MasterType.salonOwner,
        firstName: 'Оксана',
        lastName: 'Швець',
        professionalTitle: 'Топ-стиліст',
      );
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) async => (titledOwner, const <MasterService>[]),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      expect(
        tester
            .widget<RoleChip>(
              find.byKey(const Key('salon-staff-profile-role-chip')),
            )
            .label,
        'Топ-стиліст',
      );
      expect(find.text(l10n.masterRoleSalonOwner), findsNothing);
    });

    testWidgets(
      'Phase 354 — an empty bio shows the muted empty-about copy (never '
      'omitted), and an empty catalogue keeps the «Послуги» tab body empty '
      '(never renders the category-list key)',
      (tester) async {
        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: _overrides(
            _kMasterId,
            (ref) async => (_masterMemberNoExtras, const <MasterService>[]),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));

        // Bio — Phase 354 (D3): always ONE of two variants, never omitted.
        expect(find.byKey(const Key('salon-staff-profile-bio')), findsNothing);
        expect(
          find.byKey(const Key('salon-staff-profile-about-empty')),
          findsOneWidget,
        );
        expect(find.text(l10n.publicMasterAboutEmpty), findsOneWidget);

        // Service categories — an empty catalogue still renders NOTHING on
        // the «Послуги» tab (mirrors `PublicMasterProfileScreen`'s own
        // services tab, which has no dedicated empty state either).
        await tester.ensureVisible(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
          ),
        );
        await tester.tap(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('salon-staff-profile-service-categories')),
          findsNothing,
        );

        // The services stat tile still renders (part of the stats row) —
        // an empty catalogue shows the em-dash placeholder (matches the
        // rating/reviews tiles' own zero-state), not a literal '0'.
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-services-value')),
              )
              .data,
          '—',
        );
      },
    );
  });

  // ── Gap 1 (build-verifier FAIL) — ADMIN branch: the contract is largely
  // ABSENCE. Every negative assertion here is asserted explicitly, never
  // inferred from "the master case passed". ──────────────────────────────
  group('ADMIN role — restricted render', () {
    testWidgets(
      'renders ONLY identity + RoleChip("Адміністратор") + phone — stats, '
      'bio and service-categories are ALL absent',
      (tester) async {
        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kAdminId,
          ),
          overrides: _overrides(
            _kAdminId,
            (ref) async => (_adminMember, const <MasterService>[]),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        expect(find.text(l10n.salonStaffProfileAdminTitle), findsOneWidget);

        // Identity present.
        final Finder nameFinder = find.byKey(
          const Key('salon-staff-profile-name'),
        );
        expect(nameFinder, findsOneWidget);
        expect(tester.widget<Text>(nameFinder).data, 'Ірина Ковальська');

        final Finder roleChipFinder = find.byKey(
          const Key('salon-staff-profile-role-chip'),
        );
        expect(roleChipFinder, findsOneWidget);
        expect(
          tester.widget<RoleChip>(roleChipFinder).label,
          l10n.salonStaffRoleAdmin,
        );

        // Stats row — ALL four value keys absent (not just zeroed).
        expect(
          find.byKey(const Key('salon-staff-profile-rating-value')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-staff-profile-reviews-value')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-staff-profile-services-value')),
          findsNothing,
        );

        // Bio absent.
        expect(find.byKey(const Key('salon-staff-profile-bio')), findsNothing);
        expect(
          find.byKey(const Key('salon-staff-profile-about-empty')),
          findsNothing,
        );

        // Service categories absent.
        expect(
          find.byKey(const Key('salon-staff-profile-service-categories')),
          findsNothing,
        );

        // Phase 354 (D4) — NO tab bar at all for an admin target.
        expect(find.byType(ProfileTabBar), findsNothing);
        expect(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.about.index}'),
          ),
          findsNothing,
        );

        // No management-action pair either — an admin has no master row.
        expect(
          find.byKey(const Key('salon-staff-profile-schedule-row')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('salon-staff-profile-services-row')),
          findsNothing,
        );

        // Phone contact IS present.
        final Finder phoneFinder = find.byKey(
          const Key('salon-staff-profile-contact-phone'),
        );
        expect(phoneFinder, findsOneWidget);
        expect(tester.widget<ContactTile>(phoneFinder).value, '+380509998877');
      },
    );

    testWidgets('an admin entry carrying a non-null avgRating/reviewCount/bio '
        '(a malformed backend response) STILL suppresses every master-only '
        'section — the role gate, not the data, decides', (tester) async {
      // Deliberately contract-violating fixture (SalonStaffMember's own
      // header doc says bio/avgRating are ALWAYS null for an admin) — pins
      // that the screen's `isAdmin` gate is unconditional, not merely
      // "happens to look right because the fixture cooperates".
      const contaminatedAdmin = SalonStaffMember(
        userId: _kAdminId,
        role: SalonStaffRole.admin,
        firstName: 'Ірина',
        lastName: 'Ковальська',
        phoneNumber: '+380509998877',
        bio: 'Це не має відображатися.',
        avgRating: 4.9,
        reviewCount: 10,
      );
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kAdminId),
        overrides: _overrides(
          _kAdminId,
          (ref) async => (contaminatedAdmin, _masterServices),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('salon-staff-profile-rating-value')),
        findsNothing,
      );
      expect(find.byKey(const Key('salon-staff-profile-bio')), findsNothing);
      expect(
        find.byKey(const Key('salon-staff-profile-service-categories')),
        findsNothing,
      );
      expect(find.byType(ProfileTabBar), findsNothing);
      // i18n-finder-ok: contaminatedAdmin.bio is fixture data, not UI copy.
      expect(find.text('Це не має відображатися.'), findsNothing);
    });
  });

  // -------------------------------------------------------------------
  // «Про себе» tab — no inner heading repeating the tab label.
  // -------------------------------------------------------------------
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
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) async => (_masterMember, _masterServices),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      final Finder panel = find.byKey(
        const Key('salon-staff-profile-reveal-3'),
      );
      expect(panel, findsOneWidget);
      // The bio renders inside the tab panel.
      expect(
        find.descendant(
          of: panel,
          matching: find.byKey(const Key('salon-staff-profile-bio')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text(_masterMember.bio!)),
        findsOneWidget,
      );
      // No inner heading repeating the tab label inside the panel.
      expect(
        find.descendant(
          of: panel,
          matching: find.text(l10n.publicMasterTabAbout),
        ),
        findsNothing,
      );
      // The tab label itself appears exactly once on screen.
      expect(find.text(l10n.publicMasterTabAbout), findsOneWidget);
      expect(
        find.byKey(const Key('salon-staff-profile-about-empty')),
        findsNothing,
      );
    });

    testWidgets('without a bio, the muted empty-about copy is unchanged', (
      tester,
    ) async {
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) async => (_masterMemberNoExtras, const <MasterService>[]),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
      expect(find.byKey(const Key('salon-staff-profile-bio')), findsNothing);
      final Finder empty = find.byKey(
        const Key('salon-staff-profile-about-empty'),
      );
      expect(empty, findsOneWidget);
      final Text emptyText = tester.widget<Text>(empty);
      expect(emptyText.data, l10n.publicMasterAboutEmpty);
      expect(emptyText.style?.color, BrandColors.muted);
      expect(find.text(l10n.publicMasterTabAbout), findsOneWidget);
    });
  });

  // -------------------------------------------------------------------
  // Phase 354 — «Про себе» / «Послуги» / «Відгуки» tabs (MASTER only).
  // -------------------------------------------------------------------
  group('tabs (Phase 354)', () {
    testWidgets('tapping «Відгуки» renders MasterReviewsBody with the resolved '
        'masterId', (tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: <Object>[
          ..._overrides(
            _kMasterId,
            (ref) async => (_masterMember, _masterServices),
          ),
          masterReviewSummaryProvider(_masterMember.masterId!).overrideWith(
            (ref) async => const MasterReviewSummary(
              avgRating: 4.8,
              reviewCount: 1,
              distribution: <int>[1, 0, 0, 0, 0],
            ),
          ),
          masterReviewsProvider(
            _masterMember.masterId!,
            MasterReviewSort.newest,
          ).overrideWith(
            (ref) async => <MasterReviewItem>[
              MasterReviewItem(
                id: 'rev-1',
                clientDisplayName: 'Клієнтка',
                rating: 5,
                comment: 'Чудово!',
                createdAt: DateTime.utc(2026, 6, 1),
              ),
            ],
          ),
        ],
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(
          Key('salon-staff-profile-tab-${MasterProfileTab.reviews.index}'),
        ),
      );
      await tester.tap(
        find.byKey(
          Key('salon-staff-profile-tab-${MasterProfileTab.reviews.index}'),
        ),
      );
      await tester.pumpAndSettle();

      final Finder body = find.byType(MasterReviewsBody);
      expect(body, findsOneWidget);
      expect(
        tester.widget<MasterReviewsBody>(body).masterId,
        _masterMember.masterId,
      );
      expect(find.byType(RatingSummaryCard), findsOneWidget);
      // i18n-finder-ok: fixture review comment, not UI copy.
      expect(find.text('Чудово!'), findsOneWidget);
    });

    // D3 — the Phase 318 data-anomaly case (a resolved MASTER entry with no
    // `masterId`, same condition that disables the management pair). NEITHER
    // `masterReviewSummaryProvider` NOR `masterReviewsProvider` is overridden
    // here — deliberately: if the «Відгуки» tab regressed to fetching with a
    // guessed/empty id anyway, that un-overridden real provider would never
    // resolve in this test environment and `pumpAndSettle()` would time out,
    // failing loudly. Settling cleanly is itself part of the proof that no
    // fetch happened.
    testWidgets(
      'a MASTER entry with no masterId shows the zero-reviews empty state '
      'on «Відгуки» with no fetch',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: _overrides(
            _kMasterId,
            (ref) async => (_masterMemberNoMasterId, _masterServices),
          ),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.reviews.index}'),
          ),
        );
        await tester.tap(
          find.byKey(
            Key('salon-staff-profile-tab-${MasterProfileTab.reviews.index}'),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        expect(
          tester
              .widget<MasterReviewsBody>(find.byType(MasterReviewsBody))
              .masterId,
          isNull,
        );
        expect(find.byKey(const Key('master-reviews-empty')), findsOneWidget);
        expect(find.text(l10n.masterReviewsEmpty), findsOneWidget);
        expect(find.byType(RatingSummaryCard), findsOneWidget);
        expect(find.byType(SkeletonShimmerScope), findsNothing);
      },
    );

    testWidgets('stat cards are display-only — tapping the services tile never '
        'switches tabs (U2)', (tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: _overrides(
          _kMasterId,
          (ref) async => (_masterMember, _masterServices),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('salon-staff-profile-services-value')),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).selected,
        0,
        reason:
            'a stat-tile tap must never switch the active tab — only the '
            'ProfileTabBar itself may',
      );
      expect(
        find.byKey(const Key('salon-staff-profile-service-categories')),
        findsNothing,
      );
    });
  });

  // -------------------------------------------------------------------
  // Phase 307 — the trailing management gear.
  // -------------------------------------------------------------------
  group('management gear', () {
    testWidgets(
      'an owner sees the gear on a MASTER member and it pushes the staff '
      'settings route',
      (tester) async {
        await _pumpRouted(
          tester,
          _kMasterId,
          (ref) async => (_masterMember, _masterServices),
          user: _kOwner,
        );

        final Finder gear = find.byKey(const Key('btn-master-settings'));
        expect(gear, findsOneWidget);
        expect(find.byKey(const Key('btn-admin-settings')), findsNothing);

        await tester.tap(gear);
        await tester.pumpAndSettle();

        // Pinned on the RESOLVED PAGE TYPE, not the path string — `push`
        // (unlike `go`) is excluded from `currentConfiguration.fullPath`.
        expect(find.byType(StaffSettingsScreen), findsOneWidget);
        final StaffSettingsScreen settings = tester.widget<StaffSettingsScreen>(
          find.byType(StaffSettingsScreen),
        );
        expect(settings.salonId, _kSalonId);
        expect(settings.memberId, _kMasterId);
      },
    );

    testWidgets('an ADMIN viewer sees no gear on a MASTER member', (
      tester,
    ) async {
      await _pumpRouted(
        tester,
        _kMasterId,
        (ref) async => (_masterMember, _masterServices),
        user: _kAdminViewer,
      );

      expect(find.byKey(const Key('btn-master-settings')), findsNothing);
      expect(find.byKey(const Key('btn-admin-settings')), findsNothing);
    });

    testWidgets(
      'an ADMIN viewer still sees the gear on an ADMIN member, and it '
      'pushes the staff settings route',
      (tester) async {
        await _pumpRouted(
          tester,
          _kAdminId,
          (ref) async => (_adminMember, const <MasterService>[]),
          user: _kAdminViewer,
        );

        final Finder gear = find.byKey(const Key('btn-admin-settings'));
        expect(gear, findsOneWidget);

        await tester.tap(gear);
        await tester.pumpAndSettle();

        expect(find.byType(StaffSettingsScreen), findsOneWidget);
      },
    );

    testWidgets('an owner sees no gear on their OWN master row', (
      tester,
    ) async {
      await _pumpRouted(
        tester,
        _kMasterId,
        (ref) async => (_masterMember, _masterServices),
        user: _kOwnerAsMaster,
      );

      expect(find.byKey(const Key('btn-master-settings')), findsNothing);
    });
  });

  // ── Phase 371 — the OWNER's row is read-only for a non-owner viewer. ──────
  group("owner's row gating (Phase 371)", () {
    const SalonStaffMember ownerRow = SalonStaffMember(
      userId: _kMasterId,
      masterId: 'master-row-owner-1',
      role: SalonStaffRole.master,
      masterType: MasterType.salonOwner,
      firstName: 'Оксана',
      lastName: 'Швець',
    );

    testWidgets('an ADMIN viewing the owner hides both cards and shows the '
        'notice', (tester) async {
      await _pumpRouted(
        tester,
        _kMasterId,
        (ref) async => (ownerRow, const <MasterService>[]),
        user: _kAdminViewer,
      );
      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));

      expect(
        find.byKey(const Key('salon-staff-profile-schedule-row')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-services-row')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-owner-row-read-only')),
        findsOneWidget,
      );
      expect(find.text(l10n.staffOwnerRowReadOnlyTitle), findsOneWidget);
      expect(find.text(l10n.staffOwnerRowReadOnlyBody), findsOneWidget);
    });

    testWidgets('cold window: owner on their OWN row while mySalons is '
        'pending sees a loading placeholder, never the notice; once resolved, '
        'both cards', (tester) async {
      _GatedMySalons.gate = Completer<List<Salon>>();
      final GoRouter router = _profileRouter(_kMasterId);
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._overrides(
            _kMasterId,
            (ref) async => (ownerRow, const <MasterService>[]),
          ),
          authProvider.overrideWith(() => _StubAuthNotifier(_kOwnerAsMaster)),
          mySalonsProvider.overrideWith(_GatedMySalons.new),
        ],
      );
      await tester.pumpUntilFound(
        find.byKey(const Key('salon-staff-profile-owner-row-pending')),
      );

      expect(
        find.byKey(const Key('salon-staff-profile-owner-row-pending')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-owner-row-read-only')),
        findsNothing,
        reason: 'pending is not a verdict — no flash of the notice',
      );

      _GatedMySalons.gate.complete(const <Salon>[
        Salon(id: _kSalonId, name: 'Салон'),
      ]);
      await tester.pumpUntilFound(
        find.byKey(const Key('salon-staff-profile-schedule-row')),
      );
      expect(
        find.byKey(const Key('salon-staff-profile-schedule-row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-owner-row-read-only')),
        findsNothing,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('the OWNER viewing their own row keeps both cards, no notice', (
      tester,
    ) async {
      await _pumpRouted(
        tester,
        _kMasterId,
        (ref) async => (ownerRow, const <MasterService>[]),
        user: _kOwnerAsMaster,
        extraOverrides: <Object>[
          mySalonsProvider.overrideWith(_SettledMySalons.new),
        ],
      );

      expect(
        find.byKey(const Key('salon-staff-profile-schedule-row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-services-row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-owner-row-read-only')),
        findsNothing,
      );
    });

    testWidgets('an ADMIN viewing a NORMAL master keeps both cards, no '
        'notice', (tester) async {
      await _pumpRouted(
        tester,
        _kMasterId,
        (ref) async => (_masterMember, _masterServices),
        user: _kAdminViewer,
      );

      expect(
        find.byKey(const Key('salon-staff-profile-schedule-row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-services-row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-owner-row-read-only')),
        findsNothing,
      );
    });
  });

  // ── Phase 312 (D3/D11) — the «Графік роботи» schedule row. ────────────────
  group('schedule row (Phase 312, D3/D11)', () {
    testWidgets('does not render on the ADMIN branch', (tester) async {
      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kAdminId),
        overrides: _overrides(
          _kAdminId,
          (ref) async => (_adminMember, const <MasterService>[]),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('salon-staff-profile-schedule-row')),
        findsNothing,
      );
    });

    testWidgets('AsyncData non-empty → the formatted weekly-hours summary', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: <Object>[
          ..._overrides(
            _kMasterId,
            (ref) async => (_masterMember, _masterServices),
          ),
          weeklyScheduleProvider(
            _scheduleRowScope,
          ).overrideWith(_FixedWeekly.new),
        ],
      );
      await tester.pumpAndSettle();

      // i18n-finder-ok: this pins the D11 formatted-hours VALUE itself (the
      // day-range + time-span text `weeklyScheduleSummary` produces), which
      // is the actual thing under test here — no unit test of
      // `weeklyScheduleSummary()` exists elsewhere in the suite, so
      // recomputing the expected string via that same formatter in this test
      // would make the assertion tautological (compare the formatter against
      // itself) rather than a real regression check. A `Key` would only
      // prove the row rendered SOME text, not which text, which is weaker
      // than what this test exists to prove.
      expect(find.text('Пн–Пт · 09:00–18:00'), findsOneWidget);
    });

    testWidgets(
      'AsyncData empty (no template) → «Не задано», NOT a stale/blank value',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_EmptyWeekly.new),
          ],
        );
        await tester.pumpAndSettle();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SalonStaffProfileScreen)),
        );
        expect(find.text(l10n.staffProfileScheduleNotSet), findsOneWidget);
      },
    );

    testWidgets(
      "AsyncError → '—', NOT «Не задано» — that would assert a fact the app "
      'does not have',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_ErrorWeekly.new),
          ],
          retry: (_, _) => null,
        );
        await tester.pumpAndSettle();

        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SalonStaffProfileScreen)),
        );
        // Scoped to the schedule row itself — the stats row's experience
        // `StatTile` ALSO renders a static, unconditional '—' (no tenure
        // field on the domain model), so a bare `find.text('—')` over-matches.
        final Finder row = find.byKey(
          const Key('salon-staff-profile-schedule-row'),
        );
        expect(
          find.descendant(of: row, matching: find.text('—')),
          findsOneWidget,
        );
        expect(find.text(l10n.staffProfileScheduleNotSet), findsNothing);
      },
    );

    testWidgets(
      // THE MUTATION-CRITICAL CASE for D11's OTHER gate condition (plan
      // mutation "row gate → value == null → stale hours"): a settled
      // AsyncData that later TRANSITIONS to AsyncError carries the STALE
      // formatted hours forward on `.value` via Riverpod's own
      // `copyWithPrevious` — a gate written as `asyncWeekly.value != null`
      // (instead of the concrete `is AsyncData` subtype check) would keep
      // rendering the pre-error hours as if nothing had gone wrong. This is
      // the ONE scenario the plain AsyncData/AsyncError/AsyncLoading fakes
      // above cannot discriminate (a FRESH AsyncError never carries a prior
      // value at all, so `value != null` and `is AsyncData` agree there).
      'AsyncData that TRANSITIONS to AsyncError renders \'—\', NOT the stale '
      'formatted hours (mutation: gate must be the AsyncData SUBTYPE, never '
      '"value != null")',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final _TransitionableWeekly notifier = _TransitionableWeekly();
        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(() => notifier),
          ],
          retry: (_, _) => null,
        );
        await tester.pumpAndSettle();

        // Sanity: settled state shows the formatted hours first — otherwise
        // this test could pass for the wrong reason (never having shown a
        // value to go stale).
        // i18n-finder-ok: pins the actual D11 formatted-hours text (same
        // reasoning as the AsyncData-non-empty test above) — no other unit
        // test covers `weeklyScheduleSummary()`'s output, so a `Key` or a
        // formatter-recomputed string would prove only "some text rendered",
        // not that it is the pre-error hours specifically.
        expect(find.text('Пн–Пт · 09:00–18:00'), findsOneWidget);

        notifier.forceError(const ServerFailure(statusCode: 500));
        await tester.pump();

        final Finder row = find.byKey(
          const Key('salon-staff-profile-schedule-row'),
        );
        expect(
          find.descendant(of: row, matching: find.text('—')),
          findsOneWidget,
          reason:
              'must fail closed to \'—\' on AsyncError even though '
              '.value still carries the stale pre-error hours',
        );
        // i18n-finder-ok: proves the STALE pre-error hours text is gone —
        // the mutation-critical assertion this test exists for. A `Key`
        // lookup can't discriminate "row shows '—'" from "row still shows
        // the stale hours under the same key"; only matching the exact prior
        // text's absence proves the stale value didn't leak through.
        expect(find.text('Пн–Пт · 09:00–18:00'), findsNothing);
      },
    );

    testWidgets(
      // THE MUTATION-CRITICAL CASE (D11 / plan mutation "row gate → "
      // "value == null → stale hours"): an unresolved AsyncLoading with NO
      // value at all must render `loading: true`, never fall through to
      // any text value.
      'AsyncLoading (unresolved, no value yet) → loading spinner, no text '
      'value at all',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_LoadingWeekly.new),
          ],
        );
        // NOT `pumpAndSettle()` — `_LoadingWeekly` never resolves, and the
        // row's `SettingsRow(loading: true)` swaps in an indeterminate
        // `CircularProgressIndicator`, an animation that never settles on
        // its own (the same trap `staff_settings_screen.dart`'s
        // `_confirmOpen` doc records). A bounded number of plain `pump()`s
        // lets the reveal animation + the async gap resolve without waiting
        // for an animation that runs forever.
        await tester.pump();
        // fixed-wait-ok: `_LoadingWeekly` never resolves, so there is no
        // condition to pump-until — these two fixed pumps are the bounded
        // advance the comment above describes (letting the reveal animation
        // + async microtask gap settle) without waiting on an animation that
        // runs forever, per the guard's own "real-async step where
        // pump-until is impossible" exception.
        await tester.pump(const Duration(milliseconds: 50));
        // fixed-wait-ok: second of the two bounded pumps — see immediately
        // above.
        await tester.pump(const Duration(seconds: 1));

        expect(
          find.byKey(const ValueKey<String>('management_action_card_loading')),
          findsOneWidget,
        );
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byType(SalonStaffProfileScreen)),
        );
        expect(find.text(l10n.staffProfileScheduleNotSet), findsNothing);
        // Scoped to the schedule row — the stats row's experience `StatTile`
        // ALSO renders a static, unconditional '—' (no tenure field on the
        // domain model), so a bare `find.text('—')` over-matches.
        final Finder row = find.byKey(
          const Key('salon-staff-profile-schedule-row'),
        );
        expect(
          find.descendant(of: row, matching: find.text('—')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'tapping the row navigates to the SALON-scoped schedule route with '
      'the resolved ScheduleScope',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final GoRouter router = GoRouter(
          initialLocation: RouteNames.salonManageStaffMember(
            _kSalonId,
            _kMasterId,
          ),
          routes: <RouteBase>[
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId',
              builder: (context, state) => SalonStaffProfileScreen(
                salonId: state.pathParameters['salonId']!,
                memberId: state.pathParameters['memberId']!,
              ),
            ),
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId/schedule',
              builder: (context, state) =>
                  MasterScheduleScreen(scope: state.extra as ScheduleScope?),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_FixedWeekly.new),
          ],
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('salon-staff-profile-schedule-row')),
        );
        await tester.pumpAndSettle();

        final MasterScheduleScreen pushed = tester.widget<MasterScheduleScreen>(
          find.byType(MasterScheduleScreen),
        );
        expect(pushed.scope, _scheduleRowScope);
      },
    );
  });

  // ── Phase 318 (D1/D2/D3/D4) — the «Послуги» services row. ─────────────────
  group('services row (Phase 318, D1/D2/D3/D4)', () {
    testWidgets(
      'does not render on the ADMIN branch (isNotAdmin guard — the SECOND '
      'thing this phase adds behind it)',
      (tester) async {
        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kAdminId,
          ),
          overrides: _overrides(
            _kAdminId,
            (ref) async => (_adminMember, const <MasterService>[]),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('salon-staff-profile-services-row')),
          findsNothing,
        );
        // Anti-vacuity: the sibling schedule row (already proven absent for
        // ADMIN above) is ALSO absent here — confirms the whole `if
        // (!isAdmin)` block was suppressed, not that this row happens to be
        // omitted through some OTHER path (mutation 4 moves it outside the
        // guard, which this pairing catches even if the schedule row's own
        // gate stayed intact).
        expect(
          find.byKey(const Key('salon-staff-profile-schedule-row')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'renders ENABLED with the active-service count for a master entry with '
      'a masterId',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: _overrides(
            _kMasterId,
            (ref) async => (_masterMember, _masterServices),
          ),
        );
        await tester.pumpAndSettle();

        final Finder row = find.byKey(
          const Key('salon-staff-profile-services-row'),
        );
        expect(row, findsOneWidget);
        final ManagementActionCard widget = tester.widget<ManagementActionCard>(
          row,
        );
        expect(widget.enabled, isTrue);

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        final String expectedValue = l10n.staffProfileServicesCount(
          _masterServices.length,
        );
        expect(
          widget.value,
          expectedValue,
          reason:
              'D3 — the SAME count already backing the services stat tile '
              '(services.length == 2), not member.serviceCount (99, '
              'deliberately mismatched on the fixture)',
        );
        // Rendered, not merely the field — a field-only read would pass even
        // if ManagementActionCard silently dropped `value` from its own
        // layout.
        expect(
          find.descendant(of: row, matching: find.text(expectedValue)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Phase 325, D3 — a genuinely-resolved EMPTY catalogue renders «Ще '
      'немає», never «0 послуг»',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: _overrides(
            _kMasterId,
            // `_masterMemberNoExtras` carries a `masterId` (row stays
            // ENABLED) but zero services — a resolved AsyncData, NOT a
            // failed load (see the production screen's own D3 comment: a
            // failed load of this data never reaches this card at all).
            (ref) async => (_masterMemberNoExtras, const <MasterService>[]),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        final Finder row = find.byKey(
          const Key('salon-staff-profile-services-row'),
        );
        expect(
          tester.widget<ManagementActionCard>(row).value,
          l10n.staffProfileServicesEmpty,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text(l10n.staffProfileServicesCount(0)),
          ),
          findsNothing,
          reason:
              'D3 — «0 послуг» would assert an empty catalogue using the '
              'SAME copy a failed load could otherwise be mistaken for; '
              '«Ще немає» is the distinct, unambiguous empty-state copy',
        );
      },
    );

    testWidgets('renders DISABLED (never omitted) when the master entry has no '
        'masterId, and tapping performs no navigation', (tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final GoRouter router = GoRouter(
        initialLocation: RouteNames.salonManageStaffMember(
          _kSalonId,
          _kMasterId,
        ),
        routes: <RouteBase>[
          GoRoute(
            path: '/salons/:salonId/manage/staff/:memberId',
            builder: (context, state) => SalonStaffProfileScreen(
              salonId: state.pathParameters['salonId']!,
              memberId: state.pathParameters['memberId']!,
            ),
          ),
          GoRoute(
            path: '/salons/:salonId/manage/staff/:memberId/services',
            builder: (context, state) =>
                const _ServicesRouteMarker(salonId: '', memberId: ''),
          ),
        ],
      );
      addTearDown(router.dispose);

      // `_masterMemberNoMasterId` is role MASTER with NO `masterId` set — the
      // data-anomaly case `salon_staff_profile_screen.dart`'s own D2-mirror
      // comment guards against.
      await tester.pumpRoutedApp(
        router,
        overrides: _overrides(
          _kMasterId,
          (ref) async => (_masterMemberNoMasterId, _masterServices),
        ),
      );
      await tester.pumpAndSettle();

      final Finder row = find.byKey(
        const Key('salon-staff-profile-services-row'),
      );
      expect(
        row,
        findsOneWidget,
        reason:
            'the row RENDERS, disabled — never omitted (mirrors the '
            'schedule row\'s own contract)',
      );
      // THE mutation-critical assertion (mutation 2: delete `enabled:
      // hasMasterId`) — the row's own `onTap` ternary is ALSO a no-op in
      // that mutated state, so a nav-only assertion below would stay green
      // even with the guard deleted. Only reading `.enabled` catches it.
      expect(tester.widget<ManagementActionCard>(row).enabled, isFalse);

      // No push ever happens on this branch (the row is disabled — `onTap`
      // is a no-op), so the ImperativeRouteMatch exclusion the raw-read gate
      // guards against never bites: this raw read IS the proof nothing was
      // pushed on top of it.
      // router-location-ok: no push occurs on this disabled-row branch.
      final String before = router.routerDelegate.currentConfiguration.uri
          .toString();
      await tester.tap(row);
      await tester.pumpAndSettle();
      // router-location-ok: no push occurs on this disabled-row branch.
      final String after = router.routerDelegate.currentConfiguration.uri
          .toString();

      expect(
        after,
        before,
        reason: 'no navigation must occur when masterId is null',
      );
      expect(find.byType(_ServicesRouteMarker), findsNothing);
    });

    testWidgets(
      'tapping pushes salonManageStaffServices with the memberId (userId) in '
      'the path, resolved on the PAGE TYPE — never a location string',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final GoRouter router = GoRouter(
          initialLocation: RouteNames.salonManageStaffMember(
            _kSalonId,
            _kMasterId,
          ),
          routes: <RouteBase>[
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId',
              builder: (context, state) => SalonStaffProfileScreen(
                salonId: state.pathParameters['salonId']!,
                memberId: state.pathParameters['memberId']!,
              ),
            ),
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId/services',
              builder: (context, state) => _ServicesRouteMarker(
                salonId: state.pathParameters['salonId']!,
                memberId: state.pathParameters['memberId']!,
              ),
            ),
            // Registered so MUTATION 1 (onTap retargeted at the schedule
            // route) resolves to a DIFFERENT page TYPE instead of an
            // unmatched-route crash — the assertion below must go red on the
            // TYPE, not on an exception.
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId/schedule',
              builder: (context, state) => const _ScheduleRouteMarkerStub(),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          // `_masterMember` fixture: masterId ('master-row-1') DIFFERS from
          // userId (_kMasterId, 'staff-master-1') — reused deliberately so
          // this test does not need a fresh fixture to satisfy the
          // differing-ids requirement (`project_fixture_values_can_defang_
          // assertions`).
          overrides: _overrides(
            _kMasterId,
            (ref) async => (_masterMember, _masterServices),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('salon-staff-profile-services-row')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byType(_ServicesRouteMarker),
          findsOneWidget,
          reason:
              'pinned on the RESOLVED PAGE TYPE — push (unlike go) is '
              'excluded from currentConfiguration.fullPath, so a location-'
              'string assertion here would not actually prove navigation',
        );
        expect(find.byType(_ScheduleRouteMarkerStub), findsNothing);

        final _ServicesRouteMarker marker = tester.widget<_ServicesRouteMarker>(
          find.byType(_ServicesRouteMarker),
        );
        expect(marker.salonId, _kSalonId);
        expect(
          marker.memberId,
          _kMasterId,
          reason:
              'the path must carry the userId (_kMasterId == '
              '"staff-master-1"), NEVER the masterId ("master-row-1") — '
              'the master ROW id is resolved inside the route by phase '
              "317's shell, not here",
        );
      },
    );

    testWidgets(
      'D4 — popping the services subtree after a MUTATION invalidates the '
      'profile and the refetched (not retained) count renders',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        int builds = 0;
        List<MasterService> currentServices = _masterServices;

        final GoRouter router = GoRouter(
          initialLocation: RouteNames.salonManageStaffMember(
            _kSalonId,
            _kMasterId,
          ),
          routes: <RouteBase>[
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId',
              builder: (context, state) => SalonStaffProfileScreen(
                salonId: state.pathParameters['salonId']!,
                memberId: state.pathParameters['memberId']!,
              ),
            ),
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId/services',
              builder: (context, state) =>
                  const _ServicesRouteMarker(salonId: '', memberId: ''),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            salonStaffMemberProfileProvider(_kSalonId, _kMasterId).overrideWith(
              (ref) async {
                builds++;
                return (_masterMember, currentServices);
              },
            ),
            approvedCategoriesProvider.overrideWith(
              (ref) async => const <ServiceCategoryOption>[],
            ),
          ],
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));

        expect(builds, 1, reason: 'precondition — one initial fetch');
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-services-value')),
              )
              .data,
          '2',
        );

        await tester.tap(
          find.byKey(const Key('salon-staff-profile-services-row')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(_ServicesRouteMarker), findsOneWidget);
        expect(
          builds,
          1,
          reason: 'PUSHING must not itself refetch — only the RETURN does',
        );

        // Simulate the subtree adding a service BEFORE the operator returns —
        // the fixture the invalidated re-fetch must actually pick up.
        currentServices = _masterServicesPlusOne;
        // 2026-09-13 audit (M7) — and the SIGNAL that a mutation happened.
        // The real subtree bumps this through the one fan-out point
        // `invalidateMasterServiceCatalogues(ref)`, which every create / edit
        // / delete in `ServiceSetupScreen` / `ServiceEditScreen` calls. The
        // return-side invalidate is gated on that counter changing, so a
        // fixture that swaps the data without bumping it is a LOOK, not a
        // mutation — see the companion test below.
        ProviderScope.containerOf(
          tester.element(find.byType(_ServicesRouteMarker)),
        ).read(serviceCatalogueRevisionProvider.notifier).bump();

        router.pop();
        await tester.pumpAndSettle();

        expect(find.byType(_ServicesRouteMarker), findsNothing);
        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
        expect(
          builds,
          2,
          reason:
              'D4 — the invalidation on return must trigger a genuine '
              'REFETCH (a second `create` call), never merely retain the '
              'stale `.value` (project_riverpod_seamless_invalidate_gotcha)',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-services-value')),
              )
              .data,
          '3',
          reason:
              'the stat tile must show the NEW count after the invalidated '
              'refetch resolves',
        );
        expect(
          find.text(l10n.staffProfileServicesCount(3)),
          findsOneWidget,
          reason: 'the row\'s own value must also reflect the refetch',
        );
        expect(
          find.text(l10n.staffProfileServicesCount(2)),
          findsNothing,
          reason: 'the stale pre-return count must be gone, not merely joined',
        );
      },
    );

    // 2026-09-13 audit (M7, mobile-perf LOW) — the OTHER half of the gate.
    //
    // Without it, deleting the `if (after == before) return;` guard in
    // `salon_staff_profile_screen.dart` leaves the test above green, because
    // "invalidate always" satisfies "invalidate after a mutation" too. This
    // is the case that goes red on that deletion: a pure LOOK — push into the
    // services subtree, mutate nothing, come straight back — must cost NO
    // second `getMasterServices(masterId)` round trip.
    testWidgets(
      'a LOOK (push and return with no mutation) does NOT refetch the profile',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        int builds = 0;

        final GoRouter router = GoRouter(
          initialLocation: RouteNames.salonManageStaffMember(
            _kSalonId,
            _kMasterId,
          ),
          routes: <RouteBase>[
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId',
              builder: (context, state) => SalonStaffProfileScreen(
                salonId: state.pathParameters['salonId']!,
                memberId: state.pathParameters['memberId']!,
              ),
            ),
            GoRoute(
              path: '/salons/:salonId/manage/staff/:memberId/services',
              builder: (context, state) =>
                  const _ServicesRouteMarker(salonId: '', memberId: ''),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            salonStaffMemberProfileProvider(_kSalonId, _kMasterId).overrideWith(
              (ref) async {
                builds++;
                return (_masterMember, _masterServices);
              },
            ),
            approvedCategoriesProvider.overrideWith(
              (ref) async => const <ServiceCategoryOption>[],
            ),
          ],
        );
        await tester.pumpAndSettle();

        expect(builds, 1, reason: 'precondition — one initial fetch');

        await tester.tap(
          find.byKey(const Key('salon-staff-profile-services-row')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(_ServicesRouteMarker), findsOneWidget);

        // NOTHING is bumped here — that is the whole point.
        router.pop();
        await tester.pumpAndSettle();

        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
        expect(
          builds,
          1,
          reason:
              'M7 — `salonStaffMemberProfileProvider.build` re-runs '
              '`getMasterServices(masterId)`; an operator who only LOOKED '
              'must not pay for that round trip. Goes red the moment the '
              'revision gate is removed and the invalidate becomes '
              'unconditional again.',
        );
        // And the rendered count is the ORIGINAL one — the screen is showing
        // live state, not a stale-but-correct coincidence.
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-services-value')),
              )
              .data,
          '2',
        );
      },
    );
  });

  // ── 2026-09-26 (owner/admin master-card polish) — «Не задано» / «Ще
  // немає» render in [BrandColors.error] so an operator spots an
  // unconfigured master at a glance. Only the two genuinely-empty states —
  // never the '' loading sentinel, never the '—' AsyncError sentinel (that
  // means "couldn't load", not "not set" — see the screen's own comments
  // above the schedule/services value computation), and never a resolved,
  // non-empty value. Reads the rendered [Text]'s OWN `style.color` (fully
  // specified by `ManagementActionCard` — see its `valueColor` doc — never
  // merged from an ambient `DefaultTextStyle`), not merely the
  // `ManagementActionCard.valueColor` field, so a build that computed the
  // right colour but failed to thread it into the actual paint would still
  // be caught.
  group('empty schedule/services value colour (2026-09-26)', () {
    Color? valueColorOf(WidgetTester tester, Key rowKey) {
      final Finder row = find.byKey(rowKey);
      final Finder valueText = find.descendant(
        of: row,
        matching: find.byKey(kManagementActionCardValueKey),
      );
      return tester.widget<Text>(valueText).style?.color;
    }

    testWidgets(
      'schedule row: AsyncData empty (no template) → «Не задано» value text '
      'is BrandColors.error',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_EmptyWeekly.new),
          ],
        );
        await tester.pumpAndSettle();

        expect(
          valueColorOf(tester, const Key('salon-staff-profile-schedule-row')),
          BrandColors.error,
        );
      },
    );

    testWidgets(
      'services row: a genuinely-resolved EMPTY catalogue → «Ще немає» value '
      'text is BrandColors.error',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: _overrides(
            _kMasterId,
            (ref) async => (_masterMemberNoExtras, const <MasterService>[]),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          valueColorOf(tester, const Key('salon-staff-profile-services-row')),
          BrandColors.error,
        );
      },
    );

    testWidgets(
      'populated schedule AND populated services → neither value text is '
      'BrandColors.error',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_FixedWeekly.new),
          ],
        );
        await tester.pumpAndSettle();

        expect(
          valueColorOf(tester, const Key('salon-staff-profile-schedule-row')),
          isNot(BrandColors.error),
        );
        expect(
          valueColorOf(tester, const Key('salon-staff-profile-services-row')),
          isNot(BrandColors.error),
        );
      },
    );

    testWidgets(
      "schedule row: AsyncError → '—' value text is NOT BrandColors.error — "
      "'—' means \"couldn't load\", not \"not set\"",
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_ErrorWeekly.new),
          ],
          retry: (_, _) => null,
        );
        await tester.pumpAndSettle();

        expect(
          valueColorOf(tester, const Key('salon-staff-profile-schedule-row')),
          isNot(BrandColors.error),
        );
      },
    );
  });

  // ── Gap ownership regression, Phase 354 rewrite ─────────────────────────
  //
  // Pre-354 this group pinned the management pair as the stats row's
  // IMMEDIATE sibling (2026-09-14, defect 5). User decision 2026-09-26
  // ("at the bottom of the page") reverses that placement: the pair is now
  // the LAST section on the page, a sibling of `ProfileTabSection` (not a
  // child of it), so it renders identically no matter which tab is active.
  // These cases pin the NEW invariant the same way the old ones pinned the
  // old one: actual rendered geometry via `getBottomLeft`/`getTopLeft`
  // (`project_widget_field_assertion_is_vacuous`), plus an explicit
  // tab-independence check the old layout never needed (the pair used to sit
  // OUTSIDE the tab mechanism entirely, so a tab switch was never even a
  // candidate for moving it).
  group('gap ownership — tab body to management pair (Phase 354)', () {
    testWidgets('exactly one VelvetSpacing.xl separates the tab body from the '
        'management pair', (tester) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: <Object>[
          ..._overrides(
            _kMasterId,
            (ref) async => (_masterMemberNoExtras, const <MasterService>[]),
          ),
          weeklyScheduleProvider(
            _scheduleRowScope,
          ).overrideWith(_FixedWeekly.new),
        ],
      );
      await tester.pumpAndSettle();

      // Sanity — default tab (0, «Про себе») renders the muted
      // empty-about copy (no bio) and no phone (`_masterMemberNoExtras`
      // carries neither), so the tab-body reveal is a small, predictable
      // block.
      expect(
        find.byKey(const Key('salon-staff-profile-about-empty')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('salon-staff-profile-contact-phone')),
        findsNothing,
      );

      final double tabBodyBottom = tester
          .getBottomLeft(find.byKey(const Key('salon-staff-profile-reveal-3')))
          .dy;
      final double pairTop = tester
          .getTopLeft(find.byKey(const Key('salon-staff-profile-reveal-5')))
          .dy;

      expect(
        pairTop - tabBodyBottom,
        moreOrLessEquals(VelvetSpacing.xl, epsilon: 0.5),
        reason:
            'a doubled gap, a missing gap, or the pair drifting back '
            'ABOVE the tab body must all fail this assertion',
      );
    });

    // Position invariance under the FULL fixture — proves the pair still
    // sits directly under the (now much taller) tab body rather than
    // anywhere else on the page, mirroring the pre-354 case's own
    // anti-vacuity rationale.
    testWidgets('the pair remains the tab body`s IMMEDIATE sibling when bio, '
        'categories and contacts are ALL present (position, not just gap)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpApp(
        const SalonStaffProfileScreen(salonId: _kSalonId, memberId: _kMasterId),
        overrides: <Object>[
          ..._overrides(
            _kMasterId,
            (ref) async => (_masterMember, _masterServices),
          ),
          weeklyScheduleProvider(
            _scheduleRowScope,
          ).overrideWith(_FixedWeekly.new),
        ],
      );
      await tester.pumpAndSettle();

      // Anti-vacuity: the default tab really does render bio + phone this
      // time (categories sit behind the «Послуги» tab and are checked by
      // the tab-independence case below instead).
      expect(find.byKey(const Key('salon-staff-profile-bio')), findsOneWidget);
      expect(
        find.byKey(const Key('salon-staff-profile-contact-phone')),
        findsOneWidget,
      );

      final double tabBodyBottom = tester
          .getBottomLeft(find.byKey(const Key('salon-staff-profile-reveal-3')))
          .dy;
      final double pairTop = tester
          .getTopLeft(find.byKey(const Key('salon-staff-profile-reveal-5')))
          .dy;

      expect(
        pairTop - tabBodyBottom,
        moreOrLessEquals(VelvetSpacing.xl, epsilon: 0.5),
        reason:
            'the pair must sit directly under the tab body regardless of '
            'how much content that body holds',
      );
    });

    testWidgets(
      'the pair renders identically (present, enabled, same values) no '
      'matter which tab is active',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpApp(
          const SalonStaffProfileScreen(
            salonId: _kSalonId,
            memberId: _kMasterId,
          ),
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            weeklyScheduleProvider(
              _scheduleRowScope,
            ).overrideWith(_FixedWeekly.new),
          ],
        );
        await tester.pumpAndSettle();

        final l10n = await AppLocalizations.delegate.load(const Locale('uk'));
        final String expectedServicesValue = l10n.staffProfileServicesCount(
          _masterServices.length,
        );

        for (final int tab in <int>[
          MasterProfileTab.portfolio.index,
          MasterProfileTab.services.index,
          MasterProfileTab.reviews.index,
          MasterProfileTab.about.index,
        ]) {
          await tester.ensureVisible(
            find.byKey(Key('salon-staff-profile-tab-$tab')),
          );
          await tester.tap(find.byKey(Key('salon-staff-profile-tab-$tab')));
          await tester.pumpAndSettle();

          final Finder scheduleRow = find.byKey(
            const Key('salon-staff-profile-schedule-row'),
          );
          final Finder servicesRow = find.byKey(
            const Key('salon-staff-profile-services-row'),
          );
          expect(scheduleRow, findsOneWidget, reason: 'tab $tab');
          expect(servicesRow, findsOneWidget, reason: 'tab $tab');
          expect(
            tester.widget<ManagementActionCard>(scheduleRow).enabled,
            isTrue,
            reason: 'tab $tab',
          );
          expect(
            tester.widget<ManagementActionCard>(servicesRow).value,
            expectedServicesValue,
            reason: 'tab $tab',
          );
        }
      },
    );
  });

  // -------------------------------------------------------------------
  // Phase 357 (user request 2026-09-26) — «Послуги» tab category cards are
  // tappable for the owner/admin viewer too (mirrors `MasterProfileScreen`'s
  // own `interactive: true` «Послуги» tab), redirected via
  // `ServiceCategoryCardList.onCategoryTap` to the SAME destination the
  // management pair's own «Послуги» card opens
  // (`RouteNames.salonManageStaffServices`) rather than
  // `ServiceCategoryCard`'s built-in `RouteNames.services` default — that
  // route is scoped to the AUTHENTICATED viewer, not the staff member being
  // viewed. Non-interactive whenever the management row itself would be
  // disabled (no resolved `masterId`), same gate as the pair below it.
  // -------------------------------------------------------------------
  group('«Послуги» tab category cards tappable (Phase 357)', () {
    GoRouter buildServicesRouter() => GoRouter(
      initialLocation: RouteNames.salonManageStaffMember(_kSalonId, _kMasterId),
      routes: <RouteBase>[
        GoRoute(
          path: '/salons/:salonId/manage/staff/:memberId',
          builder: (context, state) => SalonStaffProfileScreen(
            salonId: state.pathParameters['salonId']!,
            memberId: state.pathParameters['memberId']!,
          ),
        ),
        GoRoute(
          path: '/salons/:salonId/manage/staff/:memberId/services',
          builder: (context, state) => _ServicesRouteMarker(
            salonId: state.pathParameters['salonId']!,
            memberId: state.pathParameters['memberId']!,
          ),
        ),
      ],
    );

    Future<void> openServicesTab(WidgetTester tester) async {
      await tester.ensureVisible(
        find.byKey(
          Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
        ),
      );
      await tester.tap(
        find.byKey(
          Key('salon-staff-profile-tab-${MasterProfileTab.services.index}'),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'an OWNER viewer tapping a category card lands on the SAME services '
      'page the management row opens, for THIS master',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final GoRouter router = buildServicesRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            authProvider.overrideWith(() => _StubAuthNotifier(_kOwner)),
          ],
        );
        await tester.pumpAndSettle();
        await openServicesTab(tester);

        final Finder card = find.byKey(
          const Key('staff-profile-category-NAILS'),
        );
        expect(card, findsOneWidget);

        await tester.tap(card);
        await tester.pumpAndSettle();

        expect(
          find.byType(_ServicesRouteMarker),
          findsOneWidget,
          reason:
              'pinned on the RESOLVED PAGE TYPE, not a location string — '
              'push (unlike go) is excluded from '
              'currentConfiguration.fullPath',
        );
        final _ServicesRouteMarker marker = tester.widget<_ServicesRouteMarker>(
          find.byType(_ServicesRouteMarker),
        );
        expect(marker.salonId, _kSalonId);
        expect(
          marker.memberId,
          _kMasterId,
          reason:
              'the SAME route/args the management row\'s own «Послуги» '
              'card opens — never RouteNames.services (scoped to the '
              'AUTHENTICATED viewer, not the master being viewed)',
        );
      },
    );

    testWidgets(
      'an ADMIN viewer tapping a category card lands on the SAME services '
      'page the management row opens, for THIS master',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final GoRouter router = buildServicesRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            authProvider.overrideWith(() => _StubAuthNotifier(_kAdminViewer)),
          ],
        );
        await tester.pumpAndSettle();
        await openServicesTab(tester);

        final Finder card = find.byKey(
          const Key('staff-profile-category-BROWS'),
        );
        expect(card, findsOneWidget);

        await tester.tap(card);
        await tester.pumpAndSettle();

        expect(find.byType(_ServicesRouteMarker), findsOneWidget);
        final _ServicesRouteMarker marker = tester.widget<_ServicesRouteMarker>(
          find.byType(_ServicesRouteMarker),
        );
        expect(marker.salonId, _kSalonId);
        expect(marker.memberId, _kMasterId);
      },
    );

    testWidgets('a MASTER entry with no masterId keeps the category cards '
        'non-interactive — no chevron, and tapping performs no navigation', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final GoRouter router = buildServicesRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._overrides(
            _kMasterId,
            (ref) async => (_masterMemberNoMasterId, _masterServices),
          ),
          authProvider.overrideWith(() => _StubAuthNotifier(_kOwner)),
        ],
      );
      await tester.pumpAndSettle();
      await openServicesTab(tester);

      final Finder card = find.byKey(const Key('staff-profile-category-NAILS'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.arrow_forward_ios_rounded),
        ),
        findsNothing,
        reason:
            'a non-interactive card renders NO forward chevron — same '
            'contract `ServiceCategoryCard` already documents for the '
            'client-facing public profile',
      );

      // router-location-ok: no push occurs on this disabled-card branch.
      final String before = router.routerDelegate.currentConfiguration.uri
          .toString();
      await tester.tap(card);
      await tester.pumpAndSettle();
      // router-location-ok: no push occurs on this disabled-card branch.
      final String after = router.routerDelegate.currentConfiguration.uri
          .toString();

      expect(after, before, reason: 'no navigation on a disabled card');
      expect(find.byType(_ServicesRouteMarker), findsNothing);
    });

    testWidgets("an ADMIN viewing the OWNER's row: category cards are "
        'non-interactive (no chevron) and a tap navigates nowhere', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const SalonStaffMember ownerRow = SalonStaffMember(
        userId: _kMasterId,
        masterId: 'master-row-owner-1',
        role: SalonStaffRole.master,
        masterType: MasterType.salonOwner,
        firstName: 'Оксана',
        lastName: 'Швець',
      );
      final GoRouter router = buildServicesRouter();
      addTearDown(router.dispose);
      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          ..._overrides(_kMasterId, (ref) async => (ownerRow, _masterServices)),
          authProvider.overrideWith(() => _StubAuthNotifier(_kAdminViewer)),
        ],
      );
      await tester.pumpAndSettle();
      await openServicesTab(tester);

      final Finder card = find.byKey(const Key('staff-profile-category-NAILS'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.arrow_forward_ios_rounded),
        ),
        findsNothing,
        reason: 'interactive == false → no forward chevron',
      );
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(_ServicesRouteMarker), findsNothing);
    });

    // 2026-09-27 (REUSE-FIRST audit fix M2/M3) — the tab card and the
    // management row's «Послуги» card now both route through the SAME
    // `_openStaffServices` helper, so the invalidation contract the
    // management-row group already proves ("services row (Phase 318, D1/D2/
    // D3/D4)" — D4's mutation test and its M7 LOOK-doesn't-refetch
    // companion) must hold for THIS affordance too. Mirrors those two tests
    // verbatim, substituting the tab category card tap for the row tap.
    testWidgets('D4 (tab path) — popping the services subtree after a MUTATION '
        'invalidates the profile and the refetched count renders everywhere', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      int builds = 0;
      List<MasterService> currentServices = _masterServices;

      final GoRouter router = buildServicesRouter();
      addTearDown(router.dispose);

      await tester.pumpRoutedApp(
        router,
        overrides: <Object>[
          salonStaffMemberProfileProvider(_kSalonId, _kMasterId).overrideWith((
            ref,
          ) async {
            builds++;
            return (_masterMember, currentServices);
          }),
          approvedCategoriesProvider.overrideWith(
            (ref) async => const <ServiceCategoryOption>[],
          ),
          authProvider.overrideWith(() => _StubAuthNotifier(_kOwner)),
        ],
      );
      await tester.pumpAndSettle();
      await openServicesTab(tester);

      final l10n = await AppLocalizations.delegate.load(const Locale('uk'));

      expect(builds, 1, reason: 'precondition — one initial fetch');
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('salon-staff-profile-services-value')),
            )
            .data,
        '2',
      );

      await tester.tap(find.byKey(const Key('staff-profile-category-NAILS')));
      await tester.pumpAndSettle();
      expect(find.byType(_ServicesRouteMarker), findsOneWidget);
      expect(
        builds,
        1,
        reason: 'PUSHING must not itself refetch — only the RETURN does',
      );

      // Simulate the subtree adding a service BEFORE the operator
      // returns, and bump the SAME fan-out counter every create/edit/
      // delete in that subtree calls.
      currentServices = _masterServicesPlusOne;
      ProviderScope.containerOf(
        tester.element(find.byType(_ServicesRouteMarker)),
      ).read(serviceCatalogueRevisionProvider.notifier).bump();

      router.pop();
      await tester.pumpAndSettle();

      expect(find.byType(_ServicesRouteMarker), findsNothing);
      expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
      expect(
        builds,
        2,
        reason:
            'D4 (tab path) — the invalidation on return must trigger a '
            'genuine REFETCH, never merely retain the stale `.value` '
            '(project_riverpod_seamless_invalidate_gotcha)',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('salon-staff-profile-services-value')),
            )
            .data,
        '3',
        reason: 'the stat tile must show the NEW count after the refetch',
      );
      expect(
        find.text(l10n.staffProfileServicesCount(3)),
        findsOneWidget,
        reason:
            "the management row's own value must ALSO reflect it — "
            'proving the SAME provider was invalidated via the SHARED '
            'helper, not a tab-local copy of the logic',
      );
    });

    // The other half of the gate (mirrors the management-row group's own
    // "a LOOK ... does NOT refetch" test) — without the revision guard in
    // `_openStaffServices`, this goes red: a pure look-and-return would
    // otherwise still cost a second `getMasterServices(masterId)` call.
    testWidgets(
      'a LOOK via the TAB category card (push and return, no mutation) does '
      'NOT refetch the profile',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        int builds = 0;

        final GoRouter router = buildServicesRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            salonStaffMemberProfileProvider(_kSalonId, _kMasterId).overrideWith(
              (ref) async {
                builds++;
                return (_masterMember, _masterServices);
              },
            ),
            approvedCategoriesProvider.overrideWith(
              (ref) async => const <ServiceCategoryOption>[],
            ),
            authProvider.overrideWith(() => _StubAuthNotifier(_kOwner)),
          ],
        );
        await tester.pumpAndSettle();
        await openServicesTab(tester);

        expect(builds, 1, reason: 'precondition — one initial fetch');

        await tester.tap(find.byKey(const Key('staff-profile-category-NAILS')));
        await tester.pumpAndSettle();
        expect(find.byType(_ServicesRouteMarker), findsOneWidget);

        // NOTHING is bumped here — that is the whole point.
        router.pop();
        await tester.pumpAndSettle();

        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
        expect(
          builds,
          1,
          reason:
              'M7 (tab path) — an operator who only LOOKED via the tab card '
              'must not pay for that round trip either; goes red the '
              "moment `_openStaffServices`'s revision gate is removed.",
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('salon-staff-profile-services-value')),
              )
              .data,
          '2',
        );
      },
    );

    // mobile-qa audit-fix cycle 2 — mirrors master_profile_screen_test.dart's
    // own "the selected tab survives a push/pop through the category editor"
    // pin. `ProfileTabSelection.profileTabNotifier` lives on the `State`
    // (profile_tab_selection.dart: "Survives an in-screen push/pop because
    // the `State` this mixin is applied to is kept"), so this is the SAME
    // guarantee, just exercised through THIS screen's own push path (the
    // category card, Phase 357) instead of MasterProfileScreen's
    // «Додати послуги» button. Nothing in the D4/M7 tests above actually
    // reads the tab bar/tab body after popping — they only assert on the
    // tab-independent management-pair stat value — so this closes that gap.
    testWidgets(
      'the «Послуги» tab stays selected after a push/pop through a category '
      "card's services page",
      (tester) async {
        tester.view.physicalSize = const Size(800, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final GoRouter router = buildServicesRouter();
        addTearDown(router.dispose);

        await tester.pumpRoutedApp(
          router,
          overrides: <Object>[
            ..._overrides(
              _kMasterId,
              (ref) async => (_masterMember, _masterServices),
            ),
            authProvider.overrideWith(() => _StubAuthNotifier(_kOwner)),
          ],
        );
        await tester.pumpAndSettle();
        await openServicesTab(tester);

        final Finder card = find.byKey(
          const Key('staff-profile-category-NAILS'),
        );
        expect(card, findsOneWidget);

        await tester.tap(card);
        await tester.pumpAndSettle();
        expect(find.byType(_ServicesRouteMarker), findsOneWidget);

        router.pop();
        await tester.pumpAndSettle();

        expect(find.byType(SalonStaffProfileScreen), findsOneWidget);
        expect(
          find.byKey(const Key('staff-profile-category-NAILS')),
          findsOneWidget,
          reason:
              'still on «Послуги» after back — ProfileTabSelection keeps '
              'the State, same guarantee master_profile_screen_test.dart '
              'pins for MasterProfileScreen; a reset to tab 0 would make '
              'this card (and the whole «Послуги» tab body) disappear',
        );
      },
    );
  });

  // Phase 621 (MED-60 / SAL-54) — the master's portfolio, READ-ONLY, on the
  // «Про себе» tab. Context isolation (MED-38) still holds: salon photos
  // are never requested here.
  group('portfolio rail (phase 621)', () {
    const List<PortfolioPhoto> photos = <PortfolioPhoto>[
      PortfolioPhoto(id: 'a', url: 'https://media.test/a.webp'),
      PortfolioPhoto(id: 'b', url: 'https://media.test/b.webp'),
      PortfolioPhoto(id: 'c', url: 'https://media.test/c.webp'),
    ];
    const SalonStaffMember salonMasterRow = SalonStaffMember(
      userId: _kMasterId,
      masterId: 'master-row-1',
      role: SalonStaffRole.master,
      masterType: MasterType.salonMaster,
      firstName: 'Олена',
      lastName: 'Ковальчук',
      phoneNumber: '+380671112233',
      bio: 'Досвідчений майстер.',
    );
    const SalonStaffMember ownerRow = SalonStaffMember(
      userId: _kMasterId,
      masterId: 'master-row-owner-1',
      role: SalonStaffRole.master,
      masterType: MasterType.salonOwner,
      firstName: 'Оксана',
      lastName: 'Швець',
    );
    const Key railKey = Key('staff-profile-portfolio');

    void allowMedia() {
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
    }

    Future<(FakeMediaUploadRepository, FakeSalonRepository)> pumpRail(
      WidgetTester tester,
      SalonStaffMember member, {
      List<PortfolioPhoto> portfolio = photos,
      User? user,
    }) async {
      allowMedia();
      final FakeMediaUploadRepository media = FakeMediaUploadRepository(
        masterPortfolio: portfolio,
      );
      final FakeSalonRepository salons = FakeSalonRepository(
        salon: const Salon(id: 'isolation-salon', name: 'Салон'),
      );
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pumpRouted(
        tester,
        _kMasterId,
        (ref) async => (member, const <MasterService>[]),
        user: user,
        extraOverrides: <Object>[
          mediaUploadRepositoryProvider.overrideWithValue(media),
          salonRepositoryProvider.overrideWithValue(salons),
        ],
      );
      // Phase 696 — the rail lives in the «Портфоліо» tab (masters only).
      if (member.role == SalonStaffRole.master) {
        expect(media.masterPortfolioReads, isEmpty, reason: 'tab not opened');
        final Finder tab = find.byKey(
          Key('salon-staff-profile-tab-${MasterProfileTab.portfolio.index}'),
        );
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
      }
      return (media, salons);
    }

    void expectReadOnlyRail(FakeMediaUploadRepository media) {
      expect(find.byKey(railKey), findsOneWidget);
      for (final PortfolioPhoto p in photos) {
        expect(find.byKey(Key('portfolio-photo-${p.id}')), findsOneWidget);
      }
      expect(find.byKey(const Key('portfolio-add-tile')), findsNothing);
      expect(find.byType(PortfolioAddTile), findsNothing);
    }

    testWidgets('salon master (viewed by the owner): the rail shows the '
        'master\'s photos, ONE master portfolio read, no salon read, no '
        'add tile', (tester) async {
      final (media, salons) = await pumpRail(
        tester,
        salonMasterRow,
        user: _kOwner,
      );

      expect(media.masterPortfolioReads, <String>['master-row-1']);
      expect(salons.salonPortfolioReads, isEmpty);
      expectReadOnlyRail(media);
    });

    testWidgets('salon master (viewed by the admin): same read-only rail', (
      tester,
    ) async {
      final (media, _) = await pumpRail(
        tester,
        salonMasterRow,
        user: _kAdminViewer,
      );

      expect(media.masterPortfolioReads, <String>['master-row-1']);
      expectReadOnlyRail(media);
    });

    testWidgets('the admin opening the OWNER\'s row sees the owner\'s '
        'portfolio read-only', (tester) async {
      final (media, salons) = await pumpRail(
        tester,
        ownerRow,
        user: _kAdminViewer,
      );

      expect(media.masterPortfolioReads, <String>['master-row-owner-1']);
      expect(salons.salonPortfolioReads, isEmpty);
      expectReadOnlyRail(media);
    });

    testWidgets('no delete affordance on any photo, with or without a '
        'long-press', (tester) async {
      await pumpRail(tester, salonMasterRow, user: _kOwner);
      for (final PortfolioPhoto p in photos) {
        expect(find.byKey(Key('portfolio-photo-delete-${p.id}')), findsNothing);
      }
      await tester.longPress(find.byKey(const Key('portfolio-photo-a')));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byKey(const Key('portfolio-photo-delete-a')), findsNothing);
    });

    testWidgets('tapping a photo opens the full-screen viewer', (tester) async {
      await pumpRail(tester, salonMasterRow, user: _kOwner);
      await tester.tap(find.byKey(const Key('portfolio-photo-b')));
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
    });

    testWidgets('empty portfolio → the «not added yet» line, no rail', (
      tester,
    ) async {
      await pumpRail(
        tester,
        salonMasterRow,
        portfolio: const <PortfolioPhoto>[],
        user: _kOwner,
      );

      expect(find.byKey(railKey), findsNothing);
      expect(find.byType(PortfolioRail), findsNothing);
      expect(
        find.byKey(const Key('portfolio-rail-empty-public')),
        findsOneWidget,
      );
    });

    testWidgets('a master row without a masterId → no rail and NO request '
        '(Phase 318 anomaly)', (tester) async {
      final (media, salons) = await pumpRail(
        tester,
        const SalonStaffMember(
          userId: _kMasterId,
          role: SalonStaffRole.master,
          masterType: MasterType.salonMaster,
          firstName: 'Ганна',
          lastName: 'Петренко',
        ),
        user: _kOwner,
      );

      expect(media.masterPortfolioReads, isEmpty);
      expect(salons.salonPortfolioReads, isEmpty);
      expect(find.byType(PortfolioRail), findsNothing);
      expect(
        find.byKey(const Key('portfolio-rail-empty-public')),
        findsOneWidget,
      );
    });

    testWidgets('an admin row → no rail, no portfolio request at all', (
      tester,
    ) async {
      final (media, salons) = await pumpRail(
        tester,
        _adminMember,
        user: _kOwner,
      );

      expect(media.masterPortfolioReads, isEmpty);
      expect(salons.salonPortfolioReads, isEmpty);
      expect(find.byType(PortfolioRail), findsNothing);
    });

    testWidgets('the full-bleed rail spans the screen while the bio keeps '
        'the page gutter', (tester) async {
      await pumpRail(tester, salonMasterRow, user: _kOwner);

      final Rect screen = tester.getRect(find.byType(Scaffold).first);
      final Rect rail = tester.getRect(find.byKey(railKey));
      expect(rail.left, screen.left);
      expect(rail.right, screen.right);
      final Finder about = find.byKey(
        Key('salon-staff-profile-tab-${MasterProfileTab.about.index}'),
      );
      await tester.ensureVisible(about);
      await tester.tap(about);
      await tester.pumpAndSettle();
      final Rect bio = tester.getRect(
        find.byKey(const Key('salon-staff-profile-bio')),
      );
      expect(bio.left, screen.left + VelvetSpacing.lg);
    });
  });

  group('phase 684 — back on the staff profile', () {
    const Key backKey = Key('salon-staff-profile-back');
    final String location = RouteNames.salonManageStaffMember(
      _kSalonId,
      _kMasterId,
    );
    final String manage = RouteNames.salonManage(_kSalonId);

    Future<GoRouter> pumpPage(WidgetTester tester, {bool lone = true}) async {
      final GoRouter router = backRouter(
        location: location,
        path: '/salons/:salonId/manage/staff/:memberId',
        lone: lone,
        fallbacks: const <String>['/salons/:salonId/manage'],
        builder: (context, state) => SalonStaffProfileScreen(
          salonId: state.pathParameters['salonId']!,
          memberId: state.pathParameters['memberId']!,
        ),
      );
      await tester.pumpWithRouter(
        router,
        push: lone ? null : location,
        overrides: _overrides(
          _kMasterId,
          (ref) => (_masterMember, _masterServices),
        ),
      );
      return router;
    }

    testWidgets('P1 lone: tap opens salon management', (tester) async {
      final GoRouter router = await pumpPage(tester);
      await tester.tap(find.byKey(backKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(locationOf(router), manage);
    });

    testWidgets('P2 lone: system back opens salon management', (tester) async {
      final GoRouter router = await pumpPage(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(locationOf(router), manage);
    });

    testWidgets('P3 pushed: tap pops', (tester) async {
      final GoRouter router = await pumpPage(tester, lone: false);
      await tester.tap(find.byKey(backKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(locationOf(router), kBackStub);
    });
  });
}

// ---------------------------------------------------------------------------
// Phase 318 — lightweight route-destination markers for the services row's
// nav tests. Deliberately NOT the real `ServicesListScreen`: that widget
// requires the full phase-317 `ShellRoute` (a dedicated `ProviderScope`
// overriding `serviceTargetProvider`, seven `dependencies:`-scoped
// providers) to render without throwing — heavy machinery already exhaustively
// covered at the ROUTER tier (`test/routing/salon_manage_staff_services_route_
// test.dart`) and at the E2E tier (`integration_test/salon_owner_set_master_
// services_flow_test.dart`). This screen's OWN job is narrower: prove the row
// pushes the right ROUTE with the right PATH PARAMS, which a distinctly-typed
// marker widget pins exactly as well as the real screen would, at a fraction
// of the setup cost.
// ---------------------------------------------------------------------------

class _ServicesRouteMarker extends StatelessWidget {
  const _ServicesRouteMarker({required this.salonId, required this.memberId});

  final String salonId;
  final String memberId;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A second, DISTINCTLY-TYPED marker for the schedule leaf — only reachable
/// when mutation 1 (the row's `onTap` retargeted at the schedule route) is
/// live, so the nav test's failure reads as "wrong PAGE TYPE", not an
/// unmatched-route crash.
class _ScheduleRouteMarkerStub extends StatelessWidget {
  const _ScheduleRouteMarkerStub();

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// ---------------------------------------------------------------------------
// Phase 312 — weeklyScheduleProvider fakes for the schedule-row group above.
// ---------------------------------------------------------------------------

class _FixedWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      _weekdayTemplate;
}

class _EmptyWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      const <WeeklySchedule>[];
}

class _ErrorWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      throw const ServerFailure(statusCode: 500);
}

class _LoadingWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) =>
      Completer<List<WeeklySchedule>>().future;
}

/// Settles to [_weekdayTemplate], then exposes [forceError] to drive a REAL
/// post-settle state transition — same pattern
/// `schedule_capability_test.dart`'s `_TransitionableAuthNotifier` uses: the
/// framework's own `asyncTransition` applies `copyWithPrevious`, carrying the
/// settled value forward onto the resulting `AsyncError` — never hand-roll
/// the shape.
class _TransitionableWeekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      _weekdayTemplate;

  void forceError(Object error) {
    state = AsyncError<List<WeeklySchedule>>(error, StackTrace.current);
  }
}
