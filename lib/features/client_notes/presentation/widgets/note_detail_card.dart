// M623 — the ONE card behind both the note view («Нотатка до візиту») and the
// note editor: labelled info rows — the booking detail's `LabelledRow` (small
// muted label over the value) with a leading icon, split by `SectionRule`:
//   Послуга (category glyph) · service name       — read-only
//   Дата    (calendar)       · «7 грудня 2026, 14:00» — read-only
//   Нотатка (note icon)      · text + photos        — [editable] flag
// View: the full text, then the photos. Editor (`editable: true`): the same
// place holds the shared `CountedTextField` (no hint — W075 D6) and the
// same-size photos gain a × each plus a «Додати фото» slot.
// Salon views (M625) add a «Майстер» row (team icon · full name) after «Дата».

import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/icons/category_icon_glyph.dart';
import 'package:beautica_mobile/core/icons/category_icons.dart';
import 'package:beautica_mobile/core/media/local_preview_image.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/booking_notes.dart'
    show ClampedNote;
import 'package:beautica_mobile/features/booking/presentation/widgets/labelled_row.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/section_rule.dart';
import 'package:beautica_mobile/features/client_notes/application/note_editor_state.dart';
import 'package:beautica_mobile/features/client_notes/application/note_photo_job.dart'
    show PendingNotePhoto;
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_thumb.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/counted_text_field.dart';
import 'package:beautica_mobile/shared/widgets/photo_remove_badge.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart'
    show PortfolioAddTile, PortfolioTile;
import 'package:flutter/material.dart';

/// Collapsed line budget of the view-mode note text.
const int _kViewMaxLines = 6;

class NoteDetailCard extends StatelessWidget {
  const NoteDetailCard({
    super.key,
    required this.serviceName,
    required this.visitLabel,
    required this.photos,
    this.categoryKey,
    this.text,
    this.editable = false,
    this.fieldFooter,
    this.controller,
    this.onAddPhoto,
    this.addPhotoBusy = false,
    this.onRemovePhoto,
    this.onOpenPhoto,
    this.author,
    this.jobAdds = const <PendingNotePhoto>[],
    this.onRetryJobAdd,
    this.onDiscardJobAdd,
  }) : assert(!editable || controller != null);

  final String serviceName;
  final String? categoryKey;

  /// «7 грудня 2026, 14:00».
  final String visitLabel;

  /// View mode: the note text (`null` = photo-only, no text line).
  final String? text;
  final List<NoteEditorPhoto> photos;

  /// Editor mode: the «Нотатка» row becomes a field + editable photos.
  final bool editable;

  /// Editor only: rendered right under the field + its counter. Null = none.
  final Widget? fieldFooter;
  final TextEditingController? controller;
  final VoidCallback? onAddPhoto;
  final bool addPhotoBusy;
  final ValueChanged<int>? onRemovePhoto;

  /// Tap on a STORED photo (by slot index) → the full-screen viewer.
  final ValueChanged<int>? onOpenPhoto;

  /// M625 (D3) — salon views only: the «Майстер» row (team icon, full name; a
  /// former master adds a muted «(більше не працює)»). `null` hides the row —
  /// the 623 card, unchanged.
  final ClientNoteAuthor? author;

  /// M626 (D7) — the author's background-upload photos of this note: shown
  /// after [photos] as the portfolio's own `PortfolioTile` (uploading / failed
  /// with retry + remove). Empty (default) = the card as before.
  final List<PendingNotePhoto> jobAdds;

  /// A failed [jobAdds] photo's retry (by its id).
  final ValueChanged<String>? onRetryJobAdd;

  /// A failed [jobAdds] photo's remove (by its id).
  final ValueChanged<String>? onDiscardJobAdd;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final TextEditingController? ctrl = controller;
    final String? text = this.text;
    final String glyph = categoryIconFor(
      categoryKey: categoryKey,
      categoryName: serviceName,
    );
    return NeumorphicCard(
      padding: const EdgeInsets.all(VelvetSpacing.md),
      showBorder: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _InfoRow(
            icon: CategoryIconGlyph(
              glyph,
              categoryKey: categoryKey,
              size: _InfoRow.iconSize,
              color: BrandColors.accentDeep,
            ),
            child: LabelledRow(
              label: l10n.clientNoteRowService,
              value: serviceName,
            ),
          ),
          const SectionRule(),
          _InfoRow(
            icon: const Icon(
              Icons.calendar_today_rounded,
              size: _InfoRow.iconSize - 2,
              color: BrandColors.accentDeep,
            ),
            child: LabelledRow(
              label: l10n.clientNoteRowDate,
              value: visitLabel,
            ),
          ),
          if (author case final ClientNoteAuthor a) ...<Widget>[
            const SectionRule(),
            _InfoRow(
              icon: const CategoryIconGlyph(
                BeauticaAssetIcons.teamOutline,
                size: _InfoRow.iconSize,
                color: BrandColors.accentDeep,
              ),
              child: _MasterValue(author: a),
            ),
          ],
          const SectionRule(),
          _InfoRow(
            icon: const CategoryIconGlyph(
              BeauticaAssetIcons.noteOutline,
              size: _InfoRow.iconSize,
              color: BrandColors.accentDeep,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(l10n.clientNoteRowNote, style: VelvetText.label11),
                if (editable && ctrl != null) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.xs + 2),
                  CountedTextField(
                    fieldKey: const Key('client-note-text-field'),
                    controller: ctrl,
                    maxLength: kClientNoteMaxChars,
                    minLines: 4,
                    maxLines: 10,
                    textCapitalization: TextCapitalization.sentences,
                    // Private client data: keep it out of the IME's learning.
                    enableIMEPersonalizedLearning: false,
                  ),
                  if (fieldFooter != null) ...<Widget>[
                    const SizedBox(height: VelvetSpacing.xs),
                    fieldFooter!,
                  ],
                ] else if (text != null) ...<Widget>[
                  const SizedBox(height: 3),
                  // Clamped so text + photos + the edit CTA fit one 360x640
                  // screen without scrolling; «Показати більше» expands it.
                  ClampedNote(
                    text: text,
                    textKey: const Key('client-note-text'),
                    style: VelvetText.body().copyWith(height: 1.45),
                    maxLines: _kViewMaxLines,
                    selectable: true,
                  ),
                ],
                if (editable) ...<Widget>[
                  const SizedBox(height: VelvetSpacing.sm),
                  // «N / 2 фото» — right-aligned just above the slots, in the
                  // «N / 2000» counter's style.
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      l10n.clientNotePhotoCounter(
                        photos.length + jobAdds.length,
                      ),
                      key: const Key('client-note-photo-counter'),
                      style: VelvetText.feedbackCounter.copyWith(
                        color: photos.isEmpty && jobAdds.isEmpty
                            ? BrandColors.muted
                            : BrandColors.textSecondary,
                      ),
                    ),
                  ),
                ],
                if (editable ||
                    photos.isNotEmpty ||
                    jobAdds.isNotEmpty) ...<Widget>[
                  SizedBox(
                    height: editable
                        ? VelvetSpacing.xs + 2
                        : VelvetSpacing.sm + 2,
                  ),
                  _Photos(
                    photos: photos,
                    jobAdds: jobAdds,
                    onRetryJobAdd: onRetryJobAdd,
                    onDiscardJobAdd: onDiscardJobAdd,
                    editable: editable,
                    fallbackIcon: glyph,
                    busy: addPhotoBusy,
                    onAdd: onAddPhoto,
                    onRemove: onRemovePhoto,
                    onOpen: onOpenPhoto,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// «Майстер» · full name; a former master adds a muted «(більше не працює)».
class _MasterValue extends StatelessWidget {
  const _MasterValue({required this.author});

  final ClientNoteAuthor author;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Column(
      key: const Key('client-note-master-row'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(l10n.clientNoteRowMaster, style: VelvetText.label11),
        const SizedBox(height: 3),
        Text.rich(
          TextSpan(
            children: <InlineSpan>[
              TextSpan(text: author.fullName ?? ''),
              if (author.left)
                TextSpan(
                  text: ' ${l10n.clientNoteAuthorLeftSuffix}',
                  style: VelvetText.bookCardValue135.copyWith(
                    color: BrandColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          style: VelvetText.bookCardValue135,
        ),
      ],
    );
  }
}

/// Leading icon + `LabelledRow`-style content (label over value).
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.child});

  static const double iconSize = 20;

  final Widget icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: SizedBox.square(dimension: 24, child: Center(child: icon)),
        ),
        const SizedBox(width: VelvetSpacing.sm + 4),
        Expanded(child: child),
      ],
    );
  }
}

/// The note's photos at ~78 % of a half-width square, two per row. Editable:
/// a × on each, and a `PortfolioAddTile` in the next free slot while < 2.
class _Photos extends StatelessWidget {
  const _Photos({
    required this.photos,
    required this.editable,
    required this.fallbackIcon,
    required this.busy,
    this.jobAdds = const <PendingNotePhoto>[],
    this.onRetryJobAdd,
    this.onDiscardJobAdd,
    this.onAdd,
    this.onRemove,
    this.onOpen,
  });

  final List<NoteEditorPhoto> photos;
  final List<PendingNotePhoto> jobAdds;
  final ValueChanged<String>? onRetryJobAdd;
  final ValueChanged<String>? onDiscardJobAdd;
  final bool editable;
  final String fallbackIcon;
  final bool busy;
  final VoidCallback? onAdd;
  final ValueChanged<int>? onRemove;
  final ValueChanged<int>? onOpen;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        const double gap = VelvetSpacing.sm + 2;
        // ~78 % of a half-width square.
        final double side = (c.maxWidth - gap) / 2 * 0.78;
        final int held = photos.length + jobAdds.length;
        final int slots = editable
            ? (held < kClientNoteMaxPhotos ? held + 1 : kClientNoteMaxPhotos)
            : held.clamp(0, kClientNoteMaxPhotos);
        return Row(
          children: <Widget>[
            for (int i = 0; i < slots; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: gap),
              if (i < photos.length)
                _slot(l10n, i, side)
              else if (i < held)
                _jobSlot(l10n, i, side, jobAdds[i - photos.length])
              else
                PortfolioAddTile(
                  key: const Key('client-note-add-photo'),
                  onTap: onAdd ?? () {},
                  busy: busy,
                  size: side,
                ),
            ],
          ],
        );
      },
    );
  }

  /// A background-upload photo: the portfolio's own pending / failed tile.
  Widget _jobSlot(
    AppLocalizations l10n,
    int i,
    double side,
    PendingNotePhoto add,
  ) {
    return PortfolioTile(
      key: Key('client-note-job-photo-${add.id}'),
      index: i,
      size: side,
      previewFile: add.file,
      uploading: add.isUploading,
      progress: add.progress,
      uploadFailed: !add.isUploading,
      onRetry: onRetryJobAdd == null ? null : () => onRetryJobAdd!(add.id),
      onRemove: add.isUploading || onDiscardJobAdd == null
          ? null
          : () => onDiscardJobAdd!(add.id),
      removeKey: Key('client-note-pending-discard-${add.id}'),
      removeSemanticLabel: l10n.portfolioDiscardUploadSemantics,
    );
  }

  Widget _slot(AppLocalizations l10n, int i, double side) {
    final NoteEditorPhoto p = photos[i];
    final BorderRadius radius = BorderRadius.circular(side / 4);
    final Widget thumb = switch (p) {
      StoredNotePhoto(:final ClientNotePhoto photo) => NoteThumb(
        key: Key('client-note-photo-$i'),
        photo: photo,
        index: i,
        size: side,
        fallbackIcon: fallbackIcon,
        onTap: () => onOpen?.call(i),
      ),
      NewNotePhoto(:final image) => Container(
        key: Key('client-note-photo-$i'),
        width: side,
        height: side,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: VelvetShadows.extrudedSmall,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: LocalPreviewImage(
            file: image.file,
            width: side,
            height: side,
            fallback: ColoredBox(
              color: BrandColors.base,
              child: Center(
                child: CategoryIconGlyph(
                  fallbackIcon,
                  size: side * 0.4,
                  color: BrandColors.faint,
                ),
              ),
            ),
          ),
        ),
      ),
    };
    if (!editable) return thumb;
    return SizedBox.square(
      dimension: side,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          thumb,
          Positioned(
            top: 0,
            right: 0,
            child: PhotoRemoveBadge(
              key: Key('client-note-remove-photo-$i'),
              semanticLabel: l10n.clientNoteRemovePhoto(i + 1),
              onTap: () => onRemove?.call(i),
            ),
          ),
        ],
      ),
    );
  }
}
