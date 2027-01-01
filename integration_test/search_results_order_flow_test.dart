// Phase 761 D14 — fake-backed E2E: one sort order over masters and salons,
// across every page, over the REAL router, screen, notifier, repository and
// generated client.
//
// 25 masters + 25 salons; the fake sorts and pages them like the server. The
// masters end far below the dearest salons, so the app has to hold cards of one
// kind back and ask the other kind for its next page on the way down.
//
// «Спочатку дешевші» → scroll to the end → prices never fall, each card once;
// then «За рейтингом». The order is read from the cards' places on the screen.
//
// Runs headless: `flutter test integration_test/search_results_order_flow_test.dart
// -d flutter-tester`.

import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/master_result_card.dart';
import 'package:beautica_mobile/features/discovery/presentation/widgets/salon_result_card.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/overflow_guard.dart';
import 'support/app_harness.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const int _perKind = 25;

final Finder _list = find.byKey(const Key('results_list'));

/// Master [i]: cheap, the last two without a price, every fifth unreviewed.
Map<String, dynamic> _master(int i) => <String, dynamic>{
  'masterId': 'm${i.toString().padLeft(2, '0')}',
  'firstName': 'M',
  'lastName': '$i',
  'cityLabel': 'Kyiv',
  'minEffectivePrice': i >= _perKind - 2 ? null : 300 + 20 * i,
  'avgRating': i % 5 == 0 ? null : 5.0 - (i * 7 % 25) / 10,
  'reviewCount': i % 5 == 0 ? 0 : 1 + i * 3 % 17,
};

/// Salon [i]: the price range runs far past the masters', one without a price.
Map<String, dynamic> _salon(int i) => <String, dynamic>{
  'salonId': 's${i.toString().padLeft(2, '0')}',
  'name': 'S$i',
  'cityLabel': 'Kyiv',
  'priceMin': i == _perKind - 1 ? null : 310 + 45 * i,
  'priceMax': i == _perKind - 1 ? null : 2000 + 45 * i,
  'avgRating': i % 6 == 0 ? null : 5.0 - (i * 11 % 25) / 10 - 0.04,
  'reviewCount': i % 6 == 0 ? 0 : 2 + i * 5 % 19,
};

final Map<String, Map<String, dynamic>> _rows = <String, Map<String, dynamic>>{
  for (int i = 0; i < _perKind; i++)
    'm${i.toString().padLeft(2, '0')}': _master(i),
  for (int i = 0; i < _perKind; i++)
    's${i.toString().padLeft(2, '0')}': _salon(i),
};

num? _price(String id) =>
    (_rows[id]!['minEffectivePrice'] ?? _rows[id]!['priceMin']) as num?;

/// Ids of the cards in the tree, top to bottom.
List<String> _mounted(WidgetTester tester) {
  final List<(double, String)> found = <(double, String)>[
    for (final Element e in find.byType(MasterResultCard).evaluate())
      (
        tester.getTopLeft(find.byWidget(e.widget)).dy,
        (e.widget as MasterResultCard).master.masterId,
      ),
    for (final Element e in find.byType(SalonResultCard).evaluate())
      (
        tester.getTopLeft(find.byWidget(e.widget)).dy,
        (e.widget as SalonResultCard).salon.salonId,
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return <String>[for (final (double, String) f in found) f.$2];
}

/// Frames until the drag has come to rest and no GET is open. Not
/// `pumpAndSettle`: the next-page spinner never stops while it is on screen.
Future<void> _frames(WidgetTester tester, FakeBackend backend) async {
  for (int i = 0; i < 100; i++) {
    // fixed-wait-ok: the polling step; the loop ends on the condition.
    await tester.pump(const Duration(milliseconds: 50));
    if (i >= 4 && backend.openGets == 0) return;
  }
  fail('a search request never answered');
}

/// Drags to the end of the list and returns every card in screen order. Each
/// frame must continue the order seen so far, so a card that moves, repeats or
/// appears above an older one fails here.
Future<List<String>> _readToEnd(WidgetTester tester, FakeBackend fb) async {
  final List<String> order = <String>[];
  for (int step = 0; step < 250; step++) {
    final List<String> visible = _mounted(tester);
    expect(visible.toSet().length, visible.length, reason: 'twice: $visible');
    if (order.isEmpty) {
      order.addAll(visible);
    } else {
      final int start = order.indexOf(visible.first);
      expect(start, isNonNegative, reason: 'a gap before ${visible.first}');
      for (int i = 0; i < visible.length; i++) {
        if (start + i < order.length) {
          expect(visible[i], order[start + i], reason: 'shown cards moved');
        } else {
          expect(order, isNot(contains(visible[i])), reason: 'card repeated');
          order.add(visible[i]);
        }
      }
    }
    final ScrollPosition position = tester
        .widget<ScrollView>(_list)
        .controller!
        .position;
    final bool more = find
        .byKey(const Key('results_load_more_spinner'))
        .evaluate()
        .isNotEmpty;
    if (!more && position.pixels >= position.maxScrollExtent) return order;
    await tester.drag(_list, const Offset(0, -150));
    await _frames(tester, fb);
  }
  fail(
    'the end of the list was not reached: ${order.length} cards, '
    '${fb.searchMastersCalls} master and '
    '${fb.searchSalonsCalls} salon requests',
  );
}

Future<void> _pickSort(WidgetTester tester, SearchSort sort) async {
  await tester.tap(find.byKey(const Key('results_sort_button')));
  await AppHarness.settle(tester);
  await tester.tap(find.byKey(Key('sort_option_${sort.name}')));
  await AppHarness.settle(tester);
}

void main() {
  ensureE2eBinding();

  setUp(installOverflowGuard);
  tearDown(AppHarness.tearDownHarness);

  testWidgets('CLIENT: cheapest first, then by rating — masters and salons in '
      'one order over every page, each card once', (tester) async {
    final FakeBackend fb = FakeBackend()
      ..currentRole = UserRole.client
      ..seedSearchCatalog(
        masters: <Map<String, dynamic>>[
          for (int i = 0; i < _perKind; i++) _master(i),
        ],
        salons: <Map<String, dynamic>>[
          for (int i = 0; i < _perKind; i++) _salon(i),
        ],
      );
    await AppHarness.boot(tester, fb);
    await AppHarness.loginAs(tester, fb, UserRole.client);
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('client-nav-search-center')));
    await AppHarness.settle(tester);
    await tester.tap(find.byKey(const Key('search_show_masters_cta')));
    await AppHarness.pumpUntilFound(
      tester,
      find.text(_l10n.searchResultsFound(2 * _perKind)),
    );
    await AppHarness.settle(tester);

    // ── Cheapest first. ──
    await _pickSort(tester, SearchSort.priceAsc);
    expect(fb.lastSearchSalonsSort, SearchSort.priceAsc.wireValue);
    final int before = fb.searchMastersCalls + fb.searchSalonsCalls;

    final List<String> cheap = await _readToEnd(tester, fb);

    expect(cheap.toSet(), _rows.keys.toSet(), reason: 'every card');
    expect(cheap, hasLength(2 * _perKind), reason: 'each once');
    expect(
      fb.searchMastersCalls + fb.searchSalonsCalls,
      greaterThan(before),
      reason: 'the next pages were asked on the way down',
    );
    final List<num?> prices = <num?>[for (final String id in cheap) _price(id)];
    final List<num> priced = prices.nonNulls.toList();
    expect(priced, <num>[...priced]..sort(), reason: 'prices never fall');
    expect(
      prices.skip(priced.length),
      everyElement(isNull),
      reason: 'no price stands last',
    );

    // ── By rating: the new order starts at the top. ──
    await _pickSort(tester, SearchSort.ratingDesc);
    expect(tester.widget<ScrollView>(_list).controller!.offset, 0);

    final List<String> rated = await _readToEnd(tester, fb);

    expect(rated.toSet(), _rows.keys.toSet(), reason: 'every card');
    expect(rated, hasLength(2 * _perKind), reason: 'each once');
    (double, int) key(String id) {
      final Map<String, dynamic> row = _rows[id]!;
      final num? rating = row['avgRating'] as num?;
      return rating == null
          ? (-1, -1)
          : (rating.toDouble(), row['reviewCount'] as int);
    }

    for (int i = 1; i < rated.length; i++) {
      final (double a, int ac) = key(rated[i - 1]);
      final (double b, int bc) = key(rated[i]);
      expect(
        a > b || (a == b && ac >= bc),
        isTrue,
        reason: '${rated[i - 1]} $a/$ac before ${rated[i]} $b/$bc',
      );
    }
  }, timeout: const Timeout(Duration(seconds: 240)));

  // Phase 778 D7 — scrolled down among short cards, then a sort whose first
  // cards are tall (a photo row): the new list still starts at the top.
  testWidgets(
    'CLIENT: a new sort with taller cards starts at the top',
    (tester) async {
      // Cheapest first = short cards on top; by rating = tall cards on top.
      const int count = 12;
      final FakeBackend fb = FakeBackend()
        ..currentRole = UserRole.client
        ..seedSearchCatalog(
          masters: <Map<String, dynamic>>[
            for (int i = 0; i < count; i++)
              <String, dynamic>{
                ..._master(i),
                'avgRating': 3 + i / 10,
                'reviewCount': 3,
                if (i >= count ~/ 2) ...<String, dynamic>{
                  'photos': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'ph$i',
                      'url': 'https://bad.example/$i.jpg',
                    },
                  ],
                  'photoCount': 1,
                },
              },
          ],
          salons: const <Map<String, dynamic>>[],
        );
      await AppHarness.boot(tester, fb);
      await AppHarness.loginAs(tester, fb, UserRole.client);
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('client-nav-search-center')));
      await AppHarness.settle(tester);
      await tester.tap(find.byKey(const Key('search_show_masters_cta')));
      await AppHarness.pumpUntilFound(
        tester,
        find.text(_l10n.searchResultsFound(count)),
      );
      await AppHarness.settle(tester);
      await _pickSort(tester, SearchSort.priceAsc);

      final ScrollController controller = tester
          .widget<ScrollView>(_list)
          .controller!;
      controller.jumpTo(controller.position.maxScrollExtent);
      await AppHarness.settle(tester);
      expect(controller.offset, greaterThan(0));

      await _pickSort(tester, SearchSort.ratingDesc);

      expect(controller.offset, 0);
      expect(
        find.byKey(const Key('results_count')).hitTestable(),
        findsOneWidget,
      );
      expect(_mounted(tester).first, 'm${count - 1}');
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );
}
