// Unit tests for MasterMapper.fromDto — professionalTitle normalisation.
//
// WHY THIS FILE EXISTS
// --------------------
// The professionalTitle feature (feat/provider-professional-title) added
// empty→null normalisation in [MasterMapper.fromDto]:
//
//   professionalTitle: dto.professionalTitle?.isEmpty == true
//       ? null
//       : dto.professionalTitle,
//
// These tests pin that contract so a future mapper change cannot
// silently break the null-guard (which the UI uses to conditionally
// render the title row).
//
// Layer: Unit — pure Dart; no ProviderScope, no widget tree.

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/features/master/data/master_mapper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MasterMapper.fromDto — professionalTitle normalisation', () {
    MasterDetailResponse buildDto({required String? professionalTitle}) =>
        (MasterDetailResponseBuilder()
              ..masterId = 'master-1'
              ..firstName = 'Оля'
              ..lastName = 'Коваль'
              ..avgRating = 4.5
              ..reviewCount = 0
              ..masterType =
                  MasterDetailResponseMasterTypeEnum.INDEPENDENT_MASTER
              ..professionalTitle = professionalTitle)
            .build();

    test('maps a non-empty professionalTitle from the DTO unchanged', () {
      final master = MasterMapper.fromDto(
        buildDto(professionalTitle: 'Майстер манікюру'),
      );

      expect(master.professionalTitle, 'Майстер манікюру');
    });

    test('normalises an empty-string professionalTitle to null', () {
      final master = MasterMapper.fromDto(buildDto(professionalTitle: ''));

      expect(
        master.professionalTitle,
        isNull,
        reason:
            'an empty string from the API must be normalised to null so the '
            'UI null-guard hides the title row correctly',
      );
    });

    test('leaves professionalTitle as null when the DTO omits the field', () {
      final master = MasterMapper.fromDto(buildDto(professionalTitle: null));

      expect(master.professionalTitle, isNull);
    });

    test(
      'preserves leading/trailing whitespace — trimming is the repository\'s '
      'responsibility, not the mapper\'s',
      () {
        final master = MasterMapper.fromDto(
          buildDto(professionalTitle: '  Стиліст  '),
        );

        expect(
          master.professionalTitle,
          '  Стиліст  ',
          reason:
              'the mapper must NOT trim — trimming happens in the repository '
              'PATCH body; a value with padding from the server must survive '
              'the mapping boundary unchanged',
        );
      },
    );
  });

  group('MasterMapper.fromDto — bookingsThisMonth (Qase defect #25)', () {
    MasterDetailResponse buildDto({required int? bookingsThisMonth}) =>
        (MasterDetailResponseBuilder()
              ..masterId = 'master-1'
              ..firstName = 'Оля'
              ..lastName = 'Коваль'
              ..avgRating = 4.5
              ..reviewCount = 0
              ..masterType =
                  MasterDetailResponseMasterTypeEnum.INDEPENDENT_MASTER
              ..bookingsThisMonth = bookingsThisMonth)
            .build();

    test('passes a supplied count through unchanged', () {
      expect(
        MasterMapper.fromDto(buildDto(bookingsThisMonth: 14)).bookingsThisMonth,
        14,
      );
    });

    test('preserves a real ZERO as 0, not null', () {
      expect(
        MasterMapper.fromDto(buildDto(bookingsThisMonth: 0)).bookingsThisMonth,
        0,
        reason:
            'a master with an empty month must see "0", not the «—» that means '
            '"this endpoint does not report it" — the two are different facts',
      );
    });

    test('leaves an omitted count as null, NEVER coalesced to 0', () {
      expect(
        MasterMapper.fromDto(
          buildDto(bookingsThisMonth: null),
        ).bookingsThisMonth,
        isNull,
        reason:
            'the public GET /masters/{id} withholds this field, so null means '
            '"not supplied". Coalescing it to 0 would tell a master with a '
            'full calendar that they have no bookings.',
      );
    });
  });

  // Phase-330 — MasterDetailResponse gains region + the label parts.
  group('MasterMapper.fromDto — saved-settlement label parts', () {
    MasterDetailResponse buildDto() =>
        (MasterDetailResponseBuilder()
              ..masterId = 'master-330'
              ..firstName = 'Оля'
              ..lastName = 'Коваль'
              ..reviewCount = 0
              ..masterType =
                  MasterDetailResponseMasterTypeEnum.INDEPENDENT_MASTER
              ..city = 'Іванівка')
            .build();

    test('carries region, citySettlementType and cityHromadaNameUk', () {
      final master = MasterMapper.fromDto(
        buildDto().rebuild(
          (b) => b
            ..region = 'Полтавська'
            ..citySettlementType =
                MasterDetailResponseCitySettlementTypeEnum.VILLAGE
            ..cityHromadaNameUk = 'Шишацька',
        ),
      );

      expect(master.region, 'Полтавська');
      expect(master.citySettlementType, 'VILLAGE');
      expect(master.cityHromadaName, 'Шишацька');
      expect(master.savedSettlement?.name, 'Іванівка');
      expect(master.savedSettlement?.oblastName, 'Полтавська');
    });

    test('all three are null when the read predates phase-330 (or masks '
        'the city)', () {
      final master = MasterMapper.fromDto(buildDto());
      expect(master.region, isNull);
      expect(master.citySettlementType, isNull);
      expect(master.cityHromadaName, isNull);
    });
  });

  group('MasterMapper.fromDto — affiliated salon', () {
    MasterDetailResponse buildDto({String? salonId, bool withSalon = true}) {
      final b = MasterDetailResponseBuilder()
        ..masterId = 'master-1'
        ..reviewCount = 0
        ..masterType = MasterDetailResponseMasterTypeEnum.SALON_MASTER;
      if (withSalon) {
        b.salon
          ..id = salonId
          ..cityId = 'city-1'
          ..oblastId = 'oblast-1'
          ..name = 'Velvet'
          ..street = 'вул. Хрещатик'
          ..buildingNo = '22';
      }
      return b.build();
    }

    test('carries the nested salon name and address', () {
      final master = MasterMapper.fromDto(buildDto(salonId: 'salon-1'));

      expect(master.salonId, 'salon-1');
      expect(master.salon?.name, 'Velvet');
      expect(master.salon?.street, 'вул. Хрещатик');
      expect(master.salon?.buildingNo, '22');
    });

    test('salon is null when the response has none', () {
      expect(MasterMapper.fromDto(buildDto(withSalon: false)).salon, isNull);
    });

    test('a nested salon without an id does not fail the master', () {
      final master = MasterMapper.fromDto(buildDto());

      expect(master.id, 'master-1');
      expect(master.salon, isNull);
    });
  });

  group('MasterMapper.fromPublicDto — display name sanitising', () {
    final MasterDetailResponse dto =
        (MasterDetailResponseBuilder()
              ..masterId = 'master-1'
              ..firstName = '\u202EOla\u200B'
              ..lastName = '\u200B'
              ..masterType =
                  MasterDetailResponseMasterTypeEnum.INDEPENDENT_MASTER)
            .build();

    test('strips bidi and zero-width characters from the public name', () {
      final master = MasterMapper.fromPublicDto(dto);

      expect(master.firstName, 'Ola');
      expect(master.lastName, isEmpty);
    });

    test('leaves the own-profile name exactly as the server sent it', () {
      final master = MasterMapper.fromDto(dto);

      expect(master.firstName, '\u202EOla\u200B');
      expect(master.lastName, '\u200B');
    });
  });
}
