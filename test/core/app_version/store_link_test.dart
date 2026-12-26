// Phase 438 D5 — the store-URL sanitizer and the market:// → https order.

import 'package:beautica_mobile/core/app_version/store_link.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  final Uri fallback = Uri.parse(kPlayStoreFallbackUrl);

  group('sanitizedStoreUri', () {
    test('an https play.google.com URL is kept verbatim', () {
      const String url =
          'https://play.google.com/store/apps/details?id=com.beautica.app';
      expect(sanitizedStoreUri(url), Uri.parse(url));
    });

    test('extra harmless query params (hl) on the allowed listing are kept', () {
      const String url =
          'https://play.google.com/store/apps/details?id=com.beautica.app&hl=uk';
      expect(sanitizedStoreUri(url), Uri.parse(url));
    });

    final Map<String, String?> rejected = <String, String?>{
      'null': null,
      'empty': '',
      'http (not https)': 'http://play.google.com/store/apps/details?id=x',
      'another host': 'https://evil.example/store/apps/details?id=x',
      'look-alike host': 'https://play.google.com.evil.example/x',
      'subdomain': 'https://www.play.google.com/x',
      'user-info trick': 'https://play.google.com@evil.example/x',
      'explicit port': 'https://play.google.com:8443/x',
      'intent scheme': 'intent://details?id=x#Intent;scheme=market;end',
      'javascript': 'javascript:alert(1)',
      'relative': '/store/apps/details?id=x',
      'garbage': '::::',
      'Play host, other path': 'https://play.google.com/x',
      'Play host, developer page':
          'https://play.google.com/store/apps/dev?id=com.beautica.app',
      'Play host, path suffix':
          'https://play.google.com/store/apps/details/x?id=com.beautica.app',
      'Play host, redirect-ish path':
          'https://play.google.com/url?q=https://evil.example',
      'listing, no id': 'https://play.google.com/store/apps/details',
      'listing, empty id': 'https://play.google.com/store/apps/details?id=',
      'listing, other app id':
          'https://play.google.com/store/apps/details?id=com.evil.app',
      'listing, staging id':
          'https://play.google.com/store/apps/details?id=com.beautica.app.staging',
      'listing, duplicate id':
          'https://play.google.com/store/apps/details'
          '?id=com.beautica.app&id=com.evil.app',
      'listing, case-variant id':
          'https://play.google.com/store/apps/details?id=COM.BEAUTICA.APP',
      'listing, fragment':
          'https://play.google.com/store/apps/details?id=com.beautica.app#x',
    };
    for (final MapEntry<String, String?> e in rejected.entries) {
      test('${e.key} → the hard-coded prod Play URL', () {
        expect(sanitizedStoreUri(e.value), fallback);
      });
    }
  });

  test('marketUriFor builds market://details?id=<package>', () {
    expect(
      marketUriFor('com.beautica.app').toString(),
      'market://details?id=com.beautica.app',
    );
  });

  group('openStoreListing', () {
    late List<(Uri, LaunchMode)> calls;

    StoreUrlLauncher launcher(List<Object> results) {
      int i = 0;
      return (Uri uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
        calls.add((uri, mode));
        final Object r = results[i++];
        if (r is Exception) throw r;
        return r as bool;
      };
    }

    setUp(() => calls = <(Uri, LaunchMode)>[]);

    test('market:// first; stops when it launches', () async {
      final bool ok = await openStoreListing(
        storeUrl: kPlayStoreFallbackUrl,
        launcher: launcher(<Object>[true]),
      );
      expect(ok, isTrue);
      expect(calls.single.$1.scheme, 'market');
      expect(calls.single.$2, LaunchMode.externalApplication);
    });

    test('market:// fails → the validated storeUrl', () async {
      const String store =
          'https://play.google.com/store/apps/details?id=com.beautica.app&hl=uk';
      final bool ok = await openStoreListing(
        storeUrl: store,
        launcher: launcher(<Object>[false, true]),
      );
      expect(ok, isTrue);
      expect(calls.map(((Uri, LaunchMode) c) => c.$1.toString()), <String>[
        'market://details?id=com.beautica.app',
        store,
      ]);
    });

    test('a non-Play storeUrl is NEVER launched', () async {
      await openStoreListing(
        storeUrl: 'https://evil.example/apk',
        launcher: launcher(<Object>[false, false]),
      );
      expect(
        calls.map(((Uri, LaunchMode) c) => c.$1.host),
        isNot(contains('evil.example')),
      );
      expect(calls.last.$1, fallback);
    });

    test('market:// targets the sanitized listing id — never a tampered '
        'id', () async {
      await openStoreListing(
        storeUrl: 'https://play.google.com/store/apps/details?id=com.evil.app',
        launcher: launcher(<Object>[false, false]),
      );
      expect(calls.map(((Uri, LaunchMode) c) => c.$1.toString()), <String>[
        'market://details?id=com.beautica.app',
        kPlayStoreFallbackUrl,
      ]);
    });

    test('a throwing launch falls through; both failing → false', () async {
      final bool ok = await openStoreListing(
        storeUrl: kPlayStoreFallbackUrl,
        launcher: launcher(<Object>[Exception('no activity'), false]),
      );
      expect(ok, isFalse);
      expect(calls, hasLength(2));
    });
  });

  group('App Store (phase 639 D2)', () {
    const Set<String> allowed = <String>{'123'};

    test('regex accepts the https listing, with and without storefront', () {
      for (final String url in <String>[
        'https://apps.apple.com/ua/app/beautica/id123',
        'https://apps.apple.com/app/beautica/id123',
        'https://apps.apple.com/app/id123',
        'https://apps.apple.com/ua/app/beautica/id123?l=uk',
        'https://apps.apple.com/app/id123?mt=8',
        '  https://apps.apple.com/app/id123  ',
      ]) {
        expect(allowedAppStoreId(url, allowedIds: allowed), '123', reason: url);
      }
    });

    final Map<String, String?> rejected = <String, String?>{
      'null': null,
      'empty': '',
      'http': 'http://apps.apple.com/ua/app/beautica/id123',
      'other host': 'https://evil.example/ua/app/beautica/id123',
      'look-alike host': 'https://apps.apple.com.evil.example/app/id123',
      'user-info trick': 'https://apps.apple.com@evil.example/app/id123',
      'explicit port': 'https://apps.apple.com:8443/app/id123',
      'missing id': 'https://apps.apple.com/ua/app/beautica',
      'empty id': 'https://apps.apple.com/ua/app/beautica/id',
      'non-digit id': 'https://apps.apple.com/ua/app/beautica/idabc',
      'id with letter suffix': 'https://apps.apple.com/app/id123abc',
      'wrong path': 'https://apps.apple.com/developer/beautica/id123',
      'itms scheme': 'itms-apps://apps.apple.com/app/id123',
      'id not allow-listed': 'https://apps.apple.com/app/id999',
    };
    for (final MapEntry<String, String?> e in rejected.entries) {
      test('${e.key} → no id', () {
        expect(allowedAppStoreId(e.value, allowedIds: allowed), isNull);
      });
    }

    test('an empty allow-list opens nothing', () {
      expect(allowedAppStoreId('https://apps.apple.com/app/id123'), isNull);
      expect(kAllowedAppStoreIds, isEmpty); // define is empty in tests
    });

    test('resolveAppStoreId falls back to the single allowed id only', () {
      const String bad = 'https://evil.example/app/id999';
      expect(resolveAppStoreId(bad, allowedIds: allowed), '123');
      expect(resolveAppStoreId(null, allowedIds: allowed), '123');
      expect(
        resolveAppStoreId(
          'https://apps.apple.com/app/id999',
          allowedIds: allowed,
        ),
        '123',
      );
      expect(resolveAppStoreId(bad, allowedIds: const <String>{}), isNull);
      expect(
        resolveAppStoreId(bad, allowedIds: const <String>{'1', '2'}),
        isNull,
      );
      expect(
        resolveAppStoreId(
          'https://apps.apple.com/app/id2',
          allowedIds: const <String>{'1', '2'},
        ),
        '2',
      );
    });

    test('builds itms-apps:// and https listing URIs', () {
      expect(
        appStoreAppUriFor('123').toString(),
        'itms-apps://apps.apple.com/app/id123',
      );
      expect(
        appStoreWebUriFor('123').toString(),
        'https://apps.apple.com/app/id123',
      );
    });

    group('openStoreListing on iPhone', () {
      late List<Uri> calls;

      StoreUrlLauncher launcher(List<bool> results) {
        int i = 0;
        return (Uri uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
          calls.add(uri);
          return results[i++];
        };
      }

      setUp(() {
        calls = <Uri>[];
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      });
      tearDown(() => debugDefaultTargetPlatformOverride = null);

      test('itms-apps:// first; stops when it launches', () async {
        final bool ok = await openStoreListing(
          storeUrl: 'https://apps.apple.com/ua/app/beautica/id123',
          allowedAppStoreIds: allowed,
          launcher: launcher(<bool>[true]),
        );
        expect(ok, isTrue);
        expect(calls.single.toString(), 'itms-apps://apps.apple.com/app/id123');
      });

      test('itms-apps:// fails → the https listing', () async {
        final bool ok = await openStoreListing(
          storeUrl: 'https://apps.apple.com/ua/app/beautica/id123',
          allowedAppStoreIds: allowed,
          launcher: launcher(<bool>[false, true]),
        );
        expect(ok, isTrue);
        expect(calls.map((Uri u) => u.toString()), <String>[
          'itms-apps://apps.apple.com/app/id123',
          'https://apps.apple.com/app/id123',
        ]);
      });

      test('a non-allow-listed id opens the single allowed id', () async {
        final bool ok = await openStoreListing(
          storeUrl: 'https://apps.apple.com/app/id999',
          allowedAppStoreIds: allowed,
          launcher: launcher(<bool>[true]),
        );
        expect(ok, isTrue);
        expect(calls.single.toString(), 'itms-apps://apps.apple.com/app/id123');
      });

      test('a bad URL with one allowed id opens that id', () async {
        final bool ok = await openStoreListing(
          storeUrl: 'https://evil.example/x',
          allowedAppStoreIds: allowed,
          launcher: launcher(<bool>[false, true]),
        );
        expect(ok, isTrue);
        expect(calls.map((Uri u) => u.toString()), <String>[
          'itms-apps://apps.apple.com/app/id123',
          'https://apps.apple.com/app/id123',
        ]);
      });

      test(
        'a bad URL with an empty or multi-id allow-list opens nothing',
        () async {
          for (final Set<String> ids in <Set<String>>{
            const <String>{},
            const <String>{'1', '2'},
          }) {
            final bool ok = await openStoreListing(
              storeUrl: 'https://evil.example/x',
              allowedAppStoreIds: ids,
              launcher: launcher(<bool>[true]),
            );
            expect(ok, isFalse);
          }
          expect(calls, isEmpty);
        },
      );

      test(
        'an empty allow-list (the shipped default) launches nothing',
        () async {
          final bool ok = await openStoreListing(
            storeUrl: 'https://apps.apple.com/app/id123',
            launcher: launcher(<bool>[true]),
          );
          expect(ok, isFalse);
          expect(calls, isEmpty);
        },
      );

      test('the Android Play URL is never launched on iPhone', () async {
        await openStoreListing(
          storeUrl: kPlayStoreFallbackUrl,
          allowedAppStoreIds: allowed,
          launcher: launcher(<bool>[true]),
        );
        expect(calls.map((Uri u) => u.scheme), everyElement(isNot('market')));
        expect(calls.single.toString(), 'itms-apps://apps.apple.com/app/id123');
      });
    });

    test('android keeps market:// first with an allow-list set', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final List<Uri> calls = <Uri>[];
      await openStoreListing(
        storeUrl: kPlayStoreFallbackUrl,
        allowedAppStoreIds: allowed,
        launcher:
            (Uri uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
              calls.add(uri);
              return true;
            },
      );
      expect(calls.single.toString(), 'market://details?id=com.beautica.app');
    });
  });
}
