// Phase 15.5 — WeeklyTemplateEditorScreen («Робочі дні та години»).
//
// THE real weekly-template editor — it replaces the Phase 15.2
// `WeeklyTemplateEditorStubScreen` at the same route
// (`RouteNames.scheduleWeeklyEditor`), mirroring how `/done` graduated from a
// placeholder to the real `DoneScreen`. Reached from the Master-Schedule
// screen's empty-state CTA and its «Редагувати» affordances.
//
// Ported from the approved preview app at
// `docs/signup-designs/MasterSchedule/lib/screens/weekly_template_editor.dart`
// (`WeeklyTemplateEditor`), adapted to the project's Riverpod + go_router
// structure:
//   • preview StatefulWidget + Navigator        → ConsumerStatefulWidget + go_router
//   • preview in-memory `_days`/`_stash` sample  → seeded from the real
//     `weeklyScheduleProvider` (Phase 15.1) loaded list
//   • preview placeholder SnackBar save          → `WeeklyScheduleNotifier.save` /
//     `.delete` against `POST/PUT/DELETE /masters/{id}/weekly-schedules`
//   • preview tokens (Velvet*)                   → BrandColors / VelvetText / Velvet*
//
// SAVE → CALENDAR REPAINT: `WeeklyScheduleNotifier.save` / `.delete` already
// invalidate the whole `effectiveScheduleProvider` family on success, so the
// Master-Schedule calendar re-fetches and repaints with no manual refresh.
//
// CROSS-MIDNIGHT: the Phase 15.x model forbids cross-midnight intervals. Every
// day collapses to a `List<WorkInterval>` via `DayHours.toIntervals()` whose
// every interval has `end > start`; the editor never emits `end <= start`
// (inline validation blocks Save while any window/break is inverted).
//
// ACTIVE WINDOW: the editor preserves the loaded template's `validFrom`/`validTo`
// (open-ended `validTo == null` for a fresh create, anchored at the injectable
// `today`). The active-window card is now TAPPABLE — it opens the Phase 15.5
// `ApplyScheduleSheet` («Період дії графіка»), where the master sets the
// validity window via a preset or the `PeriodRangePicker`. Applying a window
// calls `upsertWeeklySchedule` with the chosen `validFrom`/`validTo` (it sets
// the window — it does NOT materialise per-date overrides), then re-seeds the
// editor from the saved server list.

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/show_velvet_snack.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart';
import 'package:beautica_mobile/shared/widgets/salon_notice_card.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import '../application/own_schedule_scope.dart';
import '../domain/schedule_date_math.dart';
import '../domain/schedule_model.dart';
import '../domain/schedule_scope.dart';
import '../domain/staged_schedule_window.dart';
import '../domain/weekly_schedule.dart';
import 'apply_schedule_sheet.dart';
import 'schedule_capability.dart';
import 'schedule_save_error_message.dart';
import 'weekly_schedule_notifier.dart';
import 'widgets/discrete_times_editor.dart';
import 'widgets/interval_editor.dart';

/// Number of ISO days in a week.
const int _kDaysInWeek = 7;

/// Weekdays (Mon..Fri) the quick-fill stages.
const int _kQuickFillDays = 5;

/// Why the Save button is in its current state — drives both the button's
/// enabled flag and the inline hint that explains a disabled Save, so a day-off
/// selection never leaves the user staring at a silently-dead button.
enum _SaveGate {
  /// The draft differs from the persisted schedule and has no validation
  /// errors → Save is enabled.
  saveable,

  /// The draft matches the persisted schedule (a clean no-op, e.g. an all-off
  /// week with no existing template, or a toggle off→on with the same hours) →
  /// Save is disabled and the "no changes" hint is shown.
  noChanges,

  /// At least one day has an invalid window/break → Save is disabled (the
  /// per-field inline validation already explains the error in-card; tapping
  /// Save would surface the errors banner).
  hasErrors,

  /// A save/delete is in flight → Save shows its loading state.
  saving,
}

/// The full-screen weekly-template editor.
class WeeklyTemplateEditorScreen extends ConsumerStatefulWidget {
  const WeeklyTemplateEditorScreen({
    super.key,
    DateTime Function()? clock,
    this.scope,
    this.fromSetup = false,
    this.lead,
  }) : _clock = clock;

  /// Phase 669 (D8) — additive. One line rendered under the top bar (the
  /// SALON_OWNER setup hub's «Ваші власні години як майстра салону.»). `null`
  /// (every pre-existing caller) renders nothing, byte-identical to before.
  final String? lead;

  /// Phase 663 (D4) — additive. `true` when the INDEPENDENT_MASTER setup hub
  /// opened this editor (`?from=setup`): a SUCCESSFUL save pops `true` back to
  /// the hub instead of the post-save navigation below. `false` (every
  /// pre-existing caller) is byte-identical to before; a failed save never
  /// reaches the pop in either mode.
  final bool fromSetup;

  /// Additive (Phase 312) — `null` (every pre-existing call site, both root
  /// `/schedule/weekly` push sites) resolves through `ownScheduleScopeProvider`,
  /// unchanged from before this parameter existed. A non-null
  /// [ScheduleScope.salonMaster] points every provider this editor
  /// reads/writes at a chosen salon master instead of "me".
  final ScheduleScope? scope;

  /// Injectable LIVE "now" source (M6 / wall-clock decoupling): a fresh create
  /// anchors — and, at submit, re-anchors — its `validFrom` on the value this
  /// returns. It is a callback (not a frozen snapshot) so `_today` is recomputed
  /// on every read: a midnight rollover between picking the validity window and
  /// pressing Save yields a fresh "today", letting the submit-time clamp correct
  /// a now-stale cached `validFrom` instead of POSTing yesterday's date (which
  /// the backend rejects with a 400 `@FutureOrPresent`). When unset (the
  /// router never passes it), `_today` falls back to `ref.read(clockProvider)`
  /// — never a bare `DateTime.now()` — so the E2E harness's pinned clock still
  /// reaches this screen. Tests pass a callback over a mutable clock they can
  /// advance between pick and Save to exercise the regression.
  final DateTime Function()? _clock;

  @override
  ConsumerState<WeeklyTemplateEditorScreen> createState() =>
      _WeeklyTemplateEditorScreenState();
}

class _WeeklyTemplateEditorScreenState
    extends ConsumerState<WeeklyTemplateEditorScreen> {
  static const _tag = 'feature.schedule.weeklyeditor';

  /// One editable [DayHours] per ISO weekday (Mon..Sun), or `null` for a
  /// day-off. Seeded once from the server list, then edited locally until Save.
  /// Used exclusively for the INTERVAL shape — interval window + breaks.
  List<DayHours?>? _days;

  /// Per-weekday mode + discrete times (Phase 15.8). Parallel to [_days]:
  /// entry `i` is `null` when day `i` is off (regardless of mode). When
  /// non-null, [TemplateDay.mode] and [TemplateDay.times] carry the discrete
  /// shape; [TemplateDay.intervals] is not authoritative here (that lives in
  /// [_days]). Seeded alongside [_days].
  List<TemplateDay?>? _templateDays;

  /// Last hours per day so toggling a day back on restores them rather than
  /// starting blank.
  late final List<DayHours> _stash = <DayHours>[
    for (int i = 0; i < _kDaysInWeek; i++) DayHours.defaultDay(),
  ];

  /// Stash for discrete times — parallel to [_stash] — so toggling a discrete
  /// day off and back on restores the discrete times.
  late final List<List<TimeOfDay>> _timesStash = <List<TimeOfDay>>[
    for (int i = 0; i < _kDaysInWeek; i++) <TimeOfDay>[],
  ];

  /// Stash for mode — which mode was active when a day was toggled off.
  late final List<WeekdayMode> _modeStash = <WeekdayMode>[
    for (int i = 0; i < _kDaysInWeek; i++) WeekdayMode.interval,
  ];

  /// The server template the draft was seeded from (null when the master has no
  /// template yet). Drives the create-vs-update-vs-delete decision and the
  /// dirty diff. Captured once alongside [_days].
  WeeklySchedule? _serverTemplate;

  /// The persisted server state projected onto the seven ISO weekdays — the
  /// dirty-diff source of truth for INTERVAL shape. Equals seven empty lists
  /// when `_serverTemplate == null` (the NO_SCHEDULE / fresh-create case).
  List<List<WorkInterval>>? _baseline;

  /// Persisted baseline for EXPLICIT_TIMES shape — discrete times per weekday.
  /// Parallel to [_baseline]. Empty list means "was not EXPLICIT_TIMES" or
  /// "was EXPLICIT_TIMES day-off".
  List<List<TimeOfDay>>? _baselineTimes;

  /// Persisted baseline mode per weekday (indexed Mon..Sun).
  List<WeekdayMode>? _baselineModes;

  /// Baseline display-only working window per weekday (indexed Mon..Sun) — the
  /// window that was on screen at seed time. `null` only for a day-off or an
  /// EXPLICIT_TIMES day, i.e. wherever no window is drawn at all.
  ///
  /// The window is persisted state, so the dirty-diff has to include it: two
  /// different windows can collapse to the SAME interval list (window 09:00–18:00
  /// with a 09:00–10:00 break, and window 10:00–18:00 with no break, both yield
  /// `[10:00–18:00]`). Without this the second shape would read as "no changes"
  /// and Save would stay disabled on a visibly-edited day.
  ///
  /// A LEGACY row (persisted `window == null`) is seeded with the window
  /// `DayHours.fromIntervals` DERIVED from its intervals, not with `null` — see
  /// [_seed]. Leaving it null skipped the window leg of the diff on exactly the
  /// rows the window feature exists to make persistable.
  List<WorkInterval?>? _baselineWindows;

  /// Staged validity-window draft (M585 rev. 2, SCH-57). Holds the window the
  /// master chose in the «Період дії графіка» sheet BEFORE the editor's Save is
  /// pressed — Save is the single commit point for first create AND for an
  /// existing template. `null` means "not chosen": first create persists
  /// open-ended (`validFrom = today`, `validTo = null`); an existing template
  /// keeps its persisted window. Discarded with the editor (no prompt).
  StagedScheduleWindow? _draftWindow;

  /// FIRST-CREATE submit-time error: set when Save is pressed on an otherwise
  /// saveable first-create draft but no validity window has been chosen
  /// ([_draftWindow] is null). Surfaced as an inline error under the active-
  /// window card (matching the form's other field errors) — Save stays enabled
  /// so the validation is enforced at submit, not by disabling the button.
  /// Cleared the moment a window is picked.
  bool _windowRequiredError = false;

  bool _saving = false;

  /// Drives the Save button's enabled state AND the inline disabled-reason hint
  /// in isolation. A single-day edit recomputes the dirty-diff + validation and
  /// pushes the result here, so only the Save area (wrapped in a
  /// `ValueListenableBuilder`) rebuilds — the 6 untouched `_DayCard`s never
  /// re-run `build()`/`validateDayHours`.
  final ValueNotifier<_SaveGate> _saveGateNotifier = ValueNotifier<_SaveGate>(
    _SaveGate.noChanges,
  );

  /// Drives the summary chip's open-day count in isolation. Updated alongside
  /// the Save gate on a toggle, so the chip rebuilds without touching the cards.
  final ValueNotifier<int> _openCountNotifier = ValueNotifier<int>(0);

  @override
  void dispose() {
    _saveGateNotifier.dispose();
    _openCountNotifier.dispose();
    super.dispose();
  }

  /// Kyiv-anchored (backlog :226): the backend's `@FutureOrPresent` validation
  /// on `validFrom` is a Kyiv civil-day check
  /// (`atStartOfDay(TimeZones.KYIV)`), so "today" here must be the Kyiv day
  /// the injected clock's instant falls on — not the device's own calendar
  /// day. See `shared/time/kyiv_day.dart`'s file header.
  ///
  /// The explicit constructor `clock:` (used by widget tests to pin "today")
  /// always wins when supplied. When the screen is reached through the
  /// router — which never passes `clock:` — this falls back to the injected
  /// `clockProvider` seam (mirrors `MasterSchedulePage._today` /
  /// `SlotPickerScreen._today`) rather than a bare `DateTime.now()`, so the
  /// E2E harness's globally-pinned clock reaches this screen too.
  DateTime get _today {
    // instant-ok: feeds kyivDayOf below, not used as a bare device-day anchor
    final DateTime c = widget._clock?.call() ?? ref.read(clockProvider)();
    return kyivDayOf(c);
  }

  // ── Seeding (once, on first successful load) ────────────────────────────────
  void _seed(List<WeeklySchedule> serverList) {
    if (_days != null) return;
    final WeeklySchedule? template = serverList.isEmpty
        ? null
        : serverList.first;
    final List<DayHours?> seeded = List<DayHours?>.filled(_kDaysInWeek, null);
    final List<TemplateDay?> seededTemplate = List<TemplateDay?>.filled(
      _kDaysInWeek,
      null,
    );
    final List<List<WorkInterval>> baseline = <List<WorkInterval>>[
      for (int i = 0; i < _kDaysInWeek; i++) <WorkInterval>[],
    ];
    final List<List<TimeOfDay>> baselineTimes = <List<TimeOfDay>>[
      for (int i = 0; i < _kDaysInWeek; i++) <TimeOfDay>[],
    ];
    final List<WeekdayMode> baselineModes = <WeekdayMode>[
      for (int i = 0; i < _kDaysInWeek; i++) WeekdayMode.interval,
    ];
    final List<WorkInterval?> baselineWindows = List<WorkInterval?>.filled(
      _kDaysInWeek,
      null,
    );
    if (template != null) {
      for (final TemplateDay d in template.days) {
        final int idx = d.dayOfWeek - 1;
        if (idx < 0 || idx >= _kDaysInWeek) continue;
        baselineModes[idx] = d.mode;
        if (d.mode == WeekdayMode.explicitTimes) {
          // EXPLICIT_TIMES day — seed discrete shape.
          baselineTimes[idx] = List<TimeOfDay>.of(d.times);
          if (d.times.isNotEmpty) {
            // Working explicit-times day: seed seeded slot so the card renders.
            seeded[idx] = DayHours.defaultDay(); // placeholder; not used by UI
            seededTemplate[idx] = TemplateDay(
              dayOfWeek: d.dayOfWeek,
              label: d.label,
              intervals: <WorkInterval>[],
              mode: WeekdayMode.explicitTimes,
              times: List<TimeOfDay>.of(d.times),
            );
          }
        } else {
          // INTERVAL day — seed interval shape.
          baseline[idx] = d.cloneIntervals();
          if (d.intervals.isNotEmpty) {
            // Seed with the STORED window when the row has one: the lossless
            // regime re-derives `breaks = window MINUS intervals`, so a break
            // flush against a window edge reappears as a break instead of being
            // swallowed. A legacy row (`window == null`) keeps the historical
            // gap reconstruction.
            final DayHours seededDay = DayHours.fromIntervals(
              d.intervals,
              window: d.window,
            );
            seeded[idx] = seededDay;
            // Baseline the window that is actually ON SCREEN, not just the
            // stored one. For a row WITH a stored window the two are identical.
            // For a LEGACY row (`d.window == null`) this captures the DERIVED
            // window `[first start, last end]` that `fromIntervals` just drew,
            // so the dirty-diff has something to compare against instead of
            // skipping the window leg entirely. Without it, a window-only edit
            // on a legacy row is invisible: e.g. persisted `[10:00–18:00]`, the
            // master drags від to 09:00 AND adds a compensating 09:00–10:00
            // break — `toIntervals()` re-collapses to `[10:00–18:00]`, matching
            // `_baseline`, so Save stayed disabled on a visibly-edited day.
            // Seeding the derived window keeps the "merely OPENING an untouched
            // legacy template is pristine" contract intact, because the seeded
            // draft window IS this value until the master moves it.
            baselineWindows[idx] = seededDay.window.clone();
            seededTemplate[idx] = TemplateDay(
              dayOfWeek: d.dayOfWeek,
              label: d.label,
              intervals: d.cloneIntervals(),
              mode: WeekdayMode.interval,
              times: const <TimeOfDay>[],
              window: d.window?.clone(),
            );
          }
        }
      }
    }
    // setState is safe here — called from build() during the data branch, so we
    // schedule it post-frame to avoid a setState-during-build assertion.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _serverTemplate = template;
        _days = seeded;
        _templateDays = seededTemplate;
        _baseline = baseline;
        _baselineTimes = baselineTimes;
        _baselineModes = baselineModes;
        _baselineWindows = baselineWindows;
      });
      // Pristine load: Save stays disabled until a real edit (Phase 6.2).
      _saveGateNotifier.value = _saveGate;
      _openCountNotifier.value = _openCount;
    });
  }

  /// Recompute the Save gate (and open-day count) after a single-day edit and
  /// push the results to the Save area / summary chip only. Does NOT call
  /// `setState`, so no `_DayCard` rebuilds.
  void _onDayMutated() {
    _saveGateNotifier.value = _saveGate;
    _openCountNotifier.value = _openCount;
  }

  // ── Derived state ───────────────────────────────────────────────────────────

  /// True when any WORKING day has a validation error.
  ///
  /// INTERVAL days: `dayHoursValid` (window + breaks).
  /// EXPLICIT_TIMES days: `discreteTimesValid` (non-empty, 15-min aligned).
  ///
  /// Day-off entries (null slot) are never in error.
  bool get _hasErrors {
    final List<DayHours?>? days = _days;
    final List<TemplateDay?>? tDays = _templateDays;
    if (days == null) return false;
    for (int i = 0; i < _kDaysInWeek; i++) {
      if (days[i] == null) continue; // day-off: no error
      final TemplateDay? td = tDays?[i];
      if (td != null && td.mode == WeekdayMode.explicitTimes) {
        // Working EXPLICIT_TIMES day — validate discrete times.
        if (!discreteTimesValid(td.times)) return true;
      } else {
        // Working INTERVAL day — validate window + breaks.
        if (!dayHoursValid(days[i]!)) return true;
      }
    }
    return false;
  }

  int get _openCount => _days?.where((DayHours? d) => d != null).length ?? 0;

  /// True when the draft differs from the PERSISTED server state. For INTERVAL
  /// days, compares the collapsed canonical interval list against [_baseline].
  /// For EXPLICIT_TIMES days, compares mode + sorted times against
  /// [_baselineModes] / [_baselineTimes], plus the display-only working window
  /// against [_baselineWindows] (two windows can collapse to the same interval
  /// list — see that field). Phase 6.2 pristine-load contract preserved: Save
  /// stays disabled until the user actually edits.
  bool get _isDirty {
    final List<DayHours?>? days = _days;
    final List<TemplateDay?>? tDays = _templateDays;
    final List<List<WorkInterval>>? baseline = _baseline;
    final List<List<TimeOfDay>>? baselineTimes = _baselineTimes;
    final List<WeekdayMode>? baselineModes = _baselineModes;
    final List<WorkInterval?>? baselineWindows = _baselineWindows;
    if (days == null || baseline == null) return false;
    for (int i = 0; i < _kDaysInWeek; i++) {
      final TemplateDay? td = tDays?[i];
      final WeekdayMode draftMode = (days[i] != null && td != null)
          ? td.mode
          : WeekdayMode.interval;
      final WeekdayMode persistedMode = baselineModes != null
          ? baselineModes[i]
          : WeekdayMode.interval;

      // Mode changed → always dirty.
      if (days[i] != null && draftMode != persistedMode) return true;

      if (days[i] != null && draftMode == WeekdayMode.explicitTimes) {
        // EXPLICIT_TIMES: compare sorted times.
        final List<TimeOfDay> draftTimes = td != null
            ? sortDedupeTimes(td.times)
            : <TimeOfDay>[];
        final List<TimeOfDay> persisted = baselineTimes != null
            ? sortDedupeTimes(baselineTimes[i])
            : <TimeOfDay>[];
        if (!_sameTimes(draftTimes, persisted)) return true;
      } else {
        // INTERVAL: compare collapsed intervals.
        final List<WorkInterval> draftIntervals = days[i] == null
            ? const <WorkInterval>[]
            : days[i]!.toIntervals();
        if (!_sameIntervals(draftIntervals, baseline[i])) return true;
        // …then the display-only window, which the intervals alone cannot
        // distinguish. A day-off draft has no window to compare, and neither
        // does a weekday that was never seeded as a working INTERVAL day
        // (baseline `null`). A legacy row IS compared — [_seed] baselines its
        // derived window — and merely OPENING an untouched legacy template is
        // still pristine, because the seeded draft window equals that baseline.
        final WorkInterval? persistedWindow = baselineWindows?[i];
        final DayHours? draftDay = days[i];
        if (draftDay != null &&
            persistedWindow != null &&
            (draftDay.window.startMinutes != persistedWindow.startMinutes ||
                draftDay.window.endMinutes != persistedWindow.endMinutes)) {
          return true;
        }
      }
    }
    return _stagedRangeDiffers;
  }

  /// Range leg of [_isDirty] (D2) — EXISTING template only. A staged window is
  /// a change when it differs from what Save would send without staging: the
  /// persisted `validTo` and `validFrom` with a past start counted as today.
  /// First create never counts the range (its working day already dirties).
  bool get _stagedRangeDiffers {
    final WeeklySchedule? t = _serverTemplate;
    final StagedScheduleWindow? draft = _draftWindow;
    if (t == null || draft == null) return false;
    final DateTime today = _today;
    final DateTime from = DateTime(
      t.validFrom.year,
      t.validFrom.month,
      t.validFrom.day,
    );
    final DateTime baseFrom = ScheduleDateMath(today: today).isPast(from)
        ? today
        : from;
    // Both ends null = the same (SCH-65: re-staging «Постійно» on an open-ended
    // template is not a change).
    return !_sameDate(draft.start, baseFrom) ||
        !_sameNullableDate(draft.end, t.validTo);
  }

  static bool _sameNullableDate(DateTime? a, DateTime? b) =>
      a == null || b == null ? a == b : _sameDate(a, b);

  static bool _sameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool _sameTimes(List<TimeOfDay> a, List<TimeOfDay> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].hour != b[i].hour || a[i].minute != b[i].minute) return false;
    }
    return true;
  }

  /// The current Save-button state and its reason. `saving` and `hasErrors`
  /// take precedence over the dirty check; a non-dirty draft is a clean no-op
  /// (`noChanges`) — surfaced as the inline hint so a day-off selection never
  /// looks like a broken Save button.
  _SaveGate get _saveGate {
    if (_saving) return _SaveGate.saving;
    if (_hasErrors) return _SaveGate.hasErrors;
    if (!_isDirty) return _SaveGate.noChanges;
    // A dirty draft (days, or for an existing template a staged range) is
    // saveable. The «Період дії графіка» sheet only STAGES the window into
    // `_draftWindow`; Save is the single commit point. An unset first-create
    // window does NOT disable Save: the button stays enabled on a dirty draft
    // and `_save` refuses the tap with the inline window-required error.
    return _SaveGate.saveable;
  }

  static bool _sameIntervals(List<WorkInterval> a, List<WorkInterval> b) {
    if (a.length != b.length) return false;
    final List<WorkInterval> sa = List<WorkInterval>.of(a)
      ..sort((x, y) => x.startMinutes.compareTo(y.startMinutes));
    final List<WorkInterval> sb = List<WorkInterval>.of(b)
      ..sort((x, y) => x.startMinutes.compareTo(y.startMinutes));
    for (int i = 0; i < sa.length; i++) {
      if (sa[i].startMinutes != sb[i].startMinutes ||
          sa[i].endMinutes != sb[i].endMinutes) {
        return false;
      }
    }
    return true;
  }

  // ── Mutations ────────────────────────────────────────────────────────────────
  /// Apply a day-on/off toggle to the host's canonical stores + stashes and
  /// return the new slot value to the (stateful) `_DayCard`, which rebuilds
  /// only itself. The host then recomputes the Save gate in isolation. No host
  /// `setState` — the 6 untouched cards stay put.
  ///
  /// Returns a record `(DayHours?, WeekdayMode, List<TimeOfDay>)` so the card
  /// can restore both interval and discrete state from the stash.
  ({DayHours? dayHours, WeekdayMode mode, List<TimeOfDay> times}) _toggleDay(
    int index,
    bool open,
  ) {
    final List<DayHours?> days = _days!;
    final List<TemplateDay?> tDays = _templateDays!;
    if (open) {
      days[index] = _stash[index].clone();
      tDays[index] = TemplateDay(
        dayOfWeek: index + 1,
        label: tDays[index]?.label ?? '',
        intervals: _stash[index].toIntervals(),
        mode: _modeStash[index],
        times: List<TimeOfDay>.of(_timesStash[index]),
        // Keep the restored day's window paired with its restored intervals;
        // an EXPLICIT_TIMES restore carries no window (setMode's contract).
        window: _modeStash[index] == WeekdayMode.explicitTimes
            ? null
            : _stash[index].window.clone(),
      );
    } else {
      // Stash current state before clearing.
      final DayHours? current = days[index];
      if (current != null) _stash[index] = current.clone();
      final TemplateDay? currentTd = tDays[index];
      if (currentTd != null) {
        _modeStash[index] = currentTd.mode;
        _timesStash[index] = List<TimeOfDay>.of(currentTd.times);
      }
      days[index] = null;
      tDays[index] = null;
    }
    _onDayMutated();
    final TemplateDay? td = tDays[index];
    return (
      dayHours: days[index],
      mode: td?.mode ?? WeekdayMode.interval,
      times: td?.times ?? const <TimeOfDay>[],
    );
  }

  /// «Заповнити Пн–Пт 9:00–18:00»: stages Mon–Fri as the default day
  /// (09:00–18:00, interval, no breaks) through the same [_toggleDay] path a
  /// manual toggle uses, so dirty tracking and validation behave identically.
  /// Writes nothing and leaves the validity window untouched (SCH-57).
  void _quickFillWeekdays() {
    setState(() {
      for (int i = 0; i < _kQuickFillDays; i++) {
        // Reset the stash so a day previously edited then switched off does
        // not leak its old hours into the fill.
        _stash[i] = DayHours.defaultDay();
        _modeStash[i] = WeekdayMode.interval;
        _timesStash[i] = <TimeOfDay>[];
        _toggleDay(i, true);
      }
    });
  }

  /// Called by `_DayCard` when the mode toggle is flipped. Updates the
  /// [_templateDays] slot for this weekday and recomputes the Save gate.
  void _onModeChanged(int index, WeekdayMode next) {
    final List<TemplateDay?> tDays = _templateDays!;
    final TemplateDay? td = tDays[index];
    if (td == null) return; // day-off — should not be called
    td.setMode(next);
    _onDayMutated();
  }

  /// Called by `_DayCard` when discrete times are mutated. The card mutates its
  /// own private `_times` copy (not the host's `TemplateDay`), so write the
  /// edited list back into the authoritative [TemplateDay.times] before
  /// recomputing the Save gate — otherwise the EXPLICIT_TIMES dirty check reads
  /// stale (empty) times and the Save button never enables.
  void _onTimesChanged(int index, List<TimeOfDay> times) {
    _templateDays?[index]?.times = List<TimeOfDay>.of(times);
    _onDayMutated();
  }

  /// Resolves [widget.scope], falling back to `ownScheduleScopeProvider`
  /// ("me") — Phase 312. `ref.read`, for use OUTSIDE `build()`; `build()`
  /// itself uses a `ref.watch`d local instead — same split
  /// `day_hours_sheet.dart`'s `_readScope` documents.
  ScheduleScope _readScope() =>
      widget.scope ?? ref.read(ownScheduleScopeProvider);

  // ── Save ──────────────────────────────────────────────────────────────────────
  Future<void> _save() async {
    // Phase 311 D2 — belt-and-braces: the control that reaches this handler
    // is already hidden for a non-editable viewer (see `build`), but refuse
    // the write here too, so a future entry point that calls `_save`
    // directly (keyboard action, different affordance) can't bypass the
    // hidden control. Guards BOTH branches below (`allOff` → delete,
    // otherwise → save) since both live in this one method.
    final ScheduleScope scope = _readScope();
    if (!ref.read(scheduleEditableProvider(scope))) {
      log('save: blocked — viewer is read-only', name: _tag);
      return;
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (_hasErrors) {
      showErrorSnack(context, l10n.weeklyEditorErrorsBanner);
      return;
    }

    final List<DayHours?> days = _days!;
    final WeeklySchedule? existing = _serverTemplate;
    final bool allOff = days.every((DayHours? d) => d == null);

    // FIRST-CREATE submit-time validation: the validity window is now REQUIRED
    // to create the first schedule. Enforced HERE (with an inline error under
    // the active-window card), NOT by disabling Save — the button enables on
    // ≥1 valid working day. When there is something to persist (`!allOff`) but
    // no window was chosen (`_draftWindow == null`), surface the inline error
    // and bail: do NOT persist, do NOT navigate, stay on the editor. The
    // all-off branch never reaches here as saveable (it's a clean no-op), so it
    // is excluded so an all-off draft never trips the window-required error.
    if (existing == null && !allOff && _draftWindow == null) {
      setState(() => _windowRequiredError = true);
      return;
    }

    // FIRST-CREATE STALE-DATE RE-ANCHOR (M6): the staged validity window caches
    // a `validFrom` captured when the «Період дії графіка» preset was picked. If
    // the master crosses midnight between picking it and pressing Save, that
    // cached start is now YESTERDAY and the backend's `@FutureOrPresent` guard
    // rejects the create with a 400. Re-anchor the staged window to a freshly
    // recomputed today (clamping its end so it never precedes the new start),
    // make the shift VISIBLE — the active-window card now reads today + a
    // snackbar explains it — and bail this press rather than silently shifting
    // the window. The master confirms by pressing Save again, which now persists
    // a present-or-future `validFrom`.
    final StagedScheduleWindow? draft = _draftWindow;
    if (existing == null && draft != null) {
      final DateTime today = _today;
      if (ScheduleDateMath(today: today).isPast(draft.start)) {
        final DateTime? draftEnd = draft.end;
        // A null end (open-ended) stays null.
        final DateTime? end = draftEnd != null && draftEnd.isBefore(today)
            ? today
            : draftEnd;
        setState(
          () => _draftWindow = StagedScheduleWindow(start: today, end: end),
        );
        _onDayMutated();
        showWarningSnack(
          context,
          l10n.weeklyEditorWindowReanchored(_ddmm(today)),
        );
        return;
      }
    }

    setState(() => _saving = true);
    _saveGateNotifier.value = _saveGate;
    try {
      final WeeklyScheduleNotifier notifier = ref.read(
        weeklyScheduleProvider(scope).notifier,
      );

      // Whether the all-off branch actually had a template to delete. When
      // there is nothing to persist (all-off with no existing template), there
      // is no mutation to inspect — treat it as a clean no-op below.
      bool mutated = true;

      if (allOff) {
        // No working days. If a template exists, deleting it returns the master
        // to the NO_SCHEDULE state (so the calendar empty-state shows again).
        // If none exists there is nothing to persist.
        if (existing?.id != null) {
          if (kDebugMode) {
            log('save: all-off → delete ${existing!.id}', name: _tag);
          }
          await notifier.delete(existing!.id!);
        } else {
          mutated = false;
        }
      } else {
        final WeeklySchedule schedule = _buildSchedule(days, existing);
        if (kDebugMode) {
          log(
            'save: ${existing?.id == null ? 'create' : 'update'} '
            'template ($_openCount open days)',
            name: _tag,
            level: 800,
          );
        }
        await notifier.save(schedule, scheduleId: existing?.id);
      }

      if (!mounted) return;
      // `WeeklyScheduleNotifier.save` / `.delete` wrap their work in
      // `AsyncValue.guard`, so a failed POST/PUT/DELETE does NOT throw here — it
      // surfaces as an [AsyncError] on the provider state. Read that resulting
      // state and branch on it: only pop + show success when the mutation
      // actually persisted (`hasError == false`). A no-op (all-off, no existing
      // template) never touched the provider, so skip the check for it.
      if (mutated) {
        final AsyncValue<List<WeeklySchedule>> result = ref.read(
          weeklyScheduleProvider(scope),
        );
        if (result.hasError) {
          final Object? error = result.error;
          showErrorSnack(context, scheduleSaveErrorMessage(error, context));
          // DC-D: a failed CREATE may have reached the server (lost response).
          // Look the template up again so the next Save is an update, not a
          // second create.
          if (existing == null && !allOff) {
            await _adoptServerTemplateAfterFailedCreate(scope);
          }
          return;
        }
      }

      showSuccessSnack(context, l10n.savedSnackbar);
      if (widget.fromSetup && context.canPop()) {
        context.pop(true);
      } else if (context.canPop()) {
        context.pop();
      } else {
        context.go(RouteNames.masterSchedule);
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        _saveGateNotifier.value = _saveGate;
      }
    }
  }

  /// DC-D (same lost-response class as DC-A): after a failed CREATE, refetch
  /// what [_seed] reads. When a template now exists, adopt it as
  /// [_serverTemplate] so the next Save PUTs it. [_days] and the staged range
  /// stay untouched (SCH-57) and [_seed] is NOT re-run. A failed refetch (still
  /// offline) changes nothing.
  Future<void> _adoptServerTemplateAfterFailedCreate(
    ScheduleScope scope,
  ) async {
    try {
      final List<WeeklySchedule> fresh = await ref.refresh(
        weeklyScheduleProvider(scope).future,
      );
      if (!mounted || fresh.isEmpty) return;
      setState(() => _serverTemplate = fresh.first);
    } on Object catch (e, st) {
      log(
        'save: refetch after failed create failed',
        name: _tag,
        level: 900,
        error: e,
        stackTrace: st,
      );
    }
  }

  /// Maps the 7 draft days onto a [WeeklySchedule], preserving the loaded
  /// template's active window. For each weekday the mode is taken from
  /// [_templateDays]; EXPLICIT_TIMES days carry [TemplateDay.times]; INTERVAL
  /// days carry the collapsed [DayHours.toIntervals()] list.
  ///
  /// Window sourcing:
  ///   • [_draftWindow] set (staged in the sheet) — it wins, for an existing
  ///     template and first create alike (`validFrom = start`, `validTo = end`).
  ///   • EXISTING template, nothing staged — `validFrom`/`validTo` come from
  ///     [existing], preserving the persisted window verbatim.
  ///   • FIRST CREATE, nothing staged — the submit-time guard in [_save]
  ///     guarantees `_draftWindow != null` on the persist path, so the
  ///     `_today` / `null` fallbacks only apply to the throwaway `base`
  ///     schedule built for the «Період дії графіка» sheet.
  WeeklySchedule _buildSchedule(
    List<DayHours?> days,
    WeeklySchedule? existing,
  ) {
    final List<TemplateDay?> tDays =
        _templateDays ?? List<TemplateDay?>.filled(_kDaysInWeek, null);
    final List<TemplateDay> templateDays = <TemplateDay>[
      for (int i = 0; i < _kDaysInWeek; i++)
        () {
          final TemplateDay? td = tDays[i];
          if (days[i] == null) {
            // Day off.
            return TemplateDay(
              dayOfWeek: i + 1,
              label: _serverTemplate?.days[i].label ?? '',
              intervals: <WorkInterval>[],
              mode: td?.mode ?? WeekdayMode.interval,
              times: const <TimeOfDay>[],
            );
          }
          if (td != null && td.mode == WeekdayMode.explicitTimes) {
            return TemplateDay(
              dayOfWeek: i + 1,
              label: _serverTemplate?.days[i].label ?? '',
              intervals: <WorkInterval>[],
              mode: WeekdayMode.explicitTimes,
              times: List<TimeOfDay>.of(td.times),
            );
          }
          return TemplateDay(
            dayOfWeek: i + 1,
            label: _serverTemplate?.days[i].label ?? '',
            intervals: days[i]!.toIntervals(),
            mode: WeekdayMode.interval,
            times: const <TimeOfDay>[],
            // Persist the edited від–до as display-only metadata so an
            // edge-flush break survives the next load. `toIntervals()` walks
            // this exact window and clamps to it, so the backend's
            // "window contains every interval" check holds by construction.
            window: days[i]!.window.clone(),
          );
        }(),
    ];
    // SUBMIT-TIME CLAMP (M6): resolve `validFrom` against a FRESH today, never a
    // value frozen at preset-pick time. First create draws it from the REQUIRED
    // draft window; an existing template preserves its persisted start; the
    // `_today` fallback only covers the throwaway sheet-base build. Whatever the
    // source, a start that has fallen into the past (a draft cached before a
    // midnight rollover, or a legacy window whose `validFrom` predates today) is
    // clamped UP to today so the backend's `@FutureOrPresent` guard never 400s.
    // `validTo` is then clamped so it never ends before the corrected start
    // (a no-op for the current presets, but a guard against an inverted window).
    final ScheduleDateMath dateMath = ScheduleDateMath(today: _today);
    final DateTime candidateFrom =
        _draftWindow?.start ?? existing?.validFrom ?? _today;
    final DateTime validFrom = dateMath.isPast(candidateFrom)
        ? dateMath.today
        : candidateFrom;
    DateTime? validTo = _draftWindow != null
        ? _draftWindow!.end
        : existing?.validTo; // a staged null end passes through (SCH-65)
    if (validTo != null && validTo.isBefore(validFrom)) {
      validTo = validFrom;
    }
    return WeeklySchedule(
      id: existing?.id,
      validFrom: validFrom,
      validTo: validTo,
      days: templateDays,
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────--
  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Phase 312 — additive: `null` (every pre-existing caller) resolves
    // through `ownScheduleScopeProvider` and renders byte-identically to
    // before this phase.
    final ScheduleScope scope =
        widget.scope ?? ref.watch(ownScheduleScopeProvider);
    final AsyncValue<List<WeeklySchedule>> asyncWeekly = ref.watch(
      weeklyScheduleProvider(scope),
    );
    // Phase 311 — safety net under the `/schedule` router gate (which is
    // what actually keeps a read-only viewer off this screen today): if that
    // gate is ever weakened, moved or refactored away, this self-check keeps
    // the edit surface enclosed on its own.
    final bool editable = ref.watch(scheduleEditableProvider(scope));

    return Scaffold(
      backgroundColor: BrandColors.base,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            VelvetTopBar(
              title: l10n.scheduleWeeklyEditorTitle,
              backSemanticLabel: l10n.registerBackStep,
              onBack: () {
                if (context.canPop()) {
                  context.pop();
                } else if (scope is SalonMasterScheduleScope) {
                  // Phase 312 — a cold-deep-linked salon-scoped editor with no
                  // back stack must fall back to the SALON-scoped schedule
                  // route, never the root `/schedule` (INDEPENDENT_MASTER-only
                  // — an owner/admin would be immediately role-gate-bounced
                  // away from it).
                  context.go(
                    RouteNames.salonManageStaffSchedule(
                      scope.salonId,
                      scope.masterId,
                    ),
                  );
                } else {
                  context.go(RouteNames.masterSchedule);
                }
              },
            ),
            if (widget.lead != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  VelvetSpacing.md + VelvetSpacing.sm,
                  VelvetSpacing.sm,
                  VelvetSpacing.md + VelvetSpacing.sm,
                  0,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.lead!,
                    key: const Key('schedule-owner-lead'),
                    style: VelvetText.updateGateBody,
                  ),
                ),
              ),
            Expanded(
              child: asyncWeekly.when(
                loading: () {
                  // DC-E: a refetch (DC-D) or a save in flight keeps the seeded
                  // editor mounted; only the first load shows the spinner.
                  if (_days != null) {
                    return _buildLoaded(l10n, editable: editable);
                  }
                  return const Center(
                    child: CircularProgressIndicator(color: BrandColors.accent),
                  );
                },
                error: (Object e, _) {
                  // SCH-57 — a rejected SAVE keeps the editor (already seeded)
                  // open with its staged range and day edits; only a failed
                  // initial LOAD (nothing seeded) shows the retry body.
                  if (_days != null) {
                    return _buildLoaded(l10n, editable: editable);
                  }
                  return _ErrorBody(
                    failure: e,
                    onRetry: () =>
                        ref.invalidate(weeklyScheduleProvider(scope)),
                  );
                },
                data: (List<WeeklySchedule> serverList) {
                  _seed(serverList);
                  return _buildLoaded(l10n, editable: editable);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The loaded editor body — also rendered when a SAVE is rejected (the
  /// provider flips to [AsyncError] but the seeded draft must stay on screen).
  Widget _buildLoaded(AppLocalizations l10n, {required bool editable}) {
    final List<DayHours?>? days = _days;
    if (days == null) {
      // Post-frame seed hasn't landed yet — one frame of spinner.
      return const Center(
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }
    if (!editable) {
      // D1 — normal chrome (VelvetTopBar above) stays; the day
      // rows' editors and the save/delete actions are omitted
      // entirely rather than rendered disabled.
      return Padding(
        padding: const EdgeInsets.all(VelvetSpacing.lg),
        child: SalonNoticeCard(
          key: const Key('weekly-editor-read-only-notice'),
          icon: Icons.lock_outline,
          title: l10n.scheduleViewOnly,
          body: l10n.scheduleReadOnlyEditorBody,
        ),
      );
    }
    return _LoadedBody(
      days: days,
      templateDays:
          _templateDays ?? List<TemplateDay?>.filled(_kDaysInWeek, null),
      openCountListenable: _openCountNotifier,
      saveGateListenable: _saveGateNotifier,
      saving: _saving,
      activeWindow: _activeWindowLabel(l10n),
      isWindowSet: _serverTemplate != null || _draftWindow != null,
      windowRequiredError: _windowRequiredError,
      l10n: l10n,
      onToggle: _toggleDay,
      onMutated: _onDayMutated,
      onModeChanged: _onModeChanged,
      onTimesChanged: _onTimesChanged,
      onSave: _save,
      onTapWindow: _openApplyWindowSheet,
      onQuickFill: _serverTemplate == null ? _quickFillWeekdays : null,
    );
  }

  /// Opens the «Період дії графіка» sheet and STAGES the returned window in
  /// [_draftWindow] (M585 rev. 2, SCH-57) — for an existing template and first
  /// create alike. The sheet never writes, and the `base` it receives only seeds
  /// its current range, so unsaved day edits are not persisted; Save sends days
  /// + range in one request.
  Future<void> _openApplyWindowSheet() async {
    final List<DayHours?>? days = _days;
    if (days == null) return;
    final WeeklySchedule base = _buildSchedule(days, _serverTemplate);
    final Object? result = await showApplyScheduleSheet(
      context,
      baseSchedule: base,
      today: _today,
      scope: _readScope(),
    );
    if (!mounted) return;
    if (result is! StagedScheduleWindow) return; // dismissed without choosing
    setState(() {
      _draftWindow = result;
      // A window is now chosen — clear the submit-time required error.
      _windowRequiredError = false;
    });
    _onDayMutated();
    if (kDebugMode) {
      log(
        'apply-window: staged ${result.start} → ${result.end ?? 'open'}',
        name: _tag,
      );
    }
  }

  /// The informational active-window line for the card.
  ///
  /// Reflects the staged [_draftWindow] (chosen-but-unsaved) when set, for an
  /// existing template and first create alike. Otherwise an existing template
  /// shows its persisted `validFrom`/`validTo`, and first create the placeholder
  /// prompt («not chosen yet»).
  String _activeWindowLabel(AppLocalizations l10n) {
    final WeeklySchedule? t = _serverTemplate;
    final StagedScheduleWindow? draft = _draftWindow;
    if (draft != null) {
      final DateTime? draftEnd = draft.end;
      if (draftEnd == null) {
        return l10n.weeklyEditorActiveWindowOpenEnded(_ddmm(draft.start));
      }
      return l10n.weeklyEditorActiveWindowRange(
        _ddmm(draft.start),
        _ddmm(draftEnd),
      );
    }
    if (t == null) return l10n.weeklyEditorActiveWindowUnset;
    final DateTime from = t.validFrom;
    final DateTime? to = t.validTo;
    if (to == null) {
      return l10n.weeklyEditorActiveWindowOpenEnded(_ddmm(from));
    }
    return l10n.weeklyEditorActiveWindowRange(_ddmm(from), _ddmm(to));
  }

  static String _ddmm(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
}

// ─────────────────────────────────────────────────────────────────────────────
// Loaded body.
// ─────────────────────────────────────────────────────────────────────────────
class _LoadedBody extends StatelessWidget {
  _LoadedBody({
    required this.days,
    required this.templateDays,
    required this.openCountListenable,
    required this.saveGateListenable,
    required this.saving,
    required this.activeWindow,
    required this.isWindowSet,
    required this.windowRequiredError,
    required this.l10n,
    required this.onToggle,
    required this.onMutated,
    required this.onModeChanged,
    required this.onTimesChanged,
    required this.onSave,
    required this.onTapWindow,
    this.onQuickFill,
  });

  /// Filled active-window label style — committed value (Nunito 13/700, text).
  static final TextStyle _windowSetStyle = VelvetText.bodyStrong13;

  /// Unset active-window prompt style — reads as a placeholder, not a value
  /// (Nunito 13/600, placeholder color). See frontend-design judgment.
  static final TextStyle _windowUnsetStyle = VelvetText.schedWindowUnset;

  final List<DayHours?> days;

  /// Parallel mode+times tracking per weekday (Phase 15.8).
  final List<TemplateDay?> templateDays;

  /// Open-day count, listened to so only the summary chip rebuilds on a toggle.
  final ValueListenable<int> openCountListenable;

  /// Save gate (enabled state + disabled reason), listened to so only the Save
  /// area (button + inline hint) rebuilds on an edit.
  final ValueListenable<_SaveGate> saveGateListenable;
  final bool saving;
  final String activeWindow;

  /// Whether a validity window has been persisted. When `false`, [activeWindow]
  /// is the unset placeholder prompt and the card renders it as a placeholder
  /// (muted weight/color) rather than a committed value.
  final bool isWindowSet;

  /// FIRST-CREATE submit-time error: when `true`, an inline error is rendered
  /// under the active-window card prompting the user to choose the (now
  /// required) validity period. Set when Save is pressed on an otherwise-
  /// saveable first-create draft with no window chosen; Save itself stays
  /// enabled (validation is enforced at submit, not by disabling the button).
  final bool windowRequiredError;
  final AppLocalizations l10n;

  /// Applies a day toggle in the host and returns the record of new slot values
  /// (dayHours, mode, times) for the (stateful) `_DayCard` to render.
  final ({DayHours? dayHours, WeekdayMode mode, List<TimeOfDay> times})
  Function(int index, bool open)
  onToggle;

  /// Notifies the host to recompute the Save gate after an in-place edit.
  final VoidCallback onMutated;

  /// Called when the day's mode toggle is flipped.
  final void Function(int index, WeekdayMode next) onModeChanged;

  /// Called after discrete times are mutated by the `_DayCard`. Threads the
  /// card's current times list up so the host can write it back into the
  /// authoritative [TemplateDay.times] before recomputing the Save gate.
  final void Function(int index, List<TimeOfDay> times) onTimesChanged;

  final Future<void> Function() onSave;

  /// Opens the «Період дії графіка» sheet to set the validity window.
  final Future<void> Function() onTapWindow;

  /// Quick-fill Mon–Fri action; `null` hides it (a template already exists).
  /// When set, it is shown only while every day is off.
  final VoidCallback? onQuickFill;

  /// `IntervalEditorStrings` is invariant for the screen's lifetime — resolve
  /// it once instead of rebuilding it on every `build`.
  late final IntervalEditorStrings _strings = _intervalStrings();

  /// `DiscreteTimesEditorStrings` — resolved once alongside [_strings].
  late final DiscreteTimesEditorStrings _discreteStrings =
      _buildDiscreteStrings();

  static String _dayLabel(AppLocalizations l10n, int dow) => switch (dow) {
    1 => l10n.weekdayMon,
    2 => l10n.weekdayTue,
    3 => l10n.weekdayWed,
    4 => l10n.weekdayThu,
    5 => l10n.weekdayFri,
    6 => l10n.weekdaySat,
    _ => l10n.weekdaySun,
  };

  IntervalEditorStrings _intervalStrings() => IntervalEditorStrings(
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

  DiscreteTimesEditorStrings _buildDiscreteStrings() =>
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

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              VelvetSpacing.md,
              VelvetSpacing.md,
              VelvetSpacing.md,
              VelvetSpacing.xl,
            ),
            children: <Widget>[
              _summaryChip(),
              const SizedBox(height: VelvetSpacing.sm + 2),
              _activeWindowCard(),
              // Submit-time inline error when the (now required) validity window
              // was not chosen — mirrors the form's other field errors
              // (error-tinted feedback text). Save stays enabled; this is the
              // only signal of the failed first-create attempt.
              if (windowRequiredError) ...<Widget>[
                const SizedBox(height: VelvetSpacing.sm),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: VelvetSpacing.sm,
                  ),
                  child: Row(
                    key: const Key('error-validity-window'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: BrandColors.error,
                      ),
                      const SizedBox(width: VelvetSpacing.xs),
                      Expanded(
                        child: Text(
                          l10n.scheduleValidityRangeRequired,
                          style: VelvetText.feedback(BrandColors.error),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (onQuickFill != null)
                ValueListenableBuilder<int>(
                  valueListenable: openCountListenable,
                  builder: (BuildContext context, int openCount, _) {
                    if (openCount != 0) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: VelvetSpacing.sm),
                      child: Center(
                        child: QuietAction(
                          key: const Key('weekly-quick-fill'),
                          label: l10n.weeklyEditorQuickFillWeekdays,
                          icon: Icons.auto_fix_high_outlined,
                          onPressed: onQuickFill!,
                        ),
                      ),
                    );
                  },
                ),
              const SizedBox(height: VelvetSpacing.lg),
              for (int i = 0; i < _kDaysInWeek; i++) ...<Widget>[
                _DayCard(
                  key: Key('weekly-day-${i + 1}'),
                  dayOfWeek: i + 1,
                  label: _dayLabel(l10n, i + 1),
                  initialDay: days[i],
                  initialMode: templateDays[i]?.mode ?? WeekdayMode.interval,
                  initialTimes: templateDays[i]?.times ?? const <TimeOfDay>[],
                  dayOffLabel: l10n.workingHoursClosedLabel,
                  dayOffRestLabel: l10n.weeklyEditorDayOffRest,
                  toggleSemanticLabel: l10n.weeklyEditorDayToggleSemantic(
                    _dayLabel(l10n, i + 1),
                  ),
                  modeToggleSemantic: l10n.discreteTimesModeSemantic,
                  segmentIntervalLabel: l10n.discreteTimesSegmentInterval,
                  segmentExplicitLabel: l10n.discreteTimesSegmentExplicit,
                  strings: _strings,
                  discreteStrings: _discreteStrings,
                  onToggle: (bool open) => onToggle(i, open),
                  onMutated: onMutated,
                  onModeChanged: (WeekdayMode next) => onModeChanged(i, next),
                  onTimesChanged: (List<TimeOfDay> times) =>
                      onTimesChanged(i, times),
                ),
                if (i != _kDaysInWeek - 1)
                  const SizedBox(height: VelvetSpacing.md),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            VelvetSpacing.md,
            VelvetSpacing.sm,
            VelvetSpacing.md,
            VelvetSpacing.md,
          ),
          child: ValueListenableBuilder<_SaveGate>(
            valueListenable: saveGateListenable,
            builder: (BuildContext context, _SaveGate gate, _) {
              final bool canSave = gate == _SaveGate.saveable;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  // Explain a disabled Save when the draft is a clean no-op
                  // (e.g. an all-off week with no template) so a day-off
                  // selection never looks like a broken button.
                  if (gate == _SaveGate.noChanges) ...<Widget>[
                    Text(
                      key: const Key('weekly-no-changes-hint'),
                      l10n.weeklyEditorNoChangesHint,
                      style: VelvetText.feedback(BrandColors.muted),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: VelvetSpacing.xs),
                  ],
                  NeumorphicButton(
                    key: const Key('btn-save-weekly-template'),
                    label: l10n.step3CtaSave,
                    icon: Icons.check_rounded,
                    loading: saving,
                    onPressed: null,
                    onPressedAsync: canSave ? onSave : null,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _summaryChip() {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.calendar_today_rounded,
            size: 15,
            color: BrandColors.muted.withValues(alpha: 0.8),
          ),
          const SizedBox(width: VelvetSpacing.xs),
          ValueListenableBuilder<int>(
            valueListenable: openCountListenable,
            builder: (BuildContext context, int openCount, _) {
              return Text(
                l10n.weeklyEditorOpenCount(openCount),
                style: VelvetText.label().copyWith(letterSpacing: 0),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Tappable active-window card. Opens the «Період дії графіка» sheet
  /// ([onTapWindow]) to set the validity window (`validFrom`/`validTo`) via a
  /// preset or custom range (Phase 15.5). A trailing chevron + the
  /// localized hint invite the tap so the affordance is never a dead button.
  Widget _activeWindowCard() {
    return Semantics(
      button: true,
      label: activeWindow,
      child: GestureDetector(
        key: const Key('weekly-active-window-card'),
        onTap: onTapWindow,
        behavior: HitTestBehavior.opaque,
        child: NeumorphicCard(
          padding: const EdgeInsets.symmetric(
            horizontal: VelvetSpacing.md,
            vertical: VelvetSpacing.sm + 2,
          ),
          shadows: VelvetShadows.extrudedSmall,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(
                Icons.event_available_rounded,
                size: 16,
                color: BrandColors.accent,
              ),
              const SizedBox(width: VelvetSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      activeWindow,
                      style: isWindowSet ? _windowSetStyle : _windowUnsetStyle,
                    ),
                    const SizedBox(height: VelvetSpacing.xs),
                    Text(
                      l10n.weeklyEditorActiveWindowHint,
                      style: VelvetText.feedback(BrandColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: VelvetSpacing.sm),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: BrandColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _DayCard — one neumorphic card per ISO weekday.
// ─────────────────────────────────────────────────────────────────────────────
class _DayCard extends StatefulWidget {
  const _DayCard({
    super.key,
    required this.dayOfWeek,
    required this.label,
    required this.initialDay,
    required this.initialMode,
    required this.initialTimes,
    required this.dayOffLabel,
    required this.dayOffRestLabel,
    required this.toggleSemanticLabel,
    required this.modeToggleSemantic,
    required this.segmentIntervalLabel,
    required this.segmentExplicitLabel,
    required this.strings,
    required this.discreteStrings,
    required this.onToggle,
    required this.onMutated,
    required this.onModeChanged,
    required this.onTimesChanged,
  });

  final int dayOfWeek;
  final String label;

  /// The host's slot value for this weekday at seed/save time. The card holds
  /// its own reference and mutates it in place; the host shares the SAME
  /// `DayHours` object via [_days], so the dirty-diff/save sees every edit.
  final DayHours? initialDay;

  /// Seeded mode for this weekday (Phase 15.8).
  final WeekdayMode initialMode;

  /// Seeded discrete times for this weekday (Phase 15.8). Mutable in place by
  /// [DiscreteTimesEditor] (this widget holds a local copy).
  final List<TimeOfDay> initialTimes;

  final String dayOffLabel;
  final String dayOffRestLabel;
  final String toggleSemanticLabel;
  final String modeToggleSemantic;
  final String segmentIntervalLabel;
  final String segmentExplicitLabel;
  final IntervalEditorStrings strings;
  final DiscreteTimesEditorStrings discreteStrings;

  /// Applies the toggle in the host and returns the record of new slot values
  /// (dayHours, mode, times) for this card to render.
  final ({DayHours? dayHours, WeekdayMode mode, List<TimeOfDay> times})
  Function(bool open)
  onToggle;

  /// Notifies the host to recompute the Save gate after an in-place INTERVAL edit.
  final VoidCallback onMutated;

  /// Called when the mode toggle is flipped — notifies the host + Save gate.
  final void Function(WeekdayMode next) onModeChanged;

  /// Called after discrete times are mutated — passes the card's current times
  /// list up so the host can write it back, then notifies the Save gate.
  final void Function(List<TimeOfDay> times) onTimesChanged;

  @override
  State<_DayCard> createState() => _DayCardState();
}

class _DayCardState extends State<_DayCard> {
  /// This day's editable hours (INTERVAL shape), shared by reference with the
  /// host's `_days` slot. Mutated in place by [IntervalEditor].
  late DayHours? _day = widget.initialDay;

  /// Current mode — driven by the host's [_templateDays] and the local toggle.
  late WeekdayMode _mode = widget.initialMode;

  /// Discrete start times for EXPLICIT_TIMES mode — mutable in place.
  late List<TimeOfDay> _times = List<TimeOfDay>.of(widget.initialTimes);

  @override
  void didUpdateWidget(_DayCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Re-seed after a host-level rebuild (e.g. a fresh load after apply-window)
    // so the card tracks the canonical state rather than stale local references.
    if (!identical(oldWidget.initialDay, widget.initialDay)) {
      _day = widget.initialDay;
    }
    if (oldWidget.initialMode != widget.initialMode) {
      _mode = widget.initialMode;
    }
    if (!identical(oldWidget.initialTimes, widget.initialTimes)) {
      _times = List<TimeOfDay>.of(widget.initialTimes);
    }
  }

  void _handleToggle(bool open) {
    final result = widget.onToggle(open);
    setState(() {
      _day = result.dayHours;
      _mode = result.mode;
      _times = List<TimeOfDay>.of(result.times);
    });
  }

  void _handleIntervalChanged() {
    // IntervalEditor mutated `_day` in place; rebuild this card only, then
    // notify the host to recompute the Save gate.
    setState(() {});
    widget.onMutated();
  }

  void _handleModeChanged(WeekdayMode next) {
    if (_mode == next) return;
    setState(() => _mode = next);
    widget.onModeChanged(next);
  }

  void _handleTimesChanged() {
    // DiscreteTimesEditor mutated `_times` in place; rebuild this card only,
    // then thread the current times up so the host writes them back into its
    // authoritative TemplateDay before recomputing the Save gate.
    setState(() {});
    widget.onTimesChanged(_times);
  }

  // ── Mode toggle chip (mirrors _modeChip in DayHoursSheet) ─────────────────
  Widget _modeChip({
    required Key valueKey,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final Color tint = selected ? BrandColors.accentDeep : BrandColors.muted;
    final Widget content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.md,
        vertical: VelvetSpacing.sm + 2,
      ),
      child: Text(
        label,
        overflow: TextOverflow.ellipsis,
        style: VelvetText.bodyStrong13.copyWith(color: tint),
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

  @override
  Widget build(BuildContext context) {
    final DayHours? day = _day;
    final bool active = day != null;
    return NeumorphicCard(
      padding: const EdgeInsets.symmetric(
        horizontal: VelvetSpacing.md + 2,
        vertical: VelvetSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // ── Day label + on/off toggle ──────────────────────────────────────
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.label,
                  style: VelvetText.subheading().copyWith(
                    color: active ? BrandColors.text : BrandColors.muted,
                  ),
                ),
              ),
              if (!active) ...<Widget>[
                Text(
                  widget.dayOffLabel,
                  style: VelvetText.label().copyWith(color: BrandColors.muted),
                ),
                const SizedBox(width: VelvetSpacing.sm + 2),
              ],
              NeumorphicToggle(
                key: Key('weekly-toggle-${widget.dayOfWeek}'),
                value: active,
                onChanged: _handleToggle,
                semanticLabel: widget.toggleSemanticLabel,
              ),
            ],
          ),
          const SizedBox(height: VelvetSpacing.md),

          // ── Working-day body ───────────────────────────────────────────────
          if (active) ...<Widget>[
            // Mode toggle (Інтервал / Окремі години) — only for working days.
            Semantics(
              label: widget.modeToggleSemantic,
              child: Row(
                key: Key('weekly-mode-toggle-${widget.dayOfWeek}'),
                children: <Widget>[
                  Expanded(
                    child: _modeChip(
                      valueKey: Key('weekly-mode-interval-${widget.dayOfWeek}'),
                      label: widget.segmentIntervalLabel,
                      selected: _mode == WeekdayMode.interval,
                      onTap: () => _handleModeChanged(WeekdayMode.interval),
                    ),
                  ),
                  const SizedBox(width: VelvetSpacing.sm + 2),
                  Expanded(
                    child: _modeChip(
                      valueKey: Key('weekly-mode-explicit-${widget.dayOfWeek}'),
                      label: widget.segmentExplicitLabel,
                      selected: _mode == WeekdayMode.explicitTimes,
                      onTap: () =>
                          _handleModeChanged(WeekdayMode.explicitTimes),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: VelvetSpacing.md),

            // Editor body — swaps on mode change.
            if (_mode == WeekdayMode.interval)
              IntervalEditor(
                day: day,
                onChanged: _handleIntervalChanged,
                strings: widget.strings,
                fieldKeyPrefix: 'weekly-day-${widget.dayOfWeek}',
              )
            else
              DiscreteTimesEditor(
                times: _times,
                onChanged: _handleTimesChanged,
                strings: widget.discreteStrings,
                fieldKeyPrefix: 'weekly-day-${widget.dayOfWeek}',
              ),
          ] else ...<Widget>[
            // Day-off placeholder row.
            Row(
              children: <Widget>[
                const Icon(
                  Icons.bedtime_outlined,
                  size: 17,
                  color: BrandColors.faint,
                ),
                const SizedBox(width: VelvetSpacing.sm),
                Text(
                  widget.dayOffRestLabel,
                  style: VelvetText.body().copyWith(color: BrandColors.muted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Error body — neumorphic retry (mirrors the schedule / working-hours screens).
// ─────────────────────────────────────────────────────────────────────────────
class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.failure, required this.onRetry});

  final Object failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String message = failure is Failure
        ? (failure as Failure).userMessage(context)
        : l10n.errUnknown;
    return Center(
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
              key: const Key('weekly-editor-retry'),
              label: l10n.retryLabel,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}
