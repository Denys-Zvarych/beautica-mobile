// Phase 671 — PROMOTED, not copied, out of `salon_management_profile_screen.dart`'s
// private `_SalonManagePortfolioRail` (REUSE-FIRST): the salon setup hub's
// «Галерея салону» strip needs the very same editable / read-only salon rail,
// so both surfaces now render this one widget.
//
// The salon's portfolio on «Про салон» for an owner or bound admin (phase 404,
// 9.9). Loading → placeholder tiles; error → inline retry line; empty →
// «Додайте перші фото робіт»; data → real tiles. Phase 405 (9.10): [editable]
// adds the add tile, remove badges on EVERY photo (D8), pending uploads and the
// count, driven by the shared [PortfolioEditActions] (same flow as the master's
// own rail).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_actions.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';

/// The ONE `PortfolioOwner.salon` construction of the salon management
/// surfaces — the salon's own portfolio (locked rule: salon photos belong to
/// the salon only).
PortfolioOwner salonPortfolioOwner(String salonId) =>
    PortfolioOwner.salon(salonId);

class SalonPortfolioRail extends ConsumerStatefulWidget {
  const SalonPortfolioRail({
    super.key,
    required this.salonId,
    this.editable = false,
    this.resultHost,
    this.tileExtent,
    this.showAddCaption = true,
  });

  final String salonId;

  /// The viewer manages this salon's portfolio — the screen's
  /// `canEditPortfolio` (D3). `false` → the 404 read-only rail.
  final bool editable;

  /// The screen-level state the result snacks go through, so they outlive this
  /// rail (a tab switch mid-upload). Receives the rail's context.
  final State? Function(BuildContext context)? resultHost;

  /// ADDITIVE (phase 671) — strip mode: see [PortfolioRail.tileExtent]. `null`
  /// (the management profile) renders the rail exactly as before.
  final double? tileExtent;

  /// ADDITIVE (R6) — `false` = icon-only add tile (see
  /// [PortfolioRail.showAddCaption]). Default `true` = as before.
  final bool showAddCaption;

  @override
  ConsumerState<SalonPortfolioRail> createState() => _SalonPortfolioRailState();
}

class _SalonPortfolioRailState extends ConsumerState<SalonPortfolioRail> {
  /// Stored photos whose delete is in flight (optimistic hide, D5).
  final Set<String> _hidden = <String>{};

  /// Phase 613 — a gallery pick + compress is running (no pending tile yet).
  bool _picking = false;

  PortfolioOwner get _owner => salonPortfolioOwner(widget.salonId);

  @override
  Widget build(BuildContext context) {
    final PortfolioOwner owner = _owner;
    final AsyncValue<List<PortfolioPhoto>> async = ref.watch(
      portfolioProvider(owner),
    );
    if (!widget.editable) {
      return PortfolioRail.fromAsync(
        async,
        railKey: const Key('salon-manage-portfolio'),
        onRetry: () => ref.invalidate(portfolioProvider(owner)),
        tileExtent: widget.tileExtent,
        // Phase 407 (D3) — the read-only rail opens the viewer too.
        onPhotoTap: (int i) => showPortfolioPhotoViewer(
          context,
          heroTagOf: PortfolioRail.heroTag,
          async.value ?? const <PortfolioPhoto>[],
          i,
        ),
      );
    }
    final List<PendingPortfolioUpload> pending = ref.watch(
      portfolioEditControllerProvider(owner),
    );
    final PortfolioEditActions actions = PortfolioEditActions(
      host: this,
      owner: owner,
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
      railKey: const Key('salon-manage-portfolio'),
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
