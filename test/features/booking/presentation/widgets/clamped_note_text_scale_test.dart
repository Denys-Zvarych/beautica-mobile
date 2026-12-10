// M623 (D3) — `ClampedNote` measures overflow with the AMBIENT text scale, so
// a note that fits at 1.0x but clamps at 1.3x still offers «Показати більше».
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

Future<void> _pump(WidgetTester t, double scale) => t.pumpApp(
  const Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 300,
      child: ClampedNote(
        text: 'aaaa aaaa aaaa aaaa aaaa aaaa aaaa',
        style: TextStyle(fontSize: 14),
        maxLines: 2,
      ),
    ),
  ),
  textScaleFactor: scale,
);

Finder get _toggle => find.byWidgetPredicate(
  (Widget w) => w.runtimeType.toString() == '_NoteToggle',
);

void main() {
  testWidgets('fits at 1.0x: no toggle', (WidgetTester tester) async {
    await _pump(tester, 1);
    expect(_toggle, findsNothing);
  });

  testWidgets('same note at 1.3x clamps: the toggle shows', (
    WidgetTester tester,
  ) async {
    await _pump(tester, 1.3);
    expect(_toggle, findsOneWidget);
  });

  testWidgets('scale change re-measures (cache keyed on the scaler)', (
    WidgetTester tester,
  ) async {
    await _pump(tester, 1);
    expect(_toggle, findsNothing);
    await _pump(tester, 1.3);
    expect(_toggle, findsOneWidget);
  });
}
