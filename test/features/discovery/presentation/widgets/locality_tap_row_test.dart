// Phase 759 — the promoted [LocalityTapRow] and its slim `pillHeight` form.

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/locality_tap_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const Key _field = Key('loc_value');
const Key _clear = Key('loc_value_clear');

void main() {
  Future<void> pump(
    WidgetTester tester, {
    double? pillHeight,
    String? value = 'Київ',
    bool enabled = true,
    VoidCallback? onTap,
    VoidCallback? onClear,
  }) => tester.pumpApp(
    Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 164,
          child: LocalityTapRow(
            fieldKey: _field,
            icon: Icons.place_outlined,
            value: value,
            placeholder: 'Де?',
            enabled: enabled,
            onTap: onTap ?? () {},
            onClear: onClear,
            pillHeight: pillHeight,
          ),
        ),
      ),
    ),
  );

  testWidgets('pillHeight null: the full-height row', (tester) async {
    await pump(tester, onClear: () {});
    expect(
      tester.getSize(find.byType(NeumorphicInset)).height,
      VelvetSizes.field,
    );
  });

  testWidgets('pillHeight null: the shipped layout and chevron', (
    tester,
  ) async {
    await pump(tester);
    final Rect well = tester.getRect(find.byType(NeumorphicInset));
    final Rect lead = tester.getRect(find.byIcon(Icons.place_outlined));
    final Rect trail = tester.getRect(
      find.byIcon(Icons.keyboard_arrow_down_rounded),
    );
    expect(well.width, 164);
    expect(lead.size, const Size(20, 20));
    expect(lead.left - well.left, VelvetSpacing.md);
    expect(
      tester.getRect(find.byKey(_field)).left - lead.right,
      VelvetSpacing.sm,
    );
    expect(trail.size, const Size(24, 24));
    expect(well.right - trail.right, VelvetSpacing.md);
    expect(find.byKey(_clear), findsNothing);
  });

  testWidgets('pill without a value: placeholder and chevron', (tester) async {
    await pump(tester, pillHeight: 36, value: null);
    // i18n-finder-ok: the test's own `placeholder` argument, not UI copy
    expect(find.text('Де?'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    expect(find.byKey(_clear), findsNothing);
  });

  testWidgets('pill defaults: end gap 8, insets 9 / 7, spoken as its text', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pump(tester, pillHeight: 36);

    final Rect well = tester.getRect(find.byType(NeumorphicInset));
    expect(well.width, 164 - LocalityTapRow.pillGap);
    expect(
      tester.getRect(find.byIcon(Icons.place_outlined)).left - well.left,
      9,
    );
    expect(
      well.right -
          tester.getRect(find.byIcon(Icons.keyboard_arrow_down_rounded)).right,
      7,
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Київ')),
      isSemantics(label: 'Київ', value: ''),
    );
    handle.dispose();
  });

  testWidgets('pillLabel, pillEndGap, pillPadding: the name before the value, '
      'no end gap, own insets', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpApp(
      Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: LocalityTapRow(
              fieldKey: _field,
              icon: Icons.place_outlined,
              value: 'Київ',
              placeholder: 'Де?',
              enabled: true,
              onTap: () {},
              pillHeight: 44,
              pillLabel: 'Населений пункт',
              pillEndGap: 0,
              pillPadding: const EdgeInsets.only(left: 18, right: 16),
            ),
          ),
        ),
      ),
    );

    final Rect well = tester.getRect(find.byType(NeumorphicInset));
    expect(well.width, 300);
    expect(
      tester.getRect(find.byIcon(Icons.place_outlined)).left - well.left,
      18,
    );
    expect(
      well.right -
          tester.getRect(find.byIcon(Icons.keyboard_arrow_down_rounded)).right,
      16,
    );
    expect(
      // i18n-finder-ok: the test's own `pillLabel` argument, not UI copy
      tester.getSemantics(find.bySemanticsLabel('Населений пункт')),
      isSemantics(label: 'Населений пункт', value: 'Київ', isButton: true),
    );
    handle.dispose();
  });

  testWidgets('pill: slim well, both tap targets at least 48 dp and separate', (
    tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    int opened = 0;
    int cleared = 0;
    await pump(
      tester,
      pillHeight: 36,
      onTap: () => opened++,
      onClear: () => cleared++,
    );
    expect(tester.getSize(find.byType(NeumorphicInset)).height, 36);
    expect(tester.getSize(find.byType(LocalityTapRow)), const Size(164, 48));
    expect(tester.getSize(find.byKey(_clear)), const Size(48, 48));

    // The main target: full height, everything left of the clear square.
    await tester.tapAt(const Offset(4, 1));
    await tester.tapAt(const Offset(100, 47));
    expect(opened, 2);
    expect(cleared, 0);
    await tester.tapAt(const Offset(163, 1));
    await tester.tapAt(const Offset(117, 47));
    expect(cleared, 2);
    expect(opened, 2);
    expect(find.bySemanticsLabel('Київ'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('pill disabled: inert, no clear, no chevron, spoken as '
      'disabled', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    int calls = 0;
    await pump(
      tester,
      pillHeight: 36,
      enabled: false,
      onTap: () => calls++,
      onClear: () => calls++,
    );
    await tester.tap(find.byKey(_field), warnIfMissed: false);
    expect(calls, 0);
    expect(find.byKey(_clear), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Київ')),
      isSemantics(
        label: 'Київ',
        hasEnabledState: true,
        isEnabled: false,
        isButton: false,
        hasTapAction: false,
      ),
    );
    handle.dispose();
  });
}
