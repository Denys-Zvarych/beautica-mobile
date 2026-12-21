//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'apple_notification_request.g.dart';

/// AppleNotificationRequest
///
/// Properties:
/// * [payload]
@BuiltValue()
abstract class AppleNotificationRequest
    implements
        Built<AppleNotificationRequest, AppleNotificationRequestBuilder> {
  @BuiltValueField(wireName: r'payload')
  String get payload;

  AppleNotificationRequest._();

  factory AppleNotificationRequest(
          [void updates(AppleNotificationRequestBuilder b)]) =
      _$AppleNotificationRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(AppleNotificationRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<AppleNotificationRequest> get serializer =>
      _$AppleNotificationRequestSerializer();
}

class _$AppleNotificationRequestSerializer
    implements PrimitiveSerializer<AppleNotificationRequest> {
  @override
  final Iterable<Type> types = const [
    AppleNotificationRequest,
    _$AppleNotificationRequest
  ];

  @override
  final String wireName = r'AppleNotificationRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    AppleNotificationRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'payload';
    yield serializers.serialize(
      object.payload,
      specifiedType: const FullType(String),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    AppleNotificationRequest object, {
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
    required AppleNotificationRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'payload':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.payload = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  AppleNotificationRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = AppleNotificationRequestBuilder();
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
