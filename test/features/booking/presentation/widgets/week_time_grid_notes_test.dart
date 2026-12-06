// Phase 612 — calendar notes in the week grid: a multi-day note draws a band on
// each covered day, clipped to the shown hours; a note outside the hours
// widens them (SCH-D18); tap opens
// the note; «Графік» data is untouched.
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart'
    show stableBookingList;
import 'package:beautica_mobile/features/booking/domain/bookings_week_state.dart';
import 'package:beautica_mobile/features/booking/domain/time_block.dart';
import 'package:beautica_mobile/features/booking/domain/week_day_model.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_column_painter.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

final DateTime _monday = DateTime(2026, 11, 9);
const double _hourH = 72;

TimeBlock _note(
  String id,
  (int, int, int) start, // (dayIndex, h, m)
  (int, int, int) end, {
  String description = 'Відпустка',
}) => TimeBlock(
  id: id,
  startsAt: kyivInstant(kyivAddDays(_monday, start.$1), start.$2, start.$3),
  endsAt: kyivInstant(kyivAddDays(_monday, end.$1), end.$2, end.$3),
  description: description,
);

List<WeekDayModel> _days(List<TimeBlock> notes) => buildWeekDays(
  BookingsWeekState(
    weekStart: _monday,
    byDay: <DateTime, List<Booking>>{
      for (int i = 0; i < 7; i++)
        kyivAddDays(_monday, i): stableBookingList(const <Booking>[]),
    },
  ),
  schedule: <DateTime, EffectiveDay>{
    for (int i = 0; i < 7; i++)
      kyivAddDays(_monday, i): EffectiveDay(
        date: kyivAddDays(_monday, i),
        source: EffectiveSource.template,
        intervals: <WorkInterval>[
          WorkInterval(
            start: const TimeOfDay(hour: 9, minute: 0),
            end: const TimeOfDay(hour: 18, minute: 0),
          ),
        ],
      ),
  },
  timeBlocks: notes,
);

Future<void> _pump(
  WidgetTester tester,
  List<TimeBlock> notes, {
  ValueChanged<TimeBlock>? onNoteTap,
}) async {
  final PageController controller = WeekTimeGrid.controllerFor(
    visibleColumns: 3,
  );
  addTearDown(controller.dispose);
  await tester.pumpApp(
    Scaffold(
      body: WeekTimeGrid(
        weekStart: _monday,
        days: _days(notes),
        today: kyivAddDays(_monday, 14),
        // future-date-ok: fixed instant for a pure layout.
        now: DateTime.utc(2026, 11, 23, 7),
        pageController: controller,
        visibleColumns: 3,
        hourHeight: _hourH,
        onBookingTap: (_) {},
        onTapHeader: (_) {},
        showsAllOccupancy: true,
        onNoteTap: onNoteTap,
      ),
    ),
    width: 360,
    height: 800,
  );
  await tester.pumpAndSettle();
}

void main() {
  // Mon 10:00 → Wed 18:00.
  final TimeBlock threeDay = _note('n1', (0, 10, 0), (2, 18, 0));

  test('painter: a note is clipped to the shown hours, never widened', () {
    final WeekColumnPainter p = WeekColumnPainter(
      day: _monday,
      schedule: null,
      firstHour: 9,
      lastHour: 18,
      hourHeight: _hourH,
      isToday: false,
      topPad: 0,
      notes: const <MinuteRange>[
        (start: 420, end: 600),
        (start: 1200, end: 1380),
      ],
    );
    expect(p.noteBandRects(const Size(100, 700)), <Rect>[
      const Rect.fromLTRB(0, 0, 100, _hourH), // 07:00–10:00 → 09:00–10:00
    ]);
  });

  test('painter: repaints when the notes change, not when they are equal', () {
    WeekColumnPainter p(List<MinuteRange> n) => WeekColumnPainter(
      day: _monday,
      schedule: null,
      firstHour: 9,
      lastHour: 18,
      hourHeight: _hourH,
      isToday: false,
      notes: n,
    );
    expect(
      p(const <MinuteRange>[
        (start: 0, end: 60),
      ]).shouldRepaint(p(<MinuteRange>[(start: 0, end: 60)])),
      isFalse,
    );
    expect(
      p(const <MinuteRange>[
        (start: 0, end: 60),
      ]).shouldRepaint(p(const <MinuteRange>[(start: 0, end: 120)])),
      isTrue,
    );
  });

  test('model: a 3-day note lands on Mon, Tue, Wed only', () {
    final List<WeekDayModel> days = _days(<TimeBlock>[threeDay]);
    expect(
      <int>[for (final WeekDayModel d in days) d.notes.length],
      <int>[1, 1, 1, 0, 0, 0, 0],
    );
    expect(
      (days[0].notes.single.startMinute, days[0].notes.single.endMinute),
      (600, 1440),
    );
  });

  test(
    'model: a note outside the hours widens the shared window (SCH-D18)',
    () {
      final WeekGridWindow plain = weekGridWindow(_days(const <TimeBlock>[]));
      expect(plain, (firstHour: 9, lastHour: 18));
      expect(
        weekGridWindow(_days(<TimeBlock>[_note('w', (0, 22, 0), (0, 23, 0))])),
        (firstHour: 9, lastHour: 23),
      );
      expect(
        weekGridWindow(_days(<TimeBlock>[_note('w', (0, 6, 30), (0, 7, 0))])),
        (firstHour: 6, lastHour: 18),
      );
      // A note already inside the hours, or the day-edge pieces of a multi-day
      // note that overlap them, never widen.
      expect(
        weekGridWindow(_days(<TimeBlock>[threeDay])),
        plain,
        reason: 'Mon 10:00 -> Wed 18:00',
      );
    },
  );

  test('model: a multi-day note outside the hours widens both ends', () {
    // Mon 22:00 -> Tue 08:00: Monday's piece (22-24) and Tuesday's (0-8) are
    // both outside 09-18, so both ends widen.
    expect(
      weekGridWindow(_days(<TimeBlock>[_note('w', (0, 22, 0), (1, 8, 0))])),
      (firstHour: 0, lastHour: 24),
    );
  });

  testWidgets('a 3-day note draws a band on each covered visible day', (
    WidgetTester tester,
  ) async {
    await _pump(tester, <TimeBlock>[threeDay]);
    for (int i = 0; i < 3; i++) {
      expect(find.byKey(WeekTimeGrid.noteKey(i, 'n1')), findsOneWidget);
    }
    expect(find.byKey(WeekTimeGrid.noteKey(3, 'n1')), findsNothing);
    // Mon: 10:00 → window end (18:00) = 8 h; Tue: the whole 9 h window.
    expect(
      tester.getSize(find.byKey(WeekTimeGrid.noteKey(0, 'n1'))).height,
      8 * _hourH,
    );
    expect(
      tester.getSize(find.byKey(WeekTimeGrid.noteKey(1, 'n1'))).height,
      9 * _hourH,
    );
    // i18n-finder-ok: the note description is user data, not UI copy.
    expect(find.text('Відпустка'), findsNWidgets(3));
  });

  testWidgets('a note outside the working hours is still drawn', (
    WidgetTester tester,
  ) async {
    await _pump(tester, <TimeBlock>[_note('x', (0, 20, 0), (0, 22, 0))]);
    expect(find.byKey(WeekTimeGrid.noteKey(0, 'x')), findsOneWidget);
    // 20:00-22:00 = 2 h at the shared hour height.
    expect(
      tester.getSize(find.byKey(WeekTimeGrid.noteKey(0, 'x'))).height,
      2 * _hourH,
    );
  });

  testWidgets('tapping a band hands the note to onNoteTap', (
    WidgetTester tester,
  ) async {
    TimeBlock? tapped;
    await _pump(tester, <TimeBlock>[threeDay], onNoteTap: (b) => tapped = b);
    await tester.tap(find.byKey(WeekTimeGrid.noteKey(1, 'n1')));
    await tester.pump();
    expect(tapped?.id, 'n1');
  });

  testWidgets('the band reads as a note to a screen reader', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await _pump(tester, <TimeBlock>[threeDay], onNoteTap: (_) {});
    expect(
      find.bySemanticsLabel('Нотатка: Відпустка, 10:00–18:00'),
      findsOneWidget,
    );
    handle.dispose();
  });
}
