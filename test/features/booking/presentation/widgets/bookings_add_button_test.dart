// SCH-79 — the promoted (+) of the «Записи» header: key, semantics, tap.
import 'package:beautica_mobile/features/booking/presentation/widgets/bookings_add_button.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('uk'));
  });

  testWidgets('renders the 40 dp (+) under its key and fires onTap', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpApp(
      Center(
        child: BookingsAddButton(
          key: const Key('master-bookings-add'),
          onTap: () => taps++,
        ),
      ),
    );
    final Finder f = find.byKey(const Key('master-bookings-add'));
    expect(f, findsOneWidget);
    expect(
      tester.getSize(find.descendant(of: f, matching: find.byType(Container))),
      const Size.square(BookingsAddButton.extent),
    );
    expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    await tester.tap(f);
    expect(taps, 1);
  });

  testWidgets('semantics: button with the default label, or the override', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpApp(BookingsAddButton(key: const Key('a'), onTap: () {}));
    expect(
      tester.getSemantics(find.byKey(const Key('a'))),
      matchesSemantics(
        label: l10n.masterBookingsAddSemantics,
        isButton: true,
        hasTapAction: true,
      ),
    );
    await tester.pumpApp(
      BookingsAddButton(
        key: const Key('b'),
        onTap: () {},
        semanticLabel: 'Своя мітка',
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('b'))),
      matchesSemantics(label: 'Своя мітка', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });
}
