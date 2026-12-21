// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_response_list_identity_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ApiResponseListIdentityResponse
    extends ApiResponseListIdentityResponse {
  @override
  final bool? success;
  @override
  final BuiltList<IdentityResponse>? data;
  @override
  final String? message;
  @override
  final BuiltMap<String, String>? errors;
  @override
  final String? requestId;

  factory _$ApiResponseListIdentityResponse(
          [void Function(ApiResponseListIdentityResponseBuilder)? updates]) =>
      (ApiResponseListIdentityResponseBuilder()..update(updates))._build();

  _$ApiResponseListIdentityResponse._(
      {this.success, this.data, this.message, this.errors, this.requestId})
      : super._();
  @override
  ApiResponseListIdentityResponse rebuild(
          void Function(ApiResponseListIdentityResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ApiResponseListIdentityResponseBuilder toBuilder() =>
      ApiResponseListIdentityResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ApiResponseListIdentityResponse &&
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
    return (newBuiltValueToStringHelper(r'ApiResponseListIdentityResponse')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message)
          ..add('errors', errors)
          ..add('requestId', requestId))
        .toString();
  }
}

class ApiResponseListIdentityResponseBuilder
    implements
        Builder<ApiResponseListIdentityResponse,
            ApiResponseListIdentityResponseBuilder> {
  _$ApiResponseListIdentityResponse? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  ListBuilder<IdentityResponse>? _data;
  ListBuilder<IdentityResponse> get data =>
      _$this._data ??= ListBuilder<IdentityResponse>();
  set data(ListBuilder<IdentityResponse>? data) => _$this._data = data;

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

  ApiResponseListIdentityResponseBuilder() {
    ApiResponseListIdentityResponse._defaults(this);
  }

  ApiResponseListIdentityResponseBuilder get _$this {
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
  void replace(ApiResponseListIdentityResponse other) {
    _$v = other as _$ApiResponseListIdentityResponse;
  }

  @override
  void update(void Function(ApiResponseListIdentityResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ApiResponseListIdentityResponse build() => _build();

  _$ApiResponseListIdentityResponse _build() {
    _$ApiResponseListIdentityResponse _$result;
    try {
      _$result = _$v ??
          _$ApiResponseListIdentityResponse._(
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
            r'ApiResponseListIdentityResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
