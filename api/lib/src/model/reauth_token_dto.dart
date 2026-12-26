//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'reauth_token_dto.g.dart';

/// ReauthTokenDto
///
/// Properties:
/// * [provider]
/// * [token]
@BuiltValue()
abstract class ReauthTokenDto
    implements Built<ReauthTokenDto, ReauthTokenDtoBuilder> {
  @BuiltValueField(wireName: r'provider')
  ReauthTokenDtoProviderEnum get provider;
  // enum providerEnum {  GOOGLE,  APPLE,  };

  @BuiltValueField(wireName: r'token')
  String get token;

  ReauthTokenDto._();

  factory ReauthTokenDto([void updates(ReauthTokenDtoBuilder b)]) =
      _$ReauthTokenDto;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ReauthTokenDtoBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ReauthTokenDto> get serializer =>
      _$ReauthTokenDtoSerializer();
}

class _$ReauthTokenDtoSerializer
    implements PrimitiveSerializer<ReauthTokenDto> {
  @override
  final Iterable<Type> types = const [ReauthTokenDto, _$ReauthTokenDto];

  @override
  final String wireName = r'ReauthTokenDto';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ReauthTokenDto object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'provider';
    yield serializers.serialize(
      object.provider,
      specifiedType: const FullType(ReauthTokenDtoProviderEnum),
    );
    yield r'token';
    yield serializers.serialize(
      object.token,
      specifiedType: const FullType(String),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    ReauthTokenDto object, {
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
    required ReauthTokenDtoBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'provider':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ReauthTokenDtoProviderEnum),
          ) as ReauthTokenDtoProviderEnum;
          result.provider = valueDes;
          break;
        case r'token':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.token = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ReauthTokenDto deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ReauthTokenDtoBuilder();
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

class ReauthTokenDtoProviderEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'GOOGLE')
  static const ReauthTokenDtoProviderEnum GOOGLE =
      _$reauthTokenDtoProviderEnum_GOOGLE;
  @BuiltValueEnumConst(wireName: r'APPLE')
  static const ReauthTokenDtoProviderEnum APPLE =
      _$reauthTokenDtoProviderEnum_APPLE;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ReauthTokenDtoProviderEnum unknownDefaultOpenApi =
      _$reauthTokenDtoProviderEnum_unknownDefaultOpenApi;

  static Serializer<ReauthTokenDtoProviderEnum> get serializer =>
      _$reauthTokenDtoProviderEnumSerializer;

  const ReauthTokenDtoProviderEnum._(String name) : super(name);

  static BuiltSet<ReauthTokenDtoProviderEnum> get values =>
      _$reauthTokenDtoProviderEnumValues;
  static ReauthTokenDtoProviderEnum valueOf(String name) =>
      _$reauthTokenDtoProviderEnumValueOf(name);
}
