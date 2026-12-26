// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'apple_sign_in_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$AppleSignInRequest extends AppleSignInRequest {
  @override
  final String identityToken;
  @override
  final String? authorizationCode;
  @override
  final String? rawNonce;
  @override
  final String? givenName;
  @override
  final String? familyName;

  factory _$AppleSignInRequest(
          [void Function(AppleSignInRequestBuilder)? updates]) =>
      (AppleSignInRequestBuilder()..update(updates))._build();

  _$AppleSignInRequest._(
      {required this.identityToken,
      this.authorizationCode,
      this.rawNonce,
      this.givenName,
      this.familyName})
      : super._();
  @override
  AppleSignInRequest rebuild(
          void Function(AppleSignInRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  AppleSignInRequestBuilder toBuilder() =>
      AppleSignInRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is AppleSignInRequest &&
        identityToken == other.identityToken &&
        authorizationCode == other.authorizationCode &&
        rawNonce == other.rawNonce &&
        givenName == other.givenName &&
        familyName == other.familyName;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, identityToken.hashCode);
    _$hash = $jc(_$hash, authorizationCode.hashCode);
    _$hash = $jc(_$hash, rawNonce.hashCode);
    _$hash = $jc(_$hash, givenName.hashCode);
    _$hash = $jc(_$hash, familyName.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'AppleSignInRequest')
          ..add('identityToken', identityToken)
          ..add('authorizationCode', authorizationCode)
          ..add('rawNonce', rawNonce)
          ..add('givenName', givenName)
          ..add('familyName', familyName))
        .toString();
  }
}

class AppleSignInRequestBuilder
    implements Builder<AppleSignInRequest, AppleSignInRequestBuilder> {
  _$AppleSignInRequest? _$v;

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

  String? _givenName;
  String? get givenName => _$this._givenName;
  set givenName(String? givenName) => _$this._givenName = givenName;

  String? _familyName;
  String? get familyName => _$this._familyName;
  set familyName(String? familyName) => _$this._familyName = familyName;

  AppleSignInRequestBuilder() {
    AppleSignInRequest._defaults(this);
  }

  AppleSignInRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _identityToken = $v.identityToken;
      _authorizationCode = $v.authorizationCode;
      _rawNonce = $v.rawNonce;
      _givenName = $v.givenName;
      _familyName = $v.familyName;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(AppleSignInRequest other) {
    _$v = other as _$AppleSignInRequest;
  }

  @override
  void update(void Function(AppleSignInRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  AppleSignInRequest build() => _build();

  _$AppleSignInRequest _build() {
    final _$result = _$v ??
        _$AppleSignInRequest._(
          identityToken: BuiltValueNullFieldError.checkNotNull(
              identityToken, r'AppleSignInRequest', 'identityToken'),
          authorizationCode: authorizationCode,
          rawNonce: rawNonce,
          givenName: givenName,
          familyName: familyName,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
