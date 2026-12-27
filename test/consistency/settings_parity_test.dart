// M685 — settings parity across roles (the drift guard).
//
// 1. Each personal «Налаштування» hub, built by the REAL route, lists the
//    AUTH-130 rows in order.
// 2. The «Акаунт» page lists rows 13–18 of the phase table per role and path,
//    so every role negative is an exact-list assert.

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/booking_links/data/booking_links_repository.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/settings/presentation/settings_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/authed_router_harness.dart';
import '../helpers/fakes/fake_auth_repository.dart';
import '../helpers/fakes/fake_secure_storage.dart';
import '../helpers/pump_app.dart';

class _MockLinksRepo extends Mock implements BookingLinksRepository {}

class _Salons extends MySalons {
  _Salons(this.salons);

  final List<Salon> salons;

  @override
  Future<List<Salon>> build() async => salons;
}

/// Sharing ON with a link for EVERY role, so a hidden «Посилання для запису»
/// row is the hub's configuration and not the kill-switch.
_MockLinksRepo _linksOn() {
  final _MockLinksRepo repo = _MockLinksRepo();
  when(repo.getMine).thenAnswer(
    (_) async => const BookingLinks(
      shareEnabled: true,
      links: <BookingLink>[
        BookingLink(
          kind: BookingLinkKind.master,
          slug: 'm',
          url: 'https://beautica.app/book/m',
          displayName: 'M',
          bookable: true,
        ),
        BookingLink(
          kind: BookingLinkKind.salon,
          slug: 's',
          url: 'https://beautica.app/book/s/s',
          displayName: 'S',
          salonId: 'salon-1',
          bookable: true,
        ),
      ],
    ),
  );
  return repo;
}

/// The keys of [candidates] present on screen, top to bottom.
List<String> _rendered(WidgetTester tester, List<String> candidates) {
  final List<String> present = <String>[
    for (final String k in candidates)
      if (find.byKey(Key(k)).evaluate().isNotEmpty) k,
  ];
  present.sort(
    (String a, String b) => tester
        .getTopLeft(find.byKey(Key(a)))
        .dy
        .compareTo(tester.getTopLeft(find.byKey(Key(b))).dy),
  );
  return present;
}

void _tallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

const List<String> _hubCandidates = <String>[
  'row-personal',
  'row-location',
  'row-booking-links',
  'row-account',
  'row-help',
  'row-logout',
  'row-contacts',
  'row-blocked-clients',
  'row-delete-account',
];

const List<String> _accountCandidates = <String>[
  'row-language',
  'row-notifications',
  'row-crash-reports',
  'row-sign-in-security',
  'row-blocked-clients',
  'account-legal-section',
  'row-privacy-policy',
  'row-terms-of-use',
  'row-delete-salon',
  'row-delete-account',
];

List<String> _accountRows({
  bool blocked = false,
  bool deleteSalon = false,
  bool deleteAccount = true,
}) => <String>[
  // No 'row-language': hidden, but still a candidate so a reappearance fails.
  'row-notifications',
  'row-crash-reports',
  'row-sign-in-security',
  if (blocked) 'row-blocked-clients',
  'account-legal-section',
  'row-privacy-policy',
  'row-terms-of-use',
  if (deleteSalon) 'row-delete-salon',
  if (deleteAccount) 'row-delete-account',
];

void main() {
  group('personal «Налаштування» hubs (AUTH-130 rows, in order)', () {
    setUp(
      () => AppStartTime.setStartForTest(
        DateTime.now().subtract(const Duration(seconds: 5)),
      ),
    );
    tearDown(AppStartTime.resetForTest);

    const List<String> plain = <String>[
      'row-personal',
      'row-account',
      'row-help',
      'row-logout',
    ];

    for (final (UserRole role, String route, List<String> rows)
        in <(UserRole, String, List<String>)>[
          (
            UserRole.client,
            RouteNames.clientMenu,
            <String>[
              'row-personal',
              'row-location',
              'row-account',
              'row-help',
              'row-logout',
            ],
          ),
          (
            UserRole.independentMaster,
            RouteNames.masterMenu,
            <String>[
              'row-personal',
              'row-location',
              'row-booking-links',
              'row-account',
              'row-help',
              'row-logout',
            ],
          ),
          (UserRole.salonMaster, RouteNames.salonMasterSettings, plain),
          (UserRole.salonAdmin, RouteNames.adminSettings, plain),
          (UserRole.salonOwner, RouteNames.ownerSettings, plain),
        ]) {
      testWidgets(role.name, (tester) async {
        _tallView(tester);
        final GoRouter router = await pumpAuthedRouter(
          tester,
          SettableAuthNotifier(harnessUser(role: role, salonId: 'salon-1')),
          overrides: <Object>[
            bookingLinksRepositoryProvider.overrideWithValue(_linksOn()),
          ],
        );
        router.go(route);
        await settleRouter(tester);

        expect(_rendered(tester, _hubCandidates), rows);
        // Unmount and let the booking-links cache TTL run out.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(bookingLinksCacheTtl + const Duration(seconds: 1));
      });
    }
  });

  group('«Акаунт» rows per role and path', () {
    Future<void> pumpAccount(
      WidgetTester tester,
      UserRole role, {
      bool salonPath = false,
      List<Salon> salons = const <Salon>[Salon(id: 'salon-1', name: 'S')],
    }) async {
      _tallView(tester);
      await tester.pumpApp(
        SettingsScreen(
          salonId: salonPath ? 'salon-1' : null,
          showDeleteSalon: salonPath && role == UserRole.salonOwner,
        ),
        overrides: <Object>[
          authProvider.overrideWith(
            () => SettableAuthNotifier(harnessUser(role: role)),
          ),
          authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
          secureStorageProvider.overrideWith((_) => FakeSecureStorage()),
          mySalonsProvider.overrideWith(() => _Salons(salons)),
        ],
      );
      await tester.pumpAndSettle();
    }

    final List<(String, UserRole, bool, List<Salon>?, List<String>)> cases =
        <(String, UserRole, bool, List<Salon>?, List<String>)>[
          ('CLIENT', UserRole.client, false, null, _accountRows()),
          (
            'INDEPENDENT_MASTER',
            UserRole.independentMaster,
            false,
            null,
            _accountRows(blocked: true),
          ),
          ('SALON_MASTER', UserRole.salonMaster, false, null, _accountRows()),
          (
            'SALON_ADMIN personal',
            UserRole.salonAdmin,
            false,
            null,
            _accountRows(blocked: true),
          ),
          (
            'SALON_ADMIN salon path',
            UserRole.salonAdmin,
            true,
            null,
            _accountRows(blocked: true),
          ),
          (
            'SALON_OWNER with a salon, personal',
            UserRole.salonOwner,
            false,
            null,
            _accountRows(blocked: true, deleteAccount: false),
          ),
          (
            'SALON_OWNER with a salon, salon path',
            UserRole.salonOwner,
            true,
            null,
            _accountRows(
              blocked: true,
              deleteSalon: true,
              deleteAccount: false,
            ),
          ),
          (
            'SALON_OWNER without a salon',
            UserRole.salonOwner,
            false,
            const <Salon>[],
            _accountRows(blocked: true),
          ),
        ];

    for (final (name, role, salonPath, salons, rows) in cases) {
      testWidgets(name, (tester) async {
        await pumpAccount(
          tester,
          role,
          salonPath: salonPath,
          salons: salons ?? const <Salon>[Salon(id: 'salon-1', name: 'S')],
        );
        expect(_rendered(tester, _accountCandidates), rows);
        expect(
          find.text(lookupAppLocalizations(const Locale('uk')).accountTitle),
          findsOneWidget,
        );
      });
    }
  });
}
