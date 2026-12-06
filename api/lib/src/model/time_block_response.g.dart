// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'time_block_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$TimeBlockResponse extends TimeBlockResponse {
  @override
  final String? id;
  @override
  final DateTime? startsAt;
  @override
  final DateTime? endsAt;
  @override
  final String? description;

  factory _$TimeBlockResponse(
          [void Function(TimeBlockResponseBuilder)? updates]) =>
      (TimeBlockResponseBuilder()..update(updates))._build();

  _$TimeBlockResponse._({this.id, this.startsAt, this.endsAt, this.description})
      : super._();
  @override
  TimeBlockResponse rebuild(void Function(TimeBlockResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  TimeBlockResponseBuilder toBuilder() =>
      TimeBlockResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is TimeBlockResponse &&
        id == other.id &&
        startsAt == other.startsAt &&
        endsAt == other.endsAt &&
        description == other.description;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, id.hashCode);
    _$hash = $jc(_$hash, startsAt.hashCode);
    _$hash = $jc(_$hash, endsAt.hashCode);
    _$hash = $jc(_$hash, description.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'TimeBlockResponse')
          ..add('id', id)
          ..add('startsAt', startsAt)
          ..add('endsAt', endsAt)
          ..add('description', description))
        .toString();
  }
}

class TimeBlockResponseBuilder
    implements Builder<TimeBlockResponse, TimeBlockResponseBuilder> {
  _$TimeBlockResponse? _$v;

  String? _id;
  String? get id => _$this._id;
  set id(String? id) => _$this._id = id;

  DateTime? _startsAt;
  DateTime? get startsAt => _$this._startsAt;
  set startsAt(DateTime? startsAt) => _$this._startsAt = startsAt;

  DateTime? _endsAt;
  DateTime? get endsAt => _$this._endsAt;
  set endsAt(DateTime? endsAt) => _$this._endsAt = endsAt;

  String? _description;
  String? get description => _$this._description;
  set description(String? description) => _$this._description = description;

  TimeBlockResponseBuilder() {
    TimeBlockResponse._defaults(this);
  }

  TimeBlockResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _id = $v.id;
      _startsAt = $v.startsAt;
      _endsAt = $v.endsAt;
      _description = $v.description;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(TimeBlockResponse other) {
    _$v = other as _$TimeBlockResponse;
  }

  @override
  void update(void Function(TimeBlockResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  TimeBlockResponse build() => _build();

  _$TimeBlockResponse _build() {
    final _$result = _$v ??
        _$TimeBlockResponse._(
          id: id,
          startsAt: startsAt,
          endsAt: endsAt,
          description: description,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
