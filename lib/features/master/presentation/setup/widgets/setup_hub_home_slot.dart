// Phase 665 (D2/D3/D6) — the master home's setup-card slot (MAS-52).
//
// Owns the visibility rule so [SetupHubCompactCard] stays a pure drawing:
//   show = hub loaded  AND  not all five done  AND  (not bookable  OR  not hidden)
// While the hub loads, or on error, NOTHING renders (no skeleton, no error
// card). While the hidden flag is still being read and the master IS bookable
// the card also waits (no flash-then-vanish). A not-bookable master always
// sees the card — the required tasks (MAS-02) cannot be hidden.
//
// «Сховати» writes the per-user flag; the card then shrinks and fades out
// (280 ms; instantly under `disableAnimations`). It APPEARS instantly — no
// layout shift on the landing tab at cold start (R12).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:beautica_mobile/core/navigation/single_flight.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/routing/route_names.dart';

import '../../../../auth/presentation/auth_notifier.dart';
import '../../../data/setup_hub_hidden_store.dart';
import '../../../domain/setup_hub.dart';
import '../setup_hub_provider.dart';
import 'setup_hub_compact_card.dart';

class SetupHubHomeSlot extends ConsumerWidget {
  const SetupHubHomeSlot({super.key});

  static const Duration _outDuration = Duration(milliseconds: 280);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String userId =
        ref.watch(authProvider.select(authUserIdOrNull)) ?? '';
    final SetupHubState? hub = userId.isEmpty
        ? null
        : ref.watch(setupHubProvider(userId)).value;
    final bool? hidden = userId.isEmpty
        ? null
        : ref.watch(setupHubHiddenProvider(userId)).value;

    final SetupHubState? shown =
        hub != null && !hub.complete && (!hub.bookable || hidden == false)
        ? hub
        : null;
    final Duration duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _outDuration;

    final Widget content = shown != null
        ? Padding(
            key: const ValueKey<String>('setup-hub-slot-card'),
            padding: const EdgeInsets.only(top: VelvetSpacing.lg),
            child: SetupHubCompactCard(
              state: shown,
              onOpen: () => context.pushOnce<void>(RouteNames.masterSetup),
              onHide: () =>
                  ref.read(setupHubHiddenProvider(userId).notifier).hide(),
            ),
          )
        : const SizedBox.shrink(key: ValueKey<String>('setup-hub-slot-off'));
    // Reduced motion: no animated wrappers at all. Otherwise ONE switcher: the
    // incoming child is instant (zero duration), only the outgoing child
    // shrinks + fades over [_outDuration].
    if (duration == Duration.zero) return content;
    return AnimatedSwitcher(
      duration: Duration.zero,
      reverseDuration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeOutCubic,
      // Same wiring as `SizeTransition` (top-start aligned height factor), but
      // ONE stable structure: only the clip toggles. A bare-at-rest card swapped
      // for a wrapper at exit start would remount the card and restart its ring
      // arcs from empty; the clip is off at rest so the neumorphic shadow is
      // not cut.
      transitionBuilder: (Widget child, Animation<double> animation) =>
          AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (BuildContext _, Widget? settled) => ClipRect(
              clipBehavior: animation.isCompleted ? Clip.none : Clip.hardEdge,
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: math.max(animation.value, 0.0),
                // dim-decorative: exit fade only; opacity is 1 at rest, no disabled-state dim
                child: FadeTransition(opacity: animation, child: settled),
              ),
            ),
          ),
      layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
        alignment: Alignment.topCenter,
        children: <Widget>[...previous, ?current],
      ),
      child: content,
    );
  }
}
