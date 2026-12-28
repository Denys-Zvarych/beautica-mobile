// Phase 752 — geometric probes for the floating bottom bar: where the pill is
// on every pumped frame, what a tap around it reaches, and whether the page's
// last content scrolls clear of the bar. No animation duration is asserted:
// the invariant "the pill never moves" holds on every frame or it does not.

import 'package:beautica_mobile/features/shell/presentation/widgets/client_bottom_nav.dart';
import 'package:beautica_mobile/shared/widgets/nav_selection_capsule.dart';
import 'package:beautica_mobile/shared/widgets/salon_bottom_nav.dart';
import 'package:beautica_mobile/shared/widgets/velvet_bottom_nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The painted pill (its lit edge; the client's disc paints its own in front).
final Finder _pill = find.byWidgetPredicate(
  (Widget w) => w is CustomPaint && w.painter is NavRimPainter,
);

Size _screen(WidgetTester tester) =>
    tester.view.physicalSize / tester.view.devicePixelRatio;

/// Every pill on screen right now (two during a page transition).
List<Rect> pillRects(WidgetTester tester) {
  final Rect screen = Offset.zero & _screen(tester);
  return <Rect>[
    for (final Element e in _pill.evaluate())
      if (e.renderObject case final RenderBox box when box.hasSize)
        box.localToGlobal(Offset.zero) & box.size,
  ].where(screen.overlaps).toList();
}

bool _same(Rect a, Rect b) =>
    (a.left - b.left).abs() < 0.01 &&
    (a.top - b.top).abs() < 0.01 &&
    (a.right - b.right).abs() < 0.01 &&
    (a.bottom - b.bottom).abs() < 0.01;

/// The one pill of the settled page.
Rect restingPill(WidgetTester tester) {
  final List<Rect> rects = pillRects(tester);
  expect(rects, isNotEmpty, reason: 'no bottom bar on screen');
  for (final Rect r in rects) {
    expect(_same(r, rects.first), isTrue, reason: '$rects');
  }
  return rects.first;
}

/// Samples [frames] frames of 16 ms and requires a pill on every
/// one of them, each at [rest].
Future<void> expectPillStill(
  WidgetTester tester,
  Rect rest, {
  required String what,
  int frames = 32,
}) async {
  for (int i = 0; i < frames; i++) {
    // fixed-wait-ok: samples one frame of the tab switch
    await tester.pump(const Duration(milliseconds: 16));
    final List<Rect> rects = pillRects(tester);
    expect(rects, isNotEmpty, reason: '$what, frame $i: the bar is gone');
    for (final Rect r in rects) {
      expect(
        _same(r, rest),
        isTrue,
        reason: '$what, frame $i: the pill moved from $rest to $r',
      );
    }
  }
}

/// The bar of the current page (the client's starts at its raised disc).
final Finder _bar = find.byWidgetPredicate(
  (Widget w) =>
      w is ClientBottomNav || w is SalonBottomNav || w is VelvetBottomNavBar,
);

/// The vertical scrollable of the current page that reaches the screen's bottom
/// edge, i.e. runs behind the bar. A short page's scroll view fills it too.
Element? _pageScrollable(WidgetTester tester) {
  final double height = _screen(tester).height;
  for (final Element e
      in find
          .byWidgetPredicate(
            (Widget w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          // Left of centre: the board's grid is wider than the screen.
          .hitTestable(at: const Alignment(-0.9, 0))
          .evaluate()) {
    final RenderBox box = e.renderObject! as RenderBox;
    if ((box.localToGlobal(Offset.zero) & box.size).bottom >= height - 0.01) {
      return e;
    }
  }
  return null;
}

/// What of [page] is on screen: its box cut by every scroll viewport above it
/// (the salon board's grid is wider than the screen and scrolls sideways).
Rect _visibleRect(WidgetTester tester, Element page) {
  Rect rectOf(Element e) {
    final RenderBox box = e.renderObject! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Rect visible = rectOf(page).intersect(Offset.zero & _screen(tester));
  page.visitAncestorElements((Element a) {
    if (a.widget is Scrollable) visible = visible.intersect(rectOf(a));
    return true;
  });
  return visible;
}

/// The path of a hit inside the page runs through its scrollable's render
/// object (ancestors of the hit target are always in the path).
bool _hitsPage(WidgetTester tester, Element page, Offset at) => tester
    .hitTestOnBinding(at)
    .path
    .any((HitTestEntry e) => identical(e.target, page.renderObject));

/// A tap beside the pill and one below it (in the system strip) reach the
/// page's scrollable. [besideRight]: the salon board's left gutter is its fixed
/// hour ruler, so the tap beside the pill goes to the right of it.
void expectPageTappableAroundPill(
  WidgetTester tester, {
  required String what,
  bool besideRight = false,
}) {
  final Rect pill = restingPill(tester);
  final Element? page = _pageScrollable(tester);
  expect(
    page,
    isNotNull,
    reason: '$what: no page scrollable runs behind the bar',
  );
  // The middle of the strip between the pill's edge and the page's own edge.
  final Rect area = _visibleRect(tester, page!);
  final double strip = besideRight
      ? area.right - pill.right
      : pill.left - area.left;
  expect(
    strip,
    greaterThan(1),
    reason: '$what: no page beside the pill ($area, pill $pill)',
  );
  final Offset beside = Offset(
    besideRight ? pill.right + strip / 2 : pill.left - strip / 2,
    pill.center.dy,
  );
  final Offset below = Offset(pill.center.dx, _screen(tester).height - 4);
  expect(
    _hitsPage(tester, page, beside),
    isTrue,
    reason: '$what: beside $beside',
  );
  expect(_hitsPage(tester, page, below), isTrue, reason: '$what: below $below');
}

/// Scrolls the page to its very end (if it scrolls at all): its lowest text /
/// icon ends above the bar (above the raised disc for the client).
Future<void> expectLastItemClearOfBar(
  WidgetTester tester, {
  required String what,
}) async {
  final Element? page = _pageScrollable(tester);
  expect(page, isNotNull, reason: '$what: no page scrollable behind the bar');
  // A short page has no extent; the geometry below still proves it clear.
  final ScrollPosition position =
      ((page! as StatefulElement).state as ScrollableState).position;
  // Lazy lists estimate their extent until the tail is built.
  for (int i = 0; i < 3; i++) {
    position.jumpTo(position.maxScrollExtent);
    // fixed-wait-ok: one layout pass for the newly built tail
    await tester.pump(const Duration(milliseconds: 300));
  }
  final Finder content = find.descendant(
    of: find.byElementPredicate((Element e) => identical(e, page)),
    matching: find.byType(RichText),
  );
  double lowest = 0;
  for (final Element e in content.evaluate()) {
    final RenderBox box = e.renderObject! as RenderBox;
    final double bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
    if (bottom > lowest) lowest = bottom;
  }
  expect(lowest, greaterThan(0), reason: '$what: no content found');
  expect(
    lowest,
    lessThanOrEqualTo(tester.getRect(_bar.last).top),
    reason: '$what: the last item stays under the bar',
  );
}
