// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'unlink_identity_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$UnlinkIdentityRequest extends UnlinkIdentityRequest {
  @override
  final String? currentPassword;
  @override
  final ReauthTokenDto? reauthToken;

  factory _$UnlinkIdentityRequest(
          [void Function(UnlinkIdentityRequestBuilder)? updates]) =>
      (UnlinkIdentityRequestBuilder()..update(updates))._build();

  _$UnlinkIdentityRequest._({this.currentPassword, this.reauthToken})
      : super._();
  @override
  UnlinkIdentityRequest rebuild(
          void Function(UnlinkIdentityRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  UnlinkIdentityRequestBuilder toBuilder() =>
      UnlinkIdentityRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is UnlinkIdentityRequest &&
        currentPassword == other.currentPassword &&
        reauthToken == other.reauthToken;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, currentPassword.hashCode);
    _$hash = $jc(_$hash, reauthToken.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'UnlinkIdentityRequest')
          ..add('currentPassword', currentPassword)
          ..add('reauthToken', reauthToken))
        .toString();
  }
}

class UnlinkIdentityRequestBuilder
    implements Builder<UnlinkIdentityRequest, UnlinkIdentityRequestBuilder> {
  _$UnlinkIdentityRequest? _$v;

  String? _currentPassword;
  String? get currentPassword => _$this._currentPassword;
  set currentPassword(String? currentPassword) =>
      _$this._currentPassword = currentPassword;

  ReauthTokenDtoBuilder? _reauthToken;
  ReauthTokenDtoBuilder get reauthToken =>
      _$this._reauthToken ??= ReauthTokenDtoBuilder();
  set reauthToken(ReauthTokenDtoBuilder? reauthToken) =>
      _$this._reauthToken = reauthToken;

  UnlinkIdentityRequestBuilder() {
    UnlinkIdentityRequest._defaults(this);
  }

  UnlinkIdentityRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _currentPassword = $v.currentPassword;
      _reauthToken = $v.reauthToken?.toBuilder();
      _$v = null;
    }
    return this;
  }

  @override
  void replace(UnlinkIdentityRequest other) {
    _$v = other as _$UnlinkIdentityRequest;
  }

  @override
  void update(void Function(UnlinkIdentityRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  UnlinkIdentityRequest build() => _build();

  _$UnlinkIdentityRequest _build() {
    _$UnlinkIdentityRequest _$result;
    try {
      _$result = _$v ??
          _$UnlinkIdentityRequest._(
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
            r'UnlinkIdentityRequest', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
