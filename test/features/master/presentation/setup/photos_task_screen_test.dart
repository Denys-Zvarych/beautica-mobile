// Phase 666 (D3) — the setup hub's one «Фото» task (`PhotosTaskScreen`):
// the own avatar on top, the portfolio grid below, no name field.
//
// Real PortfolioEditController + real MediaPickService over the scripted
// gateway; scripted upload transport + portfolio read. Finders are Keys / ARB
// strings, never raw Ukrainian literals.
//   • empty state; multi-pick 3 → 3 pending tiles → 3 POSTs → «3/30»;
//   • delete → confirm → DELETE; at 30 the add tile STAYS and shows MED-39;
//   • popping during an upload does NOT cancel it (the controller keeps its
//     own keep-alive while it owns pending entries) — the photo still lands;
//   • a photo tap opens the viewer; «Зберегти» pops `true`.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/media/upload/upload_task.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/master/domain/master.dart';
import 'package:beautica_mobile/features/master/presentation/master_profile_notifier.dart';
import 'package:beautica_mobile/features/master/presentation/setup/photos_task_screen.dart';
import 'package:beautica_mobile/features/master/presentation/widgets/own_portfolio_rail.dart';
import 'package:beautica_mobile/core/widgets/neumorphic.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/media/pick/scripted_pick_gateway.dart';
import '../../../../helpers/fake_media_cache.dart';
import '../../../../helpers/fakes/fake_secure_storage.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/scratch_dir.dart';
import '../../../../helpers/velvet_snack_matchers.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const String _kMasterId = 'master-1';
const PortfolioOwner _owner = PortfolioOwner.masterSelf(_kMasterId);

const Master _master = Master(
  id: _kMasterId,
  firstName: 'Олена',
  lastName: 'Ковальчук',
  avgRating: 0,
  reviewCount: 0,
  type: MasterType.independentMaster,
);

PortfolioPhoto _photo(int i) =>
    PortfolioPhoto(id: 'p$i', url: 'https://media.test/$i.jpg');

List<PortfolioPhoto> _stored = const <PortfolioPhoto>[];

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: _kMasterId,
      email: 'o@beautica.ua',
      role: UserRole.independentMaster,
      firstName: 'Олена',
      lastName: 'Ковальчук',
    ),
    accessToken: 't',
  );
}

class _Profile extends MasterProfile {
  @override
  Future<Master> build() async => _master;
}

class _Portfolio extends PortfolioNotifier {
  @override
  Future<List<PortfolioPhoto>> build(PortfolioOwner owner) async => _stored;
}

class _Uploads implements MediaUploadRepository {
  final List<PortfolioOwner> uploaded = <PortfolioOwner>[];
  final List<(PortfolioOwner, String)> deletes = <(PortfolioOwner, String)>[];
  Completer<PortfolioPhoto> result = Completer<PortfolioPhoto>();
  int cancelCalls = 0;

  @override
  UploadTask<PortfolioPhoto> uploadPortfolioPhoto(
    PortfolioOwner owner,
    File file,
  ) {
    uploaded.add(owner);
    final Completer<PortfolioPhoto> c = result = Completer<PortfolioPhoto>();
    return UploadTask<PortfolioPhoto>(
      progress: StreamController<double>.broadcast().stream,
      result: c.future,
      onCancel: () {
        cancelCalls++;
        if (!c.isCompleted) c.completeError(const UploadCancelledFailure());
      },
    );
  }

  @override
  Future<void> deletePortfolioPhoto(
    PortfolioOwner owner,
    String mediaId,
  ) async {
    deletes.add((owner, mediaId));
  }

  @override
  Future<List<PortfolioPhoto>> getMasterPortfolio(String masterId) =>
      throw UnimplementedError();

  int avatarUploads = 0;

  @override
  UploadTask<String> uploadAvatar(File file) {
    avatarUploads++;
    return UploadTask<String>(
      progress: StreamController<double>.broadcast().stream,
      result: Future<String>.value('https://media.test/avatar.jpg'),
      onCancel: () {},
    );
  }

  @override
  Future<void> deleteAvatar() => throw UnimplementedError();

  @override
  UploadTask<String> uploadSalonImage(
    String salonId,
    SalonImageSlot slot,
    File file,
  ) => throw UnimplementedError();

  @override
  Future<void> deleteSalonImage(String salonId, SalonImageSlot slot) =>
      throw UnimplementedError();
}

/// Interleaves real-async turns (the pick pipeline does real file I/O) with
/// frames until [cond] holds.
Future<void> _pumpUntil(WidgetTester tester, bool Function() cond) async {
  for (int i = 0; i < 300 && !cond(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    // fixed-wait-ok: one frame per real-async turn inside a bounded poll.
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(cond(), isTrue, reason: 'condition never held');
}

final Finder _anyPendingTile = find.byWidgetPredicate(
  (Widget w) => switch (w.key) {
    ValueKey<String>(:final String value) => value.startsWith(
      'portfolio-pending-',
    ),
    _ => false,
  },
);

/// Waits until every pending tile's local preview finished decoding (landing
/// an upload deletes the scratch file under a decode still in flight).
Future<void> _settlePendingPreviews(WidgetTester tester) async {
  final Finder images = find.descendant(
    of: _anyPendingTile,
    matching: find.byType(Image),
  );
  expect(images, findsWidgets, reason: 'no pending preview to settle');
  final ImageCache cache = tester.binding.imageCache;
  for (final Element e in images.evaluate().toList()) {
    final ImageProvider<Object> provider = (e.widget as Image).image;
    final Object key = await provider.obtainKey(
      createLocalImageConfiguration(e),
    );
    await _pumpUntil(tester, () => !cache.statusForKey(key).pending);
  }
}

const Key _addTile = Key('portfolio-add-tile');

void main() {
  late Directory scratch;
  late Directory outside;
  late ScriptedPickGateway gw;
  late _Uploads uploads;
  late GoRouter router;
  late bool? popResult;

  setUp(() {
    _stored = const <PortfolioPhoto>[];
    popResult = null;
    scratch = Directory.systemTemp.createTempSync('portfolio_task_scratch');
    outside = Directory.systemTemp.createTempSync('portfolio_task_out');
    gw = ScriptedPickGateway(scratch: scratch, outside: outside)
      ..multiPickCount = 3;
    uploads = _Uploads();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  });
  tearDown(() {
    router.dispose();
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    deleteScratchDir(scratch);
    deleteScratchDir(outside);
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(900, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    router = GoRouter(
      initialLocation: '/start',
      routes: <RouteBase>[
        GoRoute(
          path: '/start',
          builder: (_, _) => Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                key: const Key('start'),
                onPressed: () async {
                  popResult = await context.push<bool>(
                    RouteNames.masterSetupPhotos,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/profile-rail',
          builder: (_, _) =>
              const Scaffold(body: OwnPortfolioRail(masterId: _kMasterId)),
        ),
        GoRoute(
          path: RouteNames.masterSetupPhotos,
          builder: (_, _) => const PhotosTaskScreen(),
        ),
      ],
    );
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        masterProfileProvider.overrideWith(_Profile.new),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
        mediaPickServiceProvider.overrideWithValue(
          MediaPickService(gw, tempDir: () async => scratch),
        ),
        mediaUploadRepositoryProvider.overrideWithValue(uploads),
        portfolioProvider.overrideWith2((_) => _Portfolio()),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start')));
    await tester.pumpAndSettle();
  }

  Future<void> pickFromGallery(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
    await tester.tap(find.byKey(const Key('image-source-gallery')));
    await _pumpUntil(tester, () => uploads.uploaded.isNotEmpty);
    await tester.pump();
    await _settlePendingPreviews(tester);
  }

  testWidgets(
    'empty: the invitation copy, no grid; the well opens the picker',
    (tester) async {
      await pump(tester);

      expect(find.byKey(const Key('setup-task-intro')), findsOneWidget);
      expect(find.text(_l10n.setupHubPhotosIntroTitle), findsOneWidget);
      expect(find.text(_l10n.setupHubPhotosIntroLead), findsOneWidget);
      expect(find.text(_l10n.portfolioEmptyOwn), findsOneWidget);
      expect(find.text(_l10n.setupHubPortfolioEmptyHint), findsOneWidget);
      expect(find.byKey(const Key('portfolio-task-count')), findsNothing);
      expect(find.byKey(_addTile), findsNothing);

      await tester.tap(find.byKey(const Key('portfolio-task-empty')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
    },
  );

  testWidgets('the avatar sits ABOVE the work-photo header; no name field', (
    tester,
  ) async {
    await pump(tester);

    expect(find.byKey(const Key('photos-avatar-row')), findsOneWidget);
    expect(find.byKey(const Key('photos-avatar-editor')), findsOneWidget);
    expect(find.text(_l10n.setupHubPhotosAvatarTitle), findsOneWidget);
    expect(find.text(_l10n.setupHubPhotosAvatarHintEmpty), findsOneWidget);
    expect(find.text(_l10n.setupHubPhotosWorksTitle), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const Key('photos-avatar-row'))).dy,
      lessThan(tester.getTopLeft(find.text(_l10n.setupHubPhotosWorksTitle)).dy),
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byKey(const Key('btn-change-name')), findsNothing);
  });

  testWidgets('avatar pick → crop → POST of the avatar (not a portfolio '
      'photo)', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('photos-avatar-editor')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
    await tester.tap(find.byKey(const Key('image-source-gallery')));
    await _pumpUntil(tester, () => uploads.avatarUploads > 0);

    expect(uploads.avatarUploads, 1);
    expect(uploads.uploaded, isEmpty);
    await pumpVelvetSnackIn(tester);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('multi-pick 3: 3 pending tiles, 3 uploads for MY portfolio, '
      'header «3/30», the add tile stays first', (tester) async {
    await pump(tester);
    await pickFromGallery(
      tester,
      find.byKey(const Key('portfolio-task-empty')),
    );

    expect(_anyPendingTile.evaluate(), hasLength(3));
    expect(
      find.text(_l10n.setupHubPhotosWorksCount(3, kPortfolioMaxPhotos)),
      findsOneWidget,
    );
    expect(find.byKey(_addTile), findsOneWidget);
    expect(gw.lastMultiLimit, kPortfolioMaxPhotos);

    // The queue sends one at a time: land each, the next goes out.
    for (int i = 0; i < 3; i++) {
      await _pumpUntil(tester, () => uploads.uploaded.length > i);
      uploads.result.complete(_photo(100 + i));
      await tester.pump();
    }
    await _pumpUntil(tester, () => _anyPendingTile.evaluate().isEmpty);

    expect(uploads.uploaded, everyElement(_owner));
    expect(uploads.uploaded, hasLength(3));
    expect(
      find.byKey(Key('portfolio-photo-${_photo(100).id}')),
      findsOneWidget,
    );
    expect(
      find.text(_l10n.setupHubPhotosWorksCount(3, kPortfolioMaxPhotos)),
      findsOneWidget,
    );
  });

  testWidgets('delete one: badge → confirm → DELETE for that photo', (
    tester,
  ) async {
    _stored = <PortfolioPhoto>[_photo(1), _photo(2)];
    await pump(tester);

    expect(
      find.text(_l10n.setupHubPhotosWorksCount(2, kPortfolioMaxPhotos)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('portfolio-photo-delete-p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('portfolio-delete-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
    await tester.pumpAndSettle();

    expect(uploads.deletes, <(PortfolioOwner, String)>[(_owner, 'p1')]);
    expect(find.byKey(const Key('portfolio-photo-p1')), findsNothing);
    expect(
      find.text(_l10n.setupHubPhotosWorksCount(1, kPortfolioMaxPhotos)),
      findsOneWidget,
    );
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('at 30 the add tile STAYS; a tap shows the MED-39 error and '
      'opens no sheet / picker', (tester) async {
    _stored = <PortfolioPhoto>[
      for (int i = 0; i < kPortfolioMaxPhotos; i++) _photo(i),
    ];
    await pump(tester);

    expect(find.byKey(_addTile), findsOneWidget);
    expect(
      find.text(_l10n.setupHubPhotosWorksCount(30, kPortfolioMaxPhotos)),
      findsOneWidget,
    );
    await tester.tap(find.byKey(_addTile));
    await tester.pump();
    await pumpVelvetSnackIn(tester);

    expect(find.byKey(const Key('image-source-gallery')), findsNothing);
    expect(gw.lastMultiLimit, isNull);
    expect(uploads.uploaded, isEmpty);
    expectVelvetSnack(
      _l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
      variant: VelvetSnackVariant.error,
    );
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('popping during an upload does not cancel it: the photo still '
      'lands (keep-alive)', (tester) async {
    gw.multiPickCount = 1;
    await pump(tester);
    await pickFromGallery(
      tester,
      find.byKey(const Key('portfolio-task-empty')),
    );

    await tester.tap(find.byKey(const Key('photos-done')));
    await tester.pumpAndSettle();
    expect(popResult, isTrue);
    expect(find.byType(PhotosTaskScreen), findsNothing);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byKey(const Key('start'))),
    );
    // The screen is gone; the controller (and its upload) is not.
    expect(container.exists(portfolioEditControllerProvider(_owner)), isTrue);
    expect(uploads.cancelCalls, 0);

    uploads.result.complete(_photo(7));
    await _pumpUntil(
      tester,
      () => container.read(portfolioEditControllerProvider(_owner)).isEmpty,
    );
    expect(uploads.cancelCalls, 0);
  });

  testWidgets('a photo tap opens the full-screen viewer', (tester) async {
    _stored = <PortfolioPhoto>[_photo(1), _photo(2)];
    await pump(tester);

    await tester.tap(find.byKey(const Key('portfolio-photo-p2')));
    await tester.pumpAndSettle();

    expect(find.byType(PortfolioPhotoViewer), findsOneWidget);
  });

  testWidgets('«Зберегти» is enabled with nothing added and pops true', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('photos-done')));
    await tester.pumpAndSettle();

    expect(popResult, isTrue);
  });

  testWidgets('tiles look like the profile portfolio: the rail radius and '
      'the rail gap, no square corners', (tester) async {
    _stored = <PortfolioPhoto>[_photo(1), _photo(2)];
    await pump(tester);

    final SliverGridDelegateWithFixedCrossAxisCount grid =
        tester.widget<GridView>(find.byType(GridView)).gridDelegate
            as SliverGridDelegateWithFixedCrossAxisCount;
    expect(grid.mainAxisSpacing, PortfolioRail.gap);
    expect(grid.crossAxisSpacing, PortfolioRail.gap);
    final Finder firstTileClip = find
        .descendant(
          of: find.byType(PortfolioTile).first,
          matching: find.byType(ClipRRect),
        )
        .first;
    final BorderRadius setupRadius = tester
        .widget<ClipRRect>(firstTileClip)
        .borderRadius
        .resolve(TextDirection.ltr);
    final NeumorphicInset setupWell = tester.widget<NeumorphicInset>(
      find.descendant(
        of: find.byKey(_addTile),
        matching: find.byType(NeumorphicInset),
      ),
    );

    // The profile's own rail, pumped with the same fakes, is the reference.
    router.go('/profile-rail');
    await tester.pumpAndSettle();
    expect(find.byType(OwnPortfolioRail), findsOneWidget);
    final BorderRadius profileRadius = tester
        .widget<ClipRRect>(firstTileClip)
        .borderRadius
        .resolve(TextDirection.ltr);
    final NeumorphicInset profileWell = tester.widget<NeumorphicInset>(
      find.descendant(
        of: find.byType(PortfolioAddTile),
        matching: find.byType(NeumorphicInset),
      ),
    );

    expect(profileRadius, isNot(BorderRadius.zero));
    expect(setupRadius, profileRadius);
    expect(setupWell.radius, profileWell.radius);
    expect(setupWell.radius, isNot(0));
  });
}
