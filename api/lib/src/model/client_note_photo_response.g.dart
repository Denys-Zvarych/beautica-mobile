// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'client_note_photo_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ClientNotePhotoResponse extends ClientNotePhotoResponse {
  @override
  final String? id;
  @override
  final String? url;

  factory _$ClientNotePhotoResponse(
          [void Function(ClientNotePhotoResponseBuilder)? updates]) =>
      (ClientNotePhotoResponseBuilder()..update(updates))._build();

  _$ClientNotePhotoResponse._({this.id, this.url}) : super._();
  @override
  ClientNotePhotoResponse rebuild(
          void Function(ClientNotePhotoResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ClientNotePhotoResponseBuilder toBuilder() =>
      ClientNotePhotoResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ClientNotePhotoResponse &&
        id == other.id &&
        url == other.url;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, id.hashCode);
    _$hash = $jc(_$hash, url.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ClientNotePhotoResponse')
          ..add('id', id)
          ..add('url', url))
        .toString();
  }
}

class ClientNotePhotoResponseBuilder
    implements
        Builder<ClientNotePhotoResponse, ClientNotePhotoResponseBuilder> {
  _$ClientNotePhotoResponse? _$v;

  String? _id;
  String? get id => _$this._id;
  set id(String? id) => _$this._id = id;

  String? _url;
  String? get url => _$this._url;
  set url(String? url) => _$this._url = url;

  ClientNotePhotoResponseBuilder() {
    ClientNotePhotoResponse._defaults(this);
  }

  ClientNotePhotoResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _id = $v.id;
      _url = $v.url;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ClientNotePhotoResponse other) {
    _$v = other as _$ClientNotePhotoResponse;
  }

  @override
  void update(void Function(ClientNotePhotoResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ClientNotePhotoResponse build() => _build();

  _$ClientNotePhotoResponse _build() {
    final _$result = _$v ??
        _$ClientNotePhotoResponse._(
          id: id,
          url: url,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
