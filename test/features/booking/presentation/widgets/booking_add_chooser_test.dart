// Phase 612 — the (+) chooser: «Запис» / «Нотатка».
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_add_chooser.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  testWidgets('«Нотатка» resolves note', (WidgetTester tester) async {
    BookingAddChoice? picked;
    await tester.pumpApp(
      Builder(
        builder: (BuildContext context) => TextButton(
          key: const Key('open'),
          onPressed: () async => picked = await showBookingAddChooser(context),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(bookingAddChooserNoteKey));
    await tester.pumpAndSettle();
    expect(picked, BookingAddChoice.note);
  });

  testWidgets('«Запис» resolves booking', (WidgetTester tester) async {
    BookingAddChoice? picked;
    await tester.pumpApp(
      Builder(
        builder: (BuildContext context) => TextButton(
          key: const Key('open'),
          onPressed: () async => picked = await showBookingAddChooser(context),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        AppLocalizations.of(
          tester.element(find.byKey(bookingAddChooserNoteKey)),
        ).timeBlockChooserTitle,
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(bookingAddChooserBookingKey));
    await tester.pumpAndSettle();
    expect(picked, BookingAddChoice.booking);
  });
}
