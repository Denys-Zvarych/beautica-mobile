// Waiting for plain `test()`s that drive real file IO: polls a CONDITION
// against a wall-clock limit. Counting event-loop turns is not enough — a slow
// disk spends them all before the IO lands. A fast machine never over-waits:
// the poll returns as soon as the condition holds.
//
// Real zone only: never call it inside `fakeAsync` or a `testWidgets` body,
// where the poll timer only fires when the fake clock is elapsed.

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
