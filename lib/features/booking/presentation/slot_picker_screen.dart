// Phase 14.1 — SlotPickerScreen: booking flow Step 2 (calendar + time grid).
//
// DESIGN SOURCE: `docs/signup-designs/BookingSlotPicker/` (approved
// 2026-06-30) — TWO sequential screens sharing the SAME
// `slotPickerProvider` state ([SlotDateScreen] "Оберіть дату" then
// [SlotTimeScreen] "Оберіть час"), NOT the phase doc's original pre-approval
// single combined-screen sketch. Both are routed via `go_router`
// (`RouteNames.bookingSlots` → `RouteNames.bookingSlotsTime`), never a raw
// imperative Navigator push — see `app_router.dart` for the nested-route
// wiring.
//
// SCOPE BOUNDARY (multi-service selection vs. single-service booking): the
// approved Step 1 design lets the client multi-select services, and this
// screen's carried [BookingSlotPickerArgs.services] renders the FULL
// selection in the summary shelf + sums their durations for the chosen-window
// line, exactly as designed. But the Phase 14.0 booking data layer
// (`SlotRepository.getMasterSlots`, `CreateBookingRequest`) supports exactly
// ONE service per booking — there is no backend capability for "one
// appointment covering N services" today. Slot AVAILABILITY is therefore
// fetched, and the eventual booking is created, against `services.first` (the
// PRIMARY service) only. This mirrors the phase doc's literal acceptance
// criteria (`SlotRepository.getMasterSlots(masterId, serviceId, date)` and
// the `/booking/confirm` extras are both singular-`serviceId`) and is a
// deliberate, documented scope boundary for this phase — not an oversight.
//
// CALENDAR DAY-AVAILABILITY GATING (Phase 14.14): [SlotDateScreen] derives
// its [MonthCalendar.isAvailable] callback from `workingDaysProvider`
// (`application/working_days_notifier.dart`), keyed to the currently-visible
// month for `widget.args.masterId` — see that file and the updated header of
// `widgets/month_calendar.dart` for the full rationale. A day is tappable iff
// it is not in the past AND the resolved working-days set marks it working.
//
// FULLY-BOOKED EMPTY STATE (Phase 14.15): a working day can still resolve to
// zero bookable slots once chosen (fully booked) — [_SlotsSection] renders a
// dedicated empty state for that case, distinct from the calendar's
// day-level greying above and from a genuine fetch error.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/schedule/domain/schedule_scope.dart';
import 'package:beautica_mobile/features/schedule/domain/weekly_schedule.dart';
import 'package:beautica_mobile/features/schedule/presentation/effective_schedule_notifier.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart'
    show QuietAction;

import '../../auth/presentation/auth_notifier.dart';
import '../application/slot_picker_notifier.dart';
import 'add_hours_flow.dart';
import '../application/working_days_notifier.dart';
import '../domain/booking_confirm_args.dart';
import '../domain/booking_create_seed.dart';
import '../domain/booking_slot.dart';
import '../domain/booking_slot_picker_args.dart';
import '../domain/time_window_overlap.dart';
import '../domain/working_day.dart';
import '../domain/working_days_query.dart';
import 'widgets/booking_summary_bar.dart';
import 'widgets/booking_top_bar.dart';
import 'widgets/master_profile_tap.dart';
import 'widgets/master_strip.dart';
import 'widgets/month_calendar.dart';
import 'widgets/slot_chip.dart';

// ---------------------------------------------------------------------------
// Step 2a — date screen
// ---------------------------------------------------------------------------

/// "Оберіть дату" — a single-month calendar. Tapping a day fetches that day's
/// slots (via [SlotPickerNotifier.loadSlots]) so they are ready by the time
/// the client reaches [SlotTimeScreen]. "Далі" enables once a day is chosen.
/// MAS-39 — the master strip on the date/time steps opens that master's
/// public profile in booking context (no book CTA), for a CLIENT's new
/// booking AND reschedule alike (user, 2026-11-16: every master card at the
/// top of a page opens the profile). `push`, so the profile's back button /
/// system back returns here with the picked day and slot intact (the picker
/// state lives in providers scoped above this route). `null` (inert) on every
/// provider/staff viewer (`hideMasterIdentity`, or a non-CLIENT session — the
/// profile route is `clientOnlyGuard`ed) and on an empty master id.
VoidCallback? _slotMasterTap(
  BuildContext context,
  WidgetRef ref,
  BookingSlotPickerArgs args,
) {
  if (args.hideMasterIdentity) return null;
  return clientMasterProfileTap(context, ref, args.master.id);
}

/// M559 — which unavailable days stay tappable (faint face kept) on the date
/// step. Returns `null` unless [BookingSlotPickerArgs.allowAddHours] (client
/// mode never gets the add-hours affordance, even if an effective-schedule map
/// were somehow present). For the provider walk-in chain a day is tappable when
/// it is in the future, within [kAddHoursHorizonDays], and the provider's
/// effective schedule for it is LOADED and knows the day. While the month is
/// still loading the predicate is false (no dead tap). Past / beyond-horizon
/// days stay untappable.
///
/// The horizon and the day lookup map are built ONCE per build, not per cell.
@visibleForTesting
bool Function(DateTime)? addHoursTappablePredicate(
  BookingSlotPickerArgs args,
  DateTime today,
  List<EffectiveDay>? effectiveDays,
) {
  if (!args.allowAddHours) return null;
  final DateTime horizon = DateTime(
    today.year,
    today.month,
    today.day + kAddHoursHorizonDays,
  );
  int key(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
  final Map<int, EffectiveDay> byDay = <int, EffectiveDay>{
    if (effectiveDays != null)
      for (final EffectiveDay d in effectiveDays) key(d.date): d,
  };
  return (DateTime day) {
    if (day.isBefore(today) || day.isAfter(horizon)) return false;
    return byDay.containsKey(key(day));
  };
}

class SlotDateScreen extends ConsumerStatefulWidget {
  const SlotDateScreen({super.key, required this.args});

  final BookingSlotPickerArgs args;

  @override
  ConsumerState<SlotDateScreen> createState() => _SlotDateScreenState();
}

class _SlotDateScreenState extends ConsumerState<SlotDateScreen> {
  /// Booking horizon — 3 months out. Matches the master schedule's own
  /// period-range picker horizon; no backend signal dictates a different cap.
  static const int _horizonMonths = 3;

  /// "Today", Kyiv-anchored — RE-DERIVED on every read, never captured once.
  ///
  /// Kyiv-anchored (backlog :226): slot availability is a Kyiv-day concept on
  /// the backend (`SlotCalculationService`'s `atStartOfDay(TimeZones.KYIV)`),
  /// so "today" — which gates the calendar's past-day cells and anchors the
  /// booking horizon below — must be the Kyiv day, not the device's own. See
  /// `shared/time/kyiv_day.dart`.
  ///
  /// Was captured once in `initState`, which froze the past-day gate for the
  /// life of the screen: a picker left open across Kyiv midnight kept greying
  /// out the day that had just BECOME today (and kept the day that had just
  /// become yesterday tappable). Reading it per build instead means every
  /// repaint — including the one that follows any tap on this screen — sees
  /// the live Kyiv day. `clockProvider` is a `keepAlive` seam whose value is
  /// a `DateTime Function()`, so this is `ref.read` (nothing to react to), and
  /// the derivation is one tz-database lookup.
  ///
  /// Read exactly ONCE per build and threaded down as a parameter (never
  /// re-read per use, and never per calendar cell — see [_availabilityFrom]).
  /// That is a CORRECTNESS requirement, not a micro-optimisation: six
  /// independent reads inside one build are not atomic, so a build straddling
  /// Kyiv midnight could hand [MonthCalendar] a `today` from day N alongside
  /// an `isAvailable` predicate built from day N+1 — one frame with the wrong
  /// cell greyed out.
  DateTime get _today => kyivToday(ref.read(clockProvider));

  DateTime _firstMonth(DateTime today) => DateTime(today.year, today.month, 1);

  DateTime _lastMonth(DateTime today) =>
      DateTime(today.year, today.month + _horizonMonths, 1);

  /// Backing store for [_visibleMonth] — the month the user has paged to.
  late DateTime _pagedMonth;

  /// The month grid to render: [_pagedMonth] clamped UP to the live
  /// [_firstMonth] floor. Because that floor is re-derived from the current
  /// Kyiv day, a midnight rollover into a new month moves it forward; without
  /// the clamp the grid would sit on a month that is now entirely in the past,
  /// with its «prev» arrow already disabled.
  ///
  /// Only the LOWER bound is clamped here. [_lastMonth] is
  /// `today + _horizonMonths`, so the very rollover that pushes the floor up
  /// pushes the ceiling up by the same month — it only ever moves FORWARD.
  /// [_pagedMonth] is never written above it: «next» is wired to `null` once
  /// the visible month reaches it (see [_calendarBody]), and `initState`
  /// clamps a caller-supplied seed month DOWN to it (phase 487 — an `at=`
  /// past the horizon opens the last bookable month with no day selected).
  DateTime _visibleMonth(DateTime today) {
    final DateTime first = _firstMonth(today);
    return _pagedMonth.isBefore(first) ? first : _pagedMonth;
  }

  @override
  void initState() {
    super.initState();
    // Phase 275 D5 — seed the visible month from `args.initialVisibleDate`
    // when the caller supplied one (the salon schedule hub, opening the
    // picker for an unscheduled row while another row is already
    // scheduled). `_visibleMonth`'s own floor-clamp still applies on every
    // read, so a stale/past seed can never strand the grid before `_today`.
    //
    // Phase 487 — a create seed (the empty week-grid tap) opens on ITS month
    // instead; the two are never set together (the seed is walk-in only, the
    // visible-date hint is the salon hub's).
    //
    // A seed month past the booking horizon (a hand-crafted `at=` months out)
    // is clamped DOWN to [_lastMonth] and the create seed is dropped — the
    // phase rule «seed day not bookable → no day selected, month only».
    final DateTime today = _today;
    final DateTime lastMonth = _lastMonth(today);
    final BookingCreateSeed? rawSeed = widget.args.seed;
    final DateTime? seed = rawSeed?.dayToken ?? widget.args.initialVisibleDate;
    final DateTime? seedMonth = seed != null
        ? DateTime(seed.year, seed.month, 1)
        : null;
    final bool beyondHorizon =
        seedMonth != null && seedMonth.isAfter(lastMonth);
    final BookingCreateSeed? createSeed = beyondHorizon ? null : rawSeed;
    _pagedMonth = beyondHorizon ? lastMonth : (seedMonth ?? _firstMonth(today));
    if (createSeed != null) {
      _seedDaySub = ref.listenManual<AsyncValue<List<WorkingDay>>>(
        workingDaysProvider(_workingDaysQuery(_visibleMonth(_today))),
        (_, AsyncValue<List<WorkingDay>> next) =>
            _onSeedWorkingDays(createSeed, next),
        fireImmediately: true,
      );
    }
  }

  @override
  void dispose() {
    _seedDaySub?.close();
    super.dispose();
  }

  // ── Phase 487 — create seed, applied ONCE per screen instance (D4) ───────

  /// Keeps the seed month's working-days query observed until it first
  /// resolves; closed right after (or on dispose).
  ProviderSubscription<AsyncValue<List<WorkingDay>>>? _seedDaySub;

  /// The seed month's working days have resolved (or failed) — the seed has
  /// been consumed and is never re-applied.
  bool _seedApplied = false;

  /// The user tapped a day or paged the month: from then on the seed never
  /// selects anything (D4 — no re-snap after a user choice).
  bool _userActed = false;

  void _onSeedWorkingDays(
    BookingCreateSeed seed,
    AsyncValue<List<WorkingDay>> next,
  ) {
    if (_seedApplied || (!next.hasValue && !next.hasError)) return;
    _seedApplied = true;
    final List<WorkingDay>? days = next.value;
    // Post-frame: this can fire synchronously from `initState`
    // (`fireImmediately`), where writing `slotPickerProvider` is illegal.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _seedDaySub?.close();
      _seedDaySub = null;
      if (!mounted || _userActed || days == null) return;
      final DateTime day = seed.dayToken;
      final DateTime today = _today;
      // Same predicate the calendar renders with: a day off, a closed or
      // fully-booked day, or a past day selects nothing (month only).
      if (!_availabilityFrom(days, today)(day)) return;
      _applySeed(seed, day);
    });
  }

  /// Selects the seed day exactly as a user tap does ([_selectDay]), then —
  /// once that day's slots land — the seed's slot per [pickSeededSlot] (D3).
  Future<void> _applySeed(BookingCreateSeed seed, DateTime day) async {
    await _selectDay(day);
    if (!mounted || _userActed) return;
    final SlotPickerState state = ref.read(slotPickerProvider);
    if (state.selectedDate != day || state.selectedSlot != null) return;
    final List<BookingSlot>? slots = state.slots.value;
    if (slots == null) return;
    final List<DateTimeRange> windows = widget.args.excludeWindows;
    final BookingSlot? pick = pickSeededSlot(<BookingSlot>[
      for (final BookingSlot s in slots)
        if (!windows.any(
          (DateTimeRange w) => timeWindowsOverlap(
            aStart: s.startAt,
            aEnd: s.endAt,
            bStart: w.start,
            bEnd: w.end,
          ),
        ))
          s,
    ], seed);
    if (pick == null) return;
    ref.read(slotPickerProvider.notifier).selectSlot(pick);
  }

  /// A user day tap — cancels any pending seed before selecting.
  void _onUserSelectDay(DateTime day) {
    _userActed = true;
    if (widget.args.allowAddHours) {
      _onWalkInSelectDay(day);
      return;
    }
    _selectDay(day);
  }

  /// M559 — the provider walk-in day tap. The day is selected exactly like any
  /// other (so a faint day gets the same selected trough, and keeps it after
  /// «Скасувати»); a day that is NOT publicly bookable and has no hours at all
  /// (day off / no schedule) additionally opens the add-hours popup. A fully
  /// booked working day just selects — its time step offers the add-hours CTA.
  Future<void> _onWalkInSelectDay(DateTime day) async {
    final List<WorkingDay>? known = _lastWorkingDays;
    final bool bookable =
        known != null && _availabilityFrom(known, _today)(day);
    unawaited(_selectDay(day));
    if (bookable) return;
    // The day cell is only tappable once the effective month has loaded (see
    // [addHoursTappablePredicate]); awaiting the future keeps a racing tap from being
    // silently dropped.
    EffectiveDay? effective;
    try {
      effective = effectiveDayFor(
        await ref.read(
          effectiveScheduleProvider(
            _addHoursScope(),
            addHoursMonthRange(day),
          ).future,
        ),
        day,
      );
    } on Object {
      return;
    }
    if (!mounted) return;
    if (effective == null) return;
    final AddHoursDayKind kind = addHoursDayKindOf(effective);
    if (kind == AddHoursDayKind.working) return;
    final bool? add = await showAddHoursPopup(
      context,
      noSchedule: kind == AddHoursDayKind.noSchedule,
    );
    if (add != true || !mounted) return;
    final bool saved = await runAddHoursFlow(
      context: context,
      ref: ref,
      args: widget.args,
      day: day,
    );
    if (saved && mounted) await _goToTime();
  }

  /// The add-hours schedule scope for this viewer's session role.
  ScheduleScope _addHoursScope() => addHoursScopeFor(
    widget.args,
    role: ref.read(authProvider.select(authUserRoleSettledOrNull)),
  );

  /// Loading-flash fix (mirrors `MasterScheduleScreen`'s `_lastDays` visual
  /// pattern, NOT its keepAlive cache lifetime — see
  /// `working_days_notifier.dart`'s file header): the last successfully
  /// resolved working-days list, retained across a month-step so the grid
  /// does not flash to a full-screen spinner while the new month's fetch is
  /// still in flight. When it is showing while a DIFFERENT month's fetch is
  /// pending, its dates simply won't match the new grid's day keys, so
  /// [_availabilityFrom] conservatively renders every cell as non-working
  /// (never a false "available") until the fresh month's data lands — the
  /// thin top progress line (see [_calendarBody]) signals that fetch is
  /// still in flight. Never explicitly cleared — a stale-but-OK list is
  /// always preferable to nothing once we have one, and it is naturally
  /// superseded the next time a fetch resolves.
  List<WorkingDay>? _lastWorkingDays;

  /// The family key for `workingDaysProvider`, scoped to the master carried
  /// by [widget.args], the currently-visible month, and the PRIMARY service.
  ///
  /// Passing `services.first.id` (Phase 14.20) is the fix for the
  /// calendar-vs-slots disagreement: it puts working-days into the backend's
  /// availability-aware mode, so a day's `working` flag now means "this
  /// service's full duration fits a free range starting >= now+15min" — the
  /// SAME computation `getMasterSlots` runs. Before, the flag was
  /// schedule-shape (duration-blind), so a day could show selectable yet have
  /// zero bookable slots. `services.first` is the operative/primary service for
  /// the whole independent-master flow (slot fetch in [_selectDay] + booking
  /// creation in [SlotTimeScreen._confirm] both key off it), so gating the
  /// calendar on the same id keeps all three consistent.
  WorkingDaysQuery _workingDaysQuery(DateTime visibleMonth) =>
      workingDaysQueryFor(widget.args, visibleMonth, serviceIds: _serviceIds);

  /// The visit's ordered service ids — the single availability request and the
  /// eventual `POST /appointments` both key off this exact ordered list.
  /// `widget.args.services` is immutable for this screen's life, so the list is
  /// built once (the freezed value-equal query key already absorbs identity —
  /// this just avoids re-allocating a fresh `List<String>` on each access).
  late final List<String> _serviceIds = serviceIdsFor(widget.args);

  static int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  /// Builds the [MonthCalendar.isAvailable] predicate from a resolved
  /// working-days list: not in the past AND the fetched set marks the day
  /// `working: true`. A day absent from the set (should not normally happen
  /// — the query always spans the full visible month) is treated
  /// conservatively as non-working rather than defaulting to tappable.
  ///
  /// [today] is the build's single Kyiv-day read, passed in rather than
  /// re-derived — the returned closure runs for all ~35-42 day cells of the
  /// grid, and it must agree with the `today` handed to [MonthCalendar] in the
  /// same frame (see [_today]).
  bool Function(DateTime) _availabilityFrom(
    List<WorkingDay> days,
    DateTime today,
  ) {
    final Map<int, bool> workingByDay = <int, bool>{
      for (final WorkingDay w in days) _dayKey(w.date): w.working,
    };
    return (DateTime day) {
      if (day.isBefore(today)) return false;
      return workingByDay[_dayKey(day)] ?? false;
    };
  }

  Future<void> _selectDay(DateTime day) {
    // MO-3: fetch availability for the WHOLE ordered visit selection — the
    // backend sizes each returned slot to the summed duration of all these
    // services performed back-to-back.
    return ref
        .read(slotPickerProvider.notifier)
        .loadSlots(
          masterId: widget.args.masterId,
          serviceIds: _serviceIds,
          date: day,
        );
  }

  void _prevMonth() {
    _userActed = true;
    final DateTime visible = _visibleMonth(_today);
    setState(() {
      _pagedMonth = DateTime(visible.year, visible.month - 1, 1);
    });
  }

  void _nextMonth() {
    _userActed = true;
    final DateTime visible = _visibleMonth(_today);
    setState(() {
      _pagedMonth = DateTime(visible.year, visible.month + 1, 1);
    });
  }

  // Phase 273 D2 follow-up — `SlotDateScreen` and `SlotTimeScreen` are TWO
  // separate `context.push`ed pages on the same Navigator (the nested
  // `routes: [...]` declaration in `app_router.dart` only expresses the URL
  // hierarchy; it does not merge them into one poppable unit). So a caller
  // that awaits THIS screen's own push (the salon hub, per phase-273 D2 —
  // it awaits `context.push<DateTime?>(RouteNames.bookingSlots, ...)`) is
  // awaiting the push happening HERE, not the nested 'time' push below.
  // `SlotTimeScreen`'s confirm branch only pops ITS OWN page (returning to
  // this screen) — so in return mode this screen must relay a genuinely
  // CONFIRMED result on up by popping itself too, carrying the same value.
  //
  // A `null` result means the client backed out of the time screen with the
  // ordinary back button — that must land back HERE (to pick a different
  // date), never auto-exit the picker; only a real `DateTime` propagates.
  // For every existing (non-return-mode) caller this `if` is dead code: the
  // confirm path there pushes `/booking/confirm` FORWARD instead of ever
  // popping this screen's 'time' push, so `result` never resolves during a
  // normal flow and this branch is simply never reached.
  //
  // mobile-perf MEDIUM finding, measured (not speculated) — this `pop(result)`
  // completes in the SAME microtask drain as `SlotTimeScreen._confirm`'s own
  // `context.pop(slot.startAt)`, before the first pop's reverse transition
  // paints a frame, so two Navigator pops land back-to-back inside one
  // frame-scheduling window. Measured with
  // `test/features/booking/presentation/slot_picker_test.dart` — group
  // "Phase 273 — relay pop frame timing (mobile-perf MEDIUM)" — stepping
  // frames by hand (`tester.pump(16ms)` in a loop, never `pumpAndSettle`)
  // across the whole relay and counting frames where `SlotDateScreen` painted
  // alone (unoccluded by `SlotTimeScreen`, hub not yet resolved): **0
  // frames**. The probe is falsifiable — an artificial 1s delay inserted
  // before this `pop` (and reverted) made the same test go RED with 33 such
  // frames, so the 0-count above is a real measurement, not an inert
  // assertion. Do NOT defer this pop with `SchedulerBinding
  // .instance.addPostFrameCallback` — that would cost a frame of latency on
  // every pick for a glitch that does not occur.
  Future<void> _goToTime() async {
    final Object? result = await context.pushOnce(
      RouteNames.bookingSlotsTime,
      extra: widget.args,
    );
    if (!widget.args.returnSlotToCaller || result is! DateTime) return;
    if (!mounted) return;
    context.pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Narrow watch (mobile-perf finding #3): this screen only ever renders
    // `selectedDate` (via `MonthCalendar` + `BookingSummaryBar.enabled`) —
    // never `state.slots`. Watching the full `SlotPickerState` meant every
    // `loadSlots()` call (AsyncLoading → resolved) rebuilt the whole screen,
    // including the ~35-42 cell month grid, twice per day-tap for state this
    // screen never displays.
    final DateTime? selectedDate = ref.watch(
      slotPickerProvider.select((SlotPickerState s) => s.selectedDate),
    );
    // The build's ONE Kyiv-day read — everything date-derived below hangs off
    // this single value so the frame is internally consistent (see [_today]).
    final DateTime today = _today;
    final DateTime visibleMonth = _visibleMonth(today);
    // Phase 14.14: the per-day working/non-working signal for the currently
    // visible month, re-derived (and re-watched) whenever `visibleMonth`
    // changes — see `_workingDaysQuery`.
    final AsyncValue<List<WorkingDay>> workingDaysAsync = ref.watch(
      workingDaysProvider(_workingDaysQuery(visibleMonth)),
    );
    // M559 — only the provider walk-in chain watches the effective schedule
    // (day kind for the add-hours popup); every other picker skips it.
    final List<EffectiveDay>? effectiveDays = widget.args.allowAddHours
        ? ref
              .watch(
                effectiveScheduleProvider(
                  addHoursScopeFor(
                    widget.args,
                    role: ref.watch(
                      authProvider.select(authUserRoleSettledOrNull),
                    ),
                  ),
                  addHoursMonthRange(visibleMonth),
                ),
              )
              .value
        : null;

    return Scaffold(
      backgroundColor: BrandColors.base,
      bottomNavigationBar: BookingSummaryBar(
        services: widget.args.services,
        ctaLabel: l10n.bookingNextCta,
        ctaIcon: Icons.arrow_forward_rounded,
        enabled: selectedDate != null,
        onAction: _goToTime,
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            BookingTopBar(
              title: l10n.bookingDateScreenTitle,
              backSemantics: l10n.registerBackStep,
              onBack: () => context.pop(),
              backKey: const Key('slot-picker-back'),
            ),
            // Walk-in path (phase-260): the viewer IS the master, so the
            // identity card that would otherwise show them their own strip
            // is not built at all — collection-`if`, never `Opacity`/
            // `Visibility`, so the `Hero` is genuinely not registered (see
            // the file header rationale below and phase-260 D2/D3).
            if (!widget.args.hideMasterIdentity) ...<Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  VelvetSpacing.lg,
                  VelvetSpacing.md,
                  VelvetSpacing.lg,
                  0,
                ),
                // Hero (jank fix): `SlotTimeScreen` renders its own `MasterStrip`
                // for the exact same master, and both screens are mounted on the
                // SAME `go_router` Navigator (see `app_router.dart`'s nested
                // `bookingSlots` / `bookingSlots/time` routes) via a real
                // `CupertinoPageTransitionsBuilder` push — so a shared `Hero` tag
                // lets the framework fly/hold this card across the transition
                // instead of the two independently-laid-out instances swapping
                // at mismatched y-offsets the instant the push settles.
                child: Hero(
                  tag: 'master-strip-${widget.args.master.id}',
                  // TAPPABLE per the policy on `MasterStrip.onTap` (MAS-39).
                  // Also the Hero SOURCE of the flight into «Час»: the
                  // profile route carries no `master-strip-*` Hero, so a tap
                  // flies nothing and the card stays in place under the
                  // pushed route; a tap cannot land mid-flight (the flying
                  // copy sits in an `IgnorePointer` overlay and `pushOnce`
                  // drops a second push while the first is in flight).
                  child: MasterStrip.fromMaster(
                    widget.args.master,
                    showRole: true,
                    showRating: true,
                    onTap: _slotMasterTap(context, ref, widget.args),
                  ),
                ),
              ),
              const SizedBox(height: VelvetSpacing.lg),
            ],
            // `_calendarBody`'s `MonthCalendar` self-pads horizontally by
            // `VelvetSpacing.lg` (its own outer `Padding`), so this explicit
            // wrap matches it exactly — mobile-backlog D4/D5:
            // `CalendarWeekdayBar` itself renders NO horizontal padding any
            // more (see `calendar_grid.dart`'s file header), so every caller,
            // this one included, now supplies the SAME inset its sibling grid
            // uses rather than relying on the bar's own (removed) self-pad.
            // `master_schedule_page.dart` mirrors this same pattern at its
            // own `CalendarWeekdayBar` usage.
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: VelvetSpacing.lg),
              child: CalendarWeekdayBar(),
            ),
            const SizedBox(height: VelvetSpacing.xs),
            Expanded(
              child: _calendarBody(
                l10n,
                selectedDate,
                workingDaysAsync,
                today,
                visibleMonth,
                effectiveDays,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Renders the month grid once the current month's working-days fetch has
  /// SOMETHING to show (fresh or cached-stale), a full-screen spinner on a
  /// genuine first load with nothing cached yet, or a retry state on error.
  /// Mirrors `MasterScheduleScreen._body`'s three-way split, simplified for
  /// this screen's single data source. `workingDaysProvider`'s phase-341
  /// keepAlive TTL is scoped to `serviceIds == null` queries only (see that
  /// file's `build()`) — this screen's `_workingDaysQuery` always carries
  /// `serviceIds` (availability-aware mode), so it never opts in and the
  /// error-retry below stays plain-autoDispose safe (see the `keepalive-safe`
  /// note on it).
  ///
  /// [today] and [visibleMonth] are the caller's already-derived values — see
  /// [_today] for why they are threaded rather than re-read here.
  Widget _calendarBody(
    AppLocalizations l10n,
    DateTime? selectedDate,
    AsyncValue<List<WorkingDay>> workingDaysAsync,
    DateTime today,
    DateTime visibleMonth,
    List<EffectiveDay>? effectiveDays,
  ) {
    if (workingDaysAsync.hasError) {
      return _WorkingDaysErrorBody(
        failure: workingDaysAsync.error!,
        // keepalive-safe: `_workingDaysQuery` always sets `serviceIds`
        // (availability-aware mode) — `working_days_notifier.dart`'s
        // phase-341 keepAlive only opens for `serviceIds == null` queries,
        // so this family member is never keepAlive-pinned and this invalidate
        // keeps its pre-341 plain-autoDispose semantics (immediate disposal
        // once unwatched, no queued-disposal race to lose).
        onRetry: () => ref.invalidate(
          workingDaysProvider(_workingDaysQuery(visibleMonth)),
        ),
      );
    }

    final List<WorkingDay>? resolvedDays = workingDaysAsync.value;
    if (resolvedDays != null) {
      _lastWorkingDays = resolvedDays;
    }

    final bool loading = workingDaysAsync.isLoading;
    final List<WorkingDay>? daysToRender =
        resolvedDays ?? (loading ? _lastWorkingDays : null);

    if (daysToRender == null) {
      // Genuine first load: nothing resolved yet for ANY month this screen
      // instance has shown.
      return const Center(
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }

    final Widget calendar = SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: MonthCalendar(
        key: const Key('booking-month-calendar'),
        visibleMonth: visibleMonth,
        today: today,
        selected: selectedDate,
        isAvailable: _availabilityFrom(daysToRender, today),
        tappableWhenUnavailable: addHoursTappablePredicate(
          widget.args,
          today,
          effectiveDays,
        ),
        onSelectDay: _onUserSelectDay,
        onPrevMonth: visibleMonth.isAfter(_firstMonth(today))
            ? _prevMonth
            : null,
        onNextMonth: visibleMonth.isBefore(_lastMonth(today))
            ? _nextMonth
            : null,
      ),
    );

    // Loading-flash fix: keep the (possibly stale-month) grid fully visible
    // and overlay a thin top progress line while a fetch is in flight — no
    // layout shift, dismissed the instant the fetch resolves. The genuine
    // first load never reaches here (it returned the spinner above).
    if (!loading) return calendar;
    return Stack(
      children: <Widget>[
        calendar,
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: LinearProgressIndicator(
              minHeight: 2,
              color: BrandColors.accent,
              backgroundColor: Colors.transparent,
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Working-days error body — neumorphic retry, mirroring
// `MasterScheduleScreen`'s `_ErrorBody`.
// ---------------------------------------------------------------------------

class _WorkingDaysErrorBody extends StatelessWidget {
  const _WorkingDaysErrorBody({required this.failure, required this.onRetry});

  final Object failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final String message = failure is Failure
        ? (failure as Failure).userMessage(context)
        : l10n.errUnknown;
    // Scrollable so the retry state cannot RenderFlex-overflow at a short
    // viewport. The slot this body renders into is only ~83px tall on an
    // 800×600 surface while a two-line message + CTA needs ~86px; a portrait
    // phone has room to spare, but a landscape phone, a split-screen window or
    // a large text scale does not, and an overflowing error state hides the
    // retry button that is the only way out of it.
    //
    // `LayoutBuilder` + `ConstrainedBox(minHeight: maxHeight)` is what keeps
    // the content VERTICALLY CENTRED while it is also scrollable. A bare
    // `SingleChildScrollView(child: Center(…))` does not: this body renders
    // into an `Expanded` (see `_calendarBody`'s call site), so the scroll view
    // hands its child UNBOUNDED height, `Center` collapses to its child's own
    // size, and the message + retry silently pin to the TOP of the calendar
    // area on every roomy viewport. Giving the child a minimum equal to the
    // viewport restores "centre when there is room, scroll when there is not".
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // `.isFinite` guard: an infinite `minHeight` is an assertion crash, and
        // this widget is one refactor away from a caller that does not bound
        // it (today it is always inside an `Expanded`). Falling back to 0
        // degrades to the old top-aligned layout instead of throwing.
        final double minHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 0.0;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(VelvetSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      message,
                      style: VelvetText.body(),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: VelvetSpacing.md),
                    NeumorphicButton(
                      key: const Key('booking-calendar-retry'),
                      label: l10n.retryLabel,
                      onPressed: onRetry,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Step 2b — time screen
// ---------------------------------------------------------------------------

/// "Оберіть час" — Ранок/День/Вечір time-chip clusters for the date chosen on
/// [SlotDateScreen]. "Підтвердити" enables once a slot is chosen and pushes
/// `RouteNames.bookingConfirm`.
class SlotTimeScreen extends ConsumerWidget {
  const SlotTimeScreen({super.key, required this.args});

  final BookingSlotPickerArgs args;

  static const Uuid _uuid = Uuid();

  void _confirm(BuildContext context, BookingSlot slot) {
    // Phase 273 D2 — the salon schedule hub opens this picker for exactly
    // ONE service and awaits the popped `DateTime?` instead of the picker
    // pushing forward to `/booking/confirm` itself (the hub owns the
    // eventual multi-booking submit). Every existing caller leaves
    // `returnSlotToCaller` at its default `false` and is unaffected.
    if (args.returnSlotToCaller) {
      context.pop(slot.startAt);
      return;
    }
    // MO-3: the whole multi-service visit shares ONE start time and ONE
    // idempotency key. The key is minted here ONCE per submit attempt (per tap
    // that reaches confirm) via `Uuid().v4()` (CSPRNG-backed) and carried on the
    // args, so a retry on the confirm screen reuses it unchanged (de-dupes an
    // ambiguously-failed `POST /appointments`) while backing out and re-picking
    // a new time mints a fresh key. The single `createAppointment` submit runs
    // on `BookingConfirmScreen`, not here.
    context.pushOnce(
      RouteNames.bookingConfirm,
      extra: BookingConfirmArgs(
        masterId: args.masterId,
        master: args.master,
        services: args.services,
        startAt: slot.startAt,
        idempotencyKey: _uuid.v4(),
        rescheduleBookingId: args.rescheduleBookingId,
        rescheduleAppointmentId: args.rescheduleAppointmentId,
        // SALON DOT SET (2026-09-19) — forwarded verbatim; `null` on every
        // path but a reschedule started from a salon «Записи» board, so this
        // chain link is inert everywhere else.
        rescheduleSalonId: args.rescheduleSalonId,
        guest: args.guest,
        hideMasterIdentity: args.hideMasterIdentity,
        rescheduleTargetIsWalkIn: args.rescheduleTargetIsWalkIn,
        rescheduleClientName: args.rescheduleClientName,
        rescheduleClientPhone: args.rescheduleClientPhone,
        rescheduleClientAvatarUrl: args.rescheduleClientAvatarUrl,
        rescheduleClientInitials: args.rescheduleClientInitials,
        rescheduleClientRating: args.rescheduleClientRating,
        rescheduleClientReviewCount: args.rescheduleClientReviewCount,
        // VENUE ADDRESS (2026-09-18) — forwarded verbatim; `null` on every
        // create path, so this chain link is inert there.
        venueStreet: args.venueStreet,
        venueBuildingNo: args.venueBuildingNo,
        venueCity: args.venueCity,
        venueLocationNote: args.venueLocationNote,
        // Phase 383 — forwarded verbatim; `null` everywhere but the owner
        // master-mode walk-in chain.
        returnRoute: args.returnRoute,
        // M569 — forwarded verbatim; `null` keeps the confirm strip inert.
        clientCardBase: args.clientCardBase,
        clientCardRef: args.clientCardRef,
      ),
    );
  }

  /// M559 — the one sentence of the walk-in empty state, per day kind (an
  /// unknown day reads as the fully-booked case).
  static String _addHoursEmptyMessage(
    AppLocalizations l10n,
    EffectiveDay? day,
  ) => switch (day == null ? AddHoursDayKind.working : addHoursDayKindOf(day)) {
    AddHoursDayKind.dayOff => l10n.bookingNoSlotsDayOffMessage,
    AddHoursDayKind.noSchedule => l10n.bookingNoSlotsNoScheduleMessage,
    AddHoursDayKind.working => l10n.bookingNoSlotsFullyBookedMessage,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    // Narrow watch (mobile-perf finding): mirrors `SlotDateScreen`'s own fix
    // above. `SlotPickerState` has no `==` override, so a raw
    // `ref.watch(slotPickerProvider)` treats EVERY `state = state.copyWith(…)`
    // assignment as "changed" — including a no-op re-tap of the
    // already-selected slot — and rebuilds the whole tree (`MasterStrip`,
    // `_SlotsSection`) every time, even though this screen's
    // three field reads below (`selectedDate`, `selectedSlot`, `slots`) each
    // have proper value equality (`DateTime`, freezed `BookingSlot`,
    // `AsyncValue`). Selecting them individually means an unchanged field
    // never re-triggers this build, while a genuinely changed one still does
    // (`selectSlot()` → `selectedSlot`; a still-in-flight `loadSlots()` fetch
    // resolving after "Далі" was tapped early → `slots`).
    final DateTime? selectedDate = ref.watch(
      slotPickerProvider.select((SlotPickerState s) => s.selectedDate),
    );
    final BookingSlot? selectedSlot = ref.watch(
      slotPickerProvider.select((SlotPickerState s) => s.selectedSlot),
    );
    final AsyncValue<List<BookingSlot>> slotsAsync = ref.watch(
      slotPickerProvider.select((SlotPickerState s) => s.slots),
    );
    // M559 — the walk-in chain's effective day (empty-state sentence); `null`
    // everywhere else, where the effective schedule is never watched.
    // `.select` on the selected day only — another day's change in the month
    // never rebuilds this screen.
    final EffectiveDay? effectiveDay =
        args.allowAddHours && selectedDate != null
        ? ref.watch(
            effectiveScheduleProvider(
              addHoursScopeFor(
                args,
                role: ref.watch(authProvider.select(authUserRoleSettledOrNull)),
              ),
              addHoursMonthRange(selectedDate),
            ).select(
              (AsyncValue<List<EffectiveDay>> a) =>
                  effectiveDayFor(a.value, selectedDate),
            ),
          )
        : null;

    if (selectedDate == null) {
      // Defensive: this route is only reachable via SlotDateScreen's "Далі",
      // which requires a selected date first — reaching it without one (e.g.
      // a stale deep link) is a broken-flow edge case, not a normal path.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    final int totalMinutes = args.services.fold<int>(
      0,
      (int sum, service) => sum + service.durationMinutes,
    );
    final String? windowLabel = selectedSlot == null
        ? null
        : formatBookingWindow(
            selectedSlot.startAt,
            selectedSlot.startAt.add(Duration(minutes: totalMinutes)),
          );

    return Scaffold(
      backgroundColor: BrandColors.base,
      bottomNavigationBar: BookingSummaryBar(
        services: args.services,
        ctaLabel: l10n.bookingConfirmCta,
        ctaIcon: Icons.check_circle_outline_rounded,
        enabled: selectedSlot != null,
        showChosenWindow: true,
        chosenWindowLabel: windowLabel,
        onAction: selectedSlot == null
            ? () {}
            : () => _confirm(context, selectedSlot),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            BookingTopBar(
              title: l10n.bookingTimeScreenTitle,
              backSemantics: l10n.bookingTimeScreenBackSemantics,
              onBack: () => context.pop(),
              backKey: const Key('slot-picker-back'),
            ),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  VelvetSpacing.lg,
                  // Jank fix: matches `SlotDateScreen`'s established
                  // top-bar-bottom(`sm`) + own-top-inset(`md`) = 24dp total gap
                  // above `MasterStrip` (that screen's spacing predates this
                  // one — `MasterStrip` was only added here afterwards, see
                  // below). Was `VelvetSpacing.sm` (16dp total), which put the
                  // incoming card 8dp higher than the outgoing one relative to
                  // the shared `BookingTopBar`, visibly hopping the card the
                  // instant the push transition settled.
                  VelvetSpacing.md,
                  VelvetSpacing.lg,
                  VelvetSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Phase 14.1 follow-up: mirrors `SlotDateScreen`'s own
                    // `MasterStrip` placement (and `master_schedule_page.dart`'s
                    // persistent-strip pattern for the salon-booking flow) so
                    // the "who you're booking with" context survives the
                    // date → time step, not just the date screen. No extra
                    // horizontal `Padding` wrapper here (unlike
                    // `SlotDateScreen`'s) — this screen's enclosing
                    // `SingleChildScrollView` already applies
                    // `VelvetSpacing.lg` horizontal padding to every child.
                    //
                    // Jank fix: now wrapped in a `Hero` sharing
                    // `SlotDateScreen`'s exact tag (`master-strip-<id>`) so the
                    // framework flies/holds this card across the real
                    // `CupertinoPageTransitionsBuilder` push between the two
                    // nested `go_router` routes (both mounted on the same
                    // Navigator — see `app_router.dart`), instead of the two
                    // independently-laid-out instances swapping at mismatched
                    // y-offsets the instant the transition settles. Previously
                    // carried no `Hero`/shared-element tag or `GlobalKey`.
                    //
                    // Phase 14.1 correction: this screen used to ALSO render a
                    // `_DayHeaderChip` (day label + master name/role + a
                    // "change date" CTA) directly below `MasterStrip`. Once
                    // `MasterStrip` was added, that chip's master-identity
                    // line became a pure duplicate of `MasterStrip`'s own
                    // content, so the chip was removed outright rather than
                    // kept as a second card — this screen shows exactly ONE
                    // card at the top. Its "change date" affordance is not
                    // lost: `BookingTopBar`'s back button (`onBack: () =>
                    // context.pop()`) already pops back to `SlotDateScreen`,
                    // which is the exact same action the removed chip's
                    // `onChange` performed.
                    // Walk-in path (phase-260): mirrors the date screen's
                    // guard — the viewer IS the master, so this card and its
                    // `Hero` are not built at all (collection-`if`, D2/D3).
                    if (!args.hideMasterIdentity) ...<Widget>[
                      Hero(
                        tag: 'master-strip-${args.master.id}',
                        // TAPPABLE per the policy on `MasterStrip.onTap`
                        // (MAS-39); Hero safety as on the date screen.
                        child: MasterStrip.fromMaster(
                          args.master,
                          showRole: true,
                          showRating: true,
                          onTap: _slotMasterTap(context, ref, args),
                        ),
                      ),
                      const SizedBox(height: VelvetSpacing.lg),
                    ],
                    _SlotsSection(
                      slotsAsync: slotsAsync,
                      selectedSlot: selectedSlot,
                      onSelectSlot: (BookingSlot slot) => ref
                          .read(slotPickerProvider.notifier)
                          .selectSlot(slot),
                      onChangeDate: () => context.pop(),
                      excludeWindows: args.excludeWindows,
                      // Phase 274 D5 — the ONLY service this picker instance
                      // is scheduling (the salon hub always opens it with a
                      // one-element `services` list, phase-273 D3); the
                      // fully-excluded-day empty state names this service so
                      // the client can see WHICH pick made the day
                      // unavailable, instead of a lying generic message.
                      conflictServiceName: args.services.first.name,
                      // Phase 487 — a seeded picker scrolls its preselected
                      // chip into view; unseeded pickers are untouched.
                      scrollSelectedIntoView: args.seed != null,
                      // M559 — null (every non-walk-in picker) keeps the
                      // empty state and the chips exactly as before.
                      onAddHours: args.allowAddHours
                          ? () => runAddHoursFlow(
                              context: context,
                              ref: ref,
                              args: args,
                              day: selectedDate,
                            )
                          : null,
                      addHoursEmptyMessage: args.allowAddHours
                          ? _addHoursEmptyMessage(l10n, effectiveDay)
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Slots section (Ранок / День / Вечір clusters)
// ---------------------------------------------------------------------------

class _SlotsSection extends StatefulWidget {
  const _SlotsSection({
    required this.slotsAsync,
    required this.selectedSlot,
    required this.onSelectSlot,
    required this.onChangeDate,
    required this.conflictServiceName,
    this.excludeWindows = const <DateTimeRange>[],
    this.scrollSelectedIntoView = false,
    this.onAddHours,
    this.addHoursEmptyMessage,
  });

  final AsyncValue<List<BookingSlot>> slotsAsync;
  final BookingSlot? selectedSlot;
  final ValueChanged<BookingSlot> onSelectSlot;

  /// Phase 14.15 — the "Обрати іншу дату" CTA on the fully-booked-day empty
  /// state pops back to [SlotDateScreen], mirroring `BookingTopBar`'s own
  /// back-button action on this screen.
  final VoidCallback onChangeDate;

  /// Phase 274 D2 — windows to hide from the candidate list, one per OTHER
  /// service already scheduled in the same multi-service draft. Defaults to
  /// empty so every existing caller (which never sets it) renders exactly
  /// as before.
  final List<DateTimeRange> excludeWindows;

  /// Phase 274 D5 — the service THIS picker instance is scheduling, used
  /// only by [_AllSlotsExcludedEmptyState] to name what conflicted.
  final String conflictServiceName;

  /// Phase 487 — when `true` (a seeded picker), the selected chip is
  /// scrolled into view ONCE, on the first build that shows it. `false` (the
  /// default, every unseeded picker) builds exactly today's tree.
  final bool scrollSelectedIntoView;

  /// M559 — walk-in only. Non-null swaps the empty state for its add-hours
  /// variant and adds the «+ Додати ще години» link under the chips; `null`
  /// (default) keeps today's look.
  final VoidCallback? onAddHours;

  /// M559 — the empty-state sentence for the add-hours variant.
  final String? addHoursEmptyMessage;

  @override
  State<_SlotsSection> createState() => _SlotsSectionState();
}

class _SlotsSectionState extends State<_SlotsSection> {
  /// Phase 487 — the one-time [_SlotsSection.scrollSelectedIntoView] scroll
  /// has been scheduled.
  bool _scrolledToSelected = false;

  void _maybeScrollToSelected() {
    final BookingSlot? selected = widget.selectedSlot;
    if (!widget.scrollSelectedIntoView ||
        _scrolledToSelected ||
        selected == null) {
      return;
    }
    _scrolledToSelected = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final BuildContext? chip = _findChip(_chipKey(selected));
      if (chip == null) return;
      // A jump, not an animation: it lands with the page's own push
      // transition, before the user has looked at the list.
      Scrollable.ensureVisible(chip, alignment: 0.5);
    });
  }

  /// Locates the chip by its own [_chipKey] — no wrapper widget, so a
  /// selection change never reparents (remounts) a stateful [SlotChip] and
  /// its press/selection animations run uncut. One-time walk of this
  /// section's subtree.
  BuildContext? _findChip(Key key) {
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget.key == key) {
        found = e;
        return;
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  static Key _chipKey(BookingSlot s) =>
      Key('slot-chip-${s.startAt.toIso8601String()}');

  // Memoized time-of-day buckets (mobile-perf finding #5): bucketing `slots`
  // into Ранок/День/Вечір doesn't depend on `selectedSlot`, but this widget
  // used to redo the O(n) bucketing loop on every rebuild — including the
  // rebuild triggered by simply tapping a time chip (which only ever changes
  // `selectedSlot`, never `slots`). Cache the three buckets and only
  // recompute when the underlying `slots` list identity changes. The memo now
  // also saves an O(n) tz conversion per rebuild (see [_bucketsFor]).
  List<BookingSlot>? _cachedSlots;
  (List<BookingSlot>, List<BookingSlot>, List<BookingSlot>)? _cachedBuckets;

  /// Phase 274 D2 — memoized exclusion filter, mirroring [_bucketsFor]'s own
  /// identity-keyed cache. When [_SlotsSection.excludeWindows] is empty
  /// (every existing caller) this returns [rawSlots] UNCHANGED (same list
  /// identity) — the exclusion feature is then a true no-op, including for
  /// [_bucketsFor]'s downstream cache below.
  List<BookingSlot>? _cachedRawSlots;
  List<BookingSlot>? _cachedFilteredSlots;

  List<BookingSlot> _excludeConflicts(List<BookingSlot> rawSlots) {
    final List<BookingSlot>? cached = _cachedFilteredSlots;
    if (cached != null && identical(_cachedRawSlots, rawSlots)) {
      return cached;
    }
    final List<DateTimeRange> windows = widget.excludeWindows;
    final List<BookingSlot> filtered = windows.isEmpty
        ? rawSlots
        : <BookingSlot>[
            for (final BookingSlot s in rawSlots)
              if (!windows.any(
                (DateTimeRange w) => timeWindowsOverlap(
                  aStart: s.startAt,
                  aEnd: s.endAt,
                  bStart: w.start,
                  bEnd: w.end,
                ),
              ))
                s,
          ];
    _cachedRawSlots = rawSlots;
    _cachedFilteredSlots = filtered;
    return filtered;
  }

  /// Splits [slots] into morning / afternoon / evening on the KYIV wall-clock
  /// hour.
  ///
  /// `BookingSlot.startAt` is a canonical UTC instant (built_value deserializes
  /// the ISO-8601 wire value with `.toUtc()`), so `startAt.hour` is the UTC
  /// hour — uniformly 2-3h behind the Kyiv hour the chip beside the heading
  /// actually renders (`formatSlotTime` → `toBeauticaTime`). Bucketing on it
  /// filed a 13:00-15:00 Kyiv working day entirely under «Ранок». This is not
  /// a device-zone leak — it was wrong on every device, Kyiv ones included —
  /// so the fix is the market zone, not the host's: `toBeauticaTime(...).hour`,
  /// the same derivation the visible label goes through.
  ///
  /// The chip `Key`s deliberately stay on the raw UTC ISO string (see
  /// [_group]) — they are identity, not display.
  (List<BookingSlot>, List<BookingSlot>, List<BookingSlot>) _bucketsFor(
    List<BookingSlot> slots,
  ) {
    final (List<BookingSlot>, List<BookingSlot>, List<BookingSlot>)? cached =
        _cachedBuckets;
    if (cached != null && identical(_cachedSlots, slots)) {
      return cached;
    }
    final List<BookingSlot> morning = <BookingSlot>[];
    final List<BookingSlot> afternoon = <BookingSlot>[];
    final List<BookingSlot> evening = <BookingSlot>[];
    for (final BookingSlot s in slots) {
      final int hour = toBeauticaTime(s.startAt).hour;
      if (hour < 12) {
        morning.add(s);
      } else if (hour < 17) {
        afternoon.add(s);
      } else {
        evening.add(s);
      }
    }
    final (List<BookingSlot>, List<BookingSlot>, List<BookingSlot>) result = (
      morning,
      afternoon,
      evening,
    );
    _cachedSlots = slots;
    _cachedBuckets = result;
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(l10n.bookingFreeTimeHeading, style: VelvetText.subheading16),
        const SizedBox(height: VelvetSpacing.md),
        widget.slotsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: VelvetSpacing.lg),
            child: Center(
              child: SizedBox(
                height: 28,
                width: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: BrandColors.accent,
                ),
              ),
            ),
          ),
          error: (Object e, StackTrace _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.lg),
            child: Text(
              l10n.bookingDayUnavailableState,
              style: VelvetText.feedback(BrandColors.muted),
            ),
          ),
          data: (List<BookingSlot> rawSlots) {
            if (rawSlots.isEmpty) {
              // Phase 14.15 — a resolved-but-empty result means the day IS a
              // working day (it passed the Phase 14.14 calendar gate to get
              // here) that happens to be fully booked — distinct from the
              // `error` branch above (a genuine fetch failure), which keeps
              // the older generic "unavailable" copy.
              return _NoSlotsEmptyState(
                onChangeDate: widget.onChangeDate,
                onAddHours: widget.onAddHours,
                message: widget.addHoursEmptyMessage,
              );
            }
            final List<BookingSlot> slots = _excludeConflicts(rawSlots);
            if (slots.isEmpty) {
              // Phase 274 D5 — the master genuinely HAS free slots on this
              // day (rawSlots is non-empty) but every one of them collides
              // with a window the client already scheduled for another
              // service — distinct from the fully-booked case above, which
              // would be a lie about the master's own availability here.
              return _AllSlotsExcludedEmptyState(
                conflictServiceName: widget.conflictServiceName,
                onChangeDate: widget.onChangeDate,
              );
            }
            final (
              List<BookingSlot> morning,
              List<BookingSlot> afternoon,
              List<BookingSlot> evening,
            ) = _bucketsFor(
              slots,
            );
            _maybeScrollToSelected();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (morning.isNotEmpty) ...<Widget>[
                  _group(l10n.bookingMorningLabel, morning),
                  const SizedBox(height: VelvetSpacing.md),
                ],
                if (afternoon.isNotEmpty) ...<Widget>[
                  _group(l10n.bookingAfternoonLabel, afternoon),
                  const SizedBox(height: VelvetSpacing.md),
                ],
                if (evening.isNotEmpty)
                  _group(l10n.bookingEveningLabel, evening),
                if (widget.onAddHours != null) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.lg),
                  _AddMoreHoursLink(onTap: widget.onAddHours!),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _group(String label, List<BookingSlot> group) {
    return SlotGroup(
      label: label,
      children: <Widget>[for (final BookingSlot s in group) _chip(s)],
    );
  }

  Widget _chip(BookingSlot s) => SizedBox(
    width: 74,
    child: SlotChip(
      key: _chipKey(s),
      time: formatSlotTime(s.startAt),
      available: s.available,
      selected: widget.selectedSlot == s,
      onTap: () => widget.onSelectSlot(s),
    ),
  );
}

// ---------------------------------------------------------------------------
// Phase 14.15 — _NoSlotsEmptyState: the fully-booked-day empty state.
//
// Renders when [SlotPickerNotifier.loadSlots] resolves SUCCESSFULLY to an
// empty list — i.e. the chosen day passed the Phase 14.14 calendar gate (it
// IS a working day), but every slot on it is already booked out. Mirrors the
// icon + centered-text composition of
// `MasterScheduleScreen`'s `_DayOffEmptyState`, plus a "Обрати іншу дату" CTA
// (the same back-to-`SlotDateScreen` affordance `BookingTopBar`'s back
// button already exposes above) so the client isn't left at a dead end.
// ---------------------------------------------------------------------------
class _NoSlotsEmptyState extends StatelessWidget {
  const _NoSlotsEmptyState({
    required this.onChangeDate,
    this.onAddHours,
    this.message,
  });

  final VoidCallback onChangeDate;

  /// M559 (additive) — walk-in only. Non-null renders ONE [message] sentence,
  /// the primary «Додати години на цей день» and a quiet «Обрати іншу дату»;
  /// `null` (every other caller) keeps the original title/body/«Змінити».
  final VoidCallback? onAddHours;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final VoidCallback? addHours = onAddHours;
    if (addHours != null) {
      return Padding(
        key: const Key('booking-no-slots-empty-state'),
        padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Icon(
              Icons.event_busy_rounded,
              size: 32,
              color: BrandColors.faint,
            ),
            const SizedBox(height: VelvetSpacing.md),
            Text(
              message ?? l10n.bookingNoSlotsFullyBookedMessage,
              textAlign: TextAlign.center,
              style: VelvetText.body().copyWith(
                color: BrandColors.textSecondary,
              ),
            ),
            const SizedBox(height: VelvetSpacing.lg),
            NeumorphicButton(
              key: const Key('booking-no-slots-add-hours'),
              label: l10n.bookingAddHoursToDayCta,
              icon: Icons.more_time_rounded,
              onPressed: addHours,
            ),
            const SizedBox(height: VelvetSpacing.xs),
            QuietAction(
              key: const Key('booking-no-slots-pick-other-date'),
              label: l10n.bookingPickOtherDateCta,
              onPressed: onChangeDate,
            ),
          ],
        ),
      );
    }
    return Padding(
      key: const Key('booking-no-slots-empty-state'),
      padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          const Icon(
            Icons.event_busy_rounded,
            size: 32,
            color: BrandColors.faint,
          ),
          const SizedBox(height: VelvetSpacing.md),
          Text(
            l10n.bookingNoSlotsTitle,
            textAlign: TextAlign.center,
            style: VelvetText.bodyStrong(),
          ),
          const SizedBox(height: VelvetSpacing.xs),
          Text(
            l10n.bookingNoSlotsMessage,
            textAlign: TextAlign.center,
            style: VelvetText.body().copyWith(color: BrandColors.textSecondary),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          NeumorphicButton(
            key: const Key('booking-no-slots-change-date'),
            label: l10n.bookingChangeDateCta,
            icon: Icons.edit_calendar_outlined,
            onPressed: onChangeDate,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Phase 274 D5 — _AllSlotsExcludedEmptyState: every slot on a genuinely
// bookable day is hidden by the client's OWN other picks.
//
// Distinct from [_NoSlotsEmptyState] above: that state means the MASTER has
// nothing left on this day (a genuine fetch of zero slots). This one means
// the master DOES have free slots here — `SlotPickerNotifier.loadSlots`
// resolved a non-empty list — but every one of them overlaps a window the
// client already scheduled for another service in the same multi-service
// draft (`BookingSlotPickerArgs.excludeWindows`, phase-274 D2). Rendering
// the generic "no free slots" copy here would misrepresent the master's own
// availability and give the client no way to understand what happened —
// see phase-274 D5.
// ---------------------------------------------------------------------------
class _AllSlotsExcludedEmptyState extends StatelessWidget {
  const _AllSlotsExcludedEmptyState({
    required this.conflictServiceName,
    required this.onChangeDate,
  });

  final String conflictServiceName;
  final VoidCallback onChangeDate;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      key: const Key('booking-all-slots-excluded-empty-state'),
      padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          const Icon(
            Icons.event_repeat_rounded,
            size: 32,
            color: BrandColors.faint,
          ),
          const SizedBox(height: VelvetSpacing.md),
          Text(
            l10n.bookingSlotsConflictTitle,
            textAlign: TextAlign.center,
            style: VelvetText.bodyStrong(),
          ),
          const SizedBox(height: VelvetSpacing.xs),
          Text(
            l10n.bookingSlotsConflictMessage(conflictServiceName),
            textAlign: TextAlign.center,
            style: VelvetText.body().copyWith(color: BrandColors.textSecondary),
          ),
          const SizedBox(height: VelvetSpacing.lg),
          NeumorphicButton(
            key: const Key('booking-all-slots-excluded-change-date'),
            label: l10n.bookingChangeDateCta,
            icon: Icons.edit_calendar_outlined,
            onPressed: onChangeDate,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// M559 — «+ Додати ще години на цей день»: a quiet link row (no surface, no
// pill) under the slot chips, so it never reads as one more slot. 48dp target;
// look = `IntervalEditor`'s «Додати перерву» label (`VelvetText.link13`).
// Walk-in only (`_SlotsSection.onAddHours`).
// ---------------------------------------------------------------------------
class _AddMoreHoursLink extends StatelessWidget {
  const _AddMoreHoursLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final String label = AppLocalizations.of(context).bookingAddMoreHoursLink;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: const Key('booking-add-more-hours'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(VelvetRadii.field),
        splashColor: BrandColors.accent.withValues(alpha: 0.14),
        highlightColor: BrandColors.accent.withValues(alpha: 0.07),
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.xs),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: BrandColors.accentDeep,
                ),
                const SizedBox(width: VelvetSpacing.xs + 2),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: VelvetText.link13,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
