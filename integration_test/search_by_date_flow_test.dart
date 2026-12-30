// Phase 762 — fake-backed E2E of «Коли?» over the REAL router, controllers,
// screens, repositories and generated clients.
//
// Results → «Коли?» → a period → fewer cards → the filters page searches with
// the same days → another day → empty → «Прибрати дату» → all cards. A second
// scenario: a 429 and a doubled 503 keep the chosen day.
//
// Runs headless: `flutter test integration_test/search_by_date_flow_test.dart
// -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/overflow_guard.dart';
import '../test/helpers/search_date_copy.dart';
import 'support/app_harness.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const Key _field = Key('results_date');
const Key _maxPrice = Key('search_price_max_field');
const Key _apply = Key('btn-range-picker-save');
const Key _emptyAction = Key('results_empty_action');
const Key _retry = Key('results_error_retry');

Map<String, dynamic> _master(String id, List<String> freeDays) =>
    <String, dynamic>{
      'masterId': id,
      'firstName': 'M',
      'lastName': id,
      'minEffectivePrice': 500,
      '_freeDays': freeDays,
    };

Map<String, dynamic> _salon(String id, List<String> freeDays) =>
    <String, dynamic>{
      'salonId': id,
      'name': id,
      'priceMin': 500,
      'priceMax': 500,
      '_freeDays': freeDays,
    };

/// The fake clock is 14 June 2026.
FakeBackend _backend() => FakeBackend()
  ..currentRole = UserRole.client
  ..seedSearchCatalog(
    masters: <Map<String, dynamic>>[
      _master('a', <String>['2026-06-20']),
      _master('b', <String>['2026-06-22']),
      _master('c', <String>['2026-06-30']),
    ],
    salons: <Map<String, dynamic>>[
      _salon('e', <String>['2026-06-21']),
      _salon('f', <String>['2026-07-01']),
    ],
  );

Future<void> _openResults(WidgetTester tester, FakeBackend fb) async {
  await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, UserRole.client);
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(const Key('client-nav-search-center')));
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(const Key('search_show_masters_cta')));
  await _expectFound(tester, 5);
}

Future<void> _expectFound(WidgetTester tester, int total) async {
  await AppHarness.pumpUntilFound(
    tester,
    find.text(_l10n.searchResultsFound(total)),
  );
  await AppHarness.settle(tester);
}

Future<void> _tapDay(WidgetTester tester, DateTime day) async {
  await tester.ensureVisible(find.byKey(periodDayCellKey(day)));
  await tester.pump();
  await tester.tap(find.byKey(periodDayCellKey(day)));
  await tester.pump();
}

/// Opens «Коли?», taps [days] and confirms.
Future<void> _choose(WidgetTester tester, List<DateTime> days) async {
  await tester.tap(find.byKey(_field));
  await AppHarness.settle(tester);
  for (final DateTime day in days) {
    await _tapDay(tester, day);
  }
  await tester.tap(find.byKey(_apply));
}

/// Both endpoints got exactly these days (null = neither key was sent).
void _expectAsked(FakeBackend fb, String? from, String? to) {
  expect(fb.lastSearchMastersDateFrom, from, reason: 'masters dateFrom');
  expect(fb.lastSearchMastersDateTo, to, reason: 'masters dateTo');
  expect(fb.lastSearchSalonsDateFrom, from, reason: 'salons dateFrom');
  expect(fb.lastSearchSalonsDateTo, to, reason: 'salons dateTo');
}

String _fieldText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_field)).data!;

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('CLIENT: a period narrows the results, a free-less day empties '
      'them, «Прибрати дату» brings everything back', (tester) async {
    final FakeBackend fb = _backend();
    await _openResults(tester, fb);
    _expectAsked(fb, null, null);
    expect(_fieldText(tester), kWhenTitle);

    // ── A period. ──
    await _choose(tester, <DateTime>[
      DateTime(2026, 6, 20),
      DateTime(2026, 6, 22),
    ]);
    await _expectFound(tester, 3);
    _expectAsked(fb, '2026-06-20', '2026-06-22');
    expect(_fieldText(tester), '20 – 22 черв');

    // ── A price ceiling on the filters page searches with the same days. ──
    await tester.tap(find.byKey(const Key('results_filter_button')));
    await AppHarness.settle(tester);
    await AppHarness.scrollFilterFieldIntoView(tester, _maxPrice);
    await tester.enterText(find.byKey(_maxPrice), '1000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await AppHarness.settle(tester);
    final int before = fb.searchMastersCalls;
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await _expectFound(tester, 3);
    expect(fb.searchMastersCalls, greaterThan(before));
    _expectAsked(fb, '2026-06-20', '2026-06-22');
    expect(_fieldText(tester), '20 – 22 черв');

    // ── Another day, nobody is free. ──
    await _choose(tester, <DateTime>[DateTime(2026, 6, 17)]);
    await AppHarness.pumpUntilFound(tester, find.byKey(_emptyAction));
    await AppHarness.settle(tester);
    _expectAsked(fb, '2026-06-17', '2026-06-17');
    expect(find.text(kWhenEmptyTitle), findsOneWidget);
    expect(find.text(kWhenEmptyDay), findsOneWidget);
    expect(find.text(kWhenRemoveDate), findsOneWidget);
    expect(find.byKey(const Key('master_card_a')), findsNothing);

    // ── «Прибрати дату». ──
    await tester.ensureVisible(find.byKey(_emptyAction));
    await tester.pump();
    await tester.tap(find.byKey(_emptyAction));
    await _expectFound(tester, 5);
    _expectAsked(fb, null, null);
    expect(_fieldText(tester), kWhenTitle);
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('CLIENT: 429 and a doubled 503 keep the chosen day, retry '
      'searches it again', (tester) async {
    final FakeBackend fb = _backend();
    await _openResults(tester, fb);

    fb.forceSearchFailure(429);
    await _choose(tester, <DateTime>[DateTime(2026, 6, 20)]);
    await AppHarness.pumpUntilFound(tester, find.byKey(_retry));
    await AppHarness.settle(tester);
    _expectAsked(fb, '2026-06-20', '2026-06-20');
    expect(_fieldText(tester), '20 черв');

    fb.forceSearchFailure(503, retryAfterSeconds: 2);
    final int calls = fb.searchMastersCalls;
    await tester.tap(find.byKey(_retry));
    await tester.pump();
    // fixed-wait-ok: inside Retry-After, the repeat must not have gone yet
    await tester.pump(const Duration(seconds: 1));
    expect(fb.searchMastersCalls, calls + 1);
    // The one repeat, after Retry-After (a Timer: pumped explicitly).
    // fixed-wait-ok: crosses the 2 s Retry-After Timer
    await tester.pump(const Duration(seconds: 2));
    await AppHarness.pumpUntilFound(tester, find.byKey(_retry));
    await AppHarness.settle(tester);
    expect(fb.searchMastersCalls, calls + 2);
    _expectAsked(fb, '2026-06-20', '2026-06-20');
    expect(_fieldText(tester), '20 черв');

    fb.forceSearchFailure(null);
    await tester.tap(find.byKey(_retry));
    await _expectFound(tester, 1);
    _expectAsked(fb, '2026-06-20', '2026-06-20');
  }, timeout: const Timeout(Duration(seconds: 120)));
}
