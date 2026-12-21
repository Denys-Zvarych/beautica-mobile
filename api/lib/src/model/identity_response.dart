//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'identity_response.g.dart';

/// IdentityResponse
///
/// Properties:
/// * [provider]
/// * [email] - Masked provider email; null when the provider sent none.
/// * [linkedAt]
@BuiltValue()
abstract class IdentityResponse
    implements Built<IdentityResponse, IdentityResponseBuilder> {
  @BuiltValueField(wireName: r'provider')
  IdentityResponseProviderEnum get provider;
  // enum providerEnum {  GOOGLE,  APPLE,  };

  /// Masked provider email; null when the provider sent none.
  @BuiltValueField(wireName: r'email')
  String? get email;

  @BuiltValueField(wireName: r'linkedAt')
  DateTime get linkedAt;

  IdentityResponse._();

  factory IdentityResponse([void updates(IdentityResponseBuilder b)]) =
      _$IdentityResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(IdentityResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<IdentityResponse> get serializer =>
      _$IdentityResponseSerializer();
}

class _$IdentityResponseSerializer
    implements PrimitiveSerializer<IdentityResponse> {
  @override
  final Iterable<Type> types = const [IdentityResponse, _$IdentityResponse];

  @override
  final String wireName = r'IdentityResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    IdentityResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'provider';
    yield serializers.serialize(
      object.provider,
      specifiedType: const FullType(IdentityResponseProviderEnum),
    );
    if (object.email != null) {
      yield r'email';
      yield serializers.serialize(
        object.email,
        specifiedType: const FullType.nullable(String),
      );
    }
    yield r'linkedAt';
    yield serializers.serialize(
      object.linkedAt,
      specifiedType: const FullType(DateTime),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    IdentityResponse object, {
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
    required IdentityResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'provider':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(IdentityResponseProviderEnum),
          ) as IdentityResponseProviderEnum;
          result.provider = valueDes;
          break;
        case r'email':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.email = valueDes;
          break;
        case r'linkedAt':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(DateTime),
          ) as DateTime;
          result.linkedAt = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  IdentityResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = IdentityResponseBuilder();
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

class IdentityResponseProviderEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'GOOGLE')
  static const IdentityResponseProviderEnum GOOGLE =
      _$identityResponseProviderEnum_GOOGLE;
  @BuiltValueEnumConst(wireName: r'APPLE')
  static const IdentityResponseProviderEnum APPLE =
      _$identityResponseProviderEnum_APPLE;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const IdentityResponseProviderEnum unknownDefaultOpenApi =
      _$identityResponseProviderEnum_unknownDefaultOpenApi;

  static Serializer<IdentityResponseProviderEnum> get serializer =>
      _$identityResponseProviderEnumSerializer;

  const IdentityResponseProviderEnum._(String name) : super(name);

  static BuiltSet<IdentityResponseProviderEnum> get values =>
      _$identityResponseProviderEnumValues;
  static IdentityResponseProviderEnum valueOf(String name) =>
      _$identityResponseProviderEnumValueOf(name);
}
