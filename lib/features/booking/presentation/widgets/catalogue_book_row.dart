// The service row with its own round book button, shared by the public master
// profile (phase 697) and the public salon profile (phase 699).

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/service_catalogue_accordion.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/name_with_hint.dart';

/// Name over price and duration, a small round book button on the right. Only
/// the button is tappable.
class CatalogueBookRow extends StatelessWidget {
  CatalogueBookRow({
    required this.row,
    required this.onBook,
    required this.keyPrefix,
  }) : super(key: Key('$keyPrefix-row-${row.id}'));

  final CatalogueRow row;

  /// Books the service with this id. `null` = no button.
  final ValueChanged<String>? onBook;

  /// The row's `Key` is `<keyPrefix>-row-<id>`, the button's
  /// `<keyPrefix>-book-<id>`.
  final String keyPrefix;

  static const double _bookFace = 28;
  static const double _bookIcon = 16;
  static const double _sidePadding = VelvetSpacing.sm + 4;

  /// Invisible tap margin on each side of the 28 dp face.
  static const double _tapMargin =
      (NeumorphicIconButton.extent - _bookFace) / 2;

  static final TextStyle _hintStyle = VelvetText.svcCardName.copyWith(
    color: BrandColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ValueChanged<String>? book = onBook;
    final String? hint = row.hint;
    final String spokenName = hint == null
        ? row.name
        : '${row.name}${l10n.serviceNameHintSuffix(hint)}';
    return Container(
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: BorderRadius.circular(VelvetRadii.field),
        boxShadow: VelvetShadows.extrudedSmall,
      ),
      // The tap margin counts as side padding, so the visible face keeps the
      // same 12 dp from the edge as the text.
      padding: EdgeInsets.only(
        left: _sidePadding,
        right: book == null ? _sidePadding : _sidePadding - _tapMargin,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            // The vertical air sits on the text only, so the button's 48 dp
            // tap area uses the same height instead of adding to it.
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: VelvetSpacing.sm),
              child: Semantics(
                container: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    NameWithHint(
                      name: row.name,
                      nameStyle: VelvetText.svcCardName,
                      hint: hint,
                      hintStyle: _hintStyle,
                      singleLine: false,
                    ),
                    const SizedBox(height: 3),
                    CatalogueServiceMetaLine(row, spacing: VelvetSpacing.sm),
                  ],
                ),
              ),
            ),
          ),
          if (book != null)
            // Its own semantics node, never merged into the row.
            Semantics(
              container: true,
              child: NeumorphicIconButton(
                key: Key('$keyPrefix-book-${row.id}'),
                iconWidget: const Icon(
                  Icons.event_available_rounded,
                  size: _bookIcon,
                  color: BrandColors.accentDeep,
                ),
                semanticLabel: l10n.masterServiceBookSemantics(spokenName),
                faceSize: _bookFace,
                outlined: true,
                onTap: () => book(row.id),
              ),
            ),
        ],
      ),
    );
  }
}
