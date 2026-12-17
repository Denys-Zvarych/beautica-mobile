// E2E — Phase 669: the SALON_OWNER setup hub `/owner/setup` (SAL-57 / SAL-58,
// AUTH-95 widened).
//
// Cases (fake backend, real router + real providers):
//   1. Register a SALON_OWNER (salon created by POST /salons) → «Готово» names
//      the salon → primary CTA → hub «0 з 5», the not-yet line, «Пізніше»;
//      «Ваш графік» → quick-fill → Save → back on the hub, «1 з 5», header
//      «1 з 2» (the production weekly editor, salon-manage route).
//   1b. (670) After the schedule, «Ваші послуги» → the COMPACT service setup:
//      pick «Нігті» in the category strip → include one type → the sheet takes
//      the 60 min chip + a price → «Готово» → save → hub bookable, «Готово до
//      записів» link row (the ring leaves its «N з 5» count for the done mark),
//      «Пізніше» gone; «Перейти до салону» → the salon home.
//   2. «Пізніше» from 0 з 5 → the salon home; the salon home has no setup card.
//   3. «Перейти до салону» from 1 з 5 → the salon home.
//   4. A plain sign-in of the same owner lands on the salon home, not the hub
//      (AUTH-39 / SAL-58).
//
// Headless: `flutter test integration_test/salon_setup_hub_flow_test.dart
// -d flutter-tester`.
//
// KEY POLICY: every finder is a source Key; copy is read from
// AppLocalizations, never re-typed. Scroll first; settled end states only —
// no animation-timing asserts (integration_test/ rule 2026-12-04).

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_shell_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';
import 'support/fake_clipboard_service.dart';

/// `POST /salons` answers `salon-created-1` for the first (only) salon.
const String _kCreatedSalonId = 'salon-created-1';
const String _kOwnerMasterRowId = 'owner-master-1';
const String _kSalonName = 'Салон Марти';

/// A freshly registered owner: no salons yet (registration creates the one),
/// the owner's own master row sits in that salon with no schedule, no services.
FakeBackend _freshOwnerBackend() =>
    FakeBackend(
        masterRowId: _kOwnerMasterRowId,
        masterSalonId: _kCreatedSalonId,
        ownerSalonAliasId: _kCreatedSalonId,
        wireOwnRowServices: true,
        wireOwnRowSchedule: true,
      )
      ..currentRole = UserRole.salonOwner
      ..hasMasterProfile = true
      ..deriveEffectiveScheduleFromWeekly = true
      ..mySalons.clear()
      // A new salon has no staff yet (the owner's own row is added by the fake).
      ..salonStaff.clear()
      ..salonRosterOwnOnly = true;

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final Finder f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

/// Boots, registers a SALON_OWNER through the phone-first wizard and waits on
/// the «Готово» screen.
Future<GoRouter> _registerToDone(
  WidgetTester tester,
  FakeBackend fb, {
  List<Object> extraOverrides = const <Object>[],
}) async {
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    extraOverrides: extraOverrides,
  );
  await AppHarness.registerPhoneFirstSteps(
    tester,
    router,
    roleKey: 'role_salon_owner',
    phone: '063 555 44 33',
  );
  await _enter(tester, 'step2_first_name', 'Марта');
  await _enter(tester, 'step2_last_name', 'Власниця');
  await _enter(tester, 'step2_salon_name', _kSalonName);
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('step2_submit')),
  );
  await tester.pumpAndSettle();
  AppHarness.expectLocation(router, RouteNames.registerStep3);

  await AppHarness.pickSettlement(tester, 'city-kyiv');
  await _enter(tester, 'address_street', 'вул. Саксаганського');
  await _enter(tester, 'address_building', '12');
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('address_submit')),
  );
  await AppHarness.pumpUntilCondition(
    tester,
    () => AppHarness.location(router) == RouteNames.done,
    description: 'owner register + POST /salons → /done',
  );
  expect(fb.createSalonCalls, 1);
  return router;
}

/// «Готово» → primary CTA → the hub.
Future<GoRouter> _registerIntoHub(
  WidgetTester tester,
  FakeBackend fb, {
  List<Object> extraOverrides = const <Object>[],
}) async {
  final GoRouter router = await _registerToDone(
    tester,
    fb,
    extraOverrides: extraOverrides,
  );
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('done_to_app')),
  );
  await tester.pumpUntilFound(find.byKey(const Key('salon-hub-ring')));
  await AppHarness.settle(tester);
  return router;
}

/// The ring's centre reads «[done] з 5».
Finder _ringCount(WidgetTester tester, int done) => find.descendant(
  of: find.byKey(const Key('salon-hub-ring')),
  matching: find.text(_l10n(tester).setupHubRingCount(done, 5)),
);

/// The one «what is left» line under the ring.
Finder _statusText(String text) => find.byWidgetPredicate(
  (Widget w) =>
      w is Text &&
      w.key == const Key('salon-hub-status-body') &&
      w.data == text,
);

/// «Ваш графік» → quick-fill → «Постійно» → Save → back on the hub at 1 з 5.
Future<void> _saveScheduleFromHub(WidgetTester tester, FakeBackend fb) async {
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('hub-task-schedule')),
  );
  final Finder quickFill = find.byKey(const Key('weekly-quick-fill'));
  await tester.pumpUntilFound(quickFill);
  // The owner line sits under the top bar of the production editor.
  expect(
    tester.widget<Text>(find.byKey(const Key('schedule-owner-lead'))).data,
    _l10n(tester).salonSetupHubScheduleLead,
  );
  await AppHarness.tapVisible(tester, quickFill);
  await tester.pumpAndSettle();

  final Finder windowCard = find.byKey(const Key('weekly-active-window-card'));
  await tester.scrollUntilVisible(
    windowCard,
    -200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(windowCard);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('preset-open-ended')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('btn-apply-schedule')));
  await tester.pumpAndSettle();

  final Finder save = find.byKey(const Key('btn-save-weekly-template'));
  await tester.scrollUntilVisible(
    save,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(save);
  await tester.pump();
  await tester.pump();
  await AppHarness.settle(tester);

  expect(fb.ownRowSchedulePostCalls, 1);
  await tester.pumpUntilFound(find.byKey(const Key('salon-hub-ring')));
  await tester.pumpUntilFound(_ringCount(tester, 1));
  await AppHarness.settle(tester);
}

const String _kSalonUuid = '33333333-3333-4333-8333-333333333333';

/// The SALON link `GET /booking-links/mine` serves once the hub is bookable
/// (a real UUID `salonId` — the links repository drops any other).
final Map<String, dynamic> _salonLink = <String, dynamic>{
  'kind': 'SALON',
  'slug': 'marta-salon-q4z9',
  'url': '${AppConfig.publicWebOrigin}/book/s/marta-salon-q4z9',
  'displayName': _kSalonName,
  'salonId': _kSalonUuid,
  'bookable': true,
};

const String _kClassicTypeId = 'type-nails-classic';

/// «Ваші послуги» → compact setup: category strip → one type → sheet (60 min
/// chip + price) → «Готово» → save → back on the hub.
Future<void> _saveServicesFromHub(WidgetTester tester, FakeBackend fb) async {
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('hub-task-services')),
  );
  // The hub intro under the bar + the compact strip, not the vertical list.
  await tester.pumpUntilFound(find.byKey(const Key('setup-category-strip')));
  expect(
    find.descendant(
      of: find.byKey(const Key('setup-task-intro')),
      matching: find.text(_l10n(tester).salonSetupServicesIntroTitle),
    ),
    findsOneWidget,
  );
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('cat_NAILS')),
  );

  final Finder row = find.byKey(
    const ValueKey<String>('setup_compact_row_$_kClassicTypeId'),
  );
  await tester.pumpUntilFound(row);
  expect(tester.getSize(row).height, 52);
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('setup_compact_toggle_$_kClassicTypeId')),
  );

  // The sheet holds the SAME production row card.
  final Finder card = find.byKey(const Key('setup_row_$_kClassicTypeId'));
  await tester.pumpUntilFound(card);
  final Finder chip60 = find.descendant(
    of: card,
    matching: find.byKey(const Key('duration_quick_pick_60')),
  );
  final Finder price = find.descendant(
    of: card,
    matching: find.byKey(const Key('pricing-fixed-amount')),
  );
  await tester.pumpUntilFound(chip60.hitTestable());
  await tester.tap(chip60);
  await tester.pump();
  await tester.enterText(price, '500');
  await tester.pump();
  await AppHarness.tapVisible(
    tester,
    find.byKey(const Key('btn-setup-compact-sheet-done')),
  );
  await AppHarness.settle(tester);
  expect(card, findsNothing, reason: 'the sheet is closed');

  final Finder save = find.byKey(const Key('btn-setup-save'));
  await tester.pumpUntilFound(save.hitTestable());
  await tester.tap(save);
  await AppHarness.pumpUntilCondition(
    tester,
    () => fb.ownRowBulkCreateCalls >= 1,
    description: 'the owner-row bulk create to reach the fake backend',
  );
  expect(fb.ownRowBulkCreateCalls, 1);
  // Both required tasks done → bookable: the ring turns from the «N з 5»
  // count into its done mark and the «Готово до записів» link row appears.
  await tester.pumpUntilFound(find.byKey(const Key('salon-hub-booking-link')));
  await AppHarness.settle(tester);
}

/// The salon home: the resolver forwards to the primary salon's shell.
void _expectSalonHome(GoRouter router, WidgetTester tester) {
  final String landed = AppHarness.location(router);
  expect(
    landed,
    anyOf(RouteNames.salonHome, RouteNames.salonShell(_kCreatedSalonId)),
    reason: 'the salon home (resolver or shell), got $landed',
  );
  expect(find.byKey(const Key('salon-hub-ring')), findsNothing);
}

/// SAL-58: the salon home carries NO setup card and no way back to the hub.
void _expectNoSetupCardOnHome() {
  expect(find.byType(SalonShellScreen), findsOneWidget);
  expect(find.byKey(const Key('setup-hub-compact')), findsNothing);
  expect(find.byKey(const Key('setup-hub-hide')), findsNothing);
  expect(find.byKey(const Key('salon-hub-ring')), findsNothing);
  expect(find.byKey(const Key('salon-hub-to-salon')), findsNothing);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'register → «Готово» names the salon → hub 0/5 → «Ваш графік» → Save → '
    '1/5 with «1 з 2»',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = _freshOwnerBackend();
        final GoRouter router = await _registerToDone(tester, fb);

        // ── «Готово» names the salon ────────────────────────────────────────
        await tester.pumpUntilFound(find.byKey(const Key('done-subtitle')));
        await AppHarness.settle(tester);
        expect(
          tester.widget<Text>(find.byKey(const Key('done-subtitle'))).data,
          _l10n(tester).salonSetupHubDoneSubtitle(_kSalonName),
        );
        await AppHarness.tapVisible(
          tester,
          find.byKey(const ValueKey<String>('done_to_app')),
        );
        await tester.pumpUntilFound(find.byKey(const Key('salon-hub-ring')));
        await AppHarness.settle(tester);
        AppHarness.expectLocation(
          router,
          RouteNames.ownerSetupFromRegistration,
        );

        // ── 1. The hub, nothing done ────────────────────────────────────────
        await tester.pumpUntilFound(_ringCount(tester, 0));
        expect(
          _statusText(_l10n(tester).salonSetupHubNotReadyBoth),
          findsOneWidget,
        );
        for (final String task in <String>[
          'schedule',
          'services',
          'photos',
          'about',
          'team',
        ]) {
          expect(find.byKey(Key('hub-task-$task')), findsOneWidget);
        }
        expect(find.byKey(const Key('salon-hub-later')), findsOneWidget);
        expect(find.byKey(const Key('salon-hub-to-salon')), findsOneWidget);

        // ── 2. Ваш графік → quick-fill → Save → back on the hub ─────────────
        await _saveScheduleFromHub(tester, fb);
        AppHarness.expectLocation(router, RouteNames.ownerSetup);
        expect(
          find.text(_l10n(tester).setupHubRequiredNote(1)),
          findsOneWidget,
          reason: 'Ваш графік done → the required group reads 1 з 2',
        );
        expect(
          _statusText(_l10n(tester).salonSetupHubNotReadyServices),
          findsOneWidget,
          reason: 'one required task still open → not ready',
        );
      });
    },
    timeout: const Timeout(Duration(seconds: 150)),
  );

  testWidgets(
    '(670) «Ваші послуги» → compact setup → pick 1 service + price → save → '
    'hub bookable, «Пізніше» gone → «Перейти до салону»',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = _freshOwnerBackend()
          ..bookingLinksMine = <String, dynamic>{
            'shareEnabled': true,
            'links': <Map<String, dynamic>>[_salonLink],
          };
        final FakeClipboardService clipboard = FakeClipboardService();
        final GoRouter router = await _registerIntoHub(
          tester,
          fb,
          extraOverrides: <Object>[
            clipboardServiceProvider.overrideWithValue(clipboard),
          ],
        );
        await tester.pumpUntilFound(_ringCount(tester, 0));
        await _saveScheduleFromHub(tester, fb);

        await _saveServicesFromHub(tester, fb);

        AppHarness.expectLocation(router, RouteNames.ownerSetup);
        expect(
          find.descendant(
            of: find.byKey(const Key('salon-hub-booking-link')),
            matching: find.text(_l10n(tester).setupHubReadyTitle),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const Key('salon-hub-later')), findsNothing);
        expect(find.byKey(const Key('hub-status-body')), findsNothing);

        // The link row copies the SALON link.
        await AppHarness.tapVisible(
          tester,
          find.byKey(Key('btn-booking-link-copy-${_salonLink['slug']}')),
        );
        await pumpVelvetSnackIn(tester);
        expect(clipboard.copied, hasLength(1));
        expect(
          clipboard.copied.single,
          startsWith(_salonLink['url'] as String),
        );
        await pumpPastVelvetSnack(tester);

        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-hub-to-salon')),
        );
        await tester.pumpUntilFound(find.byType(SalonShellScreen));
        await AppHarness.settle(tester);
        _expectSalonHome(router, tester);
      });
    },
    timeout: const Timeout(Duration(seconds: 180)),
  );

  testWidgets(
    '«Пізніше» from 0/5 leaves to the salon home, which has no setup card',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = _freshOwnerBackend();
        final GoRouter router = await _registerIntoHub(tester, fb);
        await tester.pumpUntilFound(_ringCount(tester, 0));

        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-hub-later')),
        );
        await tester.pumpUntilFound(find.byType(SalonShellScreen));
        await AppHarness.settle(tester);
        _expectSalonHome(router, tester);
        _expectNoSetupCardOnHome();
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    '«Перейти до салону» from 1/5 leaves to the salon home',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = _freshOwnerBackend();
        final GoRouter router = await _registerIntoHub(tester, fb);
        await tester.pumpUntilFound(_ringCount(tester, 0));
        await _saveScheduleFromHub(tester, fb);

        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-hub-to-salon')),
        );
        await tester.pumpUntilFound(find.byType(SalonShellScreen));
        await AppHarness.settle(tester);
        _expectSalonHome(router, tester);
        _expectNoSetupCardOnHome();
      });
    },
    timeout: const Timeout(Duration(seconds: 150)),
  );

  testWidgets(
    'a plain sign-in of the same owner lands on the salon home, not the hub '
    '(AUTH-39)',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final FakeBackend fb = _freshOwnerBackend()
          ..mySalons.add(<String, dynamic>{
            'id': _kCreatedSalonId,
            'ownerId': 'user-owner-1',
            'name': _kSalonName,
            'cityId': 'city-kyiv',
            'oblastId': 'oblast-kyiv',
            'street': 'вул. Саксаганського',
            'buildingNo': '12',
            'isActive': true,
            'isPrimary': true,
          });
        final GoRouter router = await AppHarness.boot(tester, fb);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);

        final String landed = AppHarness.location(router);
        expect(
          landed,
          RouteNames.salonShell(_kCreatedSalonId),
          reason: 'the owner lands on the salon shell, got $landed',
        );
        expect(find.byKey(const Key('salon-hub-ring')), findsNothing);
        expect(find.byKey(const Key('salon-hub-later')), findsNothing);
        _expectNoSetupCardOnHome();
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );
}
