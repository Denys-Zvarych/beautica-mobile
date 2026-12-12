//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'ios_app_config.g.dart';

/// iOS build-number window
///
/// Properties:
/// * [minBuildNumber] - Minimum supported iOS build number (pubspec +N)
/// * [latestBuildNumber] - Latest iOS build number on the App Store
/// * [storeUrl] - App Store listing URL
@BuiltValue()
abstract class IosAppConfig
    implements Built<IosAppConfig, IosAppConfigBuilder> {
  /// Minimum supported iOS build number (pubspec +N)
  @BuiltValueField(wireName: r'minBuildNumber')
  int get minBuildNumber;

  /// Latest iOS build number on the App Store
  @BuiltValueField(wireName: r'latestBuildNumber')
  int get latestBuildNumber;

  /// App Store listing URL
  @BuiltValueField(wireName: r'storeUrl')
  String get storeUrl;

  IosAppConfig._();

  factory IosAppConfig([void updates(IosAppConfigBuilder b)]) = _$IosAppConfig;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(IosAppConfigBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<IosAppConfig> get serializer => _$IosAppConfigSerializer();
}

class _$IosAppConfigSerializer implements PrimitiveSerializer<IosAppConfig> {
  @override
  final Iterable<Type> types = const [IosAppConfig, _$IosAppConfig];

  @override
  final String wireName = r'IosAppConfig';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    IosAppConfig object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'minBuildNumber';
    yield serializers.serialize(
      object.minBuildNumber,
      specifiedType: const FullType(int),
    );
    yield r'latestBuildNumber';
    yield serializers.serialize(
      object.latestBuildNumber,
      specifiedType: const FullType(int),
    );
    yield r'storeUrl';
    yield serializers.serialize(
      object.storeUrl,
      specifiedType: const FullType(String),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    IosAppConfig object, {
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
    required IosAppConfigBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'minBuildNumber':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
          result.minBuildNumber = valueDes;
          break;
        case r'latestBuildNumber':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
          result.latestBuildNumber = valueDes;
          break;
        case r'storeUrl':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.storeUrl = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  IosAppConfig deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = IosAppConfigBuilder();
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
