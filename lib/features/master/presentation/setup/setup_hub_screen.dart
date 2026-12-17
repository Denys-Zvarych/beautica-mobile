// Phase 663 — INDEPENDENT_MASTER setup hub «Налаштування профілю»
// (`/master/setup`, MAS-49 / MAS-50).
//
// Design source: `docs/signup-designs/MasterOnboarding/lib/screens/
// setup_hub_screen.dart` — ported literally. Preview plumbing swapped:
// the local draft → the derived [setupHubProvider]; `Navigator` → go_router;
// the preview's task screens → the PRODUCTION weekly editor and service setup
// opened with `?from=setup` (a successful save pops `true` back here); the
// preview `BookingLinkCard(bookable: true)` → the production
// `BookingLinkCard` fed by `bookingLinksProvider` (copy/share promoted to
// `booking_link_actions.dart`, D8). Never claims search visibility (SRCH-30).
//
// Entry (D5/D6): from the registration «Готово» screen → `?entry=registration`
// (no back arrow, «Пізніше» while not bookable, system back leaves to the
// master profile). Pushed from elsewhere (665): back arrow, no «Пізніше».

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/hub_task_card.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import '../../../auth/presentation/auth_notifier.dart';
import '../../../booking_links/domain/booking_link.dart';
import '../../../booking_links/presentation/booking_link_actions.dart';
import '../../../booking_links/presentation/booking_link_setup_hints_provider.dart';
import '../../../booking_links/presentation/booking_links_provider.dart';
import '../../../booking_links/presentation/widgets/booking_link_card.dart';
import '../../domain/setup_hub.dart';
import 'setup_hub_provider.dart';
import 'master_hub_task_views.dart';

/// Ring bounds (preview `setup_hub_screen.dart`, the CODE wins over its
/// README): the ring takes the height the cards leave, clamped to 96..148 dp.
const double _kRingMin = 96;
const double _kRingMax = 148;

/// Ring diameter of the scroll fallback.
const double _kRingFallback = 112;

/// Below this body height the hub scrolls instead (ring [_kRingFallback]).
const double _kScrollBelowHeight = 540;

/// Height the body needs below the ring: the bookable worst case (link row
/// 72 + the required group header + four 60 dp cards + gaps + body padding).
const double _kRestHeight = 440;

/// Uniform gap between the task cards (preview `VelvetSpacing.sm + 2`).
const double _kCardGap = VelvetSpacing.sm + 2;

class SetupHubScreen extends ConsumerStatefulWidget {
  const SetupHubScreen({super.key, this.fromRegistration = false});

  /// Opened by the registration «Готово» screen (`?entry=registration`).
  final bool fromRegistration;

  @override
  ConsumerState<SetupHubScreen> createState() => _SetupHubScreenState();
}

class _SetupHubScreenState extends ConsumerState<SetupHubScreen> {
  String get _userId => ref.read(authProvider.select(authUserIdOrNull)) ?? '';

  void _leaveToProfile() => context.go(RouteNames.masterProfile);

  /// Opens [task]'s screen; on a successful save (`true` pop) refreshes the
  /// readiness the hub derives from (D4).
  Future<void> _open(HubTask task) async {
    final String route = switch (task) {
      HubTask.schedule => RouteNames.fromSetup(RouteNames.scheduleWeeklyEditor),
      HubTask.services => RouteNames.fromSetup(RouteNames.serviceSetup),
      // Phase 664 / 666 — the optional tasks («Фото» = avatar + portfolio).
      HubTask.photos => RouteNames.masterSetupPhotos,
      HubTask.about => RouteNames.masterEditPersonalFromSetup(
        RouteNames.setupSectionAbout,
      ),
    };
    final bool? saved = await context.pushOnce<bool>(route);
    if (!mounted || saved != true) return;
    // The hints notifier keeps its previous value across a refresh
    // (`allowPrevious`), and the cached link carries the old `bookable` flag.
    ref.invalidate(
      bookingLinkSetupHintsProvider(BookingLinkKind.master, '', _userId),
    );
    ref.invalidate(bookingLinksForAccountProvider);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final AsyncValue<SetupHubState> async = userId.isEmpty
        ? const AsyncLoading<SetupHubState>()
        : ref.watch(setupHubProvider(userId));
    final SetupHubState? hub = async.value;
    // `hasError` stays true on a retry that is already loading — only a
    // settled error shows the error state.
    final bool failed = async.hasError && !async.isLoading;

    final Widget body;
    if (failed) {
      final Object error = async.error ?? const UnknownFailure();
      body = ErrorState(
        key: const Key('hub-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () => ref.invalidate(setupHubProvider(userId)),
      );
    } else if (hub == null) {
      body = const Center(
        key: Key('hub-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    } else {
      body = _HubBody(state: hub, onOpen: _open);
    }

    final bool showLater = widget.fromRegistration && hub?.bookable != true;

    return PopScope(
      canPop: !widget.fromRegistration,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && widget.fromRegistration) _leaveToProfile();
      },
      child: Scaffold(
        backgroundColor: BrandColors.base,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              VelvetTopBar(
                title: l10n.setupHubTitle,
                backSemanticLabel: l10n.registerBackStep,
                onBack: widget.fromRegistration
                    ? null
                    : () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          _leaveToProfile();
                        }
                      },
                // Phase 666 (ruling g): «Пізніше» sits further right — the
                // bar's lg right inset is pulled back to xs (hit-testable,
                // unlike a Transform.translate).
                trailingEndInset: showLater ? VelvetSpacing.xs : null,
                trailing: showLater
                    ? TextButton(
                        key: const Key('hub-later'),
                        onPressed: _leaveToProfile,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: BrandColors.accentDeep,
                        ),
                        child: Text(
                          l10n.setupHubLater,
                          style: VelvetText.link(),
                        ),
                      )
                    : null,
              ),
              Expanded(child: body),
              if (hub != null) _HubCta(onPressed: _leaveToProfile),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubBody extends StatelessWidget {
  const _HubBody({required this.state, required this.onOpen});

  final SetupHubState state;
  final ValueChanged<HubTask> onOpen;

  List<Widget> _cards(AppLocalizations l10n, {required bool required}) {
    final List<HubTaskView> views = masterHubTaskViews(state, l10n);
    final List<HubTask> tasks = HubTask.values
        .where((HubTask t) => t.isRequired == required)
        .toList();
    return <Widget>[
      for (int i = 0; i < tasks.length; i++) ...<Widget>[
        if (i > 0) const SizedBox(height: _kCardGap),
        HubTaskCard(task: views[tasks[i].index], onTap: () => onOpen(tasks[i])),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Duration swap = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    // Larger system text makes the cards taller than the 60 dp the one-screen
    // fit is computed for: scroll instead of overflowing.
    final bool bigText = MediaQuery.textScalerOf(context).scale(16) > 18;
    final List<Widget> rest = <Widget>[
      const SizedBox(height: VelvetSpacing.sm),
      AnimatedSwitcher(
        duration: swap,
        // dim-decorative: status-block swap fade; 1 at rest
        transitionBuilder: (Widget c, Animation<double> a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(a),
            child: c,
          ),
        ),
        child: state.bookable
            ? const _BookableBlock(key: ValueKey<bool>(true))
            : _NotYetBlock(key: const ValueKey<bool>(false), state: state),
      ),
      const SizedBox(height: VelvetSpacing.sm + 4),
      HubGroupHeader(
        title: l10n.setupHubRequiredHeader,
        note: l10n.setupHubRequiredNote(state.requiredDone),
      ),
      ..._cards(l10n, required: true),
      // user 2026-12-16: no «Необов’язково» header and no group break — the
      // same gap as between cards.
      const SizedBox(height: _kCardGap),
      ..._cards(l10n, required: false),
    ];
    const EdgeInsets pad = EdgeInsets.fromLTRB(
      VelvetSpacing.lg,
      VelvetSpacing.sm,
      VelvetSpacing.lg,
      VelvetSpacing.sm,
    );
    Widget ring(double size) => Center(
      child: SetupRing(
        key: const Key('hub-ring'),
        segments: masterRingSegments(state),
        bookable: state.bookable,
        size: size,
        center: RingCenter(
          done: state.doneCount,
          total: HubTask.values.length,
          bookable: state.bookable,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        // ONE tree for both modes: crossing the threshold (rotation, text
        // scale, height) must not remount the ring and replay its arcs. The
        // Spacer fills spare height; content taller than the viewport scrolls.
        // Too short even for the smallest ring (or big text): fallback size.
        final bool compact = c.maxHeight < _kScrollBelowHeight || bigText;
        final double ringSize = compact
            ? _kRingFallback
            : math.max(
                _kRingMin,
                math.min(c.maxHeight - _kRestHeight, _kRingMax),
              );
        return CustomScrollView(
          key: const Key('hub-list'),
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: pad,
                child: Column(
                  key: const Key('hub-column'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // The ring is sized, not centred in leftover space — no
                    // air above or below it; spare height goes under the cards.
                    ring(ringSize),
                    ...rest,
                    const Spacer(),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Bottom CTA: one «Перейти до профілю» in every state (MAS-50). The task
/// cards are the only way into a task.
class _HubCta extends StatelessWidget {
  const _HubCta({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.sm,
        VelvetSpacing.lg,
        VelvetSpacing.md,
      ),
      child: NeumorphicButton(
        key: const Key('hub-profile'),
        label: l10n.setupHubCtaProfile,
        icon: Icons.person_outline_rounded,
        onPressed: onPressed,
      ),
    );
  }
}

/// One line under the ring while not bookable. The ring says «not yet»; this
/// line says what is left (user 2026-12-16: no «Ще не готово до записів»
/// title).
class _NotYetBlock extends StatelessWidget {
  const _NotYetBlock({super.key, required this.state});

  final SetupHubState state;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool scheduleOpen = !state.isDone(HubTask.schedule);
    final bool servicesOpen = !state.isDone(HubTask.services);
    final String what = scheduleOpen && servicesOpen
        ? l10n.setupHubNotReadyBoth
        : scheduleOpen
        ? l10n.setupHubNotReadySchedule
        : l10n.setupHubNotReadyServices;
    return Text(
      what,
      key: const Key('hub-status-body'),
      style: VelvetText.updateGateBody,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Bookable: the booking link as ONE compact 72 dp row (MAS-49). While the
/// link is loading or failed the block renders nothing.
class _BookableBlock extends ConsumerWidget {
  const _BookableBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final BookingLink? link = _masterLink(
      ref.watch(bookingLinksProvider).value,
    );
    if (link == null) return const SizedBox.shrink();
    return BookingLinkCard(
      key: const Key('hub-booking-link'),
      // The hub already holds the MAS-02 verdict; the cached link's
      // `bookable` flag can lag a just-saved task by one refetch.
      link: link.copyWith(bookable: true),
      compact: true,
      compactCaption: l10n.setupHubReadyTitle,
      onCopy: () => copyBookingLink(context, ref, link),
      onShare: () => shareBookingLink(context, ref, link),
    );
  }

  static BookingLink? _masterLink(BookingLinks? links) {
    if (links == null) return null;
    for (final BookingLink l in links.links) {
      if (l.kind == BookingLinkKind.master && !l.isRevoked && l.url != null) {
        return l;
      }
    }
    return null;
  }
}
