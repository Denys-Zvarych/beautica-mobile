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
//      (AUTH-39); the home shows NO setup card and the settings tab NO
//      `row-setup-profile` (DC-Q / MAS-54; «Пізніше» also leaves a clean home).
//   7. Phase 664 — a BOOKABLE master finishes the three optional tasks: photo
//      (avatar POST) → about (bio PATCH) → portfolio (pick 3) → hub «5 з 5» /
//      «Профіль повністю налаштовано»; a client then sees the bio + 3 photos
//      on the public master profile.
//
// Headless: `flutter test integration_test/master_setup_hub_flow_test.dart
// -d flutter-tester` (native picker replaced by `FixtureAvatarGateway`).
//
// KEY POLICY: every finder is a source Key; copy is read from
// AppLocalizations, never re-typed. Scroll first; settled end states only —
// no animation-timing asserts (integration_test/ rule 2026-12-04).

import 'dart:io';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/fake_clipboard_service.dart';
import 'support/fixture_avatar_gateway.dart';

const String _slug = 'olena-koval-x7k2';
const String _typeId = 'type-nails-gel';
const String _kBio = 'Манікюр і педикюр, 5 років досвіду';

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

/// DC-Q / MAS-54: the master home carries NO setup surface — no compact card,
/// no «Виконано N з 5» count, no «Далі: …» next-task line.
void _expectNoSetupCardOnHome() {
  expect(find.byKey(const Key('setup-hub-compact')), findsNothing);
  expect(find.byKey(const Key('setup-hub-hide')), findsNothing);
  // i18n-finder-ok: absence probe for the REMOVED card copy («Виконано»).
  expect(find.textContaining('Виконано'), findsNothing);
  // i18n-finder-ok: absence probe for the REMOVED card copy («Далі»).
  expect(find.textContaining('Далі'), findsNothing);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'DC-D: the first schedule create loses its response → retry Save is an '
    'update (PUT, not a second POST) → back on the hub',
    (tester) async {
      final FakeBackend fb = _freshMasterBackend();
      final FakeClipboardService clipboard = FakeClipboardService();
      final GoRouter router = await _registerIntoHub(tester, fb, clipboard);
      await tester.pumpUntilFound(_ringCount(tester, 0));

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

      // ── First Save: persisted server-side, response lost ──────────────────
      fb.weeklyCreateResponseLost = true;
      await tester.tap(save);
      await tester.pump();
      await tester.pump();
      await AppHarness.settle(tester);
      expect(fb.postScheduleCalls, 1);
      expect(fb.putScheduleCalls, 0);
      expect(
        find.byKey(const Key('btn-save-weekly-template')),
        findsOneWidget,
        reason: 'SCH-57: the editor stays open after a failed save',
      );
      expect(find.byKey(const Key('hub-ring')), findsNothing);

      // Drain the error snack's dwell timer (it overlays the Save button).
      await pumpPastVelvetSnack(tester);

      // ── Retry Save: an UPDATE of the adopted template, then the hub ───────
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

      expect(fb.putScheduleCalls, 1, reason: 'retry must PUT the template');
      expect(fb.postScheduleCalls, 1, reason: 'no second create');
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await tester.pumpUntilFound(_ringCount(tester, 1));
      AppHarness.expectLocation(router, RouteNames.masterSetup);
    },
  );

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

      // DC-M: a blocked save flags both fields; each edit drops only its own
      // hint (the next save re-validates).
      final Finder saveServices = find.byKey(const Key('btn-setup-save'));
      await tester.pumpUntilFound(saveServices.hitTestable());
      await tester.tap(saveServices);
      await tester.pump();
      await AppHarness.settle(tester);
      final AppLocalizations rowL10n = _l10n(tester);
      expect(fb.bulkCreateCalls, 0, reason: 'empty row blocks the save');
      expect(find.text(rowL10n.serviceSetupDurationRequired), findsOneWidget);
      expect(find.text(rowL10n.serviceSetupPriceRequired), findsOneWidget);

      await tester.pumpUntilFound(chip60.hitTestable());
      await tester.tap(chip60);
      await tester.pump();
      await AppHarness.settle(tester);
      expect(find.text(rowL10n.serviceSetupDurationRequired), findsNothing);
      // Price-only header (outside `row-fields`) + inline price hint (inside
      // `row-pricing`) carry the same copy — pin each slot, not a count.
      final Finder priceCopy = find.text(rowL10n.serviceSetupPriceRequired);
      final Finder rowFields = find.byKey(const ValueKey<String>('row-fields'));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('row-pricing')),
          matching: priceCopy,
        ),
        findsOneWidget,
        reason: 'inline price hint stays',
      );
      expect(
        find.descendant(of: rowFields, matching: priceCopy.first),
        findsNothing,
        reason: 'the first match is the header, outside the fields',
      );
      expect(priceCopy.first, findsOneWidget, reason: 'price-only header');
      expect(find.text(rowL10n.serviceSetupDurationRequired), findsNothing);

      await tester.enterText(priceField, '500');
      await tester.pump();
      await AppHarness.settle(tester);
      expect(find.text(rowL10n.serviceSetupPriceRequired), findsNothing);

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
      // DC-Q / MAS-54: after leaving the hub unfinished, the home stays clean.
      _expectNoSetupCardOnHome();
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

      // DC-Q / MAS-54: the master is NOT bookable (no schedule, no services),
      // yet the home shows no setup card.
      _expectNoSetupCardOnHome();

      // The settings tab has no «Заповнення профілю» row; a sibling row proves
      // the tab itself rendered.
      router.go(RouteNames.masterMenu);
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.masterMenu);
      expect(find.byKey(const Key('row-help')), findsOneWidget);
      expect(find.byKey(const Key('row-setup-profile')), findsNothing);
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );

  testWidgets(
    'bookable master: photo → about → portfolio (pick 3) → all five done / '
    '«Профіль повністю налаштовано»; a client sees the bio + 3 photos',
    (tester) async {
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
      final Directory scratch = Directory.systemTemp.createTempSync('hub_664');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final FixtureAvatarGateway gateway = FixtureAvatarGateway()
        ..multiPickCount = 3;

      // The default persona is bookable (schedule + services); no bio, no photo.
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.independentMaster
        ..bookingLinksMine = _masterLinks()
        ..masterBio = ''
        // Schedule done: an open-ended template, effective read derived from it.
        ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00');
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        extraOverrides: <Object>[
          imagePickGatewayProvider.overrideWithValue(gateway),
          mediaPickServiceProvider.overrideWithValue(
            MediaPickService(gateway, tempDir: () async => scratch),
          ),
        ],
      );
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      router.go(RouteNames.masterSetup);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await AppHarness.settle(tester);
      expect(
        _statusTitle(tester, _l10n(tester).setupHubReadyTitle),
        findsOneWidget,
        reason: 'both required tasks done → bookable before the optional ones',
      );

      // The hub list is lazy (800x600): scroll the card in, then tap it.
      Future<void> openTask(WidgetTester tester, String key) async {
        final Finder card = find.byKey(Key(key));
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
        await AppHarness.tapVisible(tester, card);
      }

      // Back on the hub once the task's card flips to its done [summary]. (A
      // bookable master's ring shows the ready medal, not «n з 5».)
      Future<void> backOnHub(String summary) async {
        await AppHarness.pumpUntilCondition(
          tester,
          () => AppHarness.location(router) == RouteNames.masterSetup,
          description: 'the task screen to pop back to the hub',
        );
        await AppHarness.settle(tester);
        await tester.pumpUntilFound(find.text(summary));
      }

      // ── 1. Фото профілю: pick → avatar POST → «Зберегти» → «Фото додано» ───
      await openTask(tester, 'hub-task-photo');
      await tester.pumpUntilFound(find.byKey(const Key('avatar-edit-badge')));
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('avatar-edit-badge')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('image-source-gallery')),
      );
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => fb.mediaAvatarUploadCalls == 1,
        description: 'the avatar POST to reach the fake backend',
      );
      final String avatarUpdated = _l10n(tester).avatarUpdated;
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => find.text(avatarUpdated).evaluate().isNotEmpty,
        description: 'the «Фото оновлено» snack',
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('btn-save-personal')),
      );
      await backOnHub(_l10n(tester).setupHubSummaryPhoto);
      expect(
        fb.patchProfileCalls,
        0,
        reason: 'an unchanged name sends no PATCH',
      );
      expect(find.text(_l10n(tester).setupHubSummaryPhoto), findsOneWidget);

      // ── 2. Про себе: bio → «Зберегти» → PATCH carries the bio ──────────────
      await openTask(tester, 'hub-task-about');
      await tester.pumpUntilFound(find.byKey(const Key('field-bio')));
      await _enter(tester, 'field-bio', _kBio);
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('btn-save-personal')),
      );
      await backOnHub(_kBio);
      expect(fb.patchProfileCalls, 1);
      expect(
        fb.lastPatchBody?['bio'],
        _kBio,
        reason: 'the PATCH carries the typed bio',
      );

      // ── 3. Портфоліо: pick 3 → «3/30» → «Зберегти» → «3 фото», 5 з 5 ───────
      await openTask(tester, 'hub-task-portfolio');
      await tester.pumpUntilFound(
        find.byKey(const Key('portfolio-task-empty')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('portfolio-task-empty')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('image-source-gallery')),
      );
      final String threeOfMax = _l10n(
        tester,
      ).portfolioLabelWithCount(3, kPortfolioMaxPhotos);
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => find.text(threeOfMax).evaluate().isNotEmpty,
        description: 'the «3/30» portfolio label',
      );
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => fb.portfolioUploadUris.length == 3,
        description: 'the three portfolio POSTs',
      );
      final Finder pendingTiles = find.byWidgetPredicate(
        (Widget w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('portfolio-pending-'),
      );
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => pendingTiles.evaluate().isEmpty,
        description: 'the three pending tiles to settle into saved photos',
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('portfolio-done')),
      );
      final AppLocalizations l10n = _l10n(tester);
      await backOnHub(l10n.setupHubSummaryPortfolio(3));
      expect(find.text(l10n.setupHubSummaryPortfolio(3)), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('hub-status-title')),
        -200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('hub-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        _statusTitle(tester, l10n.setupHubAllDoneTitle),
        findsOneWidget,
        reason: 'all five tasks done',
      );

      // ── 4. A client opens the public profile: the bio + the 3 photos ───────
      router.go(RouteNames.masterMenu);
      await AppHarness.settle(tester);
      final Finder logoutRow = find.byKey(const Key('row-logout'));
      await tester.ensureVisible(logoutRow);
      await tester.pumpAndSettle();
      await tester.tap(logoutRow);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('btn-logout-confirm')));
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.login,
        description: 'logout to land on /login',
      );
      await AppHarness.settle(tester);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      router.go(RouteNames.masterPublicProfile(fb.masterRowId));
      await tester.pumpUntilFound(
        find.byKey(const Key('public-master-profile-about-tab')),
      );
      await AppHarness.settle(tester);
      expect(find.text(_kBio), findsOneWidget, reason: 'the saved bio shows');
      final Finder photos = find.byWidgetPredicate(
        (Widget w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('portfolio-photo-'),
      );
      await AppHarness.pumpUntilCondition(
        tester,
        () => tester.widgetList(photos).length == 3,
        description: 'the 3 picked photos on the public rail',
      );
    },
    timeout: const Timeout(Duration(seconds: 150)),
  );
}
