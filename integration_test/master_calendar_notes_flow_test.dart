// Phase 612 — master calendar notes end to end on the fake backend
// (headless: `flutter test integration_test/master_calendar_notes_flow_test.dart
// -d flutter-tester`).
//
//   «Записи» → (+) → chooser «Нотатка» → description + default from/to →
//   save → the note band is in the week → tap it → edit → save → delete →
//   confirm → gone.
//
// A 409 TIME_BLOCK_BOOKING_CONFLICT lists the bookings and keeps the sheet
// open with nothing saved. SALON_MASTER has no (+).
//
// The repository is faked at its interface ([TimeBlockRepository]); the wire
// shape is pinned by `test/features/booking/data/time_block_repository_test`.
// Every finder is a Key — no localised copy. Settled end states only.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/presentation/master_bookings_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_add_chooser.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/time_block_sheet.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:network_image_mock/network_image_mock.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';
import 'support/week_grid_driver.dart';

const Key _addKey = Key('master-bookings-add');

/// In-memory [TimeBlockRepository] with an injectable next-write failure.
class _FakeTimeBlocks implements TimeBlockRepository {
  final List<TimeBlock> items = <TimeBlock>[];
  Object? failNextWrite;
  int creates = 0;
  int updates = 0;
  int deletes = 0;
  int _seq = 0;

  void _maybeFail() {
    final Object? e = failNextWrite;
    if (e != null) {
      failNextWrite = null;
      throw e;
    }
  }

  @override
  Future<List<TimeBlock>> list({
    required String masterId,
    required DateTime from,
    required DateTime to,
    CancelToken? cancelToken,
  }) async => <TimeBlock>[
    for (final TimeBlock b in items)
      if (b.startsAt.isBefore(to) && b.endsAt.isAfter(from)) b,
  ];

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    _maybeFail();
    creates++;
    final TimeBlock b = TimeBlock(
      id: 'note-${++_seq}',
      startsAt: startsAt,
      endsAt: endsAt,
      description: description,
    );
    items.add(b);
    return b;
  }

  @override
  Future<TimeBlock> update({
    required String masterId,
    required String id,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    _maybeFail();
    updates++;
    final TimeBlock b = TimeBlock(
      id: id,
      startsAt: startsAt,
      endsAt: endsAt,
      description: description,
    );
    items[items.indexWhere((TimeBlock x) => x.id == id)] = b;
    return b;
  }

  @override
  Future<void> delete({required String masterId, required String id}) async {
    _maybeFail();
    deletes++;
    items.removeWhere((TimeBlock x) => x.id == id);
  }
}

/// Any note band of the week grid.
Finder _anyBand() => find.byWidgetPredicate(
  (Widget w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('week-grid-note-'),
);

Future<GoRouter> _openBookings(
  WidgetTester tester,
  FakeBackend fb,
  _FakeTimeBlocks notes,
  UserRole role,
) async {
  final GoRouter router = await AppHarness.boot(
    tester,
    fb,
    extraOverrides: <Object>[
      timeBlockRepositoryProvider.overrideWithValue(notes),
    ],
  );
  // Hours on every day of the shown week, so the grid renders; anchored to
  // the injected clock (never the host's). `boot` primes the tz database.
  final DateTime monday = kyivWeekStart(kyivToday(() => kFixedNow));
  fb.seedEffectiveSchedule(<Map<String, dynamic>>[
    for (int i = 0; i < 7; i++)
      FakeBackend.seedEffectiveScheduleDay(kyivAddDays(monday, i)),
  ]);
  await AppHarness.loginAs(tester, fb, role);
  await tester.tap(find.byKey(const Key('master-nav-tile-1')));
  await AppHarness.settle(tester);
  expect(find.byType(MasterBookingsScreen), findsOneWidget);
  await AppHarness.pumpUntilFound(tester, find.byType(WeekTimeGrid));
  return router;
}

Future<void> _openNoteSheetFromPlus(WidgetTester tester) async {
  await tester.tap(find.byKey(_addKey));
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(bookingAddChooserNoteKey));
  await AppHarness.settle(tester);
  expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);
}

Future<void> _typeDescription(WidgetTester tester, String text) async {
  await tester.enterText(
    find.descendant(
      of: find.byKey(TimeBlockSheet.descriptionKey),
      matching: find.byType(EditableText),
    ),
    text,
  );
  await tester.pump();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(TimeBlockSheet.saveKey));
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(TimeBlockSheet.saveKey));
  await AppHarness.settle(tester);
}

/// Seeds a note on the injected clock's Kyiv day, 17:00–18:00 Kyiv (14:00 UTC
/// in summer; the grid is wall-clock so the exact hour is not asserted).
TimeBlock _seedNote() => TimeBlock(
  id: 'seed-1',
  startsAt: kFixedNow.add(const Duration(hours: 2)),
  endsAt: kFixedNow.add(const Duration(hours: 3)),
  description: 'Seed',
);

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets(
    'INDEPENDENT_MASTER: (+) → «Нотатка» → save puts a band in the week; '
    'tap it → edit saves; delete → confirm removes it',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        await _openBookings(tester, fb, notes, UserRole.independentMaster);
        expect(_anyBand(), findsNothing);

        // ── create ────────────────────────────────────────────────────────
        await _openNoteSheetFromPlus(tester);
        await _typeDescription(tester, 'Лікар');
        await _tapSave(tester);

        expect(notes.creates, 1);
        expect(notes.items.single.description, 'Лікар');
        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
        await AppHarness.pumpUntilFound(tester, _anyBand());
        expect(_anyBand(), findsOneWidget);

        // ── edit ──────────────────────────────────────────────────────────
        await tester.tap(_anyBand());
        await AppHarness.settle(tester);
        expect(find.byKey(TimeBlockSheet.deleteKey), findsOneWidget);
        await _typeDescription(tester, 'Стоматолог');
        await _tapSave(tester);

        expect(notes.updates, 1);
        expect(notes.items.single.description, 'Стоматолог');
        expect(notes.items.single.id, 'note-1');
        await AppHarness.pumpUntilFound(tester, _anyBand());

        // ── delete ────────────────────────────────────────────────────────
        await tester.tap(_anyBand());
        await AppHarness.settle(tester);
        await tester.ensureVisible(find.byKey(TimeBlockSheet.deleteKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.deleteKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.deleteConfirmKey));
        await AppHarness.settle(tester);

        expect(notes.deletes, 1);
        expect(notes.items, isEmpty);
        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
        expect(_anyBand(), findsNothing);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    '409 booking conflict: the dialog lists it, the sheet stays open and '
    'nothing is saved; a retry after dismissing succeeds',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks()
          ..failNextWrite = TimeBlockConflictException(<TimeBlockConflict>[
            TimeBlockConflict(
              bookingId: 'booking-1',
              startsAt: kFixedNow.add(const Duration(hours: 1)),
              endsAt: kFixedNow.add(const Duration(hours: 2)),
              serviceName: 'Манікюр',
              clientDisplayName: 'Олена',
            ),
          ]);
        await _openBookings(tester, fb, notes, UserRole.independentMaster);

        await _openNoteSheetFromPlus(tester);
        await _typeDescription(tester, 'Відпустка');
        await _tapSave(tester);

        expect(
          find.byKey(TimeBlockSheet.conflictDialogKey),
          findsOneWidget,
          reason: '409 must show the conflicting bookings',
        );
        expect(notes.items, isEmpty, reason: 'a conflict saves nothing');

        await tester.tap(find.byKey(TimeBlockSheet.conflictDismissKey));
        await AppHarness.settle(tester);

        expect(find.byKey(TimeBlockSheet.conflictDialogKey), findsNothing);
        expect(
          find.byKey(TimeBlockSheet.saveKey),
          findsOneWidget,
          reason: 'the sheet stays open with its input',
        );
        expect(_anyBand(), findsNothing);

        await _tapSave(tester); // the conflict is gone — same input saves
        expect(notes.creates, 1);
        await AppHarness.pumpUntilFound(tester, _anyBand());
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'multi-day note: the range + end-time pickers create ONE note that '
    'shows a band on every covered day',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        await _openBookings(tester, fb, notes, UserRole.independentMaster);
        final DateTime today = kyivToday(() => kFixedNow);
        final DateTime lastDay = kyivAddDays(today, 2);
        // Hours on the following week too, so its grid renders.
        final DateTime monday = kyivWeekStart(today);
        fb.seedEffectiveSchedule(<Map<String, dynamic>>[
          for (int i = 0; i < 14; i++)
            FakeBackend.seedEffectiveScheduleDay(kyivAddDays(monday, i)),
        ]);

        await _openNoteSheetFromPlus(tester);
        await _typeDescription(tester, 'Відпустка');

        // Date range: today → today + 2.
        await tester.ensureVisible(find.byKey(TimeBlockSheet.datesKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.datesKey));
        await AppHarness.settle(tester);
        expect(find.byType(PeriodRangePicker), findsOneWidget);
        await tester.tap(find.byKey(periodDayCellKey(today)));
        await tester.pump();
        await tester.tap(find.byKey(periodDayCellKey(lastDay)));
        await tester.pump();
        await tester.tap(find.byKey(const Key('btn-range-picker-save')));
        await AppHarness.settle(tester);
        expect(find.byType(PeriodRangePicker), findsNothing);

        // End time: one hour later via the wheel.
        await tester.ensureVisible(find.byKey(TimeBlockSheet.endKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.endKey));
        await AppHarness.settle(tester);
        final Finder hoursWheel = find.byType(ListWheelScrollView).at(0);
        // The picker's REAL item extent, read off the mounted wheel.
        final double extent = tester
            .widget<ListWheelScrollView>(hoursWheel)
            .itemExtent;
        await tester.drag(hoursWheel, Offset(0, -extent));
        await AppHarness.settle(tester);
        await tester.tap(
          find.byKey(const Key('btn-velvet-time-picker-confirm')),
        );
        await AppHarness.settle(tester);

        await _tapSave(tester);

        expect(notes.creates, 1, reason: 'one note, not one per day');
        final TimeBlock made = notes.items.single;
        expect(
          kyivDaysBetween(kyivDayOf(made.startsAt), kyivDayOf(made.endsAt)),
          2,
          reason: 'the saved note spans three Kyiv days',
        );
        expect(kyivDayOf(made.startsAt), today);
        expect(
          toBeauticaTime(made.endsAt).hour,
          17,
          reason: 'the end-time wheel moved 16:30 → 17:30',
        );

        // Band per covered day: Sunday of this week …
        Finder bandOn(DateTime d) => find.byKey(
          WeekTimeGrid.noteKey(kyivDaysBetween(kyivWeekStart(d), d), made.id),
        );
        await AppHarness.pumpUntilFound(tester, bandOn(today));
        expect(bandOn(today), findsOneWidget);
        // … and Monday + Tuesday of the next.
        await selectWeekDay(
          tester,
          kyivAddDays(today, 1),
          settle: AppHarness.settle,
        );
        await AppHarness.pumpUntilFound(tester, bandOn(kyivAddDays(today, 1)));
        expect(bandOn(kyivAddDays(today, 1)), findsOneWidget);
        await selectWeekDay(tester, lastDay, settle: AppHarness.settle);
        await AppHarness.pumpUntilFound(tester, bandOn(lastDay));
        expect(bandOn(lastDay), findsOneWidget);
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'SALON_MASTER: no (+); a note renders and opens read-only (no save, '
    'no delete)',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonMaster;
        final notes = _FakeTimeBlocks()..items.add(_seedNote());
        await _openBookings(tester, fb, notes, UserRole.salonMaster);

        expect(find.byKey(_addKey), findsNothing);
        await AppHarness.pumpUntilFound(tester, _anyBand());

        await tester.tap(_anyBand());
        await AppHarness.settle(tester);

        expect(find.byKey(TimeBlockSheet.descriptionKey), findsOneWidget);
        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
        expect(find.byKey(TimeBlockSheet.deleteKey), findsNothing);
        expect(notes.updates + notes.deletes + notes.creates, 0);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
