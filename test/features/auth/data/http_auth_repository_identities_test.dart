// Phase 677 — HttpAuthRepository sign-in methods over a REAL generated client
// (real Dio + ErrorMapperInterceptor + generated SignInMethodsApi, capturing
// adapter): the exact request bodies of link / unlink / phone / email step-up,
// the returned tokens, and the D8 error codes through the real interceptor.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/error_mapper_interceptor.dart';
import 'package:beautica_mobile/features/auth/data/http_auth_repository.dart';
import 'package:beautica_mobile/features/auth/domain/auth_tokens.dart';
import 'package:beautica_mobile/features/auth/domain/linked_identity.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/step_up.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Captured {
  _Captured(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

class _Adapter implements HttpClientAdapter {
  final List<_Captured> requests = <_Captured>[];
  int status = 200;
  Object? responseBody;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, dynamic>? body;
    final Object? data = options.data;
    if (data is String && data.isNotEmpty) {
      body = jsonDecode(data) as Map<String, dynamic>;
    } else if (data is Map<String, dynamic>) {
      body = data;
    }
    requests.add(_Captured(options.method, options.path, body));
    return ResponseBody.fromString(
      jsonEncode(responseBody),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _env(Object? data) => <String, dynamic>{
  'success': true,
  'data': data,
};

Map<String, dynamic> _err(String code) => <String, dynamic>{
  'success': false,
  'message': 'server text must never surface',
  'data': <String, dynamic>{'code': code},
};

void main() {
  late _Adapter adapter;
  late HttpAuthRepository repo;

  setUp(() {
    adapter = _Adapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080'))
      ..httpClientAdapter = adapter
      ..interceptors.add(ErrorMapperInterceptor());
    repo = HttpAuthRepository(
      AuthControllerApi(dio, standardSerializers),
      UserControllerApi(dio, standardSerializers),
      userContactApi: UserContactControllerApi(dio, standardSerializers),
      signInMethodsApi: SignInMethodsApi(dio, standardSerializers),
    );
  });

  // ── M690 (D1 / D6) ──────────────────────────────────────────────────────
  group('M690 emailOutcome', () {
    Map<String, dynamic> identity(Object? outcome) => <String, dynamic>{
      'provider': 'GOOGLE',
      'email': 'o***@gmail.com',
      'linkedAt': '2026-12-20T10:00:00Z',
      'emailOutcome': ?outcome,
    };

    for (final (Object? wire, EmailOutcome want) in <(Object?, EmailOutcome)>[
      ('ADOPTED', EmailOutcome.adopted),
      ('UNCHANGED', EmailOutcome.unchanged),
      (null, EmailOutcome.unchanged),
      ('OFFERED', EmailOutcome.unchanged),
      ('SOMETHING_NEW', EmailOutcome.unchanged),
    ]) {
      test('$wire → ${want.name} (link and list)', () async {
        adapter.responseBody = _env(identity(wire));
        final LinkedIdentity linked = await repo.linkGoogle(
          idToken: 'g-tok',
          stepUp: const PasswordStepUp('Beautica1'),
        );
        expect(linked.emailOutcome, want);

        adapter.responseBody = _env(identity(wire)..['provider'] = 'APPLE');
        final LinkedIdentity apple = await repo.linkApple(
          identityToken: 'id-tok',
          authorizationCode: 'code',
          rawNonce: 'raw',
          stepUp: const PasswordStepUp('Beautica1'),
        );
        expect(apple.emailOutcome, want);

        adapter.responseBody = _env(<Object?>[identity(wire)]);
        expect((await repo.identities()).single.emailOutcome, want);
      });
    }
  });

  group('M690 emailManagedBy (GET /users/me)', () {
    for (final (Object? wire, EmailManagedBy want)
        in <(Object?, EmailManagedBy)>[
          ('GOOGLE', EmailManagedBy.google),
          ('APPLE', EmailManagedBy.apple),
          (null, EmailManagedBy.none),
          ('SOMETHING_NEW', EmailManagedBy.none),
        ]) {
      test('$wire → ${want.name}', () async {
        adapter.responseBody = _env(<String, dynamic>{
          'id': 'u-1',
          'role': 'CLIENT',
          'hasPassword': true,
          'emailManagedBy': ?wire,
        });
        expect((await repo.me()).emailManagedBy, want);
      });
    }

    test('409 EMAIL_MANAGED_BY_PROVIDER → the typed failure', () async {
      adapter
        ..status = 409
        ..responseBody = _err('EMAIL_MANAGED_BY_PROVIDER');
      await expectLater(
        repo.requestNotificationEmailCode(email: 'new@b.ua'),
        throwsA(isA<EmailManagedByProviderFailure>()),
      );
    });
  });

  group('identities (GET /users/me/identities)', () {
    test(
      'maps the rows, dropping a provider this build does not know',
      () async {
        adapter.responseBody = _env(<Map<String, dynamic>>[
          <String, dynamic>{
            'provider': 'GOOGLE',
            'email': 'o***@gmail.com',
            'linkedAt': '2026-12-20T10:00:00Z',
          },
        ]);
        final List<LinkedIdentity> list = await repo.identities();
        expect(adapter.requests.single.method, 'GET');
        expect(adapter.requests.single.path, endsWith('/users/me/identities'));
        expect(list, hasLength(1));
        expect(list.single.provider, SocialProvider.google);
        expect(list.single.maskedEmail, 'o***@gmail.com');
      },
    );
  });

  group('linkGoogle (POST /users/me/identities/google)', () {
    test('password step-up: body is idToken + currentPassword only', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'provider': 'GOOGLE',
        'email': 'o***@gmail.com',
        'linkedAt': '2026-12-20T10:00:00Z',
      });
      final LinkedIdentity r = await repo.linkGoogle(
        idToken: 'g-tok',
        stepUp: const PasswordStepUp('Beautica1'),
      );
      expect(r.provider, SocialProvider.google);
      expect(adapter.requests.single.path, endsWith('/identities/google'));
      expect(adapter.requests.single.body, <String, dynamic>{
        'idToken': 'g-tok',
        'currentPassword': 'Beautica1',
      });
    });

    test(
      'Google step-up: body carries reauthToken {provider, token}',
      () async {
        adapter.responseBody = _env(<String, dynamic>{
          'provider': 'GOOGLE',
          'linkedAt': '2026-12-20T10:00:00Z',
        });
        await repo.linkGoogle(
          idToken: 'g-tok',
          stepUp: const ReauthStepUp(
            provider: SocialProvider.google,
            token: 'fresh',
          ),
        );
        expect(adapter.requests.single.body, <String, dynamic>{
          'idToken': 'g-tok',
          'reauthToken': <String, dynamic>{
            'provider': 'GOOGLE',
            'token': 'fresh',
          },
        });
      },
    );
  });

  group('linkApple (POST /users/me/identities/apple)', () {
    test('sends the identity token, code, raw nonce and the step-up', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'provider': 'APPLE',
        'email': 'x***@privaterelay.appleid.com',
        'linkedAt': '2026-12-20T10:00:00Z',
      });
      final LinkedIdentity r = await repo.linkApple(
        identityToken: 'id-tok',
        authorizationCode: 'code',
        rawNonce: 'raw',
        stepUp: const ReauthStepUp(
          provider: SocialProvider.apple,
          token: 'fresh',
        ),
      );
      expect(r.provider, SocialProvider.apple);
      expect(adapter.requests.single.path, endsWith('/identities/apple'));
      expect(adapter.requests.single.body, <String, dynamic>{
        'identityToken': 'id-tok',
        'authorizationCode': 'code',
        'rawNonce': 'raw',
        'reauthToken': <String, dynamic>{'provider': 'APPLE', 'token': 'fresh'},
      });
    });
  });

  group('unlinkIdentity (POST /users/me/identities/{provider}/unlink)', () {
    test('returns the new token pair; body is the step-up only', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'userId': 'u-1',
        'role': 'CLIENT',
        'accessToken': 'new-acc',
        'refreshToken': 'new-ref',
        'tokenType': 'Bearer',
      });
      final AuthTokens t = await repo.unlinkIdentity(
        provider: SocialProvider.google,
        stepUp: const PasswordStepUp('Beautica1'),
      );
      expect(t.accessToken, 'new-acc');
      expect(t.refreshToken, 'new-ref');
      expect(
        adapter.requests.single.path,
        endsWith('/identities/GOOGLE/unlink'),
      );
      expect(adapter.requests.single.body, <String, dynamic>{
        'currentPassword': 'Beautica1',
      });
    });
  });

  group('phone / email verify step-up (D5)', () {
    test('a no-password phone change sends reauthToken, no password', () async {
      adapter.responseBody = _env(null);
      await repo.verifyPhoneCode(
        phone: '+380671234567',
        code: '123456',
        reauthToken: 'fresh',
      );
      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body['reauthToken'], <String, dynamic>{
        'provider': 'GOOGLE',
        'token': 'fresh',
      });
      expect(body.containsKey('currentPassword'), isFalse);
    });

    test(
      'M678 (ruling Q2): an Apple step-up names APPLE, never Google',
      () async {
        adapter.responseBody = _env(null);
        await repo.verifyPhoneCode(
          phone: '+380671234567',
          code: '123456',
          reauthToken: 'apple-fresh',
          reauthProvider: SocialProvider.apple,
        );
        expect(adapter.requests.single.body!['reauthToken'], <String, dynamic>{
          'provider': 'APPLE',
          'token': 'apple-fresh',
        });

        adapter.requests.clear();
        await repo.verifyNotificationEmailCode(
          email: 'a@b.ua',
          code: '123456',
          reauthToken: 'apple-fresh',
          reauthProvider: SocialProvider.apple,
        );
        expect(adapter.requests.single.body!['reauthToken'], <String, dynamic>{
          'provider': 'APPLE',
          'token': 'apple-fresh',
        });
      },
    );

    test('a password phone change is unchanged', () async {
      adapter.responseBody = _env(null);
      await repo.verifyPhoneCode(
        phone: '+380671234567',
        code: '123456',
        currentPassword: 'Beautica1',
      );
      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body['currentPassword'], 'Beautica1');
      expect(body.containsKey('reauthToken'), isFalse);
    });

    test('a no-password email verify sends reauthToken', () async {
      adapter.responseBody = _env(null);
      await repo.verifyNotificationEmailCode(
        email: 'a@b.ua',
        code: '123456',
        reauthToken: 'fresh',
      );
      expect(adapter.requests.single.body!['reauthToken'], <String, dynamic>{
        'provider': 'GOOGLE',
        'token': 'fresh',
      });
    });
  });

  group('D8 error codes through the real interceptor', () {
    Future<Failure> failure(Future<Object?> Function() call) async {
      try {
        await call();
      } on Failure catch (f) {
        return f;
      }
      fail('expected a Failure');
    }

    Future<Failure> link(int status, String code) {
      adapter
        ..status = status
        ..responseBody = _err(code);
      return failure(
        () => repo.linkGoogle(
          idToken: 't',
          stepUp: const PasswordStepUp('Beautica1'),
        ),
      );
    }

    test(
      'IDENTITY_IN_USE / IDENTITY_ALREADY_LINKED / REAUTH_INVALID',
      () async {
        expect(
          (await link(409, 'IDENTITY_IN_USE') as SocialAuthFailure).code,
          SocialAuthErrorCode.identityInUse,
        );
        expect(
          (await link(409, 'IDENTITY_ALREADY_LINKED') as SocialAuthFailure)
              .code,
          SocialAuthErrorCode.identityAlreadyLinked,
        );
        expect(
          (await link(400, 'REAUTH_INVALID') as SocialAuthFailure).code,
          SocialAuthErrorCode.reauthInvalid,
        );
        expect(
          (await link(400, 'SOCIAL_TOKEN_INVALID') as SocialAuthFailure).code,
          SocialAuthErrorCode.tokenInvalid,
        );
        expect(
          await link(400, 'CURRENT_PASSWORD_INVALID'),
          isA<CurrentPasswordInvalidFailure>(),
        );
      },
    );

    test('LAST_SIGN_IN_METHOD and IDENTITY_NOT_FOUND on unlink', () async {
      Future<Failure> unlink(int status, String code) {
        adapter
          ..status = status
          ..responseBody = _err(code);
        return failure(
          () => repo.unlinkIdentity(
            provider: SocialProvider.google,
            stepUp: const PasswordStepUp('Beautica1'),
          ),
        );
      }

      expect(
        (await unlink(409, 'LAST_SIGN_IN_METHOD') as SocialAuthFailure).code,
        SocialAuthErrorCode.lastSignInMethod,
      );
      expect(
        (await unlink(404, 'IDENTITY_NOT_FOUND') as SocialAuthFailure).code,
        SocialAuthErrorCode.identityNotFound,
      );
    });
  });
}
