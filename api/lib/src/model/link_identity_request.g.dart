// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'link_identity_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$LinkIdentityRequest extends LinkIdentityRequest {
  @override
  final String idToken;
  @override
  final String? currentPassword;
  @override
  final ReauthTokenDto? reauthToken;

  factory _$LinkIdentityRequest(
          [void Function(LinkIdentityRequestBuilder)? updates]) =>
      (LinkIdentityRequestBuilder()..update(updates))._build();

  _$LinkIdentityRequest._(
      {required this.idToken, this.currentPassword, this.reauthToken})
      : super._();
  @override
  LinkIdentityRequest rebuild(
          void Function(LinkIdentityRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  LinkIdentityRequestBuilder toBuilder() =>
      LinkIdentityRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is LinkIdentityRequest &&
        idToken == other.idToken &&
        currentPassword == other.currentPassword &&
        reauthToken == other.reauthToken;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, idToken.hashCode);
    _$hash = $jc(_$hash, currentPassword.hashCode);
    _$hash = $jc(_$hash, reauthToken.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'LinkIdentityRequest')
          ..add('idToken', idToken)
          ..add('currentPassword', currentPassword)
          ..add('reauthToken', reauthToken))
        .toString();
  }
}

class LinkIdentityRequestBuilder
    implements Builder<LinkIdentityRequest, LinkIdentityRequestBuilder> {
  _$LinkIdentityRequest? _$v;

  String? _idToken;
  String? get idToken => _$this._idToken;
  set idToken(String? idToken) => _$this._idToken = idToken;

  String? _currentPassword;
  String? get currentPassword => _$this._currentPassword;
  set currentPassword(String? currentPassword) =>
      _$this._currentPassword = currentPassword;

  ReauthTokenDtoBuilder? _reauthToken;
  ReauthTokenDtoBuilder get reauthToken =>
      _$this._reauthToken ??= ReauthTokenDtoBuilder();
  set reauthToken(ReauthTokenDtoBuilder? reauthToken) =>
      _$this._reauthToken = reauthToken;

  LinkIdentityRequestBuilder() {
    LinkIdentityRequest._defaults(this);
  }

  LinkIdentityRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _idToken = $v.idToken;
      _currentPassword = $v.currentPassword;
      _reauthToken = $v.reauthToken?.toBuilder();
      _$v = null;
    }
    return this;
  }

  @override
  void replace(LinkIdentityRequest other) {
    _$v = other as _$LinkIdentityRequest;
  }

  @override
  void update(void Function(LinkIdentityRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  LinkIdentityRequest build() => _build();

  _$LinkIdentityRequest _build() {
    _$LinkIdentityRequest _$result;
    try {
      _$result = _$v ??
          _$LinkIdentityRequest._(
            idToken: BuiltValueNullFieldError.checkNotNull(
                idToken, r'LinkIdentityRequest', 'idToken'),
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
            r'LinkIdentityRequest', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
