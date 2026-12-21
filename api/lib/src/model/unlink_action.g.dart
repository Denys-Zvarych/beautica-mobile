// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'unlink_action.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

const UnlinkActionProviderEnum _$unlinkActionProviderEnum_GOOGLE =
    const UnlinkActionProviderEnum._('GOOGLE');
const UnlinkActionProviderEnum _$unlinkActionProviderEnum_APPLE =
    const UnlinkActionProviderEnum._('APPLE');
const UnlinkActionProviderEnum
    _$unlinkActionProviderEnum_unknownDefaultOpenApi =
    const UnlinkActionProviderEnum._('unknownDefaultOpenApi');

UnlinkActionProviderEnum _$unlinkActionProviderEnumValueOf(String name) {
  switch (name) {
    case 'GOOGLE':
      return _$unlinkActionProviderEnum_GOOGLE;
    case 'APPLE':
      return _$unlinkActionProviderEnum_APPLE;
    case 'unknownDefaultOpenApi':
      return _$unlinkActionProviderEnum_unknownDefaultOpenApi;
    default:
      return _$unlinkActionProviderEnum_unknownDefaultOpenApi;
  }
}

final BuiltSet<UnlinkActionProviderEnum> _$unlinkActionProviderEnumValues =
    BuiltSet<UnlinkActionProviderEnum>(const <UnlinkActionProviderEnum>[
  _$unlinkActionProviderEnum_GOOGLE,
  _$unlinkActionProviderEnum_APPLE,
  _$unlinkActionProviderEnum_unknownDefaultOpenApi,
]);

Serializer<UnlinkActionProviderEnum> _$unlinkActionProviderEnumSerializer =
    _$UnlinkActionProviderEnumSerializer();

class _$UnlinkActionProviderEnumSerializer
    implements PrimitiveSerializer<UnlinkActionProviderEnum> {
  static const Map<String, Object> _toWire = const <String, Object>{
    'GOOGLE': 'GOOGLE',
    'APPLE': 'APPLE',
    'unknownDefaultOpenApi': 'unknown_default_open_api',
  };
  static const Map<Object, String> _fromWire = const <Object, String>{
    'GOOGLE': 'GOOGLE',
    'APPLE': 'APPLE',
    'unknown_default_open_api': 'unknownDefaultOpenApi',
  };

  @override
  final Iterable<Type> types = const <Type>[UnlinkActionProviderEnum];
  @override
  final String wireName = 'UnlinkActionProviderEnum';

  @override
  Object serialize(Serializers serializers, UnlinkActionProviderEnum object,
          {FullType specifiedType = FullType.unspecified}) =>
      _toWire[object.name] ?? object.name;

  @override
  UnlinkActionProviderEnum deserialize(
          Serializers serializers, Object serialized,
          {FullType specifiedType = FullType.unspecified}) =>
      UnlinkActionProviderEnum.valueOf(
          _fromWire[serialized] ?? (serialized is String ? serialized : ''));
}

class _$UnlinkAction extends UnlinkAction {
  @override
  final UnlinkActionProviderEnum provider;
  @override
  final String? maskedEmail;
  @override
  final String path;

  factory _$UnlinkAction([void Function(UnlinkActionBuilder)? updates]) =>
      (UnlinkActionBuilder()..update(updates))._build();

  _$UnlinkAction._(
      {required this.provider, this.maskedEmail, required this.path})
      : super._();
  @override
  UnlinkAction rebuild(void Function(UnlinkActionBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  UnlinkActionBuilder toBuilder() => UnlinkActionBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is UnlinkAction &&
        provider == other.provider &&
        maskedEmail == other.maskedEmail &&
        path == other.path;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, provider.hashCode);
    _$hash = $jc(_$hash, maskedEmail.hashCode);
    _$hash = $jc(_$hash, path.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'UnlinkAction')
          ..add('provider', provider)
          ..add('maskedEmail', maskedEmail)
          ..add('path', path))
        .toString();
  }
}

class UnlinkActionBuilder
    implements Builder<UnlinkAction, UnlinkActionBuilder> {
  _$UnlinkAction? _$v;

  UnlinkActionProviderEnum? _provider;
  UnlinkActionProviderEnum? get provider => _$this._provider;
  set provider(UnlinkActionProviderEnum? provider) =>
      _$this._provider = provider;

  String? _maskedEmail;
  String? get maskedEmail => _$this._maskedEmail;
  set maskedEmail(String? maskedEmail) => _$this._maskedEmail = maskedEmail;

  String? _path;
  String? get path => _$this._path;
  set path(String? path) => _$this._path = path;

  UnlinkActionBuilder() {
    UnlinkAction._defaults(this);
  }

  UnlinkActionBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _provider = $v.provider;
      _maskedEmail = $v.maskedEmail;
      _path = $v.path;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(UnlinkAction other) {
    _$v = other as _$UnlinkAction;
  }

  @override
  void update(void Function(UnlinkActionBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  UnlinkAction build() => _build();

  _$UnlinkAction _build() {
    final _$result = _$v ??
        _$UnlinkAction._(
          provider: BuiltValueNullFieldError.checkNotNull(
              provider, r'UnlinkAction', 'provider'),
          maskedEmail: maskedEmail,
          path: BuiltValueNullFieldError.checkNotNull(
              path, r'UnlinkAction', 'path'),
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
