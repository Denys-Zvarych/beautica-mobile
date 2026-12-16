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
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import '../../../auth/presentation/auth_notifier.dart';
import '../../../booking_links/domain/booking_link.dart';
import '../../../booking_links/presentation/booking_link_actions.dart';
import '../../../booking_links/presentation/booking_link_setup_hints_provider.dart';
import '../../../booking_links/presentation/booking_links_provider.dart';
import '../../../booking_links/presentation/widgets/booking_link_card.dart';
import '../../domain/setup_hub.dart';
import 'setup_hub_provider.dart';
import 'widgets/hub_task_card.dart';
import 'widgets/setup_ring.dart';

/// Hub ring diameter (preview `size: 196`).
const double _kRingSize = 196;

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
      // Phase 664 — the optional tasks.
      HubTask.photo => RouteNames.masterEditPersonalFromSetup(
        RouteNames.setupSectionPhoto,
      ),
      HubTask.about => RouteNames.masterEditPersonalFromSetup(
        RouteNames.setupSectionAbout,
      ),
      HubTask.portfolio => RouteNames.masterSetupPortfolio,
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
                trailing: widget.fromRegistration && hub?.bookable != true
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
              if (hub != null) _HubCta(state: hub, onOpen: _open),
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

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Duration swap = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    return ListView(
      key: const Key('hub-list'),
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.lg,
        VelvetSpacing.lg,
        VelvetSpacing.xl,
      ),
      children: <Widget>[
        Center(
          child: SetupRing(
            key: const Key('hub-ring'),
            state: state,
            size: _kRingSize,
            center: RingCenter(state: state),
          ),
        ),
        const SizedBox(height: VelvetSpacing.lg),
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
              ? _BookableBlock(key: const ValueKey<bool>(true), state: state)
              : _NotYetBlock(key: const ValueKey<bool>(false), state: state),
        ),
        const SizedBox(height: VelvetSpacing.xl),
        HubGroupHeader(
          title: l10n.setupHubRequiredHeader,
          note: l10n.setupHubRequiredNote(state.requiredDone),
        ),
        for (final HubTask t in HubTask.values.where(
          (HubTask t) => t.isRequired,
        )) ...<Widget>[
          HubTaskCard(task: t, state: state, onTap: () => onOpen(t)),
          const SizedBox(height: VelvetSpacing.md),
        ],
        const SizedBox(height: VelvetSpacing.lg),
        HubGroupHeader(
          title: l10n.setupHubOptionalHeader,
          note: l10n.setupHubOptionalNote,
        ),
        for (final HubTask t in HubTask.values.where(
          (HubTask t) => !t.isRequired,
        )) ...<Widget>[
          HubTaskCard(task: t, state: state, onTap: () => onOpen(t)),
          const SizedBox(height: VelvetSpacing.md),
        ],
      ],
    );
  }
}

/// Bottom CTA: the next open required task while not bookable, else the
/// calendar.
class _HubCta extends StatelessWidget {
  const _HubCta({required this.state, required this.onOpen});

  final SetupHubState state;
  final ValueChanged<HubTask> onOpen;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final HubTask? nextRequired = state.bookable ? null : state.next;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.sm,
        VelvetSpacing.lg,
        VelvetSpacing.md,
      ),
      child: nextRequired != null
          ? NeumorphicButton(
              key: const Key('hub-next'),
              label: nextRequired == HubTask.schedule
                  ? l10n.setupHubCtaSchedule
                  : l10n.setupHubCtaServices,
              onPressed: () => onOpen(nextRequired),
            )
          : NeumorphicButton(
              key: const Key('hub-calendar'),
              label: l10n.setupHubCtaCalendar,
              icon: Icons.calendar_month_rounded,
              onPressed: () => context.go(RouteNames.masterSchedule),
            ),
    );
  }
}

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
    return Column(
      children: <Widget>[
        Text(
          l10n.setupHubNotReadyTitle,
          key: const Key('hub-status-title'),
          style: VelvetText.subheadingWizard15,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: VelvetSpacing.sm),
        Text(
          what,
          key: const Key('hub-status-body'),
          style: VelvetText.body(),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _BookableBlock extends ConsumerWidget {
  const _BookableBlock({super.key, required this.state});

  final SetupHubState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // While the link is loading or failed the block renders without the card.
    final BookingLink? link = _masterLink(
      ref.watch(bookingLinksProvider).value,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          state.complete ? l10n.setupHubAllDoneTitle : l10n.setupHubReadyTitle,
          key: const Key('hub-status-title'),
          style: VelvetText.subheadingWizard15.copyWith(
            color: BrandColors.accentDeep,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: VelvetSpacing.sm),
        Text(
          l10n.setupHubReadyBody,
          key: const Key('hub-status-body'),
          style: VelvetText.body(),
          textAlign: TextAlign.center,
        ),
        if (link != null) ...<Widget>[
          const SizedBox(height: VelvetSpacing.lg),
          BookingLinkCard(
            key: const Key('hub-booking-link'),
            // The hub already holds the MAS-02 verdict; the cached link's
            // `bookable` flag can lag a just-saved task by one refetch.
            link: link.copyWith(bookable: true),
            onCopy: () => copyBookingLink(context, ref, link),
            onShare: () => shareBookingLink(context, ref, link),
          ),
        ],
      ],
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
