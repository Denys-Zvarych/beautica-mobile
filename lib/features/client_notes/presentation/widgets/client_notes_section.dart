// M623 — the client-note block on «Деталі запису» (D5, CLI-112). Placed in the
// recap after `BookingNotes` and before `ClientReviewSection`.
//   * this booking has a note → «Нотатка до візиту» … «Усі нотатки (N) ›»,
//                               then that note's card;
//   * no note, the client has notes → «+ Додати нотатку» row first (when
//                               writable), then «Остання нотатка» … «Усі
//                               нотатки (N) ›», then the newest card;
//   * no notes, writable      → the «+ Додати нотатку» row alone;
//   * no notes, not writable  → nothing.
// M625 (D1): every provider role; any other role renders nothing and the block
// provider makes NO request. Owner / admin (D2) get the server's flags: no add
// row when `writable` is false, no edit on a note with `editable` false. The
// author row (D3) shows when [showAuthor]. Tapping a card opens the note view; a photo tap
// opens the shared `PortfolioPhotoViewer` («Фото з нотатки»).

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_providers.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/client_note_navigation.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/client_note_card.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/features/clients/domain/client_summary.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ClientNotesSection extends ConsumerWidget {
  const ClientNotesSection({
    super.key,
    required this.bookingId,
    this.client,
    this.showAuthor = false,
    this.salonId,
  });

  final String bookingId;

  /// Owner / admin: the salon whose salon-wide list «Усі нотатки» opens (M625
  /// D1). `null` = the master's own list.
  final String? salonId;

  /// The booking's client (`null` = no client card, e.g. an anonymised
  /// client): the list links are then hidden.
  final ClientRef? client;

  /// M625 (D3) — owner / admin reading a salon master's notes: the cards carry
  /// their author row. `false` = the 623 card, unchanged.
  final bool showAuthor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // D1: the role gate — salon roles / clients never even watch the provider.
    final bool allowed = canUseClientNotes(
      ref.watch(authProvider.select(authUserRoleOrNull)),
    );
    if (!allowed) return const SizedBox.shrink();
    final ClientNoteBlock? block = ref
        .watch(clientNoteBlockProvider(bookingId))
        .value;
    // No spinner / error chrome: the block is an add-on to the detail page;
    // while loading or on error it is simply absent (the page stays usable).
    if (block == null || !block.visible) return const SizedBox.shrink();
    return ClientNotesBlockView(
      bookingId: bookingId,
      client: client,
      block: block,
      showAuthor: showAuthor,
      salonId: salonId,
      onRefresh: () => ref.invalidate(clientNoteBlockProvider(bookingId)),
    );
  }
}

/// The block's layout for an already-loaded [block] (pure of Riverpod reads
/// except the card's clock).
class ClientNotesBlockView extends StatelessWidget {
  const ClientNotesBlockView({
    super.key,
    required this.bookingId,
    required this.block,
    required this.onRefresh,
    this.client,
    this.showAuthor = false,
    this.salonId,
  });

  /// See [ClientNotesSection.showAuthor].
  final bool showAuthor;

  /// Owner / admin: the salon whose salon-wide list «Усі нотатки» opens
  /// (M625 D1). `null` = the master's own list.
  final String? salonId;

  final String bookingId;
  final ClientRef? client;
  final ClientNoteBlock block;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ClientNote? note = block.note;
    final ClientNote? shown = note ?? block.latestNote;
    final bool canAdd = note == null && block.writable;
    // The full «+ Додати нотатку» row, FIRST — above the label row and card.
    final ClientRef? client = this.client;
    final VoidCallback? openAll = client == null
        ? null
        : () => openClientNotes(context, client, salonId: salonId);
    final Widget? addRow = canAdd
        ? NeumorphicCard(
            padding: const EdgeInsets.symmetric(
              horizontal: VelvetSpacing.sm + 4,
              vertical: VelvetSpacing.xs + 2,
            ),
            showBorder: true,
            child: _AddRow(
              // With a card, the count link already sits on the label row.
              notesCount: shown == null ? block.notesCount : 0,
              onAdd: () => openNoteEditorWithFeedback(context, bookingId),
              onOpenAll: openAll,
            ),
          )
        : null;
    if (shown == null) return addRow ?? const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (addRow != null) ...<Widget>[
          addRow,
          const SizedBox(height: VelvetSpacing.sm + 4),
        ],
        Row(
          children: <Widget>[
            const SizedBox(width: VelvetSpacing.xs),
            Expanded(
              child: Text(
                note != null
                    ? l10n.clientNoteLabelThisVisit
                    : l10n.clientNoteLabelLatest,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: VelvetText.label().copyWith(color: BrandColors.muted),
              ),
            ),
            if (openAll != null)
              _CountLink(
                key: const Key('client-notes-all-link'),
                label: l10n.clientNotesAllLink(block.notesCount),
                onTap: openAll,
              ),
          ],
        ),
        const SizedBox(height: VelvetSpacing.xs),
        NotePhotoRefreshScope(
          note: shown,
          onRefresh: onRefresh,
          child: ClientNoteCard(
            note: shown,
            author: showAuthor ? shown.author : null,
            onOpen: () => openNoteView(context, shown.bookingId),
            onOpenPhoto: (int i) => openNotePhotos(context, shown, i),
          ),
        ),
      ],
    );
  }
}

const BorderRadius _tapRadius = BorderRadius.all(Radius.circular(12));

Widget _tappable({
  required Key key,
  required VoidCallback onTap,
  required String semantics,
  required Widget child,
}) => Semantics(
  button: true,
  label: semantics,
  excludeSemantics: true,
  child: Material(
    type: MaterialType.transparency,
    child: InkWell(
      key: key,
      onTap: onTap,
      borderRadius: _tapRadius,
      splashColor: BrandColors.accent.withValues(alpha: 0.14),
      highlightColor: BrandColors.accent.withValues(alpha: 0.07),
      child: child,
    ),
  ),
);

/// «Усі нотатки (3) ›» — the trailing link to the list.
class _CountLink extends StatelessWidget {
  const _CountLink({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _tappable(
      key: const Key('client-notes-count-link-tap'),
      onTap: onTap,
      semantics: AppLocalizations.of(context).clientNotesAllSemantics(label),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 36),
        child: Padding(
          padding: const EdgeInsets.only(left: VelvetSpacing.xs + 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(label, style: VelvetText.feedbackAccentSm),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: BrandColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Writable: «+ Додати нотатку» … «N нотаток ›».
class _AddRow extends StatelessWidget {
  const _AddRow({
    required this.notesCount,
    required this.onAdd,
    required this.onOpenAll,
  });

  final int notesCount;
  final VoidCallback onAdd;
  final VoidCallback? onOpenAll;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final VoidCallback? openAll = onOpenAll;
    return Row(
      children: <Widget>[
        Expanded(
          child: _tappable(
            key: const Key('client-note-add'),
            onTap: onAdd,
            semantics: l10n.clientNoteAddSemantics,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 26,
                    height: 26,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: VelvetGradients.accentDiscFace,
                      boxShadow: VelvetShadows.extrudedSmall,
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      size: 17,
                      color: BrandColors.white,
                    ),
                  ),
                  const SizedBox(width: VelvetSpacing.sm + 2),
                  Flexible(
                    child: Text(
                      l10n.clientNoteAddCta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VelvetText.bodyStrong14.copyWith(
                        color: BrandColors.accentDeep,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (notesCount > 0 && openAll != null)
          _CountLink(
            key: const Key('client-notes-all-link'),
            label: l10n.clientNotesCountLink(notesCount),
            onTap: openAll,
          ),
      ],
    );
  }
}
