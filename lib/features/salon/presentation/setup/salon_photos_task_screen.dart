// Phase 671 — the salon setup hub's «Фото» task (`/owner/setup/photos`,
// SAL-60). ONE page, TWO raised sections (user 2026-12-17: «salon vs master
// photos unclear»):
//   • «Фото салону» — cover + logo in the salon-hero arrangement and the salon
//     gallery (SAL-D10, MED-D03); shown on the salon page and in search. Done
//     = logo AND cover; the gallery is optional.
//   • «Ваші фото як майстра» — the owner's own master avatar (MED-01..03) and
//     personal works (MAS-10, MAS-48, MED-10); shown on their master profile
//     only, never on the salon page (MED-38). Optional.
//
// Design source: `docs/signup-designs/SalonOnboarding/lib/screens/
// photos_task_screen.dart` (`?s=8/9`), ported literally: two sections with an
// icon header and a «де це видно» line, 64 dp horizontal strips that scroll
// inside themselves (no page growth, feedback #3), a shorter cover with the
// logo overlapping its lower-left edge, a 64 dp avatar beside the works strip.
//
// REUSE-FIRST — every control is the production widget, none is forked:
//   • cover / logo: [SalonCoverEditor] / [SalonLogoEditor] / the cover camera
//     [SalonCoverEditButton] (the management hero's own editors, owner only);
//   • salon gallery: [SalonPortfolioRail] (promoted out of the management
//     profile) in strip mode; own works: [OwnPortfolioRail] in strip mode —
//     both over `PortfolioRail.tileExtent`;
//   • avatar: [MasterOwnAvatar] with the additive 64 dp `ringDiameter`.
// Every control saves on pick (the production editors do), so «Зберегти» only
// leaves; both it and back / system back pop `true` and the hub re-derives
// (its sources are watched, so the hub keeps its previous value meanwhile).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart'
    show avatarMonogram;
import 'package:beautica_mobile/core/media/upload/upload_failure.dart'
    show kPortfolioMaxPhotos;
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';

import '../../../master/domain/master.dart';
import '../../../master/presentation/master_profile_notifier.dart';
import '../../../master/presentation/widgets/master_own_avatar.dart';
import '../../../master/presentation/widgets/own_portfolio_rail.dart';
import '../../../master/presentation/widgets/section_scaffold.dart';
import '../../application/salon_management_profile_notifier.dart';
import '../../domain/salon.dart';
import '../widgets/salon_media_editors.dart';
import '../widgets/salon_portfolio_rail.dart';

/// Side of every strip tile and of the owner avatar (design `_kThumb` / `_size`).
const double kSalonPhotosStripThumb = 64;

/// Height of the shortened cover (design `_BrandingPicker._coverH`).
const double _kCoverHeight = 84;

/// Diameter of the logo tile that overlaps the cover (design `_logo`).
const double _kLogoDiameter = 60;

class SalonPhotosTaskScreen extends ConsumerStatefulWidget {
  const SalonPhotosTaskScreen({
    super.key,
    required this.salonId,
    required this.masterId,
  });

  /// The owner's primary salon (resolved by the route's own-row gate).
  final String salonId;

  /// The owner's own master row — the owner of the «Ваші роботи» strip.
  final String masterId;

  @override
  ConsumerState<SalonPhotosTaskScreen> createState() =>
      _SalonPhotosTaskScreenState();
}

class _SalonPhotosTaskScreenState extends ConsumerState<SalonPhotosTaskScreen> {
  /// Back to the hub with `true` (uploads commit on pick, so there is always
  /// something to re-read).
  void _done() {
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go(RouteNames.ownerSetup);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<SalonManagementProfileData> async = ref.watch(
      salonManagementProfileProvider(widget.salonId),
    );
    final Salon? salon = async.value?.$1;

    final Widget body;
    if (salon != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _PhotoSection(
            key: const Key('photos-salon'),
            icon: Icons.storefront_outlined,
            title: l10n.salonSetupPhotosSalonTitle,
            where: l10n.salonSetupPhotosSalonWhere,
            children: <Widget>[
              _BrandingPicker(salon: salon),
              const SizedBox(height: VelvetSpacing.sm + 2),
              _StripLabel(
                title: l10n.salonSetupPhotosGalleryTitle,
                owner: salonPortfolioOwner(widget.salonId),
                labelKey: const Key('photos-salon-gallery-label'),
              ),
              const SizedBox(height: VelvetSpacing.xs + 2),
              SalonPortfolioRail(
                key: const Key('photos-salon-gallery'),
                salonId: widget.salonId,
                editable: true,
                tileExtent: kSalonPhotosStripThumb,
                showAddCaption: false,
                resultHost: (BuildContext c) =>
                    c.findAncestorStateOfType<_SalonPhotosTaskScreenState>(),
              ),
            ],
          ),
          const SizedBox(height: VelvetSpacing.md),
          _PhotoSection(
            key: const Key('photos-master'),
            icon: Icons.person_outline_rounded,
            title: l10n.salonSetupPhotosMasterTitle,
            where: l10n.salonSetupPhotosMasterWhere,
            children: <Widget>[
              _StripLabel(
                title: l10n.salonSetupPhotosWorksTitle,
                owner: ownPortfolioOwner(widget.masterId),
                labelKey: const Key('photos-works-label'),
              ),
              const SizedBox(height: VelvetSpacing.xs + 2),
              Row(
                children: <Widget>[
                  _OwnerAvatar(),
                  const SizedBox(width: VelvetSpacing.sm + 2),
                  Expanded(
                    child: OwnPortfolioRail(
                      key: const Key('photos-works'),
                      masterId: widget.masterId,
                      tileExtent: kSalonPhotosStripThumb,
                      showAddCaption: false,
                      resultHost: (BuildContext c) => c
                          .findAncestorStateOfType<
                            _SalonPhotosTaskScreenState
                          >(),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    } else if (async.hasError && !async.isLoading) {
      final Object error = async.error ?? const UnknownFailure();
      body = ErrorState(
        key: const Key('salon-photos-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () =>
            ref.invalidate(salonManagementProfileProvider(widget.salonId)),
      );
    } else {
      body = const Center(
        key: Key('salon-photos-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _done();
      },
      child: SectionScaffold(
        title: l10n.salonSetupHubTaskPhotosTitle,
        backKey: const Key('btn-back-salon-photos-task'),
        backIcon: Icons.close_rounded,
        backSemanticLabel: l10n.masterCancelButton,
        onBack: _done,
        intro: SetupTaskIntro(
          title: l10n.salonSetupPhotosIntroTitle,
          lead: l10n.salonSetupPhotosIntroLead,
        ),
        footer: NeumorphicButton(
          key: const Key('salon-photos-done'),
          label: l10n.masterSaveButton,
          onPressed: _done,
        ),
        body: body,
      ),
    );
  }
}

/// The owner's own avatar at 64 dp — [MasterOwnAvatar] AS-IS (its source sheet,
/// 1:1 crop and save-on-pick are the shared own-avatar flow), only smaller.
class _OwnerAvatar extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Master? master = ref
        .watch(masterProfileProvider.select(MasterProfileIgnoringAvatar.new))
        .profile
        .value;
    return MasterOwnAvatar(
      initials: avatarMonogram(
        master == null ? null : '${master.firstName} ${master.lastName}',
      ),
      editorKey: const Key('salon-photos-avatar-editor'),
      ringDiameter: kSalonPhotosStripThumb,
    );
  }
}

/// Strip label + «N з 30» (only once there is a stored photo).
class _StripLabel extends ConsumerWidget {
  const _StripLabel({
    required this.title,
    required this.owner,
    required this.labelKey,
  });

  final String title;
  final PortfolioOwner owner;
  final Key labelKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final int count = ref.watch(
      portfolioProvider(owner).select(
        (AsyncValue<List<PortfolioPhoto>> a) =>
            (a.value?.length ?? 0).clamp(0, kPortfolioMaxPhotos),
      ),
    );
    return Row(
      key: labelKey,
      children: <Widget>[
        Expanded(child: Text(title, style: VelvetText.cardTitle())),
        if (count > 0)
          Text(
            l10n.setupHubPhotosWorksCount(count, kPortfolioMaxPhotos),
            style: VelvetText.label(),
          ),
      ],
    );
  }
}

/// One clearly bounded group: raised card, icon + title, and one «де це
/// видно» line. Two of these make the page's split obvious.
class _PhotoSection extends StatelessWidget {
  const _PhotoSection({
    super.key,
    required this.icon,
    required this.title,
    required this.where,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String where;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return NeumorphicCard(
      padding: const EdgeInsets.all(VelvetSpacing.sm + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 20, color: BrandColors.accentDeep),
              const SizedBox(width: VelvetSpacing.sm),
              Expanded(child: Text(title, style: VelvetText.subheading())),
            ],
          ),
          const SizedBox(height: VelvetSpacing.xs),
          Row(
            children: <Widget>[
              const Icon(
                Icons.visibility_outlined,
                size: 14,
                color: BrandColors.muted,
              ),
              const SizedBox(width: VelvetSpacing.xs + 2),
              Expanded(child: Text(where, style: VelvetText.body())),
            ],
          ),
          const SizedBox(height: VelvetSpacing.sm + 2),
          ...children,
        ],
      ),
    );
  }
}

/// Salon cover with the logo overlapping its lower-left edge — the salon
/// profile hero's arrangement, with a shorter cover. The editors are the
/// management hero's own: the cover opens the viewer / source sheet, the camera
/// control (top-right) opens the sheet, the logo carries its own badge.
class _BrandingPicker extends StatelessWidget {
  const _BrandingPicker({required this.salon});

  final Salon salon;

  @override
  Widget build(BuildContext context) {
    final String name = salon.name.trim();
    return SizedBox(
      key: const Key('photos-branding'),
      height: _kCoverHeight + _kLogoDiameter / 2,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: _kCoverHeight,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(VelvetRadii.card),
              // L3: the warm-up keys on the RENDERED card width, and the
              // 84 dp banner decodes by width only (no height bound).
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints c) => Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    SalonCoverEditor(
                      salonId: salon.id,
                      height: _kCoverHeight,
                      topInset: 0,
                      imageUrl: salon.coverImageUrl,
                      decodeWidth: c.maxWidth,
                      decodeByWidthOnly: true,
                    ),
                    Positioned(
                      top: VelvetSpacing.sm,
                      right: VelvetSpacing.sm,
                      child: SalonCoverEditButton(
                        salonId: salon.id,
                        coverHeight: _kCoverHeight,
                        imageUrl: salon.coverImageUrl,
                        decodeWidth: c.maxWidth,
                        decodeByWidthOnly: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: VelvetSpacing.md,
            top: _kCoverHeight - _kLogoDiameter / 2,
            child: SalonLogoEditor(
              salonId: salon.id,
              diameter: _kLogoDiameter,
              monogram: name.isEmpty ? null : name[0].toUpperCase(),
              imageUrl: salon.avatarUrl,
            ),
          ),
        ],
      ),
    );
  }
}
