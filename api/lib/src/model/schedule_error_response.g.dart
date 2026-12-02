// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'schedule_error_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ScheduleErrorResponseCodeEnum
    _$scheduleErrorResponseCodeEnum_WINDOW_OVERLAP =
    const ScheduleErrorResponseCodeEnum._('WINDOW_OVERLAP');
const ScheduleErrorResponseCodeEnum
    _$scheduleErrorResponseCodeEnum_RANGE_START_PAST =
    const ScheduleErrorResponseCodeEnum._('RANGE_START_PAST');
const ScheduleErrorResponseCodeEnum
    _$scheduleErrorResponseCodeEnum_RANGE_END_TOO_FAR =
    const ScheduleErrorResponseCodeEnum._('RANGE_END_TOO_FAR');
const ScheduleErrorResponseCodeEnum
    _$scheduleErrorResponseCodeEnum_RANGE_INVERTED =
    const ScheduleErrorResponseCodeEnum._('RANGE_INVERTED');
const ScheduleErrorResponseCodeEnum
    _$scheduleErrorResponseCodeEnum_DAY_INVALID =
    const ScheduleErrorResponseCodeEnum._('DAY_INVALID');
const ScheduleErrorResponseCodeEnum
    _$scheduleErrorResponseCodeEnum_unknownDefaultOpenApi =
    const ScheduleErrorResponseCodeEnum._('unknownDefaultOpenApi');

ScheduleErrorResponseCodeEnum _$scheduleErrorResponseCodeEnumValueOf(
    String name) {
  switch (name) {
    case 'WINDOW_OVERLAP':
      return _$scheduleErrorResponseCodeEnum_WINDOW_OVERLAP;
    case 'RANGE_START_PAST':
      return _$scheduleErrorResponseCodeEnum_RANGE_START_PAST;
    case 'RANGE_END_TOO_FAR':
      return _$scheduleErrorResponseCodeEnum_RANGE_END_TOO_FAR;
    case 'RANGE_INVERTED':
      return _$scheduleErrorResponseCodeEnum_RANGE_INVERTED;
    case 'DAY_INVALID':
      return _$scheduleErrorResponseCodeEnum_DAY_INVALID;
    case 'unknownDefaultOpenApi':
      return _$scheduleErrorResponseCodeEnum_unknownDefaultOpenApi;
    default:
      return _$scheduleErrorResponseCodeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ScheduleErrorResponseCodeEnum>
    _$scheduleErrorResponseCodeEnumValues = BuiltSet<
        ScheduleErrorResponseCodeEnum>(const <ScheduleErrorResponseCodeEnum>[
  _$scheduleErrorResponseCodeEnum_WINDOW_OVERLAP,
  _$scheduleErrorResponseCodeEnum_RANGE_START_PAST,
  _$scheduleErrorResponseCodeEnum_RANGE_END_TOO_FAR,
  _$scheduleErrorResponseCodeEnum_RANGE_INVERTED,
  _$scheduleErrorResponseCodeEnum_DAY_INVALID,
  _$scheduleErrorResponseCodeEnum_unknownDefaultOpenApi,
]);

Serializer<ScheduleErrorResponseCodeEnum>
    _$scheduleErrorResponseCodeEnumSerializer =
    _$ScheduleErrorResponseCodeEnumSerializer();

class _$ScheduleErrorResponseCodeEnumSerializer
    implements PrimitiveSerializer<ScheduleErrorResponseCodeEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'WINDOW_OVERLAP': 'SCHEDULE_WINDOW_OVERLAP',
    'RANGE_START_PAST': 'SCHEDULE_RANGE_START_PAST',
    'RANGE_END_TOO_FAR': 'SCHEDULE_RANGE_END_TOO_FAR',
    'RANGE_INVERTED': 'SCHEDULE_RANGE_INVERTED',
    'DAY_INVALID': 'SCHEDULE_DAY_INVALID',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'SCHEDULE_WINDOW_OVERLAP': 'WINDOW_OVERLAP',
    'SCHEDULE_RANGE_START_PAST': 'RANGE_START_PAST',
    'SCHEDULE_RANGE_END_TOO_FAR': 'RANGE_END_TOO_FAR',
    'SCHEDULE_RANGE_INVERTED': 'RANGE_INVERTED',
    'SCHEDULE_DAY_INVALID': 'DAY_INVALID',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[ScheduleErrorResponseCodeEnum];
  @override
  final String wireName = 'ScheduleErrorResponseCodeEnum';

  @override
  Object serialize(
          Serializers serializers, ScheduleErrorResponseCodeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ScheduleErrorResponseCodeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ScheduleErrorResponseCodeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ScheduleErrorResponse extends ScheduleErrorResponse {
  @override
  final ScheduleErrorResponseCodeEnum? code;

  factory _$ScheduleErrorResponse(
          [void Function(ScheduleErrorResponseBuilder)? updates]) =>
      (ScheduleErrorResponseBuilder()..update(updates))._build();

  _$ScheduleErrorResponse._({this.code}) : super._();
  @override
  ScheduleErrorResponse rebuild(
          void Function(ScheduleErrorResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ScheduleErrorResponseBuilder toBuilder() =>
      ScheduleErrorResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ScheduleErrorResponse && code == other.code;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, code.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ScheduleErrorResponse')
          ..add('code', code))
        .toString();
  }
}

class ScheduleErrorResponseBuilder
    implements Builder<ScheduleErrorResponse, ScheduleErrorResponseBuilder> {
  _$ScheduleErrorResponse? _$v;

  ScheduleErrorResponseCodeEnum? _code;
  ScheduleErrorResponseCodeEnum? get code => _$this._code;
  set code(ScheduleErrorResponseCodeEnum? code) => _$this._code = code;

  ScheduleErrorResponseBuilder() {
    ScheduleErrorResponse._defaults(this);
  }

  ScheduleErrorResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _code = $v.code;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ScheduleErrorResponse other) {
    _$v = other as _$ScheduleErrorResponse;
  }

  @override
  void update(void Function(ScheduleErrorResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ScheduleErrorResponse build() => _build();

  _$ScheduleErrorResponse _build() {
    final _$result = _$v ??
        _$ScheduleErrorResponse._(
          code: code,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
