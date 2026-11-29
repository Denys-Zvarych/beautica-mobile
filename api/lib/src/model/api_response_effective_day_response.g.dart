// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'api_response_effective_day_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ApiResponseEffectiveDayResponse
    extends ApiResponseEffectiveDayResponse {
  @override
  final bool? success;
  @override
  final EffectiveDayResponse? data;
  @override
  final String? message;
  @override
  final BuiltMap<String, String>? errors;
  @override
  final String? requestId;

  factory _$ApiResponseEffectiveDayResponse(
          [void Function(ApiResponseEffectiveDayResponseBuilder)? updates]) =>
      (ApiResponseEffectiveDayResponseBuilder()..update(updates))._build();

  _$ApiResponseEffectiveDayResponse._(
      {this.success, this.data, this.message, this.errors, this.requestId})
      : super._();
  @override
  ApiResponseEffectiveDayResponse rebuild(
          void Function(ApiResponseEffectiveDayResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ApiResponseEffectiveDayResponseBuilder toBuilder() =>
      ApiResponseEffectiveDayResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ApiResponseEffectiveDayResponse &&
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
    return (newBuiltValueToStringHelper(r'ApiResponseEffectiveDayResponse')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message)
          ..add('errors', errors)
          ..add('requestId', requestId))
        .toString();
  }
}

class ApiResponseEffectiveDayResponseBuilder
    implements
        Builder<ApiResponseEffectiveDayResponse,
            ApiResponseEffectiveDayResponseBuilder> {
  _$ApiResponseEffectiveDayResponse? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  EffectiveDayResponseBuilder? _data;
  EffectiveDayResponseBuilder get data =>
      _$this._data ??= EffectiveDayResponseBuilder();
  set data(EffectiveDayResponseBuilder? data) => _$this._data = data;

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

  ApiResponseEffectiveDayResponseBuilder() {
    ApiResponseEffectiveDayResponse._defaults(this);
  }

  ApiResponseEffectiveDayResponseBuilder get _$this {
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
  void replace(ApiResponseEffectiveDayResponse other) {
    _$v = other as _$ApiResponseEffectiveDayResponse;
  }

  @override
  void update(void Function(ApiResponseEffectiveDayResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ApiResponseEffectiveDayResponse build() => _build();

  _$ApiResponseEffectiveDayResponse _build() {
    _$ApiResponseEffectiveDayResponse _$result;
    try {
      _$result = _$v ??
          _$ApiResponseEffectiveDayResponse._(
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
            r'ApiResponseEffectiveDayResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
