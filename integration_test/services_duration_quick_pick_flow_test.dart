// E2E — Phase 662: duration quick-pick chips on the add-services rows.
//
// Journey (INDEPENDENT_MASTER, fake backend):
//   1. Login → /services/setup → expand NAILS → include one type.
//   2. The row's duration field is EMPTY (phase 472) — the chips are
//      tap-to-fill, never pre-selected.
//   3. Tap the 60 min chip (Key duration_quick_pick_60) → the field now reads
//      '60', exactly as if typed.
//   4. Enter price 500 → save → ONE bulk POST carrying durationMinutes 60.
//   5. Back on /services, the new service is listed.
//
// Chips are found by Key, scoped to the row (every included row renders the
// same chip keys). No copy is re-typed; no animation timing is asserted.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/pump_app.dart';
import 'support/app_harness.dart';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'INDEPENDENT_MASTER taps the 60 min duration chip on a new setup row, '
    'saves, and the bulk POST carries durationMinutes 60',
    (tester) async {
      // A NAILS type the seeded master does not own yet.
      const String typeId = 'type-nails-gel';

      final fb = FakeBackend()..bulkCreatePersists = true;
      final GoRouter router = await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
      AppHarness.expectLocation(router, RouteNames.masterProfile);

      router.go(RouteNames.serviceSetup);

      final Finder nailsChip = find.byKey(const ValueKey<String>('cat_NAILS'));
      await tester.pumpUntilFound(nailsChip.hitTestable());
      await tester.tap(nailsChip);

      final Finder row = find.byKey(const Key('setup_row_$typeId'));
      await tester.pumpUntilFound(row);

      // Scroll first, then wait for a real hit target: the cards animate and
      // hitTestWarningShouldBeFatal is armed in AppHarness.boot.
      final Finder toggle = find.byKey(const Key('setup_row_toggle_$typeId'));
      await tester.ensureVisible(toggle);
      await tester.pumpUntilFound(toggle.hitTestable());
      await tester.tap(toggle);

      final Finder durationField = find.descendant(
        of: row,
        matching: find.byKey(const Key('service-setup-duration')),
      );
      final Finder priceField = find.descendant(
        of: row,
        matching: find.byKey(const Key('pricing-fixed-amount')),
      );
      final Finder chip60 = find.descendant(
        of: row,
        matching: find.byKey(const Key('duration_quick_pick_60')),
      );
      await tester.pumpUntilFound(durationField);
      await tester.pumpUntilFound(priceField);
      await tester.pumpUntilFound(chip60);

      // ── The field starts empty (M472): chips fill on tap, never pre-fill ──
      String durationText() => tester
          .widget<EditableText>(
            find.descendant(
              of: durationField,
              matching: find.byType(EditableText),
            ),
          )
          .controller
          .text;
      expect(
        durationText(),
        isEmpty,
        reason: 'phase 472: a new row starts with an EMPTY duration',
      );
      // Control: all five chips render on the included row, so the tap below
      // is on a real chip and not on a lone stray widget.
      for (final int m in <int>[30, 45, 60, 90, 120]) {
        expect(
          find.descendant(
            of: row,
            matching: find.byKey(Key('duration_quick_pick_$m')),
          ),
          findsOneWidget,
          reason: 'chip $m must render on the included row',
        );
      }

      // ── Tap the chip → the field reads 60 ─────────────────────────────────
      // The setup list ends above the footer (a Column sibling, not an
      // overlay), so no row is ever hidden by it. A one-shot ensureVisible
      // can still miss because the row's reveal is still growing; scroll
      // until the chip is a real hit target instead.
      final Finder listScrollable = find
          .ancestor(of: chip60, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        chip60.hitTestable(),
        120,
        scrollable: listScrollable,
      );
      await tester.pumpUntilFound(chip60.hitTestable());
      await tester.tap(chip60);
      await tester.pump();
      expect(
        durationText(),
        '60',
        reason: 'a chip tap must type its minutes into the duration field',
      );

      await tester.enterText(priceField, '500');
      await tester.pump();

      // ── Save ──────────────────────────────────────────────────────────────
      final Finder saveBtn = find.byKey(const Key('btn-setup-save'));
      await tester.pumpUntilFound(saveBtn.hitTestable());
      await tester.tap(saveBtn);

      await AppHarness.pumpUntilCondition(
        tester,
        () => fb.bulkCreateCalls >= 1,
        description:
            'the bulk POST to reach the fake backend — if it never does, the '
            'save was blocked CLIENT-SIDE (chip-filled duration not accepted '
            'by _assemble, or the row was never included)',
      );
      expect(fb.bulkCreateCalls, 1, reason: 'exactly one bulk create');

      final List<dynamic>? items = fb.lastBulkItems;
      expect(items, isNotNull);
      expect(items, hasLength(1));
      final Map<String, dynamic> item = (items!.single as Map)
          .cast<String, dynamic>();
      expect(item['serviceTypeId'], typeId);
      expect(
        item['durationMinutes'],
        60,
        reason: 'the chip-filled duration must reach the wire as an int',
      );
      expect(item['priceType'], 'FIXED');
      expect(item['price'], 500);

      // ── Back on the list, the new service is present ──────────────────────
      await AppHarness.pumpUntilCondition(
        tester,
        () => AppHarness.location(router) == RouteNames.services,
        description: 'the setup screen to leave back to /services after save',
      );
      final Finder newCard = find.byWidgetPredicate((Widget w) {
        final Key? k = w.key;
        return k is ValueKey<String> &&
            k.value.startsWith('service_card_assign-bulk-');
      });
      // Sections start collapsed: expand NAILS (the fake files bulk-created
      // services under it), then the new card must mount.
      final Finder nailsSection = find.byKey(
        const Key('category_section_NAILS'),
      );
      await tester.pumpUntilFound(nailsSection.hitTestable());
      await tester.tap(nailsSection);
      await tester.pumpUntilFound(newCard);
      expect(
        newCard,
        findsOneWidget,
        reason: 'the newly created service must be listed on /services',
      );

      // The card's staggered entrance arms a `Future.delayed(appearDelay)` in
      // initState. Under the host tier's fake clock a timer still pending when
      // the body returns fails the run ("A Timer is still pending"), so wait
      // until the card's outer entrance fade has completed before ending.
      final Finder newCardFade = find
          .descendant(of: newCard, matching: find.byType(FadeTransition))
          .first;
      await AppHarness.pumpUntilCondition(
        tester,
        () => tester.widget<FadeTransition>(newCardFade).opacity.isCompleted,
        description: 'the new service card entrance to finish',
      );
    },
    timeout: const Timeout(Duration(seconds: 45)),
  );
}
