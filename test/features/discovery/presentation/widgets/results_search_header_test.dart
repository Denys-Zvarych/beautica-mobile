// Phase 761 — the fixed header of the results page.

import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/locality_tap_row.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/results_search_header.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/sort_options_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/overflow_guard.dart';

/// Records what the header asked its host to do.
class _Calls {
  int filter = 0;
  int back = 0;
  int place = 0;
  final List<String> submitted = <String>[];
}

const List<Key> _targets = <Key>[
  Key('results_back_button'),
  Key('search_query_field'),
  Key('results_filter_button'),
  Key('results_place'),
  Key('results_date'),
  Key('results_sort_button'),
];

/// Host owning the chips, so one can be removed like on the screen.
class _Host extends StatefulWidget {
  const _Host({
    required this.controller,
    required this.calls,
    this.sort = SearchSort.ratingDesc,
    this.count = 0,
    this.place,
    this.chips = const <String>[],
  });

  final TextEditingController controller;
  final _Calls calls;
  final SearchSort sort;
  final int count;
  final String? place;
  final List<String> chips;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late final List<String> _chips = <String>[...widget.chips];

  @override
  Widget build(BuildContext context) => ResultsSearchHeader(
    queryController: widget.controller,
    onQueryChanged: (_) => setState(() {}),
    onQuerySubmitted: (String v) {
      // The screen's rule: a too short text starts nothing.
      if (v.trim().length >= 3) widget.calls.submitted.add(v);
    },
    onQueryCleared: () => setState(widget.controller.clear),
    onQueryFocusChange: (_) {},
    placeLabel: widget.place,
    onPickPlace: () => widget.calls.place++,
    onClearPlace: () {},
    activeSort: widget.sort,
    onSort: (_) {},
    filterChips: <ResultsFilterChip>[
      for (final String c in _chips)
        (id: c, label: c, onRemove: () => setState(() => _chips.remove(c))),
    ],
    activeFilterCount: widget.count,
    onBack: () => widget.calls.back++,
    onFilter: () => widget.calls.filter++,
  );
}

Future<(_Calls, TextEditingController)> _pump(
  WidgetTester tester, {
  double width = 360,
  double scale = 1,
  SearchSort sort = SearchSort.ratingDesc,
  int count = 0,
  String? place,
  List<String> chips = const <String>[],
}) async {
  await tester.binding.setSurfaceSize(Size(width, 640));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final _Calls calls = _Calls();
  final TextEditingController controller = TextEditingController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('uk'),
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: _Host(
            controller: controller,
            calls: calls,
            sort: sort,
            count: count,
            place: place,
            chips: chips,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (calls, controller);
}

/// The 48 dp box that takes the tap of [key].
Rect _target(WidgetTester tester, Key key) {
  final Finder finder = find.byKey(key);
  if (key == const Key('search_query_field')) {
    return tester.getRect(
      find.ancestor(of: finder, matching: find.byType(TextFieldTapRegion)).last,
    );
  }
  if (key == const Key('results_place') || key == const Key('results_date')) {
    return tester.getRect(
      find.ancestor(of: finder, matching: find.byType(LocalityTapRow)),
    );
  }
  return tester.getRect(finder);
}

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(ResultsSearchHeader)));

void main() {
  setUp(installOverflowGuard);

  for (final double width in <double>[320, 360, 414]) {
    for (final double scale in <double>[1, 1.3]) {
      testWidgets('$width dp at $scale: 144 high, equal halves, 48 dp targets '
          'that do not overlap, long city', (tester) async {
        await _pump(
          tester,
          width: width,
          scale: scale,
          count: 5,
          place: 'м. Переяслав-Хмельницький, Київська обл.',
          chips: <String>['Нігтьовий сервіс', 'до 1500 ₴'],
        );

        expect(tester.getSize(find.byType(ResultsSearchHeader)).height, 144);
        final Rect place = _target(tester, const Key('results_place'));
        final Rect date = _target(tester, const Key('results_date'));
        expect(place.width, closeTo(date.width, 0.01));

        final Map<Key, Rect> rects = <Key, Rect>{
          for (final Key k in _targets) k: _target(tester, k),
        };
        for (final MapEntry<Key, Rect> e in rects.entries) {
          expect(e.value.width, greaterThanOrEqualTo(48), reason: '${e.key}');
          expect(e.value.height, greaterThanOrEqualTo(48), reason: '${e.key}');
          for (final MapEntry<Key, Rect> other in rects.entries) {
            if (other.key == e.key) continue;
            final Rect both = e.value.intersect(other.value);
            expect(
              both.width > 0.01 && both.height > 0.01,
              isFalse,
              reason: '${e.key} overlaps ${other.key}',
            );
          }
        }
      });
    }
  }

  for (final int count in <int>[0, 1, 5]) {
    testWidgets('«(N)» at $count', (tester) async {
      await _pump(tester, count: count);
      final Finder badge = find.byKey(const Key('results_active_filter_count'));
      if (count == 0) {
        expect(badge, findsNothing);
      } else {
        expect(tester.widget<Text>(badge).data, '($count)');
      }
    });
  }

  testWidgets('the short hint is not cut at 360 dp (778 D6)', (tester) async {
    await _pump(tester, count: 3);
    final String hint = AppLocalizations.of(
      tester.element(find.byType(ResultsSearchHeader)),
    ).searchResultsFieldHint;

    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(hint), matching: find.byType(RichText)),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(tester.getSize(find.byType(ResultsSearchHeader)).height, 144);
  });

  testWidgets('a tap on the number opens the filters', (tester) async {
    final (_Calls calls, _) = await _pump(tester, count: 3);

    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('results_active_filter_count'))),
    );
    await tester.pump();

    expect(calls.filter, 1);
  });

  testWidgets('«Коли?» is shown, inert and announced as disabled', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pump(tester);
    final String label = _l10n(tester).searchResultsDatePlaceholder;

    expect(find.text(label), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      matchesSemantics(
        label: label,
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    handle.dispose();
  });

  for (final SearchSort sort in SearchSort.values) {
    testWidgets('${sort.name}: short name shown, full name spoken', (
      tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pump(tester, sort: sort);
      final AppLocalizations l10n = _l10n(tester);

      expect(find.text(shortSortLabel(l10n, sort)), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(const Key('results_sort_button'))).value,
        sortLabel(l10n, sort),
      );
      handle.dispose();
    });
  }

  testWidgets('six chips: the row starts at its start and stays after a '
      'removal', (tester) async {
    await _pump(
      tester,
      chips: <String>[for (int i = 0; i < 6; i++) 'Послуга номер $i'],
    );
    final ScrollableState row = tester.state<ScrollableState>(
      find.descendant(
        of: find.byKey(const Key('results_chips')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(row.position.pixels, 0);

    await tester.drag(
      find.byKey(const Key('results_chips')),
      const Offset(-200, 0),
    );
    await tester.pumpAndSettle();
    final double at = row.position.pixels;
    expect(at, greaterThan(0));

    await tester.tap(
      find.byKey(const Key('results_filter_chip_Послуга номер 2')),
    );
    await tester.pumpAndSettle();

    expect(row.position.pixels, at);
  });

  testWidgets('D17 — type, clear, type again: the same field element keeps '
      'focus; the search key submits once, with 2 letters not at all', (
    tester,
  ) async {
    final (_Calls calls, _) = await _pump(tester);
    final Finder field = find.byKey(const Key('search_query_field'));

    await tester.enterText(field, 'манікюр');
    await tester.pump();
    final Element element = tester.element(field);
    final Element editable = tester.element(find.byType(EditableText));

    await tester.tap(find.byKey(const Key('search_query_clear')));
    await tester.pump();
    expect(tester.element(field), same(element));
    expect(tester.element(find.byType(EditableText)), same(editable));
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );

    await tester.enterText(field, 'ма');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(calls.submitted, isEmpty);

    await tester.enterText(field, 'педикюр');
    expect(tester.element(field), same(element));
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(calls.submitted, <String>['педикюр']);
  });
}
