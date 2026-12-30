// Phase 758 — the fallback under the REAL cache manager (memory file system,
// `HttpFileService`, the production public client over a fake origin).

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_cache_files.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:file/memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../helpers/png_fixtures.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/until.dart';

const String _host = 'media.test';

String _original(String name) => 'https://$_host/portfolio/$name.png';
String _small(String name) =>
    'https://$_host/cdn-cgi/image/fit=scale-down,width=720,height=720,'
    'quality=80,format=webp,metadata=none,anim=false/portfolio/$name.png';

final List<int> _smallBytes = pngSolid(2);
final List<int> _originalBytes = pngSolid(8);

/// A fake media origin. [small] / [original] give the status of each answer.
final class _Origin extends http.BaseClient {
  int small = 200;
  int original = 200;

  /// When set, every answer waits for it.
  Completer<void>? gate;
  final List<String> requests = <String>[];
  final List<String?> ifNoneMatch = <String?>[];

  int count(String url) => requests.where((String r) => r == url).length;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request.url.toString());
    await gate?.future;
    ifNoneMatch.add(request.headers['if-none-match']);
    final bool isSmall = request.url.path.startsWith('/cdn-cgi/');
    int status = isSmall ? small : original;
    final String etag = isSmall ? '"s"' : '"o"';
    if (status == 200 && request.headers['if-none-match'] == etag) status = 304;
    final List<int> body = status == 200
        ? (isSmall ? _smallBytes : _originalBytes)
        : const <int>[];
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(<List<int>>[body]),
      status,
      contentLength: body.length,
      headers: <String, String>{
        'content-type': status == 200 ? 'image/png' : 'text/html',
        // Stale at once, so the next read asks again.
        'cache-control': 'no-cache',
        'etag': etag,
      },
    );
  }
}

/// The production cache managers build a `dart:io` client when first used;
/// the suite's no-network guard refuses even that. No request is made here.
void _allowClientConstruction() {
  final HttpOverrides? guard = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = guard);
}

int _seq = 0;

CacheManager _manager(_Origin origin) => CacheManager(
  Config(
    'smallPhotos${_seq++}',
    // Real rows with ids, so a removal actually removes (in memory).
    repo: JsonCacheInfoRepository.withFile(
      MemoryFileSystem().file('/repo.json'),
    ),
    fileSystem: MemoryCacheSystem(),
    fileService: HttpFileService(
      httpClient: buildPublicImageClient(inner: origin),
    ),
  ),
);

/// Everything one read emits: the file contents, then any errors.
Future<({List<List<int>> files, List<Object> errors})> _read(
  CacheManager manager,
  String url,
) async {
  final List<List<int>> files = <List<int>>[];
  final List<Object> errors = <Object>[];
  final List<FileResponse> responses = <FileResponse>[];
  final Completer<void> done = Completer<void>();
  manager
      .getFileStream(url)
      .listen(responses.add, onError: errors.add, onDone: done.complete);
  await done.future;
  // Let the manager's un-awaited store writes / removals finish.
  await Future<void>.delayed(Duration.zero);
  for (final FileResponse r in responses) {
    final FileInfo info = r as FileInfo;
    if (info.file.existsSync()) files.add(info.file.readAsBytesSync());
  }
  return (files: files, errors: errors);
}

void main() {
  setUp(() {
    MediaConfig.debugPublicHosts = <String>{_host};
    MediaConfig.debugAllowedHosts = <String>{_host};
  });
  tearDown(() {
    MediaConfig.debugPublicHosts = null;
    MediaConfig.debugAllowedHosts = null;
    debugMediaCacheManager = null;
  });

  test('a fallback is stored once under the small address', () async {
    final _Origin origin = _Origin()..small = 403;
    final CacheManager manager = _manager(origin);
    expect((await _read(manager, _small('a'))).files.single, _originalBytes);
    final FileInfo? cached = await manager.getFileFromCache(_small('a'));
    expect(cached!.file.readAsBytesSync(), _originalBytes);
    expect(await manager.getFileFromCache(_original('a')), isNull);
    expect(origin.requests, <String>[_small('a'), _original('a')]);
  });

  test('stale small file, 403, original 404: the file is deleted', () async {
    final _Origin origin = _Origin();
    final CacheManager manager = _manager(origin);
    await _read(manager, _small('a'));
    final file = (await manager.getFileFromCache(_small('a')))!.file;
    expect(file.existsSync(), isTrue);
    origin
      ..small = 403
      ..original = 404;
    final read = await _read(manager, _small('a'));
    expect(read.errors.single, isA<HttpExceptionWithStatus>());
    expect(await manager.getFileFromCache(_small('a')), isNull);
    expect(file.existsSync(), isFalse);
  });

  test('stale fallback answered 304 by the original is kept', () async {
    final _Origin origin = _Origin()..small = 403;
    final CacheManager manager = _manager(origin);
    await _read(manager, _small('a'));
    final read = await _read(manager, _small('a'));
    expect(read.errors, isEmpty);
    expect(origin.count(_original('a')), 2);
    final FileInfo? cached = await manager.getFileFromCache(_small('a'));
    expect(cached!.file.readAsBytesSync(), _originalBytes);
  });

  test('copies switched off mid-session: originals from then on', () async {
    final _Origin origin = _Origin();
    final CacheManager manager = _manager(origin);
    expect((await _read(manager, _small('a'))).files.single, _smallBytes);
    origin.small = 404;
    expect((await _read(manager, _small('b'))).files.single, _originalBytes);
  });

  group('file in the folder (real IO)', () {
    late Directory root;
    final Uint8List bytes = Uint8List.fromList(_originalBytes);

    setUpAll(() => root = Directory.systemTemp.createTempSync('photo758'));
    tearDownAll(() => root.deleteSync(recursive: true));
    setUp(() {
      final TestDefaultBinaryMessenger messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const MethodChannel paths = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      messenger.setMockMethodCallHandler(paths, (_) async => root.path);
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    });

    /// The files really on disk in cache folder [key].
    List<File> inFolder(String key) {
      final Directory dir = Directory('${root.path}/$key');
      return dir.existsSync()
          ? dir.listSync().whereType<File>().toList()
          : <File>[];
    }

    CacheManager ioManager(String key, _Origin origin, {int? max}) =>
        CacheManager(
          Config(
            key,
            maxNrOfCacheObjects: max ?? 200,
            fileService: HttpFileService(
              httpClient: buildPublicImageClient(inner: origin),
            ),
          ),
        );

    test('after a 404', () async {
      final _Origin origin = _Origin();
      final CacheManager manager = ioManager('io404', origin);
      await _read(manager, _small('a'));
      expect(inFolder('io404'), hasLength(1));
      origin
        ..small = 404
        ..original = 404;
      await _read(manager, _small('a'));
      expect(inFolder('io404'), isEmpty);
    });

    test('after the size limit', () async {
      final CacheManager manager = ioManager('ioMax', _Origin(), max: 1);
      manager.store.cleanupRunMinInterval = const Duration(seconds: 2);
      await _read(manager, _small('a'));
      await _read(manager, _small('b'));
      await until(() => inFolder('ioMax').length == 1);
    });

    test('a swept file is downloaded again in full', () async {
      final _Origin origin = _Origin();
      final CacheManager manager = ioManager('ioSwept', origin);
      await _read(manager, _small('a'));
      inFolder('ioSwept').single.deleteSync();
      final read = await _read(manager, _small('a'));
      expect(read.files.single, _smallBytes);
      // A 304 here would leave no file: no `If-None-Match` went out.
      expect(origin.ifNoneMatch.last, isNull);
      expect(inFolder('ioSwept'), hasLength(1));
    });

    test('a note deleted while it downloads is removed again', () async {
      final _Origin origin = _Origin()..gate = Completer<void>();
      final NoteCacheManager manager = NoteCacheManager(
        Config(
          'ioNoteInFlight',
          fileService: HttpFileService(
            httpClient: buildNoteImageClient(inner: origin),
          ),
        ),
      );
      debugMediaCacheManager = manager;
      const String key = '${kClientNoteCacheKeyPrefix}flight';
      final Completer<void> done = Completer<void>();
      manager
          .getFileStream(_original('n'), key: key)
          .listen((_) {}, onError: (Object _) {}, onDone: done.complete);
      await until(() => origin.requests.isNotEmpty);
      await evictClientNotePhoto(key);
      origin.gate!.complete();
      await done.future;
      expect(inFolder('ioNoteInFlight'), isEmpty);
    });

    test('after a note is deleted and after emptyCache', () async {
      // The two PRODUCTION managers.
      _allowClientConstruction();
      const String noteKey = '${kClientNoteCacheKeyPrefix}1';
      await beauticaNoteImageCacheManager.putFile(
        'https://$_host/notes/1.png',
        bytes,
        key: noteKey,
      );
      await beauticaImageCacheManager.putFile(_original('disk'), bytes);
      expect(inFolder(kNotePhotoCacheFolder), hasLength(1));
      expect(inFolder(kPublicPhotoCacheFolder), hasLength(1));

      await evictClientNotePhoto(noteKey);
      expect(inFolder(kNotePhotoCacheFolder), isEmpty, reason: 'note');

      // The package's own emptyCache, without the logout wipe after it.
      await beauticaImageCacheManager.emptyCache();
      expect(inFolder(kPublicPhotoCacheFolder), isEmpty, reason: 'emptyCache');
    });
  });

  testWidgets('both fail: one MED-55 retry, then the placeholder', (
    WidgetTester tester,
  ) async {
    MediaConfig.debugSmallPhotos = true;
    addTearDown(() => MediaConfig.debugSmallPhotos = null);
    PaintingBinding.instance.imageCache.clear();
    final _Origin origin = _Origin()
      ..small = 500
      ..original = 500;
    debugMediaCacheManager = _manager(origin);
    await tester.pumpApp(
      Center(
        child: RemoteImage(
          url: _original('r'),
          width: 80,
          height: 80,
          borderRadius: BorderRadius.zero,
          autoRetry: true,
          fallback: const SizedBox(key: Key('gone')),
        ),
      ),
    );
    final Finder gone = find.byKey(const Key('gone'));
    Future<void> failedTimes(int n) => pumpUntilReal(
      tester,
      () => origin.count(_original('r')) == n && gone.evaluate().isNotEmpty,
      name: 'load $n failed',
    );

    await failedTimes(1);
    expect(origin.count(_small('r')), 1);
    await tester.pump(kRemoteImageRetryDelay);
    await failedTimes(2);
    expect(origin.count(_small('r')), 2);
    await tester.pump(kRemoteImageRetryDelay);
    expect(origin.count(_small('r')), 2, reason: 'one retry only');
    // fixed-wait-ok: runs out the cache manager's own 10 s clean-up timer
    await tester.pump(const Duration(seconds: 11));
  });
}
