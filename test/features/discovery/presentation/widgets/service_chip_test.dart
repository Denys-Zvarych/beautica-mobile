// [ServiceChip]: the plain toggle of the services sheet (40 dp face in a 48 dp
// target, phase 785 D4), the rating choice (`exclusive`, phase 767) and the
// slim filter chip of the results header (`slimHeight`, phase 759).

import 'package:beautica_mobile/features/discovery/presentation/widgets/service_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  group('ServiceChip.exclusive (phase 767)', () {
    testWidgets('one of a group: checked state, the 40 dp face in a 48 dp '
        'target that taps at its edge', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      int taps = 0;
      await tester.pumpApp(
        Scaffold(
          body: Center(
            child: ServiceChip(
              label: 'Манікюр',
              selected: true,
              exclusive: true,
              onTap: () => taps++,
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(ServiceChip)).height, 48);
      expect(tester.getSize(find.byType(AnimatedContainer)).height, 40);
      expect(
        tester.getSemantics(find.byType(ServiceChip)),
        isSemantics(
          label: 'Манікюр',
          isInMutuallyExclusiveGroup: true,
          hasCheckedState: true,
          isChecked: true,
          hasTapAction: true,
        ),
      );
      await tester.tapAt(
        tester.getTopLeft(find.byType(ServiceChip)) + const Offset(20, 1),
      );
      expect(taps, 1);
      handle.dispose();
    });
  });

  group('ServiceChip.slimHeight (phase 759)', () {
    Future<void> pump(
      WidgetTester tester, {
      double? slim,
      VoidCallback? onTap,
    }) => tester.pumpApp(
      Scaffold(
        body: Center(
          child: ServiceChip(
            label: 'Манікюр',
            selected: true,
            onTap: onTap ?? () {},
            slimHeight: slim,
          ),
        ),
      ),
    );

    testWidgets('off: the plain chip with its check', (tester) async {
      await pump(tester);
      expect(tester.getSize(find.byType(ServiceChip)).height, 48);
      expect(tester.getSize(find.byType(AnimatedContainer)).height, 40);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
    });

    testWidgets('on: a slim face with a cross in a 48 dp tap target, spoken '
        'once', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      int taps = 0;
      await pump(tester, slim: 32, onTap: () => taps++);
      expect(tester.getSize(find.byType(ServiceChip)).height, 48);
      expect(
        tester
            .getSize(
              find.descendant(
                of: find.byType(ServiceChip),
                matching: find.byType(Container),
              ),
            )
            .height,
        32,
      );
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      expect(tester.getSemantics(find.byType(ServiceChip)).label, 'Манікюр');
      final Rect r = tester.getRect(find.byType(ServiceChip));
      await tester.tapAt(Offset(r.center.dx, r.top + 2));
      expect(taps, 1);
      handle.dispose();
    });
  });

  for (final bool selected in <bool>[true, false]) {
    testWidgets('full-size chip (selected: $selected) speaks its label once '
        'and stays a button with its selected state', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpApp(
        Scaffold(
          body: Center(
            child: ServiceChip(
              label: 'Манікюр',
              selected: selected,
              onTap: () {},
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(ServiceChip)),
        isSemantics(
          label: 'Манікюр',
          isButton: true,
          hasSelectedState: true,
          isSelected: selected,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    });
  }

  testWidgets('plain chip: a 40 dp face in a 48 dp target that taps at its '
      'edge', (tester) async {
    int taps = 0;
    await tester.pumpApp(
      Scaffold(
        body: Center(
          child: ServiceChip(
            label: 'Манікюр',
            selected: false,
            onTap: () => taps++,
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(ServiceChip)).height, 48);
    expect(tester.getSize(find.byType(AnimatedContainer)).height, 40);
    final Rect r = tester.getRect(find.byType(ServiceChip));
    await tester.tapAt(Offset(r.center.dx, r.top + 1));
    await tester.tapAt(Offset(r.center.dx, r.bottom - 1));
    expect(taps, 2);
  });

  testWidgets('a long name is cut, not overflowing', (tester) async {
    await tester.pumpApp(
      Scaffold(
        body: Center(
          child: SizedBox(
            width: 200,
            child: Wrap(
              children: <Widget>[
                ServiceChip(
                  label: 'Реставрація укріплення та покриття гель-лаком',
                  selected: true,
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ServiceChip)).width, 200);
  });
}
