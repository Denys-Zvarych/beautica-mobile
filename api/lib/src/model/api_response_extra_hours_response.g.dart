// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_response_extra_hours_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ApiResponseExtraHoursResponse extends ApiResponseExtraHoursResponse {
  @override
  final bool? success;
  @override
  final ExtraHoursResponse? data;
  @override
  final String? message;
  @override
  final BuiltMap<String, String>? errors;
  @override
  final String? requestId;

  factory _$ApiResponseExtraHoursResponse(
          [void Function(ApiResponseExtraHoursResponseBuilder)? updates]) =>
      (ApiResponseExtraHoursResponseBuilder()..update(updates))._build();

  _$ApiResponseExtraHoursResponse._(
      {this.success, this.data, this.message, this.errors, this.requestId})
      : super._();
  @override
  ApiResponseExtraHoursResponse rebuild(
          void Function(ApiResponseExtraHoursResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ApiResponseExtraHoursResponseBuilder toBuilder() =>
      ApiResponseExtraHoursResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ApiResponseExtraHoursResponse &&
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
    return (newBuiltValueToStringHelper(r'ApiResponseExtraHoursResponse')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message)
          ..add('errors', errors)
          ..add('requestId', requestId))
        .toString();
  }
}

class ApiResponseExtraHoursResponseBuilder
    implements
        Builder<ApiResponseExtraHoursResponse,
            ApiResponseExtraHoursResponseBuilder> {
  _$ApiResponseExtraHoursResponse? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  ExtraHoursResponseBuilder? _data;
  ExtraHoursResponseBuilder get data =>
      _$this._data ??= ExtraHoursResponseBuilder();
  set data(ExtraHoursResponseBuilder? data) => _$this._data = data;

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

  ApiResponseExtraHoursResponseBuilder() {
    ApiResponseExtraHoursResponse._defaults(this);
  }

  ApiResponseExtraHoursResponseBuilder get _$this {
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
  void replace(ApiResponseExtraHoursResponse other) {
    _$v = other as _$ApiResponseExtraHoursResponse;
  }

  @override
  void update(void Function(ApiResponseExtraHoursResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ApiResponseExtraHoursResponse build() => _build();

  _$ApiResponseExtraHoursResponse _build() {
    _$ApiResponseExtraHoursResponse _$result;
    try {
      _$result = _$v ??
          _$ApiResponseExtraHoursResponse._(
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
            r'ApiResponseExtraHoursResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
