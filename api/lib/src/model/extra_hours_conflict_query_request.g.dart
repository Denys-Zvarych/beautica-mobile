// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extra_hours_conflict_query_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ExtraHoursConflictQueryRequestModeEnum
    _$extraHoursConflictQueryRequestModeEnum_INTERVAL =
    const ExtraHoursConflictQueryRequestModeEnum._('INTERVAL');
const ExtraHoursConflictQueryRequestModeEnum
    _$extraHoursConflictQueryRequestModeEnum_EXPLICIT_TIMES =
    const ExtraHoursConflictQueryRequestModeEnum._('EXPLICIT_TIMES');
const ExtraHoursConflictQueryRequestModeEnum
    _$extraHoursConflictQueryRequestModeEnum_unknownDefaultOpenApi =
    const ExtraHoursConflictQueryRequestModeEnum._('unknownDefaultOpenApi');

ExtraHoursConflictQueryRequestModeEnum
    _$extraHoursConflictQueryRequestModeEnumValueOf(String name) {
  switch (name) {
    case 'INTERVAL':
      return _$extraHoursConflictQueryRequestModeEnum_INTERVAL;
    case 'EXPLICIT_TIMES':
      return _$extraHoursConflictQueryRequestModeEnum_EXPLICIT_TIMES;
    case 'unknownDefaultOpenApi':
      return _$extraHoursConflictQueryRequestModeEnum_unknownDefaultOpenApi;
    default:
      return _$extraHoursConflictQueryRequestModeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ExtraHoursConflictQueryRequestModeEnum>
    _$extraHoursConflictQueryRequestModeEnumValues = BuiltSet<
        ExtraHoursConflictQueryRequestModeEnum>(const <ExtraHoursConflictQueryRequestModeEnum>[
  _$extraHoursConflictQueryRequestModeEnum_INTERVAL,
  _$extraHoursConflictQueryRequestModeEnum_EXPLICIT_TIMES,
  _$extraHoursConflictQueryRequestModeEnum_unknownDefaultOpenApi,
]);

Serializer<ExtraHoursConflictQueryRequestModeEnum>
    _$extraHoursConflictQueryRequestModeEnumSerializer =
    _$ExtraHoursConflictQueryRequestModeEnumSerializer();

class _$ExtraHoursConflictQueryRequestModeEnumSerializer
    implements PrimitiveSerializer<ExtraHoursConflictQueryRequestModeEnum> {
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
  final Iterable<Type> types = const <Type>[
    ExtraHoursConflictQueryRequestModeEnum
  ];
  @override
  final String wireName = 'ExtraHoursConflictQueryRequestModeEnum';

  @override
  Object serialize(Serializers serializers,
          ExtraHoursConflictQueryRequestModeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ExtraHoursConflictQueryRequestModeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ExtraHoursConflictQueryRequestModeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ExtraHoursConflictQueryRequest extends ExtraHoursConflictQueryRequest {
  @override
  final Date date;
  @override
  final ExtraHoursConflictQueryRequestModeEnum? mode;
  @override
  final BuiltList<WorkIntervalDto>? intervals;
  @override
  final BuiltList<String>? times;
  @override
  final bool? modeConsistent;

  factory _$ExtraHoursConflictQueryRequest(
          [void Function(ExtraHoursConflictQueryRequestBuilder)? updates]) =>
      (ExtraHoursConflictQueryRequestBuilder()..update(updates))._build();

  _$ExtraHoursConflictQueryRequest._(
      {required this.date,
      this.mode,
      this.intervals,
      this.times,
      this.modeConsistent})
      : super._();
  @override
  ExtraHoursConflictQueryRequest rebuild(
          void Function(ExtraHoursConflictQueryRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ExtraHoursConflictQueryRequestBuilder toBuilder() =>
      ExtraHoursConflictQueryRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ExtraHoursConflictQueryRequest &&
        date == other.date &&
        mode == other.mode &&
        intervals == other.intervals &&
        times == other.times &&
        modeConsistent == other.modeConsistent;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, date.hashCode);
    _$hash = $jc(_$hash, mode.hashCode);
    _$hash = $jc(_$hash, intervals.hashCode);
    _$hash = $jc(_$hash, times.hashCode);
    _$hash = $jc(_$hash, modeConsistent.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ExtraHoursConflictQueryRequest')
          ..add('date', date)
          ..add('mode', mode)
          ..add('intervals', intervals)
          ..add('times', times)
          ..add('modeConsistent', modeConsistent))
        .toString();
  }
}

class ExtraHoursConflictQueryRequestBuilder
    implements
        Builder<ExtraHoursConflictQueryRequest,
            ExtraHoursConflictQueryRequestBuilder> {
  _$ExtraHoursConflictQueryRequest? _$v;

  Date? _date;
  Date? get date => _$this._date;
  set date(Date? date) => _$this._date = date;

  ExtraHoursConflictQueryRequestModeEnum? _mode;
  ExtraHoursConflictQueryRequestModeEnum? get mode => _$this._mode;
  set mode(ExtraHoursConflictQueryRequestModeEnum? mode) => _$this._mode = mode;

  ListBuilder<WorkIntervalDto>? _intervals;
  ListBuilder<WorkIntervalDto> get intervals =>
      _$this._intervals ??= ListBuilder<WorkIntervalDto>();
  set intervals(ListBuilder<WorkIntervalDto>? intervals) =>
      _$this._intervals = intervals;

  ListBuilder<String>? _times;
  ListBuilder<String> get times => _$this._times ??= ListBuilder<String>();
  set times(ListBuilder<String>? times) => _$this._times = times;

  bool? _modeConsistent;
  bool? get modeConsistent => _$this._modeConsistent;
  set modeConsistent(bool? modeConsistent) =>
      _$this._modeConsistent = modeConsistent;

  ExtraHoursConflictQueryRequestBuilder() {
    ExtraHoursConflictQueryRequest._defaults(this);
  }

  ExtraHoursConflictQueryRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _date = $v.date;
      _mode = $v.mode;
      _intervals = $v.intervals?.toBuilder();
      _times = $v.times?.toBuilder();
      _modeConsistent = $v.modeConsistent;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ExtraHoursConflictQueryRequest other) {
    _$v = other as _$ExtraHoursConflictQueryRequest;
  }

  @override
  void update(void Function(ExtraHoursConflictQueryRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ExtraHoursConflictQueryRequest build() => _build();

  _$ExtraHoursConflictQueryRequest _build() {
    _$ExtraHoursConflictQueryRequest _$result;
    try {
      _$result = _$v ??
          _$ExtraHoursConflictQueryRequest._(
            date: BuiltValueNullFieldError.checkNotNull(
                date, r'ExtraHoursConflictQueryRequest', 'date'),
            mode: mode,
            intervals: _intervals?.build(),
            times: _times?.build(),
            modeConsistent: modeConsistent,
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
            r'ExtraHoursConflictQueryRequest', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
