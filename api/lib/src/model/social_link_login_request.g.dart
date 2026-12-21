// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'social_link_login_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$SocialLinkLoginRequest extends SocialLinkLoginRequest {
  @override
  final String socialTicket;
  @override
  final String identifier;
  @override
  final String password;

  factory _$SocialLinkLoginRequest(
          [void Function(SocialLinkLoginRequestBuilder)? updates]) =>
      (SocialLinkLoginRequestBuilder()..update(updates))._build();

  _$SocialLinkLoginRequest._(
      {required this.socialTicket,
      required this.identifier,
      required this.password})
      : super._();
  @override
  SocialLinkLoginRequest rebuild(
          void Function(SocialLinkLoginRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  SocialLinkLoginRequestBuilder toBuilder() =>
      SocialLinkLoginRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is SocialLinkLoginRequest &&
        socialTicket == other.socialTicket &&
        identifier == other.identifier &&
        password == other.password;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, socialTicket.hashCode);
    _$hash = $jc(_$hash, identifier.hashCode);
    _$hash = $jc(_$hash, password.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'SocialLinkLoginRequest')
          ..add('socialTicket', socialTicket)
          ..add('identifier', identifier)
          ..add('password', password))
        .toString();
  }
}

class SocialLinkLoginRequestBuilder
    implements Builder<SocialLinkLoginRequest, SocialLinkLoginRequestBuilder> {
  _$SocialLinkLoginRequest? _$v;

  String? _socialTicket;
  String? get socialTicket => _$this._socialTicket;
  set socialTicket(String? socialTicket) => _$this._socialTicket = socialTicket;

  String? _identifier;
  String? get identifier => _$this._identifier;
  set identifier(String? identifier) => _$this._identifier = identifier;

  String? _password;
  String? get password => _$this._password;
  set password(String? password) => _$this._password = password;

  SocialLinkLoginRequestBuilder() {
    SocialLinkLoginRequest._defaults(this);
  }

  SocialLinkLoginRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _socialTicket = $v.socialTicket;
      _identifier = $v.identifier;
      _password = $v.password;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(SocialLinkLoginRequest other) {
    _$v = other as _$SocialLinkLoginRequest;
  }

  @override
  void update(void Function(SocialLinkLoginRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  SocialLinkLoginRequest build() => _build();

  _$SocialLinkLoginRequest _build() {
    final _$result = _$v ??
        _$SocialLinkLoginRequest._(
          socialTicket: BuiltValueNullFieldError.checkNotNull(
              socialTicket, r'SocialLinkLoginRequest', 'socialTicket'),
          identifier: BuiltValueNullFieldError.checkNotNull(
              identifier, r'SocialLinkLoginRequest', 'identifier'),
          password: BuiltValueNullFieldError.checkNotNull(
              password, r'SocialLinkLoginRequest', 'password'),
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
