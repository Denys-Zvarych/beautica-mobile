//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/date.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'user_profile_response.g.dart';

/// UserProfileResponse
///
/// Properties:
/// * [id]
/// * [email]
/// * [role]
/// * [firstName]
/// * [lastName]
/// * [phoneNumber]
/// * [cityId]
/// * [districtId]
/// * [oblastId]
/// * [cityName]
/// * [oblastName]
/// * [districtName]
/// * [street]
/// * [buildingNo]
/// * [locationNote]
/// * [bio]
/// * [instagram]
/// * [professionalTitle]
/// * [isActive]
/// * [emailVerified]
/// * [salonId]
/// * [hasMasterProfile]
/// * [citySettlementType] - Kind of the saved settlement (cityId); null when no cityId is set.
/// * [cityHromadaNameUk] - Bare hromada adjective of the saved settlement, populated only when its name is ambiguous within its oblast; null otherwise.
/// * [avatarUrl] - The caller's own avatar URL (https); null when no avatar is set. Written only via /api/v1/media/avatar.
/// * [phoneVerified] - True once the phone was confirmed by an SMS code.
/// * [phoneRequiredBy] - ISO date by which the phone must be confirmed by SMS: today for any account without a verified phone, null once verified.
/// * [hasPassword] - True when the account has a password; false for a social-only account (no password login until one is created).
/// * [emailManagedBy] - Provider that manages the notifications email; null when the user manages it.
@BuiltValue()
abstract class UserProfileResponse
    implements Built<UserProfileResponse, UserProfileResponseBuilder> {
  @BuiltValueField(wireName: r'id')
  String? get id;

  @BuiltValueField(wireName: r'email')
  String? get email;

  @BuiltValueField(wireName: r'role')
  String? get role;

  @BuiltValueField(wireName: r'firstName')
  String? get firstName;

  @BuiltValueField(wireName: r'lastName')
  String? get lastName;

  @BuiltValueField(wireName: r'phoneNumber')
  String? get phoneNumber;

  @BuiltValueField(wireName: r'cityId')
  String? get cityId;

  @BuiltValueField(wireName: r'districtId')
  String? get districtId;

  @BuiltValueField(wireName: r'oblastId')
  String? get oblastId;

  @BuiltValueField(wireName: r'cityName')
  String? get cityName;

  @BuiltValueField(wireName: r'oblastName')
  String? get oblastName;

  @BuiltValueField(wireName: r'districtName')
  String? get districtName;

  @BuiltValueField(wireName: r'street')
  String? get street;

  @BuiltValueField(wireName: r'buildingNo')
  String? get buildingNo;

  @BuiltValueField(wireName: r'locationNote')
  String? get locationNote;

  @BuiltValueField(wireName: r'bio')
  String? get bio;

  @BuiltValueField(wireName: r'instagram')
  String? get instagram;

  @BuiltValueField(wireName: r'professionalTitle')
  String? get professionalTitle;

  @BuiltValueField(wireName: r'isActive')
  bool? get isActive;

  @BuiltValueField(wireName: r'emailVerified')
  bool? get emailVerified;

  @BuiltValueField(wireName: r'salonId')
  String? get salonId;

  @BuiltValueField(wireName: r'hasMasterProfile')
  bool? get hasMasterProfile;

  /// Kind of the saved settlement (cityId); null when no cityId is set.
  @BuiltValueField(wireName: r'citySettlementType')
  UserProfileResponseCitySettlementTypeEnum? get citySettlementType;
  // enum citySettlementTypeEnum {  CITY,  TOWN,  VILLAGE,  SETTLEMENT,  };

  /// Bare hromada adjective of the saved settlement, populated only when its name is ambiguous within its oblast; null otherwise.
  @BuiltValueField(wireName: r'cityHromadaNameUk')
  String? get cityHromadaNameUk;

  /// The caller's own avatar URL (https); null when no avatar is set. Written only via /api/v1/media/avatar.
  @BuiltValueField(wireName: r'avatarUrl')
  String? get avatarUrl;

  /// True once the phone was confirmed by an SMS code.
  @BuiltValueField(wireName: r'phoneVerified')
  bool? get phoneVerified;

  /// ISO date by which the phone must be confirmed by SMS: today for any account without a verified phone, null once verified.
  @BuiltValueField(wireName: r'phoneRequiredBy')
  Date? get phoneRequiredBy;

  /// True when the account has a password; false for a social-only account (no password login until one is created).
  @BuiltValueField(wireName: r'hasPassword')
  bool get hasPassword;

  /// Provider that manages the notifications email; null when the user manages it.
  @BuiltValueField(wireName: r'emailManagedBy')
  UserProfileResponseEmailManagedByEnum? get emailManagedBy;
  // enum emailManagedByEnum {  GOOGLE,  APPLE,  };

  UserProfileResponse._();

  factory UserProfileResponse([void updates(UserProfileResponseBuilder b)]) =
      _$UserProfileResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(UserProfileResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<UserProfileResponse> get serializer =>
      _$UserProfileResponseSerializer();
}

class _$UserProfileResponseSerializer
    implements PrimitiveSerializer<UserProfileResponse> {
  @override
  final Iterable<Type> types = const [
    UserProfileResponse,
    _$UserProfileResponse
  ];

  @override
  final String wireName = r'UserProfileResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    UserProfileResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.id != null) {
      yield r'id';
      yield serializers.serialize(
        object.id,
        specifiedType: const FullType(String),
      );
    }
    if (object.email != null) {
      yield r'email';
      yield serializers.serialize(
        object.email,
        specifiedType: const FullType(String),
      );
    }
    if (object.role != null) {
      yield r'role';
      yield serializers.serialize(
        object.role,
        specifiedType: const FullType(String),
      );
    }
    if (object.firstName != null) {
      yield r'firstName';
      yield serializers.serialize(
        object.firstName,
        specifiedType: const FullType(String),
      );
    }
    if (object.lastName != null) {
      yield r'lastName';
      yield serializers.serialize(
        object.lastName,
        specifiedType: const FullType(String),
      );
    }
    if (object.phoneNumber != null) {
      yield r'phoneNumber';
      yield serializers.serialize(
        object.phoneNumber,
        specifiedType: const FullType(String),
      );
    }
    if (object.cityId != null) {
      yield r'cityId';
      yield serializers.serialize(
        object.cityId,
        specifiedType: const FullType(String),
      );
    }
    if (object.districtId != null) {
      yield r'districtId';
      yield serializers.serialize(
        object.districtId,
        specifiedType: const FullType(String),
      );
    }
    if (object.oblastId != null) {
      yield r'oblastId';
      yield serializers.serialize(
        object.oblastId,
        specifiedType: const FullType(String),
      );
    }
    if (object.cityName != null) {
      yield r'cityName';
      yield serializers.serialize(
        object.cityName,
        specifiedType: const FullType(String),
      );
    }
    if (object.oblastName != null) {
      yield r'oblastName';
      yield serializers.serialize(
        object.oblastName,
        specifiedType: const FullType(String),
      );
    }
    if (object.districtName != null) {
      yield r'districtName';
      yield serializers.serialize(
        object.districtName,
        specifiedType: const FullType(String),
      );
    }
    if (object.street != null) {
      yield r'street';
      yield serializers.serialize(
        object.street,
        specifiedType: const FullType(String),
      );
    }
    if (object.buildingNo != null) {
      yield r'buildingNo';
      yield serializers.serialize(
        object.buildingNo,
        specifiedType: const FullType(String),
      );
    }
    if (object.locationNote != null) {
      yield r'locationNote';
      yield serializers.serialize(
        object.locationNote,
        specifiedType: const FullType(String),
      );
    }
    if (object.bio != null) {
      yield r'bio';
      yield serializers.serialize(
        object.bio,
        specifiedType: const FullType(String),
      );
    }
    if (object.instagram != null) {
      yield r'instagram';
      yield serializers.serialize(
        object.instagram,
        specifiedType: const FullType(String),
      );
    }
    if (object.professionalTitle != null) {
      yield r'professionalTitle';
      yield serializers.serialize(
        object.professionalTitle,
        specifiedType: const FullType(String),
      );
    }
    if (object.isActive != null) {
      yield r'isActive';
      yield serializers.serialize(
        object.isActive,
        specifiedType: const FullType(bool),
      );
    }
    if (object.emailVerified != null) {
      yield r'emailVerified';
      yield serializers.serialize(
        object.emailVerified,
        specifiedType: const FullType(bool),
      );
    }
    if (object.salonId != null) {
      yield r'salonId';
      yield serializers.serialize(
        object.salonId,
        specifiedType: const FullType(String),
      );
    }
    if (object.hasMasterProfile != null) {
      yield r'hasMasterProfile';
      yield serializers.serialize(
        object.hasMasterProfile,
        specifiedType: const FullType(bool),
      );
    }
    if (object.citySettlementType != null) {
      yield r'citySettlementType';
      yield serializers.serialize(
        object.citySettlementType,
        specifiedType:
            const FullType.nullable(UserProfileResponseCitySettlementTypeEnum),
      );
    }
    if (object.cityHromadaNameUk != null) {
      yield r'cityHromadaNameUk';
      yield serializers.serialize(
        object.cityHromadaNameUk,
        specifiedType: const FullType.nullable(String),
      );
    }
    if (object.avatarUrl != null) {
      yield r'avatarUrl';
      yield serializers.serialize(
        object.avatarUrl,
        specifiedType: const FullType.nullable(String),
      );
    }
    if (object.phoneVerified != null) {
      yield r'phoneVerified';
      yield serializers.serialize(
        object.phoneVerified,
        specifiedType: const FullType(bool),
      );
    }
    if (object.phoneRequiredBy != null) {
      yield r'phoneRequiredBy';
      yield serializers.serialize(
        object.phoneRequiredBy,
        specifiedType: const FullType.nullable(Date),
      );
    }
    yield r'hasPassword';
    yield serializers.serialize(
      object.hasPassword,
      specifiedType: const FullType(bool),
    );
    if (object.emailManagedBy != null) {
      yield r'emailManagedBy';
      yield serializers.serialize(
        object.emailManagedBy,
        specifiedType:
            const FullType.nullable(UserProfileResponseEmailManagedByEnum),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    UserProfileResponse object, {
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
    required UserProfileResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'id':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.id = valueDes;
          break;
        case r'email':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.email = valueDes;
          break;
        case r'role':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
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
        case r'phoneNumber':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.phoneNumber = valueDes;
          break;
        case r'cityId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.cityId = valueDes;
          break;
        case r'districtId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.districtId = valueDes;
          break;
        case r'oblastId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.oblastId = valueDes;
          break;
        case r'cityName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.cityName = valueDes;
          break;
        case r'oblastName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.oblastName = valueDes;
          break;
        case r'districtName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.districtName = valueDes;
          break;
        case r'street':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.street = valueDes;
          break;
        case r'buildingNo':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.buildingNo = valueDes;
          break;
        case r'locationNote':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.locationNote = valueDes;
          break;
        case r'bio':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.bio = valueDes;
          break;
        case r'instagram':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.instagram = valueDes;
          break;
        case r'professionalTitle':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.professionalTitle = valueDes;
          break;
        case r'isActive':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.isActive = valueDes;
          break;
        case r'emailVerified':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.emailVerified = valueDes;
          break;
        case r'salonId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.salonId = valueDes;
          break;
        case r'hasMasterProfile':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.hasMasterProfile = valueDes;
          break;
        case r'citySettlementType':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(
                UserProfileResponseCitySettlementTypeEnum),
          ) as UserProfileResponseCitySettlementTypeEnum?;
          if (valueDes == null) continue;
          result.citySettlementType = valueDes;
          break;
        case r'cityHromadaNameUk':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.cityHromadaNameUk = valueDes;
          break;
        case r'avatarUrl':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.avatarUrl = valueDes;
          break;
        case r'phoneVerified':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.phoneVerified = valueDes;
          break;
        case r'phoneRequiredBy':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(Date),
          ) as Date?;
          if (valueDes == null) continue;
          result.phoneRequiredBy = valueDes;
          break;
        case r'hasPassword':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.hasPassword = valueDes;
          break;
        case r'emailManagedBy':
          final valueDes = serializers.deserialize(
            value,
            specifiedType:
                const FullType.nullable(UserProfileResponseEmailManagedByEnum),
          ) as UserProfileResponseEmailManagedByEnum?;
          if (valueDes == null) continue;
          result.emailManagedBy = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  UserProfileResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = UserProfileResponseBuilder();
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

class UserProfileResponseCitySettlementTypeEnum extends EnumClass {
  /// Kind of the saved settlement (cityId); null when no cityId is set.
  @BuiltValueEnumConst(wireName: r'CITY')
  static const UserProfileResponseCitySettlementTypeEnum CITY =
      _$userProfileResponseCitySettlementTypeEnum_CITY;

  /// Kind of the saved settlement (cityId); null when no cityId is set.
  @BuiltValueEnumConst(wireName: r'TOWN')
  static const UserProfileResponseCitySettlementTypeEnum TOWN =
      _$userProfileResponseCitySettlementTypeEnum_TOWN;

  /// Kind of the saved settlement (cityId); null when no cityId is set.
  @BuiltValueEnumConst(wireName: r'VILLAGE')
  static const UserProfileResponseCitySettlementTypeEnum VILLAGE =
      _$userProfileResponseCitySettlementTypeEnum_VILLAGE;

  /// Kind of the saved settlement (cityId); null when no cityId is set.
  @BuiltValueEnumConst(wireName: r'SETTLEMENT')
  static const UserProfileResponseCitySettlementTypeEnum SETTLEMENT =
      _$userProfileResponseCitySettlementTypeEnum_SETTLEMENT;

  /// Kind of the saved settlement (cityId); null when no cityId is set.
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const UserProfileResponseCitySettlementTypeEnum unknownDefaultOpenApi =
      _$userProfileResponseCitySettlementTypeEnum_unknownDefaultOpenApi;

  static Serializer<UserProfileResponseCitySettlementTypeEnum> get serializer =>
      _$userProfileResponseCitySettlementTypeEnumSerializer;

  const UserProfileResponseCitySettlementTypeEnum._(String name) : super(name);

  static BuiltSet<UserProfileResponseCitySettlementTypeEnum> get values =>
      _$userProfileResponseCitySettlementTypeEnumValues;
  static UserProfileResponseCitySettlementTypeEnum valueOf(String name) =>
      _$userProfileResponseCitySettlementTypeEnumValueOf(name);
}

class UserProfileResponseEmailManagedByEnum extends EnumClass {
  /// Provider that manages the notifications email; null when the user manages it.
  @BuiltValueEnumConst(wireName: r'GOOGLE')
  static const UserProfileResponseEmailManagedByEnum GOOGLE =
      _$userProfileResponseEmailManagedByEnum_GOOGLE;

  /// Provider that manages the notifications email; null when the user manages it.
  @BuiltValueEnumConst(wireName: r'APPLE')
  static const UserProfileResponseEmailManagedByEnum APPLE =
      _$userProfileResponseEmailManagedByEnum_APPLE;

  /// Provider that manages the notifications email; null when the user manages it.
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const UserProfileResponseEmailManagedByEnum unknownDefaultOpenApi =
      _$userProfileResponseEmailManagedByEnum_unknownDefaultOpenApi;

  static Serializer<UserProfileResponseEmailManagedByEnum> get serializer =>
      _$userProfileResponseEmailManagedByEnumSerializer;

  const UserProfileResponseEmailManagedByEnum._(String name) : super(name);

  static BuiltSet<UserProfileResponseEmailManagedByEnum> get values =>
      _$userProfileResponseEmailManagedByEnumValues;
  static UserProfileResponseEmailManagedByEnum valueOf(String name) =>
      _$userProfileResponseEmailManagedByEnumValueOf(name);
}
