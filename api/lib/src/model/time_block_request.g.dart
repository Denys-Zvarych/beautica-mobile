// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'time_block_request.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$TimeBlockRequest extends TimeBlockRequest {
  @override
  final DateTime startsAt;
  @override
  final DateTime endsAt;
  @override
  final String description;

  factory _$TimeBlockRequest(
          [void Function(TimeBlockRequestBuilder)? updates]) =>
      (TimeBlockRequestBuilder()..update(updates))._build();

  _$TimeBlockRequest._(
      {required this.startsAt, required this.endsAt, required this.description})
      : super._();
  @override
  TimeBlockRequest rebuild(void Function(TimeBlockRequestBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  TimeBlockRequestBuilder toBuilder() =>
      TimeBlockRequestBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is TimeBlockRequest &&
        startsAt == other.startsAt &&
        endsAt == other.endsAt &&
        description == other.description;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, startsAt.hashCode);
    _$hash = $jc(_$hash, endsAt.hashCode);
    _$hash = $jc(_$hash, description.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'TimeBlockRequest')
          ..add('startsAt', startsAt)
          ..add('endsAt', endsAt)
          ..add('description', description))
        .toString();
  }
}

class TimeBlockRequestBuilder
    implements Builder<TimeBlockRequest, TimeBlockRequestBuilder> {
  _$TimeBlockRequest? _$v;

  DateTime? _startsAt;
  DateTime? get startsAt => _$this._startsAt;
  set startsAt(DateTime? startsAt) => _$this._startsAt = startsAt;

  DateTime? _endsAt;
  DateTime? get endsAt => _$this._endsAt;
  set endsAt(DateTime? endsAt) => _$this._endsAt = endsAt;

  String? _description;
  String? get description => _$this._description;
  set description(String? description) => _$this._description = description;

  TimeBlockRequestBuilder() {
    TimeBlockRequest._defaults(this);
  }

  TimeBlockRequestBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _startsAt = $v.startsAt;
      _endsAt = $v.endsAt;
      _description = $v.description;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(TimeBlockRequest other) {
    _$v = other as _$TimeBlockRequest;
  }

  @override
  void update(void Function(TimeBlockRequestBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  TimeBlockRequest build() => _build();

  _$TimeBlockRequest _build() {
    final _$result = _$v ??
        _$TimeBlockRequest._(
          startsAt: BuiltValueNullFieldError.checkNotNull(
              startsAt, r'TimeBlockRequest', 'startsAt'),
          endsAt: BuiltValueNullFieldError.checkNotNull(
              endsAt, r'TimeBlockRequest', 'endsAt'),
          description: BuiltValueNullFieldError.checkNotNull(
              description, r'TimeBlockRequest', 'description'),
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
