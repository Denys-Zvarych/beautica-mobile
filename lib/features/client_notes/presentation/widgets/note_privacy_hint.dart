// M623 (CLI-117) — the editor's two-line hint under the note field + counter:
// «Видно лише вам» (lock + semi-bold caption) and a muted purpose caption.
// Styled with the review-comment notice's token (`VelvetText.feedbackMutedSm`,
// CLI-93) so both captions read as one family.

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

class NotePrivacyHint extends StatelessWidget {
  const NotePrivacyHint({super.key});

  static const double _iconSize = 12;

  static final TextStyle _lead = VelvetText.feedbackMutedSm.copyWith(
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const ExcludeSemantics(
                child: Icon(
                  Symbols.lock,
                  key: Key('client-note-hint-lock'),
                  size: _iconSize,
                  color: BrandColors.muted,
                ),
              ),
              const SizedBox(width: VelvetSpacing.xs),
              Flexible(
                child: Text(
                  l10n.clientNoteHintVisibility,
                  key: const Key('client-note-hint-visibility'),
                  style: _lead,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            l10n.clientNoteHintPurpose,
            key: const Key('client-note-hint-purpose'),
            style: VelvetText.feedbackMutedSm,
          ),
        ],
      ),
    );
  }
}
