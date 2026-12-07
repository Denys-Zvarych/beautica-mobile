// Phase 612 — the master calendar-note sheet: create, edit, delete, or view
// read-only (SALON_MASTER).
//
// Composed only of shipped VelvetTouch pieces: `VelvetSheetChrome`,
// `NeumorphicTextField`, `showPeriodRangePicker` (date span), `TimeWell` +
// `showVelvetTimePicker` (from / to times), `NeumorphicButton`, and
// `ConfirmDialogShell` (delete confirm + the 409 booking-conflict info).
//
// Local Kyiv date + time is sent as instants (`kyivInstant`). The client-side
// checks mirror SCH-72 (`validateTimeBlockForm`); the server stays the judge.
// A 409 lists the conflicting bookings and saves / cancels nothing (SCH-73).
//
// The description is user text: never logged, never in an error message.

import 'dart:async';
import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/overlay_navigation.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/schedule/presentation/widgets/interval_editor.dart'
    show TimeWell;
import 'package:beautica_mobile/features/schedule/presentation/widgets/velvet_time_picker.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/uk_calendar.dart';
import 'package:beautica_mobile/shared/time/kyiv_day.dart';
import 'package:beautica_mobile/shared/time/time_zones.dart';
import 'package:beautica_mobile/shared/widgets/confirm_dialog_shell.dart';
import 'package:beautica_mobile/shared/widgets/destructive_action.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:beautica_mobile/shared/widgets/velvet_sheet.dart';

import '../../application/time_blocks_week_notifier.dart';
import '../../domain/time_block.dart';

const String _tag = 'feature.booking.time_block_sheet';

/// Minute step of the from / to wheel.
const int _kMinuteStep = 5;

/// 23:55 — the latest minute on the wheel's grid, so the latest same-day end.
const int _kLastEndMinute = 24 * 60 - _kMinuteStep;

/// Opens the note sheet. [existing] null = create. [readOnly] = view only
/// (no save, no delete). Resolves `true` when a note was saved or deleted.
Future<bool?> showTimeBlockSheet(
  BuildContext context, {
  required String masterId,
  TimeBlock? existing,
  bool readOnly = false,
  DateTime? initialDay,
  int? initialMinute,
}) {
  return showVelvetSheet<bool>(
    context,
    isScrollControlled: true,
    builder: (BuildContext _) => TimeBlockSheet(
      masterId: masterId,
      existing: existing,
      readOnly: readOnly,
      initialDay: initialDay,
      initialMinute: initialMinute,
    ),
  );
}

class TimeBlockSheet extends ConsumerStatefulWidget {
  const TimeBlockSheet({
    super.key,
    required this.masterId,
    this.existing,
    this.readOnly = false,
    this.initialDay,
    this.initialMinute,
  });

  final String masterId;
  final TimeBlock? existing;
  final bool readOnly;

  /// Create-mode prefill from a tapped empty grid slot (SCH-74): the Kyiv day
  /// and the start minute of day. Both null = «next half hour today».
  final DateTime? initialDay;
  final int? initialMinute;

  static const Key descriptionKey = Key('time-block-description');
  static const Key hintKey = Key('time-block-hint');
  static const Key datesKey = Key('time-block-dates');
  static const Key startKey = Key('time-block-start');
  static const Key endKey = Key('time-block-end');
  static const Key errorKey = Key('time-block-error');
  static const Key saveKey = Key('time-block-save');
  static const Key deleteKey = Key('time-block-delete');
  static const Key deleteConfirmKey = Key('time-block-delete-confirm');
  static const Key deleteDialogKey = Key('time-block-delete-dialog');
  static const Key deleteKeepKey = Key('time-block-delete-keep');
  static const Key conflictDialogKey = Key('time-block-conflict-dialog');
  static const Key conflictDismissKey = Key('time-block-conflict-dismiss');

  @override
  ConsumerState<TimeBlockSheet> createState() => _TimeBlockSheetState();
}

class _TimeBlockSheetState extends ConsumerState<TimeBlockSheet> {
  late final TextEditingController _description;
  late DateTime _startDay;
  late DateTime _endDay;
  late TimeOfDay _start;
  late TimeOfDay _end;
  TimeBlockFormError? _formError;
  String? _failureText;

  bool get _editable => !widget.readOnly;

  @override
  void initState() {
    super.initState();
    final TimeBlock? e = widget.existing;
    if (e != null) {
      final DateTime s = toBeauticaTime(e.startsAt);
      final DateTime en = toBeauticaTime(e.endsAt);
      _description = TextEditingController(text: e.description);
      _startDay = kyivDayOf(e.startsAt);
      _endDay = kyivDayOf(e.endsAt);
      _start = TimeOfDay(hour: s.hour, minute: s.minute);
      _end = TimeOfDay(hour: en.hour, minute: en.minute);
    } else {
      _description = TextEditingController();
      final DateTime now = ref.read(clockProvider)();
      final DateTime local = toBeauticaTime(now);
      final DateTime? tappedDay = widget.initialDay;
      final int? tappedMinute = widget.initialMinute;
      final int startMin;
      final int endMin;
      if (tappedDay != null && tappedMinute != null) {
        // Tapped slot (SCH-74): start snapped DOWN to the wheel step, end =
        // start + 1 h, both on the grid, same day, end > start always.
        startMin = (tappedMinute ~/ _kMinuteStep * _kMinuteStep).clamp(
          0,
          _kLastEndMinute - _kMinuteStep,
        );
        endMin = (startMin + 60).clamp(0, _kLastEndMinute);
        _startDay = tappedDay;
      } else {
        // Next half hour, kept inside the day so «+1 год» never wraps.
        startMin = (((local.hour * 60 + local.minute) ~/ 30 + 1) * 30).clamp(
          0,
          22 * 60,
        );
        endMin = startMin + 60;
        _startDay = kyivDayOf(now);
      }
      _endDay = _startDay;
      _start = TimeOfDay(hour: startMin ~/ 60, minute: startMin % 60);
      _end = TimeOfDay(hour: endMin ~/ 60, minute: endMin % 60);
    }
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  DateTime get _startsAt => kyivInstant(_startDay, _start.hour, _start.minute);
  DateTime get _endsAt => kyivInstant(_endDay, _end.hour, _end.minute);

  String _date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.'
      '${d.month.toString().padLeft(2, '0')}.${d.year}';

  Future<void> _pickDates() async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DateTime Function() clock = ref.read(clockProvider);
    final DateTime today = kyivToday(clock);
    final DateTime first = _startDay.isBefore(today) ? _startDay : today;
    final DateTimeRange? picked = await showPeriodRangePicker(
      context,
      firstMonth: DateTime(first.year, first.month),
      firstSelectableDay: first,
      lastSelectableDay: kyivAddDays(today, kTimeBlockMaxDaysAhead),
      monthCount: 26,
      initialRange: DateTimeRange(start: _startDay, end: _endDay),
      // One picked day + «Зберегти» = a one-day note.
      allowSingleDay: true,
      // The raw INSTANT source — the picker derives its Kyiv day itself.
      clock: clock,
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
      _startDay = DateTime(
        picked.start.year,
        picked.start.month,
        picked.start.day,
      );
      _endDay = DateTime(picked.end.year, picked.end.month, picked.end.day);
      _formError = null;
    });
  }

  Future<void> _pickTime({required bool start}) async {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final TimeOfDay? picked = await showVelvetTimePicker(
      context,
      start ? _start : _end,
      title: start ? l10n.timeBlockStartTitle : l10n.timeBlockEndTitle,
      confirmLabel: l10n.timePickerConfirm,
      hoursSemanticLabel: l10n.timePickerHoursSemantic,
      minutesSemanticLabel: l10n.timePickerMinutesSemantic,
      minuteStep: _kMinuteStep,
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
      } else {
        _end = picked;
      }
      _formError = null;
    });
  }

  String _errorText(AppLocalizations l10n, TimeBlockFormError e) => switch (e) {
    TimeBlockFormError.descriptionRequired =>
      l10n.timeBlockErrDescriptionRequired,
    TimeBlockFormError.descriptionTooLong =>
      l10n.timeBlockErrDescriptionTooLong,
    TimeBlockFormError.descriptionInvalid =>
      l10n.timeBlockErrDescriptionInvalid,
    TimeBlockFormError.endNotAfterStart => l10n.timeBlockErrEndNotAfterStart,
    TimeBlockFormError.endInPast => l10n.timeBlockErrEndInPast,
    TimeBlockFormError.endTooFar => l10n.timeBlockErrEndTooFar,
  };

  Future<void> _save() async {
    if (!_editable) return;
    final TimeBlockFormError? error = validateTimeBlockForm(
      description: _description.text,
      startsAt: _startsAt,
      endsAt: _endsAt,
      now: ref.read(clockProvider)(),
    );
    if (error != null) {
      setState(() {
        _formError = error;
        _failureText = null;
      });
      return;
    }
    setState(() {
      _formError = null;
      _failureText = null;
    });
    try {
      await ref
          .read(timeBlockWriterProvider.notifier)
          .save(
            masterId: widget.masterId,
            id: widget.existing?.id,
            startsAt: _startsAt,
            endsAt: _endsAt,
            description: _description.text.trim(),
          );
      if (!mounted) return;
      dismissOverlay(context, true);
    } on TimeBlockConflictException catch (e) {
      if (!mounted) return;
      // Not awaited: the save button's busy spinner must not run behind the
      // dialog until it is dismissed.
      unawaited(_showConflicts(e.conflicts));
    } on Failure catch (f) {
      log('save failed: ${f.runtimeType}', name: _tag, level: 900);
      if (!mounted) return;
      // The sheet stays open with everything the user typed.
      setState(() => _applyFailure(f));
    } catch (e) {
      _onUnexpected('save', e);
    }
  }

  /// Any non-[Failure] error: logged by type only (the text could carry the
  /// user's description), shown as a generic inline message, sheet stays open.
  void _onUnexpected(String op, Object e) {
    log('$op failed unexpectedly: ${e.runtimeType}', name: _tag, level: 1000);
    if (!mounted) return;
    setState(() {
      _formError = null;
      _failureText = AppLocalizations.of(context).errUnknown;
    });
  }

  /// Maps a server failure onto the sheet: field errors onto their fields,
  /// SCH-D19's 409 limit / 429 onto an inline message. Server text is never
  /// shown (untrusted) — only the stable codes.
  void _applyFailure(Failure f) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    _formError = null;
    _failureText = switch (f) {
      ValidationFailure(:final Map<String, String> fieldErrors)
          when fieldErrors.containsKey('description') =>
        l10n.timeBlockErrDescriptionInvalid,
      ValidationFailure(:final Map<String, String> fieldErrors)
          when fieldErrors.containsKey('startsAt') =>
        l10n.timeBlockErrStartTooEarly,
      ValidationFailure() => l10n.errValidation,
      ServerFailure(errorCode: 'TIME_BLOCK_LIMIT_REACHED') =>
        l10n.timeBlockLimitReached,
      ServerFailure(statusCode: 429) => l10n.timeBlockTooManyRequests,
      _ => f.userMessage(context),
    };
  }

  Future<void> _confirmDelete() async {
    final TimeBlock? existing = widget.existing;
    if (!_editable || existing == null) return;
    final bool? sure = await showDialogOnce<bool>(
      context: context,
      builder: (BuildContext dialogContext) {
        final AppLocalizations l10n = AppLocalizations.of(dialogContext);
        return ConfirmDialogShell(
          dialogKey: TimeBlockSheet.deleteDialogKey,
          badge: const ConfirmDialogBadge(
            icon: Icons.delete_outline_rounded,
            tint: BrandColors.error,
            alpha: 0.12,
          ),
          title: l10n.timeBlockDeleteTitle,
          message: l10n.timeBlockDeleteMessage,
          action: SizedBox(
            key: TimeBlockSheet.deleteConfirmKey,
            child: DestructiveButton(
              label: l10n.timeBlockDelete,
              icon: Icons.delete_outline_rounded,
              onPressed: () => dismissOverlay(dialogContext, true),
            ),
          ),
          dismissKey: TimeBlockSheet.deleteKeepKey,
          dismissLabel: l10n.timeBlockDeleteKeep,
        );
      },
    );
    if (sure != true || !mounted) return;
    try {
      await ref
          .read(timeBlockWriterProvider.notifier)
          .delete(masterId: widget.masterId, id: existing.id);
      if (!mounted) return;
      dismissOverlay(context, true);
    } on Failure catch (f) {
      log('delete failed: ${f.runtimeType}', name: _tag, level: 900);
      if (!mounted) return;
      setState(() => _applyFailure(f));
    } catch (e) {
      _onUnexpected('delete', e);
    }
  }

  String _hhmm(DateTime instant) {
    final DateTime l = toBeauticaTime(instant);
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _showConflicts(List<TimeBlockConflict> conflicts) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String lines = conflicts
        .map((TimeBlockConflict c) {
          final DateTime day = toBeauticaTime(c.startsAt);
          final String when =
              '${day.day.toString().padLeft(2, '0')}.'
              '${day.month.toString().padLeft(2, '0')} '
              '${_hhmm(c.startsAt)}–${_hhmm(c.endsAt)}';
          final String who = <String?>[
            c.serviceName,
            c.clientDisplayName,
          ].whereType<String>().where((String s) => s.isNotEmpty).join(', ');
          return who.isEmpty ? when : l10n.timeBlockConflictLine(when, who);
        })
        .join('\n');
    return showDialogOnce<void>(
      context: context,
      builder: (BuildContext dialogContext) => ConfirmDialogShell(
        dialogKey: TimeBlockSheet.conflictDialogKey,
        badge: const ConfirmDialogBadge(
          icon: Icons.event_busy_rounded,
          tint: BrandColors.accentDeep,
          alpha: 0.14,
        ),
        title: l10n.timeBlockConflictTitle,
        message: '${l10n.timeBlockConflictMessage}\n$lines',
        action: const SizedBox.shrink(),
        dismissKey: TimeBlockSheet.conflictDismissKey,
        dismissLabel: l10n.timeBlockConflictDismiss,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? error = _formError == null
        ? _failureText
        : _errorText(l10n, _formError!);
    final bool sameDay = _startDay == _endDay;
    final UserRole? role = ref.watch(
      authProvider.select(authUserRoleSettledOrNull),
    );
    final bool forStaffView =
        role == UserRole.salonOwner || role == UserRole.salonAdmin;
    return Padding(
      // Rides above the keyboard (showVelvetSheet isScrollControlled: true).
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: VelvetSheetChrome(
          title: widget.existing == null
              ? l10n.timeBlockSheetTitleNew
              : l10n.timeBlockSheetTitleEdit,
          dismissOnOverscroll: true,
          children: <Widget>[
            Text(
              forStaffView ? l10n.timeBlockHintStaff : l10n.timeBlockHintOwn,
              key: TimeBlockSheet.hintKey,
              style: VelvetText.discCaptionMuted,
            ),
            NeumorphicTextField(
              key: TimeBlockSheet.descriptionKey,
              label: l10n.timeBlockDescriptionLabel,
              hintText: l10n.timeBlockDescriptionHint,
              controller: _description,
              maxLength: kTimeBlockMaxDescription,
              enabled: _editable,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_formError != null) setState(() => _formError = null);
              },
            ),
            _Labelled(
              label: l10n.timeBlockDatesLabel,
              child: GestureDetector(
                key: TimeBlockSheet.datesKey,
                onTap: _editable ? _pickDates : null,
                child: NeumorphicInset(
                  child: SizedBox(
                    height: VelvetSizes.field,
                    child: Center(
                      child: Text(
                        sameDay
                            ? _date(_startDay)
                            : '${_date(_startDay)} – ${_date(_endDay)}',
                        style: VelvetText.schedIntervalTime,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Row(
              children: <Widget>[
                Expanded(
                  child: _Labelled(
                    label: l10n.timeBlockStartLabel,
                    child: TimeWell(
                      key: TimeBlockSheet.startKey,
                      time: _start,
                      accent: true,
                      semanticLabel: l10n.timeBlockStartTitle,
                      onTap: _editable ? () => _pickTime(start: true) : () {},
                    ),
                  ),
                ),
                const SizedBox(width: VelvetSpacing.sm),
                Expanded(
                  child: _Labelled(
                    label: l10n.timeBlockEndLabel,
                    child: TimeWell(
                      key: TimeBlockSheet.endKey,
                      time: _end,
                      accent: true,
                      semanticLabel: l10n.timeBlockEndTitle,
                      onTap: _editable ? () => _pickTime(start: false) : () {},
                    ),
                  ),
                ),
              ],
            ),
            if (error != null)
              Text(
                error,
                key: TimeBlockSheet.errorKey,
                style: VelvetText.feedbackError12,
              ),
            if (_editable)
              SizedBox(
                key: TimeBlockSheet.saveKey,
                child: NeumorphicButton(
                  label: l10n.step3CtaSave,
                  onPressed: null,
                  onPressedAsync: _save,
                ),
              ),
            if (_editable && widget.existing != null)
              QuietAction(
                key: TimeBlockSheet.deleteKey,
                label: l10n.timeBlockDelete,
                onPressed: _confirmDelete,
              ),
          ],
        ),
      ),
    );
  }
}

/// A small label above a well.
class _Labelled extends StatelessWidget {
  const _Labelled({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.only(left: 6, bottom: VelvetSpacing.xs),
        child: Text(label, style: VelvetText.label()),
      ),
      child,
    ],
  );
}
