//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'client_note_author_response.g.dart';

/// ClientNoteAuthorResponse
///
/// Properties:
/// * [userId] - null once the author's account is gone
/// * [fullName]
/// * [left] - true when the author has left the salon (detached, deactivated or moved away)
/// * [isOwner] - true when the author is the salon owner (the owner-as-master row)
@BuiltValue()
abstract class ClientNoteAuthorResponse
    implements
        Built<ClientNoteAuthorResponse, ClientNoteAuthorResponseBuilder> {
  /// null once the author's account is gone
  @BuiltValueField(wireName: r'userId')
  String? get userId;

  @BuiltValueField(wireName: r'fullName')
  String? get fullName;

  /// true when the author has left the salon (detached, deactivated or moved away)
  @BuiltValueField(wireName: r'left')
  bool? get left;

  /// true when the author is the salon owner (the owner-as-master row)
  @BuiltValueField(wireName: r'isOwner')
  bool? get isOwner;

  ClientNoteAuthorResponse._();

  factory ClientNoteAuthorResponse(
          [void updates(ClientNoteAuthorResponseBuilder b)]) =
      _$ClientNoteAuthorResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ClientNoteAuthorResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ClientNoteAuthorResponse> get serializer =>
      _$ClientNoteAuthorResponseSerializer();
}

class _$ClientNoteAuthorResponseSerializer
    implements PrimitiveSerializer<ClientNoteAuthorResponse> {
  @override
  final Iterable<Type> types = const [
    ClientNoteAuthorResponse,
    _$ClientNoteAuthorResponse
  ];

  @override
  final String wireName = r'ClientNoteAuthorResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ClientNoteAuthorResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.userId != null) {
      yield r'userId';
      yield serializers.serialize(
        object.userId,
        specifiedType: const FullType.nullable(String),
      );
    }
    if (object.fullName != null) {
      yield r'fullName';
      yield serializers.serialize(
        object.fullName,
        specifiedType: const FullType(String),
      );
    }
    if (object.left != null) {
      yield r'left';
      yield serializers.serialize(
        object.left,
        specifiedType: const FullType(bool),
      );
    }
    if (object.isOwner != null) {
      yield r'isOwner';
      yield serializers.serialize(
        object.isOwner,
        specifiedType: const FullType(bool),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ClientNoteAuthorResponse object, {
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
    required ClientNoteAuthorResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'userId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.userId = valueDes;
          break;
        case r'fullName':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.fullName = valueDes;
          break;
        case r'left':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.left = valueDes;
          break;
        case r'isOwner':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(bool),
          ) as bool;
          result.isOwner = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ClientNoteAuthorResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ClientNoteAuthorResponseBuilder();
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
