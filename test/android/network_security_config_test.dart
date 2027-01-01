import 'dart:convert';
import 'dart:io';

import 'package:beautica_mobile/core/network/dio_provider.dart';
import 'package:flutter_test/flutter_test.dart';

/// File-scan guard for the phase 408 per-flavor TLS / App-Link / applicationId
/// wiring. Reads raw Android sources relative to the package root.
const String _res = 'android/app/src';
const String _stagingHost = 'beautica-backend-staging.up.railway.app';
const String _prodHost = 'api.beautica.app';

String _read(String p) {
  final File f = File(p);
  if (!f.existsSync()) throw StateError('missing $p');
  return f.readAsStringSync();
}

/// `<domain ...>HOST</domain>` values inside non-comment XML.
List<String> _domains(String xml) => RegExp(r'<domain\b[^>]*>([^<]+)</domain>')
    .allMatches(_noComments(xml))
    .map((RegExpMatch m) => m.group(1)!.trim())
    .toList();

String _noComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

/// Every `<certificates src="...">` value in [xml], either quote style.
List<String> _certSrcs(String xml) => RegExp(
  r'''<certificates\b[^>]*\bsrc\s*=\s*["']([^"']+)["']''',
).allMatches(xml).map((RegExpMatch m) => m.group(1)!).toList();

/// The bodies of every `<[tag]>` element outside comments.
List<String> _blocks(String xml, String tag) => RegExp(
  '<$tag\\b.*?</$tag>',
  dotAll: true,
).allMatches(_noComments(xml)).map((RegExpMatch m) => m.group(0)!).toList();

/// `<certificates src="...">` of the one `<domain-config>` that pins [host].
List<String> _anchorsFor(String xml, String host) {
  final String block = _blocks(
    xml,
    'domain-config',
  ).singleWhere((String b) => b.contains('>$host</domain>'));
  return _certSrcs(block);
}

/// The `@raw/` names the app's own anchor list demands of every XML.
final List<String> _appAnchors = <String>[
  for (final String asset in debugPinnedRootCertAssets)
    '@raw/${asset.split('/').last.replaceAll('.pem', '')}',
];

void main() {
  final String main = _read('$_res/main/res/xml/network_security_config.xml');
  final String staging = _read(
    '$_res/staging/res/xml/network_security_config.xml',
  );
  final String prod = _read('$_res/prod/res/xml/network_security_config.xml');
  final String debug = _read('$_res/debug/res/xml/network_security_config.xml');
  final String gradle = _read('android/app/build.gradle.kts');
  final String manifest = _read('$_res/main/AndroidManifest.xml');

  test('src/main has no <domain> pin but keeps a HTTPS-only base-config', () {
    expect(_domains(main), isEmpty);
    expect(main, contains('<base-config cleartextTrafficPermitted="false">'));
  });

  test('src/staging pins only the staging API host, with the app anchors', () {
    expect(_domains(staging), <String>[_stagingHost]);
    expect(_anchorsFor(staging, _stagingHost), unorderedEquals(_appAnchors));
  });

  test('src/prod pins only the prod API host, with the app anchors', () {
    expect(_domains(prod), <String>[_prodHost]);
    expect(_anchorsFor(prod, _prodHost), unorderedEquals(_appAnchors));
  });

  // src/debug overrides both flavor files for debug builds.
  test('src/debug anchors both API hosts with the app anchors', () {
    for (final String host in <String>[_stagingHost, _prodHost]) {
      expect(_anchorsFor(debug, host), unorderedEquals(_appAnchors));
    }
  });

  // A user CA there would let a proxy read every host the domain-config does
  // not pin; an extra anchor is a widening nobody decided on.
  test('every base-config trusts the system store and nothing else', () {
    for (final (String flavor, String xml) in <(String, String)>[
      ('main', main),
      ('staging', staging),
      ('prod', prod),
      ('debug', debug),
    ]) {
      final List<String> base = _blocks(xml, 'base-config');
      expect(base, hasLength(1), reason: flavor);
      expect(_certSrcs(base.single), <String>['system'], reason: flavor);
    }
  });

  test('release configs name no anchor beyond system and the app roots', () {
    for (final (String flavor, String xml) in <(String, String)>[
      ('staging', staging),
      ('prod', prod),
    ]) {
      expect(
        _certSrcs(_noComments(xml)),
        unorderedEquals(<String>['system', ..._appAnchors]),
        reason: flavor,
      );
    }
    // src/main is the release file of any build with no flavor override: user
    // CAs only inside <debug-overrides>, which release builds ignore.
    final String releaseMain = _blocks(main, 'debug-overrides').fold(
      _noComments(main),
      (String rest, String block) => rest.replaceAll(block, ''),
    );
    expect(_certSrcs(releaseMain), <String>['system']);
  });

  test('media hosts are NOT pinned anywhere (system trust store)', () {
    for (final String xml in <String>[main, staging, prod]) {
      for (final String d in _domains(xml)) {
        expect(d, isNot(contains('media.beautica.app')));
        expect(d, isNot(contains('r2.dev')));
        expect(d, isNot(contains('cloudflare')));
      }
    }
  });

  test('flavor configs carry no cleartext permission', () {
    expect(staging, isNot(contains('cleartextTrafficPermitted="true"')));
    expect(prod, isNot(contains('cleartextTrafficPermitted="true"')));
  });

  test('no Android source mentions the dead production Railway host', () {
    final List<File> files = Directory('android')
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (File f) =>
              !f.path.contains('/build/') &&
              !f.path.contains('/.gradle/') &&
              (f.path.endsWith('.xml') ||
                  f.path.endsWith('.kts') ||
                  f.path.endsWith('.kt') ||
                  f.path.endsWith('.java') ||
                  f.path.endsWith('.gradle')),
        )
        .toList();
    expect(files, isNotEmpty);
    for (final File f in files) {
      expect(
        utf8.decode(f.readAsBytesSync(), allowMalformed: true),
        isNot(
          contains(
            'beautica-backend-'
            'production.up.railway.app',
          ),
        ),
        reason: f.path,
      );
    }
  });

  group('build.gradle.kts flavors', () {
    test('base applicationId is com.beautica.app; namespace unchanged', () {
      expect(gradle, contains('val prodApplicationId = "com.beautica.app"'));
      expect(gradle, contains('applicationId = prodApplicationId'));
      expect(gradle, contains('namespace = "com.beautica.beautica_mobile"'));
    });

    test('staging adds the .staging suffix; prod adds none', () {
      final RegExpMatch? stagingBlock = RegExp(
        r'create\("staging"\)\s*\{(.*?)\n        \}',
        dotAll: true,
      ).firstMatch(gradle);
      final RegExpMatch? prodBlock = RegExp(
        r'create\("prod"\)\s*\{(.*?)\n        \}',
        dotAll: true,
      ).firstMatch(gradle);
      expect(stagingBlock, isNotNull);
      expect(prodBlock, isNotNull);
      expect(
        stagingBlock!.group(1),
        contains('applicationIdSuffix = ".staging"'),
      );
      // Same launcher label as prod (user 2026-10-27: no β marker).
      expect(stagingBlock.group(1), contains('"app_name", "Beautica")'));
      expect(prodBlock!.group(1), isNot(contains('applicationIdSuffix')));
      expect(prodBlock.group(1), contains('"app_name", "Beautica")'));
    });

    test('appLinkHost placeholders: prod beautica.app, staging unverified', () {
      expect(
        gradle,
        contains('manifestPlaceholders["appLinkHost"] = "beautica.app"'),
      );
      expect(
        gradle,
        contains(
          'manifestPlaceholders["appLinkHost"] = "staging.beautica.app"',
        ),
      );
    });

    test('single env dimension with exactly the two flavors', () {
      expect(gradle, contains('flavorDimensions += "env"'));
      expect(
        RegExp(
          r'create\("(\w+)"\)\s*\{\s*\n\s*dimension',
        ).allMatches(gradle).map((RegExpMatch m) => m.group(1)).toSet(),
        <String?>{'staging', 'prod'},
      );
    });
  });

  test('manifest uses the flavor placeholders for host and label', () {
    expect(manifest, contains('android:host="\${appLinkHost}"'));
    expect(manifest, contains('android:label="@string/app_name"'));
    expect(manifest, contains('android:pathPrefix="/invite/accept"'));
  });

  // User 2026-10-27: staging uses the same launcher icon as prod (the S badge was removed),
  // so no flavor may override the main icon set.
  test('no flavor overrides the main launcher icon', () {
    for (final String flavor in <String>['staging', 'prod']) {
      for (final String d in <String>[
        'mdpi',
        'hdpi',
        'xhdpi',
        'xxhdpi',
        'xxxhdpi',
      ]) {
        for (final String icon in <String>[
          'mipmap-$d/launcher_icon.png',
          'drawable-$d/ic_launcher_foreground.png',
          'drawable-$d/ic_launcher_monochrome.png',
        ]) {
          expect(
            File('$_res/$flavor/res/$icon').existsSync(),
            isFalse,
            reason: '$flavor/$icon',
          );
        }
      }
      expect(
        File('$_res/main/res/mipmap-xxxhdpi/launcher_icon.png').existsSync(),
        isTrue,
        reason: 'main icon set must exist',
      );
    }
  });
}
