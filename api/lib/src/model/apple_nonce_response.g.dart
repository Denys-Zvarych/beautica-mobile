// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'apple_nonce_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$AppleNonceResponse extends AppleNonceResponse {
  @override
  final String? nonce;
  @override
  final DateTime? expiresAt;

  factory _$AppleNonceResponse(
          [void Function(AppleNonceResponseBuilder)? updates]) =>
      (AppleNonceResponseBuilder()..update(updates))._build();

  _$AppleNonceResponse._({this.nonce, this.expiresAt}) : super._();
  @override
  AppleNonceResponse rebuild(
          void Function(AppleNonceResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  AppleNonceResponseBuilder toBuilder() =>
      AppleNonceResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is AppleNonceResponse &&
        nonce == other.nonce &&
        expiresAt == other.expiresAt;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, nonce.hashCode);
    _$hash = $jc(_$hash, expiresAt.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'AppleNonceResponse')
          ..add('nonce', nonce)
          ..add('expiresAt', expiresAt))
        .toString();
  }
}

class AppleNonceResponseBuilder
    implements Builder<AppleNonceResponse, AppleNonceResponseBuilder> {
  _$AppleNonceResponse? _$v;

  String? _nonce;
  String? get nonce => _$this._nonce;
  set nonce(String? nonce) => _$this._nonce = nonce;

  DateTime? _expiresAt;
  DateTime? get expiresAt => _$this._expiresAt;
  set expiresAt(DateTime? expiresAt) => _$this._expiresAt = expiresAt;

  AppleNonceResponseBuilder() {
    AppleNonceResponse._defaults(this);
  }

  AppleNonceResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _nonce = $v.nonce;
      _expiresAt = $v.expiresAt;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(AppleNonceResponse other) {
    _$v = other as _$AppleNonceResponse;
  }

  @override
  void update(void Function(AppleNonceResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  AppleNonceResponse build() => _build();

  _$AppleNonceResponse _build() {
    final _$result = _$v ??
        _$AppleNonceResponse._(
          nonce: nonce,
          expiresAt: expiresAt,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
