// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'client_note_text_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ClientNoteTextRequest extends ClientNoteTextRequest {
  @override
  final String? text;
  @override
  final int? version;

  factory _$ClientNoteTextRequest(
          [void Function(ClientNoteTextRequestBuilder)? updates]) =>
      (ClientNoteTextRequestBuilder()..update(updates))._build();

  _$ClientNoteTextRequest._({this.text, this.version}) : super._();
  @override
  ClientNoteTextRequest rebuild(
          void Function(ClientNoteTextRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ClientNoteTextRequestBuilder toBuilder() =>
      ClientNoteTextRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ClientNoteTextRequest &&
        text == other.text &&
        version == other.version;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, text.hashCode);
    _$hash = $jc(_$hash, version.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ClientNoteTextRequest')
          ..add('text', text)
          ..add('version', version))
        .toString();
  }
}

class ClientNoteTextRequestBuilder
    implements Builder<ClientNoteTextRequest, ClientNoteTextRequestBuilder> {
  _$ClientNoteTextRequest? _$v;

  String? _text;
  String? get text => _$this._text;
  set text(String? text) => _$this._text = text;

  int? _version;
  int? get version => _$this._version;
  set version(int? version) => _$this._version = version;

  ClientNoteTextRequestBuilder() {
    ClientNoteTextRequest._defaults(this);
  }

  ClientNoteTextRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _text = $v.text;
      _version = $v.version;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ClientNoteTextRequest other) {
    _$v = other as _$ClientNoteTextRequest;
  }

  @override
  void update(void Function(ClientNoteTextRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ClientNoteTextRequest build() => _build();

  _$ClientNoteTextRequest _build() {
    final _$result = _$v ??
        _$ClientNoteTextRequest._(
          text: text,
          version: version,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
