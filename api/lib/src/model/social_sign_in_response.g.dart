// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'social_sign_in_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const SocialSignInResponseOutcomeEnum
    _$socialSignInResponseOutcomeEnum_SIGNED_IN =
    const SocialSignInResponseOutcomeEnum._('SIGNED_IN');
const SocialSignInResponseOutcomeEnum
    _$socialSignInResponseOutcomeEnum_SIGNUP_REQUIRED =
    const SocialSignInResponseOutcomeEnum._('SIGNUP_REQUIRED');
const SocialSignInResponseOutcomeEnum
    _$socialSignInResponseOutcomeEnum_ACCOUNT_EXISTS =
    const SocialSignInResponseOutcomeEnum._('ACCOUNT_EXISTS');
const SocialSignInResponseOutcomeEnum
    _$socialSignInResponseOutcomeEnum_unknownDefaultOpenApi =
    const SocialSignInResponseOutcomeEnum._('unknownDefaultOpenApi');

SocialSignInResponseOutcomeEnum _$socialSignInResponseOutcomeEnumValueOf(
    String name) {
  switch (name) {
    case 'SIGNED_IN':
      return _$socialSignInResponseOutcomeEnum_SIGNED_IN;
    case 'SIGNUP_REQUIRED':
      return _$socialSignInResponseOutcomeEnum_SIGNUP_REQUIRED;
    case 'ACCOUNT_EXISTS':
      return _$socialSignInResponseOutcomeEnum_ACCOUNT_EXISTS;
    case 'unknownDefaultOpenApi':
      return _$socialSignInResponseOutcomeEnum_unknownDefaultOpenApi;
    default:
      return _$socialSignInResponseOutcomeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<SocialSignInResponseOutcomeEnum>
    _$socialSignInResponseOutcomeEnumValues = BuiltSet<
        SocialSignInResponseOutcomeEnum>(const <SocialSignInResponseOutcomeEnum>[
  _$socialSignInResponseOutcomeEnum_SIGNED_IN,
  _$socialSignInResponseOutcomeEnum_SIGNUP_REQUIRED,
  _$socialSignInResponseOutcomeEnum_ACCOUNT_EXISTS,
  _$socialSignInResponseOutcomeEnum_unknownDefaultOpenApi,
]);

Serializer<SocialSignInResponseOutcomeEnum>
    _$socialSignInResponseOutcomeEnumSerializer =
    _$SocialSignInResponseOutcomeEnumSerializer();

class _$SocialSignInResponseOutcomeEnumSerializer
    implements PrimitiveSerializer<SocialSignInResponseOutcomeEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'SIGNED_IN': 'SIGNED_IN',
    'SIGNUP_REQUIRED': 'SIGNUP_REQUIRED',
    'ACCOUNT_EXISTS': 'ACCOUNT_EXISTS',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'SIGNED_IN': 'SIGNED_IN',
    'SIGNUP_REQUIRED': 'SIGNUP_REQUIRED',
    'ACCOUNT_EXISTS': 'ACCOUNT_EXISTS',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[SocialSignInResponseOutcomeEnum];
  @override
  final String wireName = 'SocialSignInResponseOutcomeEnum';

  @override
  Object serialize(
          Serializers serializers, SocialSignInResponseOutcomeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  SocialSignInResponseOutcomeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      SocialSignInResponseOutcomeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$SocialSignInResponse extends SocialSignInResponse {
  @override
  final SocialSignInResponseOutcomeEnum? outcome;
  @override
  final AuthResponse? auth;
  @override
  final String? socialTicket;
  @override
  final String? suggestedName;
  @override
  final String? maskedEmail;

  factory _$SocialSignInResponse(
          [void Function(SocialSignInResponseBuilder)? updates]) =>
      (SocialSignInResponseBuilder()..update(updates))._build();

  _$SocialSignInResponse._(
      {this.outcome,
      this.auth,
      this.socialTicket,
      this.suggestedName,
      this.maskedEmail})
      : super._();
  @override
  SocialSignInResponse rebuild(
          void Function(SocialSignInResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  SocialSignInResponseBuilder toBuilder() =>
      SocialSignInResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is SocialSignInResponse &&
        outcome == other.outcome &&
        auth == other.auth &&
        socialTicket == other.socialTicket &&
        suggestedName == other.suggestedName &&
        maskedEmail == other.maskedEmail;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, outcome.hashCode);
    _$hash = $jc(_$hash, auth.hashCode);
    _$hash = $jc(_$hash, socialTicket.hashCode);
    _$hash = $jc(_$hash, suggestedName.hashCode);
    _$hash = $jc(_$hash, maskedEmail.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'SocialSignInResponse')
          ..add('outcome', outcome)
          ..add('auth', auth)
          ..add('socialTicket', socialTicket)
          ..add('suggestedName', suggestedName)
          ..add('maskedEmail', maskedEmail))
        .toString();
  }
}

class SocialSignInResponseBuilder
    implements Builder<SocialSignInResponse, SocialSignInResponseBuilder> {
  _$SocialSignInResponse? _$v;

  SocialSignInResponseOutcomeEnum? _outcome;
  SocialSignInResponseOutcomeEnum? get outcome => _$this._outcome;
  set outcome(SocialSignInResponseOutcomeEnum? outcome) =>
      _$this._outcome = outcome;

  AuthResponseBuilder? _auth;
  AuthResponseBuilder get auth => _$this._auth ??= AuthResponseBuilder();
  set auth(AuthResponseBuilder? auth) => _$this._auth = auth;

  String? _socialTicket;
  String? get socialTicket => _$this._socialTicket;
  set socialTicket(String? socialTicket) => _$this._socialTicket = socialTicket;

  String? _suggestedName;
  String? get suggestedName => _$this._suggestedName;
  set suggestedName(String? suggestedName) =>
      _$this._suggestedName = suggestedName;

  String? _maskedEmail;
  String? get maskedEmail => _$this._maskedEmail;
  set maskedEmail(String? maskedEmail) => _$this._maskedEmail = maskedEmail;

  SocialSignInResponseBuilder() {
    SocialSignInResponse._defaults(this);
  }

  SocialSignInResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _outcome = $v.outcome;
      _auth = $v.auth?.toBuilder();
      _socialTicket = $v.socialTicket;
      _suggestedName = $v.suggestedName;
      _maskedEmail = $v.maskedEmail;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(SocialSignInResponse other) {
    _$v = other as _$SocialSignInResponse;
  }

  @override
  void update(void Function(SocialSignInResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  SocialSignInResponse build() => _build();

  _$SocialSignInResponse _build() {
    _$SocialSignInResponse _$result;
    try {
      _$result = _$v ??
          _$SocialSignInResponse._(
            outcome: outcome,
            auth: _auth?.build(),
            socialTicket: socialTicket,
            suggestedName: suggestedName,
            maskedEmail: maskedEmail,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'auth';
        _auth?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'SocialSignInResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
