// E2E — Phase 663: the INDEPENDENT_MASTER setup hub `/master/setup`.
//
// Cases (fake backend, real router + real providers):
//   1. Register an INDEPENDENT_MASTER → «Готово» → done_to_app → hub 0 of 5,
//      «Ще не готово до записів».
//   2. «Налаштувати графік» → quick-fill → «Постійно» → Save → back on the hub,
//      Графік done, «1 з 2».
//   3. «Додати послуги» → category → include a type → 60 min chip → price →
//      save → hub bookable: ready copy + the booking-link card.
//   4. Copy → the clipboard holds the link → «Перейти до календаря» → calendar.
//   5. «Пізніше» from 0 of 5 → /master/profile.
//   6. A plain sign-in of the same master lands on /master/profile, not the hub
//      (AUTH-39).
//
// KEY POLICY: every finder is a source Key; copy is read from
// AppLocalizations, never re-typed. Scroll first; settled end states only —
// no animation-timing asserts (integration_test/ rule 2026-12-04).

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';
import 'support/fake_clipboard_service.dart';

const String _slug = 'olena-koval-x7k2';
const String _typeId = 'type-nails-gel';

/// A MASTER booking link, as `GET /booking-links/mine` serves it.
Map<String, dynamic> _masterLinks() => <String, dynamic>{
  'shareEnabled': true,
  'links': <dynamic>[
    <String, dynamic>{
      'kind': 'MASTER',
      'slug': _slug,
      'url': '${AppConfig.publicWebOrigin}/book/$_slug',
      'displayName': 'Олена Коваль',
      'salonId': null,
      'bookable': true,
    },
  ],
};

/// A master with NO schedule and NO services (a freshly registered account).
FakeBackend _freshMasterBackend() => FakeBackend()
  ..bulkCreatePersists = true
  // The readiness window is derived from the live weekly template.
  ..deriveEffectiveScheduleFromWeekly = true
  ..bookingLinksMine = _masterLinks()
  // The seeded persona has a bio; a fresh registration has none.
  ..masterBio = ''
  ..seedNoWeeklySchedule()
  ..clearServices();

Future<void> _enter(WidgetTester tester, String key, String text) async {
  final Finder f = find.byKey(ValueKey<String>(key));
  await tester.ensureVisible(f);
  await tester.enterText(f, text);
  await tester.pump();
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(Scaffold).first));

/// Boots, registers an INDEPENDENT_MASTER through the phone-first wizard, taps
/// «Перейти до застосунку» on the Done screen and waits for the hub.
Future<GoRouter> _registerIntoHub(
  WidgetTester tester,
  FakeBackend fb,
  FakeClipboardService clipboard,
) async {
  fb.currentRole = UserRole.independentMaster;
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    extraOverrides: <Object>[
      clipboardServiceProvider.overrideWithValue(clipboard),
    ],
  );
  await AppHarness.registerPhoneFirstSteps(
    tester,
    router,
    roleKey: 'role_master',
    phone: '+380 50 333 22 11',
  );
  await _enter(tester, 'step2_first_name', 'Ірина');
  await _enter(tester, 'step2_last_name', 'Майстер');
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('step2_submit')),
  );
  await tester.pumpAndSettle();
  AppHarness.expectLocation(router, RouteNames.registerStep3);

  await AppHarness.pickSettlement(tester, 'city-kyiv');
  await _enter(tester, 'address_street', 'вул. Хрещатик');
  await _enter(tester, 'address_building', '1');
  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('address_submit')),
  );
  await AppHarness.pumpUntilCondition(
    tester,
    () => AppHarness.location(router) == RouteNames.done,
    description: 'register → /done',
  );

  await AppHarness.tapVisible(
    tester,
    find.byKey(const ValueKey<String>('done_to_app')),
  );
  await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
  await AppHarness.settle(tester);
  return router;
}

/// The ring's centre reads «[done] з 5» (copy from l10n, finder scoped to the
/// ring).
Finder _ringCount(WidgetTester tester, int done) => find.descendant(
  of: find.byKey(const Key('hub-ring')),
  matching: find.text(_l10n(tester).setupHubRingCount(done, 5)),
);

Finder _statusText(String key, String text) => find.byWidgetPredicate(
  (Widget w) => w is Text && w.key == Key(key) && w.data == text,
);

Finder _statusTitle(WidgetTester tester, String text) =>
    _statusText('hub-status-title', text);

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'register → hub 0/5 → schedule quick-fill → services → bookable with the '
    'booking link → copy → calendar',
    (tester) async {
      final FakeBackend fb = _freshMasterBackend();
      final FakeClipboardService clipboard = FakeClipboardService();
      final GoRouter router = await _registerIntoHub(tester, fb, clipboard);

      // ── 1. The hub, nothing done ───────────────────────────────────────────
      expect(find.byKey(const Key('hub-ring')), findsOneWidget);
      await tester.pumpUntilFound(_ringCount(tester, 0));
      expect(
        _statusTitle(tester, _l10n(tester).setupHubNotReadyTitle),
        findsOneWidget,
      );
      expect(find.byKey(const Key('hub-later')), findsOneWidget);
      expect(find.byKey(const Key('hub-calendar')), findsNothing);

      // ── 2. Schedule: quick-fill → «Постійно» → Save → back on the hub ──────
      await AppHarness.tapVisible(tester, find.byKey(const Key('hub-next')));
      final Finder quickFill = find.byKey(const Key('weekly-quick-fill'));
      await tester.pumpUntilFound(quickFill);
      await AppHarness.tapVisible(tester, quickFill);
      await tester.pumpAndSettle();

      final Finder windowCard = find.byKey(
        const Key('weekly-active-window-card'),
      );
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

      expect(fb.postScheduleCalls, 1);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await tester.pumpUntilFound(_ringCount(tester, 1));
      await AppHarness.settle(tester);
      expect(
        find.text(_l10n(tester).setupHubRequiredNote(1)),
        findsOneWidget,
        reason: 'Графік done → the required group reads 1 of 2',
      );
      expect(
        _statusTitle(tester, _l10n(tester).setupHubNotReadyTitle),
        findsOneWidget,
        reason: 'one required task still open → not ready',
      );

      // ── 3. Services: category → type → 60 min chip → price → save ─────────
      await AppHarness.tapVisible(tester, find.byKey(const Key('hub-next')));
      final Finder nailsChip = find.byKey(const ValueKey<String>('cat_NAILS'));
      await AppHarness.tapVisible(tester, nailsChip);

      final Finder row = find.byKey(const Key('setup_row_$_typeId'));
      await tester.pumpUntilFound(row);
      final Finder toggle = find.byKey(const Key('setup_row_toggle_$_typeId'));
      await tester.ensureVisible(toggle);
      await tester.pumpUntilFound(toggle.hitTestable());
      await tester.tap(toggle);

      final Finder chip60 = find.descendant(
        of: row,
        matching: find.byKey(const Key('duration_quick_pick_60')),
      );
      final Finder priceField = find.descendant(
        of: row,
        matching: find.byKey(const Key('pricing-fixed-amount')),
      );
      await tester.pumpUntilFound(chip60);
      await tester.pumpUntilFound(priceField);
      await tester.scrollUntilVisible(
        chip60.hitTestable(),
        120,
        scrollable: find
            .ancestor(of: chip60, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpUntilFound(chip60.hitTestable());
      await tester.tap(chip60);
      await tester.pump();
      await tester.enterText(priceField, '500');
      await tester.pump();

      final Finder saveServices = find.byKey(const Key('btn-setup-save'));
      await tester.pumpUntilFound(saveServices.hitTestable());
      await tester.tap(saveServices);
      await AppHarness.pumpUntilCondition(
        tester,
        () => fb.bulkCreateCalls >= 1,
        description: 'the bulk create to reach the fake backend',
      );
      expect(fb.bulkCreateCalls, 1);

      // Back on the hub, both required tasks done → bookable.
      final Finder readyTitle = find.byKey(const Key('hub-status-title'));
      await tester.pumpUntilFound(readyTitle);
      final AppLocalizations l10n = _l10n(tester);
      await AppHarness.pumpUntilCondition(
        tester,
        () => tester.any(_statusTitle(tester, l10n.setupHubReadyTitle)),
        description: 'the hub to flip to the bookable block',
      );
      expect(
        _statusText('hub-status-body', l10n.setupHubReadyBody),
        findsOneWidget,
      );
      expect(find.byKey(const Key('hub-calendar')), findsOneWidget);
      expect(find.byKey(const Key('hub-next')), findsNothing);
      expect(find.byKey(const Key('hub-later')), findsNothing);

      // ── 4. The booking-link card: copy → clipboard → calendar ──────────────
      final Finder card = find.byKey(const Key('hub-booking-link'));
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('hub-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      final Finder copy = find.byKey(const Key('btn-booking-link-copy-$_slug'));
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(clipboard.copied, hasLength(1));
      expect(
        clipboard.copied.single,
        startsWith('${AppConfig.publicWebOrigin}/book/$_slug'),
        reason: 'the clipboard holds the master booking link',
      );

      final Finder calendar = find.byKey(const Key('hub-calendar'));
      await AppHarness.tapVisible(tester, calendar);
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterSchedule,
        description: 'the hub CTA to open the master calendar',
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.masterSchedule);
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    '«Пізніше» on the registration hub leaves to /master/profile',
    (tester) async {
      final FakeBackend fb = _freshMasterBackend();
      final GoRouter router = await _registerIntoHub(
        tester,
        fb,
        FakeClipboardService(),
      );
      await tester.pumpUntilFound(_ringCount(tester, 0));

      await AppHarness.tapVisible(tester, find.byKey(const Key('hub-later')));
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterProfile,
        description: '«Пізніше» to reach the master profile',
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.masterProfile);
      expect(find.byKey(const Key('hub-ring')), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'a plain sign-in of the same master lands on /master/profile, not the hub '
    '(AUTH-39)',
    (tester) async {
      final FakeBackend fb = _freshMasterBackend();
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);

      AppHarness.expectLocation(router, RouteNames.masterProfile);
      expect(find.byKey(const Key('hub-ring')), findsNothing);
      expect(find.byKey(const Key('hub-later')), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
