// Phase 671 audit — `AvatarEditorBinding._precacheAvatar` warms the image cache
// at the size the mounted editor's `RemoteImage` will request: the effective
// DISC (ring - 8) x devicePixelRatio, not a fixed 96 dp. Without it a smaller
// ring (the salon hub's 64 dp avatar) precached a DIFFERENT cache key and the
// local preview -> remote swap flashed.
//
// A scripted upload controller calls the `precache` callback the binding hands
// it; the probe is the framework `imageCache` key of the mounted editor's photo.

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/crop_labels.dart';
import 'package:beautica_mobile/core/media/pick/image_source_sheet.dart';
import 'package:beautica_mobile/core/media/upload/avatar_editor_binding.dart';
import 'package:beautica_mobile/core/theme/velvet_geometry.dart';
import 'package:beautica_mobile/features/master/application/avatar_upload_controller.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/scripted_avatar_upload.dart';
import '../../../helpers/velvet_snack_matchers.dart';

const String _url = 'https://media.test/avatars/u1/1.jpg';
const double _dpr = 3;

/// Captures the `precache` hook the binding hands the upload flow; the test
/// then runs it itself inside `runAsync` (the decode needs real time).
class _PrecachingController extends AvatarUploadController {
  static AvatarPrecache? captured;

  @override
  AvatarUploadState build() => const AvatarUploadState.idle();

  @override
  Future<AvatarChangeResult> change(
    ImageSourceChoice source, {
    CropLabels? labels,
    AvatarPrecache? precache,
  }) async {
    captured = precache;
    return const AvatarChangeSucceeded();
  }
}

void main() {
  late FakeMediaCacheManager fakeCache;
  setUp(() {
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    fakeCache = FakeMediaCacheManager(mediaLoaded);
    debugMediaCacheManager = fakeCache;
  });
  tearDown(() {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    PaintingBinding.instance.imageCache.clear();
  });

  /// Mounts the editor with NO photo, runs one "change" whose precache hook
  /// the binding supplies, then gives the editor the uploaded photo's URL (what
  /// the real flow does next) and reports whether the mounted photo found its
  /// decode already warm: same cache key as the precache, no second fetch.
  Future<({bool expectedWarm, bool mountedWarm, int fetches})> run(
    WidgetTester tester, {
    required double? ring,
    required double expectedDisc,
  }) async {
    tester.view
      ..physicalSize = const Size(360 * _dpr, 740 * _dpr)
      ..devicePixelRatio = _dpr;
    addTearDown(tester.view.reset);
    PaintingBinding.instance.imageCache.clear();
    _PrecachingController.captured = null;
    final ValueNotifier<String?> url = ValueNotifier<String?>(null);
    addTearDown(url.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          avatarUploadControllerProvider.overrideWith(
            _PrecachingController.new,
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('uk'),
          home: Scaffold(
            body: Center(
              child: ValueListenableBuilder<String?>(
                valueListenable: url,
                builder: (_, String? u, _) => SelfAvatarEditor(
                  initials: 'ОК',
                  imageUrl: u,
                  useSessionImage: false,
                  ringDiameter: ring,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('avatar-edit-badge')));
    await tester.pumpUntilFound(find.byKey(const Key('image-source-gallery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('image-source-gallery')));
    await tester.pump();
    final AvatarPrecache? precache = _PrecachingController.captured;
    expect(precache, isNotNull, reason: 'the binding hands its precache hook');
    await tester.runAsync(() async => precache!(_url));
    await tester.pump();

    final ImageConfiguration config = createLocalImageConfiguration(
      tester.element(find.byType(SelfAvatarEditor)),
    );
    final int px = (expectedDisc * _dpr).round();
    final Object expectedKey = await beauticaResizedProvider(
      _url,
      px,
      px,
    ).obtainKey(config);
    final cache = PaintingBinding.instance.imageCache;
    final bool expectedWarm = cache.containsKey(expectedKey);

    // The upload "finished": the editor now shows the remote photo.
    url.value = _url;
    await tester.pumpAndSettle();
    final Image mounted = tester.widget<Image>(
      find.descendant(
        of: find.byType(RemoteImage),
        matching: find.byType(Image),
      ),
    );
    final Object mountedKey = await mounted.image.obtainKey(config);
    return (
      expectedWarm: expectedWarm,
      mountedWarm: cache.containsKey(mountedKey),
      fetches: fakeCache.getFileStreamCalls,
    );
  }

  testWidgets('ringDiameter 64 @ dpr 3: precaches the 56 dp disc (168 px) — '
      'the key the mounted RemoteImage requests', (tester) async {
    final r = await run(tester, ring: 64, expectedDisc: 56);
    expect(r.expectedWarm, isTrue, reason: 'precache must decode at 168 px');
    expect(r.mountedWarm, isTrue, reason: 'and match the mounted photo key');
    expect(r.fetches, 1, reason: 'the mounted photo reused the precache');
  });

  testWidgets('no ringDiameter: stays at the 96 dp disc (288 px)', (
    tester,
  ) async {
    final r = await run(tester, ring: null, expectedDisc: 96);
    expect(r.expectedWarm, isTrue);
    expect(r.mountedWarm, isTrue);
    expect(r.fetches, 1);
  });

  testWidgets('without snackBottomInset (every non-client host) the photo '
      'snack stays at the bottom edge', (tester) async {
    await tester.pumpApp(
      const SelfAvatarEditor(initials: 'ОК', useSessionImage: false),
      overrides: <Object>[...scriptedAvatarOverrides],
    );
    await changeAvatarFromGallery(tester);

    expect(velvetSnackGapBelow(tester), moreOrLessEquals(VelvetSpacing.md));
    await pumpPastVelvetSnack(tester);
  });
}
