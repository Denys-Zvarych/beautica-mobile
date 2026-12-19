// Phase 669 — SALON_OWNER setup hub «Налаштування салону» (`/owner/setup`,
// SAL-57 / SAL-58).
//
// Design source: `docs/signup-designs/SalonOnboarding/lib/screens/
// setup_hub_screen.dart` — ported literally, structured like the shipped master
// hub (`master/presentation/setup/setup_hub_screen.dart`, phase 663): the same
// shared ring / card / header widgets (`lib/shared/widgets/setup_hub/`), five
// salon cards instead of four. Preview plumbing swapped: the local draft → the
// derived [salonSetupHubProvider]; `Navigator` → go_router; the preview
// weekly task screen → the PRODUCTION weekly editor opened with `?from=setup`
// (a successful save pops `true` back here); the preview `BookingLinkCard` →
// the production one fed by `bookingLinksProvider` (the SALON link). Never
// claims search visibility (SRCH-30).
//
// Opens ONCE, from the registration «Готово» screen (AUTH-95): no back arrow,
// system back goes to the salon home, «Пізніше» while not bookable, the bottom
// CTA «Перейти до салону» in every state. No setup card on the salon home.
//
// Services (670, SAL-57) opens the owner's MAIN services list
// (`/owner/master/services?from=setup`: no tab bar, intro on top, back returns
// here); Photos, About (671) and Team (672) are the hub's own pages
// (`/owner/setup/photos|about|team`).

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
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_body.dart';
import 'package:beautica_mobile/shared/widgets/velvet_top_bar.dart';

import '../../../auth/presentation/auth_notifier.dart';
import '../../../booking_links/domain/booking_link.dart';
import '../../../booking_links/presentation/booking_link_setup_hints_provider.dart';
import '../../../booking_links/presentation/booking_links_provider.dart';
import '../../../master/domain/master.dart';
import '../../../master/presentation/master_profile_notifier.dart';
import '../../../schedule/domain/schedule_scope.dart';
import '../../../services/presentation/service_catalogue_invalidation.dart';
import '../../domain/salon_setup_hub.dart';
import 'salon_hub_task_views.dart';
import 'salon_setup_hub_provider.dart';

/// Stable key of the hub's back control. The hub has NO back arrow (SAL-58 —
/// system back leaves to the salon home), so the key is only attached should a
/// back control ever be added; it exists so a test never invents one.
const Key salonHubBackKey = Key('salon-hub-back');

class SalonSetupHubScreen extends ConsumerStatefulWidget {
  const SalonSetupHubScreen({super.key});

  @override
  ConsumerState<SalonSetupHubScreen> createState() =>
      _SalonSetupHubScreenState();
}

class _SalonSetupHubScreenState extends ConsumerState<SalonSetupHubScreen> {
  bool _redirectedNoSalon = false;

  String get _userId => ref.read(authProvider.select(authUserIdOrNull)) ?? '';

  void _leaveToSalon() => context.go(RouteNames.salonHome);

  /// Opens [task]'s screen; on a successful save (`true` pop) refreshes the
  /// readiness the hub derives from (D8). Services is the exception: its list
  /// screen saves through the setup screen on top of it and pops with no result
  /// (a back arrow), so ANY return refreshes it.
  Future<void> _open(SalonHubTask task) async {
    // SAL-57 — Послуги opens the owner's OWN services LIST (`?from=setup`: no
    // tab bar, hub intro; adding goes through its setup screen). 671/672 —
    // Фото, Про салон and Команда are the hub's own pages.
    final Future<bool?> pushed = switch (task) {
      SalonHubTask.schedule => _pushSchedule(),
      SalonHubTask.services => context.pushOnce<bool>(
        RouteNames.fromSetup(RouteNames.ownerMasterServices),
      ),
      SalonHubTask.photos => context.pushOnce<bool>(
        RouteNames.ownerSetupPhotos,
      ),
      SalonHubTask.about => context.pushOnce<bool>(RouteNames.ownerSetupAbout),
      SalonHubTask.team => context.pushOnce<bool>(RouteNames.ownerSetupTeam),
    };
    final bool? saved = await pushed;
    if (!mounted) return;
    if (saved != true && task != SalonHubTask.services) return;
    // Фото / Про салон change only what the hub already WATCHES (the salon
    // management profile — a logo / cover upload patches it in place, a save
    // writes the merged salon — and the own master row for the avatar), so the
    // hub re-derives on its own and keeps its previous value meanwhile; they
    // never touch the booking-readiness the invalidations below refresh.
    // Команда: the page invalidated `salonInvitesProvider` itself after its
    // send (the hub watches it), and a cancel there patches that provider in
    // place — nothing for the hub to refresh.
    if (task == SalonHubTask.photos ||
        task == SalonHubTask.about ||
        task == SalonHubTask.team) {
      return;
    }
    if (task == SalonHubTask.services) {
      // The setup screen sits in its OWN owner-target scope, so its save
      // invalidated ITS catalogue instance, not the hub's. Refreshing the
      // hub's catalogue is enough for the hints: they watch it and rebuild
      // once it settles.
      invalidateMasterServiceCatalogues(ref);
    } else {
      // The hints notifier keeps its previous value across a refresh
      // (`allowPrevious`), and the cached link carries the old `bookable`
      // flag.
      ref.invalidate(
        bookingLinkSetupHintsProvider(BookingLinkKind.master, '', _userId),
      );
    }
    ref.invalidate(bookingLinksForAccountProvider);
  }

  Future<bool?> _pushSchedule() async {
    final Master? master = ref.read(masterProfileProvider).asData?.value;
    final String salonId = master?.salonId ?? '';
    if (master == null || salonId.isEmpty) return null;
    return context.pushOnce<bool>(
      RouteNames.fromSetup(
        RouteNames.salonManageStaffScheduleWeekly(salonId, master.id),
      ),
      extra: ScheduleScope.salonMaster(salonId: salonId, masterId: master.id),
    );
  }

  AsyncValue<SalonSetupHubState?> _watchHub(WidgetRef ref, String userId) =>
      userId.isEmpty
      ? const AsyncLoading<SalonSetupHubState?>()
      : ref.watch(salonSetupHubProvider(userId));

  /// The hub body: the ONLY part that follows every hub emission. The top bar
  /// and the CTA select just the one bit they need (a card refresh must not
  /// rebuild them).
  Widget _body(WidgetRef ref, String userId) {
    final AsyncValue<SalonSetupHubState?> async = _watchHub(ref, userId);
    final SalonSetupHubState? hub = async.value;
    // `hasError` stays true on a retry that is already loading — only a
    // settled error shows the error state.
    final bool failed = async.hasError && !async.isLoading;

    // D2: no primary salon (registration's POST /salons failed) → the salon
    // home resolver already handles that case.
    if (!failed && !async.isLoading && async.hasValue && hub == null) {
      if (!_redirectedNoSalon) {
        _redirectedNoSalon = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _leaveToSalon();
        });
      }
    }

    if (failed) {
      final Object error = async.error ?? const UnknownFailure();
      return ErrorState(
        key: const Key('salon-hub-error'),
        failure: error is Failure ? error : UnknownFailure(cause: error),
        onRetry: () => ref.invalidate(salonSetupHubProvider(userId)),
      );
    }
    if (hub == null) {
      return const Center(
        key: Key('salon-hub-loading'),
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
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _leaveToSalon();
      },
      child: Scaffold(
        backgroundColor: BrandColors.base,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              // Rebuilds only when «bookable» flips («Пізніше» shows while not).
              Consumer(
                builder: (BuildContext context, WidgetRef ref, Widget? _) {
                  final bool showLater = userId.isEmpty
                      ? true
                      : ref.watch(
                          salonSetupHubProvider(userId).select(
                            (AsyncValue<SalonSetupHubState?> a) =>
                                a.value?.bookable != true,
                          ),
                        );
                  return VelvetTopBar(
                    title: l10n.salonSetupHubTitle,
                    backSemanticLabel: l10n.registerBackStep,
                    backKey: salonHubBackKey,
                    // «Пізніше» sits further right — the bar's lg right inset
                    // is pulled back to xs (hit-testable, unlike a Transform).
                    titleWidget: setupHubLargeTextTitle(
                      context,
                      l10n.salonSetupHubTitle,
                      hasTrailing: showLater,
                    ),
                    trailingEndInset: showLater ? VelvetSpacing.xs : null,
                    trailing: showLater
                        ? TextButton(
                            key: const Key('salon-hub-later'),
                            onPressed: _leaveToSalon,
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
                        salonSetupHubProvider(userId).select(
                          (AsyncValue<SalonSetupHubState?> a) =>
                              a.value != null,
                        ),
                      );
                  if (!loaded) return const SizedBox.shrink();
                  return SetupHubCta(
                    key: const Key('salon-hub-to-salon'),
                    label: l10n.salonSetupHubCtaSalon,
                    icon: Icons.storefront_outlined,
                    onPressed: _leaveToSalon,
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

/// The hub body on the shared layout ([SetupHubBody]), five salon cards.
class _HubBody extends StatelessWidget {
  const _HubBody({required this.state, required this.onOpen});

  final SalonSetupHubState state;
  final ValueChanged<SalonHubTask> onOpen;

  List<HubTaskCard> _cards(List<HubTaskView> views, {required bool required}) {
    return <HubTaskCard>[
      for (final SalonHubTask t in SalonHubTask.values.where(
        (SalonHubTask t) => t.isRequired == required,
      ))
        HubTaskCard(task: views[t.index], onTap: () => onOpen(t)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    // Built ONCE per build, split into the two groups below.
    final List<HubTaskView> views = salonHubTaskViews(state, l10n);
    return SetupHubBody(
      keyPrefix: 'salon-hub',
      // Re-measured for 5 production 60 dp cards: body padding 16 + sm 8 + link
      // row 72 + caption under it (8 gap + ~16 line) + 12 + header 27 + 5x60 +
      // 4x10 = 499, + 2 slack. Ring = 102 dp at 360x740.
      restHeight: 501,
      ringSegments: salonRingSegments(state),
      bookable: state.bookable,
      doneCount: state.doneCount,
      totalCount: SalonHubTask.values.length,
      requiredNote: l10n.setupHubRequiredNote(state.requiredDone),
      requiredCards: _cards(views, required: true),
      optionalCards: _cards(views, required: false),
      bookableBlock: SetupHubBookableBlock(
        key: const ValueKey<bool>(true),
        kind: BookingLinkKind.salon,
        salonId: state.salonId,
        keyPrefix: 'salon-hub',
      ),
      notYetBlock: SetupHubNotYetBlock(
        key: const ValueKey<bool>(false),
        keyPrefix: 'salon-hub',
        scheduleOpen: !state.isDone(SalonHubTask.schedule),
        servicesOpen: !state.isDone(SalonHubTask.services),
        notReadyBoth: l10n.salonSetupHubNotReadyBoth,
        notReadySchedule: l10n.salonSetupHubNotReadySchedule,
        notReadyServices: l10n.salonSetupHubNotReadyServices,
      ),
    );
  }
}
