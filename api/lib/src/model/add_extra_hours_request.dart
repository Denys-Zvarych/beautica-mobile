//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/work_interval_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'add_extra_hours_request.g.dart';

/// AddExtraHoursRequest
///
/// Properties:
/// * [mode]
/// * [intervals]
/// * [times]
/// * [modeConsistent]
@BuiltValue()
abstract class AddExtraHoursRequest
    implements Built<AddExtraHoursRequest, AddExtraHoursRequestBuilder> {
  @BuiltValueField(wireName: r'mode')
  AddExtraHoursRequestModeEnum get mode;
  // enum modeEnum {  INTERVAL,  EXPLICIT_TIMES,  };

  @BuiltValueField(wireName: r'intervals')
  BuiltList<WorkIntervalDto>? get intervals;

  @BuiltValueField(wireName: r'times')
  BuiltList<String>? get times;

  @BuiltValueField(wireName: r'modeConsistent')
  bool? get modeConsistent;

  AddExtraHoursRequest._();

  factory AddExtraHoursRequest([void updates(AddExtraHoursRequestBuilder b)]) =
      _$AddExtraHoursRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(AddExtraHoursRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<AddExtraHoursRequest> get serializer =>
      _$AddExtraHoursRequestSerializer();
}

class _$AddExtraHoursRequestSerializer
    implements PrimitiveSerializer<AddExtraHoursRequest> {
  @override
  final Iterable<Type> types = const [
    AddExtraHoursRequest,
    _$AddExtraHoursRequest
  ];

  @override
  final String wireName = r'AddExtraHoursRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    AddExtraHoursRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'mode';
    yield serializers.serialize(
      object.mode,
      specifiedType: const FullType(AddExtraHoursRequestModeEnum),
    );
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
    if (object.modeConsistent != null) {
      yield r'modeConsistent';
      yield serializers.serialize(
        object.modeConsistent,
        specifiedType: const FullType(bool),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    AddExtraHoursRequest object, {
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
    required AddExtraHoursRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'mode':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(AddExtraHoursRequestModeEnum),
          ) as AddExtraHoursRequestModeEnum;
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
        case r'modeConsistent':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.modeConsistent = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  AddExtraHoursRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = AddExtraHoursRequestBuilder();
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

class AddExtraHoursRequestModeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'INTERVAL')
  static const AddExtraHoursRequestModeEnum INTERVAL =
      _$addExtraHoursRequestModeEnum_INTERVAL;
  @BuiltValueEnumConst(wireName: r'EXPLICIT_TIMES')
  static const AddExtraHoursRequestModeEnum EXPLICIT_TIMES =
      _$addExtraHoursRequestModeEnum_EXPLICIT_TIMES;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const AddExtraHoursRequestModeEnum unknownDefaultOpenApi =
      _$addExtraHoursRequestModeEnum_unknownDefaultOpenApi;

  static Serializer<AddExtraHoursRequestModeEnum> get serializer =>
      _$addExtraHoursRequestModeEnumSerializer;

  const AddExtraHoursRequestModeEnum._(String name) : super(name);

  static BuiltSet<AddExtraHoursRequestModeEnum> get values =>
      _$addExtraHoursRequestModeEnumValues;
  static AddExtraHoursRequestModeEnum valueOf(String name) =>
      _$addExtraHoursRequestModeEnumValueOf(name);
}
