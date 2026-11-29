//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/date.dart';
import 'package:beautica_api/src/model/work_interval_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'extra_hours_response.g.dart';

/// ExtraHoursResponse
///
/// Properties:
/// * [date]
/// * [mode]
/// * [intervals]
/// * [times]
@BuiltValue()
abstract class ExtraHoursResponse
    implements Built<ExtraHoursResponse, ExtraHoursResponseBuilder> {
  @BuiltValueField(wireName: r'date')
  Date? get date;

  @BuiltValueField(wireName: r'mode')
  ExtraHoursResponseModeEnum? get mode;
  // enum modeEnum {  INTERVAL,  EXPLICIT_TIMES,  };

  @BuiltValueField(wireName: r'intervals')
  BuiltList<WorkIntervalDto>? get intervals;

  @BuiltValueField(wireName: r'times')
  BuiltList<String>? get times;

  ExtraHoursResponse._();

  factory ExtraHoursResponse([void updates(ExtraHoursResponseBuilder b)]) =
      _$ExtraHoursResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ExtraHoursResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ExtraHoursResponse> get serializer =>
      _$ExtraHoursResponseSerializer();
}

class _$ExtraHoursResponseSerializer
    implements PrimitiveSerializer<ExtraHoursResponse> {
  @override
  final Iterable<Type> types = const [ExtraHoursResponse, _$ExtraHoursResponse];

  @override
  final String wireName = r'ExtraHoursResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ExtraHoursResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.date != null) {
      yield r'date';
      yield serializers.serialize(
        object.date,
        specifiedType: const FullType(Date),
      );
    }
    if (object.mode != null) {
      yield r'mode';
      yield serializers.serialize(
        object.mode,
        specifiedType: const FullType(ExtraHoursResponseModeEnum),
      );
    }
    if (object.intervals != null) {
      yield r'intervals';
      yield serializers.serialize(
        object.intervals,
        specifiedType: const FullType(BuiltList, [FullType(WorkIntervalDto)]),
      );
    }
    if (object.times != null) {
      yield r'times';
      yield serializers.serialize(
        object.times,
        specifiedType: const FullType(BuiltList, [FullType(String)]),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ExtraHoursResponse object, {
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
    required ExtraHoursResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'date':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(Date),
          ) as Date;
          result.date = valueDes;
          break;
        case r'mode':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ExtraHoursResponseModeEnum),
          ) as ExtraHoursResponseModeEnum;
          result.mode = valueDes;
          break;
        case r'intervals':
          final valueDes = serializers.deserialize(
            value,
            specifiedType:
                const FullType(BuiltList, [FullType(WorkIntervalDto)]),
          ) as BuiltList<WorkIntervalDto>;
          result.intervals.replace(valueDes);
          break;
        case r'times':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(BuiltList, [FullType(String)]),
          ) as BuiltList<String>;
          result.times.replace(valueDes);
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ExtraHoursResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ExtraHoursResponseBuilder();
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

class ExtraHoursResponseModeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'INTERVAL')
  static const ExtraHoursResponseModeEnum INTERVAL =
      _$extraHoursResponseModeEnum_INTERVAL;
  @BuiltValueEnumConst(wireName: r'EXPLICIT_TIMES')
  static const ExtraHoursResponseModeEnum EXPLICIT_TIMES =
      _$extraHoursResponseModeEnum_EXPLICIT_TIMES;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ExtraHoursResponseModeEnum unknownDefaultOpenApi =
      _$extraHoursResponseModeEnum_unknownDefaultOpenApi;

  static Serializer<ExtraHoursResponseModeEnum> get serializer =>
      _$extraHoursResponseModeEnumSerializer;

  const ExtraHoursResponseModeEnum._(String name) : super(name);

  static BuiltSet<ExtraHoursResponseModeEnum> get values =>
      _$extraHoursResponseModeEnumValues;
  static ExtraHoursResponseModeEnum valueOf(String name) =>
      _$extraHoursResponseModeEnumValueOf(name);
}
