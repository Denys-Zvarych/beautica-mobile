// Phase 666 (D3) — the setup hub's one «Фото» task (`/master/setup/photos`,
// MAS-51). Replaces 664's separate «Фото профілю» (a `PersonalInfoEditScreen`
// section) and «Портфоліо» (the old portfolio-task page) pages.
//
// Design source: `docs/signup-designs/MasterOnboarding/lib/screens/
// photos_task_screen.dart` — the avatar on top (96 dp [MasterOwnAvatar] beside
// its caption; saves on pick with its 1:1 crop, MED-01..03 / MED-14; no name
// field), a «Фото робіт» header and the 3-column grid below with the leading
// «Додати фото» cell and the empty state. NEW LAYOUT, SAME BEHAVIOUR as the
// own-profile rail (`OwnPortfolioRail`): every add / delete / retry / limit
// flow is the shared [PortfolioEditActions] over
// `portfolioEditControllerProvider(ownPortfolioOwner(masterId))` (MED-10/11/33/
// 39), the tiles are the rail's own public [PortfolioTile] / [PortfolioAddTile]
// (REUSE-FIRST: nothing forked). The upload pill is the app-wide host one — it
// shows on the pick frame (MED-35 / MED-49).
//
// Uploads commit per pick, so «Зберегти» is always enabled and just pops
// `true` (the hub re-reads its portfolio count and the avatar). An upload
// started here still lands after the screen pops because of the controller's
// OWN phase-617 keep-alive (`portfolio_edit_controller.dart`: it holds a link
// while it owns pending entries) — not because of this screen's `ref.watch`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_actions.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';

import '../../domain/master.dart';
import '../master_profile_notifier.dart';
import '../widgets/master_own_avatar.dart';
import '../widgets/own_portfolio_rail.dart';
import '../widgets/section_scaffold.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_task_intro.dart';

/// Columns of the task grid (design `crossAxisCount: 3`).
const int _kColumns = 3;

/// Gap between grid cells (design `mainAxisSpacing: 1.5`).
const double _kCellGap = 1.5;

class PhotosTaskScreen extends ConsumerStatefulWidget {
  const PhotosTaskScreen({super.key});

  @override
  ConsumerState<PhotosTaskScreen> createState() => _PhotosTaskScreenState();
}

class _PhotosTaskScreenState extends ConsumerState<PhotosTaskScreen> {
  /// Stored photos whose delete is in flight (optimistic hide, D5).
  final Set<String> _hidden = <String>{};

  /// A gallery pick + compress is running (no pending tile yet).
  bool _picking = false;

  PortfolioEditActions? _actions;
  String? _actionsMasterId;

  PortfolioEditActions _actionsFor(PortfolioOwner owner, String masterId) {
    final PortfolioEditActions? cached = _actions;
    if (cached != null && _actionsMasterId == masterId) return cached;
    _actionsMasterId = masterId;
    return _actions = PortfolioEditActions(
      host: this,
      owner: owner,
      readController: () =>
          ref.read(portfolioEditControllerProvider(owner).notifier),
      setHidden: (String id, {required bool hidden}) {
        if (!mounted) return;
        setState(() => hidden ? _hidden.add(id) : _hidden.remove(id));
      },
      setPicking: ({required bool picking}) {
        if (!mounted) return;
        setState(() => _picking = picking);
      },
    );
  }

  void _done() {
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go(RouteNames.masterSetup);
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(RouteNames.masterSetup);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final AsyncValue<Master> masterAsync = ref
        .watch(masterProfileProvider.select(MasterProfileIgnoringAvatar.new))
        .profile;
    final Master? master = masterAsync.value;

    final Widget body;
    if (master != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _AvatarRow(
            initials: avatarMonogram('${master.firstName} ${master.lastName}'),
          ),
          const SizedBox(height: VelvetSpacing.xl),
          _PortfolioBody(
            owner: ownPortfolioOwner(master.id),
            actions: _actionsFor(ownPortfolioOwner(master.id), master.id),
            hidden: _hidden,
            picking: _picking,
          ),
        ],
      );
    } else if (masterAsync.hasError && !masterAsync.isLoading) {
      final Object error = masterAsync.error ?? const UnknownFailure();
      body = ErrorState(
        key: const Key('photos-task-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () => ref.invalidate(masterProfileProvider),
      );
    } else {
      body = const Center(
        key: Key('photos-task-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }

    return SectionScaffold(
      title: l10n.setupHubTaskPhotosTitle,
      backKey: const Key('btn-back-photos-task'),
      backIcon: Icons.close_rounded,
      backSemanticLabel: l10n.masterCancelButton,
      onBack: _back,
      intro: SetupTaskIntro(
        title: l10n.setupHubPhotosIntroTitle,
        lead: l10n.setupHubPhotosIntroLead,
      ),
      footer: NeumorphicButton(
        key: const Key('photos-done'),
        label: l10n.masterSaveButton,
        onPressed: _done,
      ),
      body: body,
    );
  }
}

class _PortfolioBody extends ConsumerWidget {
  const _PortfolioBody({
    required this.owner,
    required this.actions,
    required this.hidden,
    required this.picking,
  });

  final PortfolioOwner owner;
  final PortfolioEditActions actions;
  final Set<String> hidden;
  final bool picking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // WATCHED, hoisted above the data branch: an invalidate mid-queue does not
    // drop the controller (which would cancel an in-flight upload).
    final List<PendingPortfolioUpload> pending = ref.watch(
      portfolioEditControllerProvider(owner),
    );
    final AsyncValue<List<PortfolioPhoto>> async = ref.watch(
      portfolioProvider(owner),
    );
    final List<PortfolioPhoto>? stored = async.value;
    if (stored == null) {
      if (async.hasError && !async.isLoading) {
        final Object error = async.error ?? const UnknownFailure();
        return ErrorState(
          key: const Key('portfolio-task-list-error'),
          failure: error is Failure ? error : UnknownFailure(cause: error),
          onRetry: () => ref.invalidate(portfolioProvider(owner)),
        );
      }
      return const Padding(
        padding: EdgeInsets.only(top: VelvetSpacing.xl),
        child: Center(
          key: Key('portfolio-task-list-loading'),
          child: CircularProgressIndicator(color: BrandColors.accent),
        ),
      );
    }

    // R2 — at most the product cap is shown (the list is newest first).
    final List<PortfolioPhoto> shown = <PortfolioPhoto>[
      for (final PortfolioPhoto p in stored.take(kPortfolioMaxPhotos))
        if (!hidden.contains(p.id)) p,
    ];
    final bool busy =
        picking || pending.any((PendingPortfolioUpload p) => p.isUploading);

    if (shown.isEmpty && pending.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _WorksHeader(),
          const SizedBox(height: VelvetSpacing.md),
          _EmptyPortfolio(onAdd: actions.add, busy: busy),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _WorksHeader(count: shown.length + pending.length),
        const SizedBox(height: VelvetSpacing.md),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints c) {
            final double side =
                (c.maxWidth - (_kColumns - 1) * _kCellGap) / _kColumns;
            return ClipRRect(
              borderRadius: BorderRadius.circular(VelvetRadii.field),
              child: GridView.count(
                crossAxisCount: _kColumns,
                mainAxisSpacing: _kCellGap,
                crossAxisSpacing: _kCellGap,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: <Widget>[
                  PortfolioAddTile(
                    key: const Key('portfolio-add-tile'),
                    onTap: actions.add,
                    busy: busy,
                    size: side,
                    radius: 0,
                  ),
                  for (int q = 0; q < pending.length; q++)
                    PortfolioTile(
                      key: Key('portfolio-pending-${pending[q].id}'),
                      index: q,
                      size: side,
                      radius: 0,
                      previewFile: pending[q].file,
                      uploading: pending[q].isUploading,
                      progress: pending[q].progress,
                      uploadFailed: !pending[q].isUploading,
                      onRetry: () => actions.retry(pending[q]),
                      onRemove: pending[q].isUploading
                          ? null
                          : () => actions.discard(pending[q]),
                      removeKey: Key(
                        'portfolio-pending-discard-${pending[q].id}',
                      ),
                      removeSemanticLabel: l10n.portfolioDiscardUploadSemantics,
                    ),
                  for (int i = 0; i < shown.length; i++)
                    PortfolioTile(
                      key: Key('portfolio-photo-${shown[i].id}'),
                      index: i,
                      size: side,
                      radius: 0,
                      imageUrl: shown[i].url,
                      decodeToCover: true,
                      heroTag: PortfolioRail.heroTag(shown[i]),
                      onRemove: () => actions.delete(shown[i]),
                      removeKey: Key('portfolio-photo-delete-${shown[i].id}'),
                      onTap: () => showPortfolioPhotoViewer(
                        context,
                        heroTagOf: PortfolioRail.heroTag,
                        shown,
                        i,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

/// «Фото робіт» heading + the `n з 30` count (only once there is a photo).
class _WorksHeader extends StatelessWidget {
  const _WorksHeader({this.count = 0});

  final int count;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        Expanded(
          child: Text(
            l10n.setupHubPhotosWorksTitle,
            style: VelvetText.subheading(),
          ),
        ),
        if (count > 0)
          Text(
            l10n.setupHubPhotosWorksCount(count, kPortfolioMaxPhotos),
            key: const Key('portfolio-task-count'),
            style: VelvetText.label(),
          ),
      ],
    );
  }
}

/// The own avatar beside its caption (preview `_AvatarPicker` row). The
/// editor is [MasterOwnAvatar] AS-IS: its source sheet, 1:1 crop and
/// save-on-pick are the shared own-avatar flow. The caption follows the photo.
class _AvatarRow extends ConsumerWidget {
  const _AvatarRow({required this.initials});

  final String initials;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool has = watchMasterAvatarUrl(ref) != null;
    return Row(
      key: const Key('photos-avatar-row'),
      children: <Widget>[
        MasterOwnAvatar(
          initials: initials,
          editorKey: const Key('photos-avatar-editor'),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.setupHubPhotosAvatarTitle,
                style: VelvetText.subheading(),
              ),
              const SizedBox(height: VelvetSpacing.xs),
              Text(
                has
                    ? l10n.setupHubPhotosAvatarHintSet
                    : l10n.setupHubPhotosAvatarHintEmpty,
                key: const Key('photos-avatar-hint'),
                style: VelvetText.body(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// «Додайте перші фото робіт» — the whole inset well is the add target.
class _EmptyPortfolio extends StatelessWidget {
  const _EmptyPortfolio({required this.onAdd, required this.busy});

  final VoidCallback onAdd;
  final bool busy;

  static const double _height = 240;
  static const double _disc = 64;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      enabled: !busy,
      label: l10n.portfolioAddPhoto,
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('portfolio-task-empty'),
        behavior: HitTestBehavior.opaque,
        onTap: busy ? null : onAdd,
        child: NeumorphicInset(
          radius: VelvetRadii.card,
          child: SizedBox(
            width: double.infinity,
            height: _height,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: _disc,
                  height: _disc,
                  decoration: const BoxDecoration(
                    color: BrandColors.base,
                    shape: BoxShape.circle,
                    boxShadow: VelvetShadows.extrudedSmall,
                  ),
                  child: Icon(
                    busy
                        ? Icons.hourglass_top_rounded
                        : Icons.add_a_photo_outlined,
                    size: 28,
                    color: BrandColors.accentDeep,
                  ),
                ),
                const SizedBox(height: VelvetSpacing.md),
                Text(l10n.portfolioEmptyOwn, style: VelvetText.subheading()),
                const SizedBox(height: VelvetSpacing.xs),
                Text(l10n.setupHubPortfolioEmptyHint, style: VelvetText.body()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
