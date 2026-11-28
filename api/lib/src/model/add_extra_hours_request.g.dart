// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'add_extra_hours_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const AddExtraHoursRequestModeEnum _$addExtraHoursRequestModeEnum_INTERVAL =
    const AddExtraHoursRequestModeEnum._('INTERVAL');
const AddExtraHoursRequestModeEnum
    _$addExtraHoursRequestModeEnum_EXPLICIT_TIMES =
    const AddExtraHoursRequestModeEnum._('EXPLICIT_TIMES');
const AddExtraHoursRequestModeEnum
    _$addExtraHoursRequestModeEnum_unknownDefaultOpenApi =
    const AddExtraHoursRequestModeEnum._('unknownDefaultOpenApi');

AddExtraHoursRequestModeEnum _$addExtraHoursRequestModeEnumValueOf(
    String name) {
  switch (name) {
    case 'INTERVAL':
      return _$addExtraHoursRequestModeEnum_INTERVAL;
    case 'EXPLICIT_TIMES':
      return _$addExtraHoursRequestModeEnum_EXPLICIT_TIMES;
    case 'unknownDefaultOpenApi':
      return _$addExtraHoursRequestModeEnum_unknownDefaultOpenApi;
    default:
      return _$addExtraHoursRequestModeEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<AddExtraHoursRequestModeEnum>
    _$addExtraHoursRequestModeEnumValues =
    BuiltSet<AddExtraHoursRequestModeEnum>(const <AddExtraHoursRequestModeEnum>[
  _$addExtraHoursRequestModeEnum_INTERVAL,
  _$addExtraHoursRequestModeEnum_EXPLICIT_TIMES,
  _$addExtraHoursRequestModeEnum_unknownDefaultOpenApi,
]);

Serializer<AddExtraHoursRequestModeEnum>
    _$addExtraHoursRequestModeEnumSerializer =
    _$AddExtraHoursRequestModeEnumSerializer();

class _$AddExtraHoursRequestModeEnumSerializer
    implements PrimitiveSerializer<AddExtraHoursRequestModeEnum> {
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
  final Iterable<Type> types = const <Type>[AddExtraHoursRequestModeEnum];
  @override
  final String wireName = 'AddExtraHoursRequestModeEnum';

  @override
  Object serialize(Serializers serializers, AddExtraHoursRequestModeEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  AddExtraHoursRequestModeEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      AddExtraHoursRequestModeEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$AddExtraHoursRequest extends AddExtraHoursRequest {
  @override
  final AddExtraHoursRequestModeEnum mode;
  @override
  final BuiltList<WorkIntervalDto>? intervals;
  @override
  final BuiltList<String>? times;
  @override
  final bool? modeConsistent;

  factory _$AddExtraHoursRequest(
          [void Function(AddExtraHoursRequestBuilder)? updates]) =>
      (AddExtraHoursRequestBuilder()..update(updates))._build();

  _$AddExtraHoursRequest._(
      {required this.mode, this.intervals, this.times, this.modeConsistent})
      : super._();
  @override
  AddExtraHoursRequest rebuild(
          void Function(AddExtraHoursRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  AddExtraHoursRequestBuilder toBuilder() =>
      AddExtraHoursRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is AddExtraHoursRequest &&
        mode == other.mode &&
        intervals == other.intervals &&
        times == other.times &&
        modeConsistent == other.modeConsistent;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, mode.hashCode);
    _$hash = $jc(_$hash, intervals.hashCode);
    _$hash = $jc(_$hash, times.hashCode);
    _$hash = $jc(_$hash, modeConsistent.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'AddExtraHoursRequest')
          ..add('mode', mode)
          ..add('intervals', intervals)
          ..add('times', times)
          ..add('modeConsistent', modeConsistent))
        .toString();
  }
}

class AddExtraHoursRequestBuilder
    implements Builder<AddExtraHoursRequest, AddExtraHoursRequestBuilder> {
  _$AddExtraHoursRequest? _$v;

  AddExtraHoursRequestModeEnum? _mode;
  AddExtraHoursRequestModeEnum? get mode => _$this._mode;
  set mode(AddExtraHoursRequestModeEnum? mode) => _$this._mode = mode;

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

  AddExtraHoursRequestBuilder() {
    AddExtraHoursRequest._defaults(this);
  }

  AddExtraHoursRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _mode = $v.mode;
      _intervals = $v.intervals?.toBuilder();
      _times = $v.times?.toBuilder();
      _modeConsistent = $v.modeConsistent;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(AddExtraHoursRequest other) {
    _$v = other as _$AddExtraHoursRequest;
  }

  @override
  void update(void Function(AddExtraHoursRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  AddExtraHoursRequest build() => _build();

  _$AddExtraHoursRequest _build() {
    _$AddExtraHoursRequest _$result;
    try {
      _$result = _$v ??
          _$AddExtraHoursRequest._(
            mode: BuiltValueNullFieldError.checkNotNull(
                mode, r'AddExtraHoursRequest', 'mode'),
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
            r'AddExtraHoursRequest', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
