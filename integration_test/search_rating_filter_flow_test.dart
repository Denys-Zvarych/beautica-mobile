// Phase 767 — fake-backed E2E of the rating filter over the REAL router,
// screens, controllers, repositories and generated clients.
//
// Filter page → «від 4,5» → results: only 4.50 and more, masters and salons,
// with the right count → back: still chosen → results → the chip's cross →
// everybody → the filter page shows «Будь-який».
//
// Runs headless: `flutter test integration_test/search_rating_filter_flow_test.dart
// -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/discovery/presentation/search_rating_label.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const Key _any = Key('search_rating_any');
const Key _four = Key('search_rating_4.0');
const Key _fourHalf = Key('search_rating_4.5');
const Key _cta = Key('search_show_masters_cta');
const Key _chip = Key('results_filter_chip_rating');
final Finder _list = find.byKey(const Key('results_list'));

/// One provider of each kind per average; null = no reviews yet.
const Map<String, double?> _averages = <String, double?>{
  '446': 4.46,
  '450': 4.50,
  '399': 3.99,
  '400': 4.00,
  'new': null,
};

Map<String, dynamic> _master(String id, double? rating) => <String, dynamic>{
  'masterId': 'm$id',
  'firstName': 'M',
  'lastName': id,
  'minEffectivePrice': 500,
  'avgRating': rating,
  'reviewCount': rating == null ? 0 : 7,
};

Map<String, dynamic> _salon(String id, double? rating) => <String, dynamic>{
  'salonId': 's$id',
  'name': id,
  'priceMin': 500,
  'priceMax': 500,
  'avgRating': rating,
  'reviewCount': rating == null ? 0 : 7,
};

Set<String> _all() => <String>{
  for (final String id in _averages.keys) ...<String>['m$id', 's$id'],
};

Future<void> _expectFound(WidgetTester tester, int total) async {
  await AppHarness.pumpUntilFound(
    tester,
    find.text(_l10n.searchResultsFound(total)),
  );
  await AppHarness.settle(tester);
}

/// Every card of the list, read by dragging to its end.
Future<Set<String>> _cards(WidgetTester tester) async {
  final Set<String> ids = <String>{};
  for (int step = 0; step < 60; step++) {
    ids.addAll(<String>[
      for (final MasterResultCard c in tester.widgetList<MasterResultCard>(
        find.byType(MasterResultCard),
      ))
        c.master.masterId,
      for (final SalonResultCard c in tester.widgetList<SalonResultCard>(
        find.byType(SalonResultCard),
      ))
        c.salon.salonId,
    ]);
    final ScrollPosition position = tester
        .widget<ScrollView>(_list)
        .controller!
        .position;
    if (position.pixels >= position.maxScrollExtent) return ids;
    await tester.drag(_list, const Offset(0, -150));
    await AppHarness.settle(tester);
  }
  fail('the end of the list was not reached: $ids');
}

bool _chosen(Key key) => find
    .descendant(of: find.byKey(key), matching: find.byIcon(Icons.check_rounded))
    .evaluate()
    .isNotEmpty;

/// The `minRating` of the last request of each endpoint (null = not sent).
void _expectAsked(FakeBackend fb, double? floor) {
  for (final Map<String, dynamic> query in <Map<String, dynamic>>[
    fb.lastSearchMastersQueryMap!,
    fb.lastSearchSalonsQueryMap!,
  ]) {
    expect(double.tryParse('${query['minRating']}'), floor, reason: '$query');
  }
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('CLIENT: «від 4,5» lists only 4.50 and more, masters and salons; '
      'the chip removes it', (tester) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.client
      ..seedSearchCatalog(
        masters: <Map<String, dynamic>>[
          for (final MapEntry<String, double?> e in _averages.entries)
            _master(e.key, e.value),
        ],
        salons: <Map<String, dynamic>>[
          for (final MapEntry<String, double?> e in _averages.entries)
            _salon(e.key, e.value),
        ],
      );
    await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await AppHarness.settle(tester);

    // ── Two quick taps on the filter page: the last counts, no request. ──
    await AppHarness.scrollFilterFieldIntoView(tester, _fourHalf);
    expect(_chosen(_any), isTrue);
    final int calls = fb.searchMastersCalls + fb.searchSalonsCalls;
    await tester.tap(find.byKey(_four));
    await tester.tap(find.byKey(_fourHalf));
    await AppHarness.settle(tester);
    expect(_chosen(_fourHalf), isTrue);
    expect(_chosen(_four), isFalse);
    expect(fb.searchMastersCalls + fb.searchSalonsCalls, calls);

    // ── Results: only the two 4.50. ──
    await tester.tap(find.byKey(_cta));
    await _expectFound(tester, 2);
    _expectAsked(fb, 4.5);
    expect(
      find.descendant(
        of: find.byKey(_chip),
        matching: find.text(
          _l10n.searchRatingChip(searchRatingNumber(_l10n, 4.5)),
        ),
      ),
      findsOneWidget,
    );
    expect(await _cards(tester), <String>{'m450', 's450'});

    // ── Back: still chosen. ──
    await tester.tap(find.byKey(const Key('results_back_button')));
    await AppHarness.settle(tester);
    await AppHarness.scrollFilterFieldIntoView(tester, _fourHalf);
    expect(_chosen(_fourHalf), isTrue);

    // ── Results again, then the chip's cross: everybody. ──
    await tester.tap(find.byKey(_cta));
    await _expectFound(tester, 2);
    await tester.tap(find.byKey(_chip));
    await _expectFound(tester, _all().length);
    _expectAsked(fb, null);
    expect(find.byKey(_chip), findsNothing);
    expect(await _cards(tester), _all());

    // ── The filter page shows «Будь-який». ──
    await tester.tap(find.byKey(const Key('results_filter_button')));
    await AppHarness.settle(tester);
    await AppHarness.scrollFilterFieldIntoView(tester, _any);
    expect(_chosen(_any), isTrue);
    expect(_chosen(_fourHalf), isFalse);
  }, timeout: const Timeout(Duration(seconds: 120)));
}
