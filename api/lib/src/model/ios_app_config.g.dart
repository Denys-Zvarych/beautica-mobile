// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'ios_app_config.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$IosAppConfig extends IosAppConfig {
  @override
  final int minBuildNumber;
  @override
  final int latestBuildNumber;
  @override
  final String storeUrl;

  factory _$IosAppConfig([void Function(IosAppConfigBuilder)? updates]) =>
      (IosAppConfigBuilder()..update(updates))._build();

  _$IosAppConfig._(
      {required this.minBuildNumber,
      required this.latestBuildNumber,
      required this.storeUrl})
      : super._();
  @override
  IosAppConfig rebuild(void Function(IosAppConfigBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  IosAppConfigBuilder toBuilder() => IosAppConfigBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is IosAppConfig &&
        minBuildNumber == other.minBuildNumber &&
        latestBuildNumber == other.latestBuildNumber &&
        storeUrl == other.storeUrl;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, minBuildNumber.hashCode);
    _$hash = $jc(_$hash, latestBuildNumber.hashCode);
    _$hash = $jc(_$hash, storeUrl.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'IosAppConfig')
          ..add('minBuildNumber', minBuildNumber)
          ..add('latestBuildNumber', latestBuildNumber)
          ..add('storeUrl', storeUrl))
        .toString();
  }
}

class IosAppConfigBuilder
    implements Builder<IosAppConfig, IosAppConfigBuilder> {
  _$IosAppConfig? _$v;

  int? _minBuildNumber;
  int? get minBuildNumber => _$this._minBuildNumber;
  set minBuildNumber(int? minBuildNumber) =>
      _$this._minBuildNumber = minBuildNumber;

  int? _latestBuildNumber;
  int? get latestBuildNumber => _$this._latestBuildNumber;
  set latestBuildNumber(int? latestBuildNumber) =>
      _$this._latestBuildNumber = latestBuildNumber;

  String? _storeUrl;
  String? get storeUrl => _$this._storeUrl;
  set storeUrl(String? storeUrl) => _$this._storeUrl = storeUrl;

  IosAppConfigBuilder() {
    IosAppConfig._defaults(this);
  }

  IosAppConfigBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _minBuildNumber = $v.minBuildNumber;
      _latestBuildNumber = $v.latestBuildNumber;
      _storeUrl = $v.storeUrl;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(IosAppConfig other) {
    _$v = other as _$IosAppConfig;
  }

  @override
  void update(void Function(IosAppConfigBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  IosAppConfig build() => _build();

  _$IosAppConfig _build() {
    final _$result = _$v ??
        _$IosAppConfig._(
          minBuildNumber: BuiltValueNullFieldError.checkNotNull(
              minBuildNumber, r'IosAppConfig', 'minBuildNumber'),
          latestBuildNumber: BuiltValueNullFieldError.checkNotNull(
              latestBuildNumber, r'IosAppConfig', 'latestBuildNumber'),
          storeUrl: BuiltValueNullFieldError.checkNotNull(
              storeUrl, r'IosAppConfig', 'storeUrl'),
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
