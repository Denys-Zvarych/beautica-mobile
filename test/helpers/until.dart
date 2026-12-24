// Waiting for work that finishes in real time (file IO): polls a CONDITION
// against a wall-clock limit. Counting event-loop turns is not enough — a slow
// disk spends them all before the IO lands. A fast machine never over-waits:
// the poll returns as soon as the condition holds.
//
// [until] is for the real zone only (plain `test()`): inside `fakeAsync` or a
// `testWidgets` body its poll timer only fires when the fake clock is elapsed.
// [pumpUntilReal] is the `testWidgets` form.

import 'package:flutter_test/flutter_test.dart';

/// Polls until [cond] holds; fails after [timeout] of real time.
Future<void> until(
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final Stopwatch watch = Stopwatch()..start();
  while (!cond()) {
    if (watch.elapsed > timeout) {
      fail('condition not met within ${timeout.inMilliseconds} ms');
    }
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// `testWidgets` form of [until]: waits in the real zone and pumps a frame
/// between polls. Fails after [timeout] of real time, naming [name].
Future<void> pumpUntilReal(
  WidgetTester tester,
  bool Function() cond, {
  required String name,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final Stopwatch watch = Stopwatch()..start();
  while (!cond()) {
    if (watch.elapsed > timeout) {
      fail('«$name» not met within ${timeout.inMilliseconds} ms');
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump();
  }
}
