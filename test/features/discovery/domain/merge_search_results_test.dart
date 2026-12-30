// Phase 761 D14 — one sort order over masters and salons.

import 'dart:math';

import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/merge_search_results.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/search_filters.dart';
import 'package:beautica_mobile/features/discovery/domain/search_result_item.dart';
import 'package:flutter_test/flutter_test.dart';

MasterSearchItem _m(
  String id, {
  double? price,
  double? max,
  double? rating,
  int? count,
  List<String> photos = const <String>[],
}) => MasterSearchItem(
  masterId: id,
  firstName: id,
  lastName: '',
  avatarUrl: null,
  avgRating: rating,
  reviewCount: count,
  cityLabel: null,
  districtLabel: null,
  minEffectivePrice: price,
  priceMax: max,
  street: null,
  buildingNo: null,
  locationNote: null,
  photos: <PortfolioPhoto>[
    for (final String p in photos) PortfolioPhoto(id: p, url: 'u'),
  ],
);

SalonSearchItem _s(
  String id, {
  double? price,
  double? max,
  double? rating,
  int? count,
  List<String> photos = const <String>[],
}) => SalonSearchItem(
  salonId: id,
  name: id,
  avatarUrl: null,
  avgRating: rating,
  reviewCount: count,
  cityLabel: null,
  districtLabel: null,
  priceMin: price,
  priceMax: max,
  street: null,
  buildingNo: null,
  locationNote: null,
  photos: <PortfolioPhoto>[
    for (final String p in photos) PortfolioPhoto(id: p, url: 'u'),
  ],
);

String _name(SearchResultItem item) => switch (item) {
  MasterResultItem(:final master) => master.masterId,
  SalonResultItem(:final salon) => salon.salonId,
};

MergedSearchResults _merge(
  List<MasterSearchItem> masters,
  List<SalonSearchItem> salons, {
  SearchSort sort = SearchSort.ratingDesc,
  List<SearchResultItem> shown = const <SearchResultItem>[],
  bool masterHasMore = false,
  bool salonHasMore = false,
}) => mergeSearchResults(
  shown: shown,
  masters: masters,
  salons: salons,
  masterHasMore: masterHasMore,
  salonHasMore: salonHasMore,
  sort: sort,
);

List<String> _order(
  List<MasterSearchItem> masters,
  List<SalonSearchItem> salons,
  SearchSort sort,
) => _merge(masters, salons, sort: sort).appended.map(_name).toList();

/// One kind as its endpoint sends it (B756 D6 and D7): a stable sort with no
/// price or no reviews last.
List<T> _serverSorted<T>(
  List<T> items,
  SearchSort sort,
  (double?, double?, int?) Function(T) values,
) {
  List<double> key(T item) {
    final (double? price, double? rating, int? count) = values(item);
    final bool reviewed = rating != null && (count ?? 0) > 0;
    const double last = double.maxFinite;
    final double r = reviewed ? -rating : last;
    final double c = reviewed ? -count!.toDouble() : last;
    return switch (sort) {
      SearchSort.priceAsc => [price ?? last],
      SearchSort.priceDesc => [price == null ? last : -price],
      SearchSort.ratingDesc => [r, c],
      SearchSort.reviewsDesc => [c, r],
    };
  }

  final List<(int, T)> indexed = [
    for (final (int i, T item) in items.indexed) (i, item),
  ];
  indexed.sort((a, b) {
    final List<double> ka = key(a.$2);
    final List<double> kb = key(b.$2);
    for (int i = 0; i < ka.length; i++) {
      final int c = ka[i].compareTo(kb[i]);
      if (c != 0) return c;
    }
    return a.$1 - b.$1;
  });
  return [for (final (_, T item) in indexed) item];
}

void main() {
  group('price sorts', () {
    test('a 450 salon stands before a 700 master', () {
      expect(
        _order(
          [_m('m700', price: 700)],
          [_s('s450', price: 450)],
          SearchSort.priceAsc,
        ),
        ['s450', 'm700'],
      );
      expect(
        _order(
          [_m('m700', price: 700)],
          [_s('s450', price: 450)],
          SearchSort.priceDesc,
        ),
        ['m700', 's450'],
      );
    });

    test('a range is compared by its lowest price in both directions', () {
      final masters = [_m('range', price: 300, max: 2000)];
      final salons = [_s('fixed', price: 500, max: 500)];
      expect(_order(masters, salons, SearchSort.priceAsc), ['range', 'fixed']);
      expect(_order(masters, salons, SearchSort.priceDesc), ['fixed', 'range']);
    });

    test('no price is last in both directions', () {
      for (final sort in [SearchSort.priceAsc, SearchSort.priceDesc]) {
        expect(_order([_m('none')], [_s('s', price: 9)], sort), ['s', 'none']);
        expect(_order([_m('m', price: 9)], [_s('none')], sort), ['m', 'none']);
      }
    });
  });

  group('rating and reviews', () {
    test('4.50 goes before 4.46', () {
      expect(
        _order(
          [_m('low', rating: 4.46, count: 90)],
          [_s('high', rating: 4.50, count: 1)],
          SearchSort.ratingDesc,
        ),
        ['high', 'low'],
      );
    });

    test('equal rating: more reviews first', () {
      expect(
        _order(
          [_m('few', rating: 4.5, count: 2)],
          [_s('many', rating: 4.5, count: 20)],
          SearchSort.ratingDesc,
        ),
        ['many', 'few'],
      );
    });

    test('reviews sort: more reviews, then higher rating', () {
      expect(
        _order(
          [_m('top', rating: 5, count: 3), _m('eq', rating: 3, count: 1)],
          [_s('many', rating: 1, count: 9), _s('eqb', rating: 4, count: 1)],
          SearchSort.reviewsDesc,
        ),
        ['many', 'top', 'eqb', 'eq'],
      );
    });

    test('no reviews is one rule for both kinds and stands last', () {
      for (final sort in [SearchSort.ratingDesc, SearchSort.reviewsDesc]) {
        // rating null / 0.00 with count 0 / count null: all the same, so they
        // alternate behind the reviewed one.
        expect(
          _order(
            [_m('zero', rating: 0, count: 0), _m('nocount', rating: 4.9)],
            [_s('null', count: 0), _s('reviewed', rating: 1, count: 1)],
            sort,
          ),
          // Kind order is kept, so 'reviewed' cannot pass 'null'; it does pass
          // the unreviewed 'nocount'.
          ['zero', 'null', 'reviewed', 'nocount'],
          reason: '$sort',
        );
        expect(
          _order(
            [_m('zero', rating: 0, count: 0)],
            [_s('reviewed', rating: 1, count: 1)],
            sort,
          ),
          ['reviewed', 'zero'],
        );
      }
    });
  });

  group('ties', () {
    test('equal values alternate, a master first', () {
      expect(
        _order(
          [_m('m1'), _m('m2'), _m('m3')],
          [_s('s1'), _s('s2')],
          SearchSort.ratingDesc,
        ),
        ['m1', 's1', 'm2', 's2', 'm3'],
      );
    });

    test('alternation continues across a page border', () {
      final first = _merge([_m('m1')], const []);
      final second = _merge([_m('m2')], [_s('s1')], shown: first.appended);
      expect(second.appended.map(_name), ['s1', 'm2']);
    });
  });

  group('held back and repeats', () {
    test('stops when a kind runs out and has more pages', () {
      final out = _merge(
        [_m('m1', price: 100)],
        [_s('s1', price: 200), _s('s2', price: 300)],
        sort: SearchSort.priceAsc,
        masterHasMore: true,
      );
      expect(out.appended.map(_name), ['m1']);
      expect(out.waitingMasters, isEmpty);
      expect(out.waitingSalons.map((s) => s.salonId), ['s1', 's2']);
    });

    test('one kind empty: the other alone in the server order', () {
      // 'cheap' is out of order as sent; inside a kind nothing is reordered.
      expect(
        _order(
          [_m('dear', price: 900), _m('cheap', price: 100)],
          const [],
          SearchSort.priceAsc,
        ),
        ['dear', 'cheap'],
      );
      expect(
        _order(
          [_m('dear', price: 900), _m('cheap', price: 100)],
          [_s('mid', price: 500)],
          SearchSort.priceAsc,
        ),
        ['mid', 'dear', 'cheap'],
      );
    });

    test('a provider arriving twice is shown once, also when held back', () {
      final shown = _merge([_m('m1', price: 1)], const []).appended;
      final out = _merge(
        [_m('m1', price: 1), _m('m2', price: 2)],
        [_s('s1', price: 3), _s('s1', price: 3)],
        shown: shown,
        sort: SearchSort.priceAsc,
        masterHasMore: true,
      );
      expect(out.appended.map(_name), ['m2']);
      expect(out.waitingSalons.map((s) => s.salonId), ['s1']);
    });

    test('a photo id goes to the card shown first only', () {
      final first = _merge(
        [
          _m('m1', price: 1, photos: ['p']),
        ],
        [
          _s('s1', price: 2, photos: ['p', 'q']),
        ],
        sort: SearchSort.priceAsc,
        masterHasMore: true,
      );
      // Held back untouched; stripped once it becomes shown.
      expect(first.waitingSalons.single.photos, hasLength(2));
      final second = _merge(
        const [],
        first.waitingSalons,
        shown: first.appended,
        sort: SearchSort.priceAsc,
      );
      expect(
        (second.appended.single as SalonResultItem).salon.photos.map(
          (p) => p.id,
        ),
        ['q'],
      );
    });
  });

  test('paging in pieces gives the same list as joining all at once', () {
    for (int seed = 0; seed < 60; seed++) {
      final random = Random(seed);
      final sort = SearchSort.values[seed % SearchSort.values.length];
      // Few distinct values: many ties.
      (double?, double?, int?) values() => (
        random.nextInt(5) == 0 ? null : 100.0 * random.nextInt(4),
        random.nextInt(4) == 0 ? null : 3.0 + random.nextInt(3) / 2,
        random.nextInt(4),
      );
      final masters = <MasterSearchItem>[
        for (int i = 0, n = random.nextInt(45); i < n; i++)
          switch (values()) {
            (final p, final r, final c) => _m(
              'm$i',
              price: p,
              rating: r,
              count: c,
            ),
          },
      ];
      final salons = <SalonSearchItem>[
        for (int i = 0, n = random.nextInt(45); i < n; i++)
          switch (values()) {
            (final p, final r, final c) => _s(
              's$i',
              price: p,
              rating: r,
              count: c,
            ),
          },
      ];
      final serverMasters = _serverSorted(
        masters,
        sort,
        (m) => (m.minEffectivePrice, m.avgRating, m.reviewCount),
      );
      final serverSalons = _serverSorted(
        salons,
        sort,
        (s) => (s.priceMin, s.avgRating, s.reviewCount),
      );
      final expected = _order(serverMasters, serverSalons, sort);

      for (final int size in [1, 2, 20]) {
        final shown = <SearchResultItem>[];
        List<MasterSearchItem> waitingMasters = [];
        List<SalonSearchItem> waitingSalons = [];
        int masterAt = 0;
        int salonAt = 0;
        bool first = true;
        while (true) {
          final masterHasMore = masterAt < serverMasters.length;
          final salonHasMore = salonAt < serverSalons.length;
          if (!first && !masterHasMore && !salonHasMore) break;
          first = false;
          final newMasters = <MasterSearchItem>[];
          final newSalons = <SalonSearchItem>[];
          if (waitingMasters.isEmpty) {
            newMasters.addAll(serverMasters.skip(masterAt).take(size));
            masterAt += newMasters.length;
          }
          if (waitingSalons.isEmpty) {
            newSalons.addAll(serverSalons.skip(salonAt).take(size));
            salonAt += newSalons.length;
          }
          final out = _merge(
            [...waitingMasters, ...newMasters],
            [...waitingSalons, ...newSalons],
            shown: shown,
            sort: sort,
            masterHasMore: masterAt < serverMasters.length,
            salonHasMore: salonAt < serverSalons.length,
          );
          shown.addAll(out.appended);
          waitingMasters = out.waitingMasters;
          waitingSalons = out.waitingSalons;
        }
        expect(
          shown.map(_name).toList(),
          expected,
          reason: 'seed $seed, size $size, $sort',
        );
      }
    }
  });
}
