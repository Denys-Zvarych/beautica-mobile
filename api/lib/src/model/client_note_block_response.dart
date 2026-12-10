//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:beautica_api/src/model/client_note_response.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'client_note_block_response.g.dart';

/// ClientNoteBlockResponse
///
/// Properties:
/// * [note]
/// * [latestNote]
/// * [notesCount]
/// * [writable]
@BuiltValue()
abstract class ClientNoteBlockResponse
    implements Built<ClientNoteBlockResponse, ClientNoteBlockResponseBuilder> {
  @BuiltValueField(wireName: r'note')
  ClientNoteResponse? get note;

  @BuiltValueField(wireName: r'latestNote')
  ClientNoteResponse? get latestNote;

  @BuiltValueField(wireName: r'notesCount')
  int? get notesCount;

  @BuiltValueField(wireName: r'writable')
  bool? get writable;

  ClientNoteBlockResponse._();

  factory ClientNoteBlockResponse(
          [void updates(ClientNoteBlockResponseBuilder b)]) =
      _$ClientNoteBlockResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ClientNoteBlockResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ClientNoteBlockResponse> get serializer =>
      _$ClientNoteBlockResponseSerializer();
}

class _$ClientNoteBlockResponseSerializer
    implements PrimitiveSerializer<ClientNoteBlockResponse> {
  @override
  final Iterable<Type> types = const [
    ClientNoteBlockResponse,
    _$ClientNoteBlockResponse
  ];

  @override
  final String wireName = r'ClientNoteBlockResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ClientNoteBlockResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.note != null) {
      yield r'note';
      yield serializers.serialize(
        object.note,
        specifiedType: const FullType(ClientNoteResponse),
      );
    }
    if (object.latestNote != null) {
      yield r'latestNote';
      yield serializers.serialize(
        object.latestNote,
        specifiedType: const FullType(ClientNoteResponse),
      );
    }
    if (object.notesCount != null) {
      yield r'notesCount';
      yield serializers.serialize(
        object.notesCount,
        specifiedType: const FullType(int),
      );
    }
    if (object.writable != null) {
      yield r'writable';
      yield serializers.serialize(
        object.writable,
        specifiedType: const FullType(bool),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ClientNoteBlockResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    return _serializeProperties(serializers, object,
            specifiedType: specifiedType)
        .toList();
  }

  void _deserializeProperties(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
    required List<Object?> serializedList,
    required ClientNoteBlockResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'note':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ClientNoteResponse),
          ) as ClientNoteResponse;
          result.note.replace(valueDes);
          break;
        case r'latestNote':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ClientNoteResponse),
          ) as ClientNoteResponse;
          result.latestNote.replace(valueDes);
          break;
        case r'notesCount':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
          result.notesCount = valueDes;
          break;
        case r'writable':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.writable = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ClientNoteBlockResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ClientNoteBlockResponseBuilder();
    final serializedList = (serialized as Iterable<Object?>).toList();
    final unhandled = <Object?>[];
    _deserializeProperties(
      serializers,
      serialized,
      specifiedType: specifiedType,
      serializedList: serializedList,
      unhandled: unhandled,
      result: result,
    );
    return result.build();
  }
}
