//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/work_interval_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'extra_hours_request.g.dart';

/// ExtraHoursRequest
///
/// Properties:
/// * [mode]
/// * [intervals]
/// * [times]
/// * [cancelOverlapping]
/// * [modeConsistent]
@BuiltValue()
abstract class ExtraHoursRequest
    implements Built<ExtraHoursRequest, ExtraHoursRequestBuilder> {
  @BuiltValueField(wireName: r'mode')
  ExtraHoursRequestModeEnum get mode;
  // enum modeEnum {  INTERVAL,  EXPLICIT_TIMES,  };

  @BuiltValueField(wireName: r'intervals')
  BuiltList<WorkIntervalDto>? get intervals;

  @BuiltValueField(wireName: r'times')
  BuiltList<String>? get times;

  @BuiltValueField(wireName: r'cancelOverlapping')
  bool? get cancelOverlapping;

  @BuiltValueField(wireName: r'modeConsistent')
  bool? get modeConsistent;

  ExtraHoursRequest._();

  factory ExtraHoursRequest([void updates(ExtraHoursRequestBuilder b)]) =
      _$ExtraHoursRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ExtraHoursRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ExtraHoursRequest> get serializer =>
      _$ExtraHoursRequestSerializer();
}

class _$ExtraHoursRequestSerializer
    implements PrimitiveSerializer<ExtraHoursRequest> {
  @override
  final Iterable<Type> types = const [ExtraHoursRequest, _$ExtraHoursRequest];

  @override
  final String wireName = r'ExtraHoursRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ExtraHoursRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'mode';
    yield serializers.serialize(
      object.mode,
      specifiedType: const FullType(ExtraHoursRequestModeEnum),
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
    if (object.cancelOverlapping != null) {
      yield r'cancelOverlapping';
      yield serializers.serialize(
        object.cancelOverlapping,
        specifiedType: const FullType(bool),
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
    ExtraHoursRequest object, {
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
    required ExtraHoursRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'mode':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ExtraHoursRequestModeEnum),
          ) as ExtraHoursRequestModeEnum;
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
        case r'cancelOverlapping':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.cancelOverlapping = valueDes;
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
  ExtraHoursRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ExtraHoursRequestBuilder();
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

class ExtraHoursRequestModeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'INTERVAL')
  static const ExtraHoursRequestModeEnum INTERVAL =
      _$extraHoursRequestModeEnum_INTERVAL;
  @BuiltValueEnumConst(wireName: r'EXPLICIT_TIMES')
  static const ExtraHoursRequestModeEnum EXPLICIT_TIMES =
      _$extraHoursRequestModeEnum_EXPLICIT_TIMES;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ExtraHoursRequestModeEnum unknownDefaultOpenApi =
      _$extraHoursRequestModeEnum_unknownDefaultOpenApi;

  static Serializer<ExtraHoursRequestModeEnum> get serializer =>
      _$extraHoursRequestModeEnumSerializer;

  const ExtraHoursRequestModeEnum._(String name) : super(name);

  static BuiltSet<ExtraHoursRequestModeEnum> get values =>
      _$extraHoursRequestModeEnumValues;
  static ExtraHoursRequestModeEnum valueOf(String name) =>
      _$extraHoursRequestModeEnumValueOf(name);
}
