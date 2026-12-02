// Phase M586 — the ONE mapping from a rejected schedule save to its localized
// copy. Shared by the range sheet (`apply_schedule_sheet.dart`) and the weekly
// template editor Save (`weekly_template_editor_screen.dart`) so the two can
// never drift. Keyed on the backend's `data.code` (B582 / SCH-54): a 400 shows
// the overlap copy ONLY for `SCHEDULE_WINDOW_OVERLAP`.
import 'package:flutter/widgets.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

/// Localized message for a failed weekly-schedule save. A [ValidationFailure]
/// is mapped by its [ValidationFailure.code]; an unknown or missing code falls
/// back to `errUnknown`. Any other [Failure] uses its own `userMessage`.
String scheduleSaveErrorMessage(Object? error, BuildContext context) {
  final AppLocalizations l10n = AppLocalizations.of(context);
  if (error is ValidationFailure) {
    return switch (error.code) {
      'SCHEDULE_WINDOW_OVERLAP' => l10n.applyScheduleOverlapError,
      'SCHEDULE_RANGE_START_PAST' => l10n.scheduleRangeStartPastError,
      'SCHEDULE_RANGE_END_TOO_FAR' => l10n.scheduleRangeEndTooFarError,
      'SCHEDULE_RANGE_INVERTED' => l10n.scheduleRangeInvertedError,
      'SCHEDULE_DAY_INVALID' => l10n.scheduleDayInvalidError,
      _ => l10n.errUnknown,
    };
  }
  if (error is Failure) return error.userMessage(context);
  return l10n.errUnknown;
}
