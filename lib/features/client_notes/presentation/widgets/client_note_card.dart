// M623 — one note in «Нотатки про клієнта» and in the «Деталі запису» block.
// A 4-COLUMN row (approved design 2026-12-09), one uniform height:
//   1. photo  — a 56 dp square; 2 photos swipe inside it with the app's
//               SubStepIndicator under it; 0 photos = the service's category
//               glyph in a recessed tile;
//   2. text   — service name / the note on ONE line («Без тексту» if none);
//   3. when   — a fixed 66 dp column: short date over start time;
//   4. chevron — the «opens» cue.
// Thin «|» hairlines separate photo|text and text|when. The whole card is the
// tap target → the note view; there is no edit control here.
// Salon views (M625, owner / admin) add a third text line: the author.

import 'package:beautica_mobile/core/icons/beautica_asset_icons.dart';
import 'package:beautica_mobile/core/icons/category_icon_glyph.dart';
import 'package:beautica_mobile/core/icons/category_icons.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/presentation/widgets/sub_step_indicator.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/my_bookings_states.dart';
import 'package:beautica_mobile/features/client_notes/application/client_note_display_provider.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_thumb.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/formatters/booking_date_labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class ClientNoteCard extends ConsumerWidget {
  const ClientNoteCard({
    super.key,
    required this.note,
    required this.onOpen,
    required this.onOpenPhoto,
    this.author,
  });

  final ClientNote note;

  /// M625 (D3) — salon views only: a third text line (team icon + full name,
  /// a former master dimmed + «· колишній»). `null` = the 623 layout, unchanged.
  final ClientNoteAuthor? author;

  /// Tap anywhere but the photo: the note view page.
  final VoidCallback onOpen;

  /// (current index) → the full-screen viewer.
  final ValueChanged<int> onOpenPhoto;

  static const double photoSize = 56;

  /// Photo + indicator gap + indicator: fixes every card's height.
  static const double photoColumnHeight = photoSize + 7 + 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final DateTime now = ref.watch(clockProvider)();
    final String dateLabel = formatShortDay(note.startsAt, now: now);
    final String timeLabel = formatSlotTime(note.startsAt);
    final String? text = note.text;
    final TextStyle body = VelvetText.clientNoteText;

    final Widget info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          note.serviceName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: VelvetText.clientNoteService,
        ),
        const SizedBox(height: 3),
        Text(
          text ?? l10n.clientNoteNoText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: text == null ? body.copyWith(color: BrandColors.muted) : body,
        ),
        if (author case final ClientNoteAuthor a) ...<Widget>[
          const SizedBox(height: 7),
          _AuthorRow(author: a),
        ],
      ],
    );

    // M626 — a photo a background job is removing is hidden at once; the card
    // adds no pending / failed tile (stored photos only).
    final ClientNoteDisplay display = ref.watch(
      clientNoteDisplayProvider(note.bookingId),
    );
    final ClientNote shown = display.hiddenIds.isEmpty
        ? note
        : note.copyWith(photos: display.visible(note.photos));
    void openShown(int i) => onOpenPhoto(
      shown.photos.length == note.photos.length
          ? i
          : note.photos.indexWhere(
              (ClientNotePhoto p) => p.id == shown.photos[i].id,
            ),
    );

    final String? authorName = author?.fullName;
    return Semantics(
      button: true,
      label: [
        l10n.clientNoteCardSemantics(dateLabel, timeLabel, note.serviceName),
        if (authorName != null && authorName.isNotEmpty)
          l10n.clientNoteAuthorSemantics(authorName),
      ].join(', '),
      child: NeumorphicCard(
        padding: const EdgeInsets.fromLTRB(
          VelvetSpacing.sm + 2,
          VelvetSpacing.sm + 4,
          VelvetSpacing.xs,
          VelvetSpacing.sm + 4,
        ),
        showBorder: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('client-note-card-${note.bookingId}'),
            onTap: onOpen,
            borderRadius: BorderRadius.circular(VelvetRadii.field),
            splashColor: BrandColors.accent.withValues(alpha: 0.10),
            highlightColor: BrandColors.accent.withValues(alpha: 0.05),
            // Height = the taller of the photo column and the text column
            // (text scale applied) — never a fixed box the text can overflow.
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: photoColumnHeight),
              // No IntrinsicHeight (a second layout pass per card in a long
              // list): the hairlines have a FIXED height and the row centres,
              // so the card is still max(66 dp, text column).
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _PhotoColumn(note: shown, onOpenPhoto: openShown),
                  const _ColumnDivider(),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: info,
                    ),
                  ),
                  const _ColumnDivider(),
                  _WhenColumn(date: dateLabel, time: timeLabel),
                  const _Chevron(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Row 3 (salon views): a small team icon + the full name; a former master's
/// icon and name are dimmed and a muted «· колишній» follows.
class _AuthorRow extends StatelessWidget {
  const _AuthorRow({required this.author});

  final ClientNoteAuthor author;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool left = author.left;
    return Row(
      key: const Key('client-note-author-row'),
      children: <Widget>[
        CategoryIconGlyph(
          BeauticaAssetIcons.teamOutline,
          size: 14,
          color: left ? BrandColors.faint : BrandColors.muted,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: <InlineSpan>[
                TextSpan(
                  text: author.fullName ?? '',
                  style: left
                      ? const TextStyle(color: BrandColors.muted)
                      : null,
                ),
                if (left)
                  TextSpan(
                    text: ' ${l10n.clientNoteAuthorFormerSuffix}',
                    style: VelvetText.feedbackMutedXs.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: VelvetText.feedbackMutedXs.copyWith(
              color: BrandColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// The «|» between columns: a 1 dp mocha hairline at low alpha, fixed 54 dp tall (66 − 2×6).
class _ColumnDivider extends StatelessWidget {
  const _ColumnDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.sm),
      child: SizedBox(
        width: 1,
        height: ClientNoteCard.photoColumnHeight - 12,
        child: ColoredBox(
          color: BrandColors.accentDeep.withValues(alpha: 0.16),
        ),
      ),
    );
  }
}

/// Column 1: the swipeable photo, or the category tile. The indicator's
/// height is always reserved so every card is the same height.
class _PhotoColumn extends StatefulWidget {
  const _PhotoColumn({required this.note, required this.onOpenPhoto});

  final ClientNote note;
  final ValueChanged<int> onOpenPhoto;

  @override
  State<_PhotoColumn> createState() => _PhotoColumnState();
}

class _PhotoColumnState extends State<_PhotoColumn> {
  int _page = 0;
  final PageController _controller = PageController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const double s = ClientNoteCard.photoSize;
    final AppLocalizations l10n = AppLocalizations.of(context);
    final List<ClientNotePhoto> photos = widget.note.photos
        .take(kClientNoteMaxPhotos)
        .toList();
    final BorderRadius radius = BorderRadius.circular(s / 4);
    final String glyph = categoryIconFor(
      categoryKey: widget.note.categoryKey,
      categoryName: widget.note.serviceName,
    );

    final Widget square;
    if (photos.isEmpty) {
      square = _CategoryTile(
        asset: glyph,
        categoryKey: widget.note.categoryKey,
      );
    } else if (photos.length == 1) {
      square = NoteThumb(
        key: Key('client-note-thumb-${widget.note.bookingId}-0'),
        photo: photos.first,
        index: 0,
        size: s,
        fallbackIcon: glyph,
        onTap: () => widget.onOpenPhoto(0),
      );
    } else {
      square = Semantics(
        button: true,
        image: true,
        label: l10n.clientNotePhotoPagerSemantics(_page + 1),
        excludeSemantics: true,
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: VelvetShadows.extrudedSmall,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: PageView.builder(
              key: Key('client-note-pager-${widget.note.bookingId}'),
              controller: _controller,
              itemCount: photos.length,
              onPageChanged: (int p) => setState(() => _page = p),
              itemBuilder: (BuildContext _, int i) => GestureDetector(
                onTap: () => widget.onOpenPhoto(i),
                child: NoteThumbImage(
                  photo: photos[i],
                  size: s,
                  radius: BorderRadius.zero,
                  fallbackIcon: glyph,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: s,
      child: Column(
        children: <Widget>[
          square,
          const SizedBox(height: 7),
          SizedBox(
            height: 3,
            child: photos.length == 2
                ? SubStepIndicator(activeIndex: _page)
                : null,
          ),
        ],
      ),
    );
  }
}

/// No photo: the service's category glyph, muted, in a recessed tile.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.asset, this.categoryKey});

  final String asset;
  final String? categoryKey;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: ClientNoteCard.photoSize,
      child: NeumorphicInset(
        radius: ClientNoteCard.photoSize / 4,
        animatedRing: false,
        boundary: false,
        child: Center(
          child: CategoryIconGlyph(
            asset,
            categoryKey: categoryKey,
            size: 26,
            color: BrandColors.faint,
          ),
        ),
      ),
    );
  }
}

/// Column 3: a FIXED-width «when» block — the short date over the start time,
/// each with a small icon, one line each, never wrapping.
class _WhenColumn extends StatelessWidget {
  const _WhenColumn({required this.date, required this.time});

  /// Fits «20 лис» + icon at 1.0× with air; the text column gives way.
  static const double width = 66;

  final String date;
  final String time;

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, String value, {bool strong = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 12, color: BrandColors.muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            style: VelvetText.feedbackMutedXs.copyWith(
              fontWeight: strong ? FontWeight.w700 : null,
              color: strong ? BrandColors.textSecondary : null,
            ),
          ),
        ),
      ],
    );

    // Grows with the text scale so the date never squeezes at 1.3x.
    return SizedBox(
      width: 16 + MediaQuery.textScalerOf(context).scale(width - 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          line(Icons.calendar_today_rounded, date, strong: true),
          const SizedBox(height: 5),
          line(Icons.schedule_rounded, time),
        ],
      ),
    );
  }
}

/// Column 4: the «opens» chevron (booking_card's chevron, centred).
class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(left: 2),
      child: Center(
        child: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: BrandColors.faint,
        ),
      ),
    );
  }
}

/// The skeleton row for this card, built from `BookingsSkeletonWell`s.
class ClientNoteCardSkeleton extends StatelessWidget {
  const ClientNoteCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final double w = MediaQuery.sizeOf(context).width;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: BrandColors.base,
        borderRadius: BorderRadius.circular(VelvetRadii.card),
        border: Border.all(color: BrandColors.faint.withValues(alpha: 0.35)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(VelvetSpacing.sm + 4),
        child: SizedBox(
          height: ClientNoteCard.photoColumnHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const BookingsSkeletonWell(
                width: ClientNoteCard.photoSize,
                height: ClientNoteCard.photoSize,
                radius: ClientNoteCard.photoSize / 4,
              ),
              const SizedBox(width: VelvetSpacing.sm + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    BookingsSkeletonWell(width: w * 0.36, height: 11),
                    const SizedBox(height: 8),
                    BookingsSkeletonWell(width: w * 0.3, height: 10),
                  ],
                ),
              ),
              const BookingsSkeletonWell(width: 42, height: 10),
            ],
          ),
        ),
      ),
    );
  }
}
