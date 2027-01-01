// M559 — the provider walk-in "add hours to a day" flow, shared by the date
// step (`SlotDateScreen`'s day-off popup) and the time step (`SlotTimeScreen`'s
// empty state + «+ Додати ще години» link).
//
// DESIGN SOURCE: `docs/signup-designs/BookEditDaySchedule/` (approved
// 2026-11-26). Only reached when `BookingSlotPickerArgs.allowAddHours` is set;
// every client / public-link / guest picker never touches this file.
//
// The day kind (day off vs no schedule vs working) comes from the provider's
// OWN effective schedule (B562 merged `availableIntervals` / `availableTimes`
// + `source`), never from the public `working-days` (which cannot tell a day
// off from a fully booked day).

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_model.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/day_hours_sheet.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/features/schedule/presentation/schedule_range.dart';
import 'package:beautica_mobile/features/services/domain/master_service.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/time/client_booking_horizon.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart'
    show QuietAction;
import 'package:beautica_mobile/shared/widgets/velvet_sheet.dart';

import '../../auth/domain/user_role.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../application/slot_picker_notifier.dart';
import '../application/working_days_notifier.dart';
import '../domain/add_hours_prefill.dart';
import '../domain/booking_slot.dart';
import '../domain/booking_slot_picker_args.dart';
import '../../../core/theme/velvet_geometry.dart';
import '../../../core/theme/velvet_text.dart';

const String _tag = 'feature.booking.addhours';

/// What the provider's merged schedule says about one day.
enum AddHoursDayKind {
  /// A day off: an `OVERRIDE_DAY_OFF` override, or a template weekday off.
  dayOff,

  /// No weekly template covers the day (`NO_SCHEDULE`).
  noSchedule,

  /// The merged day has bookable hours (it may still be fully booked).
  working,
}

/// Classifies [day] (the provider's effective day).
AddHoursDayKind addHoursDayKindOf(EffectiveDay day) {
  if (!day.isMergedNonWorking) return AddHoursDayKind.working;
  return day.source == EffectiveSource.noSchedule
      ? AddHoursDayKind.noSchedule
      : AddHoursDayKind.dayOff;
}

/// The schedule scope the add-hours writes/reads target: the viewer's own
/// master row. The choice is driven by the session [role] (read through the
/// strict `authUserRoleSettledOrNull` selector, never a bare auth watch):
///   * `salonOwner` (owner master-mode) — the master row is addressed through
///     the salon-master scope, the only scope the owner's schedule capability
///     accepts (needs `master.salonId`; falls back to `own` without it);
///   * `independentMaster` — always the `own` scope;
///   * any other / not-yet-settled role — falls back to `master.salonId`
///     (set -> salon-master scope, else `own`), the pre-role behaviour.
ScheduleScope addHoursScopeFor(BookingSlotPickerArgs args, {UserRole? role}) {
  final String? salonId = args.master.salonId;
  final bool hasSalon = salonId != null && salonId.isNotEmpty;
  final ScheduleScope own = ScheduleScope.own(masterId: args.masterId);
  if (role == UserRole.independentMaster || !hasSalon) return own;
  return ScheduleScope.salonMaster(salonId: salonId, masterId: args.masterId);
}

/// The month range the date/time steps watch for [day], ending no later than
/// [lastDay] (the last bookable day): the backend refuses a read that reaches
/// past today + 2 years. Every reader and refresher of one month must pass the
/// same [lastDay], or they stop sharing a cache key.
ScheduleRange addHoursMonthRange(DateTime day, DateTime lastDay) {
  final ScheduleRange month = ScheduleRange.month(day);
  return lastDay.isBefore(month.to)
      ? ScheduleRange(from: month.from, to: lastDay)
      : month;
}

/// Finds [day] in a resolved effective-days list, or `null`.
EffectiveDay? effectiveDayFor(List<EffectiveDay>? days, DateTime day) {
  if (days == null) return null;
  for (final EffectiveDay d in days) {
    if (d.date.year == day.year &&
        d.date.month == day.month &&
        d.date.day == day.day) {
      return d;
    }
  }
  return null;
}

/// Total minutes of the walk-in chain.
int addHoursChainMinutes(BookingSlotPickerArgs args) => args.services.fold<int>(
  0,
  (int sum, MasterService s) => sum + s.durationMinutes,
);

/// The «Цей день — вихідний» / «На цей день графік не налаштовано» popup.
/// Resolves `true` on «Додати години», `false`/`null` on «Скасувати» / dismiss.
Future<bool?> showAddHoursPopup(
  BuildContext context, {
  required bool noSchedule,
}) {
  final AppLocalizations l10n = AppLocalizations.of(context);
  return showVelvetSheet<bool>(
    context,
    builder: (BuildContext sheetContext) => VelvetSheetChrome(
      title: noSchedule
          ? l10n.bookingNoSchedulePopupTitle
          : l10n.bookingDayOffPopupTitle,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: VelvetSpacing.sm),
          child: Text(l10n.bookingAddHoursPopupBody, style: VelvetText.body()),
        ),
        NeumorphicButton(
          key: const Key('day-popup-add-hours'),
          label: l10n.bookingAddHoursCta,
          icon: Icons.more_time_rounded,
          onPressed: () => ModalRoute.of(sheetContext)?.navigator?.pop(true),
        ),
        QuietAction(
          key: const Key('day-popup-cancel'),
          label: l10n.cancel,
          onPressed: () => ModalRoute.of(sheetContext)?.navigator?.pop(false),
        ),
      ],
    ),
  );
}

/// M559 — the one sentence of the walk-in empty state, per day kind (an
/// unknown day reads as the fully-booked case).
String addHoursEmptyMessage(AppLocalizations l10n, EffectiveDay? day) =>
    switch (day == null ? AddHoursDayKind.working : addHoursDayKindOf(day)) {
      AddHoursDayKind.dayOff => l10n.bookingNoSlotsDayOffMessage,
      AddHoursDayKind.noSchedule => l10n.bookingNoSlotsNoScheduleMessage,
      AddHoursDayKind.working => l10n.bookingNoSlotsFullyBookedMessage,
    };

/// M560 — the salon masters-step one-line state of a master with no free time
/// («вихідний» / «графік не налаштовано» / «усі години зайняті»). An unknown
/// roster day reads as the generic «Немає вільного часу».
String addHoursStateLabel(AppLocalizations l10n, EffectiveDay? day) {
  if (day == null) return l10n.bookingNoSlotsTitle;
  return switch (addHoursDayKindOf(day)) {
    AddHoursDayKind.dayOff => l10n.salonMasterStateDayOff,
    AddHoursDayKind.noSchedule => l10n.salonMasterStateNoSchedule,
    AddHoursDayKind.working => l10n.salonMasterStateFullyBooked,
  };
}

/// Opens the add-hours editor for [day] under [scope], prefilled around
/// [chainMinutes]; shared by the single-master picker ([runAddHoursFlow]) and
/// the salon wizard's masters step (M560, `scope: salonMaster`, [masterName]
/// as the editor subtitle). [knownDay] (the caller's already-loaded effective
/// day) skips the extra effective-day read.
///
/// Returns the prefilled booking start (minutes of day) when hours were saved,
/// `null` otherwise. Never throws: a failed effective-day read shows the
/// standard error snack.
Future<int?> showAddHoursEditor({
  required BuildContext context,
  required WidgetRef ref,
  required ScheduleScope scope,
  required DateTime day,
  required int chainMinutes,
  String? masterName,
  EffectiveDay? knownDay,
}) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final ScheduleRange range = addHoursMonthRange(
    day,
    clientBookingLastDay(kyivToday(ref.read(clockProvider))),
  );

  EffectiveDay? effective = knownDay;
  if (effective == null) {
    try {
      final List<EffectiveDay> days = await ref.read(
        effectiveScheduleProvider(scope, range).future,
      );
      effective = effectiveDayFor(days, day);
    } on Object catch (e) {
      if (!context.mounted) return null;
      showErrorSnack(
        context,
        e is Failure ? e.userMessage(context) : l10n.errUnknown,
      );
      return null;
    }
  }
  if (!context.mounted) return null;

  final AddHoursPrefill prefill = addHoursPrefill(
    day: effective,
    durationMinutes: chainMinutes,
  );
  final bool explicit = prefill.lockedMode == WeekdayMode.explicitTimes;

  final DateTime? saved = await DayHoursSheet.show(
    context,
    scope: scope,
    date: day,
    weekdayFull: _weekdayFull(l10n, day),
    dateLabel: formatDay(day),
    range: range,
    initialIntervals: <WorkInterval>[prefill.window],
    hasExistingOverride: false,
    initialDayOff: false,
    initialMode: explicit ? WeekdayMode.explicitTimes : WeekdayMode.interval,
    initialTimes: explicit ? prefill.times : const <TimeOfDay>[],
    target: DayHoursTarget.extraHours,
    lockedMode: prefill.lockedMode,
    masterName: masterName,
    // Same injected clock as the picker, so the sheet's past-day guard agrees.
    clock: ref.read(clockProvider),
  );
  if (saved == null || !context.mounted) return null;

  if (kDebugMode) log('extra hours saved', name: _tag, level: 800);
  return prefill.bookingStartMinute;
}

/// Opens the add-hours editor for [day], prefilled around the chain duration;
/// on save invalidates the public working days, reloads [day]'s slots and
/// selects the first slot at or after the prefilled booking start.
///
/// Returns `true` when hours were saved. Never throws: a failed effective-day
/// read shows the standard error snack.
Future<bool> runAddHoursFlow({
  required BuildContext context,
  required WidgetRef ref,
  required BookingSlotPickerArgs args,
  required DateTime day,
}) async {
  final int? startMinute = await showAddHoursEditor(
    context: context,
    ref: ref,
    scope: addHoursScopeFor(
      args,
      role: ref.read(authProvider.select(authUserRoleSettledOrNull)),
    ),
    day: day,
    chainMinutes: addHoursChainMinutes(args),
  );
  if (startMinute == null) return false;

  // The public availability (calendar flag + slots) changed server-side.
  // keepalive-safe: `workingDaysQueryFor` always sets `serviceIds`
  // (availability-aware mode) — `working_days_notifier.dart`'s phase-341
  // keepAlive only opens for `serviceIds == null` queries, so this family
  // member is never keepAlive-pinned.
  ref.invalidate(
    workingDaysProvider(
      workingDaysQueryFor(
        args,
        day,
        notAfter: clientBookingLastDay(kyivToday(ref.read(clockProvider))),
      ),
    ),
  );
  await ref
      .read(slotPickerProvider.notifier)
      .loadSlots(
        masterId: args.masterId,
        serviceIds: serviceIdsFor(args),
        date: day,
      );
  final List<BookingSlot>? slots = ref.read(slotPickerProvider).slots.value;
  if (slots == null) return true;
  for (final BookingSlot s in slots) {
    final DateTime local = toBeauticaTime(s.startAt);
    if (s.available && local.hour * 60 + local.minute >= startMinute) {
      ref.read(slotPickerProvider.notifier).selectSlot(s);
      break;
    }
  }
  return true;
}

String _weekdayFull(AppLocalizations l10n, DateTime date) =>
    switch (date.weekday) {
      DateTime.monday => l10n.weekdayMon,
      DateTime.tuesday => l10n.weekdayTue,
      DateTime.wednesday => l10n.weekdayWed,
      DateTime.thursday => l10n.weekdayThu,
      DateTime.friday => l10n.weekdayFri,
      DateTime.saturday => l10n.weekdaySat,
      _ => l10n.weekdaySun,
    };
