// CLI-73 / CLI-121 — «Усі майстри» + one chip per master, one horizontal row.
// Promoted (M625 D4) from the client card's private `_MasterChips` so the
// «Нотатки про клієнта» page filters by author with the SAME widget. Reuses
// the app's filter chip ([FavoriteCategoryChip]: raised at rest, pressed in
// when selected).
//
// Additive over the client card's use: [allLabel] (null = «Усі майстри») and a
// master's `left` flag (the chip reads «Імʼя (більше не працює)»).

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/clients/domain/client_card.dart';
import 'package:beautica_mobile/features/favorites/presentation/widgets/favorites_filter.dart'
    show FavoriteCategoryChip;
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class MasterChips extends StatelessWidget {
  const MasterChips({
    super.key,
    required this.masters,
    required this.selectedId,
    required this.onSelect,
    this.allLabel,
  });

  /// The row's keys (the client card re-exports them for its tests).
  static const Key rowKey = Key('client-master-chips');
  static const Key allKey = Key('client-master-chip-all');
  static Key chipKey(String masterId) => Key('client-master-chip-$masterId');

  final List<ClientServedMaster> masters;
  final String? selectedId;
  final ValueChanged<String?> onSelect;

  /// The first chip's label; `null` = «Усі майстри» (the client card).
  final String? allLabel;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // The row scrolls sideways, so a chip gets unbounded width and its
    // one-line label would never ellipsise: cap each master chip at the row's
    // own width. Normal names sit far below the cap and lay out as before.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) =>
          _row(l10n, constraints.maxWidth),
    );
  }

  Widget _row(AppLocalizations l10n, double maxChipWidth) {
    return Padding(
      padding: const EdgeInsets.only(bottom: VelvetSpacing.sm),
      child: SingleChildScrollView(
        key: rowKey,
        scrollDirection: Axis.horizontal,
        // The raised chips' shadows must not be cut at the row's edges.
        clipBehavior: Clip.none,
        padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.xs),
        child: Row(
          children: <Widget>[
            FavoriteCategoryChip(
              key: allKey,
              label: allLabel ?? l10n.clientMastersFilterAll,
              selected: selectedId == null,
              onTap: () => onSelect(null),
            ),
            for (final ClientServedMaster m in masters) ...<Widget>[
              const SizedBox(width: VelvetSpacing.sm),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxChipWidth),
                child: FavoriteCategoryChip(
                  key: chipKey(m.masterId),
                  label: m.left
                      ? l10n.clientNoteAuthorChipLeft(m.name)
                      : m.name,
                  selected: selectedId == m.masterId,
                  onTap: () => onSelect(m.masterId),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
