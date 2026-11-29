// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extra_hours_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ExtraHoursResponseModeEnum _$extraHoursResponseModeEnum_INTERVAL =
    const ExtraHoursResponseModeEnum._('INTERVAL');
const ExtraHoursResponseModeEnum _$extraHoursResponseModeEnum_EXPLICIT_TIMES =
    const ExtraHoursResponseModeEnum._('EXPLICIT_TIMES');
const ExtraHoursResponseModeEnum
    _$extraHoursResponseModeEnum_unknownDefaultOpenApi =
    const ExtraHoursResponseModeEnum._('unknownDefaultOpenApi');

ExtraHoursResponseModeEnum _$extraHoursResponseModeEnumValueOf(String name) {
  switch (name) {
    case 'INTERVAL':
      return _$extraHoursResponseModeEnum_INTERVAL;
    case 'EXPLICIT_TIMES':
      return _$extraHoursResponseModeEnum_EXPLICIT_TIMES;
    case 'unknownDefaultOpenApi':
      return _$extraHoursResponseModeEnum_unknownDefaultOpenApi;
    default:
      return _$extraHoursResponseModeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ExtraHoursResponseModeEnum> _$extraHoursResponseModeEnumValues =
    BuiltSet<ExtraHoursResponseModeEnum>(const <ExtraHoursResponseModeEnum>[
  _$extraHoursResponseModeEnum_INTERVAL,
  _$extraHoursResponseModeEnum_EXPLICIT_TIMES,
  _$extraHoursResponseModeEnum_unknownDefaultOpenApi,
]);

Serializer<ExtraHoursResponseModeEnum> _$extraHoursResponseModeEnumSerializer =
    _$ExtraHoursResponseModeEnumSerializer();

class _$ExtraHoursResponseModeEnumSerializer
    implements PrimitiveSerializer<ExtraHoursResponseModeEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'INTERVAL': 'INTERVAL',
    'EXPLICIT_TIMES': 'EXPLICIT_TIMES',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'INTERVAL': 'INTERVAL',
    'EXPLICIT_TIMES': 'EXPLICIT_TIMES',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[ExtraHoursResponseModeEnum];
  @override
  final String wireName = 'ExtraHoursResponseModeEnum';

  @override
  Object serialize(Serializers serializers, ExtraHoursResponseModeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ExtraHoursResponseModeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ExtraHoursResponseModeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ExtraHoursResponse extends ExtraHoursResponse {
  @override
  final Date? date;
  @override
  final ExtraHoursResponseModeEnum? mode;
  @override
  final BuiltList<WorkIntervalDto>? intervals;
  @override
  final BuiltList<String>? times;

  factory _$ExtraHoursResponse(
          [void Function(ExtraHoursResponseBuilder)? updates]) =>
      (ExtraHoursResponseBuilder()..update(updates))._build();

  _$ExtraHoursResponse._({this.date, this.mode, this.intervals, this.times})
      : super._();
  @override
  ExtraHoursResponse rebuild(
          void Function(ExtraHoursResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ExtraHoursResponseBuilder toBuilder() =>
      ExtraHoursResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ExtraHoursResponse &&
        date == other.date &&
        mode == other.mode &&
        intervals == other.intervals &&
        times == other.times;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, date.hashCode);
    _$hash = $jc(_$hash, mode.hashCode);
    _$hash = $jc(_$hash, intervals.hashCode);
    _$hash = $jc(_$hash, times.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ExtraHoursResponse')
          ..add('date', date)
          ..add('mode', mode)
          ..add('intervals', intervals)
          ..add('times', times))
        .toString();
  }
}

class ExtraHoursResponseBuilder
    implements Builder<ExtraHoursResponse, ExtraHoursResponseBuilder> {
  _$ExtraHoursResponse? _$v;

  Date? _date;
  Date? get date => _$this._date;
  set date(Date? date) => _$this._date = date;

  ExtraHoursResponseModeEnum? _mode;
  ExtraHoursResponseModeEnum? get mode => _$this._mode;
  set mode(ExtraHoursResponseModeEnum? mode) => _$this._mode = mode;

  ListBuilder<WorkIntervalDto>? _intervals;
  ListBuilder<WorkIntervalDto> get intervals =>
      _$this._intervals ??= ListBuilder<WorkIntervalDto>();
  set intervals(ListBuilder<WorkIntervalDto>? intervals) =>
      _$this._intervals = intervals;

  ListBuilder<String>? _times;
  ListBuilder<String> get times => _$this._times ??= ListBuilder<String>();
  set times(ListBuilder<String>? times) => _$this._times = times;

  ExtraHoursResponseBuilder() {
    ExtraHoursResponse._defaults(this);
  }

  ExtraHoursResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _date = $v.date;
      _mode = $v.mode;
      _intervals = $v.intervals?.toBuilder();
      _times = $v.times?.toBuilder();
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ExtraHoursResponse other) {
    _$v = other as _$ExtraHoursResponse;
  }

  @override
  void update(void Function(ExtraHoursResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ExtraHoursResponse build() => _build();

  _$ExtraHoursResponse _build() {
    _$ExtraHoursResponse _$result;
    try {
      _$result = _$v ??
          _$ExtraHoursResponse._(
            date: date,
            mode: mode,
            intervals: _intervals?.build(),
            times: _times?.build(),
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'intervals';
        _intervals?.build();
        _$failedField = 'times';
        _times?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'ExtraHoursResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
