//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:beautica_api/src/model/client_note_author_response.dart';
import 'package:beautica_api/src/model/client_note_response.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'client_notes_list_response.g.dart';

/// ClientNotesListResponse
///
/// Properties:
/// * [items]
/// * [authors]
/// * [viewerRole]
@BuiltValue()
abstract class ClientNotesListResponse
    implements Built<ClientNotesListResponse, ClientNotesListResponseBuilder> {
  @BuiltValueField(wireName: r'items')
  BuiltList<ClientNoteResponse>? get items;

  @BuiltValueField(wireName: r'authors')
  BuiltList<ClientNoteAuthorResponse>? get authors;

  @BuiltValueField(wireName: r'viewerRole')
  ClientNotesListResponseViewerRoleEnum? get viewerRole;
  // enum viewerRoleEnum {  MASTER,  OWNER,  ADMIN,  };

  ClientNotesListResponse._();

  factory ClientNotesListResponse(
          [void updates(ClientNotesListResponseBuilder b)]) =
      _$ClientNotesListResponse;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ClientNotesListResponseBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ClientNotesListResponse> get serializer =>
      _$ClientNotesListResponseSerializer();
}

class _$ClientNotesListResponseSerializer
    implements PrimitiveSerializer<ClientNotesListResponse> {
  @override
  final Iterable<Type> types = const [
    ClientNotesListResponse,
    _$ClientNotesListResponse
  ];

  @override
  final String wireName = r'ClientNotesListResponse';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ClientNotesListResponse object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    if (object.items != null) {
      yield r'items';
      yield serializers.serialize(
        object.items,
        specifiedType:
            const FullType(BuiltList, [FullType(ClientNoteResponse)]),
      );
    }
    if (object.authors != null) {
      yield r'authors';
      yield serializers.serialize(
        object.authors,
        specifiedType:
            const FullType(BuiltList, [FullType(ClientNoteAuthorResponse)]),
      );
    }
    if (object.viewerRole != null) {
      yield r'viewerRole';
      yield serializers.serialize(
        object.viewerRole,
        specifiedType: const FullType(ClientNotesListResponseViewerRoleEnum),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ClientNotesListResponse object, {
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
    required ClientNotesListResponseBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'items':
          final valueDes = serializers.deserialize(
            value,
            specifiedType:
                const FullType(BuiltList, [FullType(ClientNoteResponse)]),
          ) as BuiltList<ClientNoteResponse>;
          result.items.replace(valueDes);
          break;
        case r'authors':
          final valueDes = serializers.deserialize(
            value,
            specifiedType:
                const FullType(BuiltList, [FullType(ClientNoteAuthorResponse)]),
          ) as BuiltList<ClientNoteAuthorResponse>;
          result.authors.replace(valueDes);
          break;
        case r'viewerRole':
          final valueDes = serializers.deserialize(
            value,
            specifiedType:
                const FullType(ClientNotesListResponseViewerRoleEnum),
          ) as ClientNotesListResponseViewerRoleEnum;
          result.viewerRole = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ClientNotesListResponse deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ClientNotesListResponseBuilder();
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

class ClientNotesListResponseViewerRoleEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'MASTER')
  static const ClientNotesListResponseViewerRoleEnum MASTER =
      _$clientNotesListResponseViewerRoleEnum_MASTER;
  @BuiltValueEnumConst(wireName: r'OWNER')
  static const ClientNotesListResponseViewerRoleEnum OWNER =
      _$clientNotesListResponseViewerRoleEnum_OWNER;
  @BuiltValueEnumConst(wireName: r'ADMIN')
  static const ClientNotesListResponseViewerRoleEnum ADMIN =
      _$clientNotesListResponseViewerRoleEnum_ADMIN;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const ClientNotesListResponseViewerRoleEnum unknownDefaultOpenApi =
      _$clientNotesListResponseViewerRoleEnum_unknownDefaultOpenApi;

  static Serializer<ClientNotesListResponseViewerRoleEnum> get serializer =>
      _$clientNotesListResponseViewerRoleEnumSerializer;

  const ClientNotesListResponseViewerRoleEnum._(String name) : super(name);

  static BuiltSet<ClientNotesListResponseViewerRoleEnum> get values =>
      _$clientNotesListResponseViewerRoleEnumValues;
  static ClientNotesListResponseViewerRoleEnum valueOf(String name) =>
      _$clientNotesListResponseViewerRoleEnumValueOf(name);
}
