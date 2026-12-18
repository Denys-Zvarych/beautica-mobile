// Phase 663 (D9) — the setup hub's progress ring, promoted to `shared/` in
// phase 668 so the master and salon hubs share one copy. Ported literally from
// `docs/signup-designs/MasterOnboarding/lib/widgets/setup_hub_widgets.dart`
// (`SetupRing` + `RingCenter`), fed by role-neutral [SetupRingSegment]s.
//
// A raised disc → recessed groove ([NeumorphicInset]) → raised centre disc.
// One arc segment per task lives in the groove, clockwise from 12 o'clock.
// Undone slots differ (required heavier, optional thinner); every DONE part is
// drawn identically — thick, one mocha gradient shared across the whole ring.
// A segment fills 0 / 0.5 / 1 (phase 666: «Фото» is half full with one
// of its two parts done). Each segment fills with its own
// implicit tween (620 + i × 110 ms, easeOutCubic), so returning from a task
// animates exactly the segment that changed. No animation when the platform
// asks for reduced motion.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:beautica_mobile/core/theme/brand_colors.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/core/theme/velvet_text.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';

import 'setup_hub_view.dart';

class SetupRing extends StatelessWidget {
  const SetupRing({
    super.key,
    required this.segments,
    required this.size,
    this.center,
    this.bookable = false,
  });

  final List<SetupRingSegment> segments;
  final double size;
  final Widget? center;

  /// Selects the «ready» announcement instead of the progress one.
  final bool bookable;

  static const double _gapDeg = 9;

  /// Fill stroke (× groove) of every done part, required or optional.
  static const double _doneStrokeFactor = 0.56;

  /// Sweep of one arc for [count] segments, in degrees (gap excluded).
  static double sweepDegFor(int count) => (360 - _gapDeg * count) / count;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final double rim = size * 0.07;
    final double groove = size * 0.13;
    final double grooveDiameter = size - rim * 2;
    final double innerDiameter = grooveDiameter - groove * 2;
    final double seg = sweepDegFor(segments.length);
    final int done = segments.where((SetupRingSegment s) => s.fill >= 1).length;

    return Semantics(
      // One announcement for the whole ring — the centre's «N з 4 виконано»
      // would only repeat it.
      excludeSemantics: true,
      label: bookable
          ? l10n.setupHubRingSemanticsReady(done, segments.length)
          : l10n.setupHubRingSemantics(done, segments.length),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            // Static layers: the extruded shadows must not re-rasterise on
            // every arc-tween frame.
            RepaintBoundary(
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: BrandColors.base,
                      shape: BoxShape.circle,
                      boxShadow: size > 100
                          ? VelvetShadows.extrudedCard
                          : VelvetShadows.extrudedSmall,
                    ),
                  ),
                  SizedBox(
                    width: grooveDiameter,
                    height: grooveDiameter,
                    child: NeumorphicInset(
                      radius: grooveDiameter / 2,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
            // Own layer: the tweening arcs repaint every frame without
            // re-rasterising the centre disc's blur shadow.
            RepaintBoundary(
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  for (int i = 0; i < segments.length; i++)
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: segments[i].fill),
                      duration: reduceMotion
                          ? Duration.zero
                          : Duration(milliseconds: 620 + i * 110),
                      curve: Curves.easeOutCubic,
                      builder: (BuildContext context, double t, Widget? _) =>
                          CustomPaint(
                            size: Size.square(grooveDiameter),
                            painter: _SegmentPainter(
                              startDeg: -90 + _gapDeg / 2 + i * (seg + _gapDeg),
                              sweepDeg: seg,
                              fill: t,
                              required: segments[i].required,
                              radius: (grooveDiameter - groove) / 2,
                              stroke: groove * _doneStrokeFactor,
                              slotStroke:
                                  groove *
                                  (segments[i].required ? 0.56 : 0.38) *
                                  0.42,
                            ),
                          ),
                    ),
                ],
              ),
            ),
            Container(
              width: innerDiameter,
              height: innerDiameter,
              decoration: const BoxDecoration(
                color: BrandColors.base,
                shape: BoxShape.circle,
                boxShadow: VelvetShadows.extrudedSmall,
              ),
              alignment: Alignment.center,
              child: center,
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentPainter extends CustomPainter {
  _SegmentPainter({
    required this.startDeg,
    required this.sweepDeg,
    required this.fill,
    required this.required,
    required this.radius,
    required this.stroke,
    required this.slotStroke,
  });

  final double startDeg;
  final double sweepDeg;
  final double fill;
  final bool required;
  final double radius;
  final double stroke;
  final double slotStroke;

  // Same rect for every segment's painter, so all done parts sample ONE
  // gradient and an all-done ring reads as a single continuous fill.
  static const LinearGradient _doneGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[BrandColors.accentLatte, BrandColors.accentDeep],
  );

  static double _rad(double d) => d * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect r = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radius,
    );
    // Slot — always visible so the 4 parts read before anything is done.
    canvas.drawArc(
      r,
      _rad(startDeg),
      _rad(sweepDeg),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = slotStroke
        ..color = BrandColors.faint.withValues(alpha: required ? 0.75 : 0.5),
    );
    if (fill <= 0.001) return;
    canvas.drawArc(
      r,
      _rad(startDeg),
      _rad(sweepDeg * fill),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke
        ..shader = _doneGradient.createShader(r),
    );
  }

  @override
  bool shouldRepaint(_SegmentPainter old) =>
      old.fill != fill ||
      old.radius != radius ||
      old.stroke != stroke ||
      old.slotStroke != slotStroke ||
      old.startDeg != startDeg ||
      old.sweepDeg != sweepDeg ||
      old.required != required;
}

/// Ring centre: «2 з 4» while setting up, a mocha check disc once bookable.
class RingCenter extends StatelessWidget {
  const RingCenter({
    super.key,
    required this.done,
    required this.total,
    required this.bookable,
    this.large = true,
  });

  final int done;
  final int total;
  final bool bookable;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutBack,
      transitionBuilder: (Widget c, Animation<double> a) => ScaleTransition(
        scale: a,
        // dim-decorative: ring-centre swap fade; 1 at rest
        child: FadeTransition(opacity: a, child: c),
      ),
      child: bookable
          ? Container(
              key: const ValueKey<String>('ready'),
              // 52 (preview) so the disc fits the 96 dp ring's centre.
              width: large ? 52 : 28,
              height: large ? 52 : 28,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    BrandColors.accentLatte,
                    BrandColors.accentDeep,
                  ],
                ),
                boxShadow: VelvetShadows.extrudedButtonAccent,
              ),
              child: Icon(
                Icons.event_available_rounded,
                size: large ? 26 : 15,
                color: BrandColors.white,
              ),
            )
          : large
          // R4: at large text the count + caption scale DOWN to the ring's
          // inner disc (never clip); at 1.0 the content already fits, so the
          // FittedBox is an identity.
          ? FittedBox(
              key: const ValueKey<String>('count'),
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    l10n.setupHubRingCount(done, total),
                    maxLines: 1,
                    softWrap: false,
                    style: VelvetText.statValue(),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.setupHubRingCaption,
                    maxLines: 1,
                    softWrap: false,
                    style: VelvetText.label(),
                  ),
                ],
              ),
            )
          : Text(
              '$done',
              key: const ValueKey<String>('count-s'),
              style: VelvetText.subheading(),
            ),
    );
  }
}
