// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_response_client_note_block_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ApiResponseClientNoteBlockResponse
    extends ApiResponseClientNoteBlockResponse {
  @override
  final bool? success;
  @override
  final ClientNoteBlockResponse? data;
  @override
  final String? message;
  @override
  final BuiltMap<String, String>? errors;
  @override
  final String? requestId;

  factory _$ApiResponseClientNoteBlockResponse(
          [void Function(ApiResponseClientNoteBlockResponseBuilder)?
              updates]) =>
      (ApiResponseClientNoteBlockResponseBuilder()..update(updates))._build();

  _$ApiResponseClientNoteBlockResponse._(
      {this.success, this.data, this.message, this.errors, this.requestId})
      : super._();
  @override
  ApiResponseClientNoteBlockResponse rebuild(
          void Function(ApiResponseClientNoteBlockResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ApiResponseClientNoteBlockResponseBuilder toBuilder() =>
      ApiResponseClientNoteBlockResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ApiResponseClientNoteBlockResponse &&
        success == other.success &&
        data == other.data &&
        message == other.message &&
        errors == other.errors &&
        requestId == other.requestId;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, success.hashCode);
    _$hash = $jc(_$hash, data.hashCode);
    _$hash = $jc(_$hash, message.hashCode);
    _$hash = $jc(_$hash, errors.hashCode);
    _$hash = $jc(_$hash, requestId.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ApiResponseClientNoteBlockResponse')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message)
          ..add('errors', errors)
          ..add('requestId', requestId))
        .toString();
  }
}

class ApiResponseClientNoteBlockResponseBuilder
    implements
        Builder<ApiResponseClientNoteBlockResponse,
            ApiResponseClientNoteBlockResponseBuilder> {
  _$ApiResponseClientNoteBlockResponse? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  ClientNoteBlockResponseBuilder? _data;
  ClientNoteBlockResponseBuilder get data =>
      _$this._data ??= ClientNoteBlockResponseBuilder();
  set data(ClientNoteBlockResponseBuilder? data) => _$this._data = data;

  String? _message;
  String? get message => _$this._message;
  set message(String? message) => _$this._message = message;

  MapBuilder<String, String>? _errors;
  MapBuilder<String, String> get errors =>
      _$this._errors ??= MapBuilder<String, String>();
  set errors(MapBuilder<String, String>? errors) => _$this._errors = errors;

  String? _requestId;
  String? get requestId => _$this._requestId;
  set requestId(String? requestId) => _$this._requestId = requestId;

  ApiResponseClientNoteBlockResponseBuilder() {
    ApiResponseClientNoteBlockResponse._defaults(this);
  }

  ApiResponseClientNoteBlockResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _success = $v.success;
      _data = $v.data?.toBuilder();
      _message = $v.message;
      _errors = $v.errors?.toBuilder();
      _requestId = $v.requestId;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ApiResponseClientNoteBlockResponse other) {
    _$v = other as _$ApiResponseClientNoteBlockResponse;
  }

  @override
  void update(
      void Function(ApiResponseClientNoteBlockResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ApiResponseClientNoteBlockResponse build() => _build();

  _$ApiResponseClientNoteBlockResponse _build() {
    _$ApiResponseClientNoteBlockResponse _$result;
    try {
      _$result = _$v ??
          _$ApiResponseClientNoteBlockResponse._(
            success: success,
            data: _data?.build(),
            message: message,
            errors: _errors?.build(),
            requestId: requestId,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'data';
        _data?.build();

        _$failedField = 'errors';
        _errors?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'ApiResponseClientNoteBlockResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
