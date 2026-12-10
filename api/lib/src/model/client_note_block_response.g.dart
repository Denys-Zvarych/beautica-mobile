// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'client_note_block_response.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ClientNoteBlockResponse extends ClientNoteBlockResponse {
  @override
  final ClientNoteResponse? note;
  @override
  final ClientNoteResponse? latestNote;
  @override
  final int? notesCount;
  @override
  final bool? writable;

  factory _$ClientNoteBlockResponse(
          [void Function(ClientNoteBlockResponseBuilder)? updates]) =>
      (ClientNoteBlockResponseBuilder()..update(updates))._build();

  _$ClientNoteBlockResponse._(
      {this.note, this.latestNote, this.notesCount, this.writable})
      : super._();
  @override
  ClientNoteBlockResponse rebuild(
          void Function(ClientNoteBlockResponseBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ClientNoteBlockResponseBuilder toBuilder() =>
      ClientNoteBlockResponseBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ClientNoteBlockResponse &&
        note == other.note &&
        latestNote == other.latestNote &&
        notesCount == other.notesCount &&
        writable == other.writable;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, note.hashCode);
    _$hash = $jc(_$hash, latestNote.hashCode);
    _$hash = $jc(_$hash, notesCount.hashCode);
    _$hash = $jc(_$hash, writable.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ClientNoteBlockResponse')
          ..add('note', note)
          ..add('latestNote', latestNote)
          ..add('notesCount', notesCount)
          ..add('writable', writable))
        .toString();
  }
}

class ClientNoteBlockResponseBuilder
    implements
        Builder<ClientNoteBlockResponse, ClientNoteBlockResponseBuilder> {
  _$ClientNoteBlockResponse? _$v;

  ClientNoteResponseBuilder? _note;
  ClientNoteResponseBuilder get note =>
      _$this._note ??= ClientNoteResponseBuilder();
  set note(ClientNoteResponseBuilder? note) => _$this._note = note;

  ClientNoteResponseBuilder? _latestNote;
  ClientNoteResponseBuilder get latestNote =>
      _$this._latestNote ??= ClientNoteResponseBuilder();
  set latestNote(ClientNoteResponseBuilder? latestNote) =>
      _$this._latestNote = latestNote;

  int? _notesCount;
  int? get notesCount => _$this._notesCount;
  set notesCount(int? notesCount) => _$this._notesCount = notesCount;

  bool? _writable;
  bool? get writable => _$this._writable;
  set writable(bool? writable) => _$this._writable = writable;

  ClientNoteBlockResponseBuilder() {
    ClientNoteBlockResponse._defaults(this);
  }

  ClientNoteBlockResponseBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _note = $v.note?.toBuilder();
      _latestNote = $v.latestNote?.toBuilder();
      _notesCount = $v.notesCount;
      _writable = $v.writable;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ClientNoteBlockResponse other) {
    _$v = other as _$ClientNoteBlockResponse;
  }

  @override
  void update(void Function(ClientNoteBlockResponseBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ClientNoteBlockResponse build() => _build();

  _$ClientNoteBlockResponse _build() {
    _$ClientNoteBlockResponse _$result;
    try {
      _$result = _$v ??
          _$ClientNoteBlockResponse._(
            note: _note?.build(),
            latestNote: _latestNote?.build(),
            notesCount: notesCount,
            writable: writable,
          );
    } catch (_) {
      late String _$failedField;
      try {
        _$failedField = 'note';
        _note?.build();
        _$failedField = 'latestNote';
        _latestNote?.build();
      } catch (e) {
        throw BuiltValueNestedFieldError(
            r'ClientNoteBlockResponse', _$failedField, e.toString());
      }
      rethrow;
    }
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
