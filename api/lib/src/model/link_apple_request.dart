//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:beautica_api/src/model/reauth_token_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'link_apple_request.g.dart';

/// LinkAppleRequest
///
/// Properties:
/// * [identityToken]
/// * [authorizationCode]
/// * [rawNonce]
/// * [currentPassword]
/// * [reauthToken]
@BuiltValue()
abstract class LinkAppleRequest
    implements Built<LinkAppleRequest, LinkAppleRequestBuilder> {
  @BuiltValueField(wireName: r'identityToken')
  String get identityToken;

  @BuiltValueField(wireName: r'authorizationCode')
  String? get authorizationCode;

  @BuiltValueField(wireName: r'rawNonce')
  String? get rawNonce;

  @BuiltValueField(wireName: r'currentPassword')
  String? get currentPassword;

  @BuiltValueField(wireName: r'reauthToken')
  ReauthTokenDto? get reauthToken;

  LinkAppleRequest._();

  factory LinkAppleRequest([void updates(LinkAppleRequestBuilder b)]) =
      _$LinkAppleRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(LinkAppleRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<LinkAppleRequest> get serializer =>
      _$LinkAppleRequestSerializer();
}

class _$LinkAppleRequestSerializer
    implements PrimitiveSerializer<LinkAppleRequest> {
  @override
  final Iterable<Type> types = const [LinkAppleRequest, _$LinkAppleRequest];

  @override
  final String wireName = r'LinkAppleRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    LinkAppleRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'identityToken';
    yield serializers.serialize(
      object.identityToken,
      specifiedType: const FullType(String),
    );
    if (object.authorizationCode != null) {
      yield r'authorizationCode';
      yield serializers.serialize(
        object.authorizationCode,
        specifiedType: const FullType(String),
      );
    }
    if (object.rawNonce != null) {
      yield r'rawNonce';
      yield serializers.serialize(
        object.rawNonce,
        specifiedType: const FullType(String),
      );
    }
    if (object.currentPassword != null) {
      yield r'currentPassword';
      yield serializers.serialize(
        object.currentPassword,
        specifiedType: const FullType(String),
      );
    }
    if (object.reauthToken != null) {
      yield r'reauthToken';
      yield serializers.serialize(
        object.reauthToken,
        specifiedType: const FullType(ReauthTokenDto),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    LinkAppleRequest object, {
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
    required LinkAppleRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'identityToken':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.identityToken = valueDes;
          break;
        case r'authorizationCode':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.authorizationCode = valueDes;
          break;
        case r'rawNonce':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.rawNonce = valueDes;
          break;
        case r'currentPassword':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.currentPassword = valueDes;
          break;
        case r'reauthToken':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ReauthTokenDto),
          ) as ReauthTokenDto;
          result.reauthToken.replace(valueDes);
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  LinkAppleRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = LinkAppleRequestBuilder();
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
