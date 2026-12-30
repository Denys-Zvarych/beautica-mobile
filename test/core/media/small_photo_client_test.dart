// Phase 758 — every row of the `SmallPhotoClient` table, and the wiring of the
// two cache managers' client builders.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/small_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const String _host = 'media.test';
const String _original = 'https://$_host/portfolio/a.jpg';
const String _small =
    'https://$_host/cdn-cgi/image/fit=scale-down,width=720,height=720,'
    'quality=80,format=webp,metadata=none,anim=false/portfolio/a.jpg';

/// One request as the socket client saw it (headers copied at send time).
typedef _Seen = ({Uri url, Map<String, String> headers, bool follows});

final class _Inner extends http.BaseClient {
  _Inner(this.answer);

  final Object Function(http.BaseRequest request) answer;
  final List<_Seen> seen = <_Seen>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    seen.add((
      url: request.url,
      headers: <String, String>{
        for (final MapEntry<String, String> e in request.headers.entries)
          e.key.toLowerCase(): e.value,
      },
      follows: request.followRedirects,
    ));
    final Object a = answer(request);
    if (a is http.StreamedResponse) return a;
    throw a;
  }
}

http.StreamedResponse _res(
  int status, {
  String? type = 'image/webp',
  List<int> body = const <int>[1, 2, 3],
  int? length,
}) => http.StreamedResponse(
  Stream<List<int>>.fromIterable(<List<int>>[body]),
  status,
  contentLength: length ?? body.length,
  headers: <String, String>{'content-type': ?type},
);

bool _isSmall(http.BaseRequest r) => r.url.path.startsWith('/cdn-cgi/');

Future<http.StreamedResponse> _get(
  http.Client client, [
  String url = _small,
  Map<String, String> headers = const <String, String>{},
]) => client.send(http.Request('GET', Uri.parse(url))..headers.addAll(headers));

void main() {
  setUp(() {
    MediaConfig.debugPublicHosts = <String>{_host};
    MediaConfig.debugAllowedHosts = <String>{_host};
  });
  tearDown(() {
    MediaConfig.debugPublicHosts = null;
    MediaConfig.debugAllowedHosts = null;
  });

  test('not a small address: passed through, no added header', () async {
    final _Inner inner = _Inner((_) => _res(403, type: 'text/html'));
    final http.StreamedResponse r = await _get(
      SmallPhotoClient(inner),
      _original,
    );
    expect(r.statusCode, 403);
    expect(inner.seen.single.url.toString(), _original);
    expect(inner.seen.single.headers.containsKey('accept'), isFalse);
  });

  test('a small address is asked with exactly Accept: image/webp', () async {
    final _Inner inner = _Inner((_) => _res(200));
    await _get(SmallPhotoClient(inner), _small, <String, String>{
      'If-None-Match': '"e"',
    });
    expect(inner.seen.single.headers, <String, String>{
      'accept': 'image/webp',
      'if-none-match': '"e"',
    });
  });

  for (final (String name, http.StreamedResponse Function() make)
      in <(String, http.StreamedResponse Function())>[
        ('304', () => _res(304, type: null, body: const <int>[])),
        ('200 webp', () => _res(200)),
        ('200 jpeg', () => _res(200, type: 'image/jpeg')),
      ]) {
    test('$name is returned after one request', () async {
      final http.StreamedResponse answer = make();
      final _Inner inner = _Inner((_) => answer);
      expect(await _get(SmallPhotoClient(inner)), same(answer));
      expect(inner.seen, hasLength(1));
    });
  }

  for (final (String name, http.StreamedResponse Function() make)
      in <(String, http.StreamedResponse Function())>[
        ('403', () => _res(403, type: 'text/html')),
        ('404', () => _res(404, type: 'text/plain')),
        ('9422', () => _res(942, type: 'text/plain')),
        ('500', () => _res(500, type: 'text/html')),
        ('302', () => _res(302, type: null)),
        ('200 html', () => _res(200, type: 'text/html')),
        ('200 no type', () => _res(200, type: null)),
        ('empty body', () => _res(200, body: const <int>[])),
      ]) {
    test('$name: the original is asked once and its answer returned', () async {
      final http.StreamedResponse answer = _res(200, type: 'image/jpeg');
      final _Inner inner = _Inner((r) => _isSmall(r) ? make() : answer);
      expect(
        await _get(SmallPhotoClient(inner), _small, <String, String>{
          'If-None-Match': '"e"',
        }),
        same(answer),
      );
      expect(inner.seen, hasLength(2));
      final _Seen second = inner.seen.last;
      expect(second.url.toString(), _original);
      expect(second.headers, <String, String>{'if-none-match': '"e"'});
      expect(second.follows, isFalse, reason: 'redirects stay off');
    });
  }

  for (final int status in <int>[200, 404, 500]) {
    test('original $status is returned whatever it is', () async {
      final _Inner inner = _Inner(
        (r) => _isSmall(r)
            ? _res(403, type: 'text/html')
            : _res(status, type: 'image/jpeg'),
      );
      expect((await _get(SmallPhotoClient(inner))).statusCode, status);
    });
  }

  test('an exception from the original is passed on', () async {
    final _Inner inner = _Inner(
      (r) => _isSmall(r)
          ? _res(403, type: 'text/html')
          : const SocketException('down'),
    );
    await expectLater(
      _get(SmallPhotoClient(inner)),
      throwsA(isA<SocketException>()),
    );
  });

  for (final Object error in <Object>[
    const SocketException('no network'),
    const HandshakeException('tls'),
    http.ClientException('broken'),
  ]) {
    test('${error.runtimeType}: passed on, no second request', () async {
      final _Inner inner = _Inner((_) => error);
      await expectLater(_get(SmallPhotoClient(inner)), throwsA(same(error)));
      expect(inner.seen, hasLength(1));
    });
  }

  group('a refused body', () {
    Future<({bool drained, bool cancelled})> refuse(
      int? length, {
      Object? error,
    }) async {
      bool drained = false;
      bool cancelled = false;
      final StreamController<List<int>> body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      body.onListen = () async {
        body.add(const <int>[1]);
        if (error != null) body.addError(error);
        await Future<void>.delayed(Duration.zero);
        // A cancelled subscription never reaches the end of the body.
        if (cancelled) return;
        drained = true;
        await body.close();
      };
      final _Inner inner = _Inner(
        (r) => _isSmall(r)
            ? http.StreamedResponse(body.stream, 403, contentLength: length)
            : _res(200),
      );
      expect((await _get(SmallPhotoClient(inner))).statusCode, 200);
      expect(inner.seen.last.url.toString(), _original);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      return (drained: drained, cancelled: cancelled);
    }

    test('a known length up to 64 KB is drained', () async {
      expect((await refuse(kMaxDrainedRefusalBytes)).drained, isTrue);
    });

    test('a larger or unknown length is cancelled', () async {
      for (final int? length in <int?>[kMaxDrainedRefusalBytes + 1, null]) {
        final r = await refuse(length);
        expect(r.cancelled, isTrue, reason: '$length');
        expect(r.drained, isFalse, reason: '$length');
      }
    });

    test('a drain error still leads to the original', () async {
      await refuse(10, error: http.ClientException('cut'));
    });
  });

  group('wiring', () {
    test('public client: Accept sent, original after a 403', () async {
      final _Inner inner = _Inner(
        (r) => _isSmall(r)
            ? _res(403, type: 'text/html')
            : _res(200, type: 'image/jpeg'),
      );
      final http.StreamedResponse r = await _get(
        buildPublicImageClient(inner: inner),
      );
      expect(r.statusCode, 200);
      expect(inner.seen.first.headers['accept'], 'image/webp');
      expect(inner.seen.map((s) => s.url.toString()), <String>[
        _small,
        _original,
      ]);
    });

    test('public client: an original over 6 MB is refused', () async {
      final _Inner inner = _Inner(
        (r) => _isSmall(r)
            ? _res(403, type: 'text/html')
            : _res(200, length: kMaxImageDownloadBytes + 1),
      );
      await expectLater(
        _get(buildPublicImageClient(inner: inner)),
        throwsA(isA<ImageDownloadTooLargeException>()),
      );
    });

    test('note client: the small address goes out once, unchanged', () async {
      final _Inner inner = _Inner((_) => _res(403, type: 'text/html'));
      final http.StreamedResponse r = await _get(
        buildNoteImageClient(inner: inner),
      );
      expect(r.statusCode, 403);
      expect(inner.seen.single.url.toString(), _small);
      expect(inner.seen.single.headers.containsKey('accept'), isFalse);
    });
  });
}
