//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'apple_nonce_response.g.dart';

/// AppleNonceResponse
///
/// Properties:
/// * [nonce]
/// * [expiresAt]
@BuiltValue()
abstract class AppleNonceResponse
    implements Built<AppleNonceResponse, AppleNonceResponseBuilder> {
  @BuiltValueField(wireName: r'nonce')
  String? get nonce;

  @BuiltValueField(wireName: r'expiresAt')
  DateTime? get expiresAt;

  AppleNonceResponse._();

  factory AppleNonceResponse([void updates(AppleNonceResponseBuilder b)]) =
      _$AppleNonceResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(AppleNonceResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<AppleNonceResponse> get serializer =>
      _$AppleNonceResponseSerializer();
}

class _$AppleNonceResponseSerializer
    implements PrimitiveSerializer<AppleNonceResponse> {
  @override
  final Iterable<Type> types = const [AppleNonceResponse, _$AppleNonceResponse];

  @override
  final String wireName = r'AppleNonceResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    AppleNonceResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.nonce != null) {
      yield r'nonce';
      yield serializers.serialize(
        object.nonce,
        specifiedType: const FullType(String),
      );
    }
    if (object.expiresAt != null) {
      yield r'expiresAt';
      yield serializers.serialize(
        object.expiresAt,
        specifiedType: const FullType(DateTime),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    AppleNonceResponse object, {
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
    required AppleNonceResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'nonce':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.nonce = valueDes;
          break;
        case r'expiresAt':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(DateTime),
          ) as DateTime;
          result.expiresAt = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  AppleNonceResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = AppleNonceResponseBuilder();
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
