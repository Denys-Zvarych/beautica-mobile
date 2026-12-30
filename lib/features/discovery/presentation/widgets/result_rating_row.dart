// Phase 759 — PROMOTED from `master_result_card.dart`'s private `_RatingRow`
// (moved, not copied) so the salon card can show the same rating line.

import 'package:flutter/material.dart';

import '../../../../core/icons/app_icon.dart';
import '../../../../core/icons/beautica_asset_icons.dart';
import '../../../../core/theme/brand_colors.dart';
import '../../../../l10n/app_localizations.dart';
import 'result_card_text.dart';

/// The ★ rating + «(N відгуків)» row. Hidden entirely when the master has no
/// reviews (rating 0 / null count) — an empty star is misleading.
class ResultRatingRow extends StatelessWidget {
  const ResultRatingRow({
    super.key,
    required this.rating,
    required this.reviewCount,
  });

  final double? rating;
  final int? reviewCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final double? r = rating;
    final int count = reviewCount ?? 0;

    // No reviews yet → render a calm "Без відгуків" note instead of ★ 0.0.
    if (r == null || r <= 0 || count <= 0) {
      return Text(l10n.searchResultNoReviews, style: ResultCardText.locality);
    }

    return Row(
      children: <Widget>[
        const AppIcon(
          BeauticaAssetIcons.star,
          color: BrandColors.accent,
          size: 17,
        ),
        const SizedBox(width: 3),
        Text(r.toStringAsFixed(1), style: ResultCardText.ratingValue),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            l10n.searchResultReviewCount(count),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ResultCardText.locality,
          ),
        ),
      ],
    );
  }
}
