// Phase 664 (D3) — setup-hub task «Портфоліо» (`/master/setup/portfolio`,
// MAS-51).
//
// Design source: `docs/signup-designs/MasterOnboarding/lib/screens/
// portfolio_step_screen.dart` — a 3-column grid with the «Портфоліо · n/30»
// header, a leading «Додати фото» cell and the empty state. NEW LAYOUT, SAME
// BEHAVIOUR as the own-profile rail (`OwnPortfolioRail`): every add / delete /
// retry / limit flow is the shared [PortfolioEditActions] over
// `portfolioEditControllerProvider(ownPortfolioOwner(masterId))` (MED-10/11/33/
// 39), the tiles are the rail's own public [PortfolioTile] / [PortfolioAddTile]
// (REUSE-FIRST: nothing forked; only an additive `radius` param, 0 here).
//
// Uploads commit per pick, so «Зберегти» is always enabled and just pops
// `true` (the hub re-reads its portfolio count). An upload started here still
// lands after the screen pops because of the controller's OWN phase-617
// keep-alive (`portfolio_edit_controller.dart`: it holds a link while it owns
// pending entries) — not because of this screen's `ref.watch`.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_actions.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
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
import '../widgets/own_portfolio_rail.dart';
import '../widgets/section_scaffold.dart';
import 'widgets/setup_task_intro.dart';

/// Columns of the task grid (design `crossAxisCount: 3`).
const int _kColumns = 3;

/// Gap between grid cells (design `mainAxisSpacing: 1.5`).
const double _kCellGap = 1.5;

class PortfolioTaskScreen extends ConsumerStatefulWidget {
  const PortfolioTaskScreen({super.key});

  @override
  ConsumerState<PortfolioTaskScreen> createState() =>
      _PortfolioTaskScreenState();
}

class _PortfolioTaskScreenState extends ConsumerState<PortfolioTaskScreen> {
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
      body = _PortfolioBody(
        owner: ownPortfolioOwner(master.id),
        actions: _actionsFor(ownPortfolioOwner(master.id), master.id),
        hidden: _hidden,
        picking: _picking,
      );
    } else if (masterAsync.hasError && !masterAsync.isLoading) {
      final Object error = masterAsync.error ?? const UnknownFailure();
      body = ErrorState(
        key: const Key('portfolio-task-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () => ref.invalidate(masterProfileProvider),
      );
    } else {
      body = const Center(
        key: Key('portfolio-task-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }

    return SectionScaffold(
      title: l10n.setupHubTaskPortfolioTitle,
      backKey: const Key('btn-back-portfolio-task'),
      backIcon: Icons.close_rounded,
      backSemanticLabel: l10n.masterCancelButton,
      onBack: _back,
      intro: SetupTaskIntro(
        title: l10n.setupHubPortfolioIntroTitle,
        lead: l10n.setupHubPortfolioIntroLead,
      ),
      footer: NeumorphicButton(
        key: const Key('portfolio-done'),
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
      return _EmptyPortfolio(onAdd: actions.add, busy: busy);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.portfolioLabelWithCount(
            shown.length + pending.length,
            kPortfolioMaxPhotos,
          ),
          key: const Key('portfolio-task-count'),
          style: VelvetText.sectionLabel(),
        ),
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
