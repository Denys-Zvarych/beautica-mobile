import 'package:beautica_mobile/core/config/env_guard.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:flutter_test/flutter_test.dart';

const String _prodUrl = 'https://api.beautica.app';
const String _stagingUrl = 'https://beautica-backend-staging.up.railway.app';

EnvCheckResult _check(
  String? flavor,
  String env,
  String url,
  EnvBuildMode mode,
) => checkEnvConsistency(flavor: flavor, env: env, baseUrl: url, mode: mode);

/// Mirrors EnvGuard.assertConsistent's throw/log decision for a given mode.
void _run(EnvCheckResult r, EnvBuildMode m) => EnvGuard.apply(r, m);

void main() {
  group('release / profile (throwing semantics)', () {
    for (final EnvBuildMode m in <EnvBuildMode>[
      EnvBuildMode.release,
      EnvBuildMode.profile,
    ]) {
      test('${m.name}: prod flavor + prod env + prod host -> ok', () {
        final r = _check('prod', 'prod', _prodUrl, m);
        expect(r.ok, isTrue);
        expect(() => _run(r, m), returnsNormally);
      });

      test('${m.name}: staging flavor + staging env + staging host -> ok', () {
        final r = _check('staging', 'staging', _stagingUrl, m);
        expect(r.ok, isTrue);
        expect(() => _run(r, m), returnsNormally);
      });

      test('${m.name}: prod flavor + staging host -> throws', () {
        final r = _check('prod', 'prod', _stagingUrl, m);
        expect(r.ok, isFalse);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: staging flavor + prod host -> throws', () {
        final r = _check('staging', 'staging', _prodUrl, m);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: staging flavor + prod env + prod host -> throws', () {
        final r = _check('staging', 'prod', _prodUrl, m);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: prod flavor + staging env -> throws', () {
        final r = _check('prod', 'staging', _prodUrl, m);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: missing appFlavor -> throws', () {
        final r = _check(null, 'staging', _stagingUrl, m);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: unknown flavor -> throws', () {
        final r = _check('qa', 'qa', _stagingUrl, m);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: staging flavor + private host -> throws', () {
        final r = _check('staging', 'staging', 'http://10.0.2.2:8080', m);
        expect(() => _run(r, m), throwsStateError);
      });
    }
  });

  group('BEAUTICA_MEDIA_ORIGIN per-flavor allow-list (phase 430)', () {
    EnvCheckResult media(String flavor, String raw, EnvBuildMode m) =>
        checkEnvConsistency(
          flavor: flavor,
          env: flavor,
          baseUrl: flavor == 'prod' ? _prodUrl : _stagingUrl,
          mode: m,
          mediaHosts: MediaConfig.parseForTest(raw),
        );

    for (final m in [EnvBuildMode.release, EnvBuildMode.profile]) {
      test('${m.name}: prod flavor + staging media host -> throws', () {
        final r = media('prod', 'media-staging.beautica.app', m);
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('BEAUTICA_MEDIA_ORIGIN'));
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: prod flavor + prod media host -> ok', () {
        expect(media('prod', 'media.beautica.app', m).ok, isTrue);
      });

      test('${m.name}: staging flavor + staging media host -> ok', () {
        final r = media('staging', 'media-staging.beautica.app', m);
        expect(r.errors, isEmpty);
      });

      test('${m.name}: staging flavor + dropped legacy r2.dev host -> '
          'throws', () {
        final r = media(
          'staging',
          'pub-6d1bb68a80bf4d5da719f8154f3c1c4c.r2.dev',
          m,
        );
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('BEAUTICA_MEDIA_ORIGIN'));
        expect(
          r.errors.single,
          contains('pub-6d1bb68a80bf4d5da719f8154f3c1c4c.r2.dev'),
        );
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: staging flavor + unknown media host -> throws', () {
        final r = media(
          'staging',
          'media-staging.beautica.app,evil.example',
          m,
        );
        expect(r.errors.single, contains('evil.example'));
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: staging flavor + full https URL form of the staging '
          'media host -> ok (scheme stripped)', () {
        final r = media('staging', 'https://media-staging.beautica.app', m);
        expect(r.errors, isEmpty);
      });

      test('${m.name}: empty media set (no define) -> ok', () {
        expect(media('staging', '', m).ok, isTrue);
      });
    }

    test('debug: off-list media host is not reported (local overrides)', () {
      final r = media('staging', 'pub-devbucket.r2.dev', EnvBuildMode.debug);
      expect(r.ok, isTrue);
    });

    test('debug: prod flavor + staging media host -> fatal, throws', () {
      final r = media('prod', 'media-staging.beautica.app', EnvBuildMode.debug);
      expect(r.errors.single, contains('BEAUTICA_MEDIA_ORIGIN'));
      expect(r.fatalInEveryMode, isTrue);
      expect(() => _run(r, EnvBuildMode.debug), throwsStateError);
    });

    test('debug: prod flavor + prod media host -> ok', () {
      expect(
        media('prod', 'media.beautica.app', EnvBuildMode.debug).ok,
        isTrue,
      );
    });

    test('debug: staging flavor + unknown media host -> allowed, no throw', () {
      final r = media('staging', 'evil.example', EnvBuildMode.debug);
      expect(r.ok, isTrue);
      expect(r.fatalInEveryMode, isFalse);
      expect(() => _run(r, EnvBuildMode.debug), returnsNormally);
    });
  });

  group('prod flavor refuses dev hosts in EVERY mode', () {
    for (final EnvBuildMode m in EnvBuildMode.values) {
      for (final String url in <String>[
        'http://10.0.2.2:8080',
        'http://localhost:8080',
        'http://127.0.0.1:8080',
        'http://192.168.56.101:8080',
        'http://172.16.0.5',
        _stagingUrl,
        'https://api-staging.beautica.app',
      ]) {
        test('${m.name}: prod + $url -> throws', () {
          final r = _check('prod', 'prod', url, m);
          expect(r.ok, isFalse);
          expect(r.fatalInEveryMode, isTrue);
          expect(() => _run(r, m), throwsStateError);
        });
      }
    }
  });

  group('debug (logging semantics)', () {
    const EnvBuildMode m = EnvBuildMode.debug;

    test('missing appFlavor -> ok, nothing thrown (plain flutter run)', () {
      final r = _check(null, 'staging', 'http://localhost:8080', m);
      expect(r.ok, isTrue);
      expect(() => _run(r, m), returnsNormally);
    });

    test(
      'staging flavor + local backend override -> ok (documented dev flow)',
      () {
        final r = _check('staging', 'staging', 'http://10.0.2.2:8080', m);
        expect(r.ok, isTrue);
      },
    );

    test('staging flavor + prod host -> mismatch is logged, not thrown', () {
      final r = _check('staging', 'staging', _prodUrl, m);
      expect(r.ok, isFalse);
      expect(r.fatalInEveryMode, isFalse);
      expect(() => _run(r, m), returnsNormally);
    });

    test('env/flavor disagreement -> logged, not thrown', () {
      final r = _check('staging', 'prod', _stagingUrl, m);
      expect(r.ok, isFalse);
      expect(() => _run(r, m), returnsNormally);
    });

    test('prod + prod host -> ok', () {
      expect(_check('prod', 'prod', _prodUrl, m).ok, isTrue);
    });
  });

  test('allow-list pins exactly the two API hosts', () {
    expect(kEnvApiHosts, <String, String>{
      'staging': 'beautica-backend-staging.up.railway.app',
      'prod': 'api.beautica.app',
    });
  });

  // M515 (AUTH-D14) — an App Check debug token bypasses attestation.
  group('APP_CHECK_DEBUG_TOKEN', () {
    EnvCheckResult withToken(EnvBuildMode m, String token) =>
        checkEnvConsistency(
          flavor: 'staging',
          env: 'staging',
          baseUrl: _stagingUrl,
          mode: m,
          appCheckDebugToken: token,
        );

    for (final EnvBuildMode m in <EnvBuildMode>[
      EnvBuildMode.release,
      EnvBuildMode.profile,
    ]) {
      test('${m.name}: a debug token is refused and throws', () {
        final r = withToken(m, 'uuid-1');
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('APP_CHECK_DEBUG_TOKEN'));
        expect(() => _run(r, m), throwsStateError);
      });
    }

    test('debug: a debug token is allowed', () {
      expect(withToken(EnvBuildMode.debug, 'uuid-1').ok, isTrue);
    });

    test('release without a token -> ok', () {
      expect(withToken(EnvBuildMode.release, '').ok, isTrue);
    });
  });

  group('BEAUTICA_NOTE_MEDIA_ORIGIN exact pin (M623 D6)', () {
    // Prod bucket is EU-jurisdiction; the staging bucket is not.
    const Map<String, String> pinnedByEnv = <String, String>{
      'staging': '70cea10b7e343c304306e7265c2dad96.r2.cloudflarestorage.com',
      'prod': '70cea10b7e343c304306e7265c2dad96.eu.r2.cloudflarestorage.com',
    };
    EnvCheckResult note(String flavor, Set<String> hosts, EnvBuildMode m) =>
        checkEnvConsistency(
          flavor: flavor,
          env: flavor,
          baseUrl: flavor == 'prod' ? _prodUrl : _stagingUrl,
          mode: m,
          noteMediaHosts: hosts,
        );

    for (final String f in <String>['staging', 'prod']) {
      test('$f release: the pinned host passes', () {
        expect(
          note(f, <String>{pinnedByEnv[f]!}, EnvBuildMode.release).ok,
          isTrue,
        );
      });
      test('$f release: the OTHER env\'s jurisdiction host is refused', () {
        final String other = pinnedByEnv[f == 'prod' ? 'staging' : 'prod']!;
        expect(note(f, <String>{other}, EnvBuildMode.release).ok, isFalse);
      });
      test('$f release: empty (fail-closed) passes', () {
        expect(note(f, <String>{}, EnvBuildMode.release).ok, isTrue);
      });
      test('$f release: another r2 host is refused', () {
        final r = note(f, <String>{
          '0123.eu.r2.cloudflarestorage.com',
        }, EnvBuildMode.release);
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('BEAUTICA_NOTE_MEDIA_ORIGIN'));
      });
      test('$f release: a non-r2 host is refused', () {
        expect(
          note(f, <String>{'media.beautica.app'}, EnvBuildMode.release).ok,
          isFalse,
        );
      });
    }

    test('prod flavor refuses a wrong host even in debug (fatal)', () {
      final r = note('prod', <String>{'evil.example.com'}, EnvBuildMode.debug);
      expect(r.ok, isFalse);
      expect(r.fatalInEveryMode, isTrue);
    });
  });

  group('BEAUTICA_APP_STORE_ID digits or empty (phase 639 D3)', () {
    EnvCheckResult withId(EnvBuildMode m, String id) => checkEnvConsistency(
      flavor: 'staging',
      env: 'staging',
      baseUrl: _stagingUrl,
      mode: m,
      appStoreId: id,
    );

    for (final EnvBuildMode m in <EnvBuildMode>[
      EnvBuildMode.release,
      EnvBuildMode.profile,
    ]) {
      for (final String bad in <String>['abc', '12a', '-1', ' 123', '1.5']) {
        test('${m.name}: non-digit id "$bad" is refused and throws', () {
          final r = withId(m, bad);
          expect(r.ok, isFalse);
          expect(r.errors.single, contains('BEAUTICA_APP_STORE_ID'));
          expect(() => _run(r, m), throwsStateError);
        });
      }

      test('${m.name}: digits and empty pass', () {
        expect(withId(m, '1234567890').ok, isTrue);
        expect(withId(m, '').ok, isTrue);
      });
    }

    test('debug: a non-digit id is tolerated', () {
      expect(withId(EnvBuildMode.debug, 'abc').ok, isTrue);
    });
  });
  group('GOOGLE_SERVER_CLIENT_ID pinned per flavor (phase 676 D2)', () {
    EnvCheckResult withId(
      EnvBuildMode m,
      String? id, {
      String flavor = 'staging',
    }) => checkEnvConsistency(
      flavor: flavor,
      env: flavor,
      baseUrl: flavor == 'prod' ? _prodUrl : _stagingUrl,
      mode: m,
      googleServerClientId: id,
    );

    for (final EnvBuildMode m in <EnvBuildMode>[
      EnvBuildMode.release,
      EnvBuildMode.profile,
    ]) {
      test('${m.name}: the pinned id of each flavor passes', () {
        expect(withId(m, kEnvGoogleServerClientIds['staging']).ok, isTrue);
        expect(
          withId(m, kEnvGoogleServerClientIds['prod'], flavor: 'prod').ok,
          isTrue,
        );
      });

      test('${m.name}: a well-formed id that is NOT the pinned one throws', () {
        final r = withId(m, 'other-1.apps.googleusercontent.com');
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('GOOGLE_SERVER_CLIENT_ID'));
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: the other flavor\'s pinned id throws', () {
        final r = withId(m, kEnvGoogleServerClientIds['prod']);
        expect(r.ok, isFalse);
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: an empty id throws', () {
        final r = withId(m, '');
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('empty'));
        expect(() => _run(r, m), throwsStateError);
      });

      test('${m.name}: a non-Web (no googleusercontent suffix) id throws', () {
        final r = withId(m, '153081588001-abc');
        expect(r.ok, isFalse);
        expect(r.errors.single, contains('googleusercontent'));
        expect(() => _run(r, m), throwsStateError);
      });
    }

    test('debug: an empty / foreign id is tolerated (staging fallback)', () {
      expect(withId(EnvBuildMode.debug, '').ok, isTrue);
      expect(withId(EnvBuildMode.debug, 'zzz').ok, isTrue);
    });

    test('the pinned ids are Web ids and differ per flavor', () {
      for (final String id in kEnvGoogleServerClientIds.values) {
        expect(id.endsWith(kGoogleClientIdSuffix), isTrue);
      }
      expect(
        kEnvGoogleServerClientIds['staging'],
        isNot(kEnvGoogleServerClientIds['prod']),
      );
    });
  });
}
