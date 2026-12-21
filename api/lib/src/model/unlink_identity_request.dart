//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:beautica_api/src/model/reauth_token_dto.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'unlink_identity_request.g.dart';

/// UnlinkIdentityRequest
///
/// Properties:
/// * [currentPassword]
/// * [reauthToken]
@BuiltValue()
abstract class UnlinkIdentityRequest
    implements Built<UnlinkIdentityRequest, UnlinkIdentityRequestBuilder> {
  @BuiltValueField(wireName: r'currentPassword')
  String? get currentPassword;

  @BuiltValueField(wireName: r'reauthToken')
  ReauthTokenDto? get reauthToken;

  UnlinkIdentityRequest._();

  factory UnlinkIdentityRequest(
      [void updates(UnlinkIdentityRequestBuilder b)]) = _$UnlinkIdentityRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(UnlinkIdentityRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<UnlinkIdentityRequest> get serializer =>
      _$UnlinkIdentityRequestSerializer();
}

class _$UnlinkIdentityRequestSerializer
    implements PrimitiveSerializer<UnlinkIdentityRequest> {
  @override
  final Iterable<Type> types = const [
    UnlinkIdentityRequest,
    _$UnlinkIdentityRequest
  ];

  @override
  final String wireName = r'UnlinkIdentityRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    UnlinkIdentityRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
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
    UnlinkIdentityRequest object, {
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
    required UnlinkIdentityRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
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
  UnlinkIdentityRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = UnlinkIdentityRequestBuilder();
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
