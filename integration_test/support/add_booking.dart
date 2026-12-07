// Phase 612 — the «Записи» (+) now opens the «Запис» / «Нотатка» chooser for
// roles that may write a note (week layout). Every flow that means "(+) → new
// booking" taps the add button THROUGH this helper, so one place knows about
// the chooser. Where the chooser is not offered (salon board, read-only) the
// tap goes straight to booking create and the second step is skipped.
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_add_chooser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

/// The «Записи» header (+).
const Key kMasterBookingsAddKey = Key('master-bookings-add');

/// Taps (+) and, when the chooser opens, «Запис». [tapAdd] overrides how the
/// (+) itself is tapped (e.g. `AppHarness.tapVisible`).
Future<void> tapAddBooking(
  WidgetTester tester, {
  Future<void> Function(Finder add)? tapAdd,
}) async {
  final Finder add = find.byKey(kMasterBookingsAddKey);
  if (tapAdd != null) {
    await tapAdd(add);
  } else {
    await tester.tap(add);
  }
  await AppHarness.settle(tester);
  await chooseBookingIfChooserOpen(tester);
}

/// Taps «Запис» when the add chooser is open (the (+) and, since SCH-74, an
/// empty-slot tap for note writers); a no-op where the tap went straight to
/// booking create.
Future<void> chooseBookingIfChooserOpen(
  WidgetTester tester, {
  Future<void> Function(WidgetTester tester)? settle,
}) async {
  final Finder booking = find.byKey(bookingAddChooserBookingKey);
  if (booking.evaluate().isNotEmpty) {
    await tester.tap(booking);
    await (settle ?? AppHarness.settle)(tester);
  }
}
