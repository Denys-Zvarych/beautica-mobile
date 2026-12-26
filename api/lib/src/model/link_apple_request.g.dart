// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'link_apple_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$LinkAppleRequest extends LinkAppleRequest {
  @override
  final String identityToken;
  @override
  final String? authorizationCode;
  @override
  final String? rawNonce;
  @override
  final String? currentPassword;
  @override
  final ReauthTokenDto? reauthToken;

  factory _$LinkAppleRequest(
          [void Function(LinkAppleRequestBuilder)? updates]) =>
      (LinkAppleRequestBuilder()..update(updates))._build();

  _$LinkAppleRequest._(
      {required this.identityToken,
      this.authorizationCode,
      this.rawNonce,
      this.currentPassword,
      this.reauthToken})
      : super._();
  @override
  LinkAppleRequest rebuild(void Function(LinkAppleRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  LinkAppleRequestBuilder toBuilder() =>
      LinkAppleRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is LinkAppleRequest &&
        identityToken == other.identityToken &&
        authorizationCode == other.authorizationCode &&
        rawNonce == other.rawNonce &&
        currentPassword == other.currentPassword &&
        reauthToken == other.reauthToken;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, identityToken.hashCode);
    _$hash = $jc(_$hash, authorizationCode.hashCode);
    _$hash = $jc(_$hash, rawNonce.hashCode);
    _$hash = $jc(_$hash, currentPassword.hashCode);
    _$hash = $jc(_$hash, reauthToken.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'LinkAppleRequest')
          ..add('identityToken', identityToken)
          ..add('authorizationCode', authorizationCode)
          ..add('rawNonce', rawNonce)
          ..add('currentPassword', currentPassword)
          ..add('reauthToken', reauthToken))
        .toString();
  }
}

class LinkAppleRequestBuilder
    implements Builder<LinkAppleRequest, LinkAppleRequestBuilder> {
  _$LinkAppleRequest? _$v;

  String? _identityToken;
  String? get identityToken => _$this._identityToken;
  set identityToken(String? identityToken) =>
      _$this._identityToken = identityToken;

  String? _authorizationCode;
  String? get authorizationCode => _$this._authorizationCode;
  set authorizationCode(String? authorizationCode) =>
      _$this._authorizationCode = authorizationCode;

  String? _rawNonce;
  String? get rawNonce => _$this._rawNonce;
  set rawNonce(String? rawNonce) => _$this._rawNonce = rawNonce;

  String? _currentPassword;
  String? get currentPassword => _$this._currentPassword;
  set currentPassword(String? currentPassword) =>
      _$this._currentPassword = currentPassword;

  ReauthTokenDtoBuilder? _reauthToken;
  ReauthTokenDtoBuilder get reauthToken =>
      _$this._reauthToken ??= ReauthTokenDtoBuilder();
  set reauthToken(ReauthTokenDtoBuilder? reauthToken) =>
      _$this._reauthToken = reauthToken;

  LinkAppleRequestBuilder() {
    LinkAppleRequest._defaults(this);
  }

  LinkAppleRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _identityToken = $v.identityToken;
      _authorizationCode = $v.authorizationCode;
      _rawNonce = $v.rawNonce;
      _currentPassword = $v.currentPassword;
      _reauthToken = $v.reauthToken?.toBuilder();
      _$v = null;
    }
    return this;
  }

  @override
  void replace(LinkAppleRequest other) {
    _$v = other as _$LinkAppleRequest;
  }

  @override
  void update(void Function(LinkAppleRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  LinkAppleRequest build() => _build();

  _$LinkAppleRequest _build() {
    _$LinkAppleRequest _$result;
    try {
      _$result = _$v ??
          _$LinkAppleRequest._(
            identityToken: BuiltValueNullFieldError.checkNotNull(
                identityToken, r'LinkAppleRequest', 'identityToken'),
            authorizationCode: authorizationCode,
            rawNonce: rawNonce,
            currentPassword: currentPassword,
            reauthToken: _reauthToken?.build(),
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'reauthToken';
        _reauthToken?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'LinkAppleRequest', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
