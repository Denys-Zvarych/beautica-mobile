// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'extra_hours_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const ExtraHoursRequestModeEnum _$extraHoursRequestModeEnum_INTERVAL =
    const ExtraHoursRequestModeEnum._('INTERVAL');
const ExtraHoursRequestModeEnum _$extraHoursRequestModeEnum_EXPLICIT_TIMES =
    const ExtraHoursRequestModeEnum._('EXPLICIT_TIMES');
const ExtraHoursRequestModeEnum
    _$extraHoursRequestModeEnum_unknownDefaultOpenApi =
    const ExtraHoursRequestModeEnum._('unknownDefaultOpenApi');

ExtraHoursRequestModeEnum _$extraHoursRequestModeEnumValueOf(String name) {
  switch (name) {
    case 'INTERVAL':
      return _$extraHoursRequestModeEnum_INTERVAL;
    case 'EXPLICIT_TIMES':
      return _$extraHoursRequestModeEnum_EXPLICIT_TIMES;
    case 'unknownDefaultOpenApi':
      return _$extraHoursRequestModeEnum_unknownDefaultOpenApi;
    default:
      return _$extraHoursRequestModeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<ExtraHoursRequestModeEnum> _$extraHoursRequestModeEnumValues =
    BuiltSet<ExtraHoursRequestModeEnum>(const <ExtraHoursRequestModeEnum>[
  _$extraHoursRequestModeEnum_INTERVAL,
  _$extraHoursRequestModeEnum_EXPLICIT_TIMES,
  _$extraHoursRequestModeEnum_unknownDefaultOpenApi,
]);

Serializer<ExtraHoursRequestModeEnum> _$extraHoursRequestModeEnumSerializer =
    _$ExtraHoursRequestModeEnumSerializer();

class _$ExtraHoursRequestModeEnumSerializer
    implements PrimitiveSerializer<ExtraHoursRequestModeEnum> {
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
  final Iterable<Type> types = const <Type>[ExtraHoursRequestModeEnum];
  @override
  final String wireName = 'ExtraHoursRequestModeEnum';

  @override
  Object serialize(Serializers serializers, ExtraHoursRequestModeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  ExtraHoursRequestModeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      ExtraHoursRequestModeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$ExtraHoursRequest extends ExtraHoursRequest {
  @override
  final ExtraHoursRequestModeEnum mode;
  @override
  final BuiltList<WorkIntervalDto>? intervals;
  @override
  final BuiltList<String>? times;
  @override
  final bool? cancelOverlapping;
  @override
  final bool? modeConsistent;

  factory _$ExtraHoursRequest(
          [void Function(ExtraHoursRequestBuilder)? updates]) =>
      (ExtraHoursRequestBuilder()..update(updates))._build();

  _$ExtraHoursRequest._(
      {required this.mode,
      this.intervals,
      this.times,
      this.cancelOverlapping,
      this.modeConsistent})
      : super._();
  @override
  ExtraHoursRequest rebuild(void Function(ExtraHoursRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ExtraHoursRequestBuilder toBuilder() =>
      ExtraHoursRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ExtraHoursRequest &&
        mode == other.mode &&
        intervals == other.intervals &&
        times == other.times &&
        cancelOverlapping == other.cancelOverlapping &&
        modeConsistent == other.modeConsistent;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, mode.hashCode);
    _$hash = $jc(_$hash, intervals.hashCode);
    _$hash = $jc(_$hash, times.hashCode);
    _$hash = $jc(_$hash, cancelOverlapping.hashCode);
    _$hash = $jc(_$hash, modeConsistent.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ExtraHoursRequest')
          ..add('mode', mode)
          ..add('intervals', intervals)
          ..add('times', times)
          ..add('cancelOverlapping', cancelOverlapping)
          ..add('modeConsistent', modeConsistent))
        .toString();
  }
}

class ExtraHoursRequestBuilder
    implements Builder<ExtraHoursRequest, ExtraHoursRequestBuilder> {
  _$ExtraHoursRequest? _$v;

  ExtraHoursRequestModeEnum? _mode;
  ExtraHoursRequestModeEnum? get mode => _$this._mode;
  set mode(ExtraHoursRequestModeEnum? mode) => _$this._mode = mode;

  ListBuilder<WorkIntervalDto>? _intervals;
  ListBuilder<WorkIntervalDto> get intervals =>
      _$this._intervals ??= ListBuilder<WorkIntervalDto>();
  set intervals(ListBuilder<WorkIntervalDto>? intervals) =>
      _$this._intervals = intervals;

  ListBuilder<String>? _times;
  ListBuilder<String> get times => _$this._times ??= ListBuilder<String>();
  set times(ListBuilder<String>? times) => _$this._times = times;

  bool? _cancelOverlapping;
  bool? get cancelOverlapping => _$this._cancelOverlapping;
  set cancelOverlapping(bool? cancelOverlapping) =>
      _$this._cancelOverlapping = cancelOverlapping;

  bool? _modeConsistent;
  bool? get modeConsistent => _$this._modeConsistent;
  set modeConsistent(bool? modeConsistent) =>
      _$this._modeConsistent = modeConsistent;

  ExtraHoursRequestBuilder() {
    ExtraHoursRequest._defaults(this);
  }

  ExtraHoursRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _mode = $v.mode;
      _intervals = $v.intervals?.toBuilder();
      _times = $v.times?.toBuilder();
      _cancelOverlapping = $v.cancelOverlapping;
      _modeConsistent = $v.modeConsistent;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ExtraHoursRequest other) {
    _$v = other as _$ExtraHoursRequest;
  }

  @override
  void update(void Function(ExtraHoursRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ExtraHoursRequest build() => _build();

  _$ExtraHoursRequest _build() {
    _$ExtraHoursRequest _$result;
    try {
      _$result = _$v ??
          _$ExtraHoursRequest._(
            mode: BuiltValueNullFieldError.checkNotNull(
                mode, r'ExtraHoursRequest', 'mode'),
            intervals: _intervals?.build(),
            times: _times?.build(),
            cancelOverlapping: cancelOverlapping,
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
            r'ExtraHoursRequest', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
