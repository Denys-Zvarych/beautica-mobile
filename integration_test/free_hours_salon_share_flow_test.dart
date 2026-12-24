// Phase 610 — «Вільні години» for a SALON master, end to end (headless:
// `-d flutter-tester`).
//
// Real screens + providers + HttpFreeHoursRepository + generated client + Dio
// against the FakeBackend public SALON page (`/book/s/{slug}/info`, per-master
// `bookable-days` / `availability`) and `GET /booking-links/mine`; fake share /
// clipboard services and a scratch temp dir.
//
//   • SALON_OWNER on a roster master's «Графік» (`/salons/:id/manage/staff/
//     :memberId/schedule`): the share icon → «Вільні години» → the card carries
//     the master's NAME under the title, the times are the SALON page's for THAT
//     master and his shortest service → «Поділитися»: ONE 1080×1920 PNG + the
//     caption with the plain salon link `/book/s/{slug}?s=s` (no master param),
//     the same caption on the clipboard (GST-91/92/94, GST-D17).
//   • SALON_OWNER tapping through «Команда» → master → «Графік» → icon: the
//     same page, scope and master name, no `router.go(extra:)` shortcut.
//   • SALON_OWNER in master mode (`/owner/master/schedule`): the same icon and
//     page for the owner's own master row.
//   • SALON_MASTER never gets the icon on `/staff/schedule`.
//
// The first test reaches the roster master's «Графік» by route (`router.go`
// with the resolved scope); the second TAPS through the owner UI («Команда» →
// master → «Графік» → share icon), so the scope the real push carries, the
// `/free-hours` child route and the card's master name are proven on the real
// path too.
//
// Clock: fixture and app share ONE pinned clock (`kFixedNow`, M15). Copy comes
// from `AppLocalizationsUk`. KEY POLICY: taps/finders are key-based.

import 'dart:io';
import 'dart:typed_data';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/core/share/share_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/free_hours/application/free_hours_providers.dart';
import 'package:beautica_mobile/features/free_hours/domain/free_hours_dates_line.dart';
import 'package:beautica_mobile/features/free_hours/presentation/free_hours_screen.dart';
import 'package:beautica_mobile/features/free_hours/presentation/widgets/free_hours_post_card.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_staff_profile_screen.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:flutter/widgets.dart' show Key, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/fake_backend.dart' show kFakeSalonBookSlug;
import 'support/fake_clipboard_service.dart';
import 'support/fake_share_service.dart';

final AppLocalizationsUk _l10n = AppLocalizationsUk();

// `kFixedNow` is 12:00Z: Kyiv is 14:00–15:00 the SAME calendar day.
final DateTime _today = DateTime(
  kFixedNow.year,
  kFixedNow.month,
  kFixedNow.day,
);

// UUIDs: the booking-links mapper drops a salon link whose id is not one.
const String _salonId = '0b8f4f5e-6d3a-4c1e-9a77-2f6d1c3a9b10';
const String _staffMasterId = 'master-aaa';
const String _staffName = 'Анна Мельник';
const String _ownerSalonId = '7c1d9a52-3e4b-4f6a-8b21-5d0e6f7a8c93';
const String _ownerMasterRowId = 'master-row-owner-610';
const String _ownerName = 'Ірина Власенко';

String get _salonLink =>
    '${AppConfig.publicWebOrigin}/book/s/$kFakeSalonBookSlug';

Map<String, dynamic> _salonLinkJson(String salonId) => <String, dynamic>{
  'kind': 'SALON',
  'slug': kFakeSalonBookSlug,
  'url': _salonLink,
  'displayName': 'Студія «Камелія»',
  'salonId': salonId,
  'bookable': true,
  'status': 'ACTIVE',
};

/// A SALON_OWNER's salon with the roster master `master-aaa`, the salon link
/// and the salon page listing him; the UUID salon id answers `/staff` through
/// `ownerSalonAliasId` so the «Команда» roster renders — shared by the by-route and tap-through
/// tests.
FakeBackend _rosterOwnerBackend() => FakeBackend(ownerSalonAliasId: _salonId)
  ..mySalons.add(<String, dynamic>{
    'id': _salonId,
    'ownerId': 'user-owner-1',
    'name': 'Студія «Камелія»',
    'city': 'Київ',
    'cityId': 'city-kyiv',
    'oblastId': 'oblast-kyiv',
    'street': 'вул. Хрещатик',
    'buildingNo': '12',
    'isActive': true,
    'isPrimary': false,
  })
  ..bookingLinksMine = <String, dynamic>{
    'shareEnabled': true,
    'links': <Map<String, dynamic>>[_salonLinkJson(_salonId)],
  }
  ..publicSalonMasters = <Map<String, String>>[
    <String, String>{'masterId': _staffMasterId, 'name': _staffName},
  ]
  ..seedWeeklyTemplateEveryDay('09:00:00', '18:00:00')
  ..deriveEffectiveScheduleFromWeekly = true;

/// A weekly template covering every day, for the own-row routes.
List<Map<String, dynamic>> _everyDayTemplate() => <Map<String, dynamic>>[
  <String, dynamic>{
    'id': 'own-row-610',
    'validFrom': '2026-01-01',
    'validTo': null,
    'days': <Map<String, dynamic>>[
      for (int d = 1; d <= 7; d++)
        <String, dynamic>{
          'dayOfWeek': d,
          'intervals': <Map<String, dynamic>>[
            <String, dynamic>{'startTime': '09:00:00', 'endTime': '18:00:00'},
          ],
        },
    ],
  },
];

/// The off-screen PNG render is real async: poll it with `runAsync`.
Future<void> _tapShareAndWait(
  WidgetTester tester,
  FakeShareService share,
) async {
  await AppHarness.tapVisible(tester, find.byKey(FreeHoursKeys.share));
  for (int i = 0; i < 200 && share.sharedFiles.isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    // fixed-wait-ok: the off-screen PNG render is real async (runAsync); one frame step per poll
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _expectSharedSalonCard(
  WidgetTester tester,
  FakeBackend fb,
  FakeShareService share,
  FakeClipboardService clipboard, {
  required String masterId,
}) async {
  await _tapShareAndWait(tester, share);
  expect(share.sharedFiles, hasLength(1));
  final SharedFiles sent = share.sharedFiles.single;
  expect(sent.files, hasLength(1));
  expect(sent.files.single.mimeType, 'image/png');
  final String expectedCaption = _l10n.freeHoursCaption(
    freeHoursDatesLine(<DateTime>[_today]),
    '$_salonLink?s=s',
  );
  expect(sent.text, expectedCaption);
  expect(sent.text, endsWith('/book/s/$kFakeSalonBookSlug?s=s'));
  expect(clipboard.copied, <String>[expectedCaption]);

  final Uint8List? png = await tester.runAsync(
    () => sent.files.single.readAsBytes(),
  );
  expect(png!.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
  final ByteData ihdr = ByteData.sublistView(png, 16, 24);
  expect(ihdr.getUint32(0), 1080, reason: 'PNG width');
  expect(ihdr.getUint32(4), 1920, reason: 'PNG height');

  // Every time came from the SALON page, for THIS master's shortest service.
  expect(fb.publicSalonAvailabilityCalls, isNotEmpty);
  expect(
    fb.publicSalonAvailabilityCalls.every(
      ((String, String, String) c) =>
          c.$1 == masterId &&
          c.$2 == FakeBackend.publicSalonShortServiceId(masterId),
    ),
    isTrue,
    reason: '${fb.publicSalonAvailabilityCalls}',
  );
  expect(
    fb.publicAvailabilityServiceIds,
    isEmpty,
    reason: 'not the master link',
  );
  await pumpPastVelvetSnack(tester);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('SALON_OWNER on a roster master: icon → card with the master '
      'name → share one PNG + the plain salon link', (tester) async {
    await mockNetworkImagesFor(() async {
      final Directory tmp = Directory.systemTemp.createTempSync('fh_salon');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final FakeBackend fb = _rosterOwnerBackend();
      final FakeClipboardService clipboard = FakeClipboardService();
      final FakeShareService share = FakeShareService();
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[
          clipboardServiceProvider.overrideWithValue(clipboard),
          shareServiceProvider.overrideWithValue(share),
          freeHoursTempDirProvider.overrideWithValue(() async => tmp),
        ],
      );
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      await AppHarness.settle(tester);

      router.go(
        RouteNames.salonManageStaffSchedule(_salonId, _staffMasterId),
        // What the roster card's tap pushes: the already-resolved scope.
        extra: const ScheduleScope.salonMaster(
          salonId: _salonId,
          masterId: _staffMasterId,
        ),
      );
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(MasterScheduleScreen.freeHoursKey),
        timeout: const Duration(seconds: 20),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(MasterScheduleScreen.freeHoursKey),
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(
        router,
        RouteNames.salonManageStaffFreeHours(_salonId, _staffMasterId),
      );
      expect(find.byType(FreeHoursScreen), findsOneWidget);

      // The card: the master's name under the title, today's times from the
      // SALON page.
      expect(find.byKey(FreeHoursKeys.card), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(freeHoursMasterNameKey)).data,
        _staffName,
      );
      expect(
        find.byKey(freeHoursRemoveTimeKey(_today, '10:00')),
        findsOneWidget,
      );

      await _expectSharedSalonCard(
        tester,
        fb,
        share,
        clipboard,
        masterId: _staffMasterId,
      );
    });
  });

  testWidgets('SALON_OWNER taps «Команда» → master → «Графік» → share icon: '
      'the real path carries the scope, the card names the master', (
    tester,
  ) async {
    await mockNetworkImagesFor(() async {
      final Directory tmp = Directory.systemTemp.createTempSync('fh_tap');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final FakeBackend fb = _rosterOwnerBackend();
      final FakeClipboardService clipboard = FakeClipboardService();
      final FakeShareService share = FakeShareService();
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[
          clipboardServiceProvider.overrideWithValue(clipboard),
          shareServiceProvider.overrideWithValue(share),
          freeHoursTempDirProvider.overrideWithValue(() async => tmp),
        ],
      );
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      await AppHarness.settle(tester);

      // Enter the owner UI at the salon shell (what the hub's salon tap does),
      // then tap everything else: «Команда» tab → roster card → «Графік» row.
      router.go(RouteNames.salonShell(_salonId));
      final Finder teamTab = find.byKey(const Key('salon-nav-tile-2'));
      await AppHarness.pumpUntilFound(
        tester,
        teamTab,
        timeout: const Duration(seconds: 20),
      );
      await AppHarness.tapVisible(tester, teamTab);

      final Finder masterCard = find.byKey(
        const Key('salon-manage-staff-card-$_staffMasterId'),
      );
      await AppHarness.revealRosterCard(tester, masterCard);
      await AppHarness.tapVisible(tester, masterCard);
      await AppHarness.pumpUntilFound(
        tester,
        find.byType(SalonStaffProfileScreen),
        timeout: const Duration(seconds: 20),
      );

      // The profile's six staggered reveals share one 950 ms controller:
      // `settle` can stall on this page (see the sibling E2E), so drain it
      // with bounded pumps and gate the tap on hit-testability instead.
      final Finder scheduleRow = find.byKey(
        const Key('salon-staff-profile-schedule-row'),
      );
      await AppHarness.pumpUntilFound(
        tester,
        scheduleRow,
        timeout: const Duration(seconds: 20),
      );
      for (int i = 0; i < 4; i++) {
        // fixed-wait-ok: lockstep drain of the profile's 950 ms reveal controller
        await tester.pump(const Duration(milliseconds: 300));
      }
      try {
        await tester.ensureVisible(scheduleRow);
      } catch (_) {}
      await AppHarness.pumpUntilFound(
        tester,
        scheduleRow.hitTestable(),
        timeout: const Duration(seconds: 20),
      );
      await AppHarness.pumpUntilGone(
        tester,
        find.byKey(const Key('management_action_card_loading')),
      );
      await tester.tap(scheduleRow);
      await tester.pump();
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(MasterScheduleScreen.freeHoursKey),
        timeout: const Duration(seconds: 20),
      );
      AppHarness.expectLocation(
        router,
        RouteNames.salonManageStaffSchedule(_salonId, _staffMasterId),
      );

      await AppHarness.tapVisible(
        tester,
        find.byKey(MasterScheduleScreen.freeHoursKey),
      );
      await AppHarness.pumpUntilFound(
        tester,
        find.byType(FreeHoursScreen),
        timeout: const Duration(seconds: 20),
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(
        router,
        RouteNames.salonManageStaffFreeHours(_salonId, _staffMasterId),
      );
      expect(
        tester.widget<FreeHoursScreen>(find.byType(FreeHoursScreen)).scope,
        const ScheduleScope.salonMaster(
          salonId: _salonId,
          masterId: _staffMasterId,
        ),
      );
      expect(find.byKey(FreeHoursKeys.card), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(freeHoursMasterNameKey)).data,
        _staffName,
      );
    });
  });

  testWidgets('SALON_OWNER in master mode: the same icon and page for the '
      'owner\'s own master row', (tester) async {
    await mockNetworkImagesFor(() async {
      final Directory tmp = Directory.systemTemp.createTempSync('fh_owner');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final FakeBackend fb =
          FakeBackend(
              masterRowId: _ownerMasterRowId,
              masterSalonId: _ownerSalonId,
              ownerSalonAliasId: _ownerSalonId,
              wireOwnRowSchedule: true,
            )
            ..currentRole = UserRole.salonOwner
            ..hasMasterProfile = true
            ..mySalons.add(<String, dynamic>{
              'id': _ownerSalonId,
              'ownerId': 'user-owner-1',
              'name': 'Студія «Камелія»',
              'city': 'Київ',
              'cityId': 'city-kyiv',
              'oblastId': 'oblast-kyiv',
              'street': 'вул. Хрещатик',
              'buildingNo': '12',
              'isActive': true,
              'isPrimary': false,
            })
            ..ownRowWeeklySchedule = _everyDayTemplate()
            ..bookingLinksMine = <String, dynamic>{
              'shareEnabled': true,
              'links': <Map<String, dynamic>>[_salonLinkJson(_ownerSalonId)],
            }
            ..publicSalonMasters = <Map<String, String>>[
              <String, String>{
                'masterId': _ownerMasterRowId,
                'name': _ownerName,
              },
            ];
      final FakeClipboardService clipboard = FakeClipboardService();
      final FakeShareService share = FakeShareService();
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[
          clipboardServiceProvider.overrideWithValue(clipboard),
          shareServiceProvider.overrideWithValue(share),
          freeHoursTempDirProvider.overrideWithValue(() async => tmp),
        ],
      );
      await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
      await AppHarness.settle(tester);

      router.go(RouteNames.ownerMasterSchedule);
      await AppHarness.pumpUntilFound(
        tester,
        find.byKey(MasterScheduleScreen.freeHoursKey),
        timeout: const Duration(seconds: 20),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(MasterScheduleScreen.freeHoursKey),
      );
      await AppHarness.settle(tester);
      // A push of a child route: the router's own location read lags behind
      // an imperative match, so assert the page and the scope it was given.
      expect(find.byType(FreeHoursScreen), findsOneWidget);
      expect(
        tester.widget<FreeHoursScreen>(find.byType(FreeHoursScreen)).scope,
        const ScheduleScope.salonMaster(
          salonId: _ownerSalonId,
          masterId: _ownerMasterRowId,
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(freeHoursMasterNameKey)).data,
        _ownerName,
      );

      await _expectSharedSalonCard(
        tester,
        fb,
        share,
        clipboard,
        masterId: _ownerMasterRowId,
      );
    });
  });

  testWidgets('SALON_MASTER on /staff/schedule never gets the icon', (
    tester,
  ) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = FakeBackend()
        ..bookingLinksMine = <String, dynamic>{
          'shareEnabled': true,
          'links': <Map<String, dynamic>>[_salonLinkJson(_salonId)],
        }
        ..publicSalonMasters = <Map<String, String>>[
          <String, String>{'masterId': _staffMasterId, 'name': _staffName},
        ];
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.salonMaster);
      await AppHarness.settle(tester);
      router.go(RouteNames.salonMasterSchedule);
      await AppHarness.pumpUntilFound(
        tester,
        find.byType(MasterScheduleScreen),
        timeout: const Duration(seconds: 20),
      );
      await AppHarness.settle(tester);
      expect(find.byKey(MasterScheduleScreen.freeHoursKey), findsNothing);
    });
  });
}
