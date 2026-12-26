// Phase 676 — HttpAuthRepository social sign-in over a REAL generated client.
//
// Real Dio + ErrorMapperInterceptor + generated SocialSignInApi / AuthControllerApi
// / RegistrationPhoneControllerApi, with a capturing HttpClientAdapter: the
// request path + exact JSON body are asserted, and the D10 backend codes go
// through the real interceptor (no hand-built Failures). Generated method names
// socialGoogleSignIn / socialRegister / socialLinkLogin are pinned by compile.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:beautica_api/beautica_api.dart';
import 'package:beautica_mobile/core/errors/failures.dart';
import 'package:beautica_mobile/core/network/error_mapper_interceptor.dart';
import 'package:beautica_mobile/features/auth/data/http_auth_repository.dart';
import 'package:beautica_mobile/features/auth/domain/social_provider.dart';
import 'package:beautica_mobile/features/auth/domain/social_sign_in_result.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/shared/utils/legal_versions.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _Captured {
  _Captured(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

class _CapturingAdapter implements HttpClientAdapter {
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

Map<String, dynamic> _auth({String role = 'CLIENT'}) => <String, dynamic>{
  'userId': 'u-1',
  'email': 'o@gmail.com',
  'role': role,
  'accessToken': 'acc',
  'refreshToken': 'ref',
  'tokenType': 'Bearer',
};

Map<String, dynamic> _env(Map<String, dynamic> data) => <String, dynamic>{
  'success': true,
  'data': data,
};

Map<String, dynamic> _err(String code) => <String, dynamic>{
  'success': false,
  'message': 'server text must never surface',
  'data': <String, dynamic>{'code': code},
};

void main() {
  late _CapturingAdapter adapter;
  late HttpAuthRepository repo;

  setUp(() {
    adapter = _CapturingAdapter();
    final Dio dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080'))
      ..httpClientAdapter = adapter
      ..interceptors.add(ErrorMapperInterceptor());
    repo = HttpAuthRepository(
      AuthControllerApi(dio, standardSerializers),
      UserControllerApi(dio, standardSerializers),
      registrationPhoneApi: RegistrationPhoneControllerApi(
        dio,
        standardSerializers,
      ),
      socialSignInApi: SocialSignInApi(dio, standardSerializers),
    );
  });

  group('socialSignIn (POST /auth/social/google)', () {
    test(
      'SIGNED_IN -> signedIn with user + tokens; body is only idToken',
      () async {
        adapter.responseBody = _env(<String, dynamic>{
          'outcome': 'SIGNED_IN',
          'auth': _auth(),
        });

        final SocialSignInResult r = await repo.socialSignIn(
          provider: SocialProvider.google,
          idToken: 'g-id-token',
        );

        expect(r, isA<SocialSignedIn>());
        final SocialSignedIn s = r as SocialSignedIn;
        expect(s.tokens.accessToken, 'acc');
        expect(s.tokens.refreshToken, 'ref');
        expect(s.user.id, 'u-1');
        expect(adapter.requests.single.path, endsWith('/auth/social/google'));
        expect(adapter.requests.single.method, 'POST');
        expect(adapter.requests.single.body, <String, dynamic>{
          'idToken': 'g-id-token',
        });
      },
    );

    test(
      'SIGNUP_REQUIRED -> ticket, suggested name split, masked email',
      () async {
        adapter.responseBody = _env(<String, dynamic>{
          'outcome': 'SIGNUP_REQUIRED',
          'socialTicket': 'tkt-1',
          'suggestedName': 'Олена Коваль Мельник',
          'maskedEmail': 'o***@gmail.com',
        });

        final SocialSignInResult r = await repo.socialSignIn(
          provider: SocialProvider.google,
          idToken: 't',
        );

        final SocialSignupRequired s = r as SocialSignupRequired;
        expect(s.ticket, 'tkt-1');
        expect(s.firstName, 'Олена');
        expect(s.lastName, 'Коваль Мельник');
        expect(s.maskedEmail, 'o***@gmail.com');
      },
    );

    test('SIGNUP_REQUIRED without a name -> empty names', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'outcome': 'SIGNUP_REQUIRED',
        'socialTicket': 'tkt-1',
        'maskedEmail': 'o***@gmail.com',
      });

      final SocialSignupRequired s =
          await repo.socialSignIn(provider: SocialProvider.google, idToken: 't')
              as SocialSignupRequired;

      expect(s.firstName, isEmpty);
      expect(s.lastName, isEmpty);
    });

    test('ACCOUNT_EXISTS -> ticket + masked email', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'outcome': 'ACCOUNT_EXISTS',
        'socialTicket': 'tkt-2',
        'maskedEmail': 'o***@gmail.com',
      });

      final SocialAccountExists r =
          await repo.socialSignIn(provider: SocialProvider.google, idToken: 't')
              as SocialAccountExists;

      expect(r.ticket, 'tkt-2');
      expect(r.maskedEmail, 'o***@gmail.com');
    });

    test(
      'SIGNUP_REQUIRED without a ticket -> ResponseUnusableFailure',
      () async {
        adapter.responseBody = _env(<String, dynamic>{
          'outcome': 'SIGNUP_REQUIRED',
        });

        await expectLater(
          repo.socialSignIn(provider: SocialProvider.google, idToken: 't'),
          throwsA(isA<ResponseUnusableFailure>()),
        );
      },
    );

    test('an unknown outcome is never guessed', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'outcome': 'SOMETHING_NEW',
        'socialTicket': 'x',
      });

      await expectLater(
        repo.socialSignIn(provider: SocialProvider.google, idToken: 't'),
        throwsA(isA<ResponseUnusableFailure>()),
      );
    });

    test('SIGNED_IN without tokens -> ResponseUnusableFailure', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'outcome': 'SIGNED_IN',
        'auth': <String, dynamic>{'userId': 'u'},
      });

      await expectLater(
        repo.socialSignIn(provider: SocialProvider.google, idToken: 't'),
        throwsA(isA<ResponseUnusableFailure>()),
      );
    });

    final Map<(int, String), SocialAuthErrorCode> codes =
        <(int, String), SocialAuthErrorCode>{
          (401, 'SOCIAL_TOKEN_INVALID'): SocialAuthErrorCode.tokenInvalid,
          (400, 'SOCIAL_TICKET_INVALID'): SocialAuthErrorCode.ticketInvalid,
          (403, 'SOCIAL_PROVIDER_DISABLED'):
              SocialAuthErrorCode.providerDisabled,
          (503, 'SOCIAL_PROVIDER_UNAVAILABLE'):
              SocialAuthErrorCode.providerUnavailable,
        };
    codes.forEach((key, expected) {
      test(
        '${key.$1} ${key.$2} -> SocialAuthFailure(${expected.name})',
        () async {
          adapter
            ..status = key.$1
            ..responseBody = _err(key.$2);

          await expectLater(
            repo.socialSignIn(provider: SocialProvider.google, idToken: 't'),
            throwsA(
              isA<SocialAuthFailure>().having((f) => f.code, 'code', expected),
            ),
          );
        },
      );
    });

    // M688 (M-E4, AUTH-111) — an inactive account answers a bare 401: a failed
    // sign-in naming the provider, never UnauthorizedFailure (session expired).
    for (final SocialProvider provider in SocialProvider.values) {
      test('401 without SOCIAL_TOKEN_INVALID (inactive account) on '
          '${provider.name} -> failed, never session-expired', () async {
        adapter
          ..status = 401
          ..responseBody = <String, dynamic>{
            'success': false,
            'message': 'account is inactive',
          };

        await expectLater(
          repo.socialSignIn(provider: provider, idToken: 't'),
          throwsA(
            isA<SocialAuthFailure>()
                .having((f) => f.code, 'code', SocialAuthErrorCode.failed)
                .having((f) => f.provider, 'provider', provider),
          ),
        );
        expect(adapter.requests, hasLength(1));
      });
    }

    test('a bare 429 on /auth/social/google -> rateLimited', () async {
      adapter
        ..status = 429
        ..responseBody = <String, dynamic>{'success': false};

      await expectLater(
        repo.socialSignIn(provider: SocialProvider.google, idToken: 't'),
        throwsA(
          isA<SocialAuthFailure>().having(
            (f) => f.code,
            'code',
            SocialAuthErrorCode.rateLimited,
          ),
        ),
      );
    });

    test('M678: Apple posts the identity token, code, RAW nonce and the name '
        'to /auth/social/apple', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'outcome': 'SIGNUP_REQUIRED',
        'socialTicket': 'tk',
        'suggestedName': 'Олена Коваль',
        'maskedEmail': 'x***@privaterelay.appleid.com',
      });

      final SocialSignInResult r = await repo.socialSignIn(
        provider: SocialProvider.apple,
        idToken: 'identity-token',
        authorizationCode: 'auth-code',
        rawNonce: 'raw-nonce',
        givenName: ' Олена ',
        familyName: '',
      );

      expect(r, isA<SocialSignupRequired>());
      expect(adapter.requests.single.path, endsWith('/auth/social/apple'));
      expect(adapter.requests.single.body, <String, dynamic>{
        'identityToken': 'identity-token',
        'authorizationCode': 'auth-code',
        'rawNonce': 'raw-nonce',
        'givenName': 'Олена',
      });
    });

    test(
      'M678: appleNonce returns the raw nonce from /auth/social/apple/nonce',
      () async {
        adapter.responseBody = _env(<String, dynamic>{'nonce': 'n-123'});

        expect(await repo.appleNonce(), 'n-123');
        expect(
          adapter.requests.single.path,
          endsWith('/auth/social/apple/nonce'),
        );
        expect(adapter.requests.single.method, 'POST');
      },
    );

    test('M678: a 403 on the nonce is providerDisabled; a blank nonce is '
        'unusable', () async {
      adapter
        ..status = 403
        ..responseBody = _err('SOCIAL_PROVIDER_DISABLED');
      await expectLater(
        repo.appleNonce(),
        throwsA(
          isA<SocialAuthFailure>().having(
            (f) => f.code,
            'code',
            SocialAuthErrorCode.providerDisabled,
          ),
        ),
      );

      adapter
        ..status = 200
        ..responseBody = _env(<String, dynamic>{'nonce': ''});
      await expectLater(
        repo.appleNonce(),
        throwsA(isA<ResponseUnusableFailure>()),
      );
    });
  });

  group('socialRegister (POST /auth/social/register)', () {
    test(
      'CLIENT sends the exact fields, consent triple, no businessName',
      () async {
        adapter.responseBody = _env(_auth());

        final (user, tokens) = await repo.socialRegister(
          socialTicket: 'soc',
          registrationTicket: 'reg',
          role: UserRole.client,
          firstName: '  Олена ',
          lastName: ' Коваль ',
          businessName: 'ignored for a client',
          termsAccepted: true,
        );

        expect(user.id, 'u-1');
        expect(tokens.accessToken, 'acc');
        expect(adapter.requests.single.path, endsWith('/auth/social/register'));
        expect(adapter.requests.single.body, <String, dynamic>{
          'socialTicket': 'soc',
          'registrationTicket': 'reg',
          'role': 'CLIENT',
          'firstName': 'Олена',
          'lastName': 'Коваль',
          'termsAccepted': true,
          'termsVersion': kTermsVersion,
          'privacyPolicyVersion': kPrivacyPolicyVersion,
        });
      },
    );

    test('SALON_OWNER carries a trimmed businessName', () async {
      adapter.responseBody = _env(_auth(role: 'SALON_OWNER'));

      await repo.socialRegister(
        socialTicket: 'soc',
        registrationTicket: 'reg',
        role: UserRole.salonOwner,
        firstName: 'О',
        lastName: 'К',
        businessName: '  Beauty Lab ',
        termsAccepted: true,
      );

      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body['role'], 'SALON_OWNER');
      expect(body['businessName'], 'Beauty Lab');
    });

    test('INDEPENDENT_MASTER role on the wire; no businessName', () async {
      adapter.responseBody = _env(_auth(role: 'INDEPENDENT_MASTER'));

      await repo.socialRegister(
        socialTicket: 'soc',
        registrationTicket: 'reg',
        role: UserRole.independentMaster,
        firstName: 'О',
        lastName: 'К',
        businessName: 'x',
        termsAccepted: true,
      );

      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body['role'], 'INDEPENDENT_MASTER');
      expect(body.containsKey('businessName'), isFalse);
    });

    test('no consent -> no consent triple on the wire', () async {
      adapter.responseBody = _env(_auth());

      await repo.socialRegister(
        socialTicket: 'soc',
        registrationTicket: 'reg',
        role: UserRole.client,
        firstName: 'О',
        lastName: 'К',
        termsAccepted: false,
      );

      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body.containsKey('termsAccepted'), isFalse);
      expect(body.containsKey('termsVersion'), isFalse);
      expect(body.containsKey('privacyPolicyVersion'), isFalse);
    });

    test('a staff role is refused client-side, no request', () async {
      await expectLater(
        repo.socialRegister(
          socialTicket: 'soc',
          registrationTicket: 'reg',
          role: UserRole.salonMaster,
          firstName: 'О',
          lastName: 'К',
          termsAccepted: true,
        ),
        throwsA(isA<UnknownFailure>()),
      );
      expect(adapter.requests, isEmpty);
    });

    test('400 SOCIAL_TICKET_INVALID -> ticketInvalid', () async {
      adapter
        ..status = 400
        ..responseBody = _err('SOCIAL_TICKET_INVALID');

      await expectLater(
        repo.socialRegister(
          socialTicket: 'soc',
          registrationTicket: 'reg',
          role: UserRole.client,
          firstName: 'О',
          lastName: 'К',
          termsAccepted: true,
        ),
        throwsA(
          isA<SocialAuthFailure>().having(
            (f) => f.code,
            'code',
            SocialAuthErrorCode.ticketInvalid,
          ),
        ),
      );
    });
  });

  group('socialLinkLogin (POST /auth/social/link-login)', () {
    test('sends socialTicket + identifier + password', () async {
      adapter.responseBody = _env(_auth());

      final (user, _) = await repo.socialLinkLogin(
        socialTicket: 'soc',
        identifier: '+380501234567',
        password: 'Passw0rd!',
      );

      expect(user.id, 'u-1');
      expect(adapter.requests.single.path, endsWith('/auth/social/link-login'));
      expect(adapter.requests.single.body, <String, dynamic>{
        'socialTicket': 'soc',
        'identifier': '+380501234567',
        'password': 'Passw0rd!',
      });
    });

    test('a 401 wrong password -> InvalidCredentialsFailure', () async {
      adapter
        ..status = 401
        ..responseBody = <String, dynamic>{
          'success': false,
          'message': 'Invalid credentials',
        };

      await expectLater(
        repo.socialLinkLogin(
          socialTicket: 'soc',
          identifier: 'a@b.com',
          password: 'bad',
        ),
        throwsA(isA<InvalidCredentialsFailure>()),
      );
    });

    test('400 SOCIAL_TICKET_INVALID passes through as ticketInvalid', () async {
      adapter
        ..status = 400
        ..responseBody = _err('SOCIAL_TICKET_INVALID');

      await expectLater(
        repo.socialLinkLogin(
          socialTicket: 'soc',
          identifier: 'a@b.com',
          password: 'p',
        ),
        throwsA(
          isA<SocialAuthFailure>().having(
            (f) => f.code,
            'code',
            SocialAuthErrorCode.ticketInvalid,
          ),
        ),
      );
    });
  });

  group('socialTicket on OTP verify and invite accept', () {
    test('verifyRegistrationCode sends socialTicket when given', () async {
      adapter.responseBody = _env(<String, dynamic>{
        'registrationTicket': 'reg-1',
      });

      final String t = await repo.verifyRegistrationCode(
        phone: '+380501234567',
        code: '123456',
        socialTicket: 'soc',
      );

      expect(t, 'reg-1');
      expect(adapter.requests.single.body, <String, dynamic>{
        'phone': '+380501234567',
        'code': '123456',
        'socialTicket': 'soc',
      });
    });

    test(
      'verifyRegistrationCode omits socialTicket for a password flow',
      () async {
        adapter.responseBody = _env(<String, dynamic>{
          'registrationTicket': 'reg-1',
        });

        await repo.verifyRegistrationCode(
          phone: '+380501234567',
          code: '123456',
        );

        expect(
          adapter.requests.single.body!.containsKey('socialTicket'),
          isFalse,
        );
      },
    );

    test(
      '409 PHONE_ALREADY_REGISTERED on verify -> phoneAlreadyRegistered',
      () async {
        adapter
          ..status = 409
          ..responseBody = _err('PHONE_ALREADY_REGISTERED');

        await expectLater(
          repo.verifyRegistrationCode(
            phone: '+380501234567',
            code: '123456',
            socialTicket: 'soc',
          ),
          throwsA(
            isA<PhoneIdentityFailure>().having(
              (f) => f.code,
              'code',
              PhoneIdentityErrorCode.phoneAlreadyRegistered,
            ),
          ),
        );
      },
    );

    test('acceptInvite with socialTicket sends it and NO password', () async {
      adapter.responseBody = _env(_auth(role: 'SALON_MASTER'));

      await repo.acceptInvite(
        token: 'inv',
        socialTicket: 'soc',
        firstName: 'О',
        lastName: 'К',
        registrationTicket: 'reg',
        termsAccepted: true,
      );

      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body['socialTicket'], 'soc');
      expect(body['token'], 'inv');
      expect(body.containsKey('password'), isFalse);
      expect(body['registrationTicket'], 'reg');
    });

    test('acceptInvite with a password sends no socialTicket', () async {
      adapter.responseBody = _env(_auth(role: 'SALON_MASTER'));

      await repo.acceptInvite(
        token: 'inv',
        password: 'Passw0rd!',
        firstName: 'О',
        lastName: 'К',
        registrationTicket: 'reg',
        termsAccepted: true,
      );

      final Map<String, dynamic> body = adapter.requests.single.body!;
      expect(body['password'], 'Passw0rd!');
      expect(body.containsKey('socialTicket'), isFalse);
    });
  });

  group('splitSuggestedName', () {
    test('null / blank / single word / multi word', () {
      expect(HttpAuthRepository.splitSuggestedName(null), ('', ''));
      expect(HttpAuthRepository.splitSuggestedName('  '), ('', ''));
      expect(HttpAuthRepository.splitSuggestedName('Олена'), ('Олена', ''));
      expect(HttpAuthRepository.splitSuggestedName('Олена Коваль'), (
        'Олена',
        'Коваль',
      ));
    });
  });
}
