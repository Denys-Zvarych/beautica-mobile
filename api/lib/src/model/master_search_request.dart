//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/date.dart';
import 'package:beautica_api/src/model/location_filter.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'master_search_request.g.dart';

/// MasterSearchRequest
///
/// Properties:
/// * [location]
/// * [q]
/// * [category]
/// * [sort]
/// * [minPrice]
/// * [maxPrice]
/// * [minRating]
/// * [page]
/// * [size]
/// * [serviceTypeSlugs]
/// * [dateFrom] - First Kyiv day, yyyy-MM-dd; needs dateTo
/// * [dateTo] - Last Kyiv day (inclusive), yyyy-MM-dd
/// * [priceRangeValid]
/// * [withinResultWindow]
@BuiltValue()
abstract class MasterSearchRequest
    implements Built<MasterSearchRequest, MasterSearchRequestBuilder> {
  @BuiltValueField(wireName: r'location')
  LocationFilter? get location;

  @BuiltValueField(wireName: r'q')
  String? get q;

  @BuiltValueField(wireName: r'category')
  String? get category;

  @BuiltValueField(wireName: r'sort')
  MasterSearchRequestSortEnum? get sort;
  // enum sortEnum {  RATING_DESC,  PRICE_ASC,  PRICE_DESC,  REVIEWS_DESC,  };

  @BuiltValueField(wireName: r'minPrice')
  num? get minPrice;

  @BuiltValueField(wireName: r'maxPrice')
  num? get maxPrice;

  @BuiltValueField(wireName: r'minRating')
  num? get minRating;

  @BuiltValueField(wireName: r'page')
  int? get page;

  @BuiltValueField(wireName: r'size')
  int? get size;

  @BuiltValueField(wireName: r'serviceTypeSlugs')
  BuiltList<String>? get serviceTypeSlugs;

  /// First Kyiv day, yyyy-MM-dd; needs dateTo
  @BuiltValueField(wireName: r'dateFrom')
  Date? get dateFrom;

  /// Last Kyiv day (inclusive), yyyy-MM-dd
  @BuiltValueField(wireName: r'dateTo')
  Date? get dateTo;

  @BuiltValueField(wireName: r'priceRangeValid')
  bool? get priceRangeValid;

  @BuiltValueField(wireName: r'withinResultWindow')
  bool? get withinResultWindow;

  MasterSearchRequest._();

  factory MasterSearchRequest([void updates(MasterSearchRequestBuilder b)]) =
      _$MasterSearchRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(MasterSearchRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<MasterSearchRequest> get serializer =>
      _$MasterSearchRequestSerializer();
}

class _$MasterSearchRequestSerializer
    implements PrimitiveSerializer<MasterSearchRequest> {
  @override
  final Iterable<Type> types = const [
    MasterSearchRequest,
    _$MasterSearchRequest
  ];

  @override
  final String wireName = r'MasterSearchRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    MasterSearchRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.location != null) {
      yield r'location';
      yield serializers.serialize(
        object.location,
        specifiedType: const FullType(LocationFilter),
      );
    }
    if (object.q != null) {
      yield r'q';
      yield serializers.serialize(
        object.q,
        specifiedType: const FullType(String),
      );
    }
    if (object.category != null) {
      yield r'category';
      yield serializers.serialize(
        object.category,
        specifiedType: const FullType(String),
      );
    }
    if (object.sort != null) {
      yield r'sort';
      yield serializers.serialize(
        object.sort,
        specifiedType: const FullType(MasterSearchRequestSortEnum),
      );
    }
    if (object.minPrice != null) {
      yield r'minPrice';
      yield serializers.serialize(
        object.minPrice,
        specifiedType: const FullType(num),
      );
    }
    if (object.maxPrice != null) {
      yield r'maxPrice';
      yield serializers.serialize(
        object.maxPrice,
        specifiedType: const FullType(num),
      );
    }
    if (object.minRating != null) {
      yield r'minRating';
      yield serializers.serialize(
        object.minRating,
        specifiedType: const FullType(num),
      );
    }
    if (object.page != null) {
      yield r'page';
      yield serializers.serialize(
        object.page,
        specifiedType: const FullType(int),
      );
    }
    if (object.size != null) {
      yield r'size';
      yield serializers.serialize(
        object.size,
        specifiedType: const FullType(int),
      );
    }
    if (object.serviceTypeSlugs != null) {
      yield r'serviceTypeSlugs';
      yield serializers.serialize(
        object.serviceTypeSlugs,
        specifiedType: const FullType(BuiltList, [FullType(String)]),
      );
    }
    if (object.dateFrom != null) {
      yield r'dateFrom';
      yield serializers.serialize(
        object.dateFrom,
        specifiedType: const FullType(Date),
      );
    }
    if (object.dateTo != null) {
      yield r'dateTo';
      yield serializers.serialize(
        object.dateTo,
        specifiedType: const FullType(Date),
      );
    }
    if (object.priceRangeValid != null) {
      yield r'priceRangeValid';
      yield serializers.serialize(
        object.priceRangeValid,
        specifiedType: const FullType(bool),
      );
    }
    if (object.withinResultWindow != null) {
      yield r'withinResultWindow';
      yield serializers.serialize(
        object.withinResultWindow,
        specifiedType: const FullType(bool),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    MasterSearchRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    return _serializeProperties(serializers, object,
            specifiedType: specifiedType)
        .toList();
  }

  void _deserializeProperties(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
    required List<Object?> serializedList,
    required MasterSearchRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'location':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(LocationFilter),
          ) as LocationFilter;
          result.location.replace(valueDes);
          break;
        case r'q':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.q = valueDes;
          break;
        case r'category':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.category = valueDes;
          break;
        case r'sort':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(MasterSearchRequestSortEnum),
          ) as MasterSearchRequestSortEnum;
          result.sort = valueDes;
          break;
        case r'minPrice':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(num),
          ) as num;
          result.minPrice = valueDes;
          break;
        case r'maxPrice':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(num),
          ) as num;
          result.maxPrice = valueDes;
          break;
        case r'minRating':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(num),
          ) as num;
          result.minRating = valueDes;
          break;
        case r'page':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
          result.page = valueDes;
          break;
        case r'size':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
          result.size = valueDes;
          break;
        case r'serviceTypeSlugs':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(BuiltList, [FullType(String)]),
          ) as BuiltList<String>;
          result.serviceTypeSlugs.replace(valueDes);
          break;
        case r'dateFrom':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(Date),
          ) as Date;
          result.dateFrom = valueDes;
          break;
        case r'dateTo':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(Date),
          ) as Date;
          result.dateTo = valueDes;
          break;
        case r'priceRangeValid':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.priceRangeValid = valueDes;
          break;
        case r'withinResultWindow':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.withinResultWindow = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  MasterSearchRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = MasterSearchRequestBuilder();
    final serializedList = (serialized as Iterable<Object?>).toList();
    final unhandled = <Object?>[];
    _deserializeProperties(
      serializers,
      serialized,
      specifiedType: specifiedType,
      serializedList: serializedList,
      unhandled: unhandled,
      result: result,
    );
    return result.build();
  }
}

class MasterSearchRequestSortEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'RATING_DESC')
  static const MasterSearchRequestSortEnum RATING_DESC =
      _$masterSearchRequestSortEnum_RATING_DESC;
  @BuiltValueEnumConst(wireName: r'PRICE_ASC')
  static const MasterSearchRequestSortEnum PRICE_ASC =
      _$masterSearchRequestSortEnum_PRICE_ASC;
  @BuiltValueEnumConst(wireName: r'PRICE_DESC')
  static const MasterSearchRequestSortEnum PRICE_DESC =
      _$masterSearchRequestSortEnum_PRICE_DESC;
  @BuiltValueEnumConst(wireName: r'REVIEWS_DESC')
  static const MasterSearchRequestSortEnum REVIEWS_DESC =
      _$masterSearchRequestSortEnum_REVIEWS_DESC;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const MasterSearchRequestSortEnum unknownDefaultOpenApi =
      _$masterSearchRequestSortEnum_unknownDefaultOpenApi;

  static Serializer<MasterSearchRequestSortEnum> get serializer =>
      _$masterSearchRequestSortEnumSerializer;

  const MasterSearchRequestSortEnum._(String name) : super(name);

  static BuiltSet<MasterSearchRequestSortEnum> get values =>
      _$masterSearchRequestSortEnumValues;
  static MasterSearchRequestSortEnum valueOf(String name) =>
      _$masterSearchRequestSortEnumValueOf(name);
}
