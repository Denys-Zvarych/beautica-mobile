// Phase 617 (D4) — `summarize()` is the former `_showBatch` priority table,
// unchanged: 403 → failed → 409 → truncated → 1 → n → nothing.

import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_actions.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/l10n/app_localizations_uk.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter_test/flutter_test.dart';

final AppLocalizations _l10n = AppLocalizationsUk();

void _expects(PortfolioBatchResult r, VelvetSnackVariant variant, String text) {
  final PortfolioBatchSummary? s = summarize(r);
  expect(s, isNotNull);
  expect(s!.variant, variant);
  expect(s.text(_l10n), text);
}

void main() {
  test('403 wins over everything (even failed photos)', () {
    _expects(
      const PortfolioBatchResult(
        failed: 2,
        total: 3,
        truncated: true,
        stop: UploadForbiddenFailure(),
      ),
      VelvetSnackVariant.error,
      const UploadForbiddenFailure().message(_l10n),
    );
  });

  test('failed > 0 beats a 409 stop and truncation', () {
    _expects(
      const PortfolioBatchResult(
        added: 1,
        failed: 1,
        total: 3,
        truncated: true,
        stop: PortfolioLimitReachedFailure(),
      ),
      VelvetSnackVariant.error,
      _l10n.portfolioPhotosAddFailed(1, 3),
    );
  });

  test('a 409 stop (no failures) is an error', () {
    _expects(
      const PortfolioBatchResult(
        added: 1,
        total: 3,
        stop: PortfolioLimitReachedFailure(),
      ),
      VelvetSnackVariant.error,
      const PortfolioLimitReachedFailure().message(_l10n),
    );
  });

  test('truncated is a warning', () {
    _expects(
      const PortfolioBatchResult(added: 1, total: 1, truncated: true),
      VelvetSnackVariant.warning,
      const PortfolioLimitReachedFailure().message(_l10n),
    );
  });

  test('1 added → «Фото додано»; n added → «Додано фото: n»', () {
    _expects(
      const PortfolioBatchResult(added: 1, total: 1),
      VelvetSnackVariant.success,
      _l10n.portfolioPhotoAdded,
    );
    _expects(
      const PortfolioBatchResult(added: 18, total: 18),
      VelvetSnackVariant.success,
      _l10n.portfolioPhotosAdded(18),
    );
  });

  test('nothing added, nothing failed → no message', () {
    expect(summarize(const PortfolioBatchResult()), isNull);
  });
}
