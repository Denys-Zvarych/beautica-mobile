//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/date.dart';
import 'package:beautica_api/src/model/work_interval_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'extra_hours_conflict_query_request.g.dart';

/// ExtraHoursConflictQueryRequest
///
/// Properties:
/// * [date]
/// * [mode]
/// * [intervals]
/// * [times]
/// * [modeConsistent]
@BuiltValue()
abstract class ExtraHoursConflictQueryRequest
    implements
        Built<ExtraHoursConflictQueryRequest,
            ExtraHoursConflictQueryRequestBuilder> {
  @BuiltValueField(wireName: r'date')
  Date get date;

  @BuiltValueField(wireName: r'mode')
  ExtraHoursConflictQueryRequestModeEnum? get mode;
  // enum modeEnum {  INTERVAL,  EXPLICIT_TIMES,  };

  @BuiltValueField(wireName: r'intervals')
  BuiltList<WorkIntervalDto>? get intervals;

  @BuiltValueField(wireName: r'times')
  BuiltList<String>? get times;

  @BuiltValueField(wireName: r'modeConsistent')
  bool? get modeConsistent;

  ExtraHoursConflictQueryRequest._();

  factory ExtraHoursConflictQueryRequest(
          [void updates(ExtraHoursConflictQueryRequestBuilder b)]) =
      _$ExtraHoursConflictQueryRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ExtraHoursConflictQueryRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ExtraHoursConflictQueryRequest> get serializer =>
      _$ExtraHoursConflictQueryRequestSerializer();
}

class _$ExtraHoursConflictQueryRequestSerializer
    implements PrimitiveSerializer<ExtraHoursConflictQueryRequest> {
  @override
  final Iterable<Type> types = const [
    ExtraHoursConflictQueryRequest,
    _$ExtraHoursConflictQueryRequest
  ];

  @override
  final String wireName = r'ExtraHoursConflictQueryRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ExtraHoursConflictQueryRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'date';
    yield serializers.serialize(
      object.date,
      specifiedType: const FullType(Date),
    );
    if (object.mode != null) {
      yield r'mode';
      yield serializers.serialize(
        object.mode,
        specifiedType: const FullType(ExtraHoursConflictQueryRequestModeEnum),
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
    ExtraHoursConflictQueryRequest object, {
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
    required ExtraHoursConflictQueryRequestBuilder result,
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
            specifiedType:
                const FullType(ExtraHoursConflictQueryRequestModeEnum),
          ) as ExtraHoursConflictQueryRequestModeEnum;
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
  ExtraHoursConflictQueryRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ExtraHoursConflictQueryRequestBuilder();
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

class ExtraHoursConflictQueryRequestModeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'INTERVAL')
  static const ExtraHoursConflictQueryRequestModeEnum INTERVAL =
      _$extraHoursConflictQueryRequestModeEnum_INTERVAL;
  @BuiltValueEnumConst(wireName: r'EXPLICIT_TIMES')
  static const ExtraHoursConflictQueryRequestModeEnum EXPLICIT_TIMES =
      _$extraHoursConflictQueryRequestModeEnum_EXPLICIT_TIMES;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ExtraHoursConflictQueryRequestModeEnum unknownDefaultOpenApi =
      _$extraHoursConflictQueryRequestModeEnum_unknownDefaultOpenApi;

  static Serializer<ExtraHoursConflictQueryRequestModeEnum> get serializer =>
      _$extraHoursConflictQueryRequestModeEnumSerializer;

  const ExtraHoursConflictQueryRequestModeEnum._(String name) : super(name);

  static BuiltSet<ExtraHoursConflictQueryRequestModeEnum> get values =>
      _$extraHoursConflictQueryRequestModeEnumValues;
  static ExtraHoursConflictQueryRequestModeEnum valueOf(String name) =>
      _$extraHoursConflictQueryRequestModeEnumValueOf(name);
}
