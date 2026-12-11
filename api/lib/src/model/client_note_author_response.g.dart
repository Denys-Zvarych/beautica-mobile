// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'client_note_author_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ClientNoteAuthorResponse extends ClientNoteAuthorResponse {
  @override
  final String? userId;
  @override
  final String? fullName;
  @override
  final bool? left;
  @override
  final bool? isOwner;

  factory _$ClientNoteAuthorResponse(
          [void Function(ClientNoteAuthorResponseBuilder)? updates]) =>
      (ClientNoteAuthorResponseBuilder()..update(updates))._build();

  _$ClientNoteAuthorResponse._(
      {this.userId, this.fullName, this.left, this.isOwner})
      : super._();
  @override
  ClientNoteAuthorResponse rebuild(
          void Function(ClientNoteAuthorResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ClientNoteAuthorResponseBuilder toBuilder() =>
      ClientNoteAuthorResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ClientNoteAuthorResponse &&
        userId == other.userId &&
        fullName == other.fullName &&
        left == other.left &&
        isOwner == other.isOwner;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, userId.hashCode);
    _$hash = $jc(_$hash, fullName.hashCode);
    _$hash = $jc(_$hash, left.hashCode);
    _$hash = $jc(_$hash, isOwner.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ClientNoteAuthorResponse')
          ..add('userId', userId)
          ..add('fullName', fullName)
          ..add('left', left)
          ..add('isOwner', isOwner))
        .toString();
  }
}

class ClientNoteAuthorResponseBuilder
    implements
        Builder<ClientNoteAuthorResponse, ClientNoteAuthorResponseBuilder> {
  _$ClientNoteAuthorResponse? _$v;

  String? _userId;
  String? get userId => _$this._userId;
  set userId(String? userId) => _$this._userId = userId;

  String? _fullName;
  String? get fullName => _$this._fullName;
  set fullName(String? fullName) => _$this._fullName = fullName;

  bool? _left;
  bool? get left => _$this._left;
  set left(bool? left) => _$this._left = left;

  bool? _isOwner;
  bool? get isOwner => _$this._isOwner;
  set isOwner(bool? isOwner) => _$this._isOwner = isOwner;

  ClientNoteAuthorResponseBuilder() {
    ClientNoteAuthorResponse._defaults(this);
  }

  ClientNoteAuthorResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _userId = $v.userId;
      _fullName = $v.fullName;
      _left = $v.left;
      _isOwner = $v.isOwner;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ClientNoteAuthorResponse other) {
    _$v = other as _$ClientNoteAuthorResponse;
  }

  @override
  void update(void Function(ClientNoteAuthorResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ClientNoteAuthorResponse build() => _build();

  _$ClientNoteAuthorResponse _build() {
    final _$result = _$v ??
        _$ClientNoteAuthorResponse._(
          userId: userId,
          fullName: fullName,
          left: left,
          isOwner: isOwner,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
