//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/auth_response.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'social_sign_in_response.g.dart';

/// SocialSignInResponse
///
/// Properties:
/// * [outcome]
/// * [auth]
/// * [socialTicket]
/// * [suggestedName]
/// * [maskedEmail]
@BuiltValue()
abstract class SocialSignInResponse
    implements Built<SocialSignInResponse, SocialSignInResponseBuilder> {
  @BuiltValueField(wireName: r'outcome')
  SocialSignInResponseOutcomeEnum? get outcome;
  // enum outcomeEnum {  SIGNED_IN,  SIGNUP_REQUIRED,  ACCOUNT_EXISTS,  };

  @BuiltValueField(wireName: r'auth')
  AuthResponse? get auth;

  @BuiltValueField(wireName: r'socialTicket')
  String? get socialTicket;

  @BuiltValueField(wireName: r'suggestedName')
  String? get suggestedName;

  @BuiltValueField(wireName: r'maskedEmail')
  String? get maskedEmail;

  SocialSignInResponse._();

  factory SocialSignInResponse([void updates(SocialSignInResponseBuilder b)]) =
      _$SocialSignInResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(SocialSignInResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<SocialSignInResponse> get serializer =>
      _$SocialSignInResponseSerializer();
}

class _$SocialSignInResponseSerializer
    implements PrimitiveSerializer<SocialSignInResponse> {
  @override
  final Iterable<Type> types = const [
    SocialSignInResponse,
    _$SocialSignInResponse
  ];

  @override
  final String wireName = r'SocialSignInResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    SocialSignInResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.outcome != null) {
      yield r'outcome';
      yield serializers.serialize(
        object.outcome,
        specifiedType: const FullType(SocialSignInResponseOutcomeEnum),
      );
    }
    if (object.auth != null) {
      yield r'auth';
      yield serializers.serialize(
        object.auth,
        specifiedType: const FullType(AuthResponse),
      );
    }
    if (object.socialTicket != null) {
      yield r'socialTicket';
      yield serializers.serialize(
        object.socialTicket,
        specifiedType: const FullType(String),
      );
    }
    if (object.suggestedName != null) {
      yield r'suggestedName';
      yield serializers.serialize(
        object.suggestedName,
        specifiedType: const FullType(String),
      );
    }
    if (object.maskedEmail != null) {
      yield r'maskedEmail';
      yield serializers.serialize(
        object.maskedEmail,
        specifiedType: const FullType(String),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    SocialSignInResponse object, {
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
    required SocialSignInResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'outcome':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(SocialSignInResponseOutcomeEnum),
          ) as SocialSignInResponseOutcomeEnum;
          result.outcome = valueDes;
          break;
        case r'auth':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(AuthResponse),
          ) as AuthResponse;
          result.auth.replace(valueDes);
          break;
        case r'socialTicket':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.socialTicket = valueDes;
          break;
        case r'suggestedName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.suggestedName = valueDes;
          break;
        case r'maskedEmail':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.maskedEmail = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  SocialSignInResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = SocialSignInResponseBuilder();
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

class SocialSignInResponseOutcomeEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'SIGNED_IN')
  static const SocialSignInResponseOutcomeEnum SIGNED_IN =
      _$socialSignInResponseOutcomeEnum_SIGNED_IN;
  @BuiltValueEnumConst(wireName: r'SIGNUP_REQUIRED')
  static const SocialSignInResponseOutcomeEnum SIGNUP_REQUIRED =
      _$socialSignInResponseOutcomeEnum_SIGNUP_REQUIRED;
  @BuiltValueEnumConst(wireName: r'ACCOUNT_EXISTS')
  static const SocialSignInResponseOutcomeEnum ACCOUNT_EXISTS =
      _$socialSignInResponseOutcomeEnum_ACCOUNT_EXISTS;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const SocialSignInResponseOutcomeEnum unknownDefaultOpenApi =
      _$socialSignInResponseOutcomeEnum_unknownDefaultOpenApi;

  static Serializer<SocialSignInResponseOutcomeEnum> get serializer =>
      _$socialSignInResponseOutcomeEnumSerializer;

  const SocialSignInResponseOutcomeEnum._(String name) : super(name);

  static BuiltSet<SocialSignInResponseOutcomeEnum> get values =>
      _$socialSignInResponseOutcomeEnumValues;
  static SocialSignInResponseOutcomeEnum valueOf(String name) =>
      _$socialSignInResponseOutcomeEnumValueOf(name);
}
