// M623 audit — a note-host URL goes to the short-lived note cache whatever its
// cache key; a public media URL stays on the shared cache.
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:flutter_test/flutter_test.dart';

const String _noteHost =
    '70cea10b7e343c304306e7265c2dad96.eu.r2.cloudflarestorage.com';

void main() {
  setUp(() => MediaConfig.debugNoteHosts = <String>{_noteHost});
  tearDown(() => MediaConfig.debugNoteHosts = null);

  test('note-host URL with NO cache key -> note cache', () {
    expect(usesNoteImageCache(url: 'https://$_noteHost/b/p.jpg?sig=1'), isTrue);
  });

  test('note-host URL with an unrelated key -> note cache', () {
    expect(
      usesNoteImageCache(url: 'https://$_noteHost/p.jpg', cacheKey: 'x'),
      isTrue,
    );
  });

  test('note cache key alone -> note cache', () {
    expect(
      usesNoteImageCache(
        url: 'https://media.beautica.app/a.jpg',
        cacheKey: '${kClientNoteCacheKeyPrefix}p1',
      ),
      isTrue,
    );
  });

  test('public media URL -> shared cache', () {
    expect(
      usesNoteImageCache(url: 'https://media.beautica.app/a.jpg'),
      isFalse,
    );
    expect(usesNoteImageCache(url: null), isFalse);
    expect(usesNoteImageCache(url: 'not a url'), isFalse);
  });

  test('host match is exact (a lookalike is not a note host)', () {
    expect(usesNoteImageCache(url: 'https://evil.$_noteHost/p.jpg'), isFalse);
  });
}
