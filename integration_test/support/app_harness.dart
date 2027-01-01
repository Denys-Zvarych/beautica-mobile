// Phase 17.3 — Shared app harness for integration tests.
//
// WHAT
// ----
// Single boot path for ALL E2E journeys. Boots the REAL app (real Scaffold,
// real go_router, real Riverpod notifiers) via a [ProviderScope] with:
//   • dioProvider           → FakeBackend.dio (no real socket)
//   • clockProvider         → fixed DateTime (2026-06-14 12:00 UTC)
//   • secureStorageProvider → FakeSecureStorage (no platform channel)
//
// The [AuthNotifier] is NOT overridden — the real build() runs but hits the
// fake SecureStorage (no refresh token → Unauthenticated on cold start). Tests
// that need an authenticated session call [AppHarness.loginAs] after boot to
// drive through the real login flow against the fake backend.
//
// OVERFLOW GUARD
// --------------
// Wires the Phase 17.2 overflow guard via [installOverflowGuard] in [setUp],
// matching the unit-test suite. Any RenderFlex overflow in the E2E tree fails
// the test at tearDown, surfacing it as a clean test failure rather than a
// yellow stripe.
//
// SPLASH GATE (RC1 FIX)
// ---------------------
// [AppStartTime._start] is null when the harness boots (main() is never called
// in tests). A null _start causes [AppStartTime.elapsed()] to return
// Duration.zero, which is always < _minSplashDuration (3 000 ms).
// [authRedirectForLocation] therefore keeps re-routing to /splash forever,
// so /login never mounts and find.byKey('login_email') finds nothing.
//
// Fix: [boot()] applies [applyE2eBootPolicy], which backdates
// [AppStartTime.setStartForTest] by 5 s, making elapsed() ≈ 5 s > 3 s. This
// unblocks the auth redirect on the first pumpAndSettle(). [tearDownHarness()]
// resets it so state does not bleed between tests. Tests that call [boot()]
// MUST register tearDownHarness in their tearDown:
//
//   setUp(installOverflowGuard);
//   tearDown(AppHarness.tearDownHarness);
//
// SHARED BOOT POLICY
// ------------------
// The rules that must hold for EVERY E2E boot — overflow guard, the
// off-screen-tap guard, the text-input mock registration, the timezone
// database, and the splash-gate priming above — are NOT defined in this file.
// They live in `integration_test/support/e2e_boot_policy.dart` and are applied
// by a single [applyE2eBootPolicy] call in [boot], because the patrol tier's
// harness must apply the identical set and a hand-mirrored copy is guaranteed
// to drift (it did — see that file's header). Add cross-tier policy there.
//
// KEY-BASED NAVIGATION POLICY (ENFORCED)
// ----------------------------------------
// ALL navigation taps in integration_test/ MUST use key-based finders:
//
//   ALLOWED:
//     await tester.tap(find.byKey(const Key('login_submit')));
//     await tester.tap(find.byKey(const ValueKey('step1_submit')));
//
//   FORBIDDEN for tapping (raw-text tap driver = flake source):
//     await tester.tap(find.text('Увійти'));   // ← BAN: text tap driver
//
//   ALLOWED for content assertions:
//     expect(find.text('Вітаємо!'), findsOneWidget);  // ← OK: assertion
//
// RATIONALE: Ukrainian string literals change with l10n updates and differ
// across locales; key-based finders are locale-invariant and rename-proof.
// This convention is enforced by convention (not a lint gate) because
// flutter_test has no cheap custom lint for integration_test/ paths.
//
// ROUTER REFERENCE (RC2 FIX)
// --------------------------
// [boot()] returns the live [GoRouter] instance that was wired into the
// [MaterialApp.router]. Tests that need to assert the current route or navigate
// programmatically MUST hold this reference:
//
//   final GoRouter router = await AppHarness.boot(tester, fb);
//
// Use [AppHarness.location(router)] to read the current location — it is
// locale-invariant, does NOT depend on [GoRouter.of(context)] (which would
// require a context that is a DESCENDANT of [InheritedGoRouter], i.e. inside
// the router's subtree, not at the MaterialApp level), and — unlike a raw
// [router.routerDelegate.currentConfiguration.uri] read — resolves correctly
// after a `context.push` (see [location]'s own doc comment for why the raw
// read is a trap). [AppHarness.expectLocation] wraps it for the common
// `startsWith` assertion.
//
// USAGE
// -----
//   setUp(installOverflowGuard);
//   tearDown(AppHarness.tearDownHarness);
//
//   testWidgets('login flow', (tester) async {
//     final fb = FakeBackend();
//     final router = await AppHarness.boot(tester, fb);
//     await AppHarness.loginAs(tester, fb, UserRole.independentMaster);
//     // assert route
//     AppHarness.expectLocation(router, '/master/profile');
//   });

import 'package:beautica_mobile/core/media/beautica_image.dart'
    show debugResetPaintedSmallCopies;
import 'package:beautica_mobile/core/diagnostics/install_id.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/master_booking_card.dart';
import 'package:beautica_mobile/features/location/presentation/widgets/settlement_select_field.dart';
import 'package:beautica_mobile/routing/app_router.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';

import '../../test/helpers/fakes/fake_secure_storage.dart';
import 'e2e_boot_policy.dart';
import 'package:beautica_mobile/features/auth/data/social_sign_in_service.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/presentation/social_providers_provider.dart';

import '../../test/helpers/fakes/fake_social_providers.dart';
import 'fake_backend.dart';

export 'fake_backend.dart' show FakeBackend, adminSalonIdOverride, kFixedNow;
import 'package:beautica_mobile/core/errors/failure_retry_policy.dart';

/// `--dart-define=E2E_BINDING=fake`: run on the host fake-clock binding.
const bool kE2eFakeClock = String.fromEnvironment('E2E_BINDING') == 'fake';

/// Initialises the test binding. Fake clock (`E2E_BINDING=fake`) uses
/// [AutomatedTestWidgetsFlutterBinding]; otherwise the live
/// [IntegrationTestWidgetsFlutterBinding].
WidgetsBinding ensureE2eBinding() => kE2eFakeClock
    ? AutomatedTestWidgetsFlutterBinding.ensureInitialized()
    : IntegrationTestWidgetsFlutterBinding.ensureInitialized();

/// Poll deadline: pumped time under the fake clock, wall time otherwise.
class _PollDeadline {
  _PollDeadline(this.timeout)
    // instant-ok: elapsed-wall-time poll deadline (live binding only)
    : _wallDeadline = DateTime.now().add(timeout);

  final Duration timeout;
  final DateTime _wallDeadline;
  Duration _pumped = Duration.zero;

  bool get expired => kE2eFakeClock
      ? _pumped >= timeout
      // instant-ok: elapsed-wall-time poll deadline, paired with the read above
      : DateTime.now().isAfter(_wallDeadline);

  Future<void> pump(WidgetTester tester, Duration step) {
    _pumped += step;
    return tester.pump(step);
  }
}

/// Shared boot path and convenience helpers for Phase 17.3 E2E tests.
abstract final class AppHarness {
  AppHarness._(); // non-instantiable

  // ── Cascade guard (Fix #2) ─────────────────────────────────────────────────

  /// Bounded settle window for EVERY [pumpAndSettle] on the shared boot/login
  /// path. The flutter_test default [pumpAndSettle] timeout is 10 MINUTES.
  ///
  /// THERE IS NO AMBIENT PER-TEST `Timeout` HERE (corrected 2026-08-17)
  /// ------------------------------------------------------------------
  /// This doc used to claim a per-test `Timeout(Duration(seconds: 45))` applied
  /// to the aggregated suite, and derived "20 s < 45 s" from it. That was
  /// false. `IntegrationTestWidgetsFlutterBinding` sets
  /// `defaultTestTimeout = Timeout.none` (`package:integration_test`), so under
  /// `integration_test/` a `testWidgets` runs with NO ambient deadline at all
  /// unless it passes its own `timeout:` argument — and most flows, this file's
  /// callers included, do not.
  ///
  /// So the 20 s cap is not "the tighter of two bounds"; on the aggregated
  /// isolate it is one of the FEW bounds there is. It still earns its keep for
  /// the reason the original note gave: a flow that hangs in an unbounded
  /// `pumpAndSettle` leaves the single per-isolate binding mid-frame, and once
  /// that happens EVERY subsequent test in the isolate fails (1 hang → ~50
  /// cascade failures). Capping `pumpAndSettle` makes the ordinary
  /// never-settles case throw `FlutterError("pumpAndSettle timed out")`
  /// SYNCHRONOUSLY inside the test body: one clean failure, [addTearDown]
  /// unmounts normally, and the next test boots from a clean tree.
  ///
  /// AND NEITHER THIS NOR ANY OTHER IN-ISOLATE BOUND CATCHES STARVATION
  /// ------------------------------------------------------------------
  /// This constant, [settle]'s [_settleWallClockBound] `Future.timeout`, every
  /// `pumpUntil*` poll deadline below, and a per-test `Timeout` are ALL
  /// implemented as timers on the isolate's own event loop. A synchronous
  /// allocating loop inside `build` (the 2026-08-17 incident: a single
  /// out-of-window booking driving `BookingsTimelineGrid` to ~56 500 hour rows)
  /// starves that loop, so NONE of them ever tick — measured, a
  /// `Timer.periodic(1 s)` armed before the triggering tap fired zero times in
  /// 110 s. The hang is unbounded and unattributed no matter what any of these
  /// constants say. The ONLY effective backstop for that class is EXTERNAL:
  /// the `timeout <N>` wrappers around every `flutter test integration_test/…`
  /// invocation in `.github/workflows/pr-validate.yml`. Keep those; do not
  /// "replace" them with an in-isolate bound. See [settle]'s doc, which states
  /// the same exception.
  ///
  /// THIS BOUND USED TO BE FICTIONAL. `WidgetController.pumpAndSettle`'s own
  /// timeout check (`if (clock.now().isAfter(endTime)) throw ...`) runs ONLY
  /// in the gap BETWEEN successive `pump()` calls inside its loop — it cannot
  /// preempt a single `pump()` that never returns (e.g. the engine never
  /// delivers the awaited frame callback). A stall inside one `pump()` hung
  /// FOREVER, with no exception, regardless of this constant. See [settle]
  /// for the real bound.
  static const Duration settleTimeout = Duration(seconds: 20);

  /// Wall-clock ceiling wrapped around the ENTIRE bounded [pumpAndSettle] call
  /// in [settle] — see that method's doc for why this exists on top of
  /// [settleTimeout]. Kept a few seconds above [settleTimeout] so a NORMAL
  /// pumpAndSettle timeout (pumps are completing, the tree just never settles)
  /// still gets the chance to throw its own more specific
  /// `FlutterError("pumpAndSettle timed out")` first; this outer bound exists
  /// for the case that error can never fire at all — a single stalled `pump()`
  /// — and is the last line of defense against a genuine infinite hang.
  static const Duration _settleWallClockBound = Duration(seconds: 25);

  /// [pumpAndSettle] bounded by [settleTimeout], wrapped in a REAL wall-clock
  /// [Future.timeout] ([_settleWallClockBound]). Preserves the default 100 ms
  /// interval / [EnginePhase.sendSemanticsUpdate] phase semantics — only the
  /// timeout handling changes. Use on the shared boot/login path so a single
  /// hang cannot cascade across the aggregated isolate (see [settleTimeout]).
  ///
  /// MECHANISM — why a `Future.timeout` wrapper, not a hand-rolled bounded
  /// pump loop
  /// -------------------------------------------------------------------
  /// [pumpAndSettle]'s internal deadline check cannot preempt a single stalled
  /// `pump()` (see [settleTimeout]'s doc). `Future.timeout` fixes exactly
  /// that: it starts a `Timer` on the isolate's event loop, independent of
  /// whatever the wrapped future is doing. As long as the stall is a genuine
  /// async wait (never-completing engine callback, never-completing HTTP
  /// mock, etc.) and not a synchronous infinite loop starving the event loop,
  /// the `Timer` still fires on schedule and forces the outer `Future` to
  /// complete with our own attributable [TestFailure] — turning "hangs
  /// forever, silently" into "throws a clear, named error after ~25 s".
  ///
  /// THAT EXCEPTION IS NOT HYPOTHETICAL — it bit on 2026-08-17. A synchronous,
  /// allocating build loop (`BookingsTimelineGrid` → `TimelineHourRuler`, one
  /// row per hour, driven to ~56 500 rows by a single out-of-window booking)
  /// starved the loop for as long as anyone was willing to wait; this
  /// `Future.timeout` never fired, because its `Timer` never got to run. See
  /// [settleTimeout]'s doc: the only bound that catches this class is the
  /// EXTERNAL `timeout <N>` around the whole `flutter test` invocation in CI.
  ///
  /// A hand-rolled loop of short bounded `pump()` calls was considered
  /// instead (poll `binding.hasScheduledFrame` against a wall-clock deadline,
  /// each individual `pump()` wrapped in its own short `.timeout()`). It would
  /// pinpoint WHICH pump in the sequence stalled, but every one of its steps
  /// still needs the same `Future.timeout` primitive underneath to bound a
  /// single `pump()` call — so it is strictly more code for the same
  /// underlying guarantee, and it changes [settle]'s observable semantics
  /// (interval/phase timing) more than a pure wrapper does. Rejected in favor
  /// of the minimal change that makes the ALREADY-ADVERTISED bound real.
  ///
  /// TRADE-OFF ACCEPTED
  /// -------------------
  /// `Future.timeout` cannot CANCEL the future it wraps — there is no
  /// mechanism in Dart to abort an in-flight `pump()`. When this fires, the
  /// original `tester.pumpAndSettle(...)` call keeps running in the
  /// background. If it later completes (or throws) after this method has
  /// already thrown its own [TestFailure] and the test has already failed and
  /// begun tearing down, that stray completion can touch a binding/tree the
  /// test no longer owns — the same "1 hang → cascade" risk the file's own
  /// header already documents for the aggregated suite's file-level
  /// `Timeout`. This wrapper does not remove that risk; it converts a truly
  /// UNBOUNDED, UNATTRIBUTED hang into a BOUNDED, ATTRIBUTED failure at ~25 s,
  /// which is a strictly better failure mode even though the underlying stall
  /// is not cleanly cancelled.
  ///
  /// OPEN GETs (692 R21)
  /// -------------------
  /// "No frame scheduled" is not "the page has loaded": with animations off a
  /// loading skeleton schedules none. So when a [FakeBackend] GET is still open
  /// once the frames have settled, this pumps until it has answered (and any GET
  /// that answer started), for at most [openGetsBound]; after the bound it just
  /// returns and the caller's own assertion fails. It waits for GETs, not for
  /// writes, and not for data that does not come from `FakeBackend.dio`.
  static Future<void> settle(
    WidgetTester tester, {
    Duration interval = const Duration(milliseconds: 100),
    Duration openGetsBound = const Duration(seconds: 10),
  }) async {
    await _settleFrames(tester, interval);
    final FakeBackend? backend = e2eBackend;
    if (backend == null || backend.openGets == 0) return;
    final _PollDeadline deadline = _PollDeadline(openGetsBound);
    while (backend.openGets > 0 && !deadline.expired) {
      await deadline.pump(tester, const Duration(milliseconds: 50));
      // The answer may start the next GET: settle again, then look again.
      if (backend.openGets == 0) await _settleFrames(tester, interval);
    }
  }

  /// The bounded [pumpAndSettle] of [settle].
  static Future<void> _settleFrames(WidgetTester tester, Duration interval) {
    final Future<int> settled = tester.pumpAndSettle(
      interval,
      EnginePhase.sendSemanticsUpdate,
      settleTimeout,
    );
    // Fake clock: `settleTimeout` is already PUMPED time; a wall Future.timeout
    // would be a fake-async timer that never fires. Skip it.
    if (kE2eFakeClock) return settled;
    return settled.timeout(
      _settleWallClockBound,
      onTimeout: () {
        throw TestFailure(
          'AppHarness.settle: pumpAndSettle did not return within '
          '${_settleWallClockBound.inSeconds}s (its own internal bound is '
          '${settleTimeout.inSeconds}s). This means a single pump() call '
          'inside pumpAndSettle itself never returned — pumpAndSettle can '
          'only check its own deadline BETWEEN pump() calls, so it could '
          'not preempt this stall on its own. Wrapped in a real wall-clock '
          'Future.timeout so the stall fails loudly and attributably '
          'instead of hanging forever. See settle()\'s doc comment for the '
          'accepted trade-off (the underlying pumpAndSettle is NOT '
          'cancelled and may complete later in the background).',
        );
      },
    );
  }

  // ── Bounded pump-until (spinner-safe) ───────────────────────────────────────

  /// Pumps in small, bounded steps until [finder] resolves to at least one
  /// widget, or [timeout] elapses.
  ///
  /// Every discovery-results submit can render a trailing INDETERMINATE
  /// `_LoadMoreSpinner` the instant `SearchResultsState.hasMore` is true —
  /// which it always is on the very first page against [FakeBackend], whose
  /// `/search/masters` fixture deliberately seeds `totalPages: 2` so a
  /// `loadMore` scroll has a genuine second page to fetch (search_results_
  /// screen.dart's `_ResultsList`). An indeterminate `CircularProgressIndicator`
  /// drives its own `AnimationController.repeat()`, which keeps
  /// `SchedulerBinding.hasScheduledFrame` permanently true — so
  /// `pumpAndSettle()` can never observe "no more frames scheduled" and hangs
  /// until the enclosing `testWidgets` [Timeout] kills it (typically ~90 s,
  /// tripping `LiveTestWidgetsFlutterBinding`'s `'_pendingFrame == null'`
  /// invariant in `postTest`). Do NOT reach for `pumpAndSettle()` after any
  /// action that can leave that spinner mounted (a filters submit, a sort
  /// change, a re-search) — use this instead.
  ///
  /// Polls every [step] (default 100 ms — well inside [FakeBackend]'s
  /// sub-second in-memory response time) up to [timeout] (default 10 s, a
  /// generous multiple of that). Ends with one extra plain [WidgetTester.pump]
  /// so the frame that just made [finder] match is fully built/laid out before
  /// the caller inspects it. Throws a [TestFailure] (not a raw hang) when
  /// [finder] never appears, so a genuine regression still fails fast and
  /// legibly instead of riding the full per-test timeout.
  static Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 10),
    Duration step = const Duration(milliseconds: 100),
  }) async {
    // This deadline measures how long the RUNNER has been pumping — real
    // elapsed wall time. The app's injected clock (kFixedNow) has no bearing
    // on it, and anchoring the poll to a FROZEN instant would make the
    // timeout never fire at all.
    final _PollDeadline deadline = _PollDeadline(timeout);
    while (finder.evaluate().isEmpty) {
      if (deadline.expired) {
        throw TestFailure(
          'AppHarness.pumpUntilFound timed out after $timeout waiting for '
          '$finder to appear (polled every $step).',
        );
      }
      await deadline.pump(tester, step);
    }
    await tester.pump();
  }

  /// Waits for the FIRST `/bookings/me` page of `MasterArchiveScreen` to
  /// render, after the archive tap + [settle].
  ///
  /// `settle` only proves the screen mounted: on a loaded CI emulator the fake
  /// first page can land after `pumpAndSettle` returns, and an immediate card
  /// assertion then reads an empty list (the roadmap-594 flake family). Waits
  /// for [row] (default: any `MasterBookingCard`) for up to [timeout] (30 s —
  /// longer than [pumpUntilFound]'s 10 s default, which is deliberately left
  /// untouched). A scenario that seeds NO archive rows must pass [row] with
  /// its empty-state finder, else this times out by design.
  static Future<void> waitForArchiveFirstPage(
    WidgetTester tester, {
    Finder? row,
    Duration timeout = const Duration(seconds: 30),
  }) => waitForFirstPage(
    tester,
    row ?? find.byType(MasterBookingCard),
    timeout: timeout,
  );

  /// Generic form of [waitForArchiveFirstPage]: after a tab/route tap +
  /// [settle], waits (default 30 s) for the first fake page's [row] to render.
  /// [settle] waits for open GETs for a bounded time only, and not for data from
  /// outside [FakeBackend]; this waits for the row itself.
  static Future<void> waitForFirstPage(
    WidgetTester tester,
    Finder row, {
    Duration timeout = const Duration(seconds: 30),
  }) => pumpUntilFound(tester, row, timeout: timeout);

  /// The counterpart to [pumpUntilFound]: pumps in small, bounded steps until
  /// [finder] resolves to NO widgets, or [timeout] elapses.
  ///
  /// A provider-close write (decline/complete) does its server-side work
  /// (PATCH) and then re-fetches (GET) to confirm the terminal status before
  /// the UI reflects it. `AppHarness.settle` waits for open GETs, not for
  /// writes: it can return while the PATCH is still open, before the follow-up
  /// GET has even started — reporting "settled" while the
  /// screen is still showing the PRE-write state (e.g. a `booking-detail-
  /// decline` button that should already be gone). The eventual rebuild that
  /// reflects the terminal status still happens correctly, just a frame or
  /// two after `settle` already returned; a caller that asserts immediately
  /// reads stale UI even though nothing in `lib/` is broken.
  ///
  /// Use this right after `settle` on a provider-close tap to wait for the
  /// PRE-write widget (a button/card key that only exists in the not-yet-
  /// closed state) to genuinely leave the tree before asserting the
  /// post-write state. Throws a [TestFailure] on timeout rather than hanging
  /// or silently reading stale state, exactly like [pumpUntilFound].
  static Future<void> pumpUntilGone(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 10),
    Duration step = const Duration(milliseconds: 100),
  }) async {
    final _PollDeadline deadline = _PollDeadline(timeout);
    while (finder.evaluate().isNotEmpty) {
      if (deadline.expired) {
        throw TestFailure(
          'AppHarness.pumpUntilGone timed out after $timeout waiting for '
          '$finder to disappear (polled every $step).',
        );
      }
      await deadline.pump(tester, step);
    }
    await tester.pump();
  }

  /// Pumps until [condition] is true, or [timeout] elapses.
  ///
  /// The counterpart to [pumpUntilFound] for effects that are NOT in the widget
  /// tree — a captured wire param, a POST counter, a repository call. Do NOT
  /// smuggle these through `find.byWidgetPredicate((_) => <bool>)`: that finder
  /// matches EVERY widget when the bool is true and NONE when it is false, so
  /// it works by accident, walks the whole tree on every poll, and reports the
  /// useless "Found 0 widgets with widget matching predicate: []" instead of
  /// naming the condition that never came true.
  static Future<void> pumpUntilCondition(
    WidgetTester tester,
    bool Function() condition, {
    required String description,
    Duration timeout = const Duration(seconds: 10),
    Duration step = const Duration(milliseconds: 100),
  }) async {
    final _PollDeadline deadline = _PollDeadline(timeout);
    while (!condition()) {
      if (deadline.expired) {
        throw TestFailure(
          'AppHarness.pumpUntilCondition timed out after $timeout waiting for '
          '$description (polled every $step).',
        );
      }
      await deadline.pump(tester, step);
    }
    await tester.pump();
  }

  /// [pumpUntilCondition] for work that does real file I/O / image decoding
  /// (pick -> re-encode -> multipart). On the host fake-clock binding such
  /// work only advances in real time, so first let real time pass with
  /// `runAsync` between frames (a no-op wrapper on the live emulator binding),
  /// then finish with [pumpUntilCondition] (same [timeout]/[step] contract).
  static Future<void> pumpUntilRealAsync(
    WidgetTester tester,
    bool Function() condition, {
    required String description,
    Duration timeout = const Duration(seconds: 10),
    Duration step = const Duration(milliseconds: 100),
  }) async {
    for (int i = 0; i < 200 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      // fixed-wait-ok: the work is real async (runAsync); one frame step per poll
      await tester.pump(const Duration(milliseconds: 50));
    }
    await pumpUntilCondition(
      tester,
      condition,
      description: description,
      timeout: timeout,
      step: step,
    );
  }

  /// Phase 472 — pumps until the add-services «+ додати ще» reveal has
  /// settled: the new [card] is laid out, its scrollable is no longer
  /// scrolling, the card sits fully inside that scrollable's viewport, and
  /// focus is on the [durationField]'s editable text. Condition-based (no
  /// fixed waits), bounded by [timeout]. Pass `skipOffstage: false` finders,
  /// so a card still below the fold is measured rather than missed.
  static Future<void> pumpUntilRevealSettled(
    WidgetTester tester, {
    required Finder card,
    required Finder durationField,
    Duration timeout = const Duration(seconds: 20),
  }) {
    bool settled() {
      final Finder c = card.first;
      if (c.evaluate().isEmpty) return false;
      final ScrollableState? scrollable = Scrollable.maybeOf(
        c.evaluate().first,
      );
      if (scrollable == null) return false;
      if (scrollable.position.isScrollingNotifier.value) return false;
      final Rect viewport = tester.getRect(
        find.byWidget(scrollable.widget, skipOffstage: false),
      );
      final Rect rect = tester.getRect(c);
      if (rect.top < viewport.top || rect.bottom > viewport.bottom) {
        return false;
      }
      final Finder editable = find.descendant(
        of: durationField,
        matching: find.byType(EditableText),
        skipOffstage: false,
      );
      if (editable.evaluate().isEmpty) return false;
      return identical(
        FocusManager.instance.primaryFocus,
        tester.widget<EditableText>(editable).focusNode,
      );
    }

    return pumpUntilCondition(
      tester,
      settled,
      description:
          'the «+ додати ще» reveal to settle (card fully on screen, no '
          'scroll activity, its duration focused)',
      timeout: timeout,
    );
  }

  // ── Scroll-into-view + hit-testable tap (existence-vs-readiness guard) ─────

  /// Taps [finder] only after it is genuinely interactable — not merely
  /// present in the tree.
  ///
  /// `findsOneWidget` proves EXISTENCE. It says nothing about READINESS: a
  /// row can be fully mounted below the fold of a `SingleChildScrollView`
  /// (clipped by its implicit `ClipRect`, `clipBehavior: Clip.hardEdge`) or
  /// sitting under a still-animating route transition, and a plain
  /// `tester.tap(finder)` on it silently hits whatever IS hit-testable at
  /// that point (an Overlay, the previous screen) instead of throwing —
  /// the tap "succeeds" and the assertion that depends on it fails several
  /// lines later, far from the real cause.
  ///
  /// This is the `login_submit` idiom (see [loginAs]) and the salon-card /
  /// results-list idiom (see `public_salon_profile_flow_test.dart`) promoted
  /// to a shared helper: scroll the target on-screen first (best-effort —
  /// `ensureVisible` throws when there is no `Scrollable` ancestor or the
  /// target is already fully visible, both of which are fine to ignore),
  /// settle the scroll animation, THEN wait for [finder] to become
  /// [Finder.hitTestable] before tapping it.
  ///
  /// Existence is asserted by the caller BEFORE calling this (so a genuinely
  /// missing widget fails as "0 widgets found" at the call site, not as an
  /// opaque `ensureVisible` "Found 0 widgets" thrown from inside here).
  ///
  /// Only [tester.ensureVisible] itself is inside the try. Per
  /// `Scrollable.ensureVisible`'s framework source, "no Scrollable ancestor"
  /// and "already fully visible" are BOTH no-ops (empty `futures`) — neither
  /// throws — so this catch exists solely for the rarer case of a target
  /// that isn't laid out yet (mid route-transition). [settle] is
  /// DELIBERATELY OUTSIDE the try: if the scroll triggers a genuine hang
  /// elsewhere in the app, [settle]'s bounded `pumpAndSettle` must surface
  /// that `FlutterError` to the caller, not have it swallowed here only to
  /// resurface as a confusing failure several lines downstream (or not at
  /// all, if [finder] happens to already be hit-testable despite the hang).
  static Future<void> tapVisible(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    try {
      await tester.ensureVisible(finder);
    } catch (_) {
      // Not yet laid out (mid-transition) — nothing to do; pumpUntilFound
      // below still gates on genuine hit-testable readiness.
    }
    await settle(tester);
    await pumpUntilFound(tester, finder.hitTestable(), timeout: timeout);
    await tester.tap(finder);
  }

  /// M515 (AUTH-D11) — drives the phone-first registration wizard from
  /// `/register/role` through role [roleKey] (`role_client`, `role_master`,
  /// `role_salon_owner`) → phone + consent → SMS code → password, and stops
  /// on the name step (`/register/step-2`).
  ///
  /// REUSE-FIRST — every registration E2E (phone-first flow, owner
  /// re-register, legal links) drives these steps; this is the single copy.
  static Future<void> registerPhoneFirstSteps(
    WidgetTester tester,
    GoRouter router, {
    required String roleKey,
    required String phone,
    String code = '123456',
    String password = 'Secret1234',
  }) async {
    router.go(RouteNames.registerRole);
    await settle(tester);
    await tester.tap(find.byKey(ValueKey<String>(roleKey)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('role_continue')));
    await settle(tester);
    expectLocation(router, RouteNames.register);

    await _enterVisible(tester, 'step1_phone', phone);
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('step1_terms_checkbox')),
    );
    await tester.pump();
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('step1_submit')),
    );
    await settle(tester);
    expectLocation(router, RouteNames.registerCode);

    await _enterVisible(tester, 'phone_code_input', code);
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('phone_code_submit')),
    );
    await settle(tester);
    expectLocation(router, RouteNames.registerPassword);

    await _enterVisible(tester, 'step1_password', password);
    await _enterVisible(tester, 'step1_confirm', password);
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('reg_password_submit')),
    );
    await settle(tester);
    expectLocation(router, RouteNames.registerStep2);
  }

  /// Phase 676 — the social sign-up wizard from `/register/role` (where
  /// SIGNUP_REQUIRED lands): CLIENT → phone + consent → SMS code → name, and
  /// stops on the address step (`/register/step-3`). No password step, unlike
  /// [registerPhoneFirstSteps].
  static Future<void> walkSocialClientToAddress(
    WidgetTester tester,
    GoRouter router,
  ) async {
    Future<void> tapKey(String key) async {
      await tapVisible(tester, find.byKey(ValueKey<String>(key)));
      await settle(tester);
    }

    await tapKey('role_client');
    await tapKey('role_continue');
    expectLocation(router, RouteNames.register);
    await _enterVisible(tester, 'step1_phone', '067 123 45 67');
    await tapKey('step1_terms_checkbox');
    await tapKey('step1_submit');
    expectLocation(router, RouteNames.registerCode);
    await _enterVisible(tester, 'phone_code_input', '123456');
    await tapKey('phone_code_submit');
    expectLocation(router, RouteNames.registerStep2);
    await tapKey('step2_submit');
    expectLocation(router, RouteNames.registerStep3);
  }

  static Future<void> _enterVisible(
    WidgetTester tester,
    String key,
    String text,
  ) async {
    final Finder f = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(f);
    await tester.enterText(f, text);
    await tester.pump();
  }

  /// Picks a settlement in the shared «Населений пункт» autocomplete
  /// (`SettlementSelectField`), Phase 346's replacement for the Область →
  /// Місто cascade.
  ///
  /// REUSE-FIRST — six E2E flows drive this control. Hand-copying the sequence
  /// into each is exactly how the four hand-copied rail-day helpers drifted, so
  /// this is the single copy.
  ///
  /// [fieldKey] defaults to the field's own key; the discovery filters screen
  /// keys its instance `search_city_value` (deliberately the retired city
  /// row's key, so existing finders still resolve to the locality control).
  ///
  /// ⚠ THE DEBOUNCE PUMP IS LOAD-BEARING. `settle` fires no `Timer`, so
  /// typing and settling measures the PRE-KEYSTROKE state — the sheet still
  /// shows the blank-query major list and a row tap "succeeds" against the
  /// wrong data. The explicit `tester.pump(kSettlementSearchDebounce)` below
  /// is what commits the query.
  ///
  /// Leaving [query] empty skips typing entirely and picks straight off the
  /// pre-typing major-settlement list, which is the cheaper path whenever the
  /// target settlement is in it.
  static Future<void> pickSettlement(
    WidgetTester tester,
    String settlementId, {
    String query = '',
    Key fieldKey = const Key('settlement_select_field'),
  }) async {
    await tapVisible(tester, find.byKey(fieldKey));
    await settle(tester);
    if (query.isNotEmpty) {
      await tester.enterText(
        find.byKey(const Key('select-menu-search')),
        query,
      );
      await tester.pump(kSettlementSearchDebounce);
      await settle(tester);
    }
    final Finder row = find.byKey(Key('settlement_option_$settlementId'));
    await pumpUntilFound(tester, row);
    await tester.tap(row);
    await settle(tester);
  }

  /// Scrolls the OUTER (vertical) [Scrollable] on `search_filters_screen.dart`
  /// until [key] is inflated AND visible.
  ///
  /// `-d flutter-tester`'s window is `Size(800, 600)` — short and wide, unlike
  /// any phone. The query field plus the three-field `_LocationSection`
  /// (Region/City/District) alone consume the whole 600px budget, pushing
  /// `_CategorySection` (the rail + service-chip drawer) and `_PriceSection`
  /// below the fold. The screen body is a plain `ListView(children: [...])`
  /// (search_filters_screen.dart, NOT `.builder`) — it still only inflates
  /// Elements near the viewport (`SliverChildListDelegate` under a
  /// `SliverList`), so an un-scrolled `find.byKey(...)` on anything below the
  /// locality block reports 0 matches. Plain `tester.ensureVisible` requires
  /// the target Element to already exist, so it cannot bring an un-inflated
  /// widget into view; `scrollUntilVisible` drags the enclosing scrollable in
  /// bounded steps and re-checks after each drag, which is what actually
  /// builds the element.
  ///
  /// `scrollUntilVisible` only ever drags in ONE fixed direction per call
  /// (derived once from the `Scrollable`'s current `axisDirection`) — it
  /// cannot recover a target ABOVE the current scroll offset, only one
  /// further along. Once a prior call has scrolled down to the category rail
  /// / price slider, a later call for a locality field back near the top
  /// would just keep dragging further down and exhaust `maxScrolls` without
  /// ever finding it (`Bad state: No element`). Jumping to offset 0 first
  /// makes every call direction-agnostic: fields at/near the top are
  /// immediately visible with nothing left to drag, and fields further down
  /// are then reached by the forward drag. `.first` on the `Scrollable`
  /// finder always resolves to the outer vertical list (a depth-first
  /// ancestor of the category rail's own nested horizontal
  /// `ListView.separated`), so this stays unambiguous once the rail mounts.
  ///
  /// Shared by every E2E that drives the search filters screen — the same
  /// below-the-fold problem hits `client_search_flow_test.dart`'s locality
  /// fields/category rail/price slider AND `service_preselection_flow_test.dart`'s
  /// `search_service_type_NAILS` tile. Duplicating this per-file drifts (see
  /// REUSE-FIRST); this is the single copy.
  static Future<void> scrollFilterFieldIntoView(
    WidgetTester tester,
    Key key,
  ) async {
    final Finder outerScrollable = find.byType(Scrollable).first;
    tester.state<ScrollableState>(outerScrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(key),
      200,
      scrollable: outerScrollable,
    );
    await tester.pumpAndSettle();
  }

  /// Chooses services on the Пошук filter page (phase 785): scrolls to the
  /// services row, opens the sheet, taps each chip of [slugs] and closes it
  /// with «Готово». A category must be chosen already.
  static Future<void> pickSearchServices(
    WidgetTester tester,
    List<String> slugs,
  ) async {
    const Key row = Key('search_services_value');
    await scrollFilterFieldIntoView(tester, row);
    await tester.tap(find.byKey(row));
    await settle(tester);
    for (final String slug in slugs) {
      final Finder chip = find.byKey(Key('search_service_chip_$slug'));
      await tester.ensureVisible(chip);
      await settle(tester);
      await tester.tap(chip);
      await settle(tester);
    }
    await tester.tap(find.byKey(const Key('services_sheet_done')));
    await settle(tester);
  }

  /// Reveals a `salon-manage-staff-card-<userId>` roster card so it is BUILT
  /// and findable, then returns. The single way to locate a roster card.
  ///
  /// `_StaffTab`'s roster is a genuine `SliverGrid.builder`
  /// (`lib/features/salon/presentation/salon_management_profile_screen.dart`,
  /// the `SliverGrid.builder` inside `_StaffTab.build`) spliced into the salon
  /// shell's ONE `CustomScrollView`, so it inflates only the cells the current
  /// viewport needs. `-d flutter-tester`'s window is `Size(800, 600)`;
  /// measured on that surface a 2-column roster lays row 0 out at
  /// y = 435…625 and row 1 at y = 641…831 — row 1 is entirely past the fold
  /// and NOT within the built cache either (a probe found exactly two cards
  /// built, the trailing "add staff" tile unbuilt as well). A widget that was
  /// never BUILT cannot be found by key, so a bare [pumpUntilFound] polls
  /// until it times out and `tester.ensureVisible` throws "Found 0 widgets" —
  /// `project_integration_scroll_filter_into_view`, the same lazily-inflated-
  /// tile trap [scrollFilterFieldIntoView] exists for on the discovery rail.
  ///
  /// Whether a given flow's target lands in row 0 is pure FIXTURE ACCIDENT —
  /// e.g. `FakeBackend.salonAdminOneStaff` self-excludes the viewer's own row,
  /// which leaves the SALON_ADMIN twin's target at cell 1 and inside row 0,
  /// while the SALON_OWNER roster's third member sits at cell 2 and is never
  /// built. That is exactly why this is ONE helper rather than a per-file
  /// judgement call: a fixture gaining one member silently moves a target
  /// below the fold, and every call site is already correct.
  ///
  /// Two behaviours, and both matter:
  ///
  /// 1. It GATES on the grid having loaded (any roster card rendered) before
  ///    dragging anything. Dragging the loading state's scrollable fails
  ///    opaquely from inside `scrollUntilVisible` (`Bad state: No element`)
  ///    instead of reporting a clean, attributed timeout naming the roster.
  /// 2. It NO-OPS — no drag at all — when [card] is already built, so a
  ///    row-0 target behaves exactly as an unrevealed `find.byKey` did.
  ///
  /// Hand-copying this per file is precisely the REUSE-FIRST failure the
  /// project bans: the first two copies had already diverged within one
  /// cycle, one of them missing the loaded-gate. This is the single copy.
  static Future<void> revealRosterCard(
    WidgetTester tester,
    Finder card, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    await pumpUntilFound(
      tester,
      find.byWidgetPredicate(
        (Widget w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith(
              'salon-manage-staff-card-',
            ),
        description: 'any rendered roster staff card',
      ),
      timeout: timeout,
    );
    if (card.evaluate().isNotEmpty) {
      return;
    }
    await tester.scrollUntilVisible(card, 200, maxScrolls: 20);
    await tester.pump();
  }

  /// Phase 9.7 — brings a «Майстри» grid card on screen before it is asserted.
  /// The grid is a lazy `SliverGrid` in the screen's one `CustomScrollView`
  /// (phase 368), so a card below the 800x600 fold may not be built yet: it is
  /// first dragged into existence along that outer scrollable, then scrolled
  /// fully into view.
  ///
  /// Promoted from `public_salon_profile_flow_test.dart` (phase 385) — the
  /// owner-visibility flow drives the same grid; one copy, REUSE-FIRST.
  ///
  /// The search always starts from the top, so a card ABOVE an already-scrolled
  /// viewport (disposed by the lazy grid) is found too, not just one below it.
  static Future<void> revealPublicMasterCard(
    WidgetTester tester,
    Finder card,
  ) async {
    if (card.evaluate().isEmpty) {
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
    }
    if (card.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 20,
      );
    }
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
  }

  // ── Boot ──────────────────────────────────────────────────────────────────

  /// Phase 676 — boots the REAL app with the server's «Google is on» flag
  /// forced and [sheet] replacing ONLY the on-device Google sheet. Everything
  /// else (repository, interceptors, router, screens) is production code on
  /// the fake backend's `/auth/social/*` routes.
  static Future<GoRouter> bootWithGoogle(
    WidgetTester tester,
    FakeBackend fakeBackend,
    SocialSignInService sheet, {
    FakeSecureStorage? storage,
  }) {
    return boot(
      tester,
      fakeBackend,
      storage: storage,
      extraOverrides: googleOverrides(sheet),
    );
  }

  /// The two overrides [bootWithGoogle] installs (Google enabled + the scripted
  /// [sheet]), for a flow that needs a custom [boot] (e.g. a push-tap
  /// dispatcher) AND Google. Phase 677.
  static List<Object> googleOverrides(SocialSignInService sheet) => <Object>[
    socialProvidersProvider.overrideWith(
      FakeSocialProviders.with_(const <SocialProvider>{SocialProvider.google}),
    ),
    socialSignInServiceProvider.overrideWithValue(sheet),
  ];

  /// Phase 676 — taps «Продовжити з Google» on the login screen.
  static Future<void> tapLoginGoogle(WidgetTester tester) async {
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('login-google')),
    );
    await tester.pumpAndSettle();
  }

  /// Pumps the REAL app with the fake backend and fixed-clock overrides.
  ///
  /// Returns the live [GoRouter] instance wired into [MaterialApp.router] so
  /// tests can assert the current location via [location]/[expectLocation]
  /// and navigate programmatically without relying on [GoRouter.of(context)],
  /// which fails at the [MaterialApp] level (requires a descendant context).
  ///
  /// After this call the app is sitting on /login (the fake [SecureStorage] has
  /// no stored refresh token → [AuthNotifier] settles to Unauthenticated →
  /// redirect to /login). Call [loginAs] to advance to an authenticated home.
  ///
  /// RC1 fix: sets [AppStartTime] to 5 s ago so the splash-duration gate
  /// (3 000 ms) is already satisfied when the first [pumpAndSettle] runs.
  /// Call [tearDownHarness] in [tearDown] to reset this state between tests.
  /// [storage] lets a caller inject its OWN [FakeSecureStorage] so it can read
  /// the refresh token before/after a flow (e.g. the logout-wipe assertion).
  /// When omitted, boot constructs a fresh one. Either way the harness installs
  /// EXACTLY ONE [secureStorageProvider] override — passing a storage via
  /// [extraOverrides] would override the provider twice (Riverpod 3.x throws
  /// "Tried to override a provider twice within the same container"). The caller
  /// already holds the instance it passed in, so the storage is reachable for
  /// assertions without a separate accessor.
  ///
  /// [retry] is forwarded to [ProviderScope.retry], which sets the retry
  /// policy for EVERY provider in the harness container. It exists for one
  /// specific need: asserting a FAILURE surface (an error state and its
  /// «retry» affordance).
  ///
  /// Riverpod 3 retries a failed provider automatically — ten times, with
  /// exponential backoff (`ProviderContainer.defaultRetry`: 200 ms doubling
  /// to a 6 400 ms ceiling, ~38 s in total). Until that budget is spent the
  /// provider re-enters `AsyncLoading` between attempts, so `AsyncValue.when`
  /// keeps taking its `loading` branch and the `error` branch never renders.
  /// A test that stubs a failing endpoint and then looks for the error state
  /// therefore finds the LOADING state instead — not because the error state
  /// is broken, but because the framework is still transparently retrying
  /// underneath it.
  ///
  /// Passing `(_, _) => null` disables that auto-retry so the failure surfaces
  /// on the first attempt, letting the test assert the error branch and its
  /// manual «retry» button deterministically and in milliseconds rather than
  /// after a 38-second real-time wait. It changes NOTHING about the app's own
  /// behaviour — only how long the harness waits before observing it.
  ///
  /// DEFAULT = THE PRODUCTION PREDICATE
  /// ----------------------------------
  /// [retry] defaults to [beauticaProviderRetry] — the very predicate
  /// `main.dart` installs on the root scope — so an E2E boot resolves error
  /// paths exactly as the shipped app does. The paragraphs above describe
  /// `ProviderContainer.defaultRetry`, which this harness used to inherit by
  /// defaulting to `null`; that made every flow validate a blanket-retry policy
  /// production had already removed, so a deterministic failure the user would
  /// see as an error screen was silently retried away in test. The E2E tier is
  /// the LAST place that skew should exist — its whole claim is "this is the
  /// real app".
  static Future<GoRouter> boot(
    WidgetTester tester,
    FakeBackend fakeBackend, {
    FakeSecureStorage? storage,
    List<Object> extraOverrides = const <Object>[],
    Duration? Function(int retryCount, Object error)? retry =
        beauticaProviderRetry,
    // mobile-qa (2026-08-02, backlog :226 audit) — optionally overrides the
    // injected `clockProvider` instant away from [kFixedNow]. `null` (every
    // existing call site) preserves the exact prior behaviour. Passed
    // straight through to [e2eProviderOverrides] — NOT via [extraOverrides],
    // which would double-override `clockProvider` and throw ("Tried to
    // override a provider twice within the same container", see that
    // function's own doc comment for the identical `secureStorageProvider`
    // trap).
    DateTime Function()? clock,
    // Phase 069 — mounts the push-tap dispatcher from the FIRST frame, as
    // `BeauticaApp` does (a cold-start tap must wait out the splash).
    bool mountPushTapDispatcher = false,
    // Phase 438 — mounts the forced-update gate in the MaterialApp.router
    // builder, as `BeauticaApp` does. Off by default (no `/app/config` call).
    bool mountUpdateGate = false,
    // M542 — mounts the signed-in category-icon prefetch
    // (`categoryIconUrlsProvider`), as `BeauticaApp` does. Off by default.
    bool mountCategoryIconPrefetch = false,
    // Phase 617 — mounts the background photo-upload pill host in the
    // MaterialApp.router builder, as `BeauticaApp` does. Off by default.
    bool mountUploadPill = false,
    // Phase 410 — the `diagnosticsStoreProvider` backing store, passed
    // straight to [e2eProviderOverrides] (NOT via [extraOverrides]: double
    // override). `null` → a fresh in-memory fake per boot.
    DiagnosticsStore? diagnostics,
  }) async {
    // ── SHARED BOOT POLICY — ONE definition, BOTH E2E tiers ─────────────────
    //
    // Overflow guard, off-screen-tap guard
    // (`WidgetController.hitTestWarningShouldBeFatal`), text-input mock
    // registration, timezone database, and the splash-gate priming all live in
    // `e2e_boot_policy.dart` and are applied by this ONE call. They used to be
    // inlined here AND hand-mirrored in
    // `integration_test/patrol/support/patrol_harness.dart` — which drifted
    // (the tap guard reached only this tier), so the whole patrol tier kept the
    // flake class the guard removes. Add new cross-tier policy THERE, never
    // here, or the mirror comes back. See that file's header for the full
    // rationale and for what is deliberately NOT shared.
    applyE2eBootPolicy(tester);

    final effectiveStorage = storage ?? FakeSecureStorage();

    await tester.pumpWidget(
      ProviderScope(
        retry: retry,
        // ProviderScope.overrides accepts List<Override>; we cast so callers
        // can pass a plain list without importing the internal Override type.
        // ignore: avoid_dynamic_calls
        overrides: <Object>[
          ...e2eProviderOverrides(
            fakeBackend: fakeBackend,
            storage: effectiveStorage,
            clock: clock,
            diagnostics: diagnostics,
          ),
          ...extraOverrides,
        ].cast(),
        child: E2eHarnessApp(
          mountPushTapDispatcher: mountPushTapDispatcher,
          mountUpdateGate: mountUpdateGate,
          mountCategoryIconPrefetch: mountCategoryIconPrefetch,
          mountUploadPill: mountUploadPill,
        ),
      ),
    );

    // Allow the splash screen to resolve and the auth guard to redirect to
    // /login (unauthenticated cold start) or the role-appropriate home.
    // Bounded by [settleTimeout] (Fix #2) so a hang here cannot wedge the
    // shared aggregated isolate.
    await settle(tester);

    // AGGREGATION FIX (Phase 17.3) — unmount the app tree at tearDown.
    //
    // all_tests.dart runs all 5 E2E flows in ONE isolate via
    // group('<flow>', <flow>.main). flutter_test does NOT fully reset the
    // persistent overlay between testWidgets in a shared isolate (the suites
    // used to run as 5 separate processes). Without an explicit unmount, the
    // prior test's MaterialApp.router / Navigator / overlay entries survive
    // into the next test, overlaying the fresh /login screen — the
    // login_submit button ends up under RenderOffstage/RenderAbsorbPointer,
    // tester.tap() "would not hit test", _submit() never runs, and
    // fb.loginCalls stays 0 (failing the 2nd/3rd login flow).
    //
    // addTearDown runs LIFO, BEFORE the flow's own
    // tearDown(AppHarness.tearDownHarness), so it fully unmounts the current
    // MaterialApp.router (Navigator + all overlay entries) and disposes the
    // ProviderScope/keepAlive router container before the next test boots.
    addTearDown(() async {
      // RESILIENT UNMOUNT (Phase 17.3 cascade guard) — when a test TIMES OUT,
      // its in-flight pump is interrupted and the shared LiveTest binding can be
      // left mid-frame. An unguarded pumpWidget/pumpAndSettle here then collides
      // with that interrupted pump and corrupts the binding for EVERY subsequent
      // test in the isolate — one per-test timeout cascades into 50 failures.
      //
      // BOUNDED, NOT SILENT (was: unbounded `pumpAndSettle()` — the framework
      // default 10-MINUTE timeout — inside a bare `catch (_) {}`). That used to
      // mean two different failure modes were indistinguishable from "clean
      // teardown": a genuinely wedged binding could hang here for up to 10
      // minutes before the SUITE-level runner gave up, and even a fast failure
      // was thrown away silently, so a real regression in the unmount path
      // could never surface as a test failure — only as a mysteriously slow or
      // stuck run. Both `pumpWidget` and the settle are now bounded by
      // [settleTimeout]/[_settleWallClockBound] via [settle], and neither
      // exception is swallowed: a wedged binding now fails the CURRENT test's
      // teardown loudly and attributably, exactly the outcome
      // [_settleWallClockBound]'s doc comment describes as strictly better
      // than an unbounded hang. If this starts firing on a previously-green
      // test, that is a REAL pre-existing teardown problem the old
      // `catch (_) {}` was hiding — do not re-add the swallow to silence it.
      await tester
          .pumpWidget(const SizedBox.shrink())
          .timeout(
            _settleWallClockBound,
            onTimeout: () {
              throw TestFailure(
                'AppHarness.boot teardown: pumpWidget(SizedBox.shrink()) did not '
                'return within ${_settleWallClockBound.inSeconds}s while '
                'unmounting after the test — the binding is likely wedged from an '
                'earlier interrupted pump. This used to be silently swallowed by '
                'a bare catch (_) {}; it now surfaces so a wedged binding is '
                'visible instead of hidden.',
              );
            },
          );
      await settle(tester);
    });

    // RC2 — read the live GoRouter from the ProviderScope container. The
    // container is accessible from the ProviderScope element's context.
    // appRouterProvider is keepAlive: true and is guaranteed to be
    // initialized after pumpAndSettle() because _HarnessApp calls
    // ref.watch(appRouterProvider) in its build().
    final container = ProviderScope.containerOf(
      tester.element(find.byType(E2eHarnessApp)),
    );
    return container.read(appRouterProvider);
  }

  // ── Router location (push-safe) ──────────────────────────────────────────

  /// Resolves the router's current logical location, correctly accounting for
  /// an [ImperativeRouteMatch] — the match kind [GoRouter.push] (i.e.
  /// `context.push`) produces. go_router 17.x DELIBERATELY EXCLUDES
  /// [ImperativeRouteMatch] entries from both [RouteMatchList.uri] and
  /// [RouteMatchList.fullPath] (see go_router's `match.dart`,
  /// `RouteMatchList.uri` doc comment + `_generateFullPath`'s
  /// `match is! ImperativeRouteMatch` filter). So reading either directly
  /// after a push keeps reporting the PRE-push location FOREVER, even though
  /// the push succeeded and the new screen is mounted.
  ///
  /// This is not hypothetical: it shipped twice — `ab34c0a` (nav-bar-hide)
  /// and again in `master_bookings_flow_test.dart` /
  /// `logout_flow_test.dart` (the latter is also the true root cause of the
  /// long-standing "btn-menu-master not navigating" backlog MEDIUM, which was
  /// never a real navigation regression). `scripts/forbid_naive_router_location.sh`
  /// now gates every other direct `.uri` / `.fullPath` read in `test/` and
  /// `integration_test/` — route through THIS helper instead.
  ///
  /// Resolution: if the last top-level match is an [ImperativeRouteMatch],
  /// read the location from ITS OWN nested `matches.uri` (the match list
  /// produced by that specific push); otherwise (a plain redirect outcome —
  /// no push on top) [RouteMatchList.uri] is already correct.
  ///
  /// NOTE: flows that push ON TOP OF a `StatefulShellRoute` branch (the
  /// CLIENT shell) resolve location differently —
  /// `currentConfiguration.matches.last.matchedLocation` walks the shell's
  /// own leaf chain and is intentionally NOT this helper (see
  /// `salon_booking_flow_test.dart` / `service_preselection_flow_test.dart`
  /// for that variant and why it diverges).
  static String location(GoRouter router) {
    final RouteMatchList configuration =
        router.routerDelegate.currentConfiguration;
    final RouteMatchBase? lastMatch = configuration.matches.isEmpty
        ? null
        : configuration.matches.last;
    final Uri uri = lastMatch is ImperativeRouteMatch
        ? lastMatch.matches.uri
        : configuration.uri;
    return uri.toString();
  }

  /// Resolves the current location for a flow that PUSHES ON TOP OF a
  /// [StatefulShellRoute] branch (the CLIENT 5-tab shell).
  ///
  /// [location] is the wrong resolver there: every route reached after the
  /// initial branch root (a salon/master profile, the booking sub-routes) is
  /// pushed imperatively ONTO the shell, so `configuration.uri` keeps
  /// reporting the BRANCH ROOT (`/search`) rather than the displayed screen,
  /// and [location]'s own `ImperativeRouteMatch` unwrap resolves the push's
  /// nested match list, not the shell's leaf chain.
  /// `matches.last.matchedLocation` is what go_router's own
  /// [ImperativeRouteMatch] uses internally and is always the full absolute
  /// path (see go_router's `match.dart`), so it reflects the real current
  /// screen regardless of shell nesting.
  ///
  /// Collapsed here (2026-07-22 audit) from three hand-copied duplicates in
  /// `salon_booking_flow_test.dart`, `service_preselection_flow_test.dart` and
  /// `independent_multi_service_booking_flow_test.dart`, so the shell variant
  /// gets the same [expectLocation] matching rule as everything else instead
  /// of drifting on its own.
  static String shellLocation(GoRouter router) {
    // router-location-ok: the shell-push resolver deliberately reads the leaf
    // match chain; see this method's doc comment for why `.uri` is wrong here.
    return router
        .routerDelegate
        .currentConfiguration
        .matches
        .last
        .matchedLocation;
  }

  /// Resolves the current location for a route reached via `context.push`
  /// that is NESTED under the currently-active [StatefulShellRoute] branch's
  /// OWN route tree — e.g. `/search/results`, declared in app_router.dart as
  /// a child `GoRoute` of `/search` inside the CLIENT shell's search branch
  /// ("Nested under the search branch so it pushes onto that branch's
  /// navigator"), as opposed to a route declared entirely outside the shell.
  ///
  /// Neither [location] nor [shellLocation] resolves this shape:
  ///  * [location]'s only special case is "the TOP-level match IS an
  ///    [ImperativeRouteMatch]". But [RouteMatchList.push] (go_router's
  ///    `match.dart`, `_createNewMatchUntilIncompatible`) recurses INTO the
  ///    existing top-level [ShellRouteMatch] — rather than appending a new
  ///    top-level entry — whenever the freshly-matched target's own top
  ///    segment is the SAME shell route already active. So `matches.last`
  ///    stays a [ShellRouteMatch], the special case never fires, and
  ///    [location] falls back to the stale pre-push `configuration.uri`
  ///    (confirmed empirically: it keeps reading `/search` after a push to
  ///    `/search/results`).
  ///  * [shellLocation] reads `matches.last.matchedLocation` — but
  ///    [ShellRouteMatch.copyWith] (what `push` uses to graft the new leaf
  ///    in) never updates `matchedLocation`; it stays whatever it was when
  ///    THIS [ShellRouteMatch] was first created (the branch's own root), so
  ///    it is equally stale for this shape (also confirmed empirically —
  ///    both resolvers report `/search`, never `/search/results`).
  ///
  /// This mirrors go_router's OWN internal recovery for exactly this shape
  /// (`GoRouteInformationParser.restoreRouteInformation`): drill through
  /// [ShellRouteMatch.matches] until an [ImperativeRouteMatch] surfaces, then
  /// read ITS OWN freshly-matched nested `RouteMatchList.uri` — which [push]
  /// DOES set correctly, it is only the outer wrapper(s) that go stale.
  /// Falls back to [location] if no nested [ImperativeRouteMatch] is found
  /// (a plain, non-nested case — behaves identically to [location] there).
  static String nestedPushLocation(GoRouter router) {
    RouteMatchBase match =
        router.routerDelegate.currentConfiguration.matches.last;
    while (match is! ImperativeRouteMatch) {
      if (match is ShellRouteMatch && match.matches.isNotEmpty) {
        match = match.matches.last;
      } else {
        break;
      }
    }
    if (match case final ImperativeRouteMatch imperative) {
      // router-location-ok: reading the resolved push's OWN nested match
      // list (not the stale outer `currentConfiguration.uri`) is exactly
      // what this drill-down resolver exists to do.
      return imperative.matches.uri.toString();
    }
    return location(router);
  }

  /// [expectLocation] for a route reached via [nestedPushLocation]'s shape —
  /// a `context.push` nested under the currently-active shell branch's own
  /// route tree (see [nestedPushLocation]'s doc comment).
  static void expectNestedPushLocation(GoRouter router, String expected) =>
      _expectPath(
        nestedPushLocation(router),
        expected,
        'AppHarness.expectNestedPushLocation',
      );

  /// Convenience assertion built on [location]. See [expectShellLocation] for
  /// the [StatefulShellRoute] variant.
  ///
  /// MATCHING IS SEGMENT-AWARE, NOT `startsWith` (2026-07-22 audit)
  /// --------------------------------------------------------------
  /// This helper used to assert `startsWith(expected)`, and 26 hand-copied
  /// duplicates of it across `integration_test/` did the same. A raw prefix
  /// match is far weaker than it reads:
  ///   • `expectLocation(router, RouteNames.home)` reduces to
  ///     `startsWith('/')` — TRUE for every one of the ~59 routes in the app.
  ///     Two flows shipped that exact assertion believing it pinned a landing
  ///     screen.
  ///   • `expectLocation(router, '/booking')` silently accepts
  ///     `/bookings/abc` — a different screen in a different shell branch.
  ///
  /// The rule is the one production already uses at
  /// `lib/routing/auth_redirect.dart:291`: equal, or followed by a `/`
  /// separator. A `?` boundary is accepted too, because [location] returns the
  /// full URI including any query string (e.g. `/invite/accept?token=…`),
  /// which `matchedLocation` never carries.
  ///
  /// Flows that need something else (exact equality against a location WITH a
  /// query, `isNot(...)`, etc.) should call [location] directly.
  static void expectLocation(GoRouter router, String expected) =>
      _expectPath(location(router), expected, 'AppHarness.expectLocation');

  /// [expectLocation] for flows that push on top of a [StatefulShellRoute]
  /// branch — same matching rule, resolved via [shellLocation].
  static void expectShellLocation(GoRouter router, String expected) =>
      _expectPath(
        shellLocation(router),
        expected,
        'AppHarness.expectShellLocation',
      );

  /// Shared segment-aware comparison behind [expectLocation] /
  /// [expectShellLocation].
  static void _expectPath(String current, String expected, String caller) {
    // `'/'` can never be a meaningful expectation: EVERY location starts with
    // it, so the assertion is unfalsifiable. Fail loudly at the call site
    // rather than passing vacuously. Assert an exact landing path instead
    // (`RouteNames.clientHome`, `RouteNames.masterProfile`, …); if you really
    // do mean the literal `/` route, use `expect(AppHarness.location(router),
    // equals(RouteNames.home))`.
    expect(
      expected,
      isNot('/'),
      reason:
          '$caller was handed "/" — every location in the app satisfies that, '
          'so the assertion can never fail. Assert the concrete landing route '
          'instead, or use expect(AppHarness.location(router), equals("/")).',
    );

    final bool matches =
        current == expected ||
        current.startsWith('$expected/') ||
        current.startsWith('$expected?');

    expect(
      matches,
      isTrue,
      reason:
          'Expected router location to be $expected (or a sub-route of it), '
          'got $current',
    );
  }

  // ── Tear-down ─────────────────────────────────────────────────────────────

  /// Undoes the per-test half of the shared boot policy — see
  /// [resetE2eBootPolicy] for the full rationale (splash-gate reset + the
  /// host-side GL settle delay the CI emulator needs between relaunches).
  ///
  /// Must be called in [tearDown] in every test file that uses [boot], so the
  /// splash-gate override does not leak into subsequent tests. Idempotent.
  ///
  /// Delegates rather than reimplements: the patrol tier's own
  /// `PatrolHarness.tearDownHarness` calls the SAME function, so the two can no
  /// longer drift apart (they previously carried two hand-copied bodies).
  static Future<void> tearDownHarness() {
    // Phase 694 — a test that failed mid-hold must not leave a GET waiting.
    e2eBackend?.releaseGets();
    // Phase 758 — the painted small copies are process-global.
    debugResetPaintedSmallCopies();
    return resetE2eBootPolicy();
  }

  // ── Text-field introspection ──────────────────────────────────────────────

  /// The live text currently held by the [EditableText] under [fieldKey], or
  /// `null` when no such field is mounted.
  ///
  /// Reads [EditableTextState.textEditingValue] rather than the widget's
  /// controller so it reflects what the ENGINE-side editing state actually
  /// committed — which is exactly what silently diverges from the value passed
  /// to `tester.enterText` when the text-input mock is unregistered (see the
  /// `testTextInput.register()` comment in [boot]).
  ///
  /// The project's field keys sit on composite widgets (e.g.
  /// `NeumorphicTextField`), so the [EditableText] is looked up as a
  /// DESCENDANT, not as the keyed widget itself.
  static String? _fieldText(WidgetTester tester, String fieldKey) {
    final Finder editable = find.descendant(
      of: find.byKey(ValueKey<String>(fieldKey)),
      matching: find.byType(EditableText),
    );
    if (editable.evaluate().isEmpty) return null;
    return tester
        .state<EditableTextState>(editable.first)
        .textEditingValue
        .text;
  }

  /// Asserts the field under [fieldKey] actually holds [expected].
  ///
  /// Use immediately after `tester.enterText` on any shared path that must work
  /// in non-debug builds: an unregistered text-input mock makes `enterText` a
  /// SILENT no-op once asserts are stripped, and without this check the failure
  /// only surfaces much later as a misleading tap/navigation assertion.
  static void _expectFieldText(
    WidgetTester tester,
    String fieldKey,
    String expected,
  ) {
    expect(
      _fieldText(tester, fieldKey),
      expected,
      reason:
          'tester.enterText did not land in "$fieldKey". In a non-debug build '
          'this is almost always the unregistered text-input mock: enterText '
          'posts its editing state with client id -1 '
          '(IntegrationTestWidgetsFlutterBinding.registerTestTextInput == '
          'false), and the -1 escape hatch in '
          'TextInput._handleTextInputInvocation lives inside an '
          'assert(() {...}()) block that profile/release STRIPS, so the value '
          'is discarded without error. AppHarness.boot must call '
          'tester.binding.testTextInput.register() — check it is still there.',
    );
  }

  /// Pumps until [FakeBackend.loginCalls] advances past [callsBefore], and
  /// reports whether it did — WITHOUT throwing.
  ///
  /// The non-throwing contract is the point. [pumpUntilCondition] is the right
  /// tool when a missing condition IS the failure, but here a negative result
  /// is a legitimate branch: [loginAs] wants to retry the tap once and, failing
  /// that, report through its own field-aware diagnostic (which names WHY the
  /// submit did not take — dropped `enterText` vs. an absorbed tap). Throwing a
  /// generic "condition never came true" here would pre-empt that far better
  /// message.
  ///
  /// Bounded well under [settleTimeout] — [FakeBackend] serves from memory, so
  /// anything approaching this bound is a genuine "the tap never landed", not
  /// slowness.
  static Future<bool> _pumpUntilLoginDispatched(
    WidgetTester tester,
    FakeBackend fakeBackend,
    int callsBefore, {
    Duration timeout = const Duration(seconds: 5),
    Duration step = const Duration(milliseconds: 50),
  }) async {
    final _PollDeadline deadline = _PollDeadline(timeout);
    while (fakeBackend.loginCalls == callsBefore) {
      if (deadline.expired) return false;
      await deadline.pump(tester, step);
    }
    return true;
  }

  // ── Convenience: drive the login flow to completion ───────────────────────

  /// Drives the real login form with the fixture email for [role], taps Submit,
  /// and waits for the app to settle on the authenticated home screen.
  ///
  /// Navigation is key-driven (no raw-text tap drivers per policy).
  static Future<void> loginAs(
    WidgetTester tester,
    FakeBackend fakeBackend,
    UserRole role, {
    // M515 (AUTH-46) — ADDITIVE: what to type into «Телефон або email»
    // (e.g. `067 123 45 67`); `null` keeps the persona's email.
    String? identifier,
  }) async {
    fakeBackend.currentRole = role;

    final email =
        identifier ??
        switch (role) {
          UserRole.client => 'client@beautica.ua',
          UserRole.salonOwner => 'owner@beautica.ua',
          // Must match `_adminUserJson.email` in fake_backend.dart. Without this
          // arm an admin login fell through to the master persona's address; that
          // is harmless ONLY because the fake's login handler ignores the
          // submitted credentials and branches on `currentRole` — the moment it
          // actually checks them, the omission becomes a silent wrong-persona
          // login. (mobile-qa 21.14 F2.)
          UserRole.salonAdmin => 'admin@beautica.ua',
          // Must match `_salonMasterUserJson.email` in fake_backend.dart — same
          // reasoning as the SALON_ADMIN arm above (mobile-qa, Phase 309-311
          // track, 2026-09-06 gap-closure).
          UserRole.salonMaster => 'salonmaster@beautica.ua',
          UserRole.independentMaster => 'master@beautica.ua',
        };

    // Drain any in-flight splash→login redirect / route transition BEFORE
    // touching the form. Flake guard (phase 17.1): boot()'s single pumpAndSettle
    // can return just before the auth-resolution microtask fires the
    // /splash→/login redirect, so without this the form is mid-transition. A tap
    // during a transition lands on the route barrier (RenderAbsorbPointer /
    // RenderOffstage / RenderIgnorePointer in the hit path) and is SWALLOWED, so
    // _submit() never runs (loginCalls stays 0 → "Expected 1, Actual 0").
    // Bounded by [settleTimeout] (Fix #2): a hang here fails ONE test cleanly
    // instead of corrupting the shared isolate's binding mid-frame.
    await settle(tester);

    // READINESS, NOT EXISTENCE (phase 26.x flake fix). `settle` only proves no
    // frame is scheduled — it does NOT prove the login form is mounted. Any
    // change that shifts auth resolution by even one microtask (e.g. adding an
    // interceptor to FakeBackend's Dio, which inserts an extra async hop into
    // every response) can make the settle above return while the router is
    // still on /splash, and the very next `enterText` then fails with
    // "Found 0 widgets with key [<'login_email'>]". Wait on the widgets we are
    // about to drive instead of assuming the settle implied them.
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('login_email')),
    );
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey<String>('login_password')),
    );

    // We should be on the login screen — fill the fields and submit.
    await tester.enterText(
      find.byKey(const ValueKey<String>('login_email')),
      email,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('login_password')),
      'Secret1234',
    );
    await settle(tester);

    // TEXT-INJECTION GUARD — assert the fields ACTUALLY took the text before
    // blaming the tap. `tester.enterText` posts its editing state with the
    // connection id `TestTextInput._client ?? -1`, and
    // `IntegrationTestWidgetsFlutterBinding.registerTestTextInput` is `false`,
    // so the id is `-1` unless `boot()` registered the mock. The `-1` escape
    // hatch in `TextInput._handleTextInputInvocation` sits inside an
    // `assert(() {...}())`, which profile/release STRIPS — so in a non-debug
    // build the value is silently discarded and every field stays empty.
    //
    // This assertion converts that silent drop into a one-line diagnosis AT THE
    // CAUSE, in any build mode. It is the regression test for the
    // `testTextInput.register()` call in [boot] (see its comment).
    _expectFieldText(tester, 'login_email', email);
    _expectFieldText(tester, 'login_password', 'Secret1234');

    // Ensure the submit button is on-screen + interactive before tapping
    // (best-effort: only scrolls if the form has a Scrollable ancestor).
    final Finder submit = find.byKey(const ValueKey<String>('login_submit'));

    // Existence first — otherwise `ensureVisible` throws "Found 0 widgets" and
    // the bare `catch (_)` below SWALLOWS it, deferring the failure to the tap
    // where it reads as an unrelated absorption problem.
    await pumpUntilFound(tester, submit);
    try {
      await tester.ensureVisible(submit);
      await settle(tester);
    } catch (_) {
      // No scrollable ancestor / already fully visible — nothing to do.
    }

    // …then INTERACTABILITY. `hitTestable()` is the readiness condition the
    // plain finder cannot express: during an in-flight route transition the
    // login subtree is mounted but sits under a RenderAbsorbPointer /
    // RenderIgnorePointer / RenderOffstage, so it EXISTS while every tap on it
    // is swallowed (see the flake-guard comment at the top of this method).
    // Waiting on `.hitTestable()` — the idiom already used across the
    // client_search / public_salon / service_duplicate flows — waits for the
    // barrier to lift rather than retrying the tap and hoping.
    await pumpUntilFound(tester, submit.hitTestable());

    // Tap submit and confirm it actually triggered _submit(). If the tap was
    // absorbed (loginCalls did not advance), settle and retry ONCE, then fail
    // loudly AT THE CAUSE rather than as a confusing downstream navigation
    // assertion. loginCalls is captured relative to its prior value so repeat
    // loginAs() calls within one test stay correct.
    final int callsBefore = fakeBackend.loginCalls;
    await tester.tap(submit);

    // WAIT ON THE OBSERVABLE, NOT A PUMP COUNT.
    //
    // This used to be a bare `pump(); pump();` followed by
    // `if (loginCalls == callsBefore) { retry }` — i.e. it treated "two frames
    // elapsed" as "the request has definitely been dispatched". That is the
    // same existence-vs-readiness assumption as the finders above, just
    // expressed on a frame count instead of a widget, and it is FALSE the
    // moment anything adds an async hop to the Dio pipeline. Installing
    // ErrorMapperInterceptor on FakeBackend's Dio does exactly that: even an
    // onError-only interceptor is walked by Dio's request chain, so the adapter
    // handler (which increments [FakeBackend.loginCalls]) now lands one
    // microtask later than it used to.
    //
    // The concrete failure that produced: tap #1 SUCCEEDS, `loginCalls` has not
    // caught up after two pumps, the guard concludes "absorbed" and enters the
    // retry branch — but its `settle()` lets the login complete and the router
    // navigate to the authenticated home, so `login_submit` is gone and the
    // retry `tap()` dies with "Found 0 widgets with key [<'login_submit'>]".
    // A green login was reported as an absorbed tap.
    //
    // Polling the counter is not a sleep and not a retry mask: `loginCalls` IS
    // the condition the guard wants to know about, and the bound is short
    // (FakeBackend answers from memory in well under a frame). The retry below
    // is now reachable ONLY when the call genuinely never happened.
    final bool dispatched = await _pumpUntilLoginDispatched(
      tester,
      fakeBackend,
      callsBefore,
    );
    if (!dispatched) {
      await settle(tester);
      // Re-check interactability before tapping again. Without this the retry
      // can fire at a moment when the login screen has already been replaced,
      // turning a recoverable situation into a raw "Found 0 widgets" crash that
      // buries the honest diagnostic below.
      if (submit.hitTestable().evaluate().isNotEmpty) {
        await tester.tap(submit);
        // Result deliberately not captured: the expect() below reads
        // `loginCalls` directly and is the single authority on the outcome.
        await _pumpUntilLoginDispatched(tester, fakeBackend, callsBefore);
      }
    }
    // DIAGNOSE HONESTLY. The pre-2026-07-22 version of this guard asserted
    // "the button was absorbed by an in-flight overlay/route transition"
    // unconditionally — which was FLATLY WRONG on the profile drive (the real
    // cause was silently-dropped `enterText`, see [boot]) and cost a full
    // investigation. Re-read the fields AT THE POINT OF FAILURE and only claim
    // absorption when they are actually populated; otherwise say so plainly.
    // A guard that confidently states the wrong cause is worse than one that
    // admits it does not know.
    final String? emailAtFailure = _fieldText(tester, 'login_email');
    final String? passwordAtFailure = _fieldText(tester, 'login_password');
    final bool fieldsPopulated =
        (emailAtFailure != null && emailAtFailure.isNotEmpty) &&
        (passwordAtFailure != null && passwordAtFailure.isNotEmpty);
    expect(
      fakeBackend.loginCalls,
      greaterThan(callsBefore),
      reason: fieldsPopulated
          ? 'login_submit tap did not trigger _submit(), and BOTH credential '
                'fields are populated at the point of failure '
                '(login_email="$emailAtFailure") — so the most likely cause is '
                'the button being absorbed by an in-flight overlay/route '
                'transition (see the app_harness flake guard).'
          : 'login_submit tap did not trigger _submit(), and the credential '
                'fields are NOT populated at the point of failure '
                '(login_email=${emailAtFailure == null ? '<not mounted>' : '"$emailAtFailure"'}, '
                'login_password=${passwordAtFailure == null ? '<not mounted>' : '${passwordAtFailure.length} chars'}) '
                '— LoginScreen._submit() bailed at its own empty-field '
                'validation. This is NOT tap absorption. Either the screen was '
                'remounted between enterText and the tap, or the injected text '
                'was dropped (see the testTextInput.register() comment in '
                'AppHarness.boot).',
    );

    // Pump until all auth microtasks and router redirects settle:
    //   1. pump()     — tap event is processed; _submit() suspends at await login()
    //   2. pump()     — login() HTTP fake-backend call resolves (microtask),
    //                    authProvider → AsyncData(Authenticated), AuthRefreshNotifier
    //                    fires, GoRouter redirect runs, router navigates
    //   3. pump()     — Router widget rebuilds with new route; new screen mounts;
    //                    masterProfileProvider fetch fires (for INDEPENDENT_MASTER)
    //   4–5. pump()   — masterProfileProvider resolves; AnimationController.forward()
    //                    starts the 1100 ms entrance animation
    //   pumpAndSettle — advances the fake clock through the full animation duration
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await settle(tester);
  }
}

// The real MaterialApp.router that this harness pumps is [E2eHarnessApp], in
// `e2e_boot_policy.dart`. It used to be a private `_HarnessApp` here plus a
// byte-identical private `_PatrolHarnessApp` in the patrol harness — one more
// strand of the mirror this refactor removed.
