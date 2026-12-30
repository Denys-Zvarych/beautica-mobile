//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:beautica_api/src/model/client_note_photo_response.dart';
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/client_note_author_response.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'client_note_response.g.dart';

/// ClientNoteResponse
///
/// Properties:
/// * [id]
/// * [bookingId]
/// * [bookingStartsAt]
/// * [serviceName]
/// * [categoryKey]
/// * [text]
/// * [photos]
/// * [photoUrlsExpireAt]
/// * [author]
/// * [editable]
/// * [version]
@BuiltValue()
abstract class ClientNoteResponse
    implements Built<ClientNoteResponse, ClientNoteResponseBuilder> {
  @BuiltValueField(wireName: r'id')
  String? get id;

  @BuiltValueField(wireName: r'bookingId')
  String? get bookingId;

  @BuiltValueField(wireName: r'bookingStartsAt')
  DateTime? get bookingStartsAt;

  @BuiltValueField(wireName: r'serviceName')
  String? get serviceName;

  @BuiltValueField(wireName: r'categoryKey')
  String? get categoryKey;

  @BuiltValueField(wireName: r'text')
  String? get text;

  @BuiltValueField(wireName: r'photos')
  BuiltList<ClientNotePhotoResponse>? get photos;

  @BuiltValueField(wireName: r'photoUrlsExpireAt')
  DateTime? get photoUrlsExpireAt;

  @BuiltValueField(wireName: r'author')
  ClientNoteAuthorResponse? get author;

  @BuiltValueField(wireName: r'editable')
  bool? get editable;

  @BuiltValueField(wireName: r'version')
  int? get version;

  ClientNoteResponse._();

  factory ClientNoteResponse([void updates(ClientNoteResponseBuilder b)]) =
      _$ClientNoteResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ClientNoteResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ClientNoteResponse> get serializer =>
      _$ClientNoteResponseSerializer();
}

class _$ClientNoteResponseSerializer
    implements PrimitiveSerializer<ClientNoteResponse> {
  @override
  final Iterable<Type> types = const [ClientNoteResponse, _$ClientNoteResponse];

  @override
  final String wireName = r'ClientNoteResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ClientNoteResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.id != null) {
      yield r'id';
      yield serializers.serialize(
        object.id,
        specifiedType: const FullType(String),
      );
    }
    if (object.bookingId != null) {
      yield r'bookingId';
      yield serializers.serialize(
        object.bookingId,
        specifiedType: const FullType(String),
      );
    }
    if (object.bookingStartsAt != null) {
      yield r'bookingStartsAt';
      yield serializers.serialize(
        object.bookingStartsAt,
        specifiedType: const FullType(DateTime),
      );
    }
    if (object.serviceName != null) {
      yield r'serviceName';
      yield serializers.serialize(
        object.serviceName,
        specifiedType: const FullType(String),
      );
    }
    if (object.categoryKey != null) {
      yield r'categoryKey';
      yield serializers.serialize(
        object.categoryKey,
        specifiedType: const FullType(String),
      );
    }
    if (object.text != null) {
      yield r'text';
      yield serializers.serialize(
        object.text,
        specifiedType: const FullType.nullable(String),
      );
    }
    if (object.photos != null) {
      yield r'photos';
      yield serializers.serialize(
        object.photos,
        specifiedType:
            const FullType(BuiltList, [FullType(ClientNotePhotoResponse)]),
      );
    }
    if (object.photoUrlsExpireAt != null) {
      yield r'photoUrlsExpireAt';
      yield serializers.serialize(
        object.photoUrlsExpireAt,
        specifiedType: const FullType.nullable(DateTime),
      );
    }
    if (object.author != null) {
      yield r'author';
      yield serializers.serialize(
        object.author,
        specifiedType: const FullType(ClientNoteAuthorResponse),
      );
    }
    if (object.editable != null) {
      yield r'editable';
      yield serializers.serialize(
        object.editable,
        specifiedType: const FullType(bool),
      );
    }
    if (object.version != null) {
      yield r'version';
      yield serializers.serialize(
        object.version,
        specifiedType: const FullType(int),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ClientNoteResponse object, {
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
    required ClientNoteResponseBuilder result,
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
        case r'bookingId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.bookingId = valueDes;
          break;
        case r'bookingStartsAt':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(DateTime),
          ) as DateTime;
          result.bookingStartsAt = valueDes;
          break;
        case r'serviceName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.serviceName = valueDes;
          break;
        case r'categoryKey':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.categoryKey = valueDes;
          break;
        case r'text':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.text = valueDes;
          break;
        case r'photos':
          final valueDes = serializers.deserialize(
            value,
            specifiedType:
                const FullType(BuiltList, [FullType(ClientNotePhotoResponse)]),
          ) as BuiltList<ClientNotePhotoResponse>;
          result.photos.replace(valueDes);
          break;
        case r'photoUrlsExpireAt':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(DateTime),
          ) as DateTime?;
          if (valueDes == null) continue;
          result.photoUrlsExpireAt = valueDes;
          break;
        case r'author':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(ClientNoteAuthorResponse),
          ) as ClientNoteAuthorResponse;
          result.author.replace(valueDes);
          break;
        case r'editable':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.editable = valueDes;
          break;
        case r'version':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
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
  ClientNoteResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ClientNoteResponseBuilder();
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
