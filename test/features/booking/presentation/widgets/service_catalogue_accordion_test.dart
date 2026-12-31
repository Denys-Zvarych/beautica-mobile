// Widget + unit tests for the shared catalogue accordion
// (`lib/features/booking/presentation/widgets/service_catalogue_accordion.dart`),
// extracted from `ServiceSelectorSheet` and `SalonServiceSelectionScreen`'s
// former hand-copied implementations. Pins:
//   1. `CatalogueSelectionController` — toggle / isSelected / selectedCountAmong
//      / replaceAll, as a pure unit test (no widget tree).
//   2. `CatalogueCategorySection` row rendering (name / duration / price).
//   3. Tapping a row calls `onToggleService` with the row's id and the depth
//      check control flips to its "selected" face.
//   4. Tapping the header calls `onToggleExpand`; rows only build while
//      `expanded` is true (mirrors both screens' controlled-expansion
//      pattern — the section never toggles its own `expanded` flag).
//   5. `showCountBadges` gates BOTH the row-count badge and the "N selected"
//      badge — even when a selection exists (mobile-qa audit: the original
//      pass only ever tested the false path with zero selected, which can't
//      distinguish "badge hidden" from "badge never had anything to show").
//   6. Multi-category independence: two `CatalogueCategorySection`s sharing
//      ONE `CatalogueSelectionController` — toggling a row in one category
//      must never select/badge a sibling category (mobile-qa audit: the
//      original pass only ever mounted a single category, so this section's
//      own `_computeSelectedInGroup` scoping contract, documented on
//      `_CatalogueCategorySectionState`, went completely unexercised).

import 'package:beautica_mobile/features/booking/presentation/widgets/service_catalogue_accordion.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/name_with_hint.dart';
import 'package:beautica_mobile/core/widgets/size_reveal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const CatalogueRow _rowA = CatalogueRow(
  id: 'row-a',
  name: 'Класичний манікюр',
  categoryLabel: 'MANICURE',
  durationLabel: '1 год',
  priceLabel: '300 ₴',
);

const CatalogueRow _rowB = CatalogueRow(
  id: 'row-b',
  name: 'Педикюр',
  categoryLabel: 'PEDICURE',
  durationLabel: '2 год',
  priceLabel: '800 ₴',
);

const CatalogueCategoryGroup _group = CatalogueCategoryGroup(
  key: 'MANICURE',
  label: 'Манікюр',
  rows: <CatalogueRow>[_rowA, _rowB],
);

const CatalogueRow _rowC = CatalogueRow(
  id: 'row-c',
  name: 'Стрижка',
  categoryLabel: 'HAIRCUT',
  durationLabel: '30 хв',
  priceLabel: '200 ₴',
);

const CatalogueRow _rowD = CatalogueRow(
  id: 'row-d',
  name: 'Укладка',
  categoryLabel: 'HAIRCUT',
  durationLabel: '20 хв',
  priceLabel: '150 ₴',
);

// Two rows (not one) so this group's own row-COUNT badge reads "2" rather
// than "1" — disambiguates it from the "1 selected" badge the independence
// test below must prove never leaks in from a sibling category.
const CatalogueCategoryGroup _groupB = CatalogueCategoryGroup(
  key: 'HAIRCUT',
  label: 'Стрижка',
  rows: <CatalogueRow>[_rowC, _rowD],
);

String _semantics({
  required String label,
  required int count,
  required int selectedCount,
  required bool expanded,
}) => 'sem:$label:$count:$selectedCount:$expanded';

Key _tileKeyForId(String id) => Key('tile_$id');

/// Owns the `expanded` flag + selection controller the same way the two
/// production screens do: `CatalogueCategorySection` never mutates its own
/// `expanded` prop, so a harness (mirroring
/// `_SalonServiceSelectionScreenState` / `_ServiceSelectorSheetState`) is
/// needed to exercise the expand/collapse round trip.
class _Harness extends StatefulWidget {
  const _Harness({
    required this.onToggleExpand,
    this.showCountBadges = true,
    this.initiallyExpanded = false,
  });

  final VoidCallback onToggleExpand;
  final bool showCountBadges;
  final bool initiallyExpanded;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late bool _expanded = widget.initiallyExpanded;
  final CatalogueSelectionController _controller =
      CatalogueSelectionController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CatalogueCategorySection(
        category: _group,
        expanded: _expanded,
        selectedIdsListenable: _controller,
        onToggleExpand: () {
          widget.onToggleExpand();
          setState(() => _expanded = !_expanded);
        },
        onToggleService: _controller.toggleService,
        headerSemanticsLabel: _semantics,
        tileKeyForId: _tileKeyForId,
        headerVerticalPadding: 12,
        headerKey: const Key('header'),
        showCountBadges: widget.showCountBadges,
      ),
    );
  }
}

/// Two sibling `CatalogueCategorySection`s sharing ONE
/// `CatalogueSelectionController`, both permanently expanded — mirrors how
/// `ServiceSelectorSheet`/`SalonServiceSelectionScreen` lay out a real
/// multi-category catalogue. Exercises the section's own
/// `_computeSelectedInGroup`/`_handleSelectionChanged` scoping contract
/// (documented on `_CatalogueCategorySectionState`): a toggle inside one
/// category's rows must never bleed into a sibling section's selected-count
/// badge or row check-state, since both sections listen to the SAME
/// controller and must each filter to their own `category.rows` only.
class _MultiGroupHarness extends StatefulWidget {
  const _MultiGroupHarness();

  @override
  State<_MultiGroupHarness> createState() => _MultiGroupHarnessState();
}

class _MultiGroupHarnessState extends State<_MultiGroupHarness> {
  final CatalogueSelectionController _controller =
      CatalogueSelectionController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: <Widget>[
          CatalogueCategorySection(
            key: const Key('section-a'),
            category: _group,
            expanded: true,
            selectedIdsListenable: _controller,
            onToggleExpand: () {},
            onToggleService: _controller.toggleService,
            headerSemanticsLabel: _semantics,
            tileKeyForId: _tileKeyForId,
            headerVerticalPadding: 12,
            headerKey: const Key('header-a'),
          ),
          CatalogueCategorySection(
            key: const Key('section-b'),
            category: _groupB,
            expanded: true,
            selectedIdsListenable: _controller,
            onToggleExpand: () {},
            onToggleService: _controller.toggleService,
            headerSemanticsLabel: _semantics,
            tileKeyForId: _tileKeyForId,
            headerVerticalPadding: 12,
            headerKey: const Key('header-b'),
          ),
        ],
      ),
    );
  }
}

void main() {
  // Phase 470 — the copy hint on the shared catalogue tile.
  group('CatalogueServiceTile copy hint (phase 470)', () {
    Widget tile(String? hint) => Scaffold(
      body: CatalogueServiceTile(
        row: CatalogueRow(
          id: 'copy-60',
          name: 'Класичний масаж',
          categoryLabel: 'MASSAGE',
          durationLabel: '1 год',
          priceLabel: '500 ₴',
          hint: hint,
        ),
        selected: false,
        onToggle: () {},
      ),
    );

    testWidgets('a hint renders as a bidi-isolated « · {hint}» suffix', (
      tester,
    ) async {
      await tester.pumpApp(tile('1 год'));
      final AppLocalizations l10n = AppLocalizations.of(
        tester.element(find.byType(CatalogueServiceTile)),
      );
      final Text hint = tester.widget<Text>(
        find.byKey(const Key('service-name-hint')),
      );
      expect(hint.data, l10n.serviceNameHintSuffix('\u20681 год\u2069'));
      expect(
        hint.data,
        l10n.serviceNameHintSuffix(NameWithHint.isolate('1 год')),
      );
      // The name keeps its own test key on the name Text.
      expect(
        find.byKey(const Key('catalogue-service-name-copy-60')),
        findsOneWidget,
      );
    });

    testWidgets('no hint renders the plain one-line name Text', (tester) async {
      await tester.pumpApp(tile(null));
      expect(find.byKey(const Key('service-name-hint')), findsNothing);
      final Text name = tester.widget<Text>(
        find.byKey(const Key('catalogue-service-name-copy-60')),
      );
      expect(name.maxLines, 1);
      expect(name.overflow, TextOverflow.ellipsis);
    });

    testWidgets('a long name + hint survives 320 dp at text scale 2.0', (
      tester,
    ) async {
      await tester.pumpApp(
        Scaffold(
          body: CatalogueServiceTile(
            row: const CatalogueRow(
              id: 'copy-long',
              name: 'Класичний розслаблюючий масаж усього тіла з оліями',
              categoryLabel: 'MASSAGE',
              durationLabel: '1 год 30 хв',
              priceLabel: '1 500 ₴',
              hint: 'Ранковий авторський масаж з гарячим камінням',
            ),
            selected: true,
            onToggle: () {},
          ),
        ),
        width: 320,
        textScaleFactor: 2.0,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('service-name-hint')), findsOneWidget);
    });
  });

  group('CatalogueSelectionController', () {
    test('toggleService adds then removes an id', () {
      final controller = CatalogueSelectionController();
      addTearDown(controller.dispose);

      expect(controller.isSelected('svc-1'), isFalse);

      controller.toggleService('svc-1');
      expect(controller.isSelected('svc-1'), isTrue);
      expect(controller.value, <String>{'svc-1'});

      controller.toggleService('svc-1');
      expect(controller.isSelected('svc-1'), isFalse);
      expect(controller.value, isEmpty);
    });

    test('selectedCountAmong counts only the given ids', () {
      final controller = CatalogueSelectionController();
      addTearDown(controller.dispose);

      controller.toggleService('a');
      controller.toggleService('b');
      controller.toggleService('c');

      expect(controller.selectedCountAmong(<String>['a', 'b']), 2);
      expect(controller.selectedCountAmong(<String>['a', 'z']), 1);
      expect(controller.selectedCountAmong(<String>['x', 'y']), 0);
    });

    test('replaceAll swaps the whole selection set atomically', () {
      final controller = CatalogueSelectionController();
      addTearDown(controller.dispose);

      controller.toggleService('stale');
      controller.replaceAll(<String>{'fresh'});

      expect(controller.value, <String>{'fresh'});
      expect(controller.isSelected('stale'), isFalse);
    });
  });

  group('row rendering', () {
    testWidgets('shows each row\'s name, duration and price while expanded', (
      tester,
    ) async {
      await tester.pumpApp(
        _Harness(onToggleExpand: () {}, initiallyExpanded: true),
      );

      // `_rowA`/`_rowB`'s `name`/`durationLabel`/`priceLabel` are
      // hand-written fixture data above, not `AppLocalizations` copy —
      // `CatalogueRow.durationLabel`/`priceLabel` are documented
      // "pre-formatted ... always render as-is" and
      // `CatalogueCategorySection` echoes all three fields verbatim (no
      // internal formatting/locale lookup), so these literals are exactly
      // what the widget renders regardless of device locale.
      // i18n-finder-ok: see the fixture-data note above (`_rowA.name`).
      expect(find.text('Класичний манікюр'), findsOneWidget);
      // The price and duration render on a shared meta line
      // (`_CatalogueServiceTileState._metaLine`, mobile-perf/mobile-security
      // audit fix round 2, 2026-08-10) as a `Wrap` holding two independent
      // `Text` widgets — each figure is its own plain `Text`, so an exact
      // `find.text` would now match either one directly. `textContaining` is
      // kept anyway (not a weaker match than `find.text` here — both figures
      // are still asserted present, in the same tile) so this assertion
      // stays correct regardless of which of the two render strategies
      // (merged `Text.rich` vs. `Wrap` of plain `Text`s) the widget happens
      // to use.
      // i18n-finder-ok: see the fixture-data note above (`_rowA.durationLabel`).
      expect(find.textContaining('1 год'), findsOneWidget);
      // i18n-finder-ok: see the fixture-data note above (`_rowA.priceLabel`).
      expect(find.textContaining('300 ₴'), findsOneWidget);

      // i18n-finder-ok: see the fixture-data note above (`_rowB.name`).
      expect(find.text('Педикюр'), findsOneWidget);
      // i18n-finder-ok: see the fixture-data note above (`_rowB.durationLabel`).
      expect(find.textContaining('2 год'), findsOneWidget);
      // i18n-finder-ok: see the fixture-data note above (`_rowB.priceLabel`).
      expect(find.textContaining('800 ₴'), findsOneWidget);
    });

    testWidgets('the rows open through the shared SizeRevealBody', (
      tester,
    ) async {
      await tester.pumpApp(_Harness(onToggleExpand: () {}));

      expect(find.byType(SizeRevealBody), findsWidgets);
    });

    testWidgets('rows are absent while collapsed', (tester) async {
      await tester.pumpApp(_Harness(onToggleExpand: () {}));

      expect(find.byKey(const Key('tile_row-a')), findsNothing);
      expect(find.byKey(const Key('tile_row-b')), findsNothing);
    });
  });

  group('toggle', () {
    testWidgets(
      'tapping a row calls onToggleService with its id and flips the check '
      'control to the selected face',
      (tester) async {
        await tester.pumpApp(
          _Harness(onToggleExpand: () {}, initiallyExpanded: true),
        );

        expect(
          find.descendant(
            of: find.byKey(const Key('tile_row-a')),
            matching: find.byKey(const ValueKey<bool>(true)),
          ),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('tile_row-a')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('tile_row-a')),
            matching: find.byKey(const ValueKey<bool>(true)),
          ),
          findsOneWidget,
        );
        // The untouched sibling row stays deselected.
        expect(
          find.descendant(
            of: find.byKey(const Key('tile_row-b')),
            matching: find.byKey(const ValueKey<bool>(true)),
          ),
          findsNothing,
        );
      },
    );
  });

  group('expand / collapse', () {
    testWidgets(
      'tapping the header calls onToggleExpand; rows only build while '
      'expanded is true',
      (tester) async {
        int calls = 0;
        await tester.pumpApp(_Harness(onToggleExpand: () => calls++));

        expect(find.byKey(const Key('tile_row-a')), findsNothing);

        await tester.tap(find.byKey(const Key('header')));
        await tester.pumpAndSettle();

        expect(calls, 1);
        expect(find.byKey(const Key('tile_row-a')), findsOneWidget);
        expect(find.byKey(const Key('tile_row-b')), findsOneWidget);

        await tester.tap(find.byKey(const Key('header')));
        await tester.pumpAndSettle();

        expect(calls, 2);
        expect(find.byKey(const Key('tile_row-a')), findsNothing);
      },
    );
  });

  group('showCountBadges', () {
    testWidgets('renders the row-count badge when true', (tester) async {
      await tester.pumpApp(
        _Harness(onToggleExpand: () {}, showCountBadges: true),
      );

      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('renders no count badge when false', (tester) async {
      await tester.pumpApp(
        _Harness(onToggleExpand: () {}, showCountBadges: false),
      );

      expect(find.text('2'), findsNothing);
    });

    testWidgets(
      'renders the "N selected" badge alongside the count badge when true '
      'and a row is selected',
      (tester) async {
        await tester.pumpApp(
          _Harness(
            onToggleExpand: () {},
            initiallyExpanded: true,
            showCountBadges: true,
          ),
        );

        await tester.tap(find.byKey(const Key('tile_row-a')));
        await tester.pumpAndSettle();

        // "1" — the selected-count badge; "2" — the total-count badge.
        expect(find.text('1'), findsOneWidget);
        expect(find.text('2'), findsOneWidget);
      },
    );

    testWidgets(
      'hides the "N selected" badge (as well as the count badge) when '
      'false, even with a row selected',
      (tester) async {
        await tester.pumpApp(
          _Harness(
            onToggleExpand: () {},
            initiallyExpanded: true,
            showCountBadges: false,
          ),
        );

        await tester.tap(find.byKey(const Key('tile_row-a')));
        await tester.pumpAndSettle();

        expect(find.text('1'), findsNothing);
        expect(find.text('2'), findsNothing);
      },
    );
  });

  group('multi-category independence', () {
    testWidgets('toggling a service in one category does not select or badge a '
        'sibling category listening to the same controller', (tester) async {
      await tester.pumpApp(const _MultiGroupHarness());

      await tester.tap(find.byKey(const Key('tile_row-a')));
      await tester.pumpAndSettle();

      // The toggled row itself flips selected...
      expect(
        find.descendant(
          of: find.byKey(const Key('tile_row-a')),
          matching: find.byKey(const ValueKey<bool>(true)),
        ),
        findsOneWidget,
      );
      // ...its own section's untouched sibling row stays deselected...
      expect(
        find.descendant(
          of: find.byKey(const Key('tile_row-b')),
          matching: find.byKey(const ValueKey<bool>(true)),
        ),
        findsNothing,
      );
      // ...and the UNRELATED category's row is completely untouched — a
      // regression that shares selection state across sections instead of
      // scoping to `category.rows` would flip this too.
      expect(
        find.descendant(
          of: find.byKey(const Key('tile_row-c')),
          matching: find.byKey(const ValueKey<bool>(true)),
        ),
        findsNothing,
      );
      // The sibling section's own header never renders a "selected" badge
      // for a selection that happened in a DIFFERENT category — this is
      // the assertion that would catch `_computeSelectedInGroup` leaking
      // the whole controller's selection instead of filtering to its own
      // group's row ids.
      expect(
        find.descendant(
          of: find.byKey(const Key('header-b')),
          matching: find.text('1'),
        ),
        findsNothing,
      );
    });
  });

  group('CatalogueCategoryHeader.singleLine (phase 697)', () {
    const String longLabel =
        'Дуже довга назва категорії яка точно не вміститься в один рядок '
        'на вузькому екрані телефону';

    Future<Text> pumpHeader(WidgetTester tester, {bool? singleLine}) async {
      await tester.pumpApp(
        Scaffold(
          body: Column(
            children: <Widget>[
              singleLine == null
                  ? CatalogueCategoryHeader(
                      label: longLabel,
                      count: 1,
                      selectedCount: 0,
                      expanded: true,
                      onTap: () {},
                      semanticsLabel: 'sem',
                      verticalPadding: 14,
                    )
                  : CatalogueCategoryHeader(
                      label: longLabel,
                      count: 1,
                      selectedCount: 0,
                      expanded: true,
                      onTap: () {},
                      semanticsLabel: 'sem',
                      verticalPadding: 14,
                      singleLine: singleLine,
                    ),
            ],
          ),
        ),
        width: 320,
      );
      return tester.widget<Text>(find.text(longLabel));
    }

    testWidgets('default is one ellipsized line', (tester) async {
      final Text label = await pumpHeader(tester);
      expect(label.maxLines, 1);
      expect(label.overflow, TextOverflow.ellipsis);
    });

    testWidgets('false wraps and never cuts', (tester) async {
      await pumpHeader(tester, singleLine: true);
      final double oneLine = tester.getSize(find.text(longLabel)).height;

      final Text label = await pumpHeader(tester, singleLine: false);
      expect(label.maxLines, isNull);
      expect(label.overflow, isNull);
      expect(
        tester.getSize(find.text(longLabel)).height,
        greaterThan(oneLine * 1.5),
      );
    });
  });

  group('CatalogueCategoryHeader semantics (phase 697 R1)', () {
    for (final (String form, int selected, bool badges)
        in <(String, int, bool)>[
          ('plain', 0, true),
          ('with a selection', 2, true),
          ('with no badges', 0, false),
        ]) {
      testWidgets('$form: the label is the sentence alone, still tappable', (
        tester,
      ) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        int taps = 0;
        await tester.pumpApp(
          Scaffold(
            body: Column(
              children: <Widget>[
                CatalogueCategoryHeader(
                  key: const Key('header'),
                  label: 'Brows',
                  count: 3,
                  selectedCount: selected,
                  expanded: true,
                  onTap: () => taps++,
                  semanticsLabel: 'sentence',
                  verticalPadding: 14,
                  showCountBadges: badges,
                ),
              ],
            ),
          ),
        );

        final SemanticsNode node = tester.getSemantics(
          find.byKey(const Key('header')),
        );
        expect(node.label, 'sentence');
        expect(
          node,
          isSemantics(isButton: true, hasTapAction: true, isExpanded: true),
        );
        tester.semantics.tap(find.semantics.byLabel('sentence'));
        expect(taps, 1);
        handle.dispose();
      });
    }
  });
}
