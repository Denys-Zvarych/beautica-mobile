// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'identity_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const IdentityResponseProviderEnum _$identityResponseProviderEnum_GOOGLE =
    const IdentityResponseProviderEnum._('GOOGLE');
const IdentityResponseProviderEnum _$identityResponseProviderEnum_APPLE =
    const IdentityResponseProviderEnum._('APPLE');
const IdentityResponseProviderEnum
    _$identityResponseProviderEnum_unknownDefaultOpenApi =
    const IdentityResponseProviderEnum._('unknownDefaultOpenApi');

IdentityResponseProviderEnum _$identityResponseProviderEnumValueOf(
    String name) {
  switch (name) {
    case 'GOOGLE':
      return _$identityResponseProviderEnum_GOOGLE;
    case 'APPLE':
      return _$identityResponseProviderEnum_APPLE;
    case 'unknownDefaultOpenApi':
      return _$identityResponseProviderEnum_unknownDefaultOpenApi;
    default:
      return _$identityResponseProviderEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<IdentityResponseProviderEnum>
    _$identityResponseProviderEnumValues =
    BuiltSet<IdentityResponseProviderEnum>(const <IdentityResponseProviderEnum>[
  _$identityResponseProviderEnum_GOOGLE,
  _$identityResponseProviderEnum_APPLE,
  _$identityResponseProviderEnum_unknownDefaultOpenApi,
]);

const IdentityResponseEmailOutcomeEnum
    _$identityResponseEmailOutcomeEnum_ADOPTED =
    const IdentityResponseEmailOutcomeEnum._('ADOPTED');
const IdentityResponseEmailOutcomeEnum
    _$identityResponseEmailOutcomeEnum_UNCHANGED =
    const IdentityResponseEmailOutcomeEnum._('UNCHANGED');
const IdentityResponseEmailOutcomeEnum
    _$identityResponseEmailOutcomeEnum_unknownDefaultOpenApi =
    const IdentityResponseEmailOutcomeEnum._('unknownDefaultOpenApi');

IdentityResponseEmailOutcomeEnum _$identityResponseEmailOutcomeEnumValueOf(
    String name) {
  switch (name) {
    case 'ADOPTED':
      return _$identityResponseEmailOutcomeEnum_ADOPTED;
    case 'UNCHANGED':
      return _$identityResponseEmailOutcomeEnum_UNCHANGED;
    case 'unknownDefaultOpenApi':
      return _$identityResponseEmailOutcomeEnum_unknownDefaultOpenApi;
    default:
      return _$identityResponseEmailOutcomeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<IdentityResponseEmailOutcomeEnum>
    _$identityResponseEmailOutcomeEnumValues = BuiltSet<
        IdentityResponseEmailOutcomeEnum>(const <IdentityResponseEmailOutcomeEnum>[
  _$identityResponseEmailOutcomeEnum_ADOPTED,
  _$identityResponseEmailOutcomeEnum_UNCHANGED,
  _$identityResponseEmailOutcomeEnum_unknownDefaultOpenApi,
]);

Serializer<IdentityResponseProviderEnum>
    _$identityResponseProviderEnumSerializer =
    _$IdentityResponseProviderEnumSerializer();
Serializer<IdentityResponseEmailOutcomeEnum>
    _$identityResponseEmailOutcomeEnumSerializer =
    _$IdentityResponseEmailOutcomeEnumSerializer();

class _$IdentityResponseProviderEnumSerializer
    implements PrimitiveSerializer<IdentityResponseProviderEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'GOOGLE': 'GOOGLE',
    'APPLE': 'APPLE',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'GOOGLE': 'GOOGLE',
    'APPLE': 'APPLE',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[IdentityResponseProviderEnum];
  @override
  final String wireName = 'IdentityResponseProviderEnum';

  @override
  Object serialize(Serializers serializers, IdentityResponseProviderEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  IdentityResponseProviderEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      IdentityResponseProviderEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$IdentityResponseEmailOutcomeEnumSerializer
    implements PrimitiveSerializer<IdentityResponseEmailOutcomeEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'ADOPTED': 'ADOPTED',
    'UNCHANGED': 'UNCHANGED',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'ADOPTED': 'ADOPTED',
    'UNCHANGED': 'UNCHANGED',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[IdentityResponseEmailOutcomeEnum];
  @override
  final String wireName = 'IdentityResponseEmailOutcomeEnum';

  @override
  Object serialize(
          Serializers serializers, IdentityResponseEmailOutcomeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  IdentityResponseEmailOutcomeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      IdentityResponseEmailOutcomeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$IdentityResponse extends IdentityResponse {
  @override
  final IdentityResponseProviderEnum provider;
  @override
  final String? email;
  @override
  final DateTime linkedAt;
  @override
  final IdentityResponseEmailOutcomeEnum? emailOutcome;

  factory _$IdentityResponse(
          [void Function(IdentityResponseBuilder)? updates]) =>
      (IdentityResponseBuilder()..update(updates))._build();

  _$IdentityResponse._(
      {required this.provider,
      this.email,
      required this.linkedAt,
      this.emailOutcome})
      : super._();
  @override
  IdentityResponse rebuild(void Function(IdentityResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  IdentityResponseBuilder toBuilder() =>
      IdentityResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is IdentityResponse &&
        provider == other.provider &&
        email == other.email &&
        linkedAt == other.linkedAt &&
        emailOutcome == other.emailOutcome;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, provider.hashCode);
    _$hash = $jc(_$hash, email.hashCode);
    _$hash = $jc(_$hash, linkedAt.hashCode);
    _$hash = $jc(_$hash, emailOutcome.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'IdentityResponse')
          ..add('provider', provider)
          ..add('email', email)
          ..add('linkedAt', linkedAt)
          ..add('emailOutcome', emailOutcome))
        .toString();
  }
}

class IdentityResponseBuilder
    implements Builder<IdentityResponse, IdentityResponseBuilder> {
  _$IdentityResponse? _$v;

  IdentityResponseProviderEnum? _provider;
  IdentityResponseProviderEnum? get provider => _$this._provider;
  set provider(IdentityResponseProviderEnum? provider) =>
      _$this._provider = provider;

  String? _email;
  String? get email => _$this._email;
  set email(String? email) => _$this._email = email;

  DateTime? _linkedAt;
  DateTime? get linkedAt => _$this._linkedAt;
  set linkedAt(DateTime? linkedAt) => _$this._linkedAt = linkedAt;

  IdentityResponseEmailOutcomeEnum? _emailOutcome;
  IdentityResponseEmailOutcomeEnum? get emailOutcome => _$this._emailOutcome;
  set emailOutcome(IdentityResponseEmailOutcomeEnum? emailOutcome) =>
      _$this._emailOutcome = emailOutcome;

  IdentityResponseBuilder() {
    IdentityResponse._defaults(this);
  }

  IdentityResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _provider = $v.provider;
      _email = $v.email;
      _linkedAt = $v.linkedAt;
      _emailOutcome = $v.emailOutcome;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(IdentityResponse other) {
    _$v = other as _$IdentityResponse;
  }

  @override
  void update(void Function(IdentityResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  IdentityResponse build() => _build();

  _$IdentityResponse _build() {
    final _$result = _$v ??
        _$IdentityResponse._(
          provider: BuiltValueNullFieldError.checkNotNull(
              provider, r'IdentityResponse', 'provider'),
          email: email,
          linkedAt: BuiltValueNullFieldError.checkNotNull(
              linkedAt, r'IdentityResponse', 'linkedAt'),
          emailOutcome: emailOutcome,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
