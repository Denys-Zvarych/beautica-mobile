import 'dart:async' show unawaited;
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncError, AsyncValue;

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/local_preview_image.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart'
    show PendingPortfolioUpload;
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/prompt_link_text.dart';

/// The shared «Портфоліо» section — a label above ONE edge-to-edge scrolling
/// horizontal row of SQUARE photo tiles (phase 591, approved design
/// `docs/signup-designs/PortfolioGrid/`).
///
/// Geometry: exactly [visibleTiles] (3) tiles fill the CONTENT width (the width
/// minus the 2·[_gutter] page inset) at ANY screen width —
/// side = (width − 2·[_gutter] − 2·[gap]) / 3 — and the rest sit off-screen, one
/// swipe away. Each tile is clipped to ONE 12 dp rounded shape
/// ([VelvetRadii.snackIcon]) with a [gap] (4 dp) of page tone between tiles, no
/// per-tile shell or shadow. The row is a lazy `ListView.separated`, so only
/// the tiles in (and `cacheExtent` around) the viewport fetch and decode;
/// photos decode at the cell size ([RemoteImage.decodeToCover]).
///
/// HOST FULL-BLEED, RAIL INSETS ITSELF (phase 613): the host must NOT inset
/// the rail — the rail pads its label / hints AND its tile row by the page
/// gutter ([VelvetSpacing.lg]), so at rest the first tile sits in line with the
/// host's other sections, while the scroll still runs edge to edge (tiles pass
/// under both screen edges). A host that pads horizontally (the profile
/// scaffolds' default body padding) has to pad its OTHER sections itself and
/// leave the rail unpadded.
///
/// The rail reads no provider — wiring lives at the call sites.
///   • [photos] — `null` (default) → [count] gradient placeholders (also what
///     a caller shows while its portfolio read is LOADING); a list → one
///     [PortfolioTile] per photo, newest first, capped at the newest
///     [kPortfolioMaxPhotos] ([count] is ignored);
///   • [hideWhenEmpty] — an EMPTY [photos] list renders nothing (public
///     surfaces); otherwise the label + [AppLocalizations.portfolioEmptyOwn];
///   • [onRetry] — non-null → the read FAILED: label + an inline retry line
///     (owner surfaces; public surfaces hide the section instead);
///   • [onPhotoTap] — a STORED photo's index in [photos] (opens the viewer);
///     pending uploads, the add tile and the badges never fire it.
/// Editor affordances (owner-context screens only — pinned by
/// `test/core/media/portfolio/portfolio_owner_call_sites_test.dart`), only on
/// the real-photo path: [onAdd] (leading [PortfolioAddTile], shown at the
/// cap — the host decides what a tap does —, inert while an upload is in flight), [onDelete] (remove badge on every
/// photo), [pending] (+ [onRetryPending] / [onDiscardPending]), [showCount]
/// («Портфоліо · n/30»).
class PortfolioRail extends StatelessWidget {
  const PortfolioRail({
    super.key,
    this.railKey,
    this.count = 6,
    this.photos,
    this.hideWhenEmpty = false,
    this.onRetry,
    this.onAdd,
    this.onDelete,
    this.pending,
    this.onRetryPending,
    this.onDiscardPending,
    this.showCount = false,
    this.onPhotoTap,
    this.busy = false,
    this.tileExtent,
    this.showAddCaption = true,
    this.showLabel = true,
    this.gutter = VelvetSpacing.lg,
    this.peek,
    this.maxPhotos = kPortfolioMaxPhotos,
    this.totalCount,
    this.cacheExtent,
  }) : assert(maxPhotos > 0, 'maxPhotos must be positive');

  /// Maps a portfolio read onto the rail — the ONE place the D2 state
  /// mapping lives, shared by every real-photo call site:
  ///   • a value (incl. a refetch holding the previous list) → [photos];
  ///   • loading with no value → the placeholder tiles (existing look);
  ///   • error with no value → [onRetry] non-null: the inline retry line
  ///     (owner surfaces); [onRetry] null: nothing (public surfaces);
  ///   • [hideWhenEmpty] → an empty list renders nothing (public surfaces).
  factory PortfolioRail.fromAsync(
    AsyncValue<List<PortfolioPhoto>> async, {
    Key? key,
    Key? railKey,
    bool hideWhenEmpty = false,
    VoidCallback? onRetry,
    VoidCallback? onAdd,
    ValueChanged<PortfolioPhoto>? onDelete,
    List<PendingPortfolioUpload>? pending,
    ValueChanged<PendingPortfolioUpload>? onRetryPending,
    ValueChanged<PendingPortfolioUpload>? onDiscardPending,
    bool showCount = false,
    ValueChanged<int>? onPhotoTap,
    bool busy = false,
    double? tileExtent,
    bool showAddCaption = true,
    bool showLabel = true,
  }) {
    final List<PortfolioPhoto>? value = async.value;
    if (value != null) {
      // The editor affordances ride only on a settled list: the add tile
      // needs a count to enforce the cap against.
      return PortfolioRail(
        key: key,
        railKey: railKey,
        photos: value,
        hideWhenEmpty: hideWhenEmpty,
        onAdd: onAdd,
        onDelete: onDelete,
        pending: pending,
        onRetryPending: onRetryPending,
        onDiscardPending: onDiscardPending,
        showCount: showCount,
        onPhotoTap: onPhotoTap,
        busy: busy,
        tileExtent: tileExtent,
        showAddCaption: showAddCaption,
        showLabel: showLabel,
      );
    }
    if (async is AsyncError<List<PortfolioPhoto>>) {
      return onRetry == null
          // Public surface: hide the section — an empty list + hide flag is
          // exactly the rail's "render nothing" branch.
          ? PortfolioRail(
              key: key,
              railKey: railKey,
              photos: const <PortfolioPhoto>[],
              hideWhenEmpty: true,
            )
          : PortfolioRail(
              key: key,
              railKey: railKey,
              onRetry: onRetry,
              tileExtent: tileExtent,
              showCount: showCount,
              showLabel: showLabel,
            );
    }
    return PortfolioRail(
      key: key,
      railKey: railKey,
      tileExtent: tileExtent,
      showCount: showCount,
      showLabel: showLabel,
    );
  }

  /// Tiles that fill the visible width — fixed, whatever the width.
  static const int visibleTiles = 3;

  /// The gap between tiles — the page tone shows through.
  static const double gap = VelvetSpacing.xs;

  /// Phase 591 — the `Hero` tag of a stored photo: the tile and the viewer
  /// page showing it share it, so the photo flies between them.
  static Object heroTag(PortfolioPhoto photo) =>
      'portfolio-photo-hero-${photo.id}';

  /// The tile side for a row [width] wide. Without [peek], [visibleTiles]
  /// squares fill the width minus [gutter] on both ends; with it, they share
  /// what is left after the start [gutter], their gaps and the [peek] of the
  /// next tile at the end edge.
  static double tileSide(
    double width, {
    double gutter = VelvetSpacing.lg,
    double? peek,
  }) => peek == null
      ? (width - 2 * gutter - (visibleTiles - 1) * gap) / visibleTiles
      : (width - gutter - visibleTiles * gap - peek) / visibleTiles;

  /// The page gutter of the label / hints (and the default [gutter]).
  static const double _gutter = VelvetSpacing.lg;

  /// ADDITIVE (phase 759): space before the first and after the last tile of
  /// the ROW, and the base of the tile size. Default 24 = the page gutter. The
  /// label and hint lines keep the page gutter. Ignored in strip mode.
  final double gutter;

  /// ADDITIVE (phase 759): how much of the 4th tile shows at the end edge.
  /// `null` (default) = the shipped tile size. Ignored in strip mode.
  final double? peek;

  /// ADDITIVE (phase 759): the row shows this many photos at most. Below the
  /// product cap, the last tile carries «+N» for the photos left out; at the
  /// default ([kPortfolioMaxPhotos]) there is never a «+N».
  final int maxPhotos;

  /// ADDITIVE (phase 759, D4): the size of the whole portfolio when [photos] is
  /// only its start (a search card). Feeds «+N» only, never below the list
  /// length and capped at [kPortfolioMaxPhotos]. `null` (default) → the list
  /// length.
  final int? totalCount;

  /// ADDITIVE (phase 760): how far beyond the row's edge tiles are built (and
  /// their photos fetched). `null` (default) → one row width.
  final double? cacheExtent;

  /// Applied to the outer [Column] wrapping the whole section (label + row).
  /// Lets a screen pin a stable widget-tree key for golden/integration tests.
  final Key? railKey;

  /// Number of placeholder tiles when [photos] is null.
  final int count;

  /// The real portfolio, newest first. `null` → placeholder path.
  final List<PortfolioPhoto>? photos;

  /// When true, an empty [photos] list renders `SizedBox.shrink()`.
  final bool hideWhenEmpty;

  /// Non-null → render the inline load-error line with this retry link.
  final VoidCallback? onRetry;

  /// Non-null → leading [PortfolioAddTile] (below the cap).
  final VoidCallback? onAdd;

  /// Non-null → a remove badge on every real photo tile.
  final ValueChanged<PortfolioPhoto>? onDelete;

  /// Uploads not yet in [photos], shown after the add tile.
  final List<PendingPortfolioUpload>? pending;

  /// The failed pending tile's retry target.
  final ValueChanged<PendingPortfolioUpload>? onRetryPending;

  /// The failed pending tile's discard badge.
  final ValueChanged<PendingPortfolioUpload>? onDiscardPending;

  /// Label reads «Портфоліо · n/[kPortfolioMaxPhotos]».
  final bool showCount;

  /// Non-null → a stored photo tile's tap reports its index in [photos].
  final ValueChanged<int>? onPhotoTap;

  /// Phase 613 — the host is picking / compressing photos that are not yet
  /// pending tiles: the add tile shows its busy state (in addition to the
  /// busy state an in-flight upload already gives it).
  final bool busy;

  /// ADDITIVE (phase 671) — STRIP mode for a host that draws its own heading
  /// and sits inside a padded card (the salon setup hub «Фото» page). Non-null
  /// → every tile is this many dp square (a fixed side, not a third of the
  /// width), the row has no page gutter and a [stripGap] between tiles, and the
  /// rail renders neither its own label nor the «Додайте перші фото» hint (the
  /// leading add tile already says it). `null` (every existing caller) → the
  /// rail renders exactly as before.
  final double? tileExtent;

  /// ADDITIVE (device pass 2026-12-17, R6) — `false` renders the leading add
  /// tile icon-only (the approved `_AddThumb`; its semantics label stays
  /// «Додати фото»). `true` (every existing caller) = glyph + caption.
  final bool showAddCaption;

  /// ADDITIVE (phase 696) — `false` for a host whose tab already names the
  /// section: no «Портфоліо» heading. With [showCount] the line reads
  /// «{count} з {max} фото» (blank but full height while loading, absent on a
  /// failed load); an empty editor's hint takes that line's place, style and
  /// padding, so the tiles do not move after the first upload. Without
  /// [showCount] there is no heading at all.
  final bool showLabel;

  /// The gap between tiles in strip mode ([tileExtent] set).
  static const double stripGap = VelvetSpacing.xs + 2;

  static const Key _addTileKey = Key('portfolio-add-tile');
  static Key _pendingKey(String id) => Key('portfolio-pending-$id');
  static Key _photoKey(String id) => Key('portfolio-photo-$id');

  static const EdgeInsets _labelPadding = EdgeInsets.only(
    left: _gutter + 4,
    right: _gutter,
    bottom: VelvetSpacing.sm,
  );

  static const EdgeInsets _hintPadding = EdgeInsets.only(
    left: _gutter + 4,
    right: _gutter,
  );

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final VoidCallback? retry = onRetry;
    final List<PortfolioPhoto>? real = photos;
    if (retry == null && real != null && real.isEmpty && hideWhenEmpty) {
      return const SizedBox.shrink();
    }
    final List<PendingPortfolioUpload> queued = real == null
        ? const <PendingPortfolioUpload>[]
        : (pending ?? const <PendingPortfolioUpload>[]);
    // R2 — render at most the product cap. The server may return more (up to
    // 50); the list is newest-first, so the first [kPortfolioMaxPhotos] are
    // the newest.
    final int shown = real == null
        ? 0
        : math.min(real.length, math.min(maxPhotos, kPortfolioMaxPhotos));
    final VoidCallback? add = onAdd;
    // Phase 613 (MED-39): the tile stays at the cap — the host decides what a
    // tap does (the editor shows the limit error and opens no picker).
    final bool showAdd = real != null && add != null;
    final bool empty = real != null && real.isEmpty && queued.isEmpty;
    final bool strip = tileExtent != null;
    // The line above the tiles; `null` = none.
    final String? label;
    if (showLabel) {
      label = showCount && real != null
          ? l10n.portfolioLabelWithCount(
              shown + queued.length,
              kPortfolioMaxPhotos,
            )
          : l10n.masterPortfolioLabel;
    } else if (showCount && retry == null && !empty) {
      label = real == null
          ? ' '
          : l10n.portfolioCountOnly(shown + queued.length, kPortfolioMaxPhotos);
    } else {
      label = null;
    }
    // Without the heading, an empty editor's hint stands in for the count line.
    final bool hintAsCount = !showLabel && showCount;
    return Column(
      key: railKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (!strip && label != null)
          Padding(
            padding: _labelPadding,
            child: Text(label, style: VelvetText.sectionLabel()),
          ),
        if (retry != null)
          Padding(
            key: const Key('portfolio-rail-error'),
            padding: strip ? EdgeInsets.zero : _hintPadding,
            child: PromptLinkText(
              prompt: l10n.portfolioLoadError,
              linkLabel: l10n.retryLabel,
              linkKey: const Key('portfolio-rail-retry'),
              onTap: retry,
            ),
          )
        else if (real == null)
          // Loading placeholders — the same square geometry.
          _TileRow(
            extent: tileExtent,
            gutter: gutter,
            peek: peek,
            cacheExtent: cacheExtent,
            itemCount: count,
            itemBuilder: (int i, double side) =>
                PortfolioTile(index: i, size: side),
          )
        else ...<Widget>[
          if (empty && !strip)
            Padding(
              padding: hintAsCount
                  ? _labelPadding
                  : _hintPadding.copyWith(bottom: VelvetSpacing.sm),
              child: Text(
                l10n.portfolioEmptyOwn,
                key: const Key('portfolio-rail-empty'),
                style: hintAsCount
                    ? VelvetText.sectionLabel()
                    : VelvetText.feedback(BrandColors.muted),
              ),
            ),
          if (showAdd || queued.isNotEmpty || shown > 0)
            _editorOrReadRow(
              context,
              l10n,
              real: real,
              shown: shown,
              queued: queued,
              add: showAdd ? add : null,
            ),
        ],
      ],
    );
  }

  /// One real photo tile; carries the remove badge when [onDelete] is set.
  Widget _photoTile(
    BuildContext context,
    List<PortfolioPhoto> real,
    int i,
    double side, {
    int moreCount = 0,
  }) {
    final PortfolioPhoto photo = real[i];
    final ValueChanged<PortfolioPhoto>? delete = onDelete;
    final ValueChanged<int>? tap = onPhotoTap;
    return PortfolioTile(
      key: _photoKey(photo.id),
      index: i,
      size: side,
      moreCount: moreCount,
      imageUrl: photo.url,
      decodeToCover: true,
      heroTag: tap == null ? null : heroTag(photo),
      onRemove: delete == null ? null : () => delete(photo),
      removeKey: Key('portfolio-photo-delete-${photo.id}'),
      onTap: tap == null
          ? null
          : () {
              // The viewer decodes at the SCREEN size (a different cache key
              // than this tile's cell-size decode), so warm that key before
              // the Hero lands — otherwise it flies onto a cold image.
              final Size screen = MediaQuery.sizeOf(context);
              unawaited(
                precacheRemoteImage(
                  context,
                  photo.url,
                  screen.width,
                  screen.height,
                ),
              );
              tap(i);
            },
    );
  }

  /// The row: `[add] [pending…] [photos…]`. Every item is keyed, so an insert
  /// (a new pending tile) or a removal (it lands / a delete) MOVES the
  /// existing elements instead of rebuilding every later visible tile (no
  /// image flash) — `findItemIndexCallback` maps each key to its CURRENT item
  /// index.
  Widget _editorOrReadRow(
    BuildContext context,
    AppLocalizations l10n, {
    required List<PortfolioPhoto> real,
    required int shown,
    required List<PendingPortfolioUpload> queued,
    required VoidCallback? add,
  }) {
    final int lead = add == null ? 0 : 1;
    final bool busy =
        this.busy || queued.any((PendingPortfolioUpload p) => p.isUploading);
    final ValueChanged<PendingPortfolioUpload>? retryPending = onRetryPending;
    final ValueChanged<PendingPortfolioUpload>? discardPending =
        onDiscardPending;
    final Map<Key, int> itemIndexByKey = <Key, int>{
      if (add != null) _addTileKey: 0,
      for (int q = 0; q < queued.length; q++)
        _pendingKey(queued[q].id): lead + q,
      for (int i = 0; i < shown; i++)
        _photoKey(real[i].id): lead + queued.length + i,
    };
    // «+N» only for a row capped BELOW the product cap (phase 759): a server
    // list longer than the cap renders as before, without a count.
    final int total = math.min(
      math.max(totalCount ?? real.length, real.length),
      kPortfolioMaxPhotos,
    );
    final int more = maxPhotos < kPortfolioMaxPhotos ? total - shown : 0;
    return _TileRow(
      extent: tileExtent,
      gutter: gutter,
      peek: peek,
      cacheExtent: cacheExtent,
      itemCount: lead + queued.length + shown,
      findItemIndexCallback: (Key key) => itemIndexByKey[key],
      itemBuilder: (int i, double side) {
        if (add != null && i == 0) {
          return PortfolioAddTile(
            key: _addTileKey,
            onTap: add,
            busy: busy,
            size: side,
            showCaption: showAddCaption,
          );
        }
        final int q = i - lead;
        if (q < queued.length) {
          final PendingPortfolioUpload p = queued[q];
          return PortfolioTile(
            key: _pendingKey(p.id),
            index: q,
            size: side,
            previewFile: p.file,
            uploading: p.isUploading,
            progress: p.progress,
            uploadFailed: !p.isUploading,
            onRetry: retryPending == null ? null : () => retryPending(p),
            onRemove: p.isUploading || discardPending == null
                ? null
                : () => discardPending(p),
            removeKey: Key('portfolio-pending-discard-${p.id}'),
            removeSemanticLabel: l10n.portfolioDiscardUploadSemantics,
          );
        }
        final int p = q - queued.length;
        return _photoTile(
          context,
          real,
          p,
          side,
          moreCount: p == shown - 1 ? more : 0,
        );
      },
    );
  }
}

/// The lazy row: [PortfolioRail.visibleTiles] squares fill its width minus the
/// page gutter on each end, a [PortfolioRail.gap] between them. The list spans
/// the full width, so tiles scroll under both screen edges. A
/// horizontal list inside the profile's vertical scroll view does not compete
/// for drags: each scrollable claims only its own axis.
class _TileRow extends StatelessWidget {
  const _TileRow({
    required this.itemCount,
    required this.itemBuilder,
    this.findItemIndexCallback,
    this.extent,
    required this.gutter,
    required this.peek,
    required this.cacheExtent,
  });

  /// Strip mode ([PortfolioRail.tileExtent]): a fixed tile side, no gutter.
  final double? extent;

  /// [PortfolioRail.gutter] / [PortfolioRail.peek].
  final double gutter;
  final double? peek;

  /// [PortfolioRail.cacheExtent].
  final double? cacheExtent;

  final int itemCount;
  final Widget Function(int index, double side) itemBuilder;
  final int? Function(Key key)? findItemIndexCallback;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double? fixed = extent;
        final double side =
            fixed ??
            PortfolioRail.tileSide(c.maxWidth, gutter: gutter, peek: peek);
        return SizedBox(
          height: side,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: fixed == null
                ? EdgeInsets.symmetric(horizontal: gutter)
                : EdgeInsets.zero,
            // One row width ahead/behind: a fast flick lands on built tiles
            // instead of popping in (the default 250 dp is < 1 tile here).
            cacheExtent: cacheExtent ?? c.maxWidth,
            itemCount: itemCount,
            // Item (not child) indices — `.separated` maps them past the
            // separators itself.
            findItemIndexCallback: findItemIndexCallback,
            separatorBuilder: (BuildContext _, int _) => SizedBox(
              width: fixed == null ? PortfolioRail.gap : PortfolioRail.stripGap,
            ),
            itemBuilder: (BuildContext _, int i) => itemBuilder(i, side),
          ),
        );
      },
    );
  }
}

/// The leading «add photo» tile of an editor's [PortfolioRail]: a square INSET
/// well on the page tone, where every photo tile is a filled print — an empty
/// slot pressed into the surface, waiting to be filled. Mocha `add_a_photo`
/// glyph over the «Додати фото» caption; [busy] (an upload in flight) swaps
/// the glyph for an hourglass and makes the tile inert.
///
/// NOT built on `AnimatedScale` (a scale root breaks tap-by-key in tests):
/// press feedback is the well deepening its tint.
class PortfolioAddTile extends StatefulWidget {
  const PortfolioAddTile({
    super.key,
    required this.onTap,
    this.busy = false,
    this.size = 72,
    this.radius,
    this.showCaption = true,
  });

  /// `false` → icon only (the semantics label «Додати фото» is kept). Default
  /// `true` = glyph over caption, as every existing caller renders.
  final bool showCaption;

  /// Corner radius of the well, in dp. `null` (default) → the rail's 12 dp
  /// ([VelvetRadii.snackIcon]); the override is optional, no caller
  /// passes `0` today.
  final double? radius;

  /// Opens the image-source sheet. Never called while [busy].
  final VoidCallback onTap;

  /// An upload is in flight — inert, hourglass glyph.
  final bool busy;

  /// The tile's side, in dp (the rail passes its cell side).
  final double size;

  @override
  State<PortfolioAddTile> createState() => _PortfolioAddTileState();
}

class _PortfolioAddTileState extends State<PortfolioAddTile> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool busy = widget.busy;
    final Color tint = busy ? BrandColors.muted : BrandColors.accentDeep;
    return Semantics(
      button: true,
      enabled: !busy,
      label: l10n.portfolioAddPhoto,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: busy ? null : (_) => _setPressed(true),
        onTapCancel: busy ? null : () => _setPressed(false),
        onTapUp: busy
            ? null
            : (_) {
                _setPressed(false);
                widget.onTap();
              },
        child: SizedBox(
          height: widget.size,
          width: widget.size,
          child: NeumorphicInset(
            radius: widget.radius ?? VelvetRadii.snackIcon,
            focused: _pressed,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    busy
                        ? Icons.hourglass_top_rounded
                        : Icons.add_a_photo_outlined,
                    size: 26,
                    color: tint,
                  ),
                  if (widget.showCaption) ...<Widget>[
                    const SizedBox(height: VelvetSpacing.xs + 2),
                    Text(
                      l10n.portfolioAddPhoto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: VelvetText.bodyStrong13.copyWith(color: tint),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The small remove badge on a portfolio tile's top-right corner: a cream
/// disc with a mocha cross, lifted by the tile's own shadow pair. The hit
/// area is larger than the disc (it sits inside the 72 dp tile).
class _TileRemoveBadge extends StatelessWidget {
  const _TileRemoveBadge({
    required this.tapKey,
    required this.label,
    required this.onTap,
  });

  final Key tapKey;
  final String label;
  final VoidCallback onTap;

  static const double _hit = 32;
  static const double _disc = 22;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: tapKey,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: _hit,
          width: _hit,
          child: Align(
            alignment: const Alignment(0.4, -0.4),
            child: Container(
              height: _disc,
              width: _disc,
              decoration: BoxDecoration(
                color: BrandColors.white,
                shape: BoxShape.circle,
                boxShadow: VelvetShadows.borderedButton,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 14,
                color: BrandColors.accentDeep,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One square portfolio tile, clipped to a single 12 dp rounded shape
/// ([VelvetRadii.snackIcon]), no shell or shadow.
///
/// [imageUrl] `null` (default) → the camel→mocha gradient placeholder. Set →
/// the photo, via the shared allow-listed [RemoteImage] decoded at [size]
/// (cover), laid over the gradient — so the gradient is the loading fill, and
/// the glyph on it is the error / disallowed-URL fallback.
///
/// Editor states (all off by default):
///   • [previewFile] — a PENDING upload: the local scratch photo (via
///     [LocalPreviewImage], never a URL) under the shared upload vocabulary —
///     [uploading] → [UploadProgressOverlay] ([progress]), [uploadFailed] →
///     [UploadFailedOverlay] with [onRetry];
///   • [onRemove] — a small remove badge in the top-right corner, keyed
///     [removeKey] (delete a stored photo / discard a failed upload).
///
/// [onTap] — non-null → a tap on the tile body fires it (the badge, painted
/// above, keeps its own tap), the tile announces as a button and a press dims
/// the photo slightly.
class PortfolioTile extends StatefulWidget {
  const PortfolioTile({
    super.key,
    required this.index,
    this.size = 72,
    this.imageUrl,
    this.decodeToCover = false,
    this.previewFile,
    this.uploading = false,
    this.progress,
    this.uploadFailed = false,
    this.onRetry,
    this.onRemove,
    this.removeKey,
    this.removeSemanticLabel,
    this.onTap,
    this.heroTag,
    this.radius,
    this.moreCount = 0,
  });

  final int index;

  /// ADDITIVE (phase 759): above 0 → a small «+N» pill in the bottom end
  /// corner, and the tile is spoken «Фото роботи n, ще N фото». The photo stays
  /// uncovered. 0 (default) = the tile as before.
  final int moreCount;

  /// Corner radius of the tile clip, in dp. `null` (default) → the rail's
  /// 12 dp ([VelvetRadii.snackIcon]); the override is optional, no caller passes `0`
  /// today.
  final double? radius;

  /// Phase 591 — non-null → the photo is a `Hero` with this tag (the viewer's
  /// page carries the same tag). `null` (default) → no Hero.
  final Object? heroTag;

  /// The tile's side, in dp — the rail passes its cell side
  /// ([PortfolioRail.tileSide]); also the decode box of the photo.
  final double size;

  /// The real photo URL, or `null` for the placeholder.
  final String? imageUrl;

  /// Forwarded to [RemoteImage.decodeToCover]: decode the photo so its SHORT
  /// side covers the box (sharp `BoxFit.cover` for non-square photos).
  /// Ignored for the placeholder ([imageUrl] null).
  final bool decodeToCover;

  /// A pending upload's local photo (takes precedence over [imageUrl]).
  final File? previewFile;

  /// [previewFile] is uploading: progress ring overlay.
  final bool uploading;

  /// 0.0–1.0 send progress (`>= 1` → indeterminate).
  final double? progress;

  /// [previewFile] failed to upload: retry overlay.
  final bool uploadFailed;

  /// The failed overlay's retry target.
  final VoidCallback? onRetry;

  /// Non-null → the top-right remove badge.
  final VoidCallback? onRemove;

  /// Key of the remove badge's tap target.
  final Key? removeKey;

  /// The remove badge's accessible name; defaults to «Видалити фото роботи n».
  final String? removeSemanticLabel;

  /// Non-null → the tile body is tappable (opens the viewer).
  final VoidCallback? onTap;

  @override
  State<PortfolioTile> createState() => _PortfolioTileState();
}

class _PortfolioTileState extends State<PortfolioTile> {
  bool _pressed = false;

  /// The press scrim is mounted only while held or fading out — a resting
  /// tile holds no `AnimatedOpacity` (no ticker per tile).
  bool _scrimMounted = false;

  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() {
      _pressed = v;
      if (v) _scrimMounted = true;
    });
  }

  static const List<List<Color>> _fills = <List<Color>>[
    <Color>[Color(0xFFD4B896), Color(0xFF8A6840)],
    <Color>[Color(0xFFB89A7A), Color(0xFF6A4A28)],
    <Color>[Color(0xFFDFC6A8), Color(0xFFB89A7A)],
    <Color>[Color(0xFFC8A878), Color(0xFF6A4A28)],
    <Color>[Color(0xFFCFB090), Color(0xFF8A6840)],
    <Color>[Color(0xFFE0CAAC), Color(0xFFB89A7A)],
  ];

  static final Color _glyphColor = BrandColors.white.withValues(alpha: 0.65);

  static final Color _pressedScrim = BrandColors.text.withValues(alpha: 0.18);

  Widget _heroed(Widget photo) {
    final Object? tag = widget.heroTag;
    return tag == null
        ? photo
        : Hero(tag: tag, flightShuttleBuilder: _roundedShuttle, child: photo);
  }

  /// The flight shuttle: the viewer hero's child under a corner radius that
  /// follows the route animation (push 0→1: 12 → 0; pop 1→0: 0 → 12), so the
  /// photo squares off as it lands in the viewer and rounds back on return.
  static Widget _roundedShuttle(
    BuildContext flightContext,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromHeroContext,
    BuildContext toHeroContext,
  ) {
    final Widget child = (toHeroContext.widget as Hero).child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (BuildContext context, Widget? child) {
        final BorderRadius radius =
            BorderRadius.lerp(
              BorderRadius.circular(VelvetRadii.snackIcon),
              BorderRadius.zero,
              animation.value,
            ) ??
            BorderRadius.zero;
        // Radius 0 (flight start on pop / end on push): Clip.none pushes no
        // clip layer, and the ClipRRect stays in place so the hoisted image
        // subtree is never re-parented or rebuilt.
        return ClipRRect(
          borderRadius: radius,
          clipBehavior: radius == BorderRadius.zero
              ? Clip.none
              : Clip.antiAlias,
          child: child,
        );
      },
    );
  }

  Widget _pendingContent(File file, Widget glyph, double size) {
    final VoidCallback? retry = widget.onRetry;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        RepaintBoundary(
          child: LocalPreviewImage(
            file: file,
            width: size,
            height: size,
            fallback: glyph,
          ),
        ),
        if (widget.uploading)
          UploadProgressOverlay(progress: widget.progress)
        else if (widget.uploadFailed)
          UploadFailedOverlay(onRetry: retry),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Color> fill = _fills[widget.index % _fills.length];
    final AppLocalizations l10n = AppLocalizations.of(context);
    final double size = widget.size;
    final String? url = widget.imageUrl;
    final File? preview = widget.previewFile;
    final Widget glyph = Center(
      child: Icon(Icons.photo_outlined, color: _glyphColor, size: 22),
    );
    final double? progress = widget.progress;
    final bool tappable = widget.onTap != null;
    final int more = widget.moreCount;
    final Widget tile = Semantics(
      label: preview != null && widget.uploading
          ? l10n.portfolioUploadingSemantics
          : url == null && preview == null
          ? l10n.masterPortfolioTileSemantics(widget.index + 1)
          : more > 0
          ? l10n.portfolioPhotoMoreSemantics(widget.index + 1, more)
          : l10n.portfolioPhotoSemantics(widget.index + 1),
      value: preview != null && widget.uploading && progress != null
          ? UploadProgressSpinner.percentLabel(progress)
          : null,
      image: true,
      button: tappable ? true : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: tappable ? (_) => _setPressed(true) : null,
        onTapCancel: () => _setPressed(false),
        onTapUp: (_) => _setPressed(false),
        onTap: widget.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(
            widget.radius ?? VelvetRadii.snackIcon,
          ),
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: fill,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (preview != null)
                    _pendingContent(preview, glyph, size)
                  else if (url == null)
                    glyph
                  else
                    _heroed(
                      RemoteImage(
                        url: url,
                        width: size,
                        height: size,
                        borderRadius: BorderRadius.zero,
                        excludeFromSemantics: true,
                        decodeToCover: widget.decodeToCover,
                        autoRetry: true,
                        fallback: glyph,
                      ),
                    ),
                  if (more > 0)
                    PositionedDirectional(
                      end: 6,
                      bottom: 6,
                      child: _MorePill(count: more),
                    ),
                  if (tappable && _scrimMounted)
                    // dim-decorative: transient press scrim; unmounted at rest
                    AnimatedOpacity(
                      duration: const Duration(milliseconds: 120),
                      opacity: _pressed ? 1 : 0,
                      onEnd: () {
                        if (!_pressed && mounted) {
                          setState(() => _scrimMounted = false);
                        }
                      },
                      child: ColoredBox(color: _pressedScrim),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final VoidCallback? remove = widget.onRemove;
    return SizedBox(
      height: size,
      width: size,
      child: remove == null
          ? tile
          : Stack(
              fit: StackFit.expand,
              children: <Widget>[
                tile,
                Positioned(
                  top: 0,
                  right: 0,
                  child: _TileRemoveBadge(
                    tapKey:
                        widget.removeKey ??
                        Key('portfolio-tile-remove-${widget.index}'),
                    label:
                        widget.removeSemanticLabel ??
                        l10n.portfolioDeletePhotoSemantics(widget.index + 1),
                    onTap: remove,
                  ),
                ),
              ],
            ),
    );
  }
}

/// The «+N» pill of the last tile of a capped row. Silent: the tile's own
/// label carries the count.
class _MorePill extends StatelessWidget {
  const _MorePill({required this.count});

  final int count;

  static final Color _fill = BrandColors.text.withValues(alpha: 0.78);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: _fill,
        borderRadius: BorderRadius.circular(VelvetRadii.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          '+$count',
          style: VelvetText.bodyStrong13.copyWith(color: BrandColors.white),
        ),
      ),
    ),
  );
}
