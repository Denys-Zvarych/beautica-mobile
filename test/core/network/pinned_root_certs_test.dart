// Phase 798 (REL-46) — the API's trust anchors: exactly ISRG Root X1, X2, YR
// and YE. A wrong file would let a stranger in; a broken one stops the app at
// start in release. The intermediates in test/fixtures/certs are the public
// ones from the live chains (2027-01-02).
import 'dart:convert';
import 'dart:io';

import 'package:beautica_mobile/core/network/dio_provider.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_test/flutter_test.dart';

/// SHA-256 of the DER bytes. YR / YE: phase 798 D2.
const Map<String, String> _sha256 = <String, String>{
  'isrg_root_x1.pem':
      '96BCEC06264976F37460779ACF28C5A7CFE8A3C0AAE11A8FFCEE05C0BDDF08C6',
  'isrg_root_x2.pem':
      '69729B8E15A86EFC177A57AFB7171DFC64ADD28C2FCA8CF1507E34453CCB1470',
  'isrg_root_yr.pem':
      'E57B7E6F150C419102E8D5C055729FF967B9D1A829BF00CEC89CA604EBF4A86F',
  'isrg_root_ye.pem':
      'E14FFCAD5B0025731006CAA43A121A22D8E9700F4FB9CF852F02A708AA5D5666',
};

const String _raw = 'android/app/src/main/res/raw';
const String _fixtures = 'test/fixtures/certs';

final RegExp _onePem = RegExp(
  r'^-----BEGIN CERTIFICATE-----\r?\n([A-Za-z0-9+/=\r\n]+)'
  r'-----END CERTIFICATE-----\s*$',
);

String _name(String path) => path.split('/').last;

/// `openssl verify` with [root] as the only trust anchor: the system store is
/// switched off, and the clock is ignored so the fixtures never expire.
Future<bool> _verifies(String intermediate, String root) async {
  final ProcessResult r = await Process.run(
    'openssl',
    <String>[
      'verify',
      '-no_check_time',
      '-CAfile',
      'assets/certs/$root',
      '$_fixtures/$intermediate',
    ],
    environment: <String, String>{
      'SSL_CERT_FILE': '/nonexistent',
      'SSL_CERT_DIR': '/nonexistent',
    },
  );
  return r.exitCode == 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => debugSetCachedSecurityContext(null));

  test('the app anchors exactly the four ISRG roots', () {
    expect(
      debugPinnedRootCertAssets,
      unorderedEquals(<String>[
        for (final String f in _sha256.keys) 'assets/certs/$f',
      ]),
    );
  });

  test('each file is one certificate with the pinned SHA-256', () {
    for (final String asset in debugPinnedRootCertAssets) {
      // A second block appended to a file would be trusted as well.
      final RegExpMatch? pem = _onePem.firstMatch(
        File(asset).readAsStringSync(),
      );
      expect(pem, isNotNull, reason: '$asset: not exactly one PEM block');
      final List<int> der = base64.decode(
        pem!.group(1)!.replaceAll(RegExp(r'\s'), ''),
      );
      expect(
        sha256.convert(der).toString().toUpperCase(),
        _sha256[_name(asset)],
        reason: asset,
      );
    }
  });

  test('the res/raw copies are the same files, byte for byte', () {
    final List<String> rawPems = Directory(_raw)
        .listSync()
        .map((FileSystemEntity e) => _name(e.path))
        .where((String n) => n.endsWith('.pem'))
        .toList();
    expect(rawPems, unorderedEquals(debugPinnedRootCertAssets.map(_name)));
    for (final String asset in debugPinnedRootCertAssets) {
      expect(
        File('$_raw/${_name(asset)}').readAsBytesSync(),
        File(asset).readAsBytesSync(),
        reason: asset,
      );
    }
  });

  test('initCertPinning loads all four from the bundle and pins', () async {
    // In debug a load failure is swallowed and no context is cached, which
    // leaves the adapter unpinned.
    await initCertPinning();
    final Dio dio = Dio();

    applyCertPinning(dio);

    final HttpClientAdapter adapter = dio.httpClientAdapter;
    expect(
      adapter is IOHttpClientAdapter ? adapter.createHttpClient : null,
      isNotNull,
    );
  });

  group('the new roots alone carry the live intermediates', () {
    for (final (String intermediate, String root) in <(String, String)>[
      ('le_yr2.pem', 'isrg_root_yr.pem'),
      ('le_ye2.pem', 'isrg_root_ye.pem'),
    ]) {
      test('$intermediate verifies with $root and no other', () async {
        for (final String anchor in _sha256.keys) {
          expect(
            await _verifies(intermediate, anchor),
            anchor == root,
            reason: '$intermediate against $anchor',
          );
        }
      });
    }
  });
}
