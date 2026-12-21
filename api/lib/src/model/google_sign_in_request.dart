//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'google_sign_in_request.g.dart';

/// GoogleSignInRequest
///
/// Properties:
/// * [idToken]
@BuiltValue()
abstract class GoogleSignInRequest
    implements Built<GoogleSignInRequest, GoogleSignInRequestBuilder> {
  @BuiltValueField(wireName: r'idToken')
  String get idToken;

  GoogleSignInRequest._();

  factory GoogleSignInRequest([void updates(GoogleSignInRequestBuilder b)]) =
      _$GoogleSignInRequest;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(GoogleSignInRequestBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<GoogleSignInRequest> get serializer =>
      _$GoogleSignInRequestSerializer();
}

class _$GoogleSignInRequestSerializer
    implements PrimitiveSerializer<GoogleSignInRequest> {
  @override
  final Iterable<Type> types = const [
    GoogleSignInRequest,
    _$GoogleSignInRequest
  ];

  @override
  final String wireName = r'GoogleSignInRequest';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    GoogleSignInRequest object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'idToken';
    yield serializers.serialize(
      object.idToken,
      specifiedType: const FullType(String),
    );
  }

  @override
  Object serialize(
    Serializers serializers,
    GoogleSignInRequest object, {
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
    required GoogleSignInRequestBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'idToken':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.idToken = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  GoogleSignInRequest deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = GoogleSignInRequestBuilder();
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
