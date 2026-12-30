// Phase 761 D14 — one sort order over masters and salons.
//
// Each endpoint sends its own sorted pages; this joins them without ever
// reordering inside a kind.
//
// Pure Dart: no Flutter imports.

import '../../../core/media/portfolio/portfolio_photo.dart';
import 'master_search_item.dart';
import 'salon_search_item.dart';
import 'search_filters.dart';
import 'search_result_item.dart';

/// What one join gives: the cards to append and the ones held back.
typedef MergedSearchResults = ({
  List<SearchResultItem> appended,
  List<MasterSearchItem> waitingMasters,
  List<SalonSearchItem> waitingSalons,
});

/// Joins the two waiting lists onto [shown], best card first by [sort].
///
/// Only certain places are taken: when one kind's list runs out while that kind
/// still has pages, joining stops and the rest of the other kind stays waiting.
/// Fully equal cards alternate, a master first.
///
/// A provider already shown or already waiting is dropped, and a card that
/// becomes shown loses the photo ids an earlier card carries: a photo id names
/// its Hero tag, which must be unique in the whole list.
MergedSearchResults mergeSearchResults({
  required List<SearchResultItem> shown,
  required List<MasterSearchItem> masters,
  required List<SalonSearchItem> salons,
  required bool masterHasMore,
  required bool salonHasMore,
  required SearchSort sort,
}) {
  final Set<String> ids = <String>{};
  final Set<String> photoIds = <String>{};
  for (final SearchResultItem item in shown) {
    ids.add(item.id);
    for (final PortfolioPhoto p in switch (item) {
      MasterResultItem(:final master) => master.photos,
      SalonResultItem(:final salon) => salon.photos,
    }) {
      photoIds.add(p.id);
    }
  }
  final List<MasterResultItem> m = <MasterResultItem>[
    for (final MasterSearchItem master in masters)
      if (ids.add(MasterResultItem(master).id)) MasterResultItem(master),
  ];
  final List<SalonResultItem> s = <SalonResultItem>[
    for (final SalonSearchItem salon in salons)
      if (ids.add(SalonResultItem(salon).id)) SalonResultItem(salon),
  ];

  // The list itself when nothing repeats.
  List<PortfolioPhoto> unseen(List<PortfolioPhoto> photos) {
    final List<PortfolioPhoto> kept = <PortfolioPhoto>[
      for (final PortfolioPhoto p in photos)
        if (photoIds.add(p.id)) p,
    ];
    return kept.length == photos.length ? photos : kept;
  }

  final List<SearchResultItem> appended = <SearchResultItem>[];
  SearchResultItem? last = shown.isEmpty ? null : shown.last;
  int mi = 0;
  int si = 0;
  while (true) {
    final bool hasMaster = mi < m.length;
    final bool hasSalon = si < s.length;
    final bool takeMaster;
    if (hasMaster && hasSalon) {
      final int c = _compare(_keys(m[mi]), _keys(s[si]), sort);
      takeMaster = c != 0 ? c < 0 : last is! MasterResultItem;
    } else if (hasMaster && !salonHasMore) {
      takeMaster = true;
    } else if (hasSalon && !masterHasMore) {
      takeMaster = false;
    } else {
      break;
    }
    final SearchResultItem next;
    if (takeMaster) {
      final MasterSearchItem master = m[mi++].master;
      final List<PortfolioPhoto> photos = unseen(master.photos);
      next = MasterResultItem(
        identical(photos, master.photos)
            ? master
            : master.copyWith(photos: photos),
      );
    } else {
      final SalonSearchItem salon = s[si++].salon;
      final List<PortfolioPhoto> photos = unseen(salon.photos);
      next = SalonResultItem(
        identical(photos, salon.photos)
            ? salon
            : salon.copyWith(photos: photos),
      );
    }
    appended.add(next);
    last = next;
  }

  return (
    appended: appended,
    waitingMasters: <MasterSearchItem>[
      for (final MasterResultItem item in m.skip(mi)) item.master,
    ],
    waitingSalons: <SalonSearchItem>[
      for (final SalonResultItem item in s.skip(si)) item.salon,
    ],
  );
}

/// The values a card is ordered by. [rating] and [reviews] are both null for a
/// provider without reviews.
typedef _Keys = ({double? price, double? rating, int? reviews});

_Keys _keys(SearchResultItem item) {
  final (double? price, double? rating, int? count) = switch (item) {
    MasterResultItem(:final master) => (
      master.minEffectivePrice,
      master.avgRating,
      master.reviewCount,
    ),
    SalonResultItem(:final salon) => (
      salon.priceMin,
      salon.avgRating,
      salon.reviewCount,
    ),
  };
  final bool reviewed = rating != null && count != null && count > 0;
  return (
    price: price,
    rating: reviewed ? rating : null,
    reviews: reviewed ? count : null,
  );
}

/// Negative when [a] goes before [b]; 0 when the sort cannot tell them apart.
int _compare(_Keys a, _Keys b, SearchSort sort) {
  switch (sort) {
    case SearchSort.priceAsc:
      return _missingLast(a.price, b.price, (x, y) => x.compareTo(y));
    case SearchSort.priceDesc:
      return _missingLast(a.price, b.price, (x, y) => y.compareTo(x));
    case SearchSort.ratingDesc:
      final int c = _highFirst(a.rating, b.rating);
      return c != 0 ? c : _highFirst(a.reviews, b.reviews);
    case SearchSort.reviewsDesc:
      final int c = _highFirst(a.reviews, b.reviews);
      return c != 0 ? c : _highFirst(a.rating, b.rating);
  }
}

int _highFirst(num? a, num? b) => _missingLast(a, b, (x, y) => y.compareTo(x));

int _missingLast<T extends num>(T? a, T? b, int Function(T, T) compare) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return compare(a, b);
}
