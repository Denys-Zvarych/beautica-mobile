// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'client_notes_list_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ClientNotesListResponseViewerRoleEnum
    _$clientNotesListResponseViewerRoleEnum_MASTER =
    const ClientNotesListResponseViewerRoleEnum._('MASTER');
const ClientNotesListResponseViewerRoleEnum
    _$clientNotesListResponseViewerRoleEnum_OWNER =
    const ClientNotesListResponseViewerRoleEnum._('OWNER');
const ClientNotesListResponseViewerRoleEnum
    _$clientNotesListResponseViewerRoleEnum_ADMIN =
    const ClientNotesListResponseViewerRoleEnum._('ADMIN');
const ClientNotesListResponseViewerRoleEnum
    _$clientNotesListResponseViewerRoleEnum_unknownDefaultOpenApi =
    const ClientNotesListResponseViewerRoleEnum._('unknownDefaultOpenApi');

ClientNotesListResponseViewerRoleEnum
    _$clientNotesListResponseViewerRoleEnumValueOf(String name) {
  switch (name) {
    case 'MASTER':
      return _$clientNotesListResponseViewerRoleEnum_MASTER;
    case 'OWNER':
      return _$clientNotesListResponseViewerRoleEnum_OWNER;
    case 'ADMIN':
      return _$clientNotesListResponseViewerRoleEnum_ADMIN;
    case 'unknownDefaultOpenApi':
      return _$clientNotesListResponseViewerRoleEnum_unknownDefaultOpenApi;
    default:
      return _$clientNotesListResponseViewerRoleEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ClientNotesListResponseViewerRoleEnum>
    _$clientNotesListResponseViewerRoleEnumValues = BuiltSet<
        ClientNotesListResponseViewerRoleEnum>(const <ClientNotesListResponseViewerRoleEnum>[
  _$clientNotesListResponseViewerRoleEnum_MASTER,
  _$clientNotesListResponseViewerRoleEnum_OWNER,
  _$clientNotesListResponseViewerRoleEnum_ADMIN,
  _$clientNotesListResponseViewerRoleEnum_unknownDefaultOpenApi,
]);

Serializer<ClientNotesListResponseViewerRoleEnum>
    _$clientNotesListResponseViewerRoleEnumSerializer =
    _$ClientNotesListResponseViewerRoleEnumSerializer();

class _$ClientNotesListResponseViewerRoleEnumSerializer
    implements PrimitiveSerializer<ClientNotesListResponseViewerRoleEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'MASTER': 'MASTER',
    'OWNER': 'OWNER',
    'ADMIN': 'ADMIN',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'MASTER': 'MASTER',
    'OWNER': 'OWNER',
    'ADMIN': 'ADMIN',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[
    ClientNotesListResponseViewerRoleEnum
  ];
  @override
  final String wireName = 'ClientNotesListResponseViewerRoleEnum';

  @override
  Object serialize(
          Serializers serializers, ClientNotesListResponseViewerRoleEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ClientNotesListResponseViewerRoleEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ClientNotesListResponseViewerRoleEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ClientNotesListResponse extends ClientNotesListResponse {
  @override
  final BuiltList<ClientNoteResponse>? items;
  @override
  final BuiltList<ClientNoteAuthorResponse>? authors;
  @override
  final ClientNotesListResponseViewerRoleEnum? viewerRole;

  factory _$ClientNotesListResponse(
          [void Function(ClientNotesListResponseBuilder)? updates]) =>
      (ClientNotesListResponseBuilder()..update(updates))._build();

  _$ClientNotesListResponse._({this.items, this.authors, this.viewerRole})
      : super._();
  @override
  ClientNotesListResponse rebuild(
          void Function(ClientNotesListResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ClientNotesListResponseBuilder toBuilder() =>
      ClientNotesListResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ClientNotesListResponse &&
        items == other.items &&
        authors == other.authors &&
        viewerRole == other.viewerRole;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, items.hashCode);
    _$hash = $jc(_$hash, authors.hashCode);
    _$hash = $jc(_$hash, viewerRole.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ClientNotesListResponse')
          ..add('items', items)
          ..add('authors', authors)
          ..add('viewerRole', viewerRole))
        .toString();
  }
}

class ClientNotesListResponseBuilder
    implements
        Builder<ClientNotesListResponse, ClientNotesListResponseBuilder> {
  _$ClientNotesListResponse? _$v;

  ListBuilder<ClientNoteResponse>? _items;
  ListBuilder<ClientNoteResponse> get items =>
      _$this._items ??= ListBuilder<ClientNoteResponse>();
  set items(ListBuilder<ClientNoteResponse>? items) => _$this._items = items;

  ListBuilder<ClientNoteAuthorResponse>? _authors;
  ListBuilder<ClientNoteAuthorResponse> get authors =>
      _$this._authors ??= ListBuilder<ClientNoteAuthorResponse>();
  set authors(ListBuilder<ClientNoteAuthorResponse>? authors) =>
      _$this._authors = authors;

  ClientNotesListResponseViewerRoleEnum? _viewerRole;
  ClientNotesListResponseViewerRoleEnum? get viewerRole => _$this._viewerRole;
  set viewerRole(ClientNotesListResponseViewerRoleEnum? viewerRole) =>
      _$this._viewerRole = viewerRole;

  ClientNotesListResponseBuilder() {
    ClientNotesListResponse._defaults(this);
  }

  ClientNotesListResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _items = $v.items?.toBuilder();
      _authors = $v.authors?.toBuilder();
      _viewerRole = $v.viewerRole;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ClientNotesListResponse other) {
    _$v = other as _$ClientNotesListResponse;
  }

  @override
  void update(void Function(ClientNotesListResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ClientNotesListResponse build() => _build();

  _$ClientNotesListResponse _build() {
    _$ClientNotesListResponse _$result;
    try {
      _$result = _$v ??
          _$ClientNotesListResponse._(
            items: _items?.build(),
            authors: _authors?.build(),
            viewerRole: viewerRole,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'items';
        _items?.build();
        _$failedField = 'authors';
        _authors?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'ClientNotesListResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
