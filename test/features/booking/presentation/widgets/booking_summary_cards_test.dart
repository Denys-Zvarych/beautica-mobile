// mobile-qa Part 3 — regression test for `BookingSummaryCards`' `dense`
// flag (`booking_summary_cards.dart`). `BookingConfirmScreen` now passes
// `dense: true` to tighten the address/date/time details card's internal
// spacing (was left at the roomy default). This pins that `dense: true`
// actually measurably shrinks the rendered card — i.e. the flag is really
// wired into the padding/section-rule/`BookingRecap` spacing, not merely
// threaded through as an inert constructor argument that never reaches any
// layout.
//
// Isolated via `showMasterCard: false` so `find.byType(NeumorphicCard)`
// matches exactly the ONE details card under test — `MasterStrip` (rendered
// when `showMasterCard: true`) is itself built on a `NeumorphicCard`, but it
// does not receive `dense` at all, so including it would both make the
// finder ambiguous (two cards) and dilute the height comparison with a card
// whose size is unrelated to this flag.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_recap.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_summary_cards.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/section_rule.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/shared/formatters/duration_minutes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const _kMaster = Master(
  id: 'master-1',
  firstName: 'Олена',
  lastName: 'Ковальчук',
  city: 'Київ',
  street: 'вул. Хрещатик',
  buildingNo: '22',
  avgRating: 4.8,
  reviewCount: 47,
  type: MasterType.independentMaster,
);

const _kService = MasterService(
  id: 'svc-1',
  serviceDefId: 'def-1',
  name: 'Манікюр з покриттям',
  durationMinutes: 90,
  priceMin: 500,
  priceDisplay: '500 ₴',
  category: 'NAILS',
);

// The clock of every case: the fixtures' own year, so no label carries one.
// future-date-ok: fixed date judged against the pinned clockProvider only.
final DateTime _kNow = DateTime.utc(2026, 7, 1);

void main() {
  testWidgets('fromMaster: another year reads with its year (778 D1)', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: SingleChildScrollView(
          child: BookingSummaryCards.fromMaster(
            master: _kMaster,
            service: _kService,
            // future-date-ok: fixed date judged against the pinned clockProvider only.
            start: DateTime.utc(2027, 3, 9, 8),
            now: _kNow,
            showMasterCard: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // i18n-finder-ok: the date label under test
    expect(find.text('вівторок, 9 березня 2027'), findsOneWidget);
  });

  group('BookingSummaryCards dense mode', () {
    Future<double> pumpDetailsCardHeight(
      WidgetTester tester, {
      required bool dense,
    }) async {
      await tester.pumpApp(
        Scaffold(
          body: SingleChildScrollView(
            child: BookingSummaryCards.fromMaster(
              master: _kMaster,
              now: _kNow,
              service: _kService,
              // future-date-ok: fixed instant read only for formatting and the pinned clock.
              start: DateTime.utc(2026, 7, 20, 11),
              showMasterCard: false,
              dense: dense,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Finder card = find.byType(NeumorphicCard);
      expect(card, findsOneWidget);
      return tester.getSize(card).height;
    }

    testWidgets('dense: true renders a measurably shorter details card than '
        'dense: false, for the identical booking data', (tester) async {
      final double denseHeight = await pumpDetailsCardHeight(
        tester,
        dense: true,
      );
      final double roomyHeight = await pumpDetailsCardHeight(
        tester,
        dense: false,
      );

      expect(
        denseHeight,
        lessThan(roomyHeight),
        reason:
            'dense:true tightens the card padding (VelvetSpacing.sm+4 vs '
            '.md), the two _SectionRule gaps, and the inter-row spacing '
            'before the "Час" row — if `dense` were only threaded through '
            'as an inert flag (e.g. forwarded to BookingRecap but never '
            'read by the card\'s own Padding/_SectionRule), both renders '
            'would come out the SAME height and this assertion would '
            'catch it.',
      );

      // Sanity bound: the compact-mode saving from `booking_summary_cards
      // .dart`'s own spacing constants is at least ~24dp (2 tightened
      // section rules alone save `2 * (VelvetSpacing.md -
      // (VelvetSpacing.sm + 2))` = `2 * (16 - 10)` = 12dp, plus the card's
      // own outer padding shrinks by `2 * (VelvetSpacing.md -
      // (VelvetSpacing.sm + 4))` = `2 * (16 - 12)` = 8dp, plus a further
      // 4dp from the pre-"Час" row gap — comfortably over 20dp total).
      // A trivial 1px difference (e.g. from float rounding rather than a
      // real spacing change) would fail this stricter bound while still
      // passing the plain `lessThan` above.
      expect(roomyHeight - denseHeight, greaterThan(20));
    });
  });

  // mobile-qa regression — `showBorder` pass-through. `BookingSummaryCards`
  // forwards its own `showBorder` param straight to the details
  // `NeumorphicCard`'s `showBorder`; this was wired but never exercised by
  // any test. Isolated via `showMasterCard: false` for the same reason as
  // the `dense` group above — the master card is itself built on a
  // `NeumorphicCard` that never receives `showBorder`, so including it would
  // make `find.byType(NeumorphicCard)` ambiguous.
  group('BookingSummaryCards showBorder pass-through', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required bool showBorder,
    }) => tester.pumpApp(
      Scaffold(
        body: BookingSummaryCards.fromMaster(
          master: _kMaster,
          now: _kNow,
          service: _kService,
          // future-date-ok: fixed instant read only for formatting and the pinned clock.
          start: DateTime.utc(2026, 7, 20, 11),
          showMasterCard: false,
          showBorder: showBorder,
        ),
      ),
    );

    testWidgets('showBorder: false (default, unset) does not reach the details '
        'NeumorphicCard', (tester) async {
      await pumpCard(tester, showBorder: false);
      await tester.pumpAndSettle();

      final Finder cardFinder = find.byType(NeumorphicCard);
      expect(cardFinder, findsOneWidget);
      final NeumorphicCard card = tester.widget<NeumorphicCard>(cardFinder);
      expect(
        card.showBorder,
        isFalse,
        reason:
            'BookingSummaryCards(showBorder: false) must not opt the '
            'details NeumorphicCard into the border.',
      );
    });

    testWidgets(
      'showBorder: true reaches the details NeumorphicCard and renders the '
      'hairline stroke',
      (tester) async {
        await pumpCard(tester, showBorder: true);
        await tester.pumpAndSettle();

        final Finder cardFinder = find.byType(NeumorphicCard);
        expect(cardFinder, findsOneWidget);
        final NeumorphicCard card = tester.widget<NeumorphicCard>(cardFinder);
        expect(
          card.showBorder,
          isTrue,
          reason:
              'BookingSummaryCards(showBorder: true) must forward showBorder '
              'straight through to the details NeumorphicCard.',
        );

        // Also confirm the border actually renders — not merely that the
        // flag reached the constructor argument.
        final DecoratedBox decoratedBox = tester.widget<DecoratedBox>(
          find
              .descendant(of: cardFinder, matching: find.byType(DecoratedBox))
              .first,
        );
        final BoxDecoration decoration =
            decoratedBox.decoration as BoxDecoration;
        expect(
          decoration.border,
          equals(Border.all(color: BrandColors.faint, width: 1)),
        );
      },
    );
  });

  // mobile-qa regression — `compactText` font-size reduction. The success
  // screen passes `compactText: true` (alongside `dense: true, showBorder:
  // true`) to shrink the address/date/time label→value rows a further notch
  // on top of `dense`'s spacing tightening. Pins the ACTUAL rendered
  // fontSize shrink — not merely that the flag threads through to
  // `_LabelledRow` as an inert constructor argument.
  //
  // Isolated via `showMasterCard: false` for the same reason as the `dense`
  // group above.
  group('BookingSummaryCards compactText', () {
    // Computed from the SAME fixture `start` passed to BookingSummaryCards,
    // via the real formatter — not a hardcoded literal — so this stays
    // correct even if `formatFullDate`'s output format changes.
    final String dateLabel = formatFullDate(
      // future-date-ok: fixed instant read only for formatting and the pinned clock.
      DateTime.utc(2026, 7, 20, 11),
      now: _kNow,
    );

    Future<double?> pumpDateValueFontSize(
      WidgetTester tester, {
      required bool compactText,
    }) async {
      await tester.pumpApp(
        Scaffold(
          body: BookingSummaryCards.fromMaster(
            master: _kMaster,
            now: _kNow,
            service: _kService,
            // future-date-ok: fixed instant read only for formatting and the pinned clock.
            start: DateTime.utc(2026, 7, 20, 11),
            showMasterCard: false,
            compactText: compactText,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final Text dateValue = tester.widget<Text>(find.text(dateLabel));
      return dateValue.style?.fontSize;
    }

    testWidgets(
      'compactText: true renders a smaller "Дата" value fontSize than '
      'compactText: false, for the identical booking data',
      (tester) async {
        final double? compactSize = await pumpDateValueFontSize(
          tester,
          compactText: true,
        );
        final double? roomySize = await pumpDateValueFontSize(
          tester,
          compactText: false,
        );

        expect(compactSize, isNotNull);
        expect(roomySize, isNotNull);
        expect(
          compactSize!,
          lessThan(roomySize!),
          reason:
              "compactText:true must shrink _LabelledRow's value text "
              '(12 -> 11) — if `compactText` were only forwarded to '
              'BookingRecap and never read by _LabelledRow itself, both '
              'renders would come out at the same 12.0 fontSize and this '
              'assertion would catch it.',
        );
        expect(roomySize, 12.0);
        expect(compactSize, 11.0);
      },
    );
  });

  // mobile-qa (calendar rework) — the `trailingAction` slot.
  //
  // The booking-success recap is the ONLY call site that supplies it; the
  // other four (both confirm screens, the salon success screen, «Деталі
  // запису») leave it null and must be visually untouched. The slot is
  // documented as "null renders nothing at all: no rule, no gap", and that
  // contract is invisible on the one screen that DOES pass an action — a
  // regression that always emitted the `SectionRule` would put a stray
  // hairline and a gap under the price recap on four other surfaces at once,
  // which no calendar test would ever see.
  group('BookingSummaryCards trailingAction slot', () {
    // Mirrors the booking-success recap's OWN call shape. Note the slot is
    // reachable only through the primary constructor — neither `fromMaster`
    // nor `fromSchedule` forwards it, which is why this group cannot reuse
    // the `fromMaster` helpers above.
    Future<int> pumpRuleCount(WidgetTester tester, {Widget? action}) async {
      await tester.pumpApp(
        Scaffold(
          body: SingleChildScrollView(
            child: BookingSummaryCards(
              showAddress: false,
              // future-date-ok: fixed instant read only for formatting and the pinned clock.
              dateLabel: formatFullDate(
                // future-date-ok: fixed instant read only for formatting.
                DateTime.utc(2026, 7, 20, 11),
                now: _kNow,
              ),
              timeLabel: formatTimeRange(
                // future-date-ok: fixed instant read only for formatting and the pinned clock.
                DateTime.utc(2026, 7, 20, 11),
                _kService.durationMinutes,
              ),
              singleSelection: BookingSelection(
                name: _kService.name,
                price: _kService.priceDisplay,
                duration: DurationMinutes.format(_kService.durationMinutes),
                durationMinutes: _kService.durationMinutes,
                priceMin: _kService.priceMin,
              ),
              dense: true,
              showBorder: true,
              compactText: true,
              trailingAction: action,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return find.byType(SectionRule).evaluate().length;
    }

    testWidgets(
      'a null trailingAction renders NOTHING — no extra SectionRule, no '
      'trailing gap (the contract every other call site relies on)',
      (tester) async {
        final int withoutAction = await pumpRuleCount(tester);
        final double withoutHeight = tester
            .getSize(find.byType(NeumorphicCard))
            .height;

        final int withAction = await pumpRuleCount(
          tester,
          action: const SizedBox(
            key: Key('trailing-action-under-test'),
            height: 42,
            width: 120,
          ),
        );
        final double withHeight = tester
            .getSize(find.byType(NeumorphicCard))
            .height;

        expect(
          find.byKey(const Key('trailing-action-under-test')),
          findsOneWidget,
          reason: 'a supplied action must actually render inside the card',
        );
        expect(
          withAction,
          withoutAction + 1,
          reason:
              'the action is separated by exactly ONE additional hairline — '
              'and the null case adds none',
        );
        expect(
          withHeight,
          greaterThan(withoutHeight),
          reason:
              'if the rule+gap were emitted unconditionally the two cards '
              'would be the same height and the null contract would be a lie',
        );
      },
    );
  });
}
