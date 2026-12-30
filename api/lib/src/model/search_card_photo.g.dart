// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'search_card_photo.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$SearchCardPhoto extends SearchCardPhoto {
  @override
  final String? id;
  @override
  final String? url;

  factory _$SearchCardPhoto([void Function(SearchCardPhotoBuilder)? updates]) =>
      (SearchCardPhotoBuilder()..update(updates))._build();

  _$SearchCardPhoto._({this.id, this.url}) : super._();
  @override
  SearchCardPhoto rebuild(void Function(SearchCardPhotoBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  SearchCardPhotoBuilder toBuilder() => SearchCardPhotoBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is SearchCardPhoto && id == other.id && url == other.url;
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
    return (newBuiltValueToStringHelper(r'SearchCardPhoto')
          ..add('id', id)
          ..add('url', url))
        .toString();
  }
}

class SearchCardPhotoBuilder
    implements Builder<SearchCardPhoto, SearchCardPhotoBuilder> {
  _$SearchCardPhoto? _$v;

  String? _id;
  String? get id => _$this._id;
  set id(String? id) => _$this._id = id;

  String? _url;
  String? get url => _$this._url;
  set url(String? url) => _$this._url = url;

  SearchCardPhotoBuilder() {
    SearchCardPhoto._defaults(this);
  }

  SearchCardPhotoBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _id = $v.id;
      _url = $v.url;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(SearchCardPhoto other) {
    _$v = other as _$SearchCardPhoto;
  }

  @override
  void update(void Function(SearchCardPhotoBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  SearchCardPhoto build() => _build();

  _$SearchCardPhoto _build() {
    final _$result = _$v ??
        _$SearchCardPhoto._(
          id: id,
          url: url,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
