// Phase 404 (9.9, D2) / phase 621 / 696 — a master's personal portfolio as
// someone ELSE sees it (read-only), for every master type that has one (MED-10:
// independent, salon master, owner-as-master).
//
// PROMOTED from the private `_PublicPortfolioRail` of
// `public_master_profile_screen.dart` (REUSE-FIRST): the public master
// profile and the «Команда» staff profile (MED-60) render the SAME widget in
// their «Портфоліо» tab, so a fix lands on both.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/profile_scaffold.dart';
import 'package:beautica_mobile/features/moderation/presentation/widgets/report_sheet.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';

/// Read-only portfolio of one master, the body of the «Портфоліо» tab:
/// loading → placeholder tiles; data → the real tiles; empty (or no
/// [masterId]) → the «not added yet» line; failed → load error + retry, never
/// the empty line. Nothing here can write (no add tile, no delete, no pending
/// tiles).
class PublicPortfolioRail extends ConsumerWidget {
  const PublicPortfolioRail({
    super.key,
    required this.masterId,
    this.railKey = const Key('public-master-profile-portfolio'),
  });

  /// `null` (a staff row with no master id) → the empty line, no request.
  final String? masterId;

  /// Key of the rail itself; defaults to the public profile's key.
  final Key railKey;

  Widget _emptyLine(BuildContext context) => ProfileGutter(
    child: Text(
      AppLocalizations.of(context).masterPortfolioEmptyPublic,
      key: const Key('portfolio-rail-empty-public'),
      style: VelvetText.feedback(BrandColors.muted),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? id = masterId;
    if (id == null) return _emptyLine(context);
    // D2: the public read keys the SAME family entry the master's own
    // profile uses, so a master previewing their public page shares one
    // cache (and 405's write patches reach both). Only the read path uses
    // [masterId]; nothing here can write.
    final PortfolioOwner owner = PortfolioOwner.masterSelf(id);
    final AsyncValue<List<PortfolioPhoto>> async = ref.watch(
      portfolioProvider(owner),
    );
    // Phase 428 add-on — ANY signed-in viewer may report a photo (backend 395:
    // every authenticated user except the author; providers included), so
    // the hide-once-reported check applies to every signed-in role. An
    // anonymous viewer has no reported set and never triggers
    // `GET /reports/mine`.
    final bool signedIn =
        ref.watch(authProvider.select(authUserIdOrNull)) != null;
    final List<PortfolioPhoto>? photos = async.value;
    if (photos != null && photos.isEmpty) return _emptyLine(context);
    return PortfolioRail.fromAsync(
      async,
      railKey: railKey,
      showLabel: false,
      onRetry: () => ref.invalidate(portfolioProvider(owner)),
      // Phase 407 (D3/D5) — this master's photos only.
      onPhotoTap: (int i) => showPortfolioPhotoViewer(
        context,
        heroTagOf: PortfolioRail.heroTag,
        photos ?? const <PortfolioPhoto>[],
        i,
        onReport: reportPortfolioPhoto,
        isReported: signedIn ? isPortfolioPhotoReported : null,
      ),
    );
  }
}
