//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_collection/built_collection.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'unlink_action.g.dart';

/// UnlinkAction
///
/// Properties:
/// * [provider]
/// * [maskedEmail]
/// * [path]
@BuiltValue()
abstract class UnlinkAction
    implements Built<UnlinkAction, UnlinkActionBuilder> {
  @BuiltValueField(wireName: r'provider')
  UnlinkActionProviderEnum get provider;
  // enum providerEnum {  GOOGLE,  APPLE,  };

  @BuiltValueField(wireName: r'maskedEmail')
  String? get maskedEmail;

  @BuiltValueField(wireName: r'path')
  String get path;

  UnlinkAction._();

  factory UnlinkAction([void updates(UnlinkActionBuilder b)]) = _$UnlinkAction;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(UnlinkActionBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<UnlinkAction> get serializer => _$UnlinkActionSerializer();
}

class _$UnlinkActionSerializer implements PrimitiveSerializer<UnlinkAction> {
  @override
  final Iterable<Type> types = const [UnlinkAction, _$UnlinkAction];

  @override
  final String wireName = r'UnlinkAction';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    UnlinkAction object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'provider';
    yield serializers.serialize(
      object.provider,
      specifiedType: const FullType(UnlinkActionProviderEnum),
    );
    if (object.maskedEmail != null) {
      yield r'maskedEmail';
      yield serializers.serialize(
        object.maskedEmail,
        specifiedType: const FullType.nullable(String),
      );
    }
    yield r'path';
    yield serializers.serialize(
      object.path,
      specifiedType: const FullType(String),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    UnlinkAction object, {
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
    required UnlinkActionBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'provider':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(UnlinkActionProviderEnum),
          ) as UnlinkActionProviderEnum;
          result.provider = valueDes;
          break;
        case r'maskedEmail':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(String),
          ) as String?;
          if (valueDes == null) continue;
          result.maskedEmail = valueDes;
          break;
        case r'path':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.path = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  UnlinkAction deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = UnlinkActionBuilder();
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

class UnlinkActionProviderEnum extends EnumClass {
  @BuiltValueEnumConst(wireName: r'GOOGLE')
  static const UnlinkActionProviderEnum GOOGLE =
      _$unlinkActionProviderEnum_GOOGLE;
  @BuiltValueEnumConst(wireName: r'APPLE')
  static const UnlinkActionProviderEnum APPLE =
      _$unlinkActionProviderEnum_APPLE;
  @BuiltValueEnumConst(wireName: r'unknown_default_open_api', fallback: true)
  static const UnlinkActionProviderEnum unknownDefaultOpenApi =
      _$unlinkActionProviderEnum_unknownDefaultOpenApi;

  static Serializer<UnlinkActionProviderEnum> get serializer =>
      _$unlinkActionProviderEnumSerializer;

  const UnlinkActionProviderEnum._(String name) : super(name);

  static BuiltSet<UnlinkActionProviderEnum> get values =>
      _$unlinkActionProviderEnumValues;
  static UnlinkActionProviderEnum valueOf(String name) =>
      _$unlinkActionProviderEnumValueOf(name);
}
