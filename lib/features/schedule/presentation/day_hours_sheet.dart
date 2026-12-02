// Phase 15.4 — DayHoursSheet (Editor B): the per-date override modal sheet.
//
// Ported from the approved preview app at
// `docs/signup-designs/MasterSchedule/lib/screens/day_hours_sheet.dart`,
// adapted to the project's Riverpod + go_router structure:
//   • preview StatefulWidget + SnackBar-only save  → ConsumerStatefulWidget that
//     persists through [OverridesNotifier] (`PUT /overrides/{date}`)
//   • preview standalone Velvet* tokens             → BrandColors / VelvetText /
//     Velvet* (1:1)
//   • day-off mode                                  → a plain full day-off (the
//     backend dropped reason/note from schedule overrides, so the sheet no
//     longer collects either — just a clean "this day is closed" rest card)
//   • reuses the SHARED [IntervalEditor] / [TimeWell] / wheel picker from 15.3 —
//     no second copy.
//
// It OVERRIDES the weekly template for ONE calendar date (start == end):
//   • Робочі години → [IntervalEditor] seeded from the day's current intervals
//     via `DayHours.fromIntervals` → saves a CUSTOM_HOURS override.
//   • Вихідний       → a plain full day-off (no reason, no note) → saves a
//     DAY_OFF override.
//
// SAVE → CALENDAR REPAINT: [OverridesNotifier.putOverride] / `.clearOverride`
// reload the watched range; because `effectiveScheduleProvider(range)`
// `ref.watch`es `overridesProvider(range)`, that reload makes the effective
// schedule recompute + re-fetch reactively, so the Master-Schedule calendar
// repaints with no manual refresh (no explicit `ref.invalidate` needed).
//
// BOOKING-CONFLICT GATE (2026-07-26 design — REVERSES the former OQ-1 "always
// allowed" rule; SCH-51 / M583 extends it to `_clear` too, see below).
// `_save` no longer PUTs [override] directly: it first calls
// `OverridesNotifier.checkConflicts` (ONE `POST /overrides/conflicts` call for
// the single date this sheet edits). An empty result saves exactly as before
// — no dialog, no extra tap, no behaviour change. A non-empty result shows
// [showDayOffConflictDialog] (`widgets/day_off_conflict_dialog.dart`, ported
// from `docs/signup-designs/DayOffConflictDialog/`): confirming re-issues the
// PUT with `cancelOverlapping: true` (the backend then declines every
// conflicting CONFIRMED booking atomically with the write) and invalidates
// the affected booking views; backing out persists NOTHING AT ALL — not even
// the override itself — and leaves the sheet open. A 409 on the confirmed PUT
// (a booking appeared between the preview and the confirm) re-runs the check
// rather than surfacing a raw error, bounded to `_kMaxConflictCheckAttempts`
// rounds. See `_saveWithConflictCheck`.
//
// RESET GATE (M583 / SCH-51): «Скинути до основного графіка» (`_clear`) runs the SAME
// gate as save — `checkClearConflicts` (`POST /overrides/conflicts`,
// `kind: CLEAR`) → none: plain DELETE; some: [showDayOffConflictDialog] →
// confirm → `DELETE …?cancelOverlapping=true`; backing out writes nothing;
// a 409 re-previews (bounded by `_kMaxConflictCheckAttempts`).
//
// SINGLE DATE ONLY: this sheet edits one date (`start == end`). A multi-day
// Time-Off span (vacation week) is the Propagate/range surface (Phase 15.5),
// which fans out to N bounded `PUT /overrides/{date}` calls. This sheet never
// loops over a span.
//
// PAST-DATE INVARIANT: the sheet is never constructed for a past date — the
// caller (the day pencil in `master_schedule_screen.dart`) is hidden on past
// days. The sheet itself does not re-derive "today"; it stays wall-clock free
// (M6) so widget/golden tests are run-day independent.

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/overlay_navigation.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/security/screen_protection.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/application/booking_calendar_invalidation.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/formatters/weekly_schedule_summary.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/widgets/salon_notice_card.dart';

import '../application/own_schedule_scope.dart';
import '../data/schedule_repository.dart' show isExtraModeMismatch;
import '../data/schedule_repository_provider.dart';
import '../domain/schedule_model.dart';
import '../domain/schedule_scope.dart';
import '../domain/weekly_schedule.dart';
import 'overrides_notifier.dart';
import 'overrides_revision_provider.dart';
import 'schedule_capability.dart';
import 'schedule_range.dart';
import 'weekly_schedule_notifier.dart';
import 'widgets/day_off_conflict_dialog.dart';
import 'widgets/discrete_times_editor.dart';
import 'widgets/interval_editor.dart';

/// What [DayHoursSheet] writes on «Зберегти».
enum DayHoursTarget {
  /// The classic per-date override (`PUT /overrides/{date}`) — every existing
  /// caller.
  override,

  /// M559 — "додаткові години" added on top of the day's base schedule
  /// (`POST /extra-hours/{date}/add`). Hides the «Вихідний» chip (adding hours
  /// cannot make a day off), shows the online-booking note and never runs the
  /// booking-conflict gate (it only adds availability).
  extraHours,
}

/// What [DayHoursSheet] opens with for one [EffectiveDay] (the screen's
/// per-date pencil). A date WITH extras (SCH-50) opens on the MERGED day — a
/// working day (never «Вихідний»), declared-times mode when the merged day has
/// times, else windows, with no stored base window; a date without extras seeds
/// from the base day exactly as before.
class DayHoursSeed {
  DayHoursSeed.of(EffectiveDay day)
    : hasExtraHours = day.extra != null,
      dayOff = day.extra != null
          ? day.isMergedNonWorking
          : day.source == EffectiveSource.overrideDayOff,
      mode =
          (day.extra != null ? day.isMergedExplicitTimes : day.isExplicitTimes)
          ? WeekdayMode.explicitTimes
          : WeekdayMode.interval,
      intervals = day.extra == null
          ? day.intervals
          : (day.isMergedExplicitTimes
                ? const <WorkInterval>[]
                : day.mergedIntervals),
      window = day.extra == null ? day.window : null,
      times = day.extra == null ? day.times : day.mergedTimes;

  final bool hasExtraHours;
  final bool dayOff;
  final WeekdayMode mode;
  final List<WorkInterval> intervals;
  final WorkInterval? window;
  final List<TimeOfDay> times;
}

/// The per-date override modal bottom sheet.
///
/// Present it with [DayHoursSheet.show]. It still repaints the calendar
/// reactively (via the invalidated effective schedule), but ALSO resolves to
/// the [DateTime] that was just put / cleared on a successful save, so the host
/// can move the selection onto the changed day. A plain dismiss (close button,
/// barrier tap, validation bail-out) resolves to `null`.
class DayHoursSheet extends ConsumerStatefulWidget {
  const DayHoursSheet({
    super.key,
    required this.date,
    required this.weekdayFull,
    required this.dateLabel,
    required this.range,
    required this.initialIntervals,
    required this.hasExistingOverride,
    required this.initialDayOff,
    this.initialWindow,
    this.initialMode = WeekdayMode.interval,
    this.initialTimes = const <TimeOfDay>[],
    this.clock,
    this.scope,
    this.target = DayHoursTarget.override,
    this.masterName,
    this.lockedMode,
    this.hasExtraHours = false,
  });

  /// SCH-50 / B587 (additive) — `true` when the date carries extra hours. The
  /// caller then seeds the sheet from the MERGED day (base + extras) and a
  /// CUSTOM_HOURS save asks the server to replace the whole day
  /// (`replaceExtraHours`), so a removed extra time never comes back. `false`
  /// (every other caller, every date without extras) changes nothing.
  final bool hasExtraHours;

  /// M559 (additive) — what «Зберегти» writes; default keeps today's override.
  final DayHoursTarget target;

  /// M559 (additive) — salon variant: when set (add-hours target only) the
  /// subtitle reads «Графік майстра: name».
  final String? masterName;

  /// M559 (additive) — add-hours target only. Non-null pins the work mode and
  /// hides the «Інтервал / Окремі години» toggle: a working day is locked to
  /// its base mode (B561 D3), and a date that already stores extras is locked
  /// to their mode (the server rejects a second mode per date).
  final WeekdayMode? lockedMode;

  /// Additive (Phase 312) — `null` (every pre-existing call site) resolves
  /// through `ownScheduleScopeProvider`, unchanged from before this
  /// parameter existed. A non-null [ScheduleScope.salonMaster] points every
  /// provider this sheet reads/writes at a chosen salon master instead of
  /// "me".
  final ScheduleScope? scope;

  /// The single calendar date this override targets (date-only). `start == end`
  /// for the built [ScheduleOverride].
  final DateTime date;

  /// Injectable LIVE "now" source for the submit-time past-date guard. The sheet
  /// is opened only for today/future days (the caller hides the pencil on past
  /// ones), but a midnight rollover WHILE the sheet is open can turn the target
  /// [date] past between open and Save. At save, [date] is re-validated against
  /// the value this returns; a now-past date blocks the PUT rather than POSTing
  /// yesterday (which the backend rejects). A callback (not a snapshot) so it is
  /// recomputed at submit; `null` → `DateTime.now()` (production). Tests pass a
  /// callback over a mutable clock to exercise the rollover.
  final DateTime Function()? clock;

  /// Localised full weekday name (e.g. «Вівторок»), resolved by the host.
  final String weekdayFull;

  /// Localised long date (e.g. «21 травня»), resolved by the host via the
  /// domain `formatDay` helper so this sheet stays calendar-format free.
  final String dateLabel;

  /// The visible-month [ScheduleRange] backing the calendar — the SAME family
  /// key the screen watches, so mutating `overridesProvider(range)` reloads the
  /// list the calendar reads and the override dots / grid stay in sync.
  final ScheduleRange range;

  /// The day's CURRENT working intervals (template-derived or an existing
  /// custom override). Seeds the [IntervalEditor] via `DayHours.fromIntervals`.
  /// Empty → the working-hours editor seeds a sensible default day.
  final List<WorkInterval> initialIntervals;

  /// The day's STORED display-only working window, when the backend has one.
  /// Non-null → the seed takes the lossless regime (`breaks = window MINUS
  /// intervals`), so a break flush against a window edge is re-rendered as a
  /// break instead of vanishing. `null` (legacy row / day-off / EXPLICIT_TIMES)
  /// → the historical gap reconstruction, unchanged.
  final WorkInterval? initialWindow;

  /// `true` when a per-date override already exists for [date] — drives the
  /// "Видалити перевизначення" (clear) action's visibility.
  final bool hasExistingOverride;

  /// `true` when the existing override (if any) is a day-off — seeds the mode
  /// toggle to «Вихідний». Otherwise the sheet opens in working-hours mode.
  final bool initialDayOff;

  /// The mode of the existing custom-hours override, if any (Phase 15.8).
  /// Defaults to [WeekdayMode.interval] so pre-15.8 callers are unaffected.
  final WeekdayMode initialMode;

  /// The discrete start times of an existing EXPLICIT_TIMES override (Phase 15.8).
  /// Defaults to empty; only populated when [initialMode] is [WeekdayMode.explicitTimes].
  final List<TimeOfDay> initialTimes;

  /// Presents the sheet. Resolves to the edited [date] on a successful save /
  /// clear (so the host can focus that day), or `null` on a plain dismiss.
  static Future<DateTime?> show(
    BuildContext context, {
    required DateTime date,
    required String weekdayFull,
    required String dateLabel,
    required ScheduleRange range,
    required List<WorkInterval> initialIntervals,
    required bool hasExistingOverride,
    required bool initialDayOff,
    WorkInterval? initialWindow,
    WeekdayMode initialMode = WeekdayMode.interval,
    List<TimeOfDay> initialTimes = const <TimeOfDay>[],
    DateTime Function()? clock,
    ScheduleScope? scope,
    DayHoursTarget target = DayHoursTarget.override,
    String? masterName,
    WeekdayMode? lockedMode,
    bool hasExtraHours = false,
  }) {
    return showModalBottomSheetOnce<DateTime>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: BrandColors.text.withValues(alpha: 0.35),
      builder: (BuildContext context) => DayHoursSheet(
        date: date,
        weekdayFull: weekdayFull,
        dateLabel: dateLabel,
        range: range,
        initialIntervals: initialIntervals,
        hasExistingOverride: hasExistingOverride,
        initialDayOff: initialDayOff,
        initialWindow: initialWindow,
        initialMode: initialMode,
        initialTimes: initialTimes,
        clock: clock,
        scope: scope,
        target: target,
        masterName: masterName,
        lockedMode: lockedMode,
        hasExtraHours: hasExtraHours,
      ),
    );
  }

  @override
  ConsumerState<DayHoursSheet> createState() => _DayHoursSheetState();
}

class _DayHoursSheetState extends ConsumerState<DayHoursSheet> {
  static const _tag = 'feature.schedule.dayoverride';

  /// The working window + breaks for the custom-hours INTERVAL mode (rebuilt
  /// from the incoming intervals so edits never touch the calendar source data).
  late DayHours _day;
  late bool _dayOff;

  /// Work mode: INTERVAL vs EXPLICIT_TIMES (Phase 15.8). Only relevant when
  /// [_dayOff] is false.
  late WeekdayMode _workMode;

  /// Discrete start times for EXPLICIT_TIMES mode (Phase 15.8). Mutable in
  /// place by [DiscreteTimesEditor].
  late List<TimeOfDay> _times;

  /// Save-in-flight flag. A [ValueNotifier] so toggling it repaints only the
  /// footer (save / delete actions), never the whole sheet.
  final ValueNotifier<bool> _savingNotifier = ValueNotifier<bool>(false);
  bool get _saving => _savingNotifier.value;
  set _saving(bool v) => _savingNotifier.value = v;

  /// M559 — inline add-hours error (mode mismatch / code-less 400), shown above
  /// «Зберегти». `null` while there is none.
  /// A [ValueNotifier] so it repaints only the error row.
  final ValueNotifier<String?> _inlineErrorNotifier = ValueNotifier<String?>(
    null,
  );

  bool get _isExtra => widget.target == DayHoursTarget.extraHours;

  /// Resolves [widget.scope], falling back to `ownScheduleScopeProvider`
  /// ("me") — Phase 312. `ref.read`, for use OUTSIDE `build()` (the save/
  /// clear handlers below); `build()` itself uses a `ref.watch`d local
  /// instead, mirroring the codebase's established watch-in-build /
  /// read-in-handler split (`master_schedule_screen.dart`'s identical
  /// resolution).
  ScheduleScope _readScope() =>
      widget.scope ?? ref.read(ownScheduleScopeProvider);

  @override
  void initState() {
    super.initState();
    _dayOff = widget.initialDayOff;
    _workMode = widget.lockedMode ?? widget.initialMode;
    _times = List<TimeOfDay>.of(widget.initialTimes);
    _day = widget.initialIntervals.isEmpty
        ? DayHours.defaultDay()
        : DayHours.fromIntervals(
            widget.initialIntervals,
            window: widget.initialWindow,
          );
  }

  @override
  void dispose() {
    _savingNotifier.dispose();
    _inlineErrorNotifier.dispose();
    super.dispose();
  }

  /// Custom-hours mode is unsaveable while the relevant editor has errors.
  ///   • Day-off: always valid (no inputs).
  ///   • INTERVAL: window/breaks must be valid.
  ///   • EXPLICIT_TIMES: must have ≥1 15-min-aligned time.
  bool get _hasErrors {
    if (_dayOff) return false;
    return _workMode == WeekdayMode.explicitTimes
        ? !discreteTimesValid(_times)
        : !dayHoursValid(_day);
  }

  void _setDayOff(bool off) => setState(() => _dayOff = off);

  void _setWorkMode(WeekdayMode next) => setState(() => _workMode = next);

  /// Hard bound on [_saveWithConflictCheck]'s "409 → re-check" retry loop
  /// (a booking created / changed between the preview and the confirmed PUT).
  /// 2 = the initial confirmed attempt plus exactly one re-check round; a
  /// SECOND consecutive 409 is treated as a genuine (if rare) contention
  /// problem rather than retried forever.
  static const int _kMaxConflictCheckAttempts = 2;

  // ── Persistence ──────────────────────────────────────────────────────────
  /// Synchronous single-flight guard for [_save], set before the first
  /// `await`: `onPressed: _saving ? null : _save` only bites after a rebuild,
  /// so same-frame taps each ran a check/save round. Deliberately NOT the
  /// button's `onPressedAsync` — `_saving`'s spinner must stay OFF while the
  /// conflict dialog waits for the master (see [_saveWithConflictCheck]).
  bool _saveInFlight = false;

  Future<void> _save() async {
    if (_saveInFlight) return;
    _saveInFlight = true;
    try {
      await _runSave();
    } finally {
      _saveInFlight = false;
    }
  }

  Future<void> _runSave() async {
    // Phase 311 D2 — belt-and-braces: the Save button that reaches this
    // handler is already hidden for a non-editable viewer (see `build`), but
    // refuse the write here too so a bypass of the hidden control can't
    // reach `putOverride`.
    final ScheduleScope scope = _readScope();
    if (!ref.read(scheduleEditableProvider(scope))) {
      log('save: blocked — viewer is read-only', name: _tag);
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);

    // SUBMIT-TIME PAST-DATE GUARD (M6): the sheet opens only for today/future
    // days, but a midnight rollover WHILE it is open can turn [date] past
    // between open and Save. Re-validate against a FRESH today and block the PUT
    // for a now-past date — a past `start` would otherwise 400 at the backend.
    //
    // Kyiv-anchored (backlog :226): the backend's past-date rejection is a
    // Kyiv civil-day check, so "today" here must follow Kyiv's calendar, not
    // the device's — see `shared/time/kyiv_day.dart`. `widget.date` is left
    // alone: it is already a date token handed down by the caller (the day
    // pencil in `master_schedule_screen.dart`), not a raw instant, so it only
    // needs the local-midnight normalisation `DateTime(y, m, d)` already
    // gives it — running it through [kyivDayOf] a second time would be the
    // exact "date token treated as an instant" bug the helper's doc warns
    // against.
    // instant-ok: feeds kyivDayOf below, not used as a bare device-day anchor
    final DateTime now = widget.clock?.call() ?? DateTime.now();
    final DateTime today = kyivDayOf(now);
    final DateTime targetDate = DateTime(
      widget.date.year,
      widget.date.month,
      widget.date.day,
    );
    if (targetDate.isBefore(today)) {
      showErrorSnack(context, l10n.schedulePastDayBlocked);
      return;
    }

    if (_hasErrors) {
      showErrorSnack(context, l10n.scheduleOverrideErrorsBanner);
      return;
    }

    if (_isExtra) {
      await _saveExtraHours(l10n, scope);
      return;
    }

    // Build a single-date override (start == end).
    //   • DAY_OFF: plain full day off — no intervals, no times.
    //   • CUSTOM_HOURS INTERVAL: collapsed working-interval list.
    //   • CUSTOM_HOURS EXPLICIT_TIMES: discrete start times (Phase 15.8).
    final ScheduleOverride override;
    if (_dayOff) {
      override = ScheduleOverride.dayOff(start: widget.date, end: widget.date);
    } else if (_workMode == WeekdayMode.explicitTimes) {
      override = ScheduleOverride.explicitTimes(
        start: widget.date,
        end: widget.date,
        times: _times,
        replaceExtraHours: widget.hasExtraHours,
      );
    } else {
      override = ScheduleOverride.custom(
        start: widget.date,
        end: widget.date,
        intervals: _day.toIntervals(),
        // Persist the edited від–до as display-only metadata so an edge-flush
        // break survives the next load. Containment holds by construction:
        // `toIntervals()` walks this exact window and clamps to it.
        //
        // Sent UNCONDITIONALLY — including when [widget.initialWindow] was null
        // (a legacy row saved before the window existed), which is how such a
        // row heals itself on its first re-save. This is the deliberate inverse
        // of `ScheduleMapper`'s "never synthesise a window from the intervals"
        // rule; that rule binds the READ path only. See the EXCEPTION note in
        // `data/schedule_mapper.dart`'s header before restoring `null` here.
        window: _day.window.clone(),
        replaceExtraHours: widget.hasExtraHours,
      );
    }

    if (kDebugMode) {
      log(
        'save override ${widget.date.toIso8601String()} '
        'kind=${override.kind.name}',
        name: _tag,
        level: 800,
      );
    }

    try {
      final bool persisted = await _saveWithConflictCheck(
        override,
        l10n,
        scope,
      );
      if (!persisted || !mounted) return;
      // Resolve the sheet's future with the edited date so the host moves the
      // selected day onto it and re-reads the now-fresh override (rather than a
      // retained stale snapshot) the instant the sheet closes.
      dismissOverlay<DateTime>(context, widget.date);
      showSuccessSnack(context, l10n.savedSnackbar);
    } finally {
      if (mounted) _saving = false;
    }
  }

  /// M559 — `POST /extra-hours/{date}/add`. No conflict gate (adds only). A
  /// 400 `EXTRA_MODE_MISMATCH` and any other (code-less) 400 stay INLINE in the
  /// sheet; 429 / network / the rest use the existing error snack.
  Future<void> _saveExtraHours(
    AppLocalizations l10n,
    ScheduleScope scope,
  ) async {
    if (mounted) {
      _saving = true;
      _inlineErrorNotifier.value = null;
    }
    try {
      await ref
          .read(scheduleRepositoryProvider(scope))
          .addExtraHours(
            widget.date,
            explicitTimes: _workMode == WeekdayMode.explicitTimes,
            intervals: _day.toIntervals(),
            times: _times,
          );
      if (!mounted) return;
      // Repaint every watcher of this master's effective schedule (the
      // revision event refetches overlapping ranges).
      ref
          .read(overridesRevisionProvider(scope).notifier)
          .bump(ScheduleRange(from: widget.date, to: widget.date));
      dismissOverlay<DateTime>(context, widget.date);
      // No success snack here: the new slot being selected is the feedback,
      // and the snack would cover the time-step «Підтвердити» CTA.
    } on ValidationFailure catch (f) {
      if (mounted) {
        _inlineErrorNotifier.value = isExtraModeMismatch(f)
            ? l10n.scheduleExtraHoursErrModeMismatch
            : l10n.scheduleExtraHoursErrGeneric;
      }
    } on Failure catch (f) {
      if (mounted) showErrorSnack(context, f.userMessage(context));
    } finally {
      if (mounted) _saving = false;
    }
  }

  /// The 2026-07-26 booking-conflict flow: check → (confirm dialog) → save.
  ///
  ///   1. [OverridesNotifier.checkConflicts] for [override] — ONE
  ///      `POST /overrides/conflicts` call, never per-date fan-out (this
  ///      sheet only ever edits one date, so there is nothing to fan out).
  ///   2. Empty result → falls straight through to the PUT — byte-for-byte
  ///      the pre-existing save, no dialog, no extra tap.
  ///   3. Non-empty → [showDayOffConflictDialog]. Confirm → PUT with
  ///      `cancelOverlapping: true` and, on success, invalidate every booking
  ///      view the now-declined bookings could be cached in. Back out
  ///      (`null`) → returns `false` WITHOUT writing anything — not even the
  ///      override itself; the sheet stays open exactly as the master left
  ///      it.
  ///   4. A [ConflictFailure] on the confirmed PUT (the conflict set changed
  ///      between step 1 and step 3 — e.g. a client booked a now-conflicting
  ///      slot in the meantime) re-runs step 1 rather than surfacing a raw
  ///      error, bounded to [_kMaxConflictCheckAttempts] rounds.
  ///   5. A failure of the CHECK itself (step 1) — network down, server
  ///      error — shows [showDayOffCheckErrorDialog] rather than silently
  ///      falling back to an unchecked save (saving blind is exactly what
  ///      this whole flow exists to prevent); tapping its retry re-enters the
  ///      loop at the SAME attempt budget (a check-network retry is a
  ///      separate, fully user-gated concern from the 409-retry bound).
  ///
  /// A LOOP, not recursion, on purpose: `_saving` (the sheet's own Save
  /// button spinner) must be `true` ONLY while a network call is genuinely
  /// in flight, and `false` while a dialog is on screen waiting for the
  /// master — an indeterminate [CircularProgressIndicator] never settles, so
  /// leaving it spinning under an open dialog would both look broken and
  /// hang any `pumpAndSettle()` in tests. Toggling it explicitly around each
  /// `await` (rather than once for the whole method, as the pre-conflict-gate
  /// code did) keeps that contract regardless of how many check/confirm
  /// rounds this takes.
  ///
  /// Returns `true` only when [override] was actually persisted.
  Future<bool> _saveWithConflictCheck(
    ScheduleOverride override,
    AppLocalizations l10n,
    ScheduleScope scope,
  ) async {
    final OverridesNotifier notifier = ref.read(
      overridesProvider(scope, widget.range).notifier,
    );
    int attempt = 0;

    while (true) {
      if (mounted) _saving = true;
      final OverrideConflictCheck check;
      try {
        check = await notifier.checkConflicts(override);
      } on Failure {
        if (mounted) _saving = false;
        if (!mounted) return false;
        final bool? retry = await showDayOffCheckErrorDialog(context);
        if (retry != true || !mounted) return false;
        continue;
      }
      if (mounted) _saving = false;
      if (!mounted) return false;

      bool cancelOverlapping = false;
      if (check.isNotEmpty) {
        final bool confirmed = await _confirmConflicts(
          DayOffConflictPreview(
            kind: override.kind == OverrideKind.dayOff
                ? DayOffChangeKind.singleDay
                : DayOffChangeKind.narrowedHours,
            from: override.start,
            to: override.end,
            hoursLabel: override.narrowedHoursLabel,
            check: check,
          ),
        );
        // Backing out (any non-`true` resolution: the quiet action, the
        // scrim tap, the back gesture) means *do nothing* — the schedule
        // change itself is not saved either, per the locked design.
        if (!confirmed || !mounted) return false;
        cancelOverlapping = true;
      }

      if (mounted) _saving = true;
      await notifier.putOverride(
        override,
        cancelOverlapping: cancelOverlapping,
      );
      if (!mounted) return false;
      // [OverridesNotifier.putOverride] wraps its work in `AsyncValue.guard`,
      // so a failed PUT does NOT throw here — it surfaces as an [AsyncError]
      // on the provider state. Read that resulting state and branch on it.
      final AsyncValue<List<ScheduleOverride>> result = ref.read(
        overridesProvider(scope, widget.range),
      );
      if (mounted) _saving = false;

      if (!result.hasError) {
        if (cancelOverlapping) {
          invalidateBookingViewsAfterExternalDecline(
            ref,
            check.conflicts.map((OverrideConflict c) => c.bookingId),
            affectedDates: check.conflicts.map((OverrideConflict c) => c.date),
          );
        }
        return true;
      }

      final Object? error = result.error;
      attempt++;
      if (error is ConflictFailure && attempt < _kMaxConflictCheckAttempts) {
        continue;
      }
      showErrorSnack(
        context,
        error is Failure ? error.userMessage(context) : l10n.errUnknown,
      );
      return false;
    }
  }

  /// Shows the conflict confirmation for [preview] and resolves `true` only on
  /// an explicit confirm. The dialog renders every affected booking's
  /// `clientDisplayName` — PII — so it acquires screenshot/app-switcher-snapshot
  /// protection for exactly as long as it is on screen, same ref-counted
  /// contract every other PII-bearing screen uses (`core/security/
  /// screen_protection.dart`), scoped to this one dialog instead of the sheet's
  /// whole lifetime (the sheet itself carries no PII outside this branch).
  /// Shared by save ([_saveWithConflictCheck]) and reset ([_clear]).
  Future<bool> _confirmConflicts(DayOffConflictPreview preview) async {
    final ScreenProtectionManager screenProtection = ref.read(
      screenProtectionProvider,
    );
    screenProtection.acquire();
    final bool? confirmed;
    try {
      confirmed = await showDayOffConflictDialog(context, preview);
    } finally {
      screenProtection.release();
    }
    return confirmed == true;
  }

  /// What the reset restores, for the conflict dialog's copy: the change kind
  /// (a closed template day → «Вихідний», else narrowed hours) plus the
  /// template's min–max hours label. Read from the weekly template (cached by
  /// the screen) — when it is unknown the server's CLEAR preview stays
  /// authoritative and the label is simply omitted.
  Future<(DayOffChangeKind, String?)> _resetRestores(
    ScheduleScope scope,
  ) async {
    TemplateDay? day;
    try {
      day = templateDayFor(
        await ref.read(weeklyScheduleProvider(scope).future),
        widget.date,
      );
    } on Object {
      day = null;
    }
    if (day == null) return (DayOffChangeKind.narrowedHours, null);
    if (day.isDayOff) return (DayOffChangeKind.singleDay, null);
    if (day.mode == WeekdayMode.explicitTimes) {
      final List<TimeOfDay> times = sortDedupeTimes(day.times);
      return (
        DayOffChangeKind.narrowedHours,
        '${formatTime(times.first)}–${formatTime(times.last)}',
      );
    }
    return (DayOffChangeKind.narrowedHours, summariseSpan(day.intervals));
  }

  /// «Скинути до основного графіка» — clears the existing override → reverts the date
  /// to the weekly template, GATED on bookings (SCH-51 supersedes the former
  /// OQ-1 "never gated"): preview (`kind: CLEAR`) → none: DELETE; some →
  /// [showDayOffConflictDialog] → confirm → DELETE `?cancelOverlapping=true`;
  /// back out → nothing written; 409 → re-preview (bounded by
  /// [_kMaxConflictCheckAttempts]); a failed preview → the retryable
  /// check-error dialog (never an unchecked reset). `_saving` is `true` only
  /// while a network call is in flight, never under an open dialog.
  Future<void> _clear() async {
    // Phase 311 D2 — same belt-and-braces guard as [_save]: refuse the
    // `clearOverride` write itself, in addition to the delete action being
    // hidden for a non-editable viewer.
    final ScheduleScope scope = _readScope();
    if (!ref.read(scheduleEditableProvider(scope))) {
      log('clear: blocked — viewer is read-only', name: _tag);
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);

    // SUBMIT-TIME PAST-DATE GUARD (as in [_runSave]): a midnight rollover while
    // the sheet is open can turn [date] past; a reset for a past date must
    // never send the preview or the DELETE. Kyiv-anchored, same as save.
    // instant-ok: feeds kyivDayOf below, not used as a bare device-day anchor
    final DateTime now = widget.clock?.call() ?? DateTime.now();
    final DateTime today = kyivDayOf(now);
    final DateTime targetDate = DateTime(
      widget.date.year,
      widget.date.month,
      widget.date.day,
    );
    if (targetDate.isBefore(today)) {
      showErrorSnack(context, l10n.schedulePastDayBlocked);
      return;
    }

    if (kDebugMode) {
      log(
        'clear override ${widget.date.toIso8601String()}',
        name: _tag,
        level: 800,
      );
    }
    final OverridesNotifier notifier = ref.read(
      overridesProvider(scope, widget.range).notifier,
    );
    int attempt = 0;
    try {
      while (true) {
        _saving = true;
        final OverrideConflictCheck check;
        try {
          check = await notifier.checkClearConflicts(widget.date);
        } on ScheduleOverrideRateLimitedFailure catch (failure) {
          // 429 on the preview: the same countdown snack as a 429 on the
          // DELETE, not the retry dialog (retrying instantly just re-429s).
          if (mounted) {
            _saving = false;
            showErrorSnack(context, failure.userMessage(context));
          }
          return;
        } on Failure {
          if (mounted) _saving = false;
          if (!mounted) return;
          final bool? retry = await showDayOffCheckErrorDialog(context);
          if (retry != true || !mounted) return;
          continue;
        }
        if (mounted) _saving = false;
        if (!mounted) return;

        bool cancelOverlapping = false;
        if (check.isNotEmpty) {
          final (DayOffChangeKind kind, String? hoursLabel) =
              await _resetRestores(scope);
          if (!mounted) return;
          final bool confirmed = await _confirmConflicts(
            DayOffConflictPreview(
              kind: kind,
              from: widget.date,
              to: widget.date,
              hoursLabel: hoursLabel,
              check: check,
            ),
          );
          if (!confirmed || !mounted) return;
          cancelOverlapping = true;
        }

        _saving = true;
        await notifier.clearOverride(
          widget.date,
          cancelOverlapping: cancelOverlapping,
        );
        if (!mounted) return;
        // As in [_save]: `clearOverride` swallows a [Failure] into the
        // provider's [AsyncError] state rather than rethrowing, so inspect the
        // resulting state and only pop + report success on a clean clear.
        final AsyncValue<List<ScheduleOverride>> result = ref.read(
          overridesProvider(scope, widget.range),
        );
        _saving = false;
        if (!result.hasError) {
          if (cancelOverlapping) {
            invalidateBookingViewsAfterExternalDecline(
              ref,
              check.conflicts.map((OverrideConflict c) => c.bookingId),
              affectedDates: check.conflicts.map(
                (OverrideConflict c) => c.date,
              ),
            );
          }
          // Same as [_save]: resolve with the cleared date so the host focuses
          // it and re-reads the reverted (template) day immediately.
          dismissOverlay<DateTime>(context, widget.date);
          showSuccessSnack(context, l10n.scheduleOverrideClearedSnack);
          return;
        }
        final Object? error = result.error;
        attempt++;
        if (error is ConflictFailure && attempt < _kMaxConflictCheckAttempts) {
          continue; // a booking appeared between preview and confirm
        }
        showErrorSnack(
          context,
          error is Failure ? error.userMessage(context) : l10n.errUnknown,
        );
        return;
      }
    } finally {
      if (mounted) _saving = false;
    }
  }

  // ── Build ────────────────────────────────────────────────────────────────--
  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double bottomInset = MediaQuery.of(context).viewInsets.bottom;
    // Phase 311 — safety net under the `/schedule` router gate (see
    // `weekly_template_editor_screen.dart`'s identical comment for why this
    // self-check exists alongside, not instead of, that gate).
    final ScheduleScope scope =
        widget.scope ?? ref.watch(ownScheduleScopeProvider);
    final bool editable = ref.watch(scheduleEditableProvider(scope));
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: BrandColors.base,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(VelvetRadii.card),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              VelvetSpacing.lg,
              VelvetSpacing.md,
              VelvetSpacing.lg,
              VelvetSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(child: _grabber()),
                const SizedBox(height: VelvetSpacing.md),
                _headerRow(l10n),
                const SizedBox(height: VelvetSpacing.xs),
                if (!editable)
                  // D1 — normal chrome (grabber, header, close button) stays
                  // above; the mode toggle, day editors and save/delete
                  // actions below are omitted entirely for a non-editable
                  // viewer rather than rendered disabled.
                  SalonNoticeCard(
                    key: const Key('day-hours-sheet-read-only-notice'),
                    icon: Icons.lock_outline,
                    title: l10n.scheduleViewOnly,
                    body: l10n.scheduleReadOnlyEditorBody,
                  )
                else ...<Widget>[
                  Text(
                    _isExtra && widget.masterName != null
                        ? l10n.scheduleOverrideMasterSubtitle(
                            widget.masterName!,
                          )
                        : l10n.scheduleOverrideSheetSubtitle,
                    style: VelvetText.body13,
                  ),
                  const SizedBox(height: VelvetSpacing.lg),
                  // M583 / SCH-55 — the date carries its OWN hours: say so and
                  // show what the template would give, so the master can see
                  // why «Скинути до основного графіка» is offered.
                  if (widget.hasExistingOverride) ...<Widget>[
                    _CustomDayNotice(date: widget.date, scope: scope),
                    const SizedBox(height: VelvetSpacing.lg),
                  ],
                  // M559 D4 — adding hours cannot make a day off, so the
                  // «Робочі години / Вихідний» toggle is not built at all.
                  if (!_isExtra) ...<Widget>[
                    _modeToggle(l10n),
                    const SizedBox(height: VelvetSpacing.lg),
                  ],
                  if (_dayOff)
                    _dayOffSection(l10n)
                  else ...<Widget>[
                    // ── Work-mode sub-toggle (Інтервал / Окремі години) ──────
                    // Hidden when the add-hours caller pinned the mode.
                    if (widget.lockedMode == null) ...<Widget>[
                      Semantics(
                        label: l10n.discreteTimesModeSemantic,
                        child: Row(
                          key: const Key('override-work-mode-toggle'),
                          children: <Widget>[
                            Expanded(
                              child: _modeChip(
                                valueKey: const Key(
                                  'override-work-mode-interval',
                                ),
                                label: l10n.discreteTimesSegmentInterval,
                                icon: Icons.schedule_rounded,
                                selected: _workMode == WeekdayMode.interval,
                                onTap: () => _setWorkMode(WeekdayMode.interval),
                              ),
                            ),
                            const SizedBox(width: VelvetSpacing.sm + 2),
                            Expanded(
                              child: _modeChip(
                                valueKey: const Key(
                                  'override-work-mode-explicit',
                                ),
                                label: l10n.discreteTimesSegmentExplicit,
                                icon: Icons.more_time_rounded,
                                selected:
                                    _workMode == WeekdayMode.explicitTimes,
                                onTap: () =>
                                    _setWorkMode(WeekdayMode.explicitTimes),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: VelvetSpacing.lg),
                    ],
                    // ── Editor body — swaps on work-mode change ───────────────
                    if (_workMode == WeekdayMode.interval)
                      IntervalEditor(
                        day: _day,
                        onChanged: () => setState(() {}),
                        strings: _intervalStrings(l10n),
                        fieldKeyPrefix: 'override',
                      )
                    else
                      DiscreteTimesEditor(
                        times: _times,
                        onChanged: () => setState(() {}),
                        strings: _discreteStrings(l10n),
                        fieldKeyPrefix: 'override',
                      ),
                  ],
                  if (_isExtra) ...<Widget>[
                    const SizedBox(height: VelvetSpacing.lg),
                    _bookingNote(l10n),
                  ],
                  ValueListenableBuilder<String?>(
                    valueListenable: _inlineErrorNotifier,
                    builder: (BuildContext _, String? error, Widget? _) =>
                        error == null
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(
                              top: VelvetSpacing.md,
                            ),
                            child: _inlineErrorRow(error),
                          ),
                  ),
                  const SizedBox(height: VelvetSpacing.xl),
                  ValueListenableBuilder<bool>(
                    valueListenable: _savingNotifier,
                    builder: (BuildContext _, bool saving, Widget? _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        NeumorphicButton(
                          key: const Key('override-save'),
                          label: l10n.scheduleOverrideSave,
                          icon: Icons.check_rounded,
                          loading: saving,
                          onPressed: saving ? null : _save,
                        ),
                        if (widget.hasExistingOverride) ...<Widget>[
                          const SizedBox(height: VelvetSpacing.sm + 2),
                          _deleteAction(l10n, scope),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// M559 — the one-line note that added hours also open online booking.
  Widget _bookingNote(AppLocalizations l10n) {
    return _InfoNote(
      key: const Key('override-booking-note'),
      children: <Widget>[
        Text(l10n.scheduleOverrideBookingNote, style: VelvetText.body13),
      ],
    );
  }

  Widget _inlineErrorRow(String message) {
    return Semantics(
      liveRegion: true,
      child: Row(
        key: const Key('override-inline-error'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.error_outline, size: 15, color: BrandColors.error),
          const SizedBox(width: VelvetSpacing.xs + 2),
          Expanded(
            child: Text(message, style: VelvetText.feedback(BrandColors.error)),
          ),
        ],
      ),
    );
  }

  Widget _grabber() {
    return Container(
      height: 5,
      width: 44,
      decoration: BoxDecoration(
        color: BrandColors.faint,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }

  Widget _headerRow(AppLocalizations l10n) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Text(
            '${widget.weekdayFull}, ${widget.dateLabel}',
            style: VelvetText.heading(),
          ),
        ),
        Semantics(
          button: true,
          label: l10n.scheduleOverrideCloseSemantic,
          child: GestureDetector(
            key: const Key('override-close'),
            onTap: () => dismissOverlay(context),
            child: Container(
              height: 40,
              width: 40,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                shape: BoxShape.circle,
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 20,
                color: BrandColors.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Two-option segmented choice: custom intervals vs. full day-off.
  Widget _modeToggle(AppLocalizations l10n) {
    return Semantics(
      label: l10n.scheduleOverrideModeToggleSemantic,
      child: Row(
        key: const Key('override-mode-toggle'),
        children: <Widget>[
          Expanded(
            child: _modeChip(
              valueKey: const Key('override-mode-working'),
              label: l10n.scheduleOverrideModeWorking,
              icon: Icons.schedule_rounded,
              selected: !_dayOff,
              onTap: () => _setDayOff(false),
            ),
          ),
          const SizedBox(width: VelvetSpacing.sm + 2),
          Expanded(
            child: _modeChip(
              valueKey: const Key('override-mode-dayoff'),
              label: l10n.scheduleOverrideModeDayOff,
              icon: Icons.event_busy_rounded,
              selected: _dayOff,
              onTap: () => _setDayOff(true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeChip({
    required Key valueKey,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final Color tint = selected ? BrandColors.accentDeep : BrandColors.muted;
    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.sm + 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: VelvetSpacing.sm - 2),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: VelvetText.bodyStrong13.copyWith(color: tint),
            ),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        key: valueKey,
        onTap: onTap,
        child: selected
            ? NeumorphicInset(radius: VelvetRadii.field, child: content)
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: BrandColors.base,
                  borderRadius: BorderRadius.circular(VelvetRadii.field),
                  boxShadow: VelvetShadows.extrudedSmall,
                ),
                child: content,
              ),
      ),
    );
  }

  // ── Day-off mode: a plain full day off (no reason, no note) ─────────────────
  /// A single clean rest affordance — a neumorphic-bordered card stating the
  /// date is fully closed for bookings. The backend dropped reason/note from
  /// schedule overrides, so day-off mode collects no input at all.
  Widget _dayOffSection(AppLocalizations l10n) {
    return SizedBox(
      width: double.infinity,
      child: DecoratedBox(
        key: const Key('override-dayoff-rest'),
        decoration: BoxDecoration(
          color: BrandColors.base,
          borderRadius: BorderRadius.circular(VelvetRadii.field),
          border: Border.all(color: BrandColors.faint.withValues(alpha: 0.5)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(VelvetSpacing.lg),
          child: Column(
            children: <Widget>[
              const Icon(
                Icons.bedtime_rounded,
                size: 28,
                color: BrandColors.faint,
              ),
              const SizedBox(height: VelvetSpacing.sm),
              Text(
                l10n.scheduleOverrideDayOffRest,
                textAlign: TextAlign.center,
                style: VelvetText.body().copyWith(color: BrandColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Revert-to-template action (only when an override already exists) ────────
  /// Clears the per-date customization and returns the date to the recurring
  /// weekly template. Non-destructive (no data the user typed is lost), so it
  /// reads as the calm camel accent rather than the error red.
  Widget _deleteAction(AppLocalizations l10n, ScheduleScope scope) =>
      _ResetLabel(
        date: widget.date,
        scope: scope,
        saving: _saving,
        onTap: _saving ? null : _clear,
      );

  /// All localised copy the shared [IntervalEditor] needs (same mapping the
  /// weekly editor uses, so the two editors speak identical strings).
  IntervalEditorStrings _intervalStrings(AppLocalizations l10n) =>
      IntervalEditorStrings(
        workHoursLabel: l10n.intervalEditorWorkHours,
        breaksLabel: l10n.intervalEditorBreaks,
        addBreak: l10n.intervalEditorAddBreak,
        workStartTitle: l10n.intervalEditorWorkStartTitle,
        workEndTitle: l10n.intervalEditorWorkEndTitle,
        breakStartTitle: l10n.intervalEditorBreakStartTitle,
        breakEndTitle: l10n.intervalEditorBreakEndTitle,
        timePickerConfirm: l10n.timePickerConfirm,
        timePickerHoursSemantic: l10n.timePickerHoursSemantic,
        timePickerMinutesSemantic: l10n.timePickerMinutesSemantic,
        breakStartSemantic: l10n.intervalEditorBreakStartSemantic,
        breakEndSemantic: l10n.intervalEditorBreakEndSemantic,
        removeBreakSemantic: l10n.intervalEditorRemoveBreak,
        errWindowEndBeforeStart: l10n.intervalEditorErrEndAfterStart,
        errBreakEndBeforeStart: l10n.intervalEditorErrBreakEndAfterStart,
        errBreakOutsideWindow: l10n.intervalEditorErrBreakInsideWindow,
        errBreaksOverlap: l10n.intervalEditorErrBreaksOverlap,
        errBreakCoversWholeWindow: l10n.intervalEditorErrBreakCoversWholeDay,
        errTimeNotAligned: l10n.scheduleErrTimeNotAligned,
      );

  /// All localised copy the [DiscreteTimesEditor] needs (Phase 15.8).
  DiscreteTimesEditorStrings _discreteStrings(AppLocalizations l10n) =>
      DiscreteTimesEditorStrings(
        addTimeLabel: l10n.discreteTimesAddTime,
        windowSummary: l10n.scheduleDiscreteTimesWindowSummary,
        removeTimeSemantic: l10n.discreteTimesRemoveSemantic,
        timePickerTitle: l10n.discreteTimesPickerTitle,
        timePickerConfirm: l10n.timePickerConfirm,
        timePickerHoursSemantic: l10n.timePickerHoursSemantic,
        timePickerMinutesSemantic: l10n.timePickerMinutesSemantic,
        errEmpty: l10n.discreteTimesErrEmpty,
        duplicateMessage: l10n.discreteTimesDuplicateMessage,
      );
}

/// The sheet's quiet info row: the accent info icon + a column of text lines.
/// Shared by the M559 online-booking note and the M583 custom-day notice
/// (one row look, one fix).
class _InfoNote extends StatelessWidget {
  const _InfoNote({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Icon(
          Icons.info_outline_rounded,
          size: 16,
          color: BrandColors.accentDeep,
        ),
        const SizedBox(width: VelvetSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ],
    );
  }
}

/// M583 / SCH-55 — «Окремі години на цей день (не за шаблоном)» plus the weekly
/// template's hours for that weekday for comparison. Its own
/// [ConsumerWidget] so the weekly template resolving rebuilds only this row,
/// never the whole sheet. While the template loads / fails / does not cover
/// the date, the header stays and the comparison line is simply omitted.
class _CustomDayNotice extends ConsumerWidget {
  const _CustomDayNotice({required this.date, required this.scope});

  final DateTime date;
  final ScheduleScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // `.select` to a record label (value equality; TemplateDay has none, so
    // selecting it would rebuild on every template emission).
    final TemplateDayLabel label = ref.watch(
      weeklyScheduleProvider(scope).select(
        (AsyncValue<List<WeeklySchedule>> v) => switch (v) {
          AsyncData<List<WeeklySchedule>>(:final value) => templateDayLabel(
            templateDayFor(value, date),
          ),
          _ => templateDayLabel(null),
        },
      ),
    );
    final String? templateHours = switch (label.kind) {
      TemplateDayKind.hours => label.text,
      TemplateDayKind.dayOff => l10n.workingHoursClosedLabel,
      TemplateDayKind.unknown => null,
    };
    return _InfoNote(
      key: const Key('override-custom-day-notice'),
      children: <Widget>[
        Text(
          l10n.scheduleOverrideIsCustom,
          key: const Key('override-custom-day-header'),
          style: VelvetText.bodyStrong13,
        ),
        if (templateHours != null) ...<Widget>[
          const SizedBox(height: VelvetSpacing.xs),
          Text(
            l10n.scheduleOverrideTemplateHours(templateHours),
            key: const Key('override-template-hours'),
            style: VelvetText.body13,
          ),
        ],
      ],
    );
  }
}

/// The «reset to template» row (key `override-delete`). Its own
/// [ConsumerWidget] so the weekly template resolving rebuilds only this row,
/// never the whole sheet. Clears the per-date customization; non-destructive,
/// so it reads as the calm accent rather than the error red. The label never
/// clips: no `maxLines`, so the full hours stay visible at any text scale.
class _ResetLabel extends ConsumerWidget {
  const _ResetLabel({
    required this.date,
    required this.scope,
    required this.saving,
    required this.onTap,
  });

  final DateTime date;
  final ScheduleScope scope;
  final bool saving;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Color tint = BrandColors.accentDeep.withValues(
      alpha: saving ? 0.4 : 1.0,
    );
    final TemplateDayLabel day = ref.watch(
      weeklyScheduleProvider(scope).select(
        (AsyncValue<List<WeeklySchedule>> v) => switch (v) {
          AsyncData<List<WeeklySchedule>>(:final value) => templateDayLabel(
            templateDayFor(value, date),
          ),
          _ => templateDayLabel(null),
        },
      ),
    );
    final String label = switch (day.kind) {
      TemplateDayKind.unknown => l10n.scheduleOverrideDelete,
      TemplateDayKind.dayOff => l10n.scheduleOverrideResetDayOff,
      TemplateDayKind.hours => l10n.scheduleOverrideResetWithHours(day.text),
    };
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        key: const Key('override-delete'),
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: VelvetSpacing.xs),
                  child: Icon(Icons.restore_rounded, size: 17, color: tint),
                ),
                const SizedBox(width: VelvetSpacing.sm - 2),
                Flexible(
                  child: Text(
                    label,
                    softWrap: true,
                    textAlign: TextAlign.center,
                    style: VelvetText.link13.copyWith(color: tint),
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
