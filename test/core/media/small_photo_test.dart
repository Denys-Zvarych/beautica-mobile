// Phase 758 — which address a box loads (D3–D5) and which original stands
// behind a small-copy address.

import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/small_photo.dart';
import 'package:flutter_test/flutter_test.dart';

const String _host = 'media.test';
const String _noteHost = 'notes.test';
const String _r2 = 'pub-abc.r2.dev';

String _opts(int n) =>
    '/cdn-cgi/image/fit=scale-down,width=$n,height=$n,quality=80,'
    'format=webp,metadata=none,anim=false';

const String _portfolio = 'https://$_host/portfolio/m/1.jpg';

void main() {
  setUp(() {
    MediaConfig.debugSmallPhotos = true;
    MediaConfig.debugPublicHosts = <String>{_host, _r2, _noteHost};
    MediaConfig.debugAllowedHosts = <String>{_host, _r2, _noteHost};
    MediaConfig.debugNoteHosts = <String>{_noteHost};
  });
  tearDown(() {
    MediaConfig.debugSmallPhotos = null;
    MediaConfig.debugPublicHosts = null;
    MediaConfig.debugAllowedHosts = null;
    MediaConfig.debugNoteHosts = null;
  });

  group('photoUrlForBox', () {
    final String small = 'https://$_host${_opts(720)}/portfolio/m/1.jpg';

    test('480 px is small, 481 px on either side is not; no height is not', () {
      expect(photoUrlForBox(_portfolio, 480, 480), small);
      expect(photoUrlForBox(_portfolio, 481, 480), _portfolio);
      expect(photoUrlForBox(_portfolio, 480, 481), _portfolio);
      expect(photoUrlForBox(_portfolio, 100, null), _portfolio);
    });

    test('real portfolio tile sizes are all small', () {
      for (final (double width, double dpr) in <(double, double)>[
        (411, 3.5),
        (360, 4),
        (411, 2.625),
        (480, 3),
      ]) {
        final int px = ((width - 56) / 3 * dpr).round();
        expect(
          photoUrlForBox(_portfolio, px, px),
          small,
          reason: '$width@$dpr',
        );
      }
    });

    test('each folder has its own size', () {
      for (final (String folder, int size) in <(String, int)>[
        ('portfolio', 720),
        ('avatars', 480),
        ('salons', 480),
      ]) {
        expect(
          photoUrlForBox('https://$_host/$folder/a/b.png', 200, 200),
          'https://$_host${_opts(size)}/$folder/a/b.png',
        );
      }
    });

    test('other folders, queries, escapes, ports and schemes stay', () {
      for (final String url in <String>[
        'https://$_host/services/a.jpg',
        'https://$_host/catalog/category-icons/NAILS/a.svg',
        '$_portfolio?x=1',
        '$_portfolio#f',
        'https://$_host/portfolio/a%2Fb.jpg',
        'https://$_host/portfolio/../avatars/b.jpg',
        'https://$_host/portfolio/a b.jpg',
        'https://$_host:8443/portfolio/a.jpg',
        'http://$_host/portfolio/a.jpg',
        'https://evil.test/portfolio/a.jpg',
      ]) {
        expect(photoUrlForBox(url, 200, 200), url);
      }
    });

    test('r2.dev host has no copies', () {
      const String url = 'https://$_r2/portfolio/a.jpg';
      expect(photoUrlForBox(url, 200, 200), url);
    });

    test('a note host that is also public has no copies', () {
      const String url = 'https://$_noteHost/portfolio/a.jpg';
      expect(photoUrlForBox(url, 200, 200), url);
    });

    test('a cacheKey on a public host has no copy', () {
      expect(
        photoUrlForBox(_portfolio, 200, 200, cacheKey: 'client-note-photo:1'),
        _portfolio,
      );
    });

    test('a host allowed but not public has no copy', () {
      MediaConfig.debugAllowedHosts = <String>{_host, 'private.test'};
      const String url = 'https://private.test/portfolio/a.jpg';
      expect(photoUrlForBox(url, 200, 200), url);
    });

    test('switch off: unchanged', () {
      MediaConfig.debugSmallPhotos = false;
      expect(photoUrlForBox(_portfolio, 200, 200), _portfolio);
    });
  });

  group('originalOf', () {
    test('gives back the exact link', () {
      for (final String url in <String>[
        _portfolio,
        'https://$_host/avatars/u/1.webp',
        'https://$_host/salons/s/logo.png',
      ]) {
        final String small = photoUrlForBox(url, 200, 200);
        expect(small, isNot(url));
        expect(originalOf(Uri.parse(small)).toString(), url);
      }
    });

    test('null for anything that is not exactly ours', () {
      final String o7 = _opts(720);
      final String o4 = _opts(480);
      for (final String url in <String>[
        _portfolio,
        'https://$_host/cdn-cgi/image/width=50/portfolio/a.jpg',
        'https://$_host/cdn-cgi/image/width=720,fit=scale-down,height=720,'
            'quality=80,format=webp,metadata=none,anim=false/portfolio/a.jpg',
        'https://$_host$o7/avatars/a.jpg',
        'https://$_host$o4/portfolio/a.jpg',
        'https://$_host$o7/services/a.jpg',
        'https://evil.test$o7/portfolio/a.jpg',
        'https://private.test$o7/portfolio/a.jpg',
        'http://$_host$o7/portfolio/a.jpg',
        'https://$_host:8443$o7/portfolio/a.jpg',
        'https://$_host$o7/portfolio/a.jpg?x=1',
        'https://$_host$o7/portfolio/a.jpg#f',
        'https://$_host$o7/portfolio%2Fa.jpg',
        'https://$_host$o7/portfolio/a%20b.jpg',
        'https://$_host$o7/portfolio/../avatars/a.jpg',
        'https://$_host$o7/portfolio/a..b.jpg',
        'https://$_host$o7/https://$_host/portfolio/a.jpg',
        'https://$_host$o7//portfolio/a.jpg',
      ]) {
        expect(originalOf(Uri.parse(url)), isNull, reason: url);
      }
    });

    test('null for a note host that is not public', () {
      MediaConfig.debugPublicHosts = <String>{_host};
      expect(
        originalOf(
          Uri.parse('https://$_noteHost${_opts(720)}/portfolio/a.jpg'),
        ),
        isNull,
      );
    });
  });
}
