// Phase 752 — E2E: the floating bottom bar, per role, through the REAL router
// and the REAL tab taps: the pill's rect is identical on every pumped frame of
// every tab switch (first visits included, one of them with `/masters/me` held),
// the page stays tappable beside and below the pill, and the last item scrolls
// clear of the bar. A 48 dp system inset is simulated.
//
// NO PATROL FLOW: nothing here is native (no OS dialog, permission, deep link,
// notification or WebView); the inset is a MediaQuery value.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/services/presentation/services_list_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/clients_flow_support.dart';
import 'support/edge_to_edge_inset.dart';
import 'support/nav_bar_probe.dart';

const List<Key> _clientTabs = <Key>[
  Key('client-nav-tile-1'),
  Key('client-nav-search-center'),
  Key('client-nav-tile-3'),
  Key('client-nav-tile-4'),
  Key('client-nav-tile-0'),
];

/// Profile is the landing tab of a master role, so it closes the tour.
const List<Key> _masterTabs = <Key>[
  Key('master-nav-tile-0'),
  Key('master-nav-tile-1'),
  Key('master-nav-tile-2'),
  Key('master-nav-tile-3'),
  Key('master-nav-tile-4'),
];

const List<Key> _salonTabs = <Key>[
  Key('salon-nav-tile-1'),
  Key('salon-nav-tile-2'),
  Key('salon-nav-tile-3'),
  Key('salon-nav-tile-0'),
];

Future<GoRouter> _land(
  WidgetTester tester,
  FakeBackend fb,
  UserRole role,
) async {
  simulateBottomSystemInset(tester);
  final GoRouter router = await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, role);
  await AppHarness.settle(tester);
  return router;
}

/// Taps the tile, checks every frame of the switch, then drains it.
Future<void> _switch(WidgetTester tester, Key tile, Rect rest) async {
  await tester.tap(find.byKey(tile).hitTestable());
  await expectPillStill(tester, rest, what: '$tile');
  await AppHarness.settle(tester);
  expect(restingPill(tester), rest, reason: '$tile, settled');
}

/// Every tab, twice: first visits, then revisits.
Future<void> _tour(WidgetTester tester, List<Key> tabs, Rect rest) async {
  for (int round = 0; round < 2; round++) {
    for (final Key tile in tabs) {
      await _switch(tester, tile, rest);
    }
  }
}

/// What one tab's page can prove.
enum _Page {
  /// Scrolls behind the bar: tap-around and last-item-clear.
  scrolls,

  /// As [scrolls], but the left gutter is the board's fixed hour ruler, so
  /// the tap beside the pill goes to its right.
  board,

  /// Reaches the bar but has nothing to scroll: tap-around only.
  still,

  /// Nothing of the page runs behind the bar: not probed, reason at the call.
  skip,
}

/// Every tab in turn, each probed for what its page can prove.
Future<void> _probeTabs(
  WidgetTester tester,
  String role,
  Map<Key, _Page> tabs,
  Rect rest,
) async {
  final List<String> failures = <String>[];
  for (final MapEntry<Key, _Page> tab in tabs.entries) {
    await _switch(tester, tab.key, rest);
    final String what = '$role ${tab.key}';
    final bool board = tab.value == _Page.board;
    if (tab.value == _Page.skip) continue;
    try {
      expectPageTappableAroundPill(tester, what: what, besideRight: board);
      if (tab.value == _Page.still) continue;
      await expectLastItemClearOfBar(tester, what: what);
      if (tab.key == const Key('master-nav-tile-1')) {
        // The tab lands on the week grid; the day timeline is its own body.
        await tester.tap(find.byKey(const Key('week-view-day')).hitTestable());
        await AppHarness.settle(tester);
        expectPageTappableAroundPill(tester, what: '$what, day');
        await expectLastItemClearOfBar(tester, what: '$what, day');
      }
    } on TestFailure catch (e) {
      failures.add(
        "$what: ${(e.message ?? "").split("\n").where((String l) => l.trim().isNotEmpty).join(" ")}",
      );
    }
    await AppHarness.settle(tester);
  }
  expect(failures, isEmpty, reason: failures.join('\n'));
}

/// The own-row catalogue of the two salon-side master roles.
List<Map<String, dynamic>> _ownRowServices(String masterId) =>
    <Map<String, dynamic>>[
      for (int i = 0; i < 4; i++)
        <String, dynamic>{
          'id': 'own-assign-$i',
          'masterId': masterId,
          'isActive': true,
          'priceType': 'FIXED',
          'priceMin': 500,
          'priceMax': null,
          'priceDisplay': '500 ₴',
          'effectiveDurationMinutes': 60,
          'serviceDefinition': <String, dynamic>{
            'id': 'own-def-$i',
            'name': 'Послуга $i',
            'description': null,
            'category': 'NAILS',
            'baseDurationMinutes': 60,
            'bufferMinutesAfter': 0,
            'isActive': true,
            'priceType': 'FIXED',
            'priceMin': 500,
            'priceMax': null,
            'priceDisplay': '500 ₴',
          },
        },
    ];

/// Enough rows on every fake-backed list to reach under the bar.
void _seed(FakeBackend fb, {List<String>? salonIds}) {
  seedClientsRoster(fb);
  fb.wireClientList(salonIds: salonIds ?? <String>[kClientsSalonId]);
  fb.seedUniformWeeklyTemplate(start: '08:00', end: '21:00');
  fb.seedManyServices(12);
  fb.ownRowWeeklySchedule = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'own-weekly-1',
      'validFrom': '2026-01-01',
      'validTo': null,
      'days': <Map<String, dynamic>>[
        for (int day = 1; day <= 7; day++)
          <String, dynamic>{
            'dayOfWeek': day,
            'intervals': <Map<String, dynamic>>[
              <String, dynamic>{'startTime': '08:00', 'endTime': '21:00'},
            ],
          },
      ],
    },
  ];
  fb.favoriteMasterRows = <Map<String, dynamic>>[
    for (int i = 0; i < 8; i++)
      <String, dynamic>{
        'masterId': 'fav-master-$i',
        'firstName': 'Софія',
        'lastName': 'Бондар $i',
        'cityLabel': 'Київ',
        'categories': const <Map<String, dynamic>>[],
      },
  ];
  // A morning and an evening visit give the salon board a full day to scroll.
  fb.salonBoardBookings = <Map<String, dynamic>>[
    for (final int hour in <int>[5, 17])
      fb.salonBoardBookingRow(
        id: 'board-$hour',
        masterId: 'master-aaa',
        masterFirstName: 'Софія',
        masterLastName: 'Бондар',
        startsAt: DateTime.utc(
          kFixedNow.year,
          kFixedNow.month,
          kFixedNow.day,
          hour,
        ),
      ),
  ];
  fb.seedManyBookingsDataset(<Map<String, dynamic>>[
    for (int i = 1; i <= 10; i++)
      fb.datasetBookingRow(
        id: 'nav-$i',
        status: 'CONFIRMED',
        startsAt: kFixedNow.add(Duration(days: i)),
      ),
  ]);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('CLIENT: the pill never moves; the page shows around it and ends '
      'above it', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend();
      _seed(fb);
      await _land(tester, fb, UserRole.client);
      final Rect rest = restingPill(tester);

      await _tour(tester, _clientTabs, rest);

      await _probeTabs(tester, 'client', <Key, _Page>{
        for (final Key tab in _clientTabs) tab: _Page.scrolls,
        // D9: the pinned «Показати майстрів» button ends the list above the
        // bar by design.
        const Key('client-nav-search-center'): _Page.skip,
      }, rest);
    });
  });

  testWidgets('INDEPENDENT_MASTER: the pill never moves, the profile ends '
      'above it and «Послуги» shows around it', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend();
      _seed(fb);
      final GoRouter router = await _land(
        tester,
        fb,
        UserRole.independentMaster,
      );
      final Rect rest = restingPill(tester);

      await _tour(tester, _masterTabs, rest);

      await _probeTabs(tester, 'master', <Key, _Page>{
        for (final Key tab in _masterTabs) tab: _Page.scrolls,
        // A handful of rows under collapsed category headers: no extent.
        const Key('master-nav-tile-0'): _Page.still,
      }, rest);

      await _switch(tester, const Key('master-nav-tile-0'), rest);
      AppHarness.expectLocation(router, RouteNames.services);
      expect(find.byType(ServicesListScreen), findsOneWidget);
    });
  });

  testWidgets('SALON_MASTER: a first visit with /masters/me held keeps the '
      'bar still; every tab too', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(
        masterRowId: 'master-removable',
        masterSalonId: 'salon-xyz',
        wireOwnRowServices: true,
        wireOwnRowSchedule: true,
        ownRowServicesSeed: _ownRowServices('master-removable'),
      );
      _seed(fb);
      await _land(tester, fb, UserRole.salonMaster);
      final Rect rest = restingPill(tester);

      await _tour(tester, _masterTabs, rest);

      await _probeTabs(tester, 'salon master', <Key, _Page>{
        for (final Key tab in _masterTabs) tab: _Page.scrolls,
        // A handful of rows under collapsed category headers: no extent.
        const Key('master-nav-tile-0'): _Page.still,
      }, rest);
    });
  });

  testWidgets('SALON_ADMIN: the shell pill never moves; the salon page ends '
      'above it', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend();
      _seed(fb, salonIds: <String>[FakeBackend.kOwnerSalonId, 'salon-admin-1']);
      await _land(tester, fb, UserRole.salonAdmin);
      final Rect rest = restingPill(tester);

      await _tour(tester, <Key>[
        const Key('salon-nav-tile-4'),
        ..._salonTabs,
      ], rest);

      await _probeTabs(tester, 'admin', <Key, _Page>{
        const Key('salon-nav-tile-4'): _Page.scrolls,
        for (final Key tab in _salonTabs) tab: _Page.scrolls,
        const Key('salon-nav-tile-1'): _Page.board,
      }, rest);
    });
  });

  testWidgets('SALON_OWNER: the salon shell, then «Профіль» into master mode '
      '(first visit with /masters/me held) and every master tab keep the pill '
      'in place', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend(
        masterRowId: 'master-row-owner-1',
        masterSalonId: FakeBackend.kOwnerSalonId,
        wireOwnRowServices: true,
        wireOwnRowSchedule: true,
        ownRowServicesSeed: _ownRowServices('master-row-owner-1'),
      )..hasMasterProfile = true;
      _seed(fb);
      final GoRouter router = await _land(tester, fb, UserRole.salonOwner);
      final Rect rest = restingPill(tester);

      await _tour(tester, _salonTabs, rest);
      await _probeTabs(tester, 'owner salon', <Key, _Page>{
        for (final Key tab in _salonTabs) tab: _Page.scrolls,
        const Key('salon-nav-tile-1'): _Page.board,
      }, rest);

      // Into master mode with the master row still on the wire. The master
      // bar is 62 dp tall and the salon bar 64 (both as shipped before 752),
      // so its pill keeps the sides and the bottom and starts 2 dp lower.
      final Rect master = Rect.fromLTRB(
        rest.left,
        rest.bottom - 62,
        rest.right,
        rest.bottom,
      );
      fb.holdGets('/masters/me');
      await tester.tap(find.byKey(const Key('salon-nav-tile-4')).hitTestable());
      await expectPillStill(tester, master, what: 'salon → master mode');
      AppHarness.expectLocation(router, RouteNames.ownerMasterProfile);

      await tester.tap(
        find.byKey(const Key('master-nav-tile-0')).hitTestable(),
      );
      await expectPillStill(tester, master, what: 'first «Послуги», row held');
      expect(
        find.byType(ServicesListScreen),
        findsNothing,
        reason: 'the gate skeleton, not the screen, is what was sampled',
      );

      fb.releaseGets();
      await expectPillStill(tester, master, what: 'row arrives', frames: 40);
      await AppHarness.settle(tester);
      expect(find.byType(ServicesListScreen), findsOneWidget);

      await _tour(tester, _masterTabs, master);
      await _probeTabs(tester, 'owner master', <Key, _Page>{
        for (final Key tab in _masterTabs) tab: _Page.scrolls,
        // A handful of rows under collapsed category headers: no extent.
        const Key('master-nav-tile-0'): _Page.still,
      }, master);
    });
  });
}
