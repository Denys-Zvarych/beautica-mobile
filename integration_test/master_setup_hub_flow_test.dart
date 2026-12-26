// E2E — Phases 663 / 666: the INDEPENDENT_MASTER setup hub `/master/setup`.
//
// Cases (fake backend, real router + real providers):
//   1. Register an INDEPENDENT_MASTER → «Готово» → done_to_app → hub 0 of 4
//      (four cards, one «Що залишилось» line).
//   2. «Графік» card → quick-fill → «Постійно» → Save → back on the hub,
//      Графік done, «1 з 2».
//   3. «Послуги» card → category → include a type → 60 min chip → price →
//      save → hub bookable: the compact booking-link row.
//   4. Copy → the clipboard holds the link → «Перейти до профілю» →
//      /master/profile (the one CTA in every state, phase 666).
//   5. «Пізніше» from 0 of 4 → /master/profile.
//   6. A plain sign-in of the same master lands on /master/profile, not the hub
//      (AUTH-39); the home shows NO setup card and the settings tab NO
//      `row-setup-profile` (DC-Q / MAS-54; «Пізніше» also leaves a clean home).
//   7. Phases 664 / 666 — a BOOKABLE master finishes the optional tasks:
//      «Фото» (avatar POST → half segment) → about (bio PATCH) → «Фото» again
//      (pick 3 work photos) → hub «Фото» done, 4 of 4; a client then sees the
//      bio + 3 photos on the public master profile.
//
// Headless: `flutter test integration_test/master_setup_hub_flow_test.dart
// -d flutter-tester` (native picker replaced by `FixtureAvatarGateway`).
//
// KEY POLICY: every finder is a source Key; copy is read from
// AppLocalizations, never re-typed. Scroll first; settled end states only —
// no animation-timing asserts (integration_test/ rule 2026-12-04).

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/config/app_config.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/image_pick_gateway.dart';
import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/share/clipboard_service.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/fake_media_cache.dart';
import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import '../test/helpers/velvet_snack_matchers.dart';
import 'support/app_harness.dart';
import 'support/portfolio_flow_support.dart' show pfOpenPortfolioTab;
import 'support/fake_clipboard_service.dart';
import 'support/fixture_avatar_gateway.dart';

const String _slug = 'olena-koval-x7k2';
const String _typeId = 'type-nails-gel';
const String _kBio = 'Манікюр і педикюр, 5 років досвіду';
const String _kInstagram = 'olena_nails_kyiv';

/// Delegates to [FixtureAvatarGateway] but can hold `compress` open: the native
/// JPEG re-encode is the multi-second gap between the gallery pick and the
/// first tile (phase 666 D9). Settled-state probe only — no timing asserts.
final class _GatedGateway implements ImagePickGateway {
  _GatedGateway(this.inner);

  final FixtureAvatarGateway inner;

  /// While set, every `compress` waits for it.
  Completer<void>? hold;
  int compressCalls = 0;

  @override
  Future<String?> pickImage(
    MediaPickSource source, {
    required int maxDimension,
  }) => inner.pickImage(source, maxDimension: maxDimension);

  @override
  Future<List<String>> pickMultiImage({
    required int maxDimension,
    required int limit,
  }) => inner.pickMultiImage(maxDimension: maxDimension, limit: limit);

  @override
  Future<String?> cropImage(
    String sourcePath, {
    required MediaSpec spec,
    required int quality,
    CropLabels? labels,
  }) =>
      inner.cropImage(sourcePath, spec: spec, quality: quality, labels: labels);

  @override
  Future<String?> compress(
    String sourcePath,
    String targetPath, {
    required int maxWidth,
    required int maxHeight,
    required int quality,
    required bool keepExif,
  }) async {
    compressCalls++;
    final Completer<void>? h = hold;
    if (h != null) await h.future;
    return inner.compress(
      sourcePath,
      targetPath,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      quality: quality,
      keepExif: keepExif,
    );
  }

  @override
  Future<List<String>> retrieveLostData() => inner.retrieveLostData();
}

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

/// The ring's centre reads «[done] з 4» (copy from l10n, finder scoped to the
/// ring).
Finder _ringCount(WidgetTester tester, int done) => find.descendant(
  of: find.byKey(const Key('hub-ring')),
  matching: find.text(_l10n(tester).setupHubRingCount(done, 4)),
);

/// The one «what is left» line under the ring (not-bookable states only).
Finder _statusText(String text) => find.byWidgetPredicate(
  (Widget w) =>
      w is Text && w.key == const Key('hub-status-body') && w.data == text,
);

/// The bookable hub's compact link row.
final Finder _compactLink = find.byKey(const Key('booking-link-compact'));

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

      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('hub-task-schedule')),
      );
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
    'register → hub 0/4 → schedule quick-fill → services → bookable with the '
    'compact booking link → copy → «Перейти до профілю»',
    (tester) async {
      final FakeBackend fb = _freshMasterBackend();
      final FakeClipboardService clipboard = FakeClipboardService();
      final GoRouter router = await _registerIntoHub(tester, fb, clipboard);

      // ── 1. The hub, nothing done ───────────────────────────────────────────
      expect(find.byKey(const Key('hub-ring')), findsOneWidget);
      await tester.pumpUntilFound(_ringCount(tester, 0));
      expect(_statusText(_l10n(tester).setupHubNotReadyBoth), findsOneWidget);
      expect(find.byKey(const Key('hub-status-title')), findsNothing);
      for (final String task in <String>[
        'schedule',
        'services',
        'photos',
        'about',
      ]) {
        expect(find.byKey(Key('hub-task-$task')), findsOneWidget);
      }
      expect(find.byKey(const Key('hub-later')), findsOneWidget);
      expect(find.byKey(const Key('hub-profile')), findsOneWidget);
      expect(find.byKey(const Key('hub-next')), findsNothing);
      expect(find.byKey(const Key('hub-calendar')), findsNothing);

      // ── 2. Schedule: quick-fill → «Постійно» → Save → back on the hub ──────
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('hub-task-schedule')),
      );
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
        _statusText(_l10n(tester).setupHubNotReadyServices),
        findsOneWidget,
        reason: 'one required task still open → not ready',
      );

      // ── 3. Services: category → type → 60 min chip → price → save ─────────
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('hub-task-services')),
      );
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
      await tester.pumpUntilFound(_compactLink);
      // Settled end state: the status block's swap has finished.
      await AppHarness.settle(tester);
      final AppLocalizations l10n = _l10n(tester);
      // The caption sits ABOVE the compact card (its own key).
      final Finder caption = find.byKey(const Key('hub-booking-link-caption'));
      expect(caption, findsOneWidget);
      expect(tester.widget<Text>(caption).data, l10n.setupHubReadyTitle);
      expect(
        tester.getBottomLeft(caption).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const Key('hub-booking-link'))).dy,
        ),
      );
      expect(find.byKey(const Key('hub-status-body')), findsNothing);
      expect(find.byKey(const Key('hub-profile')), findsOneWidget);
      expect(find.byKey(const Key('hub-calendar')), findsNothing);
      expect(find.byKey(const Key('hub-next')), findsNothing);
      expect(find.byKey(const Key('hub-later')), findsNothing);

      // ── 4. The compact link row: copy → clipboard → «Перейти до профілю» ───
      final Finder card = find.byKey(const Key('hub-booking-link'));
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

      await AppHarness.tapVisible(tester, find.byKey(const Key('hub-profile')));
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterProfile,
        description: 'the hub CTA to open the master profile',
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.masterProfile);
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'zero state (not bookable): «Пізніше» shown, «Перейти до профілю» leaves '
    'to /master/profile',
    (tester) async {
      // ── Zero state ────────────────────────────────────────────────────────
      final FakeBackend fb = _freshMasterBackend();
      final GoRouter router = await _registerIntoHub(
        tester,
        fb,
        FakeClipboardService(),
      );
      await tester.pumpUntilFound(_ringCount(tester, 0));
      expect(find.byKey(const Key('hub-later')), findsOneWidget);
      await AppHarness.tapVisible(tester, find.byKey(const Key('hub-profile')));
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterProfile,
        description: 'the zero-state CTA to open the master profile',
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(router, RouteNames.masterProfile);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'partial state (schedule only, not bookable): 1 of 4, «Пізніше» shown, '
    '«Перейти до профілю» leaves to /master/profile',
    (tester) async {
      final FakeBackend partial = _freshMasterBackend()
        ..currentRole = UserRole.independentMaster
        ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00');
      final GoRouter r2 = await AppHarness.boot(tester, partial);
      await AppHarness.loginAs(tester, partial, UserRole.independentMaster);
      r2.go(RouteNames.masterSetup);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await tester.pumpUntilFound(_ringCount(tester, 1));
      await AppHarness.settle(tester);
      expect(
        _statusText(_l10n(tester).setupHubNotReadyServices),
        findsOneWidget,
        reason: 'not bookable',
      );
      // «Пізніше» is registration-only (fromRegistration), absent on a re-open.
      expect(find.byKey(const Key('hub-later')), findsNothing);
      expect(_compactLink, findsNothing);
      await AppHarness.tapVisible(tester, find.byKey(const Key('hub-profile')));
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(r2) == RouteNames.masterProfile,
        description: 'the partial-state CTA to open the master profile',
      );
      await AppHarness.settle(tester);
      AppHarness.expectLocation(r2, RouteNames.masterProfile);
    },
    timeout: const Timeout(Duration(seconds: 90)),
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
    'bookable master: «Фото» (avatar) → about → «Фото» (pick 3) → all four '
    'done; a client sees the bio + 3 photos',
    (tester) async {
      MediaConfig.debugAllowedHosts = <String>{'media.test'};
      debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
      addTearDown(() {
        debugMediaCacheManager = null;
        MediaConfig.debugAllowedHosts = null;
      });
      final Directory scratch = Directory.systemTemp.createTempSync('hub_664');
      addTearDown(() => scratch.deleteSync(recursive: true));
      final FixtureAvatarGateway fixture = FixtureAvatarGateway()
        ..multiPickCount = 3;
      final _GatedGateway gateway = _GatedGateway(fixture);

      // The default persona is bookable (schedule + services); no bio, no photo.
      final FakeBackend fb = FakeBackend(wirePortfolio: true)
        ..currentRole = UserRole.independentMaster
        ..bookingLinksMine = _masterLinks()
        ..masterBio = ''
        ..masterInstagram = null
        // Schedule done: an open-ended template, effective read derived from it.
        ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00');
      final GoRouter router = await AppHarness.boot(
        tester,
        fb,
        mountUploadPill: true,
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
        _compactLink,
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

      // Back on the hub once [text] shows (a done summary or a caption). (A
      // bookable master's ring shows the ready medal, not «n з 4».)
      Future<void> backOnHub(String text) async {
        await AppHarness.pumpUntilCondition(
          tester,
          () => AppHarness.location(router) == RouteNames.masterSetup,
          description: 'the task screen to pop back to the hub',
        );
        await AppHarness.settle(tester);
        await tester.pumpUntilFound(find.text(text));
      }

      // ── 1. «Фото»: avatar pick → POST → «Зберегти» → half segment ──────────
      await openTask(tester, 'hub-task-photos');
      await tester.pumpUntilFound(find.byKey(const Key('avatar-edit-badge')));
      // The merged page: avatar on top, work-photo grid below, NO name field.
      expect(find.byKey(const Key('photos-avatar-row')), findsOneWidget);
      expect(find.byKey(const Key('portfolio-task-empty')), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.byKey(const Key('btn-change-name')), findsNothing);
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
      await AppHarness.tapVisible(tester, find.byKey(const Key('photos-done')));
      // Avatar only → «Фото» is HALF done: not counted, the card names what
      // is missing.
      await backOnHub(_l10n(tester).setupHubTaskPhotosNeedWorks);
      expect(fb.patchProfileCalls, 0, reason: 'the avatar saves on pick');

      // ── 2. Про себе: bio → «Зберегти» → PATCH carries the bio ──────────────
      await openTask(tester, 'hub-task-about');
      await tester.pumpUntilFound(find.byKey(const Key('field-bio')));
      await _enter(tester, 'field-bio', _kBio);
      // Phase 667: the optional Instagram field rides the same PATCH.
      await _enter(tester, 'field-instagram', _kInstagram);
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
      expect(
        fb.lastPatchBody?['instagram'],
        _kInstagram,
        reason: 'the about save sends the typed Instagram handle (MAS-51)',
      );
      expect(fb.masterInstagram, _kInstagram);

      // Reopen «Про себе»: the handle is prefilled from the saved profile.
      String fieldText(WidgetTester t) => t
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('field-instagram')),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text;
      await openTask(tester, 'hub-task-about');
      await tester.pumpUntilFound(find.byKey(const Key('field-instagram')));
      expect(fieldText(tester), _kInstagram, reason: 'prefilled on reopen');

      // M679 (D2) — Settings «Особисті дані» (same profile) now hosts the
      // Instagram field, with the same saved handle (no «Контакти» screen).
      router.go(RouteNames.masterEditPersonal);
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterEditPersonal,
        description: 'Settings «Особисті дані»',
      );
      await tester.pumpUntilFound(find.byKey(const Key('field-instagram')));
      await AppHarness.settle(tester);
      expect(
        fieldText(tester),
        _kInstagram,
        reason: 'same handle in Settings «Особисті дані»',
      );
      router.go(RouteNames.masterSetup);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await AppHarness.settle(tester);

      // ── 3. «Фото» again: pick 3 → «3 з 30» → «Зберегти» → «Фото» done ─────
      await openTask(tester, 'hub-task-photos');
      await tester.pumpUntilFound(
        find.byKey(const Key('portfolio-task-empty')),
      );
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('portfolio-task-empty')),
      );
      // Hold the native re-encode open: the pill must already be up (MED-35 /
      // MED-49, D9) while NO tile exists yet.
      gateway
        ..compressCalls = 0
        ..hold = Completer<void>();
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('image-source-gallery')),
      );
      await AppHarness.pumpUntilRealAsync(
        tester,
        () => gateway.compressCalls > 0,
        description: 'the first compress to start (and block)',
      );
      await tester.pump();
      expect(
        find.byKey(PhotoUploadPill.pillKey),
        findsOneWidget,
        reason: 'the pill shows on the pick frame, before compression ends',
      );
      expect(fb.portfolioUploadUris, isEmpty, reason: 'nothing uploaded yet');
      gateway.hold!.complete();
      final String threeOfMax = _l10n(
        tester,
      ).setupHubPhotosWorksCount(3, kPortfolioMaxPhotos);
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
      // Setup photos look exactly like the profile portfolio: the rail's
      // rounded tile + well (never square), settled end state only.
      final ClipRRect tileClip = tester.widget<ClipRRect>(
        find
            .descendant(
              of: find.byType(PortfolioTile).first,
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(
        tileClip.borderRadius,
        BorderRadius.circular(VelvetRadii.snackIcon),
      );
      expect(
        tester
            .widget<NeumorphicInset>(
              find.descendant(
                of: find.byKey(const Key('portfolio-add-tile')),
                matching: find.byType(NeumorphicInset),
              ),
            )
            .radius,
        VelvetRadii.snackIcon,
      );
      await AppHarness.tapVisible(tester, find.byKey(const Key('photos-done')));
      final AppLocalizations l10n = _l10n(tester);
      await backOnHub(l10n.setupHubSummaryPhotos(3));
      expect(find.text(l10n.setupHubSummaryPhotos(3)), findsOneWidget);
      expect(_compactLink, findsOneWidget, reason: 'all four tasks done');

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
      await pfOpenPortfolioTab(tester, 'public-master-profile');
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

  testWidgets(
    'Instagram without a bio saves but leaves «Про себе» not done (MAS-49)',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.independentMaster
        ..bookingLinksMine = _masterLinks()
        ..masterBio = ''
        ..masterInstagram = null
        ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00');
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      router.go(RouteNames.masterSetup);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await AppHarness.settle(tester);

      final Finder card = find.byKey(const Key('hub-task-about'));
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
      await tester.pumpUntilFound(find.byKey(const Key('field-instagram')));
      await _enter(tester, 'field-instagram', _kInstagram);
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('btn-save-personal')),
      );
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterSetup,
        description: 'the about page to pop back to the hub',
      );
      await AppHarness.settle(tester);

      expect(fb.patchProfileCalls, 1);
      expect(fb.lastPatchBody?['instagram'], _kInstagram);
      expect(fb.lastPatchBody?.containsKey('bio'), isFalse);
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
      expect(
        find.descendant(
          of: card,
          matching: find.text(_l10n(tester).setupHubTaskAboutCaption),
        ),
        findsOneWidget,
        reason: 'Instagram never counts: the card still shows its caption',
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'a handle stored with «@» reopens once, and a typed «@handle» saves without it (MAS-51)',
    (tester) async {
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.independentMaster
        ..bookingLinksMine = _masterLinks()
        ..masterBio = ''
        ..masterInstagram = '@$_kInstagram'
        ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00');
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      router.go(RouteNames.masterSetup);
      await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
      await AppHarness.settle(tester);

      String fieldText() => tester
          .widget<EditableText>(
            find.descendant(
              of: find.byKey(const Key('field-instagram')),
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text;
      Future<void> openAbout() async {
        final Finder card = find.byKey(const Key('hub-task-about'));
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
        await tester.pumpUntilFound(find.byKey(const Key('field-instagram')));
        await AppHarness.settle(tester);
      }

      // The stored «@name» prefills WITHOUT the leading «@» (the field renders
      // its own «@» prefix, so a kept one reopened as «@ @name»).
      await openAbout();
      expect(fieldText(), _kInstagram, reason: 'stored @handle: no second @');

      // Type «@handle» and save: the PATCH carries it without the «@».
      const String typed = 'olena_new';
      await _enter(tester, 'field-instagram', '@$typed');
      await AppHarness.tapVisible(
        tester,
        find.byKey(const Key('btn-save-personal')),
      );
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.masterSetup,
        description: 'the about page to pop back to the hub',
      );
      await AppHarness.settle(tester);
      expect(fb.patchProfileCalls, 1);
      expect(fb.lastPatchBody?['instagram'], typed);

      // Reopen: the handle shows exactly once.
      await openAbout();
      expect(fieldText(), typed, reason: 'reopened: no leading @ in the text');
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets('a stored «@handle» leaves «Про себе» pristine: back and Save '
      'send no PATCH, no prompt, hub unchanged (MAS-51 dirty-check)', (
    tester,
  ) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.independentMaster
      ..bookingLinksMine = _masterLinks()
      ..masterBio = ''
      ..masterInstagram = '@$_kInstagram'
      ..seedUniformWeeklyTemplate(start: '09:00:00', end: '18:00:00');
    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
    router.go(RouteNames.masterSetup);
    await tester.pumpUntilFound(find.byKey(const Key('hub-ring')));
    await AppHarness.settle(tester);

    final Finder card = find.byKey(const Key('hub-task-about'));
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
    final String captionBefore = _l10n(tester).setupHubTaskAboutCaption;
    expect(
      find.descendant(of: card, matching: find.text(captionBefore)),
      findsOneWidget,
    );
    await AppHarness.tapVisible(tester, card);
    await tester.pumpUntilFound(find.byKey(const Key('field-instagram')));
    await AppHarness.settle(tester);

    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('btn-back-personal')),
    );
    await AppHarness.pumpUntilCondition(
      tester,
      () => AppHarness.location(router) == RouteNames.masterSetup,
      description: 'the about page to pop back to the hub',
    );
    await AppHarness.settle(tester);

    expect(find.byType(Dialog), findsNothing, reason: 'no unsaved prompt');
    expect(fb.patchProfileCalls, 0, reason: 'back without edits: no PATCH');
    expect(fb.masterInstagram, '@$_kInstagram', reason: 'stored value kept');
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
    expect(
      find.descendant(of: card, matching: find.text(captionBefore)),
      findsOneWidget,
      reason: 'the hub card is unchanged',
    );

    // «Зберегти» on the untouched form is the same no-op: a stored «@handle»
    // normalises to the prefilled text, so the dirty-check stays clean and
    // no PATCH goes out.
    await AppHarness.tapVisible(tester, card);
    await tester.pumpUntilFound(find.byKey(const Key('field-instagram')));
    await AppHarness.settle(tester);
    await AppHarness.tapVisible(
      tester,
      find.byKey(const Key('btn-save-personal')),
    );
    await AppHarness.pumpUntilCondition(
      tester,
      () => AppHarness.location(router) == RouteNames.masterSetup,
      description: 'the about page to pop back to the hub after Save',
    );
    await AppHarness.settle(tester);
    expect(fb.patchProfileCalls, 0, reason: 'pristine Save sends no PATCH');
    expect(fb.masterInstagram, '@$_kInstagram');
  }, timeout: const Timeout(Duration(seconds: 60)));
}
