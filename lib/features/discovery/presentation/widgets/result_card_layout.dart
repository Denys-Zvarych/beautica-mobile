// Phase 760 — the ONE card tree of a search result (master and salon), with the
// sideways row of work photos. Ported from the approved preview
// `docs/signup-designs/SearchResults/lib/widgets/result_card_layout.dart`.
//
// Gestures (D2): a photo tap opens only the full-screen viewer (the tile's own
// detector is deeper than the card's, so it wins); a tap anywhere else — the
// gaps and the empty end of a short row included — opens the profile. The heart
// keeps its own 48dp box ([FavoriteHeartOverlay]).
//
// Semantics: the card gesture is hidden from screen readers and the header
// carries the button role, so every photo stays its own button.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';

import '../../../auth/presentation/auth_notifier.dart';
import '../../../favorites/domain/favorite_target.dart';
import '../../../moderation/presentation/widgets/report_sheet.dart';
import 'favorite_heart_overlay.dart';
import 'result_address_block.dart';
import 'result_card_text.dart';
import 'result_thumbnail.dart';

/// How long the viewer waits for the rest of a portfolio before it settles on
/// the photos it already has.
const Duration kResultCardPortfolioTimeout = Duration(seconds: 15);

/// Opens the viewer on photo [index] of a result card. When the portfolio is
/// larger than [photos] ([photoCount]), [portfolio] is read — only now — and
/// appended by the viewer; it fails softly (error or timeout).
void openResultCardViewer(
  BuildContext context,
  WidgetRef ref, {
  required List<PortfolioPhoto> photos,
  required int index,
  required int photoCount,
  required ProviderListenable<Future<List<PortfolioPhoto>>> portfolio,
  required void Function(ProviderContainer container) forgetFailed,
}) {
  // A second tap while the viewer (or the profile) is on its way: nothing, and
  // in particular no second portfolio read.
  if (isFlightOpen(context)) return;
  final bool signedIn = ref.read(authProvider.select(authUserIdOrNull)) != null;
  Future<List<PortfolioPhoto>>? rest;
  if (photoCount > photos.length) {
    // A subscription of the CONTAINER, not of the card: an autoDispose read
    // needs a listener until it resolves, and the lazy list may drop the card.
    final ProviderContainer container = ProviderScope.containerOf(
      context,
      listen: false,
    );
    // An earlier failure must not be what this tap gets.
    forgetFailed(container);
    final ProviderSubscription<Future<List<PortfolioPhoto>>> subscription =
        container.listen<Future<List<PortfolioPhoto>>>(portfolio, (_, _) {});
    rest = subscription
        .read()
        .timeout(kResultCardPortfolioTimeout)
        .whenComplete(subscription.close);
  }
  showPortfolioPhotoViewer(
    context,
    photos,
    index,
    heroTagOf: PortfolioRail.heroTag,
    onReport: signedIn ? reportPortfolioPhoto : null,
    isReported: signedIn ? isPortfolioPhotoReported : null,
    totalCount: photoCount,
    rest: rest,
  );
}

/// The tree of one result card; the two cards only pass data in.
class ResultCardLayout extends StatelessWidget {
  const ResultCardLayout({
    super.key,
    required this.target,
    required this.cardKey,
    required this.nameKey,
    required this.servicesKey,
    required this.isSalon,
    required this.name,
    required this.avatarUrl,
    required this.locality,
    required this.streetLine,
    required this.services,
    required this.price,
    required this.rating,
    required this.isFavorite,
    required this.photos,
    required this.photoCount,
    required this.onOpenProfile,
    required this.onPhotoTap,
    this.onFavoriteError,
  });

  /// Card padding: the heart's smallest supported pad, and it makes the 24dp
  /// card corner concentric with the 12dp photo corner.
  static const double pad = FavoriteHeartOverlay.minContainerPad;

  /// Photos in the row; a bigger portfolio shows «+N» on the last.
  static const int maxRowPhotos = 10;

  /// How far past the card the photo row builds: about one tile (D6).
  static const double photoCacheExtent = 88;

  /// How much of the 4th tile shows at the card edge.
  static const double photoPeek = 24;

  /// Name, services and price together are as tall as this; without services
  /// the name and the price are centred against it.
  static const double avatarSize = 56;

  /// Space under the header when a photo row follows.
  static const double photoRowTopGap = 10;

  /// Space between the header and the address line.
  static const double addressTopGap = 6;

  /// The heart's target; also the card's stable identity.
  final FavoriteTarget target;

  final Key cardKey;
  final Key nameKey;
  final Key servicesKey;
  final bool isSalon;
  final String name;
  final String? avatarUrl;
  final String? locality;
  final String? streetLine;

  /// The services line, or null when there is none to show.
  final String? services;
  final String? price;

  /// The rating row.
  final Widget rating;
  final bool isFavorite;
  final List<PortfolioPhoto> photos;
  final int photoCount;
  final VoidCallback onOpenProfile;
  final ValueChanged<int> onPhotoTap;
  final void Function(Failure failure)? onFavoriteError;

  /// «Печерський, Київ · вул. Саксаганського, 24»: one line across the card.
  /// Guests get the locality alone.
  String? get _address {
    final String text = <String?>[
      locality,
      streetLine,
    ].whereType<String>().join(kServiceNamesSeparator);
    return text.isEmpty ? null : text;
  }

  /// D9 (phase 778): a focused field must not bring the keyboard back when the
  /// profile or the photo closes.
  void _openProfile() {
    FocusManager.instance.primaryFocus?.unfocus();
    onOpenProfile();
  }

  void _openPhoto(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    onPhotoTap(index);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Widget card = GestureDetector(
      key: cardKey,
      behavior: HitTestBehavior.opaque,
      // The header below carries the role and the action for screen readers,
      // so the photos stay separate buttons.
      excludeFromSemantics: true,
      onTap: _openProfile,
      child: NeumorphicCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[_info(), if (photos.isNotEmpty) _photoRow()],
        ),
      ),
    );
    // No `Semantics` around the overlay — see its SEMANTICS CONTRACT.
    return FavoriteHeartOverlay(
      body: card,
      containerPad: pad,
      heartKey: Key('favorite_${target.type.name}_${target.id}'),
      target: target,
      // Server truth syncs the heart (never overrides a toggle).
      initialIsFavorite: isFavorite,
      semanticAddLabel: l10n.favoriteAddLabel,
      semanticRemoveLabel: l10n.favoriteRemoveLabel,
      onError: onFavoriteError,
    );
  }

  Widget _info() => Padding(
    padding: EdgeInsets.fromLTRB(
      pad,
      pad,
      pad,
      photos.isEmpty ? pad : photoRowTopGap,
    ),
    child: MergeSemantics(
      child: Semantics(
        button: true,
        onTap: _openProfile,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _header(),
            ResultAddressBlock(
              locality: _address,
              streetLine: null,
              topPadding: addressTopGap,
            ),
          ],
        ),
      ),
    ),
  );

  /// Runs edge to edge inside the card, so the next photo shows at the end
  /// edge. The clip takes in the card's bottom padding: the tiles follow the
  /// rounded corners.
  Widget _photoRow() => ClipRRect(
    borderRadius: const BorderRadius.vertical(
      bottom: Radius.circular(VelvetRadii.card),
    ),
    child: Padding(
      padding: const EdgeInsets.only(bottom: pad),
      child: PortfolioRail(
        // A PageStorageKey keeps the row position when the lazy list drops the
        // card and builds it again (D5).
        railKey: PageStorageKey<String>(
          'result-photos-${target.type.name}-${target.id}',
        ),
        photos: photos,
        showLabel: false,
        gutter: pad,
        peek: photoPeek,
        cacheExtent: photoCacheExtent,
        maxPhotos: maxRowPhotos,
        totalCount: photoCount,
        onPhotoTap: _openPhoto,
      ),
    ),
  );

  Widget _header() {
    final String? line = services;
    final String? priceLabel = price;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ResultThumbnail(
          avatarUrl: avatarUrl,
          isSalon: isSalon,
          size: avatarSize,
        ),
        const SizedBox(width: pad),
        Expanded(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: line == null ? avatarSize : 0,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Only the name gives way to the heart; the lines below it use
                // the full width.
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        name,
                        key: nameKey,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: VelvetText.subheading(),
                      ),
                    ),
                    const SizedBox(width: FavoriteHeartOverlay.slotWidth),
                  ],
                ),
                if (line != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    line,
                    key: servicesKey,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ResultCardText.services,
                  ),
                ],
                const SizedBox(height: 3),
                // Price at the start, rating at the end. A Wrap, so that a long
                // price on a narrow screen puts the rating on its own line
                // instead of overflowing or cutting the price.
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: VelvetSpacing.sm,
                    children: <Widget>[
                      if (priceLabel != null)
                        Text(priceLabel, style: ResultCardText.price)
                      else
                        const SizedBox.shrink(),
                      rating,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
