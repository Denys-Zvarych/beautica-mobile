// M623 audit F — a note's signed photo URLs are refetched at most ONCE per
// note id per screen lifetime, however often the refetch brings a new expiry
// or the photo keeps failing (device clock ahead, a permanently broken photo).
import 'package:beautica_mobile/core/icons/category_icons.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/time/clock_provider.dart';
import 'package:beautica_mobile/features/client_notes/domain/client_note.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_photo_refresh.dart';
import 'package:beautica_mobile/features/client_notes/presentation/widgets/note_thumb.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/pump_app.dart';
import '../helpers/fake_client_note_repository.dart';

final DateTime _now = DateTime.utc(2026, 12, 9, 12);

/// Records the cache KEY every image fetch asks for (MED-67: photo id, not URL).
final class _KeyRecordingCache extends FakeMediaCacheManager {
  _KeyRecordingCache(super.responder);

  final List<String?> keys = <String?>[];

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    keys.add(key);
    return super.getFileStream(url, key: key, headers: headers);
  }
}

/// Records every URL an image fetch asks for.
final class _UrlRecordingCache extends FakeMediaCacheManager {
  _UrlRecordingCache(this.urls, super.responder);

  final List<String> urls;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) {
    urls.add(url);
    return super.getFileStream(url, key: key, headers: headers);
  }
}

Widget _thumb(ClientNotePhoto photo) => NoteThumbImage(
  photo: photo,
  size: 56,
  radius: BorderRadius.circular(12),
  fallbackIcon: categoryIconFor(categoryKey: 'nails', categoryName: 'Манікюр'),
);

void main() {
  testWidgets('a permanently failing photo causes exactly one invalidate', (
    WidgetTester t,
  ) async {
    int refreshes = 0;
    Widget scope(ClientNote n) => NotePhotoRefreshScope(
      note: n,
      onRefresh: () => refreshes++,
      child: Builder(
        builder: (BuildContext c) => TextButton(
          key: const Key('err'),
          onPressed: () => NotePhotoRefreshScope.maybeOf(c)!.reportLoadError(),
          child: const Text('x'),
        ),
      ),
    );

    // The clock runs AHEAD: every refetched note is already expired.
    ClientNote n(int minutesAgo) => noteOf(
      photoIds: <String>['p1'],
      expires: _now.subtract(Duration(minutes: minutesAgo)),
    );

    await t.pumpApp(
      scope(n(1)),
      overrides: <Object>[clockProvider.overrideWithValue(() => _now)],
    );
    await t.pump();
    expect(refreshes, 1);

    // Each refetch brings a NEW expiry (a fresh note value): still one.
    for (var i = 2; i < 6; i++) {
      await t.pumpApp(
        scope(n(i)),
        overrides: <Object>[clockProvider.overrideWithValue(() => _now)],
      );
      await t.pump();
      await t.tap(find.byKey(const Key('err')));
      await t.pump();
    }
    expect(refreshes, 1);
  });

  testWidgets('a future expiry with a failing photo: one invalidate, no loop', (
    WidgetTester t,
  ) async {
    int refreshes = 0;
    Widget scope(DateTime exp) => NotePhotoRefreshScope(
      note: noteOf(photoIds: <String>['p1'], expires: exp),
      onRefresh: () => refreshes++,
      child: Builder(
        builder: (BuildContext c) => TextButton(
          key: const Key('err'),
          onPressed: () => NotePhotoRefreshScope.maybeOf(c)!.reportLoadError(),
          child: const Text('x'),
        ),
      ),
    );
    final List<Object> ov = <Object>[
      clockProvider.overrideWithValue(() => _now),
    ];
    await t.pumpApp(
      scope(_now.add(const Duration(minutes: 15))),
      overrides: ov,
    );
    await t.tap(find.byKey(const Key('err')));
    await t.pump();
    expect(refreshes, 1);
    await t.pumpApp(
      scope(_now.add(const Duration(minutes: 30))),
      overrides: ov,
    );
    await t.tap(find.byKey(const Key('err')));
    await t.pump();
    expect(refreshes, 1);
  });

  group('the thumb is wired to the cache key and the refresh scope', () {
    setUp(() => MediaConfig.debugAllowedHosts = <String>{'media.test'});
    tearDown(() {
      debugMediaCacheManager = null;
      MediaConfig.debugAllowedHosts = null;
    });

    testWidgets('a note photo is fetched under its photo-id cache key, '
        'whatever the signed URL', (WidgetTester t) async {
      final _KeyRecordingCache cache = _KeyRecordingCache(mediaLoadingForever);
      debugMediaCacheManager = cache;

      await t.pumpApp(
        _thumb(
          const ClientNotePhoto(id: 'p9', url: 'https://media.test/a.jpg?s=1'),
        ),
      );
      await t.pump();

      expect(cache.keys, contains('client-note-photo:p9'));
    });

    testWidgets('a failed photo recovers when the refetch swaps in a fresh '
        'signed URL for the same photo id', (WidgetTester t) async {
      const String u1 = 'https://media.test/p1.jpg?sig=FIRST';
      const String u2 = 'https://media.test/p1.jpg?sig=SECOND';
      final List<String> urls = <String>[];
      debugMediaCacheManager = _UrlRecordingCache(urls, (String url) {
        return url == u1 ? mediaFetchError(url) : mediaLoadingForever(url);
      });
      ClientNote noteFor(String url, DateTime exp) => ClientNote(
        id: 'n1',
        bookingId: 'b1',
        startsAt: DateTime.utc(2026, 12, 1, 10),
        serviceName: 'Манікюр',
        photos: <ClientNotePhoto>[ClientNotePhoto(id: 'p1', url: url)],
        photoUrlsExpireAt: exp,
      );
      final DateTime exp = _now.add(const Duration(minutes: 15));
      final ValueNotifier<ClientNote> note = ValueNotifier<ClientNote>(
        noteFor(u1, exp),
      );
      int refreshes = 0;

      await t.pumpApp(
        ValueListenableBuilder<ClientNote>(
          valueListenable: note,
          builder: (BuildContext context, ClientNote n, Widget? child) =>
              NotePhotoRefreshScope(
                note: n,
                onRefresh: () {
                  refreshes++;
                  note.value = noteFor(u2, exp.add(const Duration(minutes: 1)));
                },
                child: _thumb(n.photos.single),
              ),
        ),
        overrides: <Object>[clockProvider.overrideWithValue(() => _now)],
      );
      // Plain pumps only: the refetch must fire on an idle screen.
      for (var i = 0; i < 6; i++) {
        await t.pump();
      }

      expect(refreshes, 1);
      expect(urls, contains(u2));
      expect(
        find.byWidgetPredicate(
          (Widget w) => w.runtimeType.toString() == '_LoadErrorProbe',
        ),
        findsNothing,
      );
    });

    testWidgets('a photo that fails to load makes its scope invalidate once', (
      WidgetTester t,
    ) async {
      debugMediaCacheManager = FakeMediaCacheManager(mediaFetchError);
      int refreshes = 0;
      final ClientNote note = noteOf(
        photoIds: <String>['p1'],
        expires: _now.add(const Duration(minutes: 10)),
      );

      await t.pumpApp(
        NotePhotoRefreshScope(
          note: note,
          onRefresh: () => refreshes++,
          child: _thumb(note.photos.single),
        ),
        overrides: <Object>[clockProvider.overrideWithValue(() => _now)],
      );
      await t.pumpAndSettle();

      expect(refreshes, 1);
    });
  });
}
