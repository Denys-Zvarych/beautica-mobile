// Phase 752 — provider pages extend behind the floating bar and keep their last
// content above it. This file covers the shared containers (profile scaffold,
// day grid, week grid); the per-screen rows are asserted in each screen's own
// test file, whose harness they need.

import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/week_day_model.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart'
    show stableBookingList;
import 'package:beautica_mobile/features/booking/domain/bookings_week_state.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/bookings_timeline_grid.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/bottom_bar_surface.dart';
import '../../helpers/pump_app.dart';

const Key _last = Key('last-item');

/// A monday, only used as a label.
final DateTime _monday = kyivWeekStart(kyivToday(DateTime.now));

Booking _booking(int hourUtc) {
  final DateTime start = DateTime.utc(
    _monday.year,
    _monday.month,
    _monday.day,
    hourUtc,
  );
  return Booking(
    id: 'b$hourUtc',
    masterId: 'm1',
    masterFirstName: 'Test',
    masterLastName: 'Master',
    masterType: 'INDEPENDENT_MASTER',
    clientId: 'c1',
    clientFirstName: 'Test',
    clientLastName: 'Client',
    serviceId: 's1',
    serviceName: 'Service',
    durationMinutes: 60,
    price: 100,
    startAt: start,
    endAt: start.add(const Duration(minutes: 60)),
    status: BookingStatus.confirmed,
    canReview: false,
  );
}

Widget _items() => Column(
  children: <Widget>[
    for (int i = 0; i < 30; i++) SizedBox(height: 60, child: Text('row $i')),
    const SizedBox(key: _last, height: 40, width: 200),
  ],
);

const Widget _bar = SizedBox(key: Key('bar'), height: kBottomBarSlot);

double _maxExtent(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .firstWhere((ScrollableState s) => s.position.axis == Axis.vertical)
    .position
    .maxScrollExtent;

List<WeekDayModel> _days() => buildWeekDays(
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
            start: const TimeOfDay(hour: 8, minute: 0),
            end: const TimeOfDay(hour: 20, minute: 0),
          ),
        ],
      ),
  },
);

void main() {
  setUpAll(initBeauticaTimeZones);

  group('ProfileScaffold', () {
    for (final bool refreshable in <bool>[false, true]) {
      testWidgets('with its own bar the last item clears it '
          '(refresh: $refreshable)', (tester) async {
        useBottomBarSurface(tester);
        await setBottomBarSlot(tester, 0);
        await tester.pumpApp(
          ProfileScaffold(
            title: 'T',
            bottomNavBar: _bar,
            behindBottomBar: true,
            onRefresh: refreshable ? () async {} : null,
            child: _items(),
          ),
          width: kBottomBarSurface.width,
          height: kBottomBarSurface.height,
        );
        await tester.pumpAndSettle();
        // The page reaches under the bar, down to the screen edge.
        expect(
          tester.getRect(find.byType(Scrollable).first).bottom,
          kBottomBarSurface.height,
        );
        await scrollPageToEnd(tester, find.byType(ProfileScaffold));

        expectClearOfBottomBar(tester, find.byKey(_last));
      });
    }

    testWidgets('behindBottomBar clears an inherited bar padding', (
      tester,
    ) async {
      useBottomBarSurface(tester);
      await tester.pumpApp(
        ProfileScaffold(title: 'T', behindBottomBar: true, child: _items()),
        width: kBottomBarSurface.width,
        height: kBottomBarSurface.height,
      );
      await tester.pumpAndSettle();
      await scrollPageToEnd(tester, find.byType(ProfileScaffold));

      expectClearOfBottomBar(tester, find.byKey(_last));
    });
  });

  testWidgets('day grid scrolls exactly the bar padding further', (
    tester,
  ) async {
    await tester.pumpApp(
      Scaffold(
        body: BookingsTimelineGrid(
          bookings: <Booking>[_booking(6), _booking(16)],
          day: _monday,
          onBookingTap: (_) {},
        ),
      ),
      width: kBottomBarSurface.width,
      height: kBottomBarSurface.height,
    );
    await tester.pumpAndSettle();
    final double without = _maxExtent(tester);

    await setBottomBarSlot(tester, kBottomBarSlot);

    expect(_maxExtent(tester) - without, closeTo(kBottomBarSlot, 0.01));
  });

  testWidgets('week grid scrolls exactly the bar padding further', (
    tester,
  ) async {
    final PageController controller = WeekTimeGrid.controllerFor(
      visibleColumns: 3,
    );
    addTearDown(controller.dispose);
    await tester.pumpApp(
      Scaffold(
        body: WeekTimeGrid(
          weekStart: _monday,
          days: _days(),
          today: _monday,
          now: DateTime.now(), // instant-ok: now-line position is not asserted
          pageController: controller,
          visibleColumns: 3,
          onBookingTap: (_) {},
          onTapHeader: (_) {},
          showsAllOccupancy: true,
        ),
      ),
      width: kBottomBarSurface.width,
      height: kBottomBarSurface.height,
    );
    await tester.pumpAndSettle();
    final double without = _maxExtent(tester);

    await setBottomBarSlot(tester, kBottomBarSlot);

    expect(_maxExtent(tester) - without, closeTo(kBottomBarSlot, 0.01));
  });
}
