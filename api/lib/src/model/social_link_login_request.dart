//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'social_link_login_request.g.dart';

/// SocialLinkLoginRequest
///
/// Properties:
/// * [socialTicket]
/// * [identifier]
/// * [password]
@BuiltValue()
abstract class SocialLinkLoginRequest
    implements Built<SocialLinkLoginRequest, SocialLinkLoginRequestBuilder> {
  @BuiltValueField(wireName: r'socialTicket')
  String get socialTicket;

  @BuiltValueField(wireName: r'identifier')
  String get identifier;

  @BuiltValueField(wireName: r'password')
  String get password;

  SocialLinkLoginRequest._();

  factory SocialLinkLoginRequest(
          [void updates(SocialLinkLoginRequestBuilder b)]) =
      _$SocialLinkLoginRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(SocialLinkLoginRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<SocialLinkLoginRequest> get serializer =>
      _$SocialLinkLoginRequestSerializer();
}

class _$SocialLinkLoginRequestSerializer
    implements PrimitiveSerializer<SocialLinkLoginRequest> {
  @override
  final Iterable<Type> types = const [
    SocialLinkLoginRequest,
    _$SocialLinkLoginRequest
  ];

  @override
  final String wireName = r'SocialLinkLoginRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    SocialLinkLoginRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'socialTicket';
    yield serializers.serialize(
      object.socialTicket,
      specifiedType: const FullType(String),
    );
    yield r'identifier';
    yield serializers.serialize(
      object.identifier,
      specifiedType: const FullType(String),
    );
    yield r'password';
    yield serializers.serialize(
      object.password,
      specifiedType: const FullType(String),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    SocialLinkLoginRequest object, {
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
    required SocialLinkLoginRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'socialTicket':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.socialTicket = valueDes;
          break;
        case r'identifier':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.identifier = valueDes;
          break;
        case r'password':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.password = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  SocialLinkLoginRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = SocialLinkLoginRequestBuilder();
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
