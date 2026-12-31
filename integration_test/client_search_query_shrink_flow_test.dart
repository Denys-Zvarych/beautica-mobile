// Search-query SHRINK round trip — E2E regression coverage (Step 2.7 Rule 3b).
//
// WHY THIS FILE EXISTS
// --------------------
// Every other search test types a term UP from an empty box. The defect that
// started this whole chain went the other way: a user who had already searched
// «манікюр», was looking at its results, went back and shortened the term to
// «ма». `setQuery` hit a bare `return`, so the PREVIOUS query stayed applied —
// the screen kept the old result set and the old applied term, and the
// only signal that anything had been rejected was an 11 sp muted grey line that
// read as decoration. Tapping «Показати майстрів» then re-ran a search for a
// term the user had already edited away.
//
// `search_filters_screen_test.dart`'s CTA-gate group pins the gate, but it does
// so on a FRESH screen with nothing ever applied — so it proves "a short term
// cannot push", not "a short term cannot resurrect the term before it". The
// distinction is the entire bug. Only a journey that has genuinely applied a
// term, rendered its results, and come back can tell the two apart, and only an
// integration flow can carry the applied query, the keepAlive draft, the two
// screens and the HTTP boundary in one piece of state.
//
// This file drives that journey against a real Dio boundary, and pins:
//   1. 1–2 characters is no error WHILE TYPING (phase 778 D3); the red ring and
//      the line come when «Показати майстрів» is tapped, and it opens nothing.
//   2. an EMPTY box is valid, no error.
//   3. shrinking below 3 clears the APPLIED query         → asserted directly
//      off the live keepAlive controller, and observably: the completed term
//      reaches the wire as ITSELF, never as the pre-shrink term.
//   4. tapping below 3 neither navigates nor fires a request.
//   5. both escape hatches work                           → test 1 completes
//      the word, test 2 empties the box.
//   6. the typed 1–2 characters SURVIVE and are never overwritten.
//
// LOCALITY IS SEEDED, NOT PICKED
// ------------------------------
// The saved profile locality (Київська → Київ) is seeded on the FakeBackend so
// the Пошук screen's own prefill resolves the cascade without driving the picker
// sheets.
//
// PUMPING POLICY (measured — do not "simplify" back to pumpAndSettle)
// -------------------------------------------------------------------
// `pumpAndSettle` HANGS once the results screen is mounted: something in that
// subtree keeps the frame pipeline non-quiescent, so settling never completes
// and the test dies with `_pendingFrame == null`. Every wait that spans a
// mounted results screen — including the POP back off it — therefore uses
// bounded `pump(Duration)` calls via [settleResults]. This is not the banned
// pump-as-sleep idiom; a bounded pump is the only deterministic way to advance a
// screen that never goes quiescent.
//
// KEY POLICY: every interaction is key-based. The error line is asserted through
// its `Key('search_query_min_length_hint')` and the inset's `hasError` flag,
// never through its UA copy.

import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_results_screen.dart';
import 'package:beautica_mobile/features/discovery/presentation/state/search_filters_controller.dart';
import 'package:beautica_mobile/features/shell/presentation/client_shell.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

const Key _queryField = Key('search_query_field');
const Key _cta = Key('search_show_masters_cta');
const Key _minLengthError = Key('search_query_min_length_hint');
const Key _resultsScreen = Key('client-search-results');
const Key _resultsBack = Key('results_back_button');

/// The term the journey applies BEFORE shrinking. Cyrillic on purpose — the
/// shrink must not be a Latin-only code path.
const String _appliedTerm = 'манікюр';

/// What the user shortens it to. Two characters: inside the error window
/// (1 … kSearchMinQueryLength-1) and a genuine PREFIX of [_appliedTerm], so a
/// naive "did the term change" check cannot pass this by accident.
const String _shrunkTerm = 'ма';

/// The completed term for escape hatch 2 — deliberately NOT [_appliedTerm], so
/// the wire assertion can tell "the term the user finished typing" from "the
/// term that was applied before the shrink".
const String _completedTerm = 'ман';

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  /// Bounded replacement for `pumpAndSettle` while a results screen is mounted
  /// (see header). Also used across the pop back off it, since the outgoing
  /// screen is still in the tree for the whole transition.
  Future<void> settleResults(WidgetTester tester) async {
    for (int i = 0; i < 12; i++) {
      // pumpAndSettle HANGS here: the results-screen subtree keeps the frame
      // pipeline non-quiescent, so settling never completes (measured).
      // fixed-wait-ok: bounded step is the only way to advance this screen.
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// The root [ProviderContainer], reached through the always-mounted
  /// [ClientShell]. Reading a keepAlive provider through it does not re-seed it.
  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(ClientShell)));

  /// The APPLIED query on the live keepAlive controller — the wire model, which
  /// by contract is null or a term the backend will honour.
  String? appliedQuery(WidgetTester tester) =>
      containerOf(tester).read(searchFiltersControllerProvider).query;

  /// The RAW term the user typed, which is where a below-minimum term lives.
  String draft(WidgetTester tester) =>
      containerOf(tester).read(searchQueryDraftControllerProvider);

  /// What the search box is actually showing.
  String boxText(WidgetTester tester) =>
      tester.widget<TextField>(find.byKey(_queryField)).controller!.text;

  /// What the RESULTS header's search field shows (the Пошук screen under it
  /// carries a field with the same key).
  String resultsBoxText(WidgetTester tester) => tester
      .widget<TextField>(
        find.descendant(
          of: find.byKey(_resultsScreen),
          matching: find.byKey(_queryField),
        ),
      )
      .controller!
      .text;

  NeumorphicButton ctaOf(WidgetTester tester) =>
      tester.widget<NeumorphicButton>(find.byKey(_cta));

  /// The recessed well the search field sits in — its `hasError` flag is what
  /// paints the 2 dp [BrandColors.error] ring.
  NeumorphicInset insetOf(WidgetTester tester) =>
      tester.widget<NeumorphicInset>(
        find
            .ancestor(
              of: find.byKey(_queryField),
              matching: find.byType(NeumorphicInset),
            )
            .first,
      );

  /// Asserts the field is in its BLOCKING error state: red ring + error line.
  void expectErrorShown(WidgetTester tester) {
    expect(
      insetOf(tester).hasError,
      isTrue,
      reason:
          'a rejected term must LOOK rejected — the pre-fix field passed no '
          'hasError at all, so the well looked identical either way',
    );
    expect(
      find.byKey(_minLengthError),
      findsOneWidget,
      reason: 'the error line explains why the CTA has gone dead',
    );
  }

  void expectNoErrorShown(WidgetTester tester) {
    expect(insetOf(tester).hasError, isFalse);
    expect(find.byKey(_minLengthError), findsNothing);
  }

  void expectCtaEnabled(WidgetTester tester, String because) {
    expect(ctaOf(tester).onPressed, isNotNull, reason: because);
  }

  /// Boots the app as a CLIENT whose saved profile locality is Київська → Київ,
  /// logs in, and lands on the Пошук screen with that locality prefilled.
  Future<({FakeBackend fb, GoRouter router})> openSearch(
    WidgetTester tester,
  ) async {
    final fb = FakeBackend()
      ..currentRole = UserRole.client
      // Seeded so the screen's own prefill resolves a complete locality
      // cascade — the CTA's require-a-city gate is then satisfied and cannot be
      // confused with the query gate this file measures.
      ..clientOblastId = 'oblast-kyiv'
      ..clientOblastName = 'Київська'
      ..clientCityId = 'city-kyiv'
      ..clientCityName = 'Київ';

    final GoRouter router = await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    // Real-async app boot: FakeBackend socket + secure storage + router
    // redirect, with no single settle condition to key a pump-until off.
    // fixed-wait-ok: real-async boot; no single pump-until condition exists.
    await tester.pumpAndSettle(const Duration(seconds: 1));

    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    // The shell-branch switch fans out to the real locality + approved-category
    // fetches, and then to the saved-locality prefill, before Пошук settles.
    // fixed-wait-ok: multi-endpoint fan-out precedes an interactive screen.
    await tester.pumpAndSettle(const Duration(seconds: 1));
    AppHarness.expectLocation(router, RouteNames.clientSearch);

    return (fb: fb, router: router);
  }

  /// Types [term] into the one search box the app has and settles.
  Future<void> type(WidgetTester tester, String term) async {
    await tester.enterText(find.byKey(_queryField), term);
    await tester.pumpAndSettle();
  }

  /// Taps «Показати майстрів» and advances far enough for the results screen to
  /// mount and its two GETs to land.
  Future<void> tapCta(WidgetTester tester) async {
    await tester.tap(find.byKey(_cta), warnIfMissed: false);
    await settleResults(tester);
  }

  /// Pops back off the results screen to the still-mounted Пошук screen.
  Future<void> backToFilters(WidgetTester tester, GoRouter router) async {
    await tester.tap(find.byKey(_resultsBack));
    await settleResults(tester);
    expect(
      find.byType(SearchResultsScreen),
      findsNothing,
      reason: 'the back affordance must actually leave the results screen',
    );
    AppHarness.expectLocation(router, RouteNames.clientSearch);
  }

  testWidgets(
    'SHRINKING an applied term below the minimum: the button explains and opens '
    'nothing, the typed characters stay, the stale results are unreachable',
    (tester) async {
      final (:FakeBackend fb, :GoRouter router) = await openSearch(tester);

      // ── 1. Apply a real term and see its results ──────────────────────────
      expectCtaEnabled(tester, 'nothing typed yet');
      await type(tester, _appliedTerm);
      expectNoErrorShown(tester);
      expect(appliedQuery(tester), _appliedTerm);

      await tapCta(tester);

      expect(
        find.byKey(_resultsScreen),
        findsOneWidget,
        reason: 'the baseline journey must actually reach results',
      );
      expect(
        fb.lastSearchMastersQueryMap?['q'],
        _appliedTerm,
        reason: 'the applied term must have reached the wire at least once',
      );
      expect(
        resultsBoxText(tester),
        _appliedTerm,
        reason:
            'the results header field is the on-page record of which term '
            'produced these results — it must not go stale',
      );

      final int callsAfterFirstSearch = fb.searchMastersCalls;
      expect(
        callsAfterFirstSearch,
        greaterThan(0),
        reason:
            'without a real first search the "no SECOND search" assertion '
            'below would pass vacuously',
      );

      // ── 2. Go back and SHRINK the term ────────────────────────────────────
      await backToFilters(tester, router);
      expect(
        boxText(tester),
        _appliedTerm,
        reason:
            'the round trip must bring the term back — the user shortens what '
            'they see, so this is the precondition for the whole regression',
      );

      await type(tester, _shrunkTerm);

      // Phase 778 D3 — nothing is red while typing, and the button stays live.
      expectNoErrorShown(tester);
      expectCtaEnabled(tester, 'the button explains instead of being dimmed');

      // Decision 3 — the applied query is CLEARED, so nothing stale survives to
      // be re-searched. This is the assertion the bare `return` failed.
      expect(
        appliedQuery(tester),
        isNull,
        reason:
            'holding «манікюр» here is the defect: the user had already '
            'deleted it, yet it stayed applied and re-searchable',
      );

      // Decision 6 — the characters the user actually typed survive, in both
      // the shared draft and the box, and are NOT overwritten by the term that
      // used to be applied.
      expect(
        draft(tester),
        _shrunkTerm,
        reason: 'the rejected term must stay observable somewhere',
      );
      expect(
        boxText(tester),
        _shrunkTerm,
        reason:
            'seeding the box from the APPLIED query would restore «манікюр» '
            'over the two characters the user just typed',
      );

      // ── 3. The button shows the message and opens nothing ─────────────────
      await tapCta(tester);
      // Decision 1 — an ERROR, not a hint.
      expectErrorShown(tester);

      expect(
        find.byType(SearchResultsScreen),
        findsNothing,
        reason: 'a too short term must not navigate',
      );
      AppHarness.expectLocation(router, RouteNames.clientSearch);
      expect(
        fb.searchMastersCalls,
        callsAfterFirstSearch,
        reason:
            'THE regression: tapping through used to re-issue a search for the '
            'pre-shrink term, putting stale results back on screen',
      );
      expect(
        fb.lastSearchMastersQueryMap?['q'],
        _appliedTerm,
        reason:
            'the last request on the wire is still the FIRST one — no new '
            'request was made, so its captured map is untouched',
      );

      // ── 4. Escape hatch: finish the word ──────────────────────────────────
      await type(tester, _completedTerm);
      expectNoErrorShown(tester);
      expectCtaEnabled(tester, 'a complete term must un-block the CTA');
      expect(appliedQuery(tester), _completedTerm);

      await tapCta(tester);

      expect(find.byKey(_resultsScreen), findsOneWidget);
      expect(
        fb.searchMastersCalls,
        greaterThan(callsAfterFirstSearch),
        reason: 'completing the term must actually run a new search',
      );
      expect(
        fb.lastSearchMastersQueryMap?['q'],
        _completedTerm,
        reason:
            'the wire must carry the term the user FINISHED typing, never the '
            'one that was applied before the shrink',
      );
      expect(
        fb.lastSearchMastersQueryMap?['location.cityId'],
        'city-kyiv',
        reason:
            'recovering from the error must not cost the other facets — the '
            '"search resets my filters" regression class',
      );
    },
    timeout: const Timeout(Duration(seconds: 180)),
  );

  testWidgets(
    'EMPTYING the box is the other escape hatch: no error, and the search runs '
    'with no term at all',
    (tester) async {
      final (:FakeBackend fb, :GoRouter router) = await openSearch(tester);

      await type(tester, _appliedTerm);
      await tapCta(tester);
      expect(find.byKey(_resultsScreen), findsOneWidget);
      final int callsAfterFirstSearch = fb.searchMastersCalls;

      await backToFilters(tester, router);
      await type(tester, _shrunkTerm);
      expectNoErrorShown(tester);
      final int callsBeforeTry = fb.searchMastersCalls;
      await tapCta(tester);
      expectErrorShown(tester);
      expect(find.byType(SearchResultsScreen), findsNothing);
      expect(fb.searchMastersCalls, callsBeforeTry);

      // Decision 2 + 5 — an empty box is a legitimate filters-only search, so
      // clearing must lift the error. If `cleared` were collapsed into
      // `belowMinimum` this would leave a red ring under an empty field.
      await type(tester, '');

      expectNoErrorShown(tester);
      expectCtaEnabled(
        tester,
        'an empty box is not an error — searching on locality / category / '
        'price alone is legitimate',
      );
      expect(appliedQuery(tester), isNull);
      expect(draft(tester), '');

      await tapCta(tester);

      expect(find.byKey(_resultsScreen), findsOneWidget);
      expect(
        fb.searchMastersCalls,
        greaterThan(callsAfterFirstSearch),
        reason: 'the query-less search must actually run',
      );
      expect(
        fb.lastSearchMastersQueryMap?.containsKey('q') == true &&
            fb.lastSearchMastersQueryMap?['q'] != null,
        isFalse,
        reason:
            'a cleared term must be OMITTED from the wire, not sent as the '
            'previous value or as an empty string',
      );
      expect(
        fb.lastSearchMastersQueryMap?['location.cityId'],
        'city-kyiv',
        reason: 'the locality facet still rides the query-less request',
      );
      expect(
        resultsBoxText(tester),
        isEmpty,
        reason:
            'no applied term means an empty results field — a term there would '
            'be the stale affordance the original defect left behind',
      );
    },
    timeout: const Timeout(Duration(seconds: 180)),
  );

  // Phase 778 D10.
  testWidgets(
    'shortened on the results page and given up: the searched text is back, '
    'with no new request',
    (tester) async {
      final (:FakeBackend fb, :GoRouter router) = await openSearch(tester);

      await type(tester, _appliedTerm);
      await tapCta(tester);
      expect(find.byKey(_resultsScreen), findsOneWidget);
      final int calls = fb.searchMastersCalls;

      await tester.enterText(
        find.descendant(
          of: find.byKey(_resultsScreen),
          matching: find.byKey(_queryField),
        ),
        _shrunkTerm,
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settleResults(tester);
      expect(find.byKey(_minLengthError), findsOneWidget);

      // The arrow closes the message first.
      await tester.tap(find.byKey(_resultsBack));
      await settleResults(tester);

      expect(find.byKey(_resultsScreen), findsOneWidget);
      expect(find.byKey(_minLengthError), findsNothing);
      expect(resultsBoxText(tester), _appliedTerm);
      expect(draft(tester), _appliedTerm);
      expect(appliedQuery(tester), _appliedTerm);
      expect(fb.searchMastersCalls, calls);

      // The same with the shell's edge swipe.
      await tester.enterText(
        find.descendant(
          of: find.byKey(_resultsScreen),
          matching: find.byKey(_queryField),
        ),
        _shrunkTerm,
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settleResults(tester);
      expect(find.byKey(_minLengthError), findsOneWidget);
      final Rect strip = tester.getRect(
        find.byKey(const Key('edge-swipe-back')),
      );
      await tester.dragFrom(
        Offset(strip.left + 4, strip.center.dy),
        const Offset(200, 0),
      );
      await settleResults(tester);

      expect(find.byKey(_resultsScreen), findsOneWidget);
      expect(find.byKey(_minLengthError), findsNothing);
      expect(resultsBoxText(tester), _appliedTerm);
      expect(fb.searchMastersCalls, calls);

      await backToFilters(tester, router);
      expect(boxText(tester), _appliedTerm);
    },
    timeout: const Timeout(Duration(seconds: 180)),
  );
}
