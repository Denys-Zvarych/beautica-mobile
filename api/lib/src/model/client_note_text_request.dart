//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'client_note_text_request.g.dart';

/// ClientNoteTextRequest
///
/// Properties:
/// * [text]
/// * [version]
@BuiltValue()
abstract class ClientNoteTextRequest
    implements Built<ClientNoteTextRequest, ClientNoteTextRequestBuilder> {
  @BuiltValueField(wireName: r'text')
  String? get text;

  @BuiltValueField(wireName: r'version')
  int? get version;

  ClientNoteTextRequest._();

  factory ClientNoteTextRequest(
      [void updates(ClientNoteTextRequestBuilder b)]) = _$ClientNoteTextRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ClientNoteTextRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ClientNoteTextRequest> get serializer =>
      _$ClientNoteTextRequestSerializer();
}

class _$ClientNoteTextRequestSerializer
    implements PrimitiveSerializer<ClientNoteTextRequest> {
  @override
  final Iterable<Type> types = const [
    ClientNoteTextRequest,
    _$ClientNoteTextRequest
  ];

  @override
  final String wireName = r'ClientNoteTextRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ClientNoteTextRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.text != null) {
      yield r'text';
      yield serializers.serialize(
        object.text,
        specifiedType: const FullType.nullable(String),
      );
    }
    if (object.version != null) {
      yield r'version';
      yield serializers.serialize(
        object.version,
        specifiedType: const FullType.nullable(int),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ClientNoteTextRequest object, {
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
    required ClientNoteTextRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'text':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.text = valueDes;
          break;
        case r'version':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(int),
          ) as int?;
          if (valueDes == null) continue;
          result.version = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ClientNoteTextRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ClientNoteTextRequestBuilder();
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
