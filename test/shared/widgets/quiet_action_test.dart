// QuietAction — the shared quiet text action (48 dp target, optional glyph).
// SCH-85 added the optional `icon`; null (the default) must keep the plain
// `TextButton` render every existing caller relies on.

import 'package:beautica_mobile/shared/widgets/destructive_action.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String _label = 'quiet-label-fixture';
const Key _key = Key('quiet-action-under-test');

Future<void> _pump(
  WidgetTester tester, {
  IconData? icon,
  VoidCallback? onPressed,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(
        child: QuietAction(
          key: _key,
          label: _label,
          icon: icon,
          onPressed: onPressed ?? () {},
        ),
      ),
    ),
  ),
);

void main() {
  group('QuietAction', () {
    testWidgets('has a 48 dp tall hit target', (tester) async {
      await _pump(tester);

      expect(tester.getSize(find.byKey(_key)).height, 48);
    });

    testWidgets('exposes the label as a button semantics node', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pump(tester);

      expect(
        tester.getSemantics(find.byKey(_key)),
        matchesSemantics(label: _label, isButton: true),
      );
      expect(
        tester.getSemantics(find.byType(TextButton)),
        isSemantics(label: _label, isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('tapping fires onPressed once', (tester) async {
      int taps = 0;
      await _pump(tester, onPressed: () => taps++);

      await tester.tap(find.text(_label));

      expect(taps, 1);
    });

    testWidgets('icon == null renders a plain TextButton with no glyph', (
      tester,
    ) async {
      await _pump(tester);

      expect(find.byType(TextButton), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (Widget w) => w.runtimeType.toString() == '_TextButtonWithIcon',
        ),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byKey(_key), matching: find.byType(Icon)),
        findsNothing,
      );
    });

    testWidgets('icon != null shows the glyph beside the label', (
      tester,
    ) async {
      await _pump(tester, icon: Icons.auto_fix_high_outlined);

      final Finder glyph = find.descendant(
        of: find.byKey(_key),
        matching: find.byType(Icon),
      );
      expect(glyph, findsOneWidget);
      expect(tester.widget<Icon>(glyph).icon, Icons.auto_fix_high_outlined);
      expect(find.text(_label), findsOneWidget);
      expect(tester.getSize(find.byKey(_key)).height, 48);
    });
  });
}
