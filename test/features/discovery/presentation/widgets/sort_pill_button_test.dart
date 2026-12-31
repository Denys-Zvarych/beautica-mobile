// Search-page change (item 1) — widget tests for [SortPillButton].
//
// The sort control was made ICON-ONLY (the active sort label was moved out of
// the top bar into the sheet's checked row) so the «Результати» top bar never
// wraps to a second line when the active sort label is long. This pins:
//   • the control renders a single icon (swap_vert) and NO inline sort-label
//     Text — so the bar layout can never reflow on a long label;
//   • the active sort is still exposed to assistive tech via the Semantics
//     `value` (so a screen reader announces «Сортування: За рейтингом») —
//     the a11y affordance must NOT regress when the visible label is removed.
//
// Finders are key/type-based; the sort label is asserted only as the Semantics
// VALUE (resolved via the l10n getter), never as on-screen body text.

import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/sort_options_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/field_focus.dart';
import '../../../../helpers/pump_app.dart';

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(SortPillButton)));

void main() {
  testWidgets('label + faceSize: a slim pill with the short name, the full '
      'one still spoken (phase 759)', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpApp(
      Scaffold(
        body: Center(
          child: SortPillButton(
            activeSort: SearchSort.priceAsc,
            onSelected: (_) {},
            label: 'Дешевші',
            faceSize: 36,
          ),
        ),
      ),
    );
    final Finder button = find.byKey(const Key('results_sort_button'));
    // i18n-finder-ok: the test's own `label` argument, not UI copy
    expect(find.text('Дешевші'), findsOneWidget);
    expect(tester.getSize(button).height, 48);
    expect(tester.getSize(button).width, greaterThan(48));
    expect(
      tester
          .getSize(
            find.descendant(of: button, matching: find.byType(Container)),
          )
          .height,
      36,
    );
    final SemanticsNode node = tester.getSemantics(button);
    expect(node.label, _l10n(tester).searchSortButtonLabel);
    expect(node.value, _l10n(tester).searchSortPriceAsc);
    handle.dispose();
  });

  testWidgets('without them the button stays the 48 dp square (phase 759)', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: Center(
          child: SortPillButton(
            activeSort: SearchSort.priceAsc,
            onSelected: (_) {},
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byKey(const Key('results_sort_button'))),
      const Size(48, 48),
    );
  });

  test('label and faceSize come only together (phase 759)', () {
    expect(
      () => SortPillButton(
        activeSort: SearchSort.priceAsc,
        onSelected: (_) {},
        label: 'x',
      ),
      throwsAssertionError,
    );
  });

  testWidgets('renders icon-only — a swap_vert icon and NO inline sort label', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: SortPillButton(
          activeSort: SearchSort.ratingDesc,
          onSelected: (_) {},
        ),
      ),
    );

    final l10n = _l10n(tester);

    // The control is keyed and present.
    expect(find.byKey(const Key('results_sort_button')), findsOneWidget);
    // It renders the swap-vert icon …
    expect(find.byIcon(Icons.swap_vert_rounded), findsOneWidget);
    // … and does NOT render the active sort label as inline body Text (the
    // label lives in the sheet, not the bar — item 1).
    expect(
      find.text(l10n.searchSortRatingDesc),
      findsNothing,
      reason:
          'the active sort label must NOT render inline in the icon-only '
          'control — only inside the sort sheet.',
    );
  });

  testWidgets('exposes the active sort via the Semantics value', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: SortPillButton(
          activeSort: SearchSort.priceAsc,
          onSelected: (_) {},
        ),
      ),
    );

    final l10n = _l10n(tester);

    // The Semantics node carries the active sort label as its accessible value
    // (button label + value «Сортування: Спочатку дешевші»), so a screen reader
    // still announces the ordering even though it is not drawn inline.
    final SemanticsNode node = tester.getSemantics(
      find.byKey(const Key('results_sort_button')),
    );
    expect(node.value, equals(l10n.searchSortPriceAsc));
    expect(
      node.label,
      equals(l10n.searchSortButtonLabel),
      reason: 'the control keeps its accessible button label',
    );
  });

  testWidgets('the keyboard does not come back after the sheet (778 D9)', (
    tester,
  ) async {
    const Key field = Key('other_field');
    await tester.pumpApp(
      Scaffold(
        body: Column(
          children: <Widget>[
            const TextField(key: field),
            SortPillButton(activeSort: SearchSort.priceAsc, onSelected: (_) {}),
          ],
        ),
      ),
    );
    await tester.enterText(find.byKey(field), 'ма');
    await tester.pump();
    expect(fieldHasFocus(tester, find.byKey(field)), isTrue);

    await tester.tap(find.byKey(const Key('results_sort_button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(Key('sort_option_${SearchSort.priceDesc.name}')),
    );
    await tester.pumpAndSettle();

    expect(fieldHasFocus(tester, find.byKey(field)), isFalse);
  });
}
