// Widget tests for `ProfileTabBar` (lib/shared/widgets/profile_tab_bar.dart).
//
// Phase 351 (mobile-qa gap-fix, 2026-09-25) — `ProfileTabBar` was PROMOTED
// from the private `SalonTabBar` and picked up a second, differently-keyed
// consumer (the public/own master profiles, `keyPrefix: 'public-master-
// profile'` etc.) with ZERO direct widget tests of its own. Every guarantee
// about it was inherited transitively through screen-level key lookups on
// `public_salon_profile_screen_test.dart` / the master profile screen tests.
// This file proves what those screen tests structurally cannot in one place:
//   1. `keyPrefix` actually drives each tab's `Key` (`$keyPrefix-tab-$i`) —
//      the whole reason a second caller can coexist with the salon's without
//      key collisions.
//   2. `selected` renders exactly one tab as the active `Semantics.selected`
//      node, with the right label — not just "the widget exists".
//   3. Tapping an INACTIVE tab calls `onSelect` with that tab's index exactly
//      once; tapping the ALREADY-active tab still fires `onSelect` (the
//      widget does not suppress the callback — that's the caller's choice).
//   4. Tap target — `Semantics(button: true)` per tab, not just the row.

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/master_profile_tabs.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/profile_tab_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The four master profile labels, from the ARB (phase 696).
final List<String> _labels = masterProfileTabLabels(
  lookupAppLocalizations(const Locale('uk')),
);

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

/// The bar as the master screens host it: inside the 24 dp page gutters.
Future<void> _pumpFitted(
  WidgetTester tester, {
  required double width,
  required double scale,
  int selected = 0,
  bool fitLabels = true,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
            child: ProfileTabBar(
              tabs: _labels,
              selected: selected,
              onSelect: (_) {},
              keyPrefix: 'p',
              fitLabels: fitLabels,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Rect _segment(WidgetTester tester, int i) =>
    tester.getRect(find.byKey(Key('p-tab-$i')));

void main() {
  group('ProfileTabBar — fitLabels (phase 696)', () {
    for (final double width in <double>[320, 360, 414]) {
      for (final double scale in <double>[1.0, 1.3]) {
        testWidgets('$width dp × $scale: no label cut, neighbours never touch, '
            'every segment >= 48 dp, segments stay on a switch', (
          tester,
        ) async {
          await _pumpFitted(tester, width: width, scale: scale);

          final List<Rect> segments = <Rect>[
            for (int i = 0; i < _labels.length; i++) _segment(tester, i),
          ];
          final List<Rect> labels = <Rect>[
            for (final String label in _labels)
              tester.getRect(find.text(label)),
          ];
          for (int i = 0; i < _labels.length; i++) {
            final RenderParagraph paragraph = tester
                .renderObject<RenderParagraph>(find.text(_labels[i]));
            expect(paragraph.didExceedMaxLines, isFalse, reason: _labels[i]);
            expect(
              paragraph.getMaxIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(paragraph.size.width + 0.5),
              reason: '${_labels[i]} is cut',
            );
            expect(labels[i].left, greaterThanOrEqualTo(segments[i].left));
            expect(labels[i].right, lessThanOrEqualTo(segments[i].right));
            expect(segments[i].width, greaterThanOrEqualTo(48));
            if (width >= 360) {
              expect(
                labels[i].width / paragraph.size.width,
                greaterThan(0.95),
                reason: '${_labels[i]} visibly shrinks',
              );
            }
            if (i > 0) {
              expect(
                labels[i].left - labels[i - 1].right,
                greaterThanOrEqualTo(2 * VelvetSpacing.xs - 0.5),
              );
            }
          }

          await _pumpFitted(tester, width: width, scale: scale, selected: 2);
          for (int i = 0; i < _labels.length; i++) {
            expect(_segment(tester, i), segments[i]);
          }
        });
      }
    }

    testWidgets('default (false) keeps equal segment widths', (tester) async {
      await _pumpFitted(tester, width: 360, scale: 1.0, fitLabels: false);

      final double first = _segment(tester, 0).width;
      for (int i = 1; i < _labels.length; i++) {
        expect(_segment(tester, i).width, closeTo(first, 0.01));
      }
    });
  });

  group('ProfileTabBar — keys', () {
    testWidgets('keyPrefix drives each tab Key (<keyPrefix>-tab-<i>)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          ProfileTabBar(
            tabs: const <String>['About', 'Services', 'Reviews'],
            selected: 0,
            onSelect: (_) {},
            keyPrefix: 'public-master-profile',
          ),
        ),
      );

      expect(
        find.byKey(const Key('public-master-profile-tab-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('public-master-profile-tab-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('public-master-profile-tab-2')),
        findsOneWidget,
      );
      // Default prefix ('salon') keys must NOT also be present — proves the
      // prefix is actually threaded through, not hard-coded.
      expect(find.byKey(const Key('salon-tab-0')), findsNothing);
    });

    testWidgets('default keyPrefix is "salon" — existing salon callers keep '
        'their exact Key values unchanged', (tester) async {
      await tester.pumpWidget(
        _wrap(
          ProfileTabBar(
            tabs: const <String>['Про салон', 'Майстри'],
            selected: 0,
            onSelect: (_) {},
          ),
        ),
      );

      expect(find.byKey(const Key('salon-tab-0')), findsOneWidget);
      expect(find.byKey(const Key('salon-tab-1')), findsOneWidget);
    });
  });

  group('ProfileTabBar — selection rendering', () {
    testWidgets('selected renders exactly one Semantics(selected: true) tab, '
        'the others selected: false', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            ProfileTabBar(
              tabs: const <String>['A', 'B', 'C'],
              selected: 1,
              onSelect: (_) {},
              keyPrefix: 'p',
            ),
          ),
        );

        SemanticsData semanticsOf(Key key) =>
            tester.getSemantics(find.byKey(key)).getSemanticsData();

        expect(
          semanticsOf(
            const Key('p-tab-1'),
          ).flagsCollection.isSelected.toBoolOrNull(),
          isTrue,
        );
        expect(
          semanticsOf(
            const Key('p-tab-0'),
          ).flagsCollection.isSelected.toBoolOrNull(),
          isFalse,
        );
        expect(
          semanticsOf(
            const Key('p-tab-2'),
          ).flagsCollection.isSelected.toBoolOrNull(),
          isFalse,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('renders every tab label', (tester) async {
      await tester.pumpWidget(
        _wrap(
          ProfileTabBar(
            tabs: _labels,
            selected: 0,
            onSelect: (_) {},
            keyPrefix: 'p',
          ),
        ),
      );

      for (final String label in _labels) {
        expect(find.text(label), findsOneWidget);
      }
    });
  });

  group('ProfileTabBar — tap behaviour', () {
    testWidgets('tapping an inactive tab calls onSelect with its index '
        'exactly once', (tester) async {
      final List<int> calls = <int>[];
      await tester.pumpWidget(
        _wrap(
          ProfileTabBar(
            tabs: const <String>['A', 'B'],
            selected: 0,
            onSelect: calls.add,
            keyPrefix: 'p',
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('p-tab-1')));
      await tester.pump();

      expect(calls, <int>[1]);
    });

    testWidgets('tapping the ALREADY-active tab still fires onSelect — the '
        'widget does not suppress a same-tab tap', (tester) async {
      final List<int> calls = <int>[];
      await tester.pumpWidget(
        _wrap(
          ProfileTabBar(
            tabs: const <String>['A', 'B'],
            selected: 0,
            onSelect: calls.add,
            keyPrefix: 'p',
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('p-tab-0')));
      await tester.pump();

      expect(calls, <int>[0]);
    });

    testWidgets('every tab is a Semantics(button: true) node', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrap(
            ProfileTabBar(
              tabs: const <String>['A', 'B'],
              selected: 0,
              onSelect: (_) {},
              keyPrefix: 'p',
            ),
          ),
        );

        for (final Key k in const <Key>[Key('p-tab-0'), Key('p-tab-1')]) {
          final SemanticsData data = tester
              .getSemantics(find.byKey(k))
              .getSemanticsData();
          expect(data.flagsCollection.isButton, isTrue, reason: '$k');
        }
      } finally {
        handle.dispose();
      }
    });
  });
}
