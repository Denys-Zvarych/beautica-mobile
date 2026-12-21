// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reauth_token_dto.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ReauthTokenDtoProviderEnum _$reauthTokenDtoProviderEnum_GOOGLE =
    const ReauthTokenDtoProviderEnum._('GOOGLE');
const ReauthTokenDtoProviderEnum _$reauthTokenDtoProviderEnum_APPLE =
    const ReauthTokenDtoProviderEnum._('APPLE');
const ReauthTokenDtoProviderEnum
    _$reauthTokenDtoProviderEnum_unknownDefaultOpenApi =
    const ReauthTokenDtoProviderEnum._('unknownDefaultOpenApi');

ReauthTokenDtoProviderEnum _$reauthTokenDtoProviderEnumValueOf(String name) {
  switch (name) {
    case 'GOOGLE':
      return _$reauthTokenDtoProviderEnum_GOOGLE;
    case 'APPLE':
      return _$reauthTokenDtoProviderEnum_APPLE;
    case 'unknownDefaultOpenApi':
      return _$reauthTokenDtoProviderEnum_unknownDefaultOpenApi;
    default:
      return _$reauthTokenDtoProviderEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ReauthTokenDtoProviderEnum> _$reauthTokenDtoProviderEnumValues =
    BuiltSet<ReauthTokenDtoProviderEnum>(const <ReauthTokenDtoProviderEnum>[
  _$reauthTokenDtoProviderEnum_GOOGLE,
  _$reauthTokenDtoProviderEnum_APPLE,
  _$reauthTokenDtoProviderEnum_unknownDefaultOpenApi,
]);

Serializer<ReauthTokenDtoProviderEnum> _$reauthTokenDtoProviderEnumSerializer =
    _$ReauthTokenDtoProviderEnumSerializer();

class _$ReauthTokenDtoProviderEnumSerializer
    implements PrimitiveSerializer<ReauthTokenDtoProviderEnum> {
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
  final Iterable<Type> types = const <Type>[ReauthTokenDtoProviderEnum];
  @override
  final String wireName = 'ReauthTokenDtoProviderEnum';

  @override
  Object serialize(Serializers serializers, ReauthTokenDtoProviderEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ReauthTokenDtoProviderEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ReauthTokenDtoProviderEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ReauthTokenDto extends ReauthTokenDto {
  @override
  final ReauthTokenDtoProviderEnum provider;
  @override
  final String token;

  factory _$ReauthTokenDto([void Function(ReauthTokenDtoBuilder)? updates]) =>
      (ReauthTokenDtoBuilder()..update(updates))._build();

  _$ReauthTokenDto._({required this.provider, required this.token}) : super._();
  @override
  ReauthTokenDto rebuild(void Function(ReauthTokenDtoBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ReauthTokenDtoBuilder toBuilder() => ReauthTokenDtoBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ReauthTokenDto &&
        provider == other.provider &&
        token == other.token;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, provider.hashCode);
    _$hash = $jc(_$hash, token.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ReauthTokenDto')
          ..add('provider', provider)
          ..add('token', token))
        .toString();
  }
}

class ReauthTokenDtoBuilder
    implements Builder<ReauthTokenDto, ReauthTokenDtoBuilder> {
  _$ReauthTokenDto? _$v;

  ReauthTokenDtoProviderEnum? _provider;
  ReauthTokenDtoProviderEnum? get provider => _$this._provider;
  set provider(ReauthTokenDtoProviderEnum? provider) =>
      _$this._provider = provider;

  String? _token;
  String? get token => _$this._token;
  set token(String? token) => _$this._token = token;

  ReauthTokenDtoBuilder() {
    ReauthTokenDto._defaults(this);
  }

  ReauthTokenDtoBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _provider = $v.provider;
      _token = $v.token;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ReauthTokenDto other) {
    _$v = other as _$ReauthTokenDto;
  }

  @override
  void update(void Function(ReauthTokenDtoBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ReauthTokenDto build() => _build();

  _$ReauthTokenDto _build() {
    final _$result = _$v ??
        _$ReauthTokenDto._(
          provider: BuiltValueNullFieldError.checkNotNull(
              provider, r'ReauthTokenDto', 'provider'),
          token: BuiltValueNullFieldError.checkNotNull(
              token, r'ReauthTokenDto', 'token'),
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
