// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_response_time_block_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ApiResponseTimeBlockResponse extends ApiResponseTimeBlockResponse {
  @override
  final bool? success;
  @override
  final TimeBlockResponse? data;
  @override
  final String? message;
  @override
  final BuiltMap<String, String>? errors;
  @override
  final String? requestId;

  factory _$ApiResponseTimeBlockResponse(
          [void Function(ApiResponseTimeBlockResponseBuilder)? updates]) =>
      (ApiResponseTimeBlockResponseBuilder()..update(updates))._build();

  _$ApiResponseTimeBlockResponse._(
      {this.success, this.data, this.message, this.errors, this.requestId})
      : super._();
  @override
  ApiResponseTimeBlockResponse rebuild(
          void Function(ApiResponseTimeBlockResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ApiResponseTimeBlockResponseBuilder toBuilder() =>
      ApiResponseTimeBlockResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ApiResponseTimeBlockResponse &&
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
    return (newBuiltValueToStringHelper(r'ApiResponseTimeBlockResponse')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message)
          ..add('errors', errors)
          ..add('requestId', requestId))
        .toString();
  }
}

class ApiResponseTimeBlockResponseBuilder
    implements
        Builder<ApiResponseTimeBlockResponse,
            ApiResponseTimeBlockResponseBuilder> {
  _$ApiResponseTimeBlockResponse? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  TimeBlockResponseBuilder? _data;
  TimeBlockResponseBuilder get data =>
      _$this._data ??= TimeBlockResponseBuilder();
  set data(TimeBlockResponseBuilder? data) => _$this._data = data;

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

  ApiResponseTimeBlockResponseBuilder() {
    ApiResponseTimeBlockResponse._defaults(this);
  }

  ApiResponseTimeBlockResponseBuilder get _$this {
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
  void replace(ApiResponseTimeBlockResponse other) {
    _$v = other as _$ApiResponseTimeBlockResponse;
  }

  @override
  void update(void Function(ApiResponseTimeBlockResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ApiResponseTimeBlockResponse build() => _build();

  _$ApiResponseTimeBlockResponse _build() {
    _$ApiResponseTimeBlockResponse _$result;
    try {
      _$result = _$v ??
          _$ApiResponseTimeBlockResponse._(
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
            r'ApiResponseTimeBlockResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
