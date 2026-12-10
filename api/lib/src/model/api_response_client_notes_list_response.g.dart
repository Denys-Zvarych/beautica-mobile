// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_response_client_notes_list_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ApiResponseClientNotesListResponse
    extends ApiResponseClientNotesListResponse {
  @override
  final bool? success;
  @override
  final ClientNotesListResponse? data;
  @override
  final String? message;
  @override
  final BuiltMap<String, String>? errors;
  @override
  final String? requestId;

  factory _$ApiResponseClientNotesListResponse(
          [void Function(ApiResponseClientNotesListResponseBuilder)?
              updates]) =>
      (ApiResponseClientNotesListResponseBuilder()..update(updates))._build();

  _$ApiResponseClientNotesListResponse._(
      {this.success, this.data, this.message, this.errors, this.requestId})
      : super._();
  @override
  ApiResponseClientNotesListResponse rebuild(
          void Function(ApiResponseClientNotesListResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ApiResponseClientNotesListResponseBuilder toBuilder() =>
      ApiResponseClientNotesListResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ApiResponseClientNotesListResponse &&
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
    return (newBuiltValueToStringHelper(r'ApiResponseClientNotesListResponse')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message)
          ..add('errors', errors)
          ..add('requestId', requestId))
        .toString();
  }
}

class ApiResponseClientNotesListResponseBuilder
    implements
        Builder<ApiResponseClientNotesListResponse,
            ApiResponseClientNotesListResponseBuilder> {
  _$ApiResponseClientNotesListResponse? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  ClientNotesListResponseBuilder? _data;
  ClientNotesListResponseBuilder get data =>
      _$this._data ??= ClientNotesListResponseBuilder();
  set data(ClientNotesListResponseBuilder? data) => _$this._data = data;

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

  ApiResponseClientNotesListResponseBuilder() {
    ApiResponseClientNotesListResponse._defaults(this);
  }

  ApiResponseClientNotesListResponseBuilder get _$this {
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
  void replace(ApiResponseClientNotesListResponse other) {
    _$v = other as _$ApiResponseClientNotesListResponse;
  }

  @override
  void update(
      void Function(ApiResponseClientNotesListResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ApiResponseClientNotesListResponse build() => _build();

  _$ApiResponseClientNotesListResponse _build() {
    _$ApiResponseClientNotesListResponse _$result;
    try {
      _$result = _$v ??
          _$ApiResponseClientNotesListResponse._(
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
            r'ApiResponseClientNotesListResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
