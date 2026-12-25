import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_actions.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';

// Phase 613 (Part C) — PROMOTED from `master_profile_screen.dart` (was the
// private `_OwnPortfolioRail`), unchanged, so the independent master's and the
// salon master's own profiles share ONE editable rail (REUSE-FIRST, D7).
//
// OwnPortfolioRail — phase 404 (9.9, D2/D3): the independent master's own
// portfolio. Loading → placeholder tiles (existing look); error → inline
// retry line; empty → «Додайте перші фото робіт»; data → real tiles.
//
// Phase 405 (9.10) — the master EDITS it here: add tile, remove badges,
// pending uploads, «Портфоліо · n/30». The flows are the shared
// [PortfolioEditActions] (same as the salon «Про салон» rail).
// ---------------------------------------------------------------------------

/// The ONE `PortfolioOwner.masterSelf` construction for an own-profile rail —
/// the signed-in master's OWN portfolio (callers gate on an independent or
/// salon master; an owner / admin has none, MED-10).
PortfolioOwner ownPortfolioOwner(String masterId) =>
    PortfolioOwner.masterSelf(masterId);

class OwnPortfolioRail extends ConsumerStatefulWidget {
  const OwnPortfolioRail({
    super.key,
    required this.masterId,
    this.resultHost,
    this.tileExtent,
    this.showAddCaption = true,
    this.showLabel = true,
  });

  final String masterId;

  /// ADDITIVE (phase 671) — strip mode: see [PortfolioRail.tileExtent]. `null`
  /// (every existing caller) renders the rail exactly as before.
  final double? tileExtent;

  /// ADDITIVE (R6) — `false` = icon-only add tile (see
  /// [PortfolioRail.showAddCaption]). Default `true` = as before.
  final bool showAddCaption;

  /// ADDITIVE (phase 696) — see [PortfolioRail.showLabel]. Default `true`.
  final bool showLabel;

  /// The screen-level state the result snacks go through, so they outlive
  /// this rail (a tab switch mid-upload). Receives the rail's context.
  final State? Function(BuildContext context)? resultHost;

  @override
  ConsumerState<OwnPortfolioRail> createState() => _OwnPortfolioRailState();
}

class _OwnPortfolioRailState extends ConsumerState<OwnPortfolioRail> {
  /// Stored photos whose delete is in flight (optimistic hide, D5).
  final Set<String> _hidden = <String>{};

  /// Phase 613 — a gallery pick + compress is running (no pending tile yet).
  bool _picking = false;

  PortfolioOwner get _owner => ownPortfolioOwner(widget.masterId);

  /// Built once per owner (rebuilt only if [OwnPortfolioRail.masterId]
  /// changes): every callback resolves `widget` / `ref` lazily, so it stays
  /// correct across rebuilds without a new object per build.
  late PortfolioEditActions _actions = _buildActions();

  @override
  void didUpdateWidget(OwnPortfolioRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.masterId != widget.masterId) _actions = _buildActions();
  }

  PortfolioEditActions _buildActions() => PortfolioEditActions(
    host: this,
    owner: _owner,
    readController: () =>
        ref.read(portfolioEditControllerProvider(_owner).notifier),
    setHidden: (String id, {required bool hidden}) {
      if (!mounted) return;
      setState(() => hidden ? _hidden.add(id) : _hidden.remove(id));
    },
    setPicking: ({required bool picking}) {
      if (!mounted) return;
      setState(() => _picking = picking);
    },
    // Snacks outlive the rail (a tab switch mid-upload): the SCREEN keeps
    // the controller alive, so its context carries the result. No
    // dependency registered (rebuild-free).
    resultHost: () => widget.resultHost?.call(context),
  );

  @override
  Widget build(BuildContext context) {
    final PortfolioOwner owner = _owner;
    final List<PendingPortfolioUpload> pending = ref.watch(
      portfolioEditControllerProvider(owner),
    );
    final AsyncValue<List<PortfolioPhoto>> async = ref.watch(
      portfolioProvider(owner),
    );
    final PortfolioEditActions actions = _actions;
    final AsyncValue<List<PortfolioPhoto>> shown = _hidden.isEmpty
        ? async
        : async.whenData(
            (List<PortfolioPhoto> l) => <PortfolioPhoto>[
              for (final PortfolioPhoto p in l)
                if (!_hidden.contains(p.id)) p,
            ],
          );
    return PortfolioRail.fromAsync(
      shown,
      onRetry: () => ref.invalidate(portfolioProvider(owner)),
      onAdd: actions.add,
      onDelete: actions.delete,
      pending: pending,
      onRetryPending: actions.retry,
      onDiscardPending: actions.discard,
      showCount: true,
      busy: _picking,
      tileExtent: widget.tileExtent,
      showAddCaption: widget.showAddCaption,
      showLabel: widget.showLabel,
      // Phase 407 (D3/D5) — the viewer gets the list this rail SHOWS.
      onPhotoTap: (int i) => showPortfolioPhotoViewer(
        context,
        heroTagOf: PortfolioRail.heroTag,
        shown.value ?? const <PortfolioPhoto>[],
        i,
      ),
    );
  }
}
