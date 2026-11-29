// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extra_hours_dto.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ExtraHoursDtoModeEnum _$extraHoursDtoModeEnum_INTERVAL =
    const ExtraHoursDtoModeEnum._('INTERVAL');
const ExtraHoursDtoModeEnum _$extraHoursDtoModeEnum_EXPLICIT_TIMES =
    const ExtraHoursDtoModeEnum._('EXPLICIT_TIMES');
const ExtraHoursDtoModeEnum _$extraHoursDtoModeEnum_unknownDefaultOpenApi =
    const ExtraHoursDtoModeEnum._('unknownDefaultOpenApi');

ExtraHoursDtoModeEnum _$extraHoursDtoModeEnumValueOf(String name) {
  switch (name) {
    case 'INTERVAL':
      return _$extraHoursDtoModeEnum_INTERVAL;
    case 'EXPLICIT_TIMES':
      return _$extraHoursDtoModeEnum_EXPLICIT_TIMES;
    case 'unknownDefaultOpenApi':
      return _$extraHoursDtoModeEnum_unknownDefaultOpenApi;
    default:
      return _$extraHoursDtoModeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ExtraHoursDtoModeEnum> _$extraHoursDtoModeEnumValues =
    BuiltSet<ExtraHoursDtoModeEnum>(const <ExtraHoursDtoModeEnum>[
  _$extraHoursDtoModeEnum_INTERVAL,
  _$extraHoursDtoModeEnum_EXPLICIT_TIMES,
  _$extraHoursDtoModeEnum_unknownDefaultOpenApi,
]);

Serializer<ExtraHoursDtoModeEnum> _$extraHoursDtoModeEnumSerializer =
    _$ExtraHoursDtoModeEnumSerializer();

class _$ExtraHoursDtoModeEnumSerializer
    implements PrimitiveSerializer<ExtraHoursDtoModeEnum> {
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
  final Iterable<Type> types = const <Type>[ExtraHoursDtoModeEnum];
  @override
  final String wireName = 'ExtraHoursDtoModeEnum';

  @override
  Object serialize(Serializers serializers, ExtraHoursDtoModeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ExtraHoursDtoModeEnum deserialize(Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ExtraHoursDtoModeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ExtraHoursDto extends ExtraHoursDto {
  @override
  final ExtraHoursDtoModeEnum? mode;
  @override
  final BuiltList<WorkIntervalDto>? intervals;
  @override
  final BuiltList<String>? times;
  @override
  final bool? empty;

  factory _$ExtraHoursDto([void Function(ExtraHoursDtoBuilder)? updates]) =>
      (ExtraHoursDtoBuilder()..update(updates))._build();

  _$ExtraHoursDto._({this.mode, this.intervals, this.times, this.empty})
      : super._();
  @override
  ExtraHoursDto rebuild(void Function(ExtraHoursDtoBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ExtraHoursDtoBuilder toBuilder() => ExtraHoursDtoBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ExtraHoursDto &&
        mode == other.mode &&
        intervals == other.intervals &&
        times == other.times &&
        empty == other.empty;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, mode.hashCode);
    _$hash = $jc(_$hash, intervals.hashCode);
    _$hash = $jc(_$hash, times.hashCode);
    _$hash = $jc(_$hash, empty.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ExtraHoursDto')
          ..add('mode', mode)
          ..add('intervals', intervals)
          ..add('times', times)
          ..add('empty', empty))
        .toString();
  }
}

class ExtraHoursDtoBuilder
    implements Builder<ExtraHoursDto, ExtraHoursDtoBuilder> {
  _$ExtraHoursDto? _$v;

  ExtraHoursDtoModeEnum? _mode;
  ExtraHoursDtoModeEnum? get mode => _$this._mode;
  set mode(ExtraHoursDtoModeEnum? mode) => _$this._mode = mode;

  ListBuilder<WorkIntervalDto>? _intervals;
  ListBuilder<WorkIntervalDto> get intervals =>
      _$this._intervals ??= ListBuilder<WorkIntervalDto>();
  set intervals(ListBuilder<WorkIntervalDto>? intervals) =>
      _$this._intervals = intervals;

  ListBuilder<String>? _times;
  ListBuilder<String> get times => _$this._times ??= ListBuilder<String>();
  set times(ListBuilder<String>? times) => _$this._times = times;

  bool? _empty;
  bool? get empty => _$this._empty;
  set empty(bool? empty) => _$this._empty = empty;

  ExtraHoursDtoBuilder() {
    ExtraHoursDto._defaults(this);
  }

  ExtraHoursDtoBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _mode = $v.mode;
      _intervals = $v.intervals?.toBuilder();
      _times = $v.times?.toBuilder();
      _empty = $v.empty;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ExtraHoursDto other) {
    _$v = other as _$ExtraHoursDto;
  }

  @override
  void update(void Function(ExtraHoursDtoBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ExtraHoursDto build() => _build();

  _$ExtraHoursDto _build() {
    _$ExtraHoursDto _$result;
    try {
      _$result = _$v ??
          _$ExtraHoursDto._(
            mode: mode,
            intervals: _intervals?.build(),
            times: _times?.build(),
            empty: empty,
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
            r'ExtraHoursDto', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
