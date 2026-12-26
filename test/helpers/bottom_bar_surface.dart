// A screen pumped on its own, under the bottom padding it inherits from the
// CLIENT shell (`Scaffold.extendBody`: the floating nav's slot).

import 'package:flutter/material.dart';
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
