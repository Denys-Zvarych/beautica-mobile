// Phase 483 — WeekTimeGrid «3 дні» at 360 dp, ×1.0 / ×1.3:
//   busy        — preview «Насичений тиждень» (Ср with the 13–14 break +
//                 «Перерва», Чт today with the now-line, Пт EXPLICIT_TIMES
//                 with free markers and the SCH-18-hidden 11:00);
//   day_off     — preview «Вихідний посеред тижня» (Чт today = day off,
//                 ONE pinned «Вихідний»);
//   custom_times — the same week opened on Пн–Ср (Вт EXPLICIT_TIMES: booked,
//                 cancelled-on-a-time, free markers);
//   exact_hours — phase 492: a week WITHOUT today (next week is «now»), so
//                 the grid opens at the window top — Пн 10–19, Вт 09–18,
//                 Ср day off: 09:00 is the first ruler row (no padding hour
//                 above), and Ср's «Вихідний» sits at the viewport centre
//                 with no scroll (the first-attach re-pin).
// Reviewed against `docs/signup-designs/MasterWeekBookings/` (AC1).
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/booking/domain/bookings_day_state.dart'
    show stableBookingList;
import 'package:beautica_mobile/features/booking/domain/bookings_week_state.dart';
import 'package:beautica_mobile/features/booking/domain/week_day_model.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/week_time_grid.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:flutter/material.dart';

import 'helpers/golden_pump.dart';

const double _kWidth = 360;
const double _kHeight = 640;

final DateTime _monday = DateTime(2026, 11, 9);
const int _kToday = 3; // Чт

/// A Kyiv wall-clock instant (UTC+2 in November).
DateTime _kyiv(int day, int h, [int m = 0]) =>
    // future-date-ok: pinned fixture week; `now` is injected, never the host.
    DateTime.utc(2026, 11, 9 + day, h - 2, m);

int _seq = 0;

Booking _b(
  int day,
  int h,
  int m,
  int minutes,
  String client,
  String service, {
  BookingStatus? status,
}) {
  final DateTime start = _kyiv(day, h, m);
  _seq++;
  return Booking(
    id: 'b$_seq',
    masterId: 'master-1',
    masterFirstName: 'Оля',
    masterLastName: 'Коваль',
    masterType: 'INDEPENDENT_MASTER',
    clientFirstName: client,
    clientLastName: 'Коваль',
    serviceId: 'service-$_seq',
    serviceName: service,
    durationMinutes: minutes,
    price: 600,
    startAt: start,
    endAt: start.add(Duration(minutes: minutes)),
    status:
        status ??
        (day < _kToday ? BookingStatus.completed : BookingStatus.confirmed),
    canReview: false,
  );
}

EffectiveDay _hours(int day, List<(int, int, int, int)> spans) => EffectiveDay(
  date: kyivAddDays(_monday, day),
  source: EffectiveSource.template,
  intervals: <WorkInterval>[
    for (final (int sh, int sm, int eh, int em) in spans)
      WorkInterval(
        start: TimeOfDay(hour: sh, minute: sm),
        end: TimeOfDay(hour: eh, minute: em),
      ),
  ],
);

EffectiveDay _off(int day) => EffectiveDay(
  date: kyivAddDays(_monday, day),
  source: EffectiveSource.template,
  intervals: const <WorkInterval>[],
);

EffectiveDay _explicit(int day, List<(int, int)> times) => EffectiveDay(
  date: kyivAddDays(_monday, day),
  source: EffectiveSource.template,
  intervals: const <WorkInterval>[],
  times: <TimeOfDay>[
    for (final (int h, int m) in times) TimeOfDay(hour: h, minute: m),
  ],
);

List<WeekDayModel> _week(List<EffectiveDay> schedule, List<Booking> all) =>
    buildWeekDays(
      BookingsWeekState(
        weekStart: _monday,
        byDay: <DateTime, List<Booking>>{
          for (int i = 0; i < 7; i++)
            kyivAddDays(_monday, i): stableBookingList(<Booking>[
              for (final Booking b in all)
                if (kyivDayOf(b.startAt) == kyivAddDays(_monday, i)) b,
            ]),
        },
      ),
      schedule: <DateTime, EffectiveDay>{
        for (final EffectiveDay d in schedule) d.date: d,
      },
    );

List<WeekDayModel> _busy() => _week(
  <EffectiveDay>[
    _hours(0, <(int, int, int, int)>[(10, 0, 19, 0)]),
    _hours(1, <(int, int, int, int)>[(9, 0, 18, 0)]),
    _hours(2, <(int, int, int, int)>[(9, 0, 13, 0), (14, 0, 20, 0)]),
    _hours(3, <(int, int, int, int)>[(9, 0, 19, 0)]),
    _explicit(4, <(int, int)>[
      (10, 0),
      (11, 0), // swallowed by 10:00–11:30 → hidden (SCH-18)
      (11, 30),
      (13, 0),
      (14, 30),
      (16, 0),
    ]),
    _hours(5, <(int, int, int, int)>[(10, 0, 15, 0)]),
    _off(6),
  ],
  <Booking>[
    _b(2, 9, 0, 30, 'Наталія', 'Корекція брів'),
    _b(2, 9, 30, 90, 'Тетяна', 'Манікюр з покриттям'),
    _b(2, 11, 0, 60, 'Валерія', 'Ламінування брів, дизайн'),
    _b(2, 12, 0, 60, 'Людмила', 'Манікюр'),
    _b(2, 14, 0, 90, 'Єва', 'Педикюр'),
    _b(2, 15, 30, 60, 'Поліна', 'Манікюр'),
    _b(2, 16, 30, 30, 'Ганна', 'Корекція брів'),
    _b(2, 17, 0, 60, 'Злата', 'Манікюр'),
    _b(
      3,
      9,
      0,
      90,
      'Олександра',
      'Манікюр з покриттям',
      status: BookingStatus.completed,
    ),
    _b(3, 10, 30, 30, 'Інна', 'Зняття покриття'),
    _b(3, 11, 0, 120, 'Діана', 'Чистка обличчя'),
    _b(3, 14, 0, 60, 'Вероніка', 'Манікюр'),
    _b(3, 15, 0, 30, 'Маргарита', 'Корекція брів'),
    _b(3, 15, 30, 90, 'Лілія', 'Педикюр', status: BookingStatus.declined),
    _b(3, 17, 0, 90, 'Світлана', 'Манікюр з покриттям'),
    _b(3, 18, 30, 30, 'Каріна', 'Корекція брів'),
    _b(4, 10, 0, 90, 'Еліна', 'Манікюр з покриттям'),
    _b(4, 13, 0, 90, 'Богдана', 'Педикюр'),
    _b(4, 16, 0, 30, 'Мілана', 'Корекція брів'),
  ],
);

List<WeekDayModel> _dayOffWeek() => _week(
  <EffectiveDay>[
    _hours(0, <(int, int, int, int)>[(10, 0, 19, 0)]),
    _explicit(1, <(int, int)>[
      (9, 0),
      (10, 0),
      (11, 30),
      (13, 0),
      (15, 0),
      (16, 30),
    ]),
    _hours(2, <(int, int, int, int)>[(9, 0, 13, 0), (14, 0, 20, 0)]),
    _off(3),
    _hours(4, <(int, int, int, int)>[(11, 0, 20, 0)]),
    _hours(5, <(int, int, int, int)>[(10, 0, 15, 0)]),
    _off(6),
  ],
  <Booking>[
    _b(1, 9, 0, 60, 'Олена', 'Манікюр'),
    _b(1, 11, 30, 90, 'Софія', 'Манікюр з покриттям'),
    _b(1, 15, 0, 30, 'Аліна', 'Корекція брів', status: BookingStatus.cancelled),
    _b(2, 9, 30, 90, 'Наталія', 'Манікюр з покриттям'),
    _b(2, 11, 0, 30, 'Тетяна', 'Корекція брів'),
    _b(2, 15, 0, 90, 'Єва', 'Педикюр'),
    _b(4, 11, 0, 150, 'Еліна', 'Нарощування вій'),
    _b(4, 14, 0, 60, 'Мілана', 'Манікюр'),
    _b(4, 16, 30, 30, 'Богдана', 'Корекція брів'),
  ],
);

/// Phase 492 — Пн 10–19, Вт 09–18, Ср day off; window 09:00–19:00.
List<WeekDayModel> _exactHoursWeek() => _week(
  <EffectiveDay>[
    _hours(0, <(int, int, int, int)>[(10, 0, 19, 0)]),
    _hours(1, <(int, int, int, int)>[(9, 0, 18, 0)]),
    _off(2),
    _hours(3, <(int, int, int, int)>[(10, 0, 19, 0)]),
    _hours(4, <(int, int, int, int)>[(10, 0, 19, 0)]),
    _hours(5, <(int, int, int, int)>[(10, 0, 15, 0)]),
    _off(6),
  ],
  <Booking>[
    _b(0, 10, 0, 60, 'Олена', 'Манікюр', status: BookingStatus.confirmed),
    _b(1, 9, 0, 90, 'Софія', 'Педикюр', status: BookingStatus.confirmed),
  ],
);

/// M563 rev. 2 — the REAL wire for days carrying extras: an interval base day
/// plus INTERVAL extras widening it (Пн 10–19 + 19–21 → merged 10–21), a day
/// off + an EXPLICIT extra 09:00 (derived window 09–09), and an interval day
/// with an extra window (Ср 09–13 + 14–20 base, extra 20–21). All must render
/// as ordinary hours: no «+», no dot.
EffectiveDay _ivDay(
  int day,
  List<(int, int, int, int)> base,
  List<(int, int, int, int)> extra,
) {
  WorkInterval w((int, int, int, int) s) => WorkInterval(
    start: TimeOfDay(hour: s.$1, minute: s.$2),
    end: TimeOfDay(hour: s.$3, minute: s.$4),
  );
  return EffectiveDay(
    date: kyivAddDays(_monday, day),
    source: EffectiveSource.template,
    intervals: <WorkInterval>[for (final s in base) w(s)],
    extra: EffectiveExtraHours(
      isExplicitTimes: false,
      intervals: <WorkInterval>[for (final s in extra) w(s)],
    ),
    availableIntervals: <WorkInterval>[
      for (final s in <(int, int, int, int)>[...base, ...extra]) w(s),
    ],
  );
}

EffectiveDay _offWithExplicitExtra(int day, int h, int m) => EffectiveDay(
  date: kyivAddDays(_monday, day),
  source: EffectiveSource.noSchedule,
  intervals: const <WorkInterval>[],
  extra: EffectiveExtraHours(
    isExplicitTimes: true,
    times: <TimeOfDay>[TimeOfDay(hour: h, minute: m)],
  ),
  availableIntervals: <WorkInterval>[
    WorkInterval(
      start: TimeOfDay(hour: h, minute: m),
      end: TimeOfDay(hour: h, minute: m),
    ),
  ],
  availableTimes: <TimeOfDay>[TimeOfDay(hour: h, minute: m)],
);

List<WeekDayModel> _extrasWeek() => _week(
  <EffectiveDay>[
    _ivDay(
      0,
      <(int, int, int, int)>[(10, 0, 19, 0)],
      <(int, int, int, int)>[(19, 0, 21, 0)],
    ),
    _offWithExplicitExtra(1, 9, 0),
    _ivDay(
      2,
      <(int, int, int, int)>[(9, 0, 13, 0), (14, 0, 20, 0)],
      <(int, int, int, int)>[(20, 0, 21, 0)],
    ),
    _off(3),
    _hours(4, <(int, int, int, int)>[(10, 0, 19, 0)]),
    _hours(5, <(int, int, int, int)>[(10, 0, 15, 0)]),
    _off(6),
  ],
  <Booking>[
    _b(0, 10, 0, 60, 'Олена', 'Манікюр', status: BookingStatus.confirmed),
    _b(2, 9, 0, 90, 'Софія', 'Педикюр', status: BookingStatus.confirmed),
  ],
);

/// M584 — after a template apply (SCH-D12) Пн is 14:30–21:00 but a CONFIRMED
/// 10:00 booking is kept (BOOK-E12): the shared window widens up to 10:00 and
/// the card sits over Пн's «Неробочий час» hatching; other days are normal.
List<WeekDayModel> _keptBookingWeek() => _week(
  <EffectiveDay>[
    _hours(0, <(int, int, int, int)>[(14, 30, 21, 0)]),
    _hours(1, <(int, int, int, int)>[(14, 30, 21, 0)]),
    _hours(2, <(int, int, int, int)>[(14, 30, 21, 0)]),
    _off(3),
    _off(4),
    _off(5),
    _off(6),
  ],
  <Booking>[
    _b(0, 10, 0, 60, 'Олена', 'Манікюр', status: BookingStatus.confirmed),
    _b(1, 15, 0, 60, 'Софія', 'Педикюр', status: BookingStatus.confirmed),
  ],
);

Widget _scene(
  List<WeekDayModel> days,
  int firstVisibleDay, {
  int todayDay = _kToday,
}) => SizedBox(
  width: _kWidth,
  height: _kHeight,
  child: ColoredBox(
    color: BrandColors.base,
    child: WeekTimeGrid(
      weekStart: _monday,
      days: days,
      today: kyivAddDays(_monday, todayDay),
      now: _kyiv(todayDay, 13, 40),
      pageController: WeekTimeGrid.controllerFor(
        visibleColumns: 3,
        firstVisibleDay: firstVisibleDay,
      ),
      visibleColumns: 3,
      onBookingTap: (_) {},
      onTapHeader: (_) {},
      showsAllOccupancy: true,
    ),
  ),
);

void main() {
  final Map<String, Widget Function()> scenes = <String, Widget Function()>{
    'busy': () => _scene(_busy(), 2),
    'day_off': () => _scene(_dayOffWeek(), 2),
    'custom_times': () => _scene(_dayOffWeek(), 0),
    // Today = next Monday → this week has no today → opens at the top.
    'exact_hours': () => _scene(_exactHoursWeek(), 0, todayDay: 7),
    // M563 rev. 2 — extras on the real wire read as ordinary hours.
    'extras_as_ordinary_hours': () => _scene(_extrasWeek(), 0, todayDay: 7),
    // M584 — a confirmed booking kept outside the new hours stays visible.
    'kept_booking': () => _scene(_keptBookingWeek(), 0, todayDay: 7),
  };
  for (final double scale in kGoldenTextScales) {
    final String suffix = widthScaleSuffix(_kWidth, scale);
    for (final MapEntry<String, Widget Function()> scene in scenes.entries) {
      goldenTest(
        'week time grid ${scene.key} $suffix',
        fileName: 'week_time_grid_${scene.key}_$suffix',
        constraints: BoxConstraints.tight(const Size(_kWidth, _kHeight)),
        textScaleFactor: scale,
        pumpWidget: goldenPumpWidget(width: _kWidth),
        builder: scene.value,
      );
    }
  }
}
