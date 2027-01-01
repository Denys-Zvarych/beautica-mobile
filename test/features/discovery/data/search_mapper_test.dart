// Phase 759 — the new search card fields: photos, photoCount, salon rating.

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/features/discovery/data/search_mapper.dart';
import 'package:beautica_mobile/features/discovery/domain/master_search_item.dart';
import 'package:beautica_mobile/features/discovery/domain/salon_search_item.dart';
import 'package:built_collection/built_collection.dart';
import 'package:flutter_test/flutter_test.dart';

ListBuilder<SearchCardPhoto> _photos(int n) =>
    ListBuilder<SearchCardPhoto>(<SearchCardPhoto>[
      for (int i = 0; i < n; i++)
        SearchCardPhoto(
          (b) => b
            ..id = 'p$i'
            ..url = 'https://media.test/$i.webp',
        ),
    ]);

MasterSearchItem _master({ListBuilder<SearchCardPhoto>? photos, int? count}) =>
    MasterSearchMapper.fromDto(
      MasterSearchResult(
        (b) => b
          ..masterId = 'm1'
          ..photos = photos
          ..photoCount = count,
      ),
    );

SalonSearchItem _salon({
  ListBuilder<SearchCardPhoto>? photos,
  int? count,
  num? rating,
  int? reviews,
}) => SalonSearchMapper.fromDto(
  SalonSearchResult(
    (b) => b
      ..salonId = 's1'
      ..photos = photos
      ..photoCount = count
      ..avgRating = rating
      ..reviewCount = reviews,
  ),
);

void main() {
  test('a server without the new fields: no photos, 0, no rating', () {
    expect(_master().photos, isEmpty);
    expect(_master().photoCount, 0);
    final SalonSearchItem s = _salon();
    expect(s.photos, isEmpty);
    expect(s.photoCount, 0);
    expect(s.avgRating, isNull);
    expect(s.reviewCount, isNull);
  });

  test('0 photos', () {
    expect(_master(photos: _photos(0), count: 0).photos, isEmpty);
    expect(_salon(photos: _photos(0), count: 0).photoCount, 0);
  });

  test('photos keep their order, the total may be larger', () {
    final MasterSearchItem m = _master(photos: _photos(10), count: 11);
    expect(m.photos, hasLength(10));
    expect(m.photos.first.id, 'p0');
    expect(m.photos.last.url, 'https://media.test/9.webp');
    expect(m.photoCount, 11);
    expect(_salon(photos: _photos(11), count: 11).photos, hasLength(11));
  });

  test('a total below the list length (or absent) gives the length', () {
    expect(_master(photos: _photos(11), count: 3).photoCount, 11);
    expect(_salon(photos: _photos(2)).photoCount, 2);
  });

  test('an entry without id or url is dropped', () {
    final ListBuilder<SearchCardPhoto> list = _photos(1)
      ..add(SearchCardPhoto((b) => b..id = 'x'))
      ..add(SearchCardPhoto((b) => b..url = 'https://media.test/y.webp'))
      ..add(
        SearchCardPhoto(
          (b) => b
            ..id = ''
            ..url = 'https://media.test/z.webp',
        ),
      );
    expect(_master(photos: list).photos, hasLength(1));
  });

  test('a negative total gives the list length, never below 0', () {
    expect(_master(count: -1).photoCount, 0);
    expect(_salon(photos: _photos(0), count: -1).photoCount, 0);
    expect(_master(photos: _photos(2), count: -1).photoCount, 2);
  });

  test('a huge total is carried as sent; the widgets cap it', () {
    expect(
      _master(photos: _photos(2), count: 2147483647).photoCount,
      2147483647,
    );
    expect(_salon(count: 2147483647).photoCount, 2147483647);
  });

  test('an empty url is dropped from a salon card too', () {
    final ListBuilder<SearchCardPhoto> list = _photos(1)
      ..add(
        SearchCardPhoto(
          (b) => b
            ..id = 'x'
            ..url = '',
        ),
      );
    final SalonSearchItem s = _salon(photos: list, count: 2);
    expect(s.photos.map((p) => p.id), <String>['p0']);
    expect(s.photoCount, 2);
  });

  test('a foreign host passes the mapper: MED-22 is enforced where drawn', () {
    final ListBuilder<SearchCardPhoto> list = ListBuilder<SearchCardPhoto>(
      <SearchCardPhoto>[
        SearchCardPhoto(
          (b) => b
            ..id = 'evil'
            ..url = 'https://evil.test/x.webp',
        ),
      ],
    );
    expect(_master(photos: list).photos.single.url, 'https://evil.test/x.webp');
  });

  test('salon rating and review count are mapped', () {
    final SalonSearchItem s = _salon(rating: 4.5, reviews: 7);
    expect(s.avgRating, 4.5);
    expect(s.reviewCount, 7);
  });

  test('a repeated photo id is kept once', () {
    final ListBuilder<SearchCardPhoto> list = _photos(2)
      ..add(_photos(1).build().first);
    expect(_master(photos: list, count: 3).photos, hasLength(2));
    expect(_salon(photos: list, count: 3).photos, hasLength(2));
  });

  test('names and labels lose bidi and zero-width characters', () {
    const String dirty = '\u202EОля\u200B';
    final MasterSearchItem m = MasterSearchMapper.fromDto(
      MasterSearchResult(
        (b) => b
          ..masterId = 'm'
          ..firstName = dirty
          ..lastName = dirty
          ..cityLabel = dirty
          ..districtLabel = dirty,
      ),
    );
    expect(<String?>[
      m.firstName,
      m.lastName,
      m.cityLabel,
      m.districtLabel,
    ], everyElement('Оля'));
    final SalonSearchItem s = SalonSearchMapper.fromDto(
      SalonSearchResult(
        (b) => b
          ..salonId = 's'
          ..name = dirty
          ..cityLabel = dirty
          ..districtLabel = dirty,
      ),
    );
    expect(<String?>[
      s.name,
      s.cityLabel,
      s.districtLabel,
    ], everyElement('Оля'));
    // Nothing visible left → empty, so the card shows its fallback name.
    expect(
      SalonSearchMapper.fromDto(
        SalonSearchResult(
          (b) => b
            ..salonId = 's'
            ..name = '\u202E\u200B',
        ),
      ).name,
      isEmpty,
    );
  });

  test('service names are sanitised, a name with nothing left is dropped', () {
    final ListBuilder<String> names = ListBuilder<String>(<String>[
      '\u202EБрови\u200B',
      '\u202E\u200B',
    ]);
    final MasterSearchItem m = MasterSearchMapper.fromDto(
      MasterSearchResult(
        (b) => b
          ..masterId = 'm'
          ..serviceNames = names
          ..matchedServiceNames = names,
      ),
    );
    final SalonSearchItem s = SalonSearchMapper.fromDto(
      SalonSearchResult(
        (b) => b
          ..salonId = 's'
          ..serviceNames = names
          ..matchedServiceNames = names,
      ),
    );
    expect(m.serviceNames, <String>['Брови']);
    expect(s.serviceNames, <String>['Брови']);
    expect(<String?>[
      m.servicesLine,
      m.matchedServicesLine,
      s.servicesLine,
      s.matchedServicesLine,
    ], everyElement('Брови'));
  });
}
