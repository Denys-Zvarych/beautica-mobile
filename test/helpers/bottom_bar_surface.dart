// A screen pumped on its own, under the bottom padding it inherits from the
// CLIENT shell (`Scaffold.extendBody`: the floating nav's slot).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const Size kBottomBarSurface = Size(400, 800);

/// Well over any page's own bottom gap, so a lost inset cannot hide inside it.
const double kBottomBarSlot = 120;

/// The y everything must end at or above.
final double kBottomBarTop = kBottomBarSurface.height - kBottomBarSlot;

/// Call BEFORE pumping.
void useBottomBarSurface(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = kBottomBarSurface;
  tester.view.padding = const FakeViewPadding(bottom: kBottomBarSlot);
  tester.view.viewPadding = const FakeViewPadding(bottom: kBottomBarSlot);
  addTearDown(tester.view.reset);
}

/// Scrolls the first scrollable under [page] to its very end.
Future<void> scrollPageToEnd(WidgetTester tester, Finder page) async {
  final ScrollableState scrollable = tester.state<ScrollableState>(
    find.descendant(of: page, matching: find.byType(Scrollable)).first,
  );
  // Lazy list: the extent is an estimate until the tail is built.
  for (int i = 0; i < 3; i++) {
    scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
}

/// [last] ends above the bar, and not so far above that the clearance doubled.
void expectClearOfBottomBar(WidgetTester tester, Finder last) {
  final double bottom = tester.getRect(last).bottom;
  expect(bottom, lessThanOrEqualTo(kBottomBarTop));
  expect(kBottomBarTop - bottom, lessThan(kBottomBarSlot / 2));
}

/// Sets the inherited bottom padding on an already pumped tree.
Future<void> setBottomBarSlot(WidgetTester tester, double slot) async {
  final double dpr = tester.view.devicePixelRatio;
  tester.view.padding = FakeViewPadding(bottom: slot * dpr);
  tester.view.viewPadding = FakeViewPadding(bottom: slot * dpr);
  addTearDown(tester.view.reset);
  await tester.pumpAndSettle();
}

/// For a page that draws its own bar: scrolls to the end (if it scrolls) and
/// expects [last] to end at or above [bar]. Never settles, so it also works on
/// a skeleton.
Future<void> expectAboveOwnBar(
  WidgetTester tester, {
  required Finder bar,
  required Finder last,
}) async {
  final Finder scrollables = find.byWidgetPredicate(
    (Widget w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  if (scrollables.evaluate().isNotEmpty) {
    final ScrollableState scrollable = tester.state<ScrollableState>(
      scrollables.first,
    );
    for (int i = 0; i < 3; i++) {
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      // fixed-wait-ok: a skeleton shimmers forever, so this cannot settle
      await tester.pump(const Duration(milliseconds: 300));
    }
  }
  expect(last, findsWidgets);
  expect(
    tester.getRect(last.last).bottom,
    lessThanOrEqualTo(tester.getRect(bar).top),
  );
}

/// The bottom padding the list under [list] was really laid out with: what its
/// sliver extent holds beyond its children. Works on a state too short to
/// scroll, where an end-of-scroll check would pass vacuously.
double listBottomPadding(WidgetTester tester, Finder list) {
  final RenderSliverPadding sliver = tester.renderObject<RenderSliverPadding>(
    find.descendant(of: list, matching: find.byType(SliverPadding)).first,
  );
  return sliver.geometry!.scrollExtent -
      sliver.child!.geometry!.scrollExtent -
      sliver.resolvedPadding!.top;
}
