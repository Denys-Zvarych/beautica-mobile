//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'social_register_request.g.dart';

/// SocialRegisterRequest
///
/// Properties:
/// * [socialTicket]
/// * [registrationTicket]
/// * [role]
/// * [firstName]
/// * [lastName]
/// * [businessName]
/// * [termsAccepted]
/// * [termsVersion]
/// * [privacyPolicyVersion]
@BuiltValue()
abstract class SocialRegisterRequest
    implements Built<SocialRegisterRequest, SocialRegisterRequestBuilder> {
  @BuiltValueField(wireName: r'socialTicket')
  String get socialTicket;

  @BuiltValueField(wireName: r'registrationTicket')
  String get registrationTicket;

  @BuiltValueField(wireName: r'role')
  SocialRegisterRequestRoleEnum get role;
  // enum roleEnum {  CLIENT,  SALON_OWNER,  INDEPENDENT_MASTER,  };

  @BuiltValueField(wireName: r'firstName')
  String get firstName;

  @BuiltValueField(wireName: r'lastName')
  String? get lastName;

  @BuiltValueField(wireName: r'businessName')
  String? get businessName;

  @BuiltValueField(wireName: r'termsAccepted')
  bool? get termsAccepted;

  @BuiltValueField(wireName: r'termsVersion')
  String? get termsVersion;

  @BuiltValueField(wireName: r'privacyPolicyVersion')
  String? get privacyPolicyVersion;

  SocialRegisterRequest._();

  factory SocialRegisterRequest(
      [void updates(SocialRegisterRequestBuilder b)]) = _$SocialRegisterRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(SocialRegisterRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<SocialRegisterRequest> get serializer =>
      _$SocialRegisterRequestSerializer();
}

class _$SocialRegisterRequestSerializer
    implements PrimitiveSerializer<SocialRegisterRequest> {
  @override
  final Iterable<Type> types = const [
    SocialRegisterRequest,
    _$SocialRegisterRequest
  ];

  @override
  final String wireName = r'SocialRegisterRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    SocialRegisterRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'socialTicket';
    yield serializers.serialize(
      object.socialTicket,
      specifiedType: const FullType(String),
    );
    yield r'registrationTicket';
    yield serializers.serialize(
      object.registrationTicket,
      specifiedType: const FullType(String),
    );
    yield r'role';
    yield serializers.serialize(
      object.role,
      specifiedType: const FullType(SocialRegisterRequestRoleEnum),
    );
    yield r'firstName';
    yield serializers.serialize(
      object.firstName,
      specifiedType: const FullType(String),
    );
    if (object.lastName != null) {
      yield r'lastName';
      yield serializers.serialize(
        object.lastName,
        specifiedType: const FullType(String),
      );
    }
    if (object.businessName != null) {
      yield r'businessName';
      yield serializers.serialize(
        object.businessName,
        specifiedType: const FullType(String),
      );
    }
    if (object.termsAccepted != null) {
      yield r'termsAccepted';
      yield serializers.serialize(
        object.termsAccepted,
        specifiedType: const FullType(bool),
      );
    }
    if (object.termsVersion != null) {
      yield r'termsVersion';
      yield serializers.serialize(
        object.termsVersion,
        specifiedType: const FullType(String),
      );
    }
    if (object.privacyPolicyVersion != null) {
      yield r'privacyPolicyVersion';
      yield serializers.serialize(
        object.privacyPolicyVersion,
        specifiedType: const FullType(String),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    SocialRegisterRequest object, {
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
    required SocialRegisterRequestBuilder result,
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
        case r'registrationTicket':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.registrationTicket = valueDes;
          break;
        case r'role':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(SocialRegisterRequestRoleEnum),
          ) as SocialRegisterRequestRoleEnum;
          result.role = valueDes;
          break;
        case r'firstName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.firstName = valueDes;
          break;
        case r'lastName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.lastName = valueDes;
          break;
        case r'businessName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.businessName = valueDes;
          break;
        case r'termsAccepted':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.termsAccepted = valueDes;
          break;
        case r'termsVersion':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.termsVersion = valueDes;
          break;
        case r'privacyPolicyVersion':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.privacyPolicyVersion = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  SocialRegisterRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = SocialRegisterRequestBuilder();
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

class SocialRegisterRequestRoleEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'CLIENT')
  static const SocialRegisterRequestRoleEnum CLIENT =
      _$socialRegisterRequestRoleEnum_CLIENT;
  @BuiltValueEnumConst(wireName: r'SALON_OWNER')
  static const SocialRegisterRequestRoleEnum SALON_OWNER =
      _$socialRegisterRequestRoleEnum_SALON_OWNER;
  @BuiltValueEnumConst(wireName: r'INDEPENDENT_MASTER')
  static const SocialRegisterRequestRoleEnum INDEPENDENT_MASTER =
      _$socialRegisterRequestRoleEnum_INDEPENDENT_MASTER;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const SocialRegisterRequestRoleEnum unknownDefaultOpenApi =
      _$socialRegisterRequestRoleEnum_unknownDefaultOpenApi;

  static Serializer<SocialRegisterRequestRoleEnum> get serializer =>
      _$socialRegisterRequestRoleEnumSerializer;

  const SocialRegisterRequestRoleEnum._(String name) : super(name);

  static BuiltSet<SocialRegisterRequestRoleEnum> get values =>
      _$socialRegisterRequestRoleEnumValues;
  static SocialRegisterRequestRoleEnum valueOf(String name) =>
      _$socialRegisterRequestRoleEnumValueOf(name);
}
