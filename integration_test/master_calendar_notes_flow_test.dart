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

import 'dart:async';

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/data/time_block_providers.dart';
import 'package:beautica_mobile/features/booking/data/time_block_repository.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/presentation/master_bookings_screen.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_add_chooser.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/time_block_sheet.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_nav_bar.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_bookings_screen.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/api_date.dart';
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
import 'support/kyiv_wall_clock.dart';
import 'support/week_grid_driver.dart';

const Key _addKey = Key('master-bookings-add');

/// In-memory [TimeBlockRepository] with an injectable next-write failure.
class _FakeTimeBlocks implements TimeBlockRepository {
  final List<TimeBlock> items = <TimeBlock>[];
  Object? failNextWrite;

  /// When set, [create] parks on it — a real network round trip, so the
  /// sheet's `await` is pending across frames.
  Completer<void>? createGate;
  int creates = 0;
  int updates = 0;
  int deletes = 0;
  int _seq = 0;

  /// Note id → master id it was written for (an unmapped note, e.g. a bare
  /// seed, answers for every master).
  final Map<String, String> ownerOf = <String, String>{};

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
      if (b.startsAt.isBefore(to) &&
          b.endsAt.isAfter(from) &&
          (ownerOf[b.id] ?? masterId) == masterId)
        b,
  ];

  @override
  Future<TimeBlock> create({
    required String masterId,
    required DateTime startsAt,
    required DateTime endsAt,
    required String description,
  }) async {
    _maybeFail();
    final Completer<void>? gate = createGate;
    if (gate != null) await gate.future;
    creates++;
    final TimeBlock b = TimeBlock(
      id: 'note-${++_seq}',
      startsAt: startsAt,
      endsAt: endsAt,
      description: description,
    );
    items.add(b);
    ownerOf[b.id] = masterId;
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

/// SALON_OWNER who is also a master of the salon: own master row + schedule
/// wired (the owner's master mode), empty bookings.
FakeBackend _ownerRowBackend() {
  final FakeBackend fb =
      FakeBackend(
          masterRowId: 'master-row-owner-612',
          masterSalonId: FakeBackend.kOwnerSalonId,
          wireOwnRowServices: true,
          wireOwnRowSchedule: true,
        )
        ..currentRole = UserRole.salonOwner
        ..hasMasterProfile = true;
  fb.ownRowWeeklySchedule.add(<String, dynamic>{
    'id': 'own-weekly-1',
    'validFrom': '2026-01-01',
    'validTo': null,
    'days': <Map<String, dynamic>>[
      for (int dow = 1; dow <= 7; dow++)
        <String, dynamic>{
          'dayOfWeek': dow,
          'intervals': <Map<String, dynamic>>[
            <String, dynamic>{'startTime': '09:00', 'endTime': '12:00'},
          ],
        },
    ],
  });
  fb
    ..seedManyBookingsDataset(<Map<String, dynamic>>[])
    ..ownerMasterRowBookingIds = <String>{};
  return fb;
}

/// Any note band of the salon board.
Finder _anyBoardNote() => find.byWidgetPredicate(
  (Widget w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('timeline-note-'),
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
    'SCH-74 empty slot → chooser → «Нотатка»: sheet prefilled with the tapped '
    'day, start snapped to the half hour and end +1 h; save puts the band in',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        await _openBookings(tester, fb, notes, UserRole.independentMaster);
        final DateTime today = kyivToday(() => kFixedNow);
        final int dayIndex = kyivDaysBetween(kyivWeekStart(today), today);

        await tapEmptyGridAt(
          tester,
          dayIndex: dayIndex,
          hour: 16,
          minute: 43,
          settle: AppHarness.settle,
          pickBooking: false,
        );
        expect(find.byKey(bookingAddChooserBookingKey), findsOneWidget);
        expect(find.byKey(bookingAddChooserNoteKey), findsOneWidget);
        await tester.tap(find.byKey(bookingAddChooserNoteKey));
        await AppHarness.settle(tester);
        expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);

        await _typeDescription(tester, 'Обід');
        await _tapSave(tester);

        expect(notes.creates, 1);
        final TimeBlock made = notes.items.single;
        expect(kyivDayOf(made.startsAt), today, reason: 'the tapped day');
        final DateTime s = toBeauticaTime(made.startsAt);
        final DateTime e = toBeauticaTime(made.endsAt);
        expect((s.hour, s.minute), (16, 30), reason: 'tap 16:43 → 16:30');
        expect((e.hour, e.minute), (17, 30), reason: 'end = start + 1 h');
        await AppHarness.pumpUntilFound(tester, _anyBand());
        expect(_anyBand(), findsOneWidget);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  testWidgets(
    'SCH-74 empty slot → chooser → «Запис»: booking create opens seeded with '
    'the tapped slot (`at`), no note written',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        final GoRouter router = await _openBookings(
          tester,
          fb,
          notes,
          UserRole.independentMaster,
        );
        final DateTime today = kyivToday(() => kFixedNow);
        final int dayIndex = kyivDaysBetween(kyivWeekStart(today), today);

        await tapEmptyGridAt(
          tester,
          dayIndex: dayIndex,
          hour: 16,
          minute: 43,
          settle: AppHarness.settle,
          pickBooking: false,
        );
        expect(find.byKey(bookingAddChooserNoteKey), findsOneWidget);
        await tester.tap(find.byKey(bookingAddChooserBookingKey));
        await AppHarness.settle(tester);

        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
        expect(
          AppHarness.nestedPushLocation(router),
          endsWith('?at=${toApiDate(today)}T16:30'),
          reason: 'the create chain is seeded with the tapped slot',
        );
        expect(notes.creates, 0);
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
    'edit + delete: the note moves to another day and widens to two days '
    '(date range, end time, description); its bands move, then delete → '
    'confirm clears them',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        await _openBookings(tester, fb, notes, UserRole.independentMaster);
        final DateTime today = kyivToday(() => kFixedNow);
        final DateTime d1 = kyivAddDays(today, 1);
        final DateTime d2 = kyivAddDays(today, 2);
        final DateTime monday = kyivWeekStart(today);
        fb.seedEffectiveSchedule(<Map<String, dynamic>>[
          for (int i = 0; i < 14; i++)
            FakeBackend.seedEffectiveScheduleDay(kyivAddDays(monday, i)),
        ]);

        // ── create a one-day note today ───────────────────────────────────
        await _openNoteSheetFromPlus(tester);
        await _typeDescription(tester, 'Лікар');
        await _tapSave(tester);
        final TimeBlock made = notes.items.single;
        Finder bandOn(DateTime d) => find.byKey(
          WeekTimeGrid.noteKey(kyivDaysBetween(kyivWeekStart(d), d), made.id),
        );
        await AppHarness.pumpUntilFound(tester, bandOn(today));
        final int endHourBefore = toBeauticaTime(made.endsAt).hour;

        // ── edit: description, date range d1..d2, end time +1 h ───────────
        await tester.tap(bandOn(today));
        await AppHarness.settle(tester);
        await _typeDescription(tester, 'Відпустка');
        await tester.ensureVisible(find.byKey(TimeBlockSheet.datesKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.datesKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(periodDayCellKey(d1)));
        await tester.pump();
        await tester.tap(find.byKey(periodDayCellKey(d2)));
        await tester.pump();
        await tester.tap(find.byKey(const Key('btn-range-picker-save')));
        await AppHarness.settle(tester);
        expect(find.byType(PeriodRangePicker), findsNothing);
        await tester.ensureVisible(find.byKey(TimeBlockSheet.endKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.endKey));
        await AppHarness.settle(tester);
        final Finder hoursWheel = find.byType(ListWheelScrollView).at(0);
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

        expect(notes.updates, 1);
        expect(notes.creates, 1, reason: 'an edit never creates a second note');
        final TimeBlock edited = notes.items.single;
        expect(edited.id, made.id);
        expect(edited.description, 'Відпустка');
        expect(kyivDayOf(edited.startsAt), d1);
        expect(kyivDayOf(edited.endsAt), d2);
        expect(toBeauticaTime(edited.endsAt).hour, endHourBefore + 1);

        // ── bands: gone from the old day, on both new days ────────────────
        await AppHarness.pumpUntilCondition(
          tester,
          () => bandOn(today).evaluate().isEmpty,
          description: 'the old day\'s band to vanish',
        );
        await selectWeekDay(tester, d1, settle: AppHarness.settle);
        await AppHarness.pumpUntilFound(tester, bandOn(d1));
        await selectWeekDay(tester, d2, settle: AppHarness.settle);
        await AppHarness.pumpUntilFound(tester, bandOn(d2));
        expect(bandOn(today), findsNothing);

        // ── delete → confirm ──────────────────────────────────────────────
        // A multi-day band is day-tall: its centre can sit under the bottom
        // bar, so tap just inside its top edge.
        await tester.tapAt(
          tester.getTopLeft(bandOn(d2)) + const Offset(24, 24),
        );
        await AppHarness.settle(tester);
        await tester.ensureVisible(find.byKey(TimeBlockSheet.deleteKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.deleteKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.deleteConfirmKey));
        await AppHarness.settle(tester);
        expect(notes.deletes, 1);
        expect(notes.items, isEmpty);
        await AppHarness.pumpUntilCondition(
          tester,
          () => bandOn(d2).evaluate().isEmpty,
          description: 'the band to vanish after delete',
        );
        await selectWeekDay(tester, d1, settle: AppHarness.settle);
        expect(bandOn(d1), findsNothing);
        expect(bandOn(today), findsNothing);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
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

  testWidgets(
    'async create of a note OUTSIDE working hours, ONE date tap: the sheet '
    'closes, the calendar refreshes and the grid widens to show the band',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        await _openBookings(tester, fb, notes, UserRole.independentMaster);
        final DateTime today = kyivToday(() => kFixedNow);
        final DateTime day = kyivAddDays(today, 1);
        // Hours 09:00-12:00 only: the default 16:30-17:30 note is outside.
        final DateTime monday = kyivWeekStart(today);
        fb.seedEffectiveSchedule(<Map<String, dynamic>>[
          for (int i = 0; i < 14; i++)
            FakeBackend.seedEffectiveScheduleDay(
              kyivAddDays(monday, i),
              intervals: const <(String, String)>[('09:00:00', '12:00:00')],
            ),
        ]);

        await _openNoteSheetFromPlus(tester);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byKey(TimeBlockSheet.hintKey)),
        );
        expect(
          tester.widget<Text>(find.byKey(TimeBlockSheet.hintKey)).data,
          l10n.timeBlockHintOwn,
          reason: 'the own-calendar hint is shown for an independent master',
        );
        await _typeDescription(tester, 'Лікар');

        // SINGLE date tap + «Зберегти» (SCH-D20) — no second tap.
        await tester.ensureVisible(find.byKey(TimeBlockSheet.datesKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.datesKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(periodDayCellKey(day)));
        await tester.pump();
        await tester.tap(find.byKey(const Key('btn-range-picker-save')));
        await AppHarness.settle(tester);
        expect(find.byType(PeriodRangePicker), findsNothing);

        // The create is in flight: nothing saved, sheet still up.
        final Completer<void> gate = Completer<void>();
        notes.createGate = gate;
        await tester.ensureVisible(find.byKey(TimeBlockSheet.saveKey));
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(TimeBlockSheet.saveKey));
        await tester.pump();
        await tester.pump();
        expect(notes.creates, 0);
        expect(find.byKey(TimeBlockSheet.saveKey), findsOneWidget);

        gate.complete(); // the response arrives
        await AppHarness.settle(tester);

        expect(notes.creates, 1);
        expect(
          find.byKey(TimeBlockSheet.saveKey),
          findsNothing,
          reason: 'a successful async save closes the sheet',
        );
        final TimeBlock made = notes.items.single;
        expect(kyivDayOf(made.startsAt), day);
        expect(kyivDayOf(made.endsAt), day, reason: 'one-day note');

        await selectWeekDay(tester, day, settle: AppHarness.settle);
        final Finder band = find.byKey(
          WeekTimeGrid.noteKey(
            kyivDaysBetween(kyivWeekStart(day), day),
            made.id,
          ),
        );
        await AppHarness.pumpUntilFound(tester, band);
        expect(band, findsOneWidget, reason: 'window widened to the note');

        // «День» and «3 дні» draw the same outside-hours band (SCH-D18).
        await tester.tap(find.byKey(ViewModeToggle.dayKey));
        await AppHarness.settle(tester);
        await AppHarness.pumpUntilFound(tester, band);
        expect(band, findsOneWidget, reason: 'day view draws the note');
        await tester.tap(find.byKey(ViewModeToggle.threeDaysKey));
        await AppHarness.settle(tester);
        await AppHarness.pumpUntilFound(tester, band);
        expect(band, findsOneWidget, reason: '3-day view draws the note');
      });
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  testWidgets(
    'SALON_OWNER: writes a note on the own master row (staff hint, saved), '
    'and on the salon board a master\'s note OUTSIDE the salon window widens '
    'it, is drawn in THAT master\'s column and edits with the staff hint',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = _ownerRowBackend();
        final notes = _FakeTimeBlocks();
        final GoRouter router = await AppHarness.boot(
          tester,
          fb,
          extraOverrides: <Object>[
            timeBlockRepositoryProvider.overrideWithValue(notes),
          ],
        );
        final DateTime today = kyivToday(() => kFixedNow);
        final DateTime monday = kyivWeekStart(today);
        // Hours 09:00-12:00 everywhere: a 16:30 note is outside them.
        fb.seedEffectiveSchedule(<Map<String, dynamic>>[
          for (int i = 0; i < 7; i++)
            FakeBackend.seedEffectiveScheduleDay(
              kyivAddDays(monday, i),
              intervals: const <(String, String)>[('09:00:00', '12:00:00')],
            ),
        ]);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        // ── write on the owner's own master row (week view) ───────────────
        // Master mode: the salon shell's «Профіль», then «Записи».
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-nav-tile-4')),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('master-nav-tile-1')),
        );
        await AppHarness.settle(tester);
        AppHarness.expectLocation(router, RouteNames.ownerMasterBookings);
        await AppHarness.pumpUntilFound(tester, find.byType(WeekTimeGrid));
        await _openNoteSheetFromPlus(tester);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byKey(TimeBlockSheet.hintKey)),
        );
        expect(
          tester.widget<Text>(find.byKey(TimeBlockSheet.hintKey)).data,
          l10n.timeBlockHintStaff,
          reason: 'a salon owner sees the staff hint',
        );
        await _typeDescription(tester, 'Інвентар');
        await _tapSave(tester);
        expect(notes.creates, 1);
        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
        await AppHarness.pumpUntilFound(tester, _anyBand());
        expect(_anyBand(), findsOneWidget, reason: 'outside-hours band drawn');

        // ── the salon board: a roster master's outside-hours note ─────────
        const String masterId = 'master-aaa';
        final TimeBlock seeded = TimeBlock(
          id: 'board-note-1',
          startsAt: kyivWallClockUtc(today, 16, 30),
          endsAt: kyivWallClockUtc(today, 17, 30),
          description: 'Борд',
        );
        notes.items.add(seeded);
        notes.ownerOf[seeded.id] = masterId;
        router.go(RouteNames.salonShell(FakeBackend.kOwnerSalonId));
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-nav-tile-1')),
        );
        await AppHarness.pumpUntilFound(
          tester,
          find.byType(SalonBookingsScreen),
        );
        final Finder boardNote = find.byWidgetPredicate(
          (Widget w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('timeline-note-') &&
              (w.key! as ValueKey<String>).value.endsWith('-${seeded.id}'),
        );
        await AppHarness.pumpUntilFound(tester, boardNote);
        expect(
          boardNote,
          findsOneWidget,
          reason: 'drawn once: in the column of the master it belongs to',
        );

        await AppHarness.tapVisible(tester, boardNote);
        await AppHarness.settle(tester);
        expect(
          tester.widget<Text>(find.byKey(TimeBlockSheet.hintKey)).data,
          l10n.timeBlockHintStaff,
        );
        await _typeDescription(tester, 'Борд 2');
        await _tapSave(tester);
        expect(notes.updates, 1);
        expect(notes.items.last.description, 'Борд 2');
        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'SCH-79 owner on a salon master\'s «Графік» (staff profile route): (+) → '
    '«Нотатка» saves a note FOR THAT MASTER (staff hint); the board shows the '
    'band in that master\'s column; «Графік» itself paints no band',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.salonOwner;
        final notes = _FakeTimeBlocks();
        final GoRouter router = await AppHarness.boot(
          tester,
          fb,
          extraOverrides: <Object>[
            timeBlockRepositoryProvider.overrideWithValue(notes),
          ],
        );
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);
        const String masterId = 'master-aaa';

        // What the staff profile's «Графік» row pushes: route + resolved scope.
        router.go(
          RouteNames.salonManageStaffSchedule(
            FakeBackend.kOwnerSalonId,
            masterId,
          ),
          extra: const ScheduleScope.salonMaster(
            salonId: FakeBackend.kOwnerSalonId,
            masterId: masterId,
          ),
        );
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(MasterScheduleScreen.addKey),
          timeout: const Duration(seconds: 20),
        );
        await AppHarness.tapVisible(
          tester,
          find.byKey(MasterScheduleScreen.addKey),
        );
        await AppHarness.settle(tester);
        expect(find.byKey(bookingAddChooserBookingKey), findsOneWidget);
        await tester.tap(find.byKey(bookingAddChooserNoteKey));
        await AppHarness.settle(tester);
        final AppLocalizations l10n = AppLocalizations.of(
          tester.element(find.byKey(TimeBlockSheet.hintKey)),
        );
        expect(
          tester.widget<Text>(find.byKey(TimeBlockSheet.hintKey)).data,
          l10n.timeBlockHintStaff,
        );
        await _typeDescription(tester, 'Навчання');
        await _tapSave(tester);

        expect(notes.creates, 1);
        expect(notes.ownerOf[notes.items.single.id], masterId);
        expect(find.byKey(TimeBlockSheet.saveKey), findsNothing);
        expect(_anyBand(), findsNothing, reason: '«Графік» paints no notes');

        // The salon board, that master's column.
        router.go(RouteNames.salonShell(FakeBackend.kOwnerSalonId));
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-nav-tile-1')),
        );
        await AppHarness.pumpUntilFound(
          tester,
          find.byType(SalonBookingsScreen),
        );
        await AppHarness.pumpUntilFound(tester, _anyBoardNote());
        expect(_anyBoardNote(), findsOneWidget);
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'SCH-79 owner on the OWN master-mode «Графік» tab: (+) → «Нотатка» saves '
    'a note for the own row; «Записи» shows the band',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = _ownerRowBackend();
        final notes = _FakeTimeBlocks();
        final GoRouter router = await AppHarness.boot(
          tester,
          fb,
          extraOverrides: <Object>[
            timeBlockRepositoryProvider.overrideWithValue(notes),
          ],
        );
        final DateTime monday = kyivWeekStart(kyivToday(() => kFixedNow));
        fb.seedEffectiveSchedule(<Map<String, dynamic>>[
          for (int i = 0; i < 7; i++)
            FakeBackend.seedEffectiveScheduleDay(kyivAddDays(monday, i)),
        ]);
        await AppHarness.loginAs(tester, fb, UserRole.salonOwner);
        await AppHarness.settle(tester);

        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('salon-nav-tile-4')),
        );
        await AppHarness.settle(tester);
        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('master-nav-tile-2')),
        );
        await AppHarness.settle(tester);
        AppHarness.expectLocation(router, RouteNames.ownerMasterSchedule);
        await AppHarness.pumpUntilFound(
          tester,
          find.byKey(MasterScheduleScreen.addKey),
        );
        await AppHarness.tapVisible(
          tester,
          find.byKey(MasterScheduleScreen.addKey),
        );
        await AppHarness.settle(tester);
        await tester.tap(find.byKey(bookingAddChooserNoteKey));
        await AppHarness.settle(tester);
        await _typeDescription(tester, 'Інвентар');
        await _tapSave(tester);
        expect(notes.creates, 1);
        expect(notes.ownerOf[notes.items.single.id], 'master-row-owner-612');

        await AppHarness.tapVisible(
          tester,
          find.byKey(const Key('master-nav-tile-1')),
        );
        await AppHarness.settle(tester);
        AppHarness.expectLocation(router, RouteNames.ownerMasterBookings);
        await AppHarness.pumpUntilFound(tester, find.byType(WeekTimeGrid));
        await AppHarness.pumpUntilFound(tester, _anyBand());
      });
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  testWidgets(
    'SCH-80 a note written by another session shows on «Записи» after the '
    'app resumes, without a restart',
    (tester) async {
      await mockNetworkImagesFor(() async {
        final fb = FakeBackend()..currentRole = UserRole.independentMaster;
        final notes = _FakeTimeBlocks();
        await _openBookings(tester, fb, notes, UserRole.independentMaster);
        expect(_anyBand(), findsNothing);

        // Another session writes the note straight into the backend.
        notes.items.add(_seedNote());
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await AppHarness.settle(tester);

        await AppHarness.pumpUntilFound(tester, _anyBand());
        expect(_anyBand(), findsOneWidget);
      });
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
