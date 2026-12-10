// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'client_note_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ClientNoteResponse extends ClientNoteResponse {
  @override
  final String? id;
  @override
  final String? bookingId;
  @override
  final DateTime? bookingStartsAt;
  @override
  final String? serviceName;
  @override
  final String? categoryKey;
  @override
  final String? text;
  @override
  final BuiltList<ClientNotePhotoResponse>? photos;
  @override
  final DateTime? photoUrlsExpireAt;
  @override
  final ClientNoteAuthorResponse? author;
  @override
  final bool? editable;
  @override
  final int? version;

  factory _$ClientNoteResponse(
          [void Function(ClientNoteResponseBuilder)? updates]) =>
      (ClientNoteResponseBuilder()..update(updates))._build();

  _$ClientNoteResponse._(
      {this.id,
      this.bookingId,
      this.bookingStartsAt,
      this.serviceName,
      this.categoryKey,
      this.text,
      this.photos,
      this.photoUrlsExpireAt,
      this.author,
      this.editable,
      this.version})
      : super._();
  @override
  ClientNoteResponse rebuild(
          void Function(ClientNoteResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ClientNoteResponseBuilder toBuilder() =>
      ClientNoteResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ClientNoteResponse &&
        id == other.id &&
        bookingId == other.bookingId &&
        bookingStartsAt == other.bookingStartsAt &&
        serviceName == other.serviceName &&
        categoryKey == other.categoryKey &&
        text == other.text &&
        photos == other.photos &&
        photoUrlsExpireAt == other.photoUrlsExpireAt &&
        author == other.author &&
        editable == other.editable &&
        version == other.version;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, id.hashCode);
    _$hash = $jc(_$hash, bookingId.hashCode);
    _$hash = $jc(_$hash, bookingStartsAt.hashCode);
    _$hash = $jc(_$hash, serviceName.hashCode);
    _$hash = $jc(_$hash, categoryKey.hashCode);
    _$hash = $jc(_$hash, text.hashCode);
    _$hash = $jc(_$hash, photos.hashCode);
    _$hash = $jc(_$hash, photoUrlsExpireAt.hashCode);
    _$hash = $jc(_$hash, author.hashCode);
    _$hash = $jc(_$hash, editable.hashCode);
    _$hash = $jc(_$hash, version.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ClientNoteResponse')
          ..add('id', id)
          ..add('bookingId', bookingId)
          ..add('bookingStartsAt', bookingStartsAt)
          ..add('serviceName', serviceName)
          ..add('categoryKey', categoryKey)
          ..add('text', text)
          ..add('photos', photos)
          ..add('photoUrlsExpireAt', photoUrlsExpireAt)
          ..add('author', author)
          ..add('editable', editable)
          ..add('version', version))
        .toString();
  }
}

class ClientNoteResponseBuilder
    implements Builder<ClientNoteResponse, ClientNoteResponseBuilder> {
  _$ClientNoteResponse? _$v;

  String? _id;
  String? get id => _$this._id;
  set id(String? id) => _$this._id = id;

  String? _bookingId;
  String? get bookingId => _$this._bookingId;
  set bookingId(String? bookingId) => _$this._bookingId = bookingId;

  DateTime? _bookingStartsAt;
  DateTime? get bookingStartsAt => _$this._bookingStartsAt;
  set bookingStartsAt(DateTime? bookingStartsAt) =>
      _$this._bookingStartsAt = bookingStartsAt;

  String? _serviceName;
  String? get serviceName => _$this._serviceName;
  set serviceName(String? serviceName) => _$this._serviceName = serviceName;

  String? _categoryKey;
  String? get categoryKey => _$this._categoryKey;
  set categoryKey(String? categoryKey) => _$this._categoryKey = categoryKey;

  String? _text;
  String? get text => _$this._text;
  set text(String? text) => _$this._text = text;

  ListBuilder<ClientNotePhotoResponse>? _photos;
  ListBuilder<ClientNotePhotoResponse> get photos =>
      _$this._photos ??= ListBuilder<ClientNotePhotoResponse>();
  set photos(ListBuilder<ClientNotePhotoResponse>? photos) =>
      _$this._photos = photos;

  DateTime? _photoUrlsExpireAt;
  DateTime? get photoUrlsExpireAt => _$this._photoUrlsExpireAt;
  set photoUrlsExpireAt(DateTime? photoUrlsExpireAt) =>
      _$this._photoUrlsExpireAt = photoUrlsExpireAt;

  ClientNoteAuthorResponseBuilder? _author;
  ClientNoteAuthorResponseBuilder get author =>
      _$this._author ??= ClientNoteAuthorResponseBuilder();
  set author(ClientNoteAuthorResponseBuilder? author) =>
      _$this._author = author;

  bool? _editable;
  bool? get editable => _$this._editable;
  set editable(bool? editable) => _$this._editable = editable;

  int? _version;
  int? get version => _$this._version;
  set version(int? version) => _$this._version = version;

  ClientNoteResponseBuilder() {
    ClientNoteResponse._defaults(this);
  }

  ClientNoteResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _id = $v.id;
      _bookingId = $v.bookingId;
      _bookingStartsAt = $v.bookingStartsAt;
      _serviceName = $v.serviceName;
      _categoryKey = $v.categoryKey;
      _text = $v.text;
      _photos = $v.photos?.toBuilder();
      _photoUrlsExpireAt = $v.photoUrlsExpireAt;
      _author = $v.author?.toBuilder();
      _editable = $v.editable;
      _version = $v.version;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ClientNoteResponse other) {
    _$v = other as _$ClientNoteResponse;
  }

  @override
  void update(void Function(ClientNoteResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ClientNoteResponse build() => _build();

  _$ClientNoteResponse _build() {
    _$ClientNoteResponse _$result;
    try {
      _$result = _$v ??
          _$ClientNoteResponse._(
            id: id,
            bookingId: bookingId,
            bookingStartsAt: bookingStartsAt,
            serviceName: serviceName,
            categoryKey: categoryKey,
            text: text,
            photos: _photos?.build(),
            photoUrlsExpireAt: photoUrlsExpireAt,
            author: _author?.build(),
            editable: editable,
            version: version,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'photos';
        _photos?.build();

        _$failedField = 'author';
        _author?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'ClientNoteResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
