// Promoted (REUSE-FIRST) from the private `_HubBody` / `_HubCta` /
// `_NotYetBlock` / `_BookableBlock` of
// `features/master/presentation/setup/setup_hub_screen.dart` (phase 663), so the
// INDEPENDENT_MASTER hub and the SALON_OWNER hub (phase 669) share ONE layout:
// ring + status block + required group + optional cards + bottom CTA.
//
// Role-neutral: the caller supplies the ring segments, the pre-built task cards
// and the copy. Defaults reproduce the master hub 1:1 (keys `hub-*`, rest height
// 440); the salon hub passes `keyPrefix: 'salon-hub'` and `restHeight: 485`.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/booking_links/domain/booking_link.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_link_actions.dart';
import 'package:beautica_mobile/features/booking_links/presentation/booking_links_provider.dart';
import 'package:beautica_mobile/features/booking_links/presentation/widgets/booking_link_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/hub_task_card.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/large_text_scale.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_hub_view.dart';
import 'package:beautica_mobile/shared/widgets/setup_hub/setup_ring.dart';

/// Ring bounds (preview `setup_hub_screen.dart`, the CODE wins over its
/// README): the ring takes the height the cards leave, clamped to 96..148 dp.
const double _kRingMin = 96;
const double _kRingMax = 148;

/// Ring diameter of the scroll fallback.
const double _kRingFallback = 112;

/// Below this body height the hub scrolls instead (ring [_kRingFallback]).
const double _kScrollBelowHeight = 540;

/// Default height the body needs below the ring (master hub: the bookable worst
/// case — link row 72 + required header + four 60 dp cards + gaps + padding).
const double kSetupHubRestHeight = 440;

/// Uniform gap between the task cards (preview `VelvetSpacing.sm + 2`).
const double _kCardGap = VelvetSpacing.sm + 2;

class SetupHubBody extends StatelessWidget {
  const SetupHubBody({
    super.key,
    required this.ringSegments,
    required this.bookable,
    required this.doneCount,
    required this.totalCount,
    required this.requiredNote,
    required this.requiredCards,
    required this.optionalCards,
    required this.bookableBlock,
    required this.notYetBlock,
    this.keyPrefix = 'hub',
    this.restHeight = kSetupHubRestHeight,
  });

  final List<SetupRingSegment> ringSegments;
  final bool bookable;
  final int doneCount;
  final int totalCount;

  /// «N з M» note of the required group header.
  final String requiredNote;
  final List<HubTaskCard> requiredCards;
  final List<HubTaskCard> optionalCards;

  /// Shown while [bookable] (a [SetupHubBookableBlock]).
  final Widget bookableBlock;

  /// Shown while not [bookable] (a [SetupHubNotYetBlock]).
  final Widget notYetBlock;

  /// Prefix of the stable keys: `<prefix>-ring`, `-list`, `-column`.
  final String keyPrefix;

  /// Height the body needs below the ring (see [kSetupHubRestHeight]).
  final double restHeight;

  List<Widget> _spaced(List<HubTaskCard> cards) => <Widget>[
    for (int i = 0; i < cards.length; i++) ...<Widget>[
      if (i > 0) const SizedBox(height: _kCardGap),
      cards[i],
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Duration swap = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    // Larger system text makes the cards taller than the 60 dp the one-screen
    // fit is computed for: scroll instead of overflowing.
    final bool bigText = isLargeTextScale(context);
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
        child: bookable ? bookableBlock : notYetBlock,
      ),
      const SizedBox(height: VelvetSpacing.sm + 4),
      HubGroupHeader(title: l10n.setupHubRequiredHeader, note: requiredNote),
      ..._spaced(requiredCards),
      // user 2026-12-16: no «Необов’язково» header and no group break — the
      // same gap as between cards.
      const SizedBox(height: _kCardGap),
      ..._spaced(optionalCards),
    ];
    const EdgeInsets pad = EdgeInsets.fromLTRB(
      VelvetSpacing.lg,
      VelvetSpacing.sm,
      VelvetSpacing.lg,
      VelvetSpacing.sm,
    );
    Widget ring(double size) => Center(
      child: SetupRing(
        key: Key('$keyPrefix-ring'),
        segments: ringSegments,
        bookable: bookable,
        size: size,
        center: RingCenter(
          done: doneCount,
          total: totalCount,
          bookable: bookable,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        // ONE tree for both modes: crossing the threshold (rotation, text
        // scale, height) must not remount the ring and replay its arcs. The
        // Spacer fills spare height; content taller than the viewport scrolls.
        // Too short even for the smallest ring (or big text): fallback size.
        // The 96 dp ring only fits when the body holds [restHeight] + ring; a
        // taller body (the salon hub's five cards) therefore scrolls earlier
        // than the 540 dp floor. The master hub's 440 + 96 stays under 540.
        final bool compact =
            c.maxHeight <
                math.max(_kScrollBelowHeight, restHeight + _kRingMin) ||
            bigText;
        final double ringSize = compact
            ? _kRingFallback
            : math.max(
                _kRingMin,
                math.min(c.maxHeight - restHeight, _kRingMax),
              );
        return CustomScrollView(
          key: Key('$keyPrefix-list'),
          physics: const BouncingScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: pad,
                child: Column(
                  key: Key('$keyPrefix-column'),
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

/// Bottom CTA: one button in every state; the caller's [key] and copy.
class SetupHubCta extends StatelessWidget {
  const SetupHubCta({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        VelvetSpacing.lg,
        VelvetSpacing.sm,
        VelvetSpacing.lg,
        VelvetSpacing.md,
      ),
      child: NeumorphicButton(label: label, icon: icon, onPressed: onPressed),
    );
  }
}

/// One line under the ring while not bookable. The ring says «not yet»; this
/// line says what is left (user 2026-12-16: no «Ще не готово до записів»
/// title).
class SetupHubNotYetBlock extends StatelessWidget {
  const SetupHubNotYetBlock({
    super.key,
    required this.scheduleOpen,
    required this.servicesOpen,
    required this.notReadyBoth,
    required this.notReadySchedule,
    required this.notReadyServices,
    this.keyPrefix = 'hub',
  });

  final bool scheduleOpen;
  final bool servicesOpen;
  final String notReadyBoth;
  final String notReadySchedule;
  final String notReadyServices;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final String what = scheduleOpen && servicesOpen
        ? notReadyBoth
        : scheduleOpen
        ? notReadySchedule
        : notReadyServices;
    return Text(
      what,
      key: Key('$keyPrefix-status-body'),
      style: VelvetText.updateGateBody,
      textAlign: TextAlign.center,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Bookable: the booking link of [kind] as ONE compact 72 dp row (MAS-49) under its caption. While
/// the link is loading or failed the block renders nothing.
class SetupHubBookableBlock extends ConsumerWidget {
  const SetupHubBookableBlock({
    super.key,
    this.kind = BookingLinkKind.master,
    this.keyPrefix = 'hub',
    this.salonId,
  });

  final BookingLinkKind kind;
  final String keyPrefix;

  /// When set, only the link of THIS salon matches (the salon hub shows the
  /// primary salon's link, SAL-57); `null` keeps the first-active behaviour.
  final String? salonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final BookingLink? link = _link(ref.watch(bookingLinksProvider).value);
    if (link == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: VelvetSpacing.md),
          child: Text(
            l10n.setupHubReadyTitle,
            key: Key('$keyPrefix-booking-link-caption'),
            style: VelvetText.label(),
          ),
        ),
        const SizedBox(height: VelvetSpacing.sm),
        BookingLinkCard(
          key: Key('$keyPrefix-booking-link'),
          // The hub already holds the MAS-02 verdict; the cached link's
          // `bookable` flag can lag a just-saved task by one refetch.
          link: link.copyWith(bookable: true),
          compact: true,
          showCompactCaption: false,
          onCopy: () => copyBookingLink(context, ref, link),
          onShare: () => shareBookingLink(context, ref, link),
        ),
      ],
    );
  }

  BookingLink? _link(BookingLinks? links) {
    if (links == null) return null;
    for (final BookingLink l in links.links) {
      if (l.kind == kind &&
          !l.isRevoked &&
          l.url != null &&
          (salonId == null || l.salonId == salonId)) {
        return l;
      }
    }
    return null;
  }
}
