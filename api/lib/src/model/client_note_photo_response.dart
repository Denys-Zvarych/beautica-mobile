//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'client_note_photo_response.g.dart';

/// ClientNotePhotoResponse
///
/// Properties:
/// * [id]
/// * [url] - Presigned GET URL, valid for 15 minutes (see photoUrlsExpireAt); never a public URL
@BuiltValue()
abstract class ClientNotePhotoResponse
    implements Built<ClientNotePhotoResponse, ClientNotePhotoResponseBuilder> {
  @BuiltValueField(wireName: r'id')
  String? get id;

  /// Presigned GET URL, valid for 15 minutes (see photoUrlsExpireAt); never a public URL
  @BuiltValueField(wireName: r'url')
  String? get url;

  ClientNotePhotoResponse._();

  factory ClientNotePhotoResponse(
          [void updates(ClientNotePhotoResponseBuilder b)]) =
      _$ClientNotePhotoResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ClientNotePhotoResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ClientNotePhotoResponse> get serializer =>
      _$ClientNotePhotoResponseSerializer();
}

class _$ClientNotePhotoResponseSerializer
    implements PrimitiveSerializer<ClientNotePhotoResponse> {
  @override
  final Iterable<Type> types = const [
    ClientNotePhotoResponse,
    _$ClientNotePhotoResponse
  ];

  @override
  final String wireName = r'ClientNotePhotoResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ClientNotePhotoResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.id != null) {
      yield r'id';
      yield serializers.serialize(
        object.id,
        specifiedType: const FullType(String),
      );
    }
    if (object.url != null) {
      yield r'url';
      yield serializers.serialize(
        object.url,
        specifiedType: const FullType(String),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ClientNotePhotoResponse object, {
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
    required ClientNotePhotoResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'id':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.id = valueDes;
          break;
        case r'url':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.url = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ClientNotePhotoResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ClientNotePhotoResponseBuilder();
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
