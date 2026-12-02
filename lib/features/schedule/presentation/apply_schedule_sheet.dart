// Phase 15.5 — ApplyScheduleSheet («Період дії графіка»).
//
// The Propagate / active-window surface: the master sets the weekly template's
// VALIDITY WINDOW (`validFrom` / `validTo`) for a chosen period — via a quick
// preset («Весь поточний місяць / Наступні 3 місяці / Весь рік / Постійно») or a
// custom range from the [PeriodRangePicker] — and «Застосувати» stages it.
//
// M585 rev. 2 (SCH-57): «Застосувати» only STAGES the chosen window — it pops a
// [StagedScheduleWindow] (M585 rev. 3, SCH-65: its end is optional — «Постійно»
// = no end date) and never writes. The weekly template editor stores it as a
// draft and its Save sends days + range in one `POST/PUT .../weekly-schedules`
// (override replace SCH-52, view refresh SCH-56 and range rejections SCH-54 all
// happen there).
//
// DATE MATH mirrors the backend `ScheduleDateMath` (Phase 15.3) via the Dart
// [ScheduleDateMath] util: clamped preset ranges, a `today + 2 years` cap, and
// leap-year Feb-29 clamping — so the client never sends a range the backend
// would reject for being too far out.
//
// Ported from the approved preview app at
// `docs/signup-designs/MasterSchedule/lib/screens/weekly_template_editor.dart`
// (`_ActivePeriodSheet` + `_PresetChip`), adapted to Riverpod + the project's
// tokens.

import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart' show kyivDaysBetween;
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:beautica_mobile/shared/widgets/salon_notice_card.dart';

import '../application/own_schedule_scope.dart';
import '../domain/schedule_date_math.dart';
import '../domain/schedule_model.dart' show formatDay;
import '../domain/schedule_scope.dart';
import '../domain/staged_schedule_window.dart';
import '../domain/weekly_schedule.dart';
import 'schedule_capability.dart';

/// Opens the «Період дії графіка» sheet. Nothing is persisted here: the chosen
/// window is returned as a [StagedScheduleWindow] for the editor to stage as a local
/// draft (its Save button is the single commit point); resolves to `null` when
/// dismissed without choosing.
///
/// [baseSchedule] only seeds the current window (and the past-start clamp).
/// [today] is the injectable wall-clock anchor for the presets / cap.
Future<Object?> showApplyScheduleSheet(
  BuildContext context, {
  required WeeklySchedule baseSchedule,
  required DateTime today,
  ScheduleScope? scope,
}) {
  return showModalBottomSheetOnce<Object?>(
    context: context,
    isScrollControlled: true,
    backgroundColor: BrandColors.base,
    barrierColor: BrandColors.text.withValues(alpha: 0.35),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(VelvetRadii.card),
      ),
    ),
    builder: (BuildContext sheetContext) => ApplyScheduleSheet(
      baseSchedule: baseSchedule,
      today: today,
      scope: scope,
    ),
  );
}

/// The «Період дії графіка» bottom-sheet body.
class ApplyScheduleSheet extends ConsumerStatefulWidget {
  const ApplyScheduleSheet({
    super.key,
    required this.baseSchedule,
    required this.today,
    this.scope,
  });

  /// The active template whose validity window is being set; `days` preserved.
  final WeeklySchedule baseSchedule;

  /// Injectable "now" (date-only) anchoring the presets and far-future cap.
  final DateTime today;

  /// Additive (Phase 312) — `null` (every pre-existing call site) resolves
  /// through `ownScheduleScopeProvider`, unchanged from before this
  /// parameter existed. A non-null [ScheduleScope.salonMaster] points every
  /// provider this sheet reads/writes at a chosen salon master instead of
  /// "me".
  final ScheduleScope? scope;

  @override
  ConsumerState<ApplyScheduleSheet> createState() => _ApplyScheduleSheetState();
}

class _ApplyScheduleSheetState extends ConsumerState<ApplyScheduleSheet> {
  static const _tag = 'feature.schedule.apply';

  late final ScheduleDateMath _math = ScheduleDateMath(today: widget.today);

  /// The currently-chosen window (preset, custom or «Постійно»), or null until
  /// picked. `end == null` = open-ended.
  StagedScheduleWindow? _range;

  @override
  void initState() {
    super.initState();
    _range = _seedRangeFromSchedule();
  }

  /// Seed the sheet from the template's existing window so re-opening shows it
  /// pre-selected. A null `validTo` (open-ended template, and first create)
  /// seeds «Постійно» (D5): no far-future-cap clamp, so staging it again never
  /// invents an end date.
  StagedScheduleWindow? _seedRangeFromSchedule() {
    final WeeklySchedule s = widget.baseSchedule;
    final DateTime from = _dateOnly(s.validFrom);
    // A past `validFrom` (legacy window) is clamped to today so the picker —
    // whose first selectable day is today — can render it.
    final DateTime start = from.isBefore(_math.today) ? _math.today : from;
    final DateTime? validTo = s.validTo;
    if (validTo == null) return StagedScheduleWindow(start: start);
    final DateTime end = _dateOnly(validTo);
    if (end.isBefore(start)) return null;
    return StagedScheduleWindow(start: start, end: end);
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The staged end, or null when nothing is staged or it is open-ended.
  DateTime? get _end => _range?.end;

  int? get _dayCount {
    final StagedScheduleWindow? r = _range;
    final DateTime? end = r?.end;
    if (r == null || end == null) return null;
    return kyivDaysBetween(r.start, end) + 1;
  }

  bool get _hasRange => _range != null;

  bool get _isOpenEnded => _range?.isOpenEnded ?? false;

  // ── Preset ranges (mirror backend ScheduleDateMath) ──────────────────────
  DateTimeRange get _thisMonth {
    final ScheduleRangeDates r = _math.wholeCurrentMonth();
    return DateTimeRange(start: r.start, end: r.end);
  }

  DateTimeRange get _nextThreeMonths {
    final ScheduleRangeDates r = _math.nextNMonths(3);
    return DateTimeRange(start: r.start, end: _math.clampToCap(r.end));
  }

  DateTimeRange get _wholeYear {
    final ScheduleRangeDates r = _math.wholeYear();
    return DateTimeRange(start: r.start, end: r.end);
  }

  bool _sameRange(DateTimeRange a, StagedScheduleWindow? b) =>
      b != null &&
      b.end != null &&
      _sameDay(a.start, b.start) &&
      _sameDay(a.end, b.end!);

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  void _applyPreset(DateTimeRange range) {
    setState(() {
      _range = StagedScheduleWindow(start: range.start, end: range.end);
    });
  }

  /// «Постійно» (SCH-65): keeps the start already shown, else today; no end.
  void _applyOpenEnded() {
    setState(() {
      _range = StagedScheduleWindow(start: _range?.start ?? _math.today);
    });
  }

  Future<void> _pickRange() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DateTimeRange? picked = await showPeriodRangePicker(
      context,
      firstMonth: DateTime(widget.today.year, widget.today.month),
      firstSelectableDay: _math.today,
      // An open-ended stage has no range to show → the picker opens empty.
      initialRange: _range?.end == null
          ? null
          : DateTimeRange(start: _range!.start, end: _range!.end!),
      // NOT `() => widget.today`: `widget.today` is a Kyiv date TOKEN (host-
      // local midnight — see `kyiv_day.dart`'s file header), while
      // `PeriodRangePicker.clock` feeds `kyivDayOf` internally, which expects
      // a raw INSTANT. Re-deriving a Kyiv day from an already-Kyiv-derived
      // date token is exactly the illegal reuse that file's header warns
      // about — it happens to round-trip correctly only when the device's own
      // zone is Kyiv's (true on the dev VM, false under `TZ=UTC` and for any
      // real user outside Kyiv). `clockProvider` already returns the raw
      // `DateTime Function()` instant source the picker needs, unwrapped.
      clock: ref.read(clockProvider),
      strings: PeriodRangePickerStrings(
        title: l10n.rangePickerTitle,
        emptyHint: l10n.rangePickerEmptyHint,
        saveLabel: l10n.step3CtaSave,
        backSemantic: l10n.registerBackStep,
        weekdayShort: <String>[
          l10n.weekdayShortMon,
          l10n.weekdayShortTue,
          l10n.weekdayShortWed,
          l10n.weekdayShortThu,
          l10n.weekdayShortFri,
          l10n.weekdayShortSat,
          l10n.weekdayShortSun,
        ],
        monthNames: monthNamesNominative,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      // Clamp the custom end to the far-future cap so an over-long selection
      // never reaches the backend as a guaranteed 400.
      _range = StagedScheduleWindow(
        start: _dateOnly(picked.start),
        end: _math.clampToCap(picked.end),
      );
    });
  }

  /// Returns the chosen window to the editor as a [StagedScheduleWindow]; it
  /// never writes (M585 rev. 2).
  Future<void> _apply() async {
    // Phase 311 D2 — belt-and-braces: the control that reaches this handler
    // is already hidden for a non-editable viewer (see `build`), but refuse
    // the write here too — covers both the first-create draft-stage branch
    // below and the `notifier.save` branch further down.
    final ScheduleScope scope =
        widget.scope ?? ref.read(ownScheduleScopeProvider);
    if (!ref.read(scheduleEditableProvider(scope))) {
      log('apply: blocked — viewer is read-only', name: _tag);
      return;
    }
    final StagedScheduleWindow? range = _range;
    if (range == null) return;

    // M585 rev. 2 (SCH-57): «Застосувати» only STAGES the window for every
    // template — the editor's Save is the single commit point.
    if (kDebugMode) {
      log(
        'apply: stage window ${range.start} → ${range.end ?? 'open'} '
        '(no persist)',
        name: _tag,
        level: 800,
      );
    }
    final DateTime? end = range.end;
    context.pop<StagedScheduleWindow>(
      StagedScheduleWindow(
        start: _dateOnly(range.start),
        end: end == null ? null : _dateOnly(end),
      ),
    );
  }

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
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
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
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: BrandColors.faint,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: VelvetSpacing.md),
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.date_range_rounded,
                    size: 20,
                    color: BrandColors.accentDeep,
                  ),
                  const SizedBox(width: VelvetSpacing.sm),
                  Expanded(
                    child: Text(
                      l10n.applyScheduleTitle,
                      style: VelvetText.subheading(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: VelvetSpacing.sm),
              Text(l10n.applyScheduleBody, style: VelvetText.body13),
              const SizedBox(height: VelvetSpacing.md + 2),

              if (!editable)
                // D1 — normal chrome (grabber, title row) stays above; the
                // presets, manual range well and apply action below are
                // omitted entirely for a non-editable viewer rather than
                // rendered disabled.
                SalonNoticeCard(
                  key: const Key('apply-schedule-read-only-notice'),
                  icon: Icons.lock_outline,
                  title: l10n.scheduleViewOnly,
                  body: l10n.scheduleReadOnlyEditorBody,
                )
              else ...<Widget>[
                // ── Quick-pick presets ─────────────────────────────────────────
                Text(l10n.applyScheduleQuickPick, style: VelvetText.label()),
                const SizedBox(height: VelvetSpacing.sm),
                Wrap(
                  spacing: VelvetSpacing.sm,
                  runSpacing: VelvetSpacing.sm,
                  children: <Widget>[
                    _PresetChip(
                      key: const Key('preset-this-month'),
                      label: l10n.applySchedulePresetThisMonth,
                      selected: _sameRange(_thisMonth, _range),
                      onTap: () => _applyPreset(_thisMonth),
                    ),
                    _PresetChip(
                      key: const Key('preset-next-3-months'),
                      label: l10n.applySchedulePresetNextThreeMonths,
                      selected: _sameRange(_nextThreeMonths, _range),
                      onTap: () => _applyPreset(_nextThreeMonths),
                    ),
                    _PresetChip(
                      key: const Key('preset-whole-year'),
                      label: l10n.applySchedulePresetWholeYear,
                      selected: _sameRange(_wholeYear, _range),
                      onTap: () => _applyPreset(_wholeYear),
                    ),
                    _PresetChip(
                      key: const Key('preset-open-ended'),
                      label: l10n.applySchedulePresetOpenEnded,
                      selected: _isOpenEnded,
                      onTap: _applyOpenEnded,
                    ),
                  ],
                ),
                const SizedBox(height: VelvetSpacing.lg),

                // ── Manual range well ──────────────────────────────────────────
                Text(l10n.applySchedulePeriodLabel, style: VelvetText.label()),
                const SizedBox(height: VelvetSpacing.sm),
                GestureDetector(
                  key: const Key('apply-schedule-date-well'),
                  onTap: _pickRange,
                  child: NeumorphicInset(
                    child: SizedBox(
                      height: VelvetSizes.field,
                      child: Row(
                        children: <Widget>[
                          const SizedBox(width: VelvetSpacing.md),
                          const Icon(
                            Icons.event_rounded,
                            size: 20,
                            color: BrandColors.muted,
                          ),
                          const SizedBox(width: VelvetSpacing.sm),
                          Expanded(
                            child: Text(
                              _isOpenEnded
                                  ? l10n.applySchedulePeriodOpenEnded(
                                      formatDay(_range!.start),
                                    )
                                  : _hasRange
                                  ? '${formatDay(_range!.start)} — '
                                        '${formatDay(_range!.end!)}'
                                  : l10n.applyScheduleRangePlaceholder,
                              style: _hasRange
                                  ? VelvetText.input()
                                  : VelvetText.input().copyWith(
                                      color: BrandColors.placeholder,
                                    ),
                            ),
                          ),
                          const SizedBox(width: VelvetSpacing.sm),
                          const Icon(
                            Icons.chevron_right_rounded,
                            size: 22,
                            color: BrandColors.muted,
                          ),
                          const SizedBox(width: VelvetSpacing.sm),
                        ],
                      ),
                    ),
                  ),
                ),

                // ── Live day-count readout ─────────────────────────────────────
                if (_dayCount != null) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.md),
                  Center(
                    child: NeumorphicCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: VelvetSpacing.md,
                        vertical: VelvetSpacing.sm,
                      ),
                      shadows: VelvetShadows.extrudedSmall,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.event_available_rounded,
                            size: 18,
                            color: BrandColors.accent,
                          ),
                          const SizedBox(width: VelvetSpacing.sm),
                          Text(
                            l10n.applyScheduleDayCount(_dayCount!),
                            style: VelvetText.bodyStrong13,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // ── End-date warning (SCH-65) — informational, not an error ──
                if (_end != null) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.md),
                  Text(
                    key: const Key('apply-schedule-end-warning'),
                    l10n.applyScheduleEndWarning(
                      DateFormat('dd.MM.yyyy').format(_end!),
                    ),
                    style: VelvetText.label().copyWith(
                      color: BrandColors.textSecondary,
                    ),
                  ),
                ],

                const SizedBox(height: VelvetSpacing.lg),
                // dim-gated: test/features/schedule/presentation/apply_schedule_sheet_test.dart
                Opacity(
                  opacity: _hasRange ? 1 : 0.55,
                  child: IgnorePointer(
                    ignoring: !_hasRange,
                    child: NeumorphicButton(
                      key: const Key('btn-apply-schedule'),
                      label: l10n.applyScheduleCta,
                      icon: Icons.check_rounded,
                      onPressed: null,
                      onPressedAsync: _apply,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A neumorphic quick-pick chip for the period presets. Extruded when idle,
/// camel-tinted inset when [selected].
class _PresetChip extends StatelessWidget {
  const _PresetChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(
            horizontal: VelvetSpacing.md,
            vertical: VelvetSpacing.sm + 2,
          ),
          decoration: BoxDecoration(
            color: selected
                ? BrandColors.accent.withValues(alpha: 0.28)
                : BrandColors.base,
            borderRadius: BorderRadius.circular(VelvetRadii.field),
            border: Border.all(
              color: selected
                  ? BrandColors.accent
                  : BrandColors.faint.withValues(alpha: 0.5),
              width: selected ? 1.4 : 1,
            ),
            boxShadow: selected ? null : VelvetShadows.extrudedSmall,
          ),
          child: Text(
            label,
            style: VelvetText.label().copyWith(
              color: selected ? BrandColors.accentDeep : BrandColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}
