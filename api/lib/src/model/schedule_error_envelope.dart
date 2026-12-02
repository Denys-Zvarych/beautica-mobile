//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:beautica_api/src/model/schedule_error_response.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'schedule_error_envelope.g.dart';

/// 400 body when a weekly-template write is rejected. Branch on `data.code`, never on `message`.
///
/// Properties:
/// * [success] - Always false on this response.
/// * [data] - The stable rejection reason.
/// * [message] - Generic copy. Not branchable.
@BuiltValue()
abstract class ScheduleErrorEnvelope
    implements Built<ScheduleErrorEnvelope, ScheduleErrorEnvelopeBuilder> {
  /// Always false on this response.
  @BuiltValueField(wireName: r'success')
  bool? get success;

  /// The stable rejection reason.
  @BuiltValueField(wireName: r'data')
  ScheduleErrorResponse? get data;

  /// Generic copy. Not branchable.
  @BuiltValueField(wireName: r'message')
  String? get message;

  ScheduleErrorEnvelope._();

  factory ScheduleErrorEnvelope(
      [void updates(ScheduleErrorEnvelopeBuilder b)]) = _$ScheduleErrorEnvelope;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ScheduleErrorEnvelopeBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ScheduleErrorEnvelope> get serializer =>
      _$ScheduleErrorEnvelopeSerializer();
}

class _$ScheduleErrorEnvelopeSerializer
    implements PrimitiveSerializer<ScheduleErrorEnvelope> {
  @override
  final Iterable<Type> types = const [
    ScheduleErrorEnvelope,
    _$ScheduleErrorEnvelope
  ];

  @override
  final String wireName = r'ScheduleErrorEnvelope';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ScheduleErrorEnvelope object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.success != null) {
      yield r'success';
      yield serializers.serialize(
        object.success,
        specifiedType: const FullType(bool),
      );
    }
    if (object.data != null) {
      yield r'data';
      yield serializers.serialize(
        object.data,
        specifiedType: const FullType(ScheduleErrorResponse),
      );
    }
    if (object.message != null) {
      yield r'message';
      yield serializers.serialize(
        object.message,
        specifiedType: const FullType(String),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ScheduleErrorEnvelope object, {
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
    required ScheduleErrorEnvelopeBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'success':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.success = valueDes;
          break;
        case r'data':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ScheduleErrorResponse),
          ) as ScheduleErrorResponse;
          result.data.replace(valueDes);
          break;
        case r'message':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.message = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ScheduleErrorEnvelope deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ScheduleErrorEnvelopeBuilder();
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
