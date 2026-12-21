//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:beautica_api/src/model/reauth_token_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'link_identity_request.g.dart';

/// LinkIdentityRequest
///
/// Properties:
/// * [idToken]
/// * [currentPassword]
/// * [reauthToken]
@BuiltValue()
abstract class LinkIdentityRequest
    implements Built<LinkIdentityRequest, LinkIdentityRequestBuilder> {
  @BuiltValueField(wireName: r'idToken')
  String get idToken;

  @BuiltValueField(wireName: r'currentPassword')
  String? get currentPassword;

  @BuiltValueField(wireName: r'reauthToken')
  ReauthTokenDto? get reauthToken;

  LinkIdentityRequest._();

  factory LinkIdentityRequest([void updates(LinkIdentityRequestBuilder b)]) =
      _$LinkIdentityRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(LinkIdentityRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<LinkIdentityRequest> get serializer =>
      _$LinkIdentityRequestSerializer();
}

class _$LinkIdentityRequestSerializer
    implements PrimitiveSerializer<LinkIdentityRequest> {
  @override
  final Iterable<Type> types = const [
    LinkIdentityRequest,
    _$LinkIdentityRequest
  ];

  @override
  final String wireName = r'LinkIdentityRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    LinkIdentityRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'idToken';
    yield serializers.serialize(
      object.idToken,
      specifiedType: const FullType(String),
    );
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
    LinkIdentityRequest object, {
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
    required LinkIdentityRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'idToken':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.idToken = valueDes;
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
  LinkIdentityRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = LinkIdentityRequestBuilder();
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
