// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'schedule_error_envelope.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ScheduleErrorEnvelope extends ScheduleErrorEnvelope {
  @override
  final bool? success;
  @override
  final ScheduleErrorResponse? data;
  @override
  final String? message;

  factory _$ScheduleErrorEnvelope(
          [void Function(ScheduleErrorEnvelopeBuilder)? updates]) =>
      (ScheduleErrorEnvelopeBuilder()..update(updates))._build();

  _$ScheduleErrorEnvelope._({this.success, this.data, this.message})
      : super._();
  @override
  ScheduleErrorEnvelope rebuild(
          void Function(ScheduleErrorEnvelopeBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ScheduleErrorEnvelopeBuilder toBuilder() =>
      ScheduleErrorEnvelopeBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ScheduleErrorEnvelope &&
        success == other.success &&
        data == other.data &&
        message == other.message;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, success.hashCode);
    _$hash = $jc(_$hash, data.hashCode);
    _$hash = $jc(_$hash, message.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ScheduleErrorEnvelope')
          ..add('success', success)
          ..add('data', data)
          ..add('message', message))
        .toString();
  }
}

class ScheduleErrorEnvelopeBuilder
    implements Builder<ScheduleErrorEnvelope, ScheduleErrorEnvelopeBuilder> {
  _$ScheduleErrorEnvelope? _$v;

  bool? _success;
  bool? get success => _$this._success;
  set success(bool? success) => _$this._success = success;

  ScheduleErrorResponseBuilder? _data;
  ScheduleErrorResponseBuilder get data =>
      _$this._data ??= ScheduleErrorResponseBuilder();
  set data(ScheduleErrorResponseBuilder? data) => _$this._data = data;

  String? _message;
  String? get message => _$this._message;
  set message(String? message) => _$this._message = message;

  ScheduleErrorEnvelopeBuilder() {
    ScheduleErrorEnvelope._defaults(this);
  }

  ScheduleErrorEnvelopeBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _success = $v.success;
      _data = $v.data?.toBuilder();
      _message = $v.message;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ScheduleErrorEnvelope other) {
    _$v = other as _$ScheduleErrorEnvelope;
  }

  @override
  void update(void Function(ScheduleErrorEnvelopeBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ScheduleErrorEnvelope build() => _build();

  _$ScheduleErrorEnvelope _build() {
    _$ScheduleErrorEnvelope _$result;
    try {
      _$result = _$v ??
          _$ScheduleErrorEnvelope._(
            success: success,
            data: _data?.build(),
            message: message,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'data';
        _data?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'ScheduleErrorEnvelope', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
