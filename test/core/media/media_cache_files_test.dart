// Phase 758 (D21) — the one-time sweep and the logout wipe of the photo files,
// on a real temporary directory.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_cache_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

const MethodChannel _paths = MethodChannel('plugins.flutter.io/path_provider');

/// The production cache managers build a `dart:io` client when first used;
/// the suite's no-network guard refuses even that. No request is made here.
void _allowClientConstruction() {
  final HttpOverrides? guard = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = guard);
}

/// A cache manager whose `emptyCache` never returns.
final class _HangingManager implements BaseCacheManager {
  @override
  Future<void> emptyCache() => Completer<void>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  late Directory temp;
  late Directory support;
  bool supportDirFails = false;
  // Half a second into a second; file times below are whole seconds.
  final DateTime start = DateTime.fromMillisecondsSinceEpoch(
    DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000 + 500,
  );
  final DateTime sameSecond = start.subtract(const Duration(milliseconds: 500));
  final DateTime old = start.subtract(const Duration(days: 2));

  setUp(() {
    temp = Directory.systemTemp.createTempSync('media_files');
    supportDirFails = false;
    support = Directory.systemTemp.createTempSync('media_support');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_paths, (MethodCall call) async {
          if (call.method != 'getTemporaryDirectory' && supportDirFails) {
            throw PlatformException(code: 'no-dir');
          }
          return call.method == 'getTemporaryDirectory'
              ? temp.path
              : support.path;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_paths, null);
    temp.deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  File make(String path, {DateTime? modified}) => File('${temp.path}/$path')
    ..createSync(recursive: true)
    ..setLastModifiedSync(modified ?? old);

  File mark() => File('${support.path}/$kMediaFilesSweptMarkerName');
  bool swept() => mark().existsSync();

  group('sweep', () {
    test('deletes old files of both folders; others and links stay', () async {
      final File photo = make('beauticaImages/a.webp');
      final File note = make('beauticaNoteImages/b.jpg');
      final File later = make(
        'beauticaImages/later.webp',
        modified: start.add(const Duration(seconds: 5)),
      );
      final File nested = make('beauticaImages/sub/c.webp');
      final File other = make('categoryIcons/d.svg');
      final File target = make('outside.bin');
      final Link link = Link('${temp.path}/beauticaImages/link')
        ..createSync(target.path);

      await sweepOldMediaCacheFiles(start);

      expect(photo.existsSync(), isFalse);
      expect(note.existsSync(), isFalse);
      for (final File kept in <File>[later, nested, other, target]) {
        expect(kept.existsSync(), isTrue, reason: kept.path);
      }
      expect(link.existsSync(), isTrue);
      expect(swept(), isTrue);
    });

    test(
      'same second: a file written in the second of the start stays',
      () async {
        final File young = make('beauticaImages/a.webp', modified: sameSecond);
        await sweepOldMediaCacheFiles(start);
        expect(young.existsSync(), isTrue);
      },
    );

    test('a linked folder is not entered', () async {
      final File target = make('elsewhere/a.webp');
      Link('${temp.path}/beauticaImages').createSync('${temp.path}/elsewhere');
      await sweepOldMediaCacheFiles(start);
      expect(target.existsSync(), isTrue);
    });

    test(
      'missing folders: done, a zero-byte mark in the support directory',
      () async {
        await sweepOldMediaCacheFiles(start);
        expect(swept(), isTrue);
        expect(mark().lengthSync(), 0);
      },
    );

    test(
      'next start: one failed file stops no other and sets no mark',
      () async {
        final File stuck = make('beauticaImages/stuck.webp');
        final File photo = make('beauticaImages/a.webp');
        final File note = make('beauticaNoteImages/b.jpg');
        await sweepOldMediaCacheFiles(
          start,
          delete: (File f) => f.path == stuck.path
              ? throw const FileSystemException('busy')
              : f.delete(),
        );
        expect(photo.existsSync(), isFalse);
        expect(note.existsSync(), isFalse);
        expect(stuck.existsSync(), isTrue);
        expect(swept(), isFalse);

        await sweepOldMediaCacheFiles(start);
        expect(stuck.existsSync(), isFalse);
        expect(swept(), isTrue);
      },
    );

    test(
      'a mark that cannot be written throws nothing; next start tries again',
      () async {
        // A directory in the mark's place makes the write fail.
        final Directory blocker = Directory(mark().path)..createSync();
        final File photo = make('beauticaImages/a.webp');
        await sweepOldMediaCacheFiles(start);
        expect(photo.existsSync(), isFalse);
        final File next = make('beauticaImages/b.webp');
        await sweepOldMediaCacheFiles(start);
        expect(next.existsSync(), isFalse, reason: 'swept again');
        blocker.deleteSync();
        await sweepOldMediaCacheFiles(start);
        expect(swept(), isTrue);
      },
    );

    test('an unreadable mark throws nothing; next start tries again', () async {
      final File photo = make('beauticaImages/a.webp');
      // The support directory cannot be had, so the mark cannot be read.
      supportDirFails = true;
      await sweepOldMediaCacheFiles(start);
      expect(photo.existsSync(), isTrue);
      supportDirFails = false;
      await sweepOldMediaCacheFiles(start);
      expect(photo.existsSync(), isFalse);
      expect(swept(), isTrue);
    });

    test('a missing support folder is created', () async {
      support.deleteSync();
      await sweepOldMediaCacheFiles(start);
      expect(swept(), isTrue);
    });

    test('a cleared temporary folder with the mark: no second sweep', () async {
      await sweepOldMediaCacheFiles(start);
      temp.deleteSync(recursive: true);
      final File again = make('beauticaImages/a.webp');
      await sweepOldMediaCacheFiles(start);
      expect(again.existsSync(), isTrue);
    });

    test('after success a second start touches nothing', () async {
      await sweepOldMediaCacheFiles(start);
      final File leftover = make('beauticaImages/a.webp');
      await sweepOldMediaCacheFiles(start);
      expect(leftover.existsSync(), isTrue);
    });
  });

  group('logout', () {
    test('the sweep mark stays', () async {
      await sweepOldMediaCacheFiles(start);
      await deleteAllMediaCacheFiles();
      expect(swept(), isTrue);
    });

    test('a file that cannot be deleted drops the sweep mark', () async {
      await sweepOldMediaCacheFiles(start);
      make('beauticaImages/stuck.webp');
      await deleteAllMediaCacheFiles(
        delete: (File _) => throw const FileSystemException('busy'),
      );
      expect(swept(), isFalse);
    });

    test('a hanging emptyCache times out and the files still go', () async {
      final File photo = make('beauticaImages/a.webp');
      await expectLater(
        purgeBeauticaMediaCache(
          managers: <BaseCacheManager>[_HangingManager()],
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(photo.existsSync(), isFalse);
    });

    test('a file written after the listing stays', () async {
      final File photo = make('beauticaImages/a.webp');
      late File after;
      await deleteAllMediaCacheFiles(
        delete: (File f) {
          after = make('beauticaNoteImages/after.jpg');
          return f.delete();
        },
      );
      expect(photo.existsSync(), isFalse);
      expect(after.existsSync(), isTrue);
    });

    test('a file in no list, or from the future, goes even when emptyCache '
        'throws', () async {
      final File unlisted = make('beauticaImages/cut-off.file');
      final File future = make(
        'beauticaNoteImages/future.jpg',
        modified: start.add(const Duration(days: 30)),
      );
      _allowClientConstruction();
      // The managers' metadata stores cannot open, so emptyCache fails.
      supportDirFails = true;
      await expectLater(purgeBeauticaMediaCache(), throwsA(anything));
      expect(unlisted.existsSync(), isFalse);
      expect(future.existsSync(), isFalse);
    });
  });
}
