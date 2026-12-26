// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'social_register_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const SocialRegisterRequestRoleEnum _$socialRegisterRequestRoleEnum_CLIENT =
    const SocialRegisterRequestRoleEnum._('CLIENT');
const SocialRegisterRequestRoleEnum
    _$socialRegisterRequestRoleEnum_SALON_OWNER =
    const SocialRegisterRequestRoleEnum._('SALON_OWNER');
const SocialRegisterRequestRoleEnum
    _$socialRegisterRequestRoleEnum_INDEPENDENT_MASTER =
    const SocialRegisterRequestRoleEnum._('INDEPENDENT_MASTER');
const SocialRegisterRequestRoleEnum
    _$socialRegisterRequestRoleEnum_unknownDefaultOpenApi =
    const SocialRegisterRequestRoleEnum._('unknownDefaultOpenApi');

SocialRegisterRequestRoleEnum _$socialRegisterRequestRoleEnumValueOf(
    String name) {
  switch (name) {
    case 'CLIENT':
      return _$socialRegisterRequestRoleEnum_CLIENT;
    case 'SALON_OWNER':
      return _$socialRegisterRequestRoleEnum_SALON_OWNER;
    case 'INDEPENDENT_MASTER':
      return _$socialRegisterRequestRoleEnum_INDEPENDENT_MASTER;
    case 'unknownDefaultOpenApi':
      return _$socialRegisterRequestRoleEnum_unknownDefaultOpenApi;
    default:
      return _$socialRegisterRequestRoleEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<SocialRegisterRequestRoleEnum>
    _$socialRegisterRequestRoleEnumValues = BuiltSet<
        SocialRegisterRequestRoleEnum>(const <SocialRegisterRequestRoleEnum>[
  _$socialRegisterRequestRoleEnum_CLIENT,
  _$socialRegisterRequestRoleEnum_SALON_OWNER,
  _$socialRegisterRequestRoleEnum_INDEPENDENT_MASTER,
  _$socialRegisterRequestRoleEnum_unknownDefaultOpenApi,
]);

Serializer<SocialRegisterRequestRoleEnum>
    _$socialRegisterRequestRoleEnumSerializer =
    _$SocialRegisterRequestRoleEnumSerializer();

class _$SocialRegisterRequestRoleEnumSerializer
    implements PrimitiveSerializer<SocialRegisterRequestRoleEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'CLIENT': 'CLIENT',
    'SALON_OWNER': 'SALON_OWNER',
    'INDEPENDENT_MASTER': 'INDEPENDENT_MASTER',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'CLIENT': 'CLIENT',
    'SALON_OWNER': 'SALON_OWNER',
    'INDEPENDENT_MASTER': 'INDEPENDENT_MASTER',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[SocialRegisterRequestRoleEnum];
  @override
  final String wireName = 'SocialRegisterRequestRoleEnum';

  @override
  Object serialize(
          Serializers serializers, SocialRegisterRequestRoleEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  SocialRegisterRequestRoleEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      SocialRegisterRequestRoleEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$SocialRegisterRequest extends SocialRegisterRequest {
  @override
  final String socialTicket;
  @override
  final String registrationTicket;
  @override
  final SocialRegisterRequestRoleEnum role;
  @override
  final String firstName;
  @override
  final String? lastName;
  @override
  final String? businessName;
  @override
  final bool? termsAccepted;
  @override
  final String? termsVersion;
  @override
  final String? privacyPolicyVersion;

  factory _$SocialRegisterRequest(
          [void Function(SocialRegisterRequestBuilder)? updates]) =>
      (SocialRegisterRequestBuilder()..update(updates))._build();

  _$SocialRegisterRequest._(
      {required this.socialTicket,
      required this.registrationTicket,
      required this.role,
      required this.firstName,
      this.lastName,
      this.businessName,
      this.termsAccepted,
      this.termsVersion,
      this.privacyPolicyVersion})
      : super._();
  @override
  SocialRegisterRequest rebuild(
          void Function(SocialRegisterRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  SocialRegisterRequestBuilder toBuilder() =>
      SocialRegisterRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is SocialRegisterRequest &&
        socialTicket == other.socialTicket &&
        registrationTicket == other.registrationTicket &&
        role == other.role &&
        firstName == other.firstName &&
        lastName == other.lastName &&
        businessName == other.businessName &&
        termsAccepted == other.termsAccepted &&
        termsVersion == other.termsVersion &&
        privacyPolicyVersion == other.privacyPolicyVersion;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, socialTicket.hashCode);
    _$hash = $jc(_$hash, registrationTicket.hashCode);
    _$hash = $jc(_$hash, role.hashCode);
    _$hash = $jc(_$hash, firstName.hashCode);
    _$hash = $jc(_$hash, lastName.hashCode);
    _$hash = $jc(_$hash, businessName.hashCode);
    _$hash = $jc(_$hash, termsAccepted.hashCode);
    _$hash = $jc(_$hash, termsVersion.hashCode);
    _$hash = $jc(_$hash, privacyPolicyVersion.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'SocialRegisterRequest')
          ..add('socialTicket', socialTicket)
          ..add('registrationTicket', registrationTicket)
          ..add('role', role)
          ..add('firstName', firstName)
          ..add('lastName', lastName)
          ..add('businessName', businessName)
          ..add('termsAccepted', termsAccepted)
          ..add('termsVersion', termsVersion)
          ..add('privacyPolicyVersion', privacyPolicyVersion))
        .toString();
  }
}

class SocialRegisterRequestBuilder
    implements Builder<SocialRegisterRequest, SocialRegisterRequestBuilder> {
  _$SocialRegisterRequest? _$v;

  String? _socialTicket;
  String? get socialTicket => _$this._socialTicket;
  set socialTicket(String? socialTicket) => _$this._socialTicket = socialTicket;

  String? _registrationTicket;
  String? get registrationTicket => _$this._registrationTicket;
  set registrationTicket(String? registrationTicket) =>
      _$this._registrationTicket = registrationTicket;

  SocialRegisterRequestRoleEnum? _role;
  SocialRegisterRequestRoleEnum? get role => _$this._role;
  set role(SocialRegisterRequestRoleEnum? role) => _$this._role = role;

  String? _firstName;
  String? get firstName => _$this._firstName;
  set firstName(String? firstName) => _$this._firstName = firstName;

  String? _lastName;
  String? get lastName => _$this._lastName;
  set lastName(String? lastName) => _$this._lastName = lastName;

  String? _businessName;
  String? get businessName => _$this._businessName;
  set businessName(String? businessName) => _$this._businessName = businessName;

  bool? _termsAccepted;
  bool? get termsAccepted => _$this._termsAccepted;
  set termsAccepted(bool? termsAccepted) =>
      _$this._termsAccepted = termsAccepted;

  String? _termsVersion;
  String? get termsVersion => _$this._termsVersion;
  set termsVersion(String? termsVersion) => _$this._termsVersion = termsVersion;

  String? _privacyPolicyVersion;
  String? get privacyPolicyVersion => _$this._privacyPolicyVersion;
  set privacyPolicyVersion(String? privacyPolicyVersion) =>
      _$this._privacyPolicyVersion = privacyPolicyVersion;

  SocialRegisterRequestBuilder() {
    SocialRegisterRequest._defaults(this);
  }

  SocialRegisterRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _socialTicket = $v.socialTicket;
      _registrationTicket = $v.registrationTicket;
      _role = $v.role;
      _firstName = $v.firstName;
      _lastName = $v.lastName;
      _businessName = $v.businessName;
      _termsAccepted = $v.termsAccepted;
      _termsVersion = $v.termsVersion;
      _privacyPolicyVersion = $v.privacyPolicyVersion;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(SocialRegisterRequest other) {
    _$v = other as _$SocialRegisterRequest;
  }

  @override
  void update(void Function(SocialRegisterRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  SocialRegisterRequest build() => _build();

  _$SocialRegisterRequest _build() {
    final _$result = _$v ??
        _$SocialRegisterRequest._(
          socialTicket: BuiltValueNullFieldError.checkNotNull(
              socialTicket, r'SocialRegisterRequest', 'socialTicket'),
          registrationTicket: BuiltValueNullFieldError.checkNotNull(
              registrationTicket,
              r'SocialRegisterRequest',
              'registrationTicket'),
          role: BuiltValueNullFieldError.checkNotNull(
              role, r'SocialRegisterRequest', 'role'),
          firstName: BuiltValueNullFieldError.checkNotNull(
              firstName, r'SocialRegisterRequest', 'firstName'),
          lastName: lastName,
          businessName: businessName,
          termsAccepted: termsAccepted,
          termsVersion: termsVersion,
          privacyPolicyVersion: privacyPolicyVersion,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
