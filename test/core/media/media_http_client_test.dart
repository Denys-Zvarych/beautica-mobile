// Phase 616 (MED-44) — the photo download cap (kMaxImageDownloadBytes, 6 MB).

import 'dart:async';
import 'dart:typed_data';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final Uri _url = Uri.parse('https://media.test/p/1.jpg');
const int _mb = 1024 * 1024;

MediaHttpClient _client(http.StreamedResponse Function() make) =>
    MediaHttpClient(
      MockClient.streaming((_, _) async => make()),
      maxResponseBytes: kMaxImageDownloadBytes,
    );

Stream<List<int>> _chunks(int totalBytes) async* {
  int left = totalBytes;
  while (left > 0) {
    final int n = left > _mb ? _mb : left;
    left -= n;
    yield Uint8List(n);
  }
}

void main() {
  test('the cap is 6 MB', () => expect(kMaxImageDownloadBytes, 6 * _mb));

  test('Content-Length 7340032 aborts before the body is read', () async {
    int chunksRead = 0;
    Stream<List<int>> body() async* {
      chunksRead++;
      yield Uint8List(1);
    }

    final MediaHttpClient c = _client(
      () => http.StreamedResponse(body(), 200, contentLength: 7340032),
    );
    await expectLater(
      c.send(http.Request('GET', _url)),
      throwsA(isA<ImageDownloadTooLargeException>()),
    );
    expect(chunksRead, 0);
  });

  test('a streamed 7 MB body with no length throws before any byte is '
      'emitted downstream', () async {
    final MediaHttpClient c = _client(
      () => http.StreamedResponse(_chunks(7 * _mb), 200),
    );
    await expectLater(
      c.send(http.Request('GET', _url)),
      throwsA(isA<ImageDownloadTooLargeException>()),
    );
  });

  test('a 5 MB body passes', () async {
    final MediaHttpClient c = _client(
      () =>
          http.StreamedResponse(_chunks(5 * _mb), 200, contentLength: 5 * _mb),
    );
    final http.StreamedResponse r = await c.send(http.Request('GET', _url));
    expect(await r.stream.toBytes(), hasLength(5 * _mb));
  });

  test('a 3-chunk under-cap body is replayed as the same chunks, in order, '
      'byte-identical', () async {
    final List<List<int>> sent = <List<int>>[
      <int>[1, 2, 3],
      <int>[4, 5],
      <int>[6, 7, 8, 9],
    ];
    final MediaHttpClient c = _client(
      () => http.StreamedResponse(
        Stream<List<int>>.fromIterable(sent),
        200,
        contentLength: 9,
      ),
    );
    final http.StreamedResponse r = await c.send(http.Request('GET', _url));
    final List<List<int>> got = await r.stream.toList();
    expect(got, sent);
    expect(r.contentLength, 9);
  });

  test('through the cache file service an oversize download never yields a '
      'readable response (nothing to write to the cache)', () async {
    final HttpFileService service = HttpFileService(
      httpClient: _client(
        () => http.StreamedResponse(
          _chunks(7 * _mb),
          200,
          contentLength: 7 * _mb,
        ),
      ),
    );
    await expectLater(
      service.get(_url.toString()),
      throwsA(isA<ImageDownloadTooLargeException>()),
    );
  });

  test('through the cache file service a lying stream throws on get, before '
      'any content stream exists', () async {
    final HttpFileService service = HttpFileService(
      httpClient: _client(() => http.StreamedResponse(_chunks(7 * _mb), 200)),
    );
    await expectLater(
      service.get(_url.toString()),
      throwsA(isA<ImageDownloadTooLargeException>()),
    );
  });

  // Phase 758 - a download the purge overtook must not be stored.
  group('purge during a download', () {
    MediaHttpClient cacheClient(Stream<List<int>> body) => MediaHttpClient(
      MockClient.streaming((_, _) async => http.StreamedResponse(body, 200)),
      maxResponseBytes: kMaxImageDownloadBytes,
      failIfPurged: true,
    );
    Future<void> purge() =>
        purgeBeauticaMediaCache(managers: const <BaseCacheManager>[]);

    test('purged while the body was loading: send fails', () async {
      final StreamController<List<int>> body = StreamController<List<int>>();
      final Future<http.StreamedResponse> sent = cacheClient(
        body.stream,
      ).send(http.Request('GET', _url));
      final Future<void> failed = expectLater(
        sent,
        throwsA(isA<MediaCachePurgedException>()),
      );
      body.add(<int>[1]);
      await purge();
      await body.close();
      await failed;
    });

    test('purged before the cache read the body: no byte comes out', () async {
      final http.StreamedResponse response = await cacheClient(
        _chunks(2 * _mb),
      ).send(http.Request('GET', _url));
      await purge();
      final List<List<int>> got = <List<int>>[];
      await expectLater(
        response.stream.forEach(got.add),
        throwsA(isA<MediaCachePurgedException>()),
      );
      expect(got, isEmpty);
    });

    test('a download started after the purge passes', () async {
      await purge();
      final http.StreamedResponse response = await cacheClient(
        _chunks(_mb),
      ).send(http.Request('GET', _url));
      expect(await response.stream.toBytes(), hasLength(_mb));
    });
  });
}
