//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'apple_sign_in_request.g.dart';

/// AppleSignInRequest
///
/// Properties:
/// * [identityToken]
/// * [authorizationCode]
/// * [rawNonce]
/// * [givenName]
/// * [familyName]
@BuiltValue()
abstract class AppleSignInRequest
    implements Built<AppleSignInRequest, AppleSignInRequestBuilder> {
  @BuiltValueField(wireName: r'identityToken')
  String get identityToken;

  @BuiltValueField(wireName: r'authorizationCode')
  String? get authorizationCode;

  @BuiltValueField(wireName: r'rawNonce')
  String? get rawNonce;

  @BuiltValueField(wireName: r'givenName')
  String? get givenName;

  @BuiltValueField(wireName: r'familyName')
  String? get familyName;

  AppleSignInRequest._();

  factory AppleSignInRequest([void updates(AppleSignInRequestBuilder b)]) =
      _$AppleSignInRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(AppleSignInRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<AppleSignInRequest> get serializer =>
      _$AppleSignInRequestSerializer();
}

class _$AppleSignInRequestSerializer
    implements PrimitiveSerializer<AppleSignInRequest> {
  @override
  final Iterable<Type> types = const [AppleSignInRequest, _$AppleSignInRequest];

  @override
  final String wireName = r'AppleSignInRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    AppleSignInRequest object, {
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
    if (object.givenName != null) {
      yield r'givenName';
      yield serializers.serialize(
        object.givenName,
        specifiedType: const FullType(String),
      );
    }
    if (object.familyName != null) {
      yield r'familyName';
      yield serializers.serialize(
        object.familyName,
        specifiedType: const FullType(String),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    AppleSignInRequest object, {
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
    required AppleSignInRequestBuilder result,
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
        case r'givenName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.givenName = valueDes;
          break;
        case r'familyName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.familyName = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  AppleSignInRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = AppleSignInRequestBuilder();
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
