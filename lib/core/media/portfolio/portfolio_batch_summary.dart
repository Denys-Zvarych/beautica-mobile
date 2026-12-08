// Phase 617 (D4) — what a gallery batch says when it ends: the outcome type
// ([PortfolioBatchResult], moved here from the edit controller so the progress
// notifier can use it without an import cycle; the controller re-exports it)
// and the pure priority table [summarize] that turns it into ONE message +
// `VelvetSnackVariant`. The pill (`photo_upload_pill.dart`) shows it; the old
// per-batch snack is gone. Priority is the former `_showBatch` order:
// 403 → failed → 409 → truncated → 1 → n.

import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart'
    show VelvetSnackVariant;

/// Phase 613 — the outcome of one `PortfolioEditController.addFromGallery`
/// batch.
final class PortfolioBatchResult {
  const PortfolioBatchResult({
    this.added = 0,
    this.failed = 0,
    this.total = 0,
    this.truncated = false,
    this.stop,
  });

  /// Photos uploaded and now part of the stored list.
  final int added;

  /// Upload failures plus photos skipped by a failed compress.
  final int failed;

  /// The picked count after truncation to the free slots.
  final int total;

  /// More photos were picked than free slots (MED-34).
  final bool truncated;

  /// Why the queue stopped early: [PortfolioLimitReachedFailure] (409),
  /// [UploadForbiddenFailure] (403), or a pick failure. `null` = ran through.
  final UploadFailure? stop;
}

/// The end-of-batch message: its register and its text. [added] / [failed] /
/// [total] are kept so several owners' batches can be summed into one pill
/// (MED-E13).
final class PortfolioBatchSummary {
  const PortfolioBatchSummary({
    required this.variant,
    required this.text,
    this.added = 0,
    this.failed = 0,
    this.total = 0,
    this.priority = 0,
  });

  final VelvetSnackVariant variant;
  final String Function(AppLocalizations l10n) text;
  final int added;
  final int failed;
  final int total;

  /// Rank in the priority table (403 > failed > 409 > truncated > success),
  /// so a merged pill (MED-E13) shows the worst outcome's own text.
  final int priority;
}

/// The priority table (403, failed, 409, truncated, 1, n). `null` = nothing to
/// say (nothing was added and nothing failed).
PortfolioBatchSummary? summarize(PortfolioBatchResult r) {
  final UploadFailure? stop = r.stop;
  final VelvetSnackVariant variant;
  final String Function(AppLocalizations) text;
  final int priority;
  if (stop is UploadForbiddenFailure) {
    priority = 5;
    variant = VelvetSnackVariant.error;
    text = stop.message;
  } else if (r.failed > 0) {
    priority = 4;
    variant = VelvetSnackVariant.error;
    text = (AppLocalizations l) =>
        l.portfolioPhotosAddFailed(r.failed, r.total);
  } else if (stop is PortfolioLimitReachedFailure) {
    priority = 3;
    // MED-39: a server 409 is an error.
    variant = VelvetSnackVariant.error;
    text = stop.message;
  } else if (r.truncated) {
    priority = 2;
    // MED-34: picked more than free slots — a warning.
    variant = VelvetSnackVariant.warning;
    text = const PortfolioLimitReachedFailure().message;
  } else if (r.added == 1) {
    priority = 0;
    variant = VelvetSnackVariant.success;
    text = (AppLocalizations l) => l.portfolioPhotoAdded;
  } else if (r.added > 1) {
    priority = 0;
    variant = VelvetSnackVariant.success;
    text = (AppLocalizations l) => l.portfolioPhotosAdded(r.added);
  } else {
    return null;
  }
  return PortfolioBatchSummary(
    variant: variant,
    text: text,
    added: r.added,
    failed: r.failed,
    total: r.total,
    priority: priority,
  );
}
