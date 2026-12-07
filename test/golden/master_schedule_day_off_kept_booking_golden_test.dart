// M584 rev. 2 (SCH-56) — pixel coverage for «Графік» on a DAY OFF that still
// keeps a CONFIRMED booking: the hour grid in «Неробочий час» with the booking
// as «Заброньовано» cells and the legend (instead of the day-off empty state),
// plus the «Заброньовано»-coloured week-strip dot on an UNSELECTED off day
// (Sunday). The selected day is Saturday (today), also off with a 10:00 booking.
//
// Mounted like `owner_master_mode_schedule_golden_test.dart` (same harness).
// Matrix: 360 dp × {textScale 1.0, 1.3} = 2 golden PNGs. Existing baselines
// stay byte-identical (a day without such a booking renders as before).

import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/application/bookings_capability.dart';
import 'package:beautica_mobile/features/booking/domain/booking.dart';
import 'package:beautica_mobile/features/booking/domain/booking_status.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/master_schedule_screen.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/schedule/presentation/weekly_schedule_notifier.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart' show kyivAddDays;
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:flutter/material.dart' show TimeOfDay;

import '../helpers/clock_instant.dart';
import '../helpers/stub_bookings_day.dart';
import 'helpers/golden_pump.dart';

const String _kSalonId = 'salon-owner-golden';
const String _kOwnerRowId = 'master-row-owner-golden';

/// Fixed Kyiv DATE TOKEN — a Saturday, so the visible week is Mon 8 .. Sun 14
/// June 2026 regardless of the run day.
final DateTime _today = DateTime(2026, 6, 13);

WorkInterval _interval(int sh, int eh) => WorkInterval(
  start: TimeOfDay(hour: sh, minute: 0),
  end: TimeOfDay(hour: eh, minute: 0),
);

/// Mon–Fri 10:00–18:00, weekend off — the owner's own template.
bool _isWeekday(int dow) => dow <= 5;

List<EffectiveDay> _days() {
  final DateTime monday = kyivAddDays(_today, 1 - _today.weekday);
  return <EffectiveDay>[
    for (int i = 0; i < 7; i++)
      EffectiveDay(
        date: kyivAddDays(monday, i),
        source: EffectiveSource.template,
        intervals: _isWeekday(i + 1)
            ? <WorkInterval>[_interval(10, 18)]
            : const <WorkInterval>[],
      ),
  ];
}

/// A CONFIRMED 60-min booking at 10:00 Kyiv (summer UTC+3) on [day].
Booking _booking(String id, DateTime day) {
  final DateTime start = DateTime.utc(day.year, day.month, day.day, 7);
  return Booking(
    id: id,
    masterId: _kOwnerRowId,
    masterFirstName: 'Олена',
    masterLastName: 'Ковальчук',
    masterType: 'SALON_MASTER',
    serviceId: 'svc-1',
    serviceName: 'Манікюр',
    durationMinutes: 60,
    price: 500,
    startAt: start,
    endAt: start.add(const Duration(minutes: 60)),
    status: BookingStatus.confirmed,
    canReview: false,
  );
}

class _OwnerAuth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(id: 'u-owner', email: 'o@b.c', role: UserRole.salonOwner),
    accessToken: 'tkn',
  );
}

class _Days extends EffectiveScheduleNotifier {
  @override
  Future<List<EffectiveDay>> build(
    ScheduleScope scope,
    ScheduleRange range,
  ) async => _days();
}

class _Weekly extends WeeklyScheduleNotifier {
  @override
  Future<List<WeeklySchedule>> build(ScheduleScope scope) async =>
      <WeeklySchedule>[
        WeeklySchedule(
          validFrom: _today,
          validTo: null,
          days: <TemplateDay>[
            for (int dow = 1; dow <= 7; dow++)
              TemplateDay(
                dayOfWeek: dow,
                label: 'd$dow',
                intervals: _isWeekday(dow)
                    ? <WorkInterval>[_interval(10, 18)]
                    : const <WorkInterval>[],
              ),
          ],
        ),
      ];
}

class _MySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[
    Salon(id: _kSalonId, name: 'Salon', isPrimary: true),
  ];
}

class _Roster extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async => (
    const Salon(id: _kSalonId, name: 'Salon', isPrimary: true),
    const <SalonStaffMember>[
      SalonStaffMember(
        userId: 'u-owner',
        masterId: _kOwnerRowId,
        role: SalonStaffRole.master,
        firstName: 'Олена',
        lastName: 'Ковальчук',
      ),
    ],
  );
}

List<Object> _overrides() => <Object>[
  // Note writes off hides the owner/admin (+) (SCH-79): baselines stay as-is.
  timeBlockWriteEnabledProvider.overrideWithValue(false),
  authProvider.overrideWith(_OwnerAuth.new),
  // Today (Sat 13, selected) and Sun 14 (unselected → strip dot) are off days
  // that keep a 10:00 booking each; the stub answers every day with both and
  // the screen filters by date.
  stubBookingsDayOverride(<Booking>[
    _booking('b-sat', _today),
    _booking('b-sun', kyivAddDays(_today, 1)),
  ]),
  // Every day of the window holds a booking, so the strip dot is gated by the
  // per-day stub above (same "every day resolves" rule).
  stubSalonBookedDaysOverride(<Booking>[_booking('b-sat', _today)]),
  effectiveScheduleProvider.overrideWith2((_) => _Days()),
  weeklyScheduleProvider.overrideWith2((_) => _Weekly()),
  mySalonsProvider.overrideWith(_MySalons.new),
  salonManagementProfileProvider.overrideWith2((_) => _Roster()),
];

void main() {
  for (final double width in <double>[360]) {
    for (final double scale in kGoldenTextScales) {
      final String suffix = widthScaleSuffix(width, scale);

      goldenTest(
        'master_schedule_day_off_kept_booking $suffix',
        fileName: 'master_schedule_day_off_kept_booking_$suffix',
        constraints: BoxConstraints.tight(Size(width, kGoldenHeight)),
        textScaleFactor: scale,
        pumpWidget: goldenPumpWidget(overrides: _overrides(), width: width),
        builder: () => MasterScheduleScreen(
          clock: () => asClockInstant(_today),
          scope: const ScheduleScope.salonMaster(
            salonId: _kSalonId,
            masterId: _kOwnerRowId,
          ),
          // Mirrors `app_router.dart`'s private `_kOwnerMasterNavBars[2]`.
          bottomNavBar: const VelvetBottomNavBar(
            activeIndex: 2,
            servicesRoute: RouteNames.ownerMasterServices,
            scheduleRoute: RouteNames.ownerMasterSchedule,
            profileRoute: RouteNames.ownerMasterProfile,
          ),
          // No `backLabel` — the route passes only a pop-or-profile `onBack`.
          onBack: () {},
        ),
      );
    }
  }
}
