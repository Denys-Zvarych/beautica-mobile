// Phase 762 — fake-backed E2E of «Коли?» over the REAL router, controllers,
// screens, repositories and generated clients.
//
// Results → «Коли?» → a period → fewer cards → the filters page searches with
// the same days → another day → empty → «Прибрати дату» → all cards. A second
// scenario: a 429 and a doubled 503 keep the chosen day. Phase 763: a day next
// month → card → service → the booking calendar opens on that month with no
// day selected, for a master and for a salon.
//
// Runs headless: `flutter test integration_test/search_by_date_flow_test.dart
// -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/booking/presentation/widgets/month_calendar.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/shared/widgets/period_range_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';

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

/// The two fixture providers that can be booked, both free on 8 July.
FakeBackend _bookableBackend() => FakeBackend()
  ..currentRole = UserRole.client
  ..seedSearchCatalog(
    masters: <Map<String, dynamic>>[
      _master('master-aaa', <String>['2026-07-08']),
    ],
    salons: <Map<String, dynamic>>[
      _salon('salon-xyz', <String>['2026-07-08']),
    ],
  );

Future<void> _tapKey(WidgetTester tester, Key key) async {
  await AppHarness.pumpUntilFound(tester, find.byKey(key));
  await AppHarness.settle(tester);
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
  await tester.tap(find.byKey(key));
  await AppHarness.settle(tester);
}

void _expectCalendarOn(WidgetTester tester, DateTime month) {
  final MonthCalendar calendar = tester.widget<MonthCalendar>(
    find.byKey(const Key('booking-month-calendar')),
  );
  expect(calendar.visibleMonth, month);
  expect(calendar.selected, isNull);
}

/// System back until [key] is on screen again.
Future<void> _backTo(WidgetTester tester, Key key) async {
  for (int i = 0; i < 6 && find.byKey(key).evaluate().isEmpty; i++) {
    await tester.binding.handlePopRoute();
    await AppHarness.settle(tester);
  }
  expect(find.byKey(key), findsOneWidget);
}

/// Master card → profile → category → service → the date step.
Future<void> _bookMaster(WidgetTester tester) async {
  await _tapKey(tester, const Key('master_card_master-aaa'));
  await _tapKey(tester, const Key('public-master-book-cta'));
  // A date-only search checks nothing: open the category and pick.
  expect(find.byKey(const ValueKey<bool>(true)), findsNothing);
  await _tapKey(tester, const Key('booking_category_NAILS'));
  await _tapKey(tester, const Key('booking_service_tile_pub-assign-1'));
  await _tapKey(tester, const Key('booking-summary-cta'));
}

/// Salon card → profile → service → master → the time step.
Future<void> _bookSalon(WidgetTester tester) async {
  await _tapKey(tester, const Key('salon_card_salon-xyz'));
  await _tapKey(tester, const Key('salon-book-cta'));
  await _tapKey(
    tester,
    const Key('salon_booking_service_tile_salon-svc-shared'),
  );
  await _tapKey(tester, const Key('booking-summary-cta'));
  await _tapKey(tester, const Key('salon_booking_master_row_master-ccc'));
  await _tapKey(tester, const Key('salon-assign-confirm-cta'));
}

/// «Коли?» → «Скинути»: the search has no date any more.
Future<void> _clearDate(WidgetTester tester) async {
  await _tapKey(tester, _field);
  await _tapKey(tester, const Key('btn-range-picker-clear'));
  expect(_fieldText(tester), kWhenTitle);
}

Future<void> _openResults(
  WidgetTester tester,
  FakeBackend fb, {
  int total = 5,
}) async {
  await AppHarness.boot(tester, fb);
  await AppHarness.loginAs(tester, fb, UserRole.client);
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(const Key('client-nav-search-center')));
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(const Key('search_show_masters_cta')));
  await _expectFound(tester, total);
}

Future<void> _expectFound(WidgetTester tester, int total) async {
  await AppHarness.pumpUntilFound(
    tester,
    find.text(_l10n.searchResultsFound(total)),
  );
  await AppHarness.settle(tester);
}

Future<void> _tapDay(WidgetTester tester, DateTime day) async {
  // A later month is not built until the list reaches it.
  if (find.byKey(periodDayCellKey(day)).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.byKey(periodDayCellKey(day)),
      200,
      scrollable: find
          .descendant(
            of: find.byType(PeriodRangePicker),
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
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

  testWidgets('CLIENT: a day next month → master card → service → the calendar '
      'opens on that month, no day selected', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _bookableBackend();
      await _openResults(tester, fb, total: 2);
      await _choose(tester, <DateTime>[DateTime(2026, 7, 8)]);
      await _expectFound(tester, 2);

      await _bookMaster(tester);

      _expectCalendarOn(tester, DateTime(2026, 7));
      expect(tester.takeException(), isNull);
    });
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('CLIENT: a day next month → salon card → service → master → the '
      'calendar opens on that month, no day selected', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _bookableBackend();
      await _openResults(tester, fb, total: 2);
      await _choose(tester, <DateTime>[DateTime(2026, 7, 8)]);
      await _expectFound(tester, 2);

      await _bookSalon(tester);

      _expectCalendarOn(tester, DateTime(2026, 7));
      expect(tester.takeException(), isNull);
    });
  }, timeout: const Timeout(Duration(seconds: 120)));

  testWidgets('CLIENT: the date is removed and the same cards are tapped '
      'again → both calendars are on the current month', (tester) async {
    await mockNetworkImagesFor(() async {
      final FakeBackend fb = _bookableBackend();
      await _openResults(tester, fb, total: 2);
      await _choose(tester, <DateTime>[DateTime(2026, 7, 8)]);
      await _expectFound(tester, 2);

      // Visit both profiles with the date, so a day is recorded and unused.
      await _tapKey(tester, const Key('master_card_master-aaa'));
      await _backTo(tester, _field);
      await _clearDate(tester);
      await _expectFound(tester, 2);
      await _bookMaster(tester);
      _expectCalendarOn(tester, DateTime(2026, 6));

      await _backTo(tester, _field);
      await _choose(tester, <DateTime>[DateTime(2026, 7, 8)]);
      await _expectFound(tester, 2);
      await _tapKey(tester, const Key('salon_card_salon-xyz'));
      await _backTo(tester, _field);
      await _clearDate(tester);
      await _expectFound(tester, 2);
      await _bookSalon(tester);
      _expectCalendarOn(tester, DateTime(2026, 6));
      expect(tester.takeException(), isNull);
    });
  }, timeout: const Timeout(Duration(seconds: 120)));
}
