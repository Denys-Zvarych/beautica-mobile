// M684 — every router-wired lone page: back (arrow and system back) lands on
// the page's fallback, on the REAL router. A lone page is reached with `go`.
//
// Falsified: FC2 (`/salon/bookings/:id` builder passing `salonMasterBookings`)
// turns the «salon detail with extra» row red.

import 'package:beautica_mobile/core/app_start_time.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_bookings_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/salon_create_booking_screen.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/authed_router_harness.dart';

const String _s = 'salon-1';

class _MySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    Salon(id: _s, name: 'Test Salon'),
  ];
}

/// [key] `null` = system back only.
typedef _Row = ({
  String name,
  UserRole role,
  String from,
  Object? extra,
  String? key,
  String to,
});

final String _shellBookings = RouteNames.salonShell(_s, openBookings: true);
final String _shell = RouteNames.salonShell(_s);
final String _salonClients = RouteNames.salonClients(_s);

_Row _r(
  String name,
  UserRole role,
  String from,
  String to, {
  String? key,
  Object? extra,
}) => (name: name, role: role, from: from, extra: extra, key: key, to: to);

List<_Row> _clientRows(
  String label,
  UserRole role,
  String base, {
  required String cardFallback,
  bool notes = true,
}) => <_Row>[
  _r(
    '$label card user',
    role,
    RouteNames.clientCardUser(base, 'u1'),
    cardFallback,
    key: 'btn-back-client-card',
  ),
  _r(
    '$label card guest',
    role,
    RouteNames.clientCardGuest(base, 'b1'),
    cardFallback,
    key: 'btn-back-client-card',
  ),
  _r(
    '$label rating user',
    role,
    RouteNames.clientRatingUser(base, 'u1'),
    RouteNames.clientCardUser(base, 'u1'),
    key: 'btn-back-client-rating',
  ),
  _r(
    '$label rating guest',
    role,
    RouteNames.clientRatingGuest(base, 'b1'),
    RouteNames.clientCardGuest(base, 'b1'),
    key: 'btn-back-client-rating',
  ),
  if (notes) ...<_Row>[
    _r(
      '$label notes user',
      role,
      '${RouteNames.clientCardUser(base, 'u1')}/notes',
      RouteNames.clientCardUser(base, 'u1'),
      key: 'client-notes-back',
    ),
    _r(
      '$label notes guest',
      role,
      '${RouteNames.clientCardGuest(base, 'b1')}/notes',
      RouteNames.clientCardGuest(base, 'b1'),
      key: 'client-notes-back',
    ),
  ],
];

final List<_Row> _rows = <_Row>[
  // ── salon owner ─────────────────────────────────────────────────────────
  ..._clientRows(
    'salon',
    UserRole.salonOwner,
    _salonClients,
    cardFallback: _shell,
  ),
  _r(
    'salon detail with extra',
    UserRole.salonOwner,
    RouteNames.salonStaffBookingDetail('b1'),
    _shellBookings,
    key: 'booking-detail-back',
    extra: _s,
  ),
  _r(
    'salon archive',
    UserRole.salonOwner,
    RouteNames.salonStaffBookingsArchive,
    _shellBookings,
    key: 'master-archive-back',
    extra: _s,
  ),
  _r(
    'salon new booking (C19)',
    UserRole.salonOwner,
    RouteNames.salonStaffBookingNew,
    _shellBookings,
    key: 'salon-create-booking-back',
    extra: _s,
  ),
  _r(
    'salon staff service edit',
    UserRole.salonOwner,
    RouteNames.salonManageStaffServiceEdit(_s, 'm1', 's1'),
    RouteNames.salonManageStaffServices(_s, 'm1'),
  ),
  _r(
    'owner-master archive (in shell)',
    UserRole.salonOwner,
    RouteNames.ownerMasterBookingsArchive,
    RouteNames.ownerMasterProfile,
  ),
  _r(
    'owner-master service edit (in shell)',
    UserRole.salonOwner,
    '${RouteNames.ownerMasterServices}/s1/edit',
    RouteNames.ownerMasterProfile,
  ),
  for (final String leaf in <String>[
    'profile-edit',
    'address-edit',
    'contacts-edit',
  ])
    _r(
      'salon $leaf (C20-C22)',
      UserRole.salonOwner,
      '${RouteNames.salonManageSettings(_s)}/$leaf',
      RouteNames.salonManageSettings(_s),
    ),
  _r(
    'register salon (C23)',
    UserRole.salonOwner,
    RouteNames.registerSalon,
    RouteNames.mySalons,
  ),
  _r(
    'invite staff (C24)',
    UserRole.salonOwner,
    RouteNames.salonInviteStaff(_s),
    RouteNames.salonManage(_s),
  ),
  // ── salon admin ─────────────────────────────────────────────────────────
  _r(
    'admin own profile (C28)',
    UserRole.salonAdmin,
    RouteNames.adminOwnProfile,
    _shell,
  ),
  // ── independent master ──────────────────────────────────────────────────
  ..._clientRows(
    'master',
    UserRole.independentMaster,
    RouteNames.masterClients,
    cardFallback: RouteNames.masterClients,
  ),
  _r(
    'independent service edit',
    UserRole.independentMaster,
    RouteNames.serviceEdit('s1'),
    RouteNames.services,
  ),
  _r(
    'master archive (nested)',
    UserRole.independentMaster,
    '${RouteNames.masterBookings}/archive',
    RouteNames.masterBookings,
    key: 'master-archive-back',
  ),
  // ── salon master ────────────────────────────────────────────────────────
  ..._clientRows(
    'staff',
    UserRole.salonMaster,
    RouteNames.salonMasterClients,
    cardFallback: RouteNames.salonMasterClients,
    notes: false,
  ),
  _r(
    'staff detail',
    UserRole.salonMaster,
    RouteNames.salonMasterBookingDetail('b1'),
    RouteNames.salonMasterBookings,
    key: 'booking-detail-back',
  ),
  _r(
    'staff archive',
    UserRole.salonMaster,
    RouteNames.salonMasterBookingsArchive,
    RouteNames.salonMasterBookings,
    key: 'master-archive-back',
  ),
  // ── client ──────────────────────────────────────────────────────────────
  _r(
    'public salon (C1)',
    UserRole.client,
    RouteNames.salonPublicProfile(_s),
    RouteNames.clientHome,
    key: 'salon-profile-back',
  ),
  _r(
    'public master (C5)',
    UserRole.client,
    RouteNames.masterPublicProfile('m1'),
    RouteNames.clientHome,
    key: 'public-master-back',
  ),
  _r(
    'public master reviews (C6)',
    UserRole.client,
    '${RouteNames.masterPublicProfile('m1')}/reviews',
    RouteNames.masterPublicProfile('m1'),
    key: 'public-master-reviews-back',
  ),
  _r(
    'my rating (C4)',
    UserRole.client,
    RouteNames.myRating,
    RouteNames.clientHome,
    key: 'my_rating_back_button',
  ),
  _r(
    'master booking entry (C29)',
    UserRole.client,
    RouteNames.bookingNew,
    RouteNames.clientHome,
    key: 'service-selector-back',
    extra: 'm1',
  ),
  _r(
    'salon booking services (C15)',
    UserRole.client,
    RouteNames.salonBookingServices,
    RouteNames.clientHome,
    key: 'salon-service-selection-back',
    extra: _s,
  ),
];

/// The member `m1` of the salon-staff services shell: without a resolved
/// roster that shell mounts no child navigator.
class _Roster extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async => (
    const Salon(id: _s, name: 'Test Salon'),
    <SalonStaffMember>[
      const SalonStaffMember(
        userId: 'm1',
        masterId: 'mr-1',
        role: SalonStaffRole.master,
        masterType: MasterType.salonMaster,
        firstName: 'Master',
        lastName: 'One',
      ),
    ],
  );
}

class _OwnerMasterProfile extends MasterProfile {
  @override
  Future<Master> build() async => const Master(
    id: 'mr-own',
    firstName: 'Owner',
    lastName: 'One',
    reviewCount: 0,
    type: MasterType.salonOwner,
    salonId: _s,
  );
}

Future<GoRouter> _pump(WidgetTester tester, SettableAuthNotifier auth) =>
    pumpAuthedRouter(
      tester,
      auth,
      overrides: <Object>[
        mySalonsProvider.overrideWith(_MySalons.new),
        salonManagementProfileProvider.overrideWith2((_) => _Roster()),
        masterProfileProvider.overrideWith(_OwnerMasterProfile.new),
      ],
    );

SettableAuthNotifier _auth(UserRole role, {bool mustAddPhone = false}) =>
    SettableAuthNotifier(
      harnessUser(role: role, salonId: _s, mustAddPhone: mustAddPhone),
    );

String _location(GoRouter router) => router.state.uri.toString();

/// Unmounts the app and lets the `onCancel` cache timers fire.
Future<void> _drain(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  // fixed-wait-ok: fires the providers' keepAlive window, nothing to await.
  await tester.pump(const Duration(minutes: 40));
}

Future<void> _open(
  WidgetTester tester,
  GoRouter router,
  String location, {
  Object? extra,
  bool lone = true,
}) async {
  router.go(location, extra: extra);
  await settleRouter(tester);
  expect(_location(router), location, reason: 'the page must be reachable');
  expect(router.canPop(), !lone, reason: 'lone vs nested');
}

Future<void> _back(WidgetTester tester, String? key) async {
  if (key == null) {
    await tester.binding.handlePopRoute();
  } else {
    await tester.tap(find.byKey(Key(key)).first);
  }
  await settleRouter(tester);
}

void main() {
  setUp(
    () => AppStartTime.setStartForTest(
      DateTime.now().subtract(const Duration(seconds: 5)),
    ),
  );
  tearDown(AppStartTime.resetForTest);

  for (final _Row row in _rows) {
    for (final String? key in <String?>[if (row.key != null) row.key, null]) {
      testWidgets('${row.name}: ${key == null ? 'system back' : 'tap back'}', (
        tester,
      ) async {
        final GoRouter router = await _pump(tester, _auth(row.role));
        await _open(
          tester,
          router,
          row.from,
          extra: row.extra,
          lone: !row.name.contains('(nested)'),
        );
        await _back(tester, key);
        expect(_location(router), row.to);
        if (row.to == _shellBookings) {
          expect(find.byType(SalonBookingsScreen), findsOneWidget);
          expect(find.byType(SalonCreateBookingScreen), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await _drain(tester);
      });
    }
  }

  testWidgets('salon detail without extra: the salon home resolver', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester, _auth(UserRole.salonOwner));
    await _open(tester, router, RouteNames.salonStaffBookingDetail('b1'));
    await _back(tester, 'booking-detail-back');
    // `salonHome` forwards to the salon shell.
    expect(_location(router), _shell);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('client booking detail is nested: back pops to the list', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester, _auth(UserRole.client));
    router.go(RouteNames.bookingDetail('b1'));
    await settleRouter(tester);
    await _back(tester, 'booking-detail-back');
    expect(_location(router), RouteNames.clientBookings);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  // ── C27 ────────────────────────────────────────────────────────────────
  testWidgets('invalid id, signed in: system back → role home', (tester) async {
    final GoRouter router = await _pump(tester, _auth(UserRole.client));
    router.go('/salons/..%2Fx');
    await settleRouter(tester);
    expect(find.byKey(const Key('path_id_invalid_error')), findsOneWidget);
    await _back(tester, null);
    expect(_location(router), RouteNames.clientHome);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('invalid id, signed out: system back → sign-in', (tester) async {
    final SettableAuthNotifier auth = _auth(UserRole.client);
    final GoRouter router = await _pump(tester, auth);
    router.go('/masters/..%2Fx');
    await settleRouter(tester);
    expect(find.byKey(const Key('path_id_invalid_error')), findsOneWidget);
    // No pump between sign-out and back: the lone page is still mounted.
    auth.signOut();
    expect(
      await tester.binding.handlePopRoute(),
      isTrue,
      reason: 'the page scope, not the OS, must take system back',
    );
    await settleRouter(tester);
    expect(router.state.matchedLocation, RouteNames.login);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  // ── negative rows (R17) ────────────────────────────────────────────────
  testWidgets('N1 wrong role on a lone location is bounced by its guard', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester, _auth(UserRole.client));
    router.go(RouteNames.salonStaffBookingsArchive, extra: _s);
    await settleRouter(tester);
    expect(_location(router), RouteNames.clientHome);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('N2 session ends on a lone card: ends on /login', (tester) async {
    final SettableAuthNotifier auth = _auth(UserRole.salonOwner);
    final GoRouter router = await _pump(tester, auth);
    await _open(tester, router, RouteNames.clientCardUser(_salonClients, 'u1'));
    final Finder back = find.byKey(const Key('btn-back-client-card'));
    expect(back, findsOneWidget);
    auth.signOut();
    await tester.tap(back);
    await settleRouter(tester);
    expect(router.state.matchedLocation, RouteNames.login);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('N3 mustAddPhone still wins over the fallback', (tester) async {
    final SettableAuthNotifier auth = _auth(UserRole.salonOwner);
    final GoRouter router = await _pump(tester, auth);
    await _open(tester, router, RouteNames.clientCardUser(_salonClients, 'u1'));
    final Finder back = find.byKey(const Key('btn-back-client-card'));
    expect(back, findsOneWidget);
    auth.emit(
      harnessUser(role: UserRole.salonOwner, salonId: _s, mustAddPhone: true),
    );
    await tester.tap(back);
    await settleRouter(tester);
    expect(router.state.matchedLocation, RouteNames.addPhone);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('N4 an injected ?back=/?return= has no effect', (tester) async {
    final GoRouter router = await _pump(tester, _auth(UserRole.salonOwner));
    final String rating = RouteNames.clientRatingUser(_salonClients, 'u1');
    await _open(tester, router, '$rating?back=/salons/mine&return=/x');
    await _back(tester, 'btn-back-client-rating');
    expect(_location(router), RouteNames.clientCardUser(_salonClients, 'u1'));
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });

  testWidgets('PX4 an owner-master tab pushed from a stub returns to it', (
    tester,
  ) async {
    final GoRouter router = await _pump(tester, _auth(UserRole.salonOwner));
    await _open(tester, router, RouteNames.mySalons);
    router.push<void>(RouteNames.ownerMasterServices).ignore();
    await settleRouter(tester);
    await _back(tester, 'services-list-back');
    expect(router.canPop(), isFalse);
    expect(_location(router), RouteNames.mySalons);
    expect(tester.takeException(), isNull);
    await _drain(tester);
  });
}
