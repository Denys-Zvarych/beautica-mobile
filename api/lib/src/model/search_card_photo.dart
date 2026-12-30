//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'search_card_photo.g.dart';

/// SearchCardPhoto
///
/// Properties:
/// * [id]
/// * [url]
@BuiltValue()
abstract class SearchCardPhoto
    implements Built<SearchCardPhoto, SearchCardPhotoBuilder> {
  @BuiltValueField(wireName: r'id')
  String? get id;

  @BuiltValueField(wireName: r'url')
  String? get url;

  SearchCardPhoto._();

  factory SearchCardPhoto([void updates(SearchCardPhotoBuilder b)]) =
      _$SearchCardPhoto;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(SearchCardPhotoBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<SearchCardPhoto> get serializer =>
      _$SearchCardPhotoSerializer();
}

class _$SearchCardPhotoSerializer
    implements PrimitiveSerializer<SearchCardPhoto> {
  @override
  final Iterable<Type> types = const [SearchCardPhoto, _$SearchCardPhoto];

  @override
  final String wireName = r'SearchCardPhoto';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    SearchCardPhoto object, {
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
    SearchCardPhoto object, {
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
    required SearchCardPhotoBuilder result,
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
  SearchCardPhoto deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = SearchCardPhotoBuilder();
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
