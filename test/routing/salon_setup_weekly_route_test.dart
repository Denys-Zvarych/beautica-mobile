// Phase 669 (D8) QA — the REAL `/salons/:salonId/manage/staff/:memberId/weekly`
// route hands the editor `lead` + `fromSetup` ONLY when the URL carries
// `?from=setup` (`app_router.dart`, the `WeeklyTemplateEditorScreen` builder).
//
// WHY A ROUTER-LEVEL TEST: `weekly_template_editor_screen_test.dart` pumps the
// editor under its OWN private GoRouter with `lead: null` — it pins the
// widget, never the production builder line. Hard-wiring `lead:` / `fromSetup:`
// to always-on in `app_router.dart` left every editor-level test green.
//
// The router is the REAL `appRouterProvider`; the lead line is observed by its
// key, the l10n text is compared against the generated string (never a literal).

import 'dart:async';

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_setup_hints_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/master_nav_setup_hints_provider.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_capability.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_template_editor_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_media_upload_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/test_container.dart';

const String _kSalonId = 'salon-weekly-1';
const String _kMemberId = 'member-weekly-1';
const ScheduleScope _scope = ScheduleScope.salonMaster(
  salonId: _kSalonId,
  masterId: 'master-row-weekly-1',
);
const Key _leadKey = Key('schedule-owner-lead');

const User _owner = User(
  id: 'owner-weekly',
  email: 'owner@example.com',
  role: UserRole.salonOwner,
  firstName: 'Owner',
  lastName: 'User',
);

class _OwnerAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      const AuthSession.authenticated(user: _owner, accessToken: 'token');
}

class _OwnedSalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    Salon(id: _kSalonId, name: 'Weekly Salon'),
  ];
}

class _SettledProfile extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async => (
    const Salon(id: _kSalonId, name: 'Weekly Salon'),
    const <SalonStaffMember>[],
  );
}

/// One persisted Mon–Fri template, so the editor opens with a day to toggle and
/// Save enabled; a save only records (the route test cares about the POP).
class _OneTemplateWeekly extends WeeklyScheduleNotifier {
  static int saves = 0;

  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      <WeeklySchedule>[
        WeeklySchedule(
          id: 'sched-1',
          validFrom: DateTime(2026, 6, 9),
          validTo: null,
          days: <TemplateDay>[
            for (int dow = 1; dow <= 7; dow++)
              TemplateDay(
                dayOfWeek: dow,
                label: 'd$dow',
                intervals: dow <= 5
                    ? <WorkInterval>[
                        WorkInterval(
                          start: const TimeOfDay(hour: 9, minute: 0),
                          end: const TimeOfDay(hour: 18, minute: 0),
                        ),
                      ]
                    : const <WorkInterval>[],
              ),
          ],
        ),
      ];

  @override
  Future<void> save(WeeklySchedule schedule, {String? scheduleId}) async {
    saves++;
    state = AsyncData<List<WeeklySchedule>>(<WeeklySchedule>[schedule]);
  }
}

class _NoEffective extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => const <EffectiveDay>[];
}

Future<GoRouter> _pumpRouter(WidgetTester tester) async {
  final ProviderContainer container = makeTestContainer(
    retry: (_, _) => null,
    overrides: [
      masterNavSetupHintsProvider.overrideWithValue(BookingLinkSetupHints.none),
      portfolioProvider.overrideWith2((_) => FixedPortfolioNotifier()),
      authProvider.overrideWith(_OwnerAuth.new),
      authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
      mySalonsProvider.overrideWith(_OwnedSalons.new),
      salonManagementProfileProvider(
        _kSalonId,
      ).overrideWith(_SettledProfile.new),
      // The owner's own row is editable (the real capability needs the roster).
      scheduleEditableProvider.overrideWith((ref, scope) => true),
      weeklyScheduleProvider.overrideWith2((_) => _OneTemplateWeekly()),
      effectiveScheduleProvider.overrideWith2((_) => _NoEffective()),
    ],
  );
  final GoRouter router = container.read(appRouterProvider);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk', 'UA'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  setUp(
    () => AppStartTime.setStartForTest(
      DateTime.now().subtract(const Duration(seconds: 5)),
    ),
  );
  tearDown(AppStartTime.resetForTest);

  final String weekly = RouteNames.salonManageStaffScheduleWeekly(
    _kSalonId,
    _kMemberId,
  );

  testWidgets('route WITH ?from=setup hands the editor the setup-hub lead '
      '(positive control — proves the lead key can render here)', (
    tester,
  ) async {
    final GoRouter router = await _pumpRouter(tester);
    unawaited(router.push<void>(RouteNames.fromSetup(weekly), extra: _scope));
    await tester.pumpAndSettle();

    expect(find.byType(WeeklyTemplateEditorScreen), findsOneWidget);
    final Finder lead = find.byKey(_leadKey);
    expect(lead, findsOneWidget);
    expect(
      tester.widget<Text>(lead).data,
      lookupAppLocalizations(const Locale('uk')).salonSetupHubScheduleLead,
    );
  });

  testWidgets('route WITHOUT ?from=setup renders no lead line', (tester) async {
    final GoRouter router = await _pumpRouter(tester);
    unawaited(router.push<void>(weekly, extra: _scope));
    await tester.pumpAndSettle();

    expect(find.byType(WeeklyTemplateEditorScreen), findsOneWidget);
    expect(find.byKey(_leadKey), findsNothing);
  });

  /// Opens the real weekly route on top of the home route, toggles a day, taps
  /// Save, and returns what the push future completed with.
  Future<Object?> saveAndAwaitPopResult(
    WidgetTester tester,
    String location,
  ) async {
    _OneTemplateWeekly.saves = 0;
    final GoRouter router = await _pumpRouter(tester);
    Object? result = 'not-popped';
    unawaited(
      router.push<bool>(location, extra: _scope).then((bool? v) => result = v),
    );
    await tester.pumpAndSettle();
    expect(find.byType(WeeklyTemplateEditorScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('weekly-toggle-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn-save-weekly-template')));
    await tester.pumpAndSettle();
    expect(_OneTemplateWeekly.saves, 1, reason: 'the save must have run');
    expect(find.byType(WeeklyTemplateEditorScreen), findsNothing);
    return result;
  }

  testWidgets(
    'route WITHOUT ?from=setup: a successful Save does NOT pop `true` '
    'to the caller (fromSetup is wired off the URL, not hard-wired)',
    (tester) async {
      final Object? result = await saveAndAwaitPopResult(tester, weekly);
      expect(result, isNot(true));
    },
  );

  testWidgets('route WITH ?from=setup: a successful Save pops `true` to the '
      'setup caller (positive control)', (tester) async {
    final Object? result = await saveAndAwaitPopResult(
      tester,
      RouteNames.fromSetup(weekly),
    );
    expect(result, isTrue);
  });
}
