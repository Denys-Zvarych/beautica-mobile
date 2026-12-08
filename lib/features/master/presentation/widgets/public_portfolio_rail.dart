// Phase 404 (9.9, D2) / phase 621 — a master's personal portfolio as someone
// ELSE sees it (read-only), for every master type that has one (MED-10:
// independent, salon master, owner-as-master).
//
// PROMOTED from the private `_PublicPortfolioRail` of
// `public_master_profile_screen.dart` (REUSE-FIRST): the public master
// profile and the «Команда» staff profile («Про майстра», MED-60) render the
// SAME widget, so a fix lands on both. The only additive parameter is
// [railKey] (default = the public profile's historical key).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/moderation/presentation/widgets/report_sheet.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';

/// Read-only portfolio rail of one master. A viewer never sees an empty
/// section: empty or failed → nothing at all (incl. the section gap);
/// loading → placeholder tiles; data → the real tiles. Nothing here can
/// write (no add tile, no delete, no pending tiles).
class PublicPortfolioRail extends ConsumerWidget {
  const PublicPortfolioRail({
    super.key,
    required this.masterId,
    this.railKey = const Key('public-master-profile-portfolio'),
  });

  final String masterId;

  /// Key of the rail itself; defaults to the public profile's key.
  final Key railKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // D2: the public read keys the SAME family entry the master's own
    // profile uses, so a master previewing their public page shares one
    // cache (and 405's write patches reach both). Only the read path uses
    // [masterId]; nothing here can write.
    final AsyncValue<List<PortfolioPhoto>> async = ref.watch(
      portfolioProvider(PortfolioOwner.masterSelf(masterId)),
    );
    // Phase 428 add-on — ANY signed-in viewer may report a photo (backend 395:
    // every authenticated user except the author; providers included), so
    // the hide-once-reported check applies to every signed-in role. An
    // anonymous viewer has no reported set and never triggers
    // `GET /reports/mine`.
    final bool signedIn =
        ref.watch(authProvider.select(authUserIdOrNull)) != null;
    final List<PortfolioPhoto>? photos = async.value;
    final bool hidden = photos == null ? async.hasError : photos.isEmpty;
    if (hidden) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: VelvetSpacing.xl),
        PortfolioRail.fromAsync(
          async,
          railKey: railKey,
          hideWhenEmpty: true,
          // Phase 407 (D3/D5) — this master's photos only.
          onPhotoTap: (int i) => showPortfolioPhotoViewer(
            context,
            heroTagOf: PortfolioRail.heroTag,
            photos ?? const <PortfolioPhoto>[],
            i,
            onReport: reportPortfolioPhoto,
            isReported: signedIn ? isPortfolioPhotoReported : null,
          ),
        ),
      ],
    );
  }
}
