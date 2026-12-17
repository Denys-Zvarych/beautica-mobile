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
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/widgets/error_state.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/hub_task_card.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/large_text_scale.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_body.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import '../../../auth/presentation/auth_notifier.dart';
import '../../../booking_links/domain/booking_link.dart';
import '../../../booking_links/presentation/booking_link_setup_hints_provider.dart';
import '../../../booking_links/presentation/booking_links_provider.dart';
import '../../domain/setup_hub.dart';
import 'setup_hub_provider.dart';
import 'master_hub_task_views.dart';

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

  /// The hub body: the ONLY part that follows every hub emission. The top bar
  /// and the CTA select just the one bit they need (a card refresh must not
  /// rebuild them).
  Widget _body(WidgetRef ref, String userId) {
    final AsyncValue<SetupHubState> async = userId.isEmpty
        ? const AsyncLoading<SetupHubState>()
        : ref.watch(setupHubProvider(userId));
    final SetupHubState? hub = async.value;
    // `hasError` stays true on a retry that is already loading — only a
    // settled error shows the error state.
    final bool failed = async.hasError && !async.isLoading;
    if (failed) {
      final Object error = async.error ?? const UnknownFailure();
      return ErrorState(
        key: const Key('hub-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () => ref.invalidate(setupHubProvider(userId)),
      );
    }
    if (hub == null) {
      return const Center(
        key: Key('hub-loading'),
        child: CircularProgressIndicator(color: BrandColors.accent),
      );
    }
    return _HubBody(state: hub, onOpen: _open);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';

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
              // Rebuilds only when «bookable» flips («Пізніше» shows while not).
              Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? _) {
                  final bool notBookable = userId.isEmpty
                      ? true
                      : ref.watch(
                          setupHubProvider(userId).select(
                            (AsyncValue<SetupHubState> a) =>
                                a.value?.bookable != true,
                          ),
                        );
                  final bool showLater = widget.fromRegistration && notBookable;
                  return VelvetTopBar(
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
                    titleWidget: setupHubLargeTextTitle(
                      context,
                      l10n.setupHubTitle,
                      hasTrailing: showLater,
                    ),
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
                  );
                },
              ),
              Expanded(
                child: Consumer(
                  builder: (BuildContext context, WidgetRef ref, Widget? _) =>
                      _body(ref, userId),
                ),
              ),
              // Rebuilds only when the hub first has a value.
              Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? _) {
                  final bool loaded =
                      userId.isNotEmpty &&
                      ref.watch(
                        setupHubProvider(userId).select(
                          (AsyncValue<SetupHubState> a) => a.value != null,
                        ),
                      );
                  if (!loaded) return const SizedBox.shrink();
                  return SetupHubCta(
                    key: const Key('hub-profile'),
                    label: l10n.setupHubCtaProfile,
                    icon: Icons.person_outline_rounded,
                    onPressed: _leaveToProfile,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The hub body on the shared layout ([SetupHubBody]).
class _HubBody extends StatelessWidget {
  const _HubBody({required this.state, required this.onOpen});

  final SetupHubState state;
  final ValueChanged<HubTask> onOpen;

  List<HubTaskCard> _cards(List<HubTaskView> views, {required bool required}) {
    return <HubTaskCard>[
      for (final HubTask t in HubTask.values.where(
        (HubTask t) => t.isRequired == required,
      ))
        HubTaskCard(task: views[t.index], onTap: () => onOpen(t)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Built ONCE per build, split into the two groups below.
    final List<HubTaskView> views = masterHubTaskViews(state, l10n);
    return SetupHubBody(
      ringSegments: masterRingSegments(state),
      bookable: state.bookable,
      doneCount: state.doneCount,
      totalCount: HubTask.values.length,
      requiredNote: l10n.setupHubRequiredNote(state.requiredDone),
      requiredCards: _cards(views, required: true),
      optionalCards: _cards(views, required: false),
      bookableBlock: const SetupHubBookableBlock(key: ValueKey<bool>(true)),
      notYetBlock: SetupHubNotYetBlock(
        key: const ValueKey<bool>(false),
        scheduleOpen: !state.isDone(HubTask.schedule),
        servicesOpen: !state.isDone(HubTask.services),
        notReadyBoth: l10n.setupHubNotReadyBoth,
        notReadySchedule: l10n.setupHubNotReadySchedule,
        notReadyServices: l10n.setupHubNotReadyServices,
      ),
    );
  }
}
