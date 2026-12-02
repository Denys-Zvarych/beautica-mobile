//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'schedule_error_response.g.dart';

/// ScheduleErrorResponse
///
/// Properties:
/// * [code]
@BuiltValue()
abstract class ScheduleErrorResponse
    implements Built<ScheduleErrorResponse, ScheduleErrorResponseBuilder> {
  @BuiltValueField(wireName: r'code')
  ScheduleErrorResponseCodeEnum? get code;
  // enum codeEnum {  SCHEDULE_WINDOW_OVERLAP,  SCHEDULE_RANGE_START_PAST,  SCHEDULE_RANGE_END_TOO_FAR,  SCHEDULE_RANGE_INVERTED,  SCHEDULE_DAY_INVALID,  };

  ScheduleErrorResponse._();

  factory ScheduleErrorResponse(
      [void updates(ScheduleErrorResponseBuilder b)]) = _$ScheduleErrorResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ScheduleErrorResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ScheduleErrorResponse> get serializer =>
      _$ScheduleErrorResponseSerializer();
}

class _$ScheduleErrorResponseSerializer
    implements PrimitiveSerializer<ScheduleErrorResponse> {
  @override
  final Iterable<Type> types = const [
    ScheduleErrorResponse,
    _$ScheduleErrorResponse
  ];

  @override
  final String wireName = r'ScheduleErrorResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ScheduleErrorResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.code != null) {
      yield r'code';
      yield serializers.serialize(
        object.code,
        specifiedType: const FullType(ScheduleErrorResponseCodeEnum),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ScheduleErrorResponse object, {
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
    required ScheduleErrorResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'code':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ScheduleErrorResponseCodeEnum),
          ) as ScheduleErrorResponseCodeEnum;
          result.code = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ScheduleErrorResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ScheduleErrorResponseBuilder();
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

class ScheduleErrorResponseCodeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'SCHEDULE_WINDOW_OVERLAP')
  static const ScheduleErrorResponseCodeEnum WINDOW_OVERLAP =
      _$scheduleErrorResponseCodeEnum_WINDOW_OVERLAP;
  @BuiltValueEnumConst(wireName: r'SCHEDULE_RANGE_START_PAST')
  static const ScheduleErrorResponseCodeEnum RANGE_START_PAST =
      _$scheduleErrorResponseCodeEnum_RANGE_START_PAST;
  @BuiltValueEnumConst(wireName: r'SCHEDULE_RANGE_END_TOO_FAR')
  static const ScheduleErrorResponseCodeEnum RANGE_END_TOO_FAR =
      _$scheduleErrorResponseCodeEnum_RANGE_END_TOO_FAR;
  @BuiltValueEnumConst(wireName: r'SCHEDULE_RANGE_INVERTED')
  static const ScheduleErrorResponseCodeEnum RANGE_INVERTED =
      _$scheduleErrorResponseCodeEnum_RANGE_INVERTED;
  @BuiltValueEnumConst(wireName: r'SCHEDULE_DAY_INVALID')
  static const ScheduleErrorResponseCodeEnum DAY_INVALID =
      _$scheduleErrorResponseCodeEnum_DAY_INVALID;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ScheduleErrorResponseCodeEnum unknownDefaultOpenApi =
      _$scheduleErrorResponseCodeEnum_unknownDefaultOpenApi;

  static Serializer<ScheduleErrorResponseCodeEnum> get serializer =>
      _$scheduleErrorResponseCodeEnumSerializer;

  const ScheduleErrorResponseCodeEnum._(String name) : super(name);

  static BuiltSet<ScheduleErrorResponseCodeEnum> get values =>
      _$scheduleErrorResponseCodeEnumValues;
  static ScheduleErrorResponseCodeEnum valueOf(String name) =>
      _$scheduleErrorResponseCodeEnumValueOf(name);
}
