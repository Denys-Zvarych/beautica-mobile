// Phase 761 D12 — «Знайдено N результатів», the first item of the results list.
// Ported from `docs/signup-designs/SearchResults/lib/widgets/
// results_count_row.dart`; scrolls away with the cards.

import 'package:flutter/material.dart';

import '../../../../core/theme/velvet_text.dart';
import '../../../../l10n/app_localizations.dart';

class ResultsCountRow extends StatelessWidget {
  const ResultsCountRow({super.key, required this.total});

  /// How many masters and salons the search found (`totalFound`), never just
  /// the number of loaded cards.
  final int total;

  @override
  // Its own semantics node, or it is read as part of the card under it.
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Text(
      AppLocalizations.of(context).searchResultsFound(total),
      key: const Key('results_count'),
      style: VelvetText.label(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}
