//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/work_interval_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'extra_hours_dto.g.dart';

/// ExtraHoursDto
///
/// Properties:
/// * [mode]
/// * [intervals]
/// * [times]
/// * [empty]
@BuiltValue()
abstract class ExtraHoursDto
    implements Built<ExtraHoursDto, ExtraHoursDtoBuilder> {
  @BuiltValueField(wireName: r'mode')
  ExtraHoursDtoModeEnum? get mode;
  // enum modeEnum {  INTERVAL,  EXPLICIT_TIMES,  };

  @BuiltValueField(wireName: r'intervals')
  BuiltList<WorkIntervalDto>? get intervals;

  @BuiltValueField(wireName: r'times')
  BuiltList<String>? get times;

  @BuiltValueField(wireName: r'empty')
  bool? get empty;

  ExtraHoursDto._();

  factory ExtraHoursDto([void updates(ExtraHoursDtoBuilder b)]) =
      _$ExtraHoursDto;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ExtraHoursDtoBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ExtraHoursDto> get serializer =>
      _$ExtraHoursDtoSerializer();
}

class _$ExtraHoursDtoSerializer implements PrimitiveSerializer<ExtraHoursDto> {
  @override
  final Iterable<Type> types = const [ExtraHoursDto, _$ExtraHoursDto];

  @override
  final String wireName = r'ExtraHoursDto';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ExtraHoursDto object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.mode != null) {
      yield r'mode';
      yield serializers.serialize(
        object.mode,
        specifiedType: const FullType(ExtraHoursDtoModeEnum),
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
    if (object.empty != null) {
      yield r'empty';
      yield serializers.serialize(
        object.empty,
        specifiedType: const FullType(bool),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ExtraHoursDto object, {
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
    required ExtraHoursDtoBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'mode':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ExtraHoursDtoModeEnum),
          ) as ExtraHoursDtoModeEnum;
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
        case r'empty':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.empty = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ExtraHoursDto deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ExtraHoursDtoBuilder();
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

class ExtraHoursDtoModeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'INTERVAL')
  static const ExtraHoursDtoModeEnum INTERVAL =
      _$extraHoursDtoModeEnum_INTERVAL;
  @BuiltValueEnumConst(wireName: r'EXPLICIT_TIMES')
  static const ExtraHoursDtoModeEnum EXPLICIT_TIMES =
      _$extraHoursDtoModeEnum_EXPLICIT_TIMES;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ExtraHoursDtoModeEnum unknownDefaultOpenApi =
      _$extraHoursDtoModeEnum_unknownDefaultOpenApi;

  static Serializer<ExtraHoursDtoModeEnum> get serializer =>
      _$extraHoursDtoModeEnumSerializer;

  const ExtraHoursDtoModeEnum._(String name) : super(name);

  static BuiltSet<ExtraHoursDtoModeEnum> get values =>
      _$extraHoursDtoModeEnumValues;
  static ExtraHoursDtoModeEnum valueOf(String name) =>
      _$extraHoursDtoModeEnumValueOf(name);
}
