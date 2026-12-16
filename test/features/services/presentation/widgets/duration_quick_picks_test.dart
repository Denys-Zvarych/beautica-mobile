import 'dart:ui' as ui;

import 'package:beautica_mobile/features/services/presentation/widgets/duration_quick_picks.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late TextEditingController controller;
  late List<String> changes;

  setUp(() {
    controller = TextEditingController();
    changes = <String>[];
    addTearDown(controller.dispose);
  });

  Future<void> pumpPicks(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('uk'),
      home: Scaffold(
        body: DurationQuickPicks(
          controller: controller,
          onChanged: changes.add,
        ),
      ),
    ),
  );

  bool isSelected(WidgetTester tester, int m) =>
      tester
          .getSemantics(find.byKey(Key('duration_quick_pick_$m')))
          .getSemanticsData()
          .flagsCollection
          .isSelected ==
      ui.Tristate.isTrue;

  testWidgets('shows the five chips with the exact labels', (tester) async {
    await pumpPicks(tester);
    for (final String l in <String>[
      '30 хв',
      '45 хв',
      '1 год',
      '1,5 год',
      '2 год',
    ]) {
      expect(find.text(l), findsOneWidget);
    }
  });

  testWidgets('empty text: nothing is selected', (tester) async {
    await pumpPicks(tester);
    for (final int m in kDurationQuickPickMinutes) {
      expect(isSelected(tester, m), isFalse);
    }
  });

  testWidgets('a tap fills the controller and fires onChanged once', (
    tester,
  ) async {
    await pumpPicks(tester);
    await tester.tap(find.byKey(const Key('duration_quick_pick_90')));
    await tester.pump();
    expect(controller.text, '90');
    expect(controller.selection.baseOffset, 2);
    expect(changes, <String>['90']);
    expect(isSelected(tester, 90), isTrue);
  });

  testWidgets('a typed 60 marks «1 год» selected', (tester) async {
    await pumpPicks(tester);
    controller.text = '60';
    await tester.pump();
    expect(isSelected(tester, 60), isTrue);
    expect(isSelected(tester, 90), isFalse);
  });

  testWidgets('tapping the selected chip again keeps the value', (
    tester,
  ) async {
    await pumpPicks(tester);
    await tester.tap(find.byKey(const Key('duration_quick_pick_90')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('duration_quick_pick_90')));
    await tester.pump();
    expect(controller.text, '90');
    expect(isSelected(tester, 90), isTrue);
  });

  BoxDecoration pillDecoration(WidgetTester tester, int m) =>
      tester
              .widget<AnimatedContainer>(
                find.descendant(
                  of: find.byKey(Key('duration_quick_pick_$m')),
                  matching: find.byType(AnimatedContainer),
                ),
              )
              .decoration!
          as BoxDecoration;

  testWidgets('phase 666 (D8): a resting chip is a flat hairline pill — '
      'transparent fill, border, NO shadow; the selected chip is filled', (
    tester,
  ) async {
    await pumpPicks(tester);
    controller.text = '60';
    await tester.pump();
    // Let the 150 ms AnimatedContainer settle on the final decoration.
    await tester.pumpAndSettle();

    for (final int m in <int>[30, 45, 90, 120]) {
      final BoxDecoration d = pillDecoration(tester, m);
      expect(d.color, Colors.transparent, reason: 'rest $m fill');
      expect(d.boxShadow, isNull, reason: 'rest $m shadow');
      expect(d.border, isNotNull, reason: 'rest $m hairline');
    }
    final BoxDecoration sel = pillDecoration(tester, 60);
    expect(sel.color, isNot(Colors.transparent));
    expect(sel.color!.a, greaterThan(0));
    expect(sel.boxShadow, isNull);
    expect(sel.border, isNotNull);
  });

  testWidgets('wrapped into 2 runs: 48 dp targets, no overlap (D6)', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('uk'),
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: DurationQuickPicks(
              controller: controller,
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    );
    final Rect first = tester.getRect(
      find.byKey(const Key('duration_quick_pick_30')),
    );
    final Rect last = tester.getRect(
      find.byKey(const Key('duration_quick_pick_120')),
    );
    expect(last.top, greaterThanOrEqualTo(first.bottom), reason: '2 runs');

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    // 1 dp above the upper chip's bottom edge: the upper chip, not the lower.
    await tester.tapAt(Offset(first.center.dx, first.bottom - 1));
    await tester.pump();
    expect(controller.text, '30');
    handle.dispose();
  });
}
