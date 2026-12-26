// Phase 671 (D1) — the salon setup hub's «Фото» task (`SalonPhotosTaskScreen`):
// «Фото салону» (cover, logo, «Галерея салону») and «Ваші фото як майстра»
// (own avatar + works).
//
// REAL editors, controllers and management profile over fakes of the salon
// repository, the media upload repository and the pick gateway. Each pick is
// asserted at the WIRE slot it lands in: logo / cover slot of THIS salon, the
// SALON portfolio owner, the owner's own master portfolio, `/media/avatar`.
// Finders are Keys / ARB strings, never raw Ukrainian literals.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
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
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/presentation/setup/salon_photos_task_screen.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:beautica_mobile/routing/route_names.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/media/pick/scripted_pick_gateway.dart';
import '../../../../helpers/fake_media_cache.dart';
import '../../../../helpers/fakes/fake_salon_repository.dart';
import '../../../../helpers/fakes/fake_secure_storage.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/scratch_dir.dart';
import '../../../../helpers/velvet_snack_matchers.dart';

final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const String _kSalonId = 'salon-1';
const String _kMasterId = 'master-1';
const PortfolioOwner _salonOwner = PortfolioOwner.salon(_kSalonId);
const PortfolioOwner _worksOwner = PortfolioOwner.masterSelf(_kMasterId);

const Master _master = Master(
  id: _kMasterId,
  salonId: _kSalonId,
  firstName: 'Олена',
  lastName: 'Ковальчук',
  avgRating: 0,
  reviewCount: 0,
  type: MasterType.salonOwner,
);

PortfolioPhoto _photo(String prefix, int i) =>
    PortfolioPhoto(id: '$prefix$i', url: 'https://media.test/$prefix$i.jpg');

final Map<PortfolioOwner, List<PortfolioPhoto>> _stored =
    <PortfolioOwner, List<PortfolioPhoto>>{};

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => const AuthSession.authenticated(
    user: User(
      id: 'user-1',
      email: 'o@beautica.ua',
      role: UserRole.salonOwner,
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
  Future<List<PortfolioPhoto>> build(PortfolioOwner owner) async =>
      _stored[owner] ?? const <PortfolioPhoto>[];
}

/// Records the WIRE slot every pick lands in.
class _Uploads implements MediaUploadRepository {
  final List<(String, SalonImageSlot)> salonImages =
      <(String, SalonImageSlot)>[];
  final List<PortfolioOwner> portfolio = <PortfolioOwner>[];
  int avatarUploads = 0;
  Completer<PortfolioPhoto> result = Completer<PortfolioPhoto>();

  @override
  UploadTask<String> uploadSalonImage(
    String salonId,
    SalonImageSlot slot,
    File file,
  ) {
    salonImages.add((salonId, slot));
    return UploadTask<String>(
      progress: StreamController<double>.broadcast().stream,
      result: Future<String>.value('https://media.test/${slot.name}.jpg'),
      onCancel: () {},
    );
  }

  @override
  UploadTask<PortfolioPhoto> uploadPortfolioPhoto(
    PortfolioOwner owner,
    File file,
  ) {
    portfolio.add(owner);
    final Completer<PortfolioPhoto> c = result = Completer<PortfolioPhoto>();
    return UploadTask<PortfolioPhoto>(
      progress: StreamController<double>.broadcast().stream,
      result: c.future,
      onCancel: () {
        if (!c.isCompleted) c.completeError(const UploadCancelledFailure());
      },
    );
  }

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
  Future<void> deleteSalonImage(String salonId, SalonImageSlot slot) =>
      throw UnimplementedError();

  @override
  Future<List<PortfolioPhoto>> getMasterPortfolio(String masterId) =>
      throw UnimplementedError();

  @override
  Future<void> deletePortfolioPhoto(PortfolioOwner owner, String mediaId) =>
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

/// The leading add tile of the strip keyed [strip].
Finder _addIn(Key strip) => find.descendant(
  of: find.byKey(strip),
  matching: find.byKey(const Key('portfolio-add-tile')),
);

void main() {
  late Directory scratch;
  late Directory outside;
  late ScriptedPickGateway gw;
  late _Uploads uploads;
  late FakeSalonRepository repo;
  late GoRouter router;
  late bool? popResult;

  setUp(() {
    _stored.clear();
    popResult = null;
    scratch = Directory.systemTemp.createTempSync('salon_photos_scratch');
    outside = Directory.systemTemp.createTempSync('salon_photos_out');
    gw = ScriptedPickGateway(scratch: scratch, outside: outside)
      ..multiPickCount = 1;
    uploads = _Uploads();
    repo = FakeSalonRepository(
      salon: const Salon(id: _kSalonId, name: 'Studio Lumière'),
    );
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

  /// 360x740, the size the design is verified at.
  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(360, 740)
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
                    RouteNames.ownerSetupPhotos,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: RouteNames.ownerSetupPhotos,
          builder: (_, _) => const SalonPhotosTaskScreen(
            salonId: _kSalonId,
            masterId: _kMasterId,
          ),
        ),
      ],
    );
    await tester.pumpRoutedApp(
      router,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        masterProfileProvider.overrideWith(_Profile.new),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
        salonRepositoryProvider.overrideWithValue(repo),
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

  Future<void> chooseGallery(WidgetTester tester) async {
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
    await tester.tap(find.byKey(const Key('image-source-gallery')));
  }

  testWidgets('empty: the intro, both sections with their «де це видно» '
      'lines, every control; fits 360x740 with no page scroll', (tester) async {
    await pump(tester);

    expect(find.text(_l10n.salonSetupPhotosIntroTitle), findsOneWidget);
    expect(find.text(_l10n.salonSetupPhotosIntroLead), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('photos-salon')),
        matching: find.text(_l10n.salonSetupPhotosSalonTitle),
      ),
      findsOneWidget,
    );
    // The two «де це видно» lines are the approved copy, verbatim.
    expect(
      _l10n.salonSetupPhotosSalonWhere,
      'Видно на сторінці салону та в пошуку',
    );
    expect(_l10n.salonSetupPhotosMasterWhere, 'Видно у вашому профілі майстра');
    expect(find.text(_l10n.salonSetupPhotosSalonWhere), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('photos-master')),
        matching: find.text(_l10n.salonSetupPhotosMasterWhere),
      ),
      findsOneWidget,
    );
    expect(find.text(_l10n.salonSetupPhotosGalleryTitle), findsOneWidget);
    expect(find.text(_l10n.salonSetupPhotosWorksTitle), findsOneWidget);
    for (final Key k in const <Key>[
      Key('salon-cover-editor'),
      Key('salon-cover-edit'),
      Key('salon-logo-editor'),
      Key('salon-photos-avatar-editor'),
      Key('salon-photos-done'),
    ]) {
      expect(find.byKey(k), findsOneWidget, reason: '$k');
    }
    expect(_addIn(const Key('photos-salon-gallery')), findsOneWidget);
    expect(_addIn(const Key('photos-works')), findsOneWidget);
    // No count until there is a stored photo.
    expect(
      find.text(_l10n.setupHubPhotosWorksCount(0, kPortfolioMaxPhotos)),
      findsNothing,
    );

    // Feedback #3: the PAGE does not scroll (the strips scroll inside).
    final ScrollableState page = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(page.position.axis, Axis.vertical);
    expect(page.position.maxScrollExtent, 0);
  });

  testWidgets('filled: both strips are 64 dp, the counts read «N з 30», the '
      'tiles are the stored photos', (tester) async {
    _stored[_salonOwner] = <PortfolioPhoto>[
      for (int i = 0; i < 8; i++) _photo('s', i),
    ];
    _stored[_worksOwner] = <PortfolioPhoto>[
      for (int i = 0; i < 5; i++) _photo('w', i),
    ];
    await pump(tester);

    expect(
      find.descendant(
        of: find.byKey(const Key('photos-salon-gallery-label')),
        matching: find.text(_l10n.setupHubPhotosWorksCount(8, 30)),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('photos-works-label')),
        matching: find.text(_l10n.setupHubPhotosWorksCount(5, 30)),
      ),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const Key('portfolio-photo-s0'))),
      const Size.square(kSalonPhotosStripThumb),
    );
    expect(
      tester.getSize(find.byKey(const Key('portfolio-photo-w0'))),
      const Size.square(kSalonPhotosStripThumb),
    );
    expect(
      tester.getSize(_addIn(const Key('photos-works'))),
      const Size.square(kSalonPhotosStripThumb),
    );
    expect(
      tester.getSize(find.byKey(const Key('salon-photos-avatar-editor'))),
      const Size.square(kSalonPhotosStripThumb),
    );
    // The page still fits (a filled strip grows sideways, never down).
    final ScrollableState page = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(page.position.maxScrollExtent, 0);
  });

  testWidgets('R6: the add tiles are icon-only — no visible «Додати фото» '
      'Text, the semantics label stays', (tester) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await pump(tester);

    expect(find.byKey(const Key('portfolio-add-tile')), findsNWidgets(2));
    expect(find.text(_l10n.portfolioAddPhoto), findsNothing);
    expect(find.bySemanticsLabel(_l10n.portfolioAddPhoto), findsNWidgets(2));
    handle.dispose();
  });

  testWidgets('L3: the cover decodes at the CARD width x DPR, bounded by '
      'width only (an 84 dp banner must not height-bound the decode)', (
    tester,
  ) async {
    repo = FakeSalonRepository(
      salon: const Salon(
        id: _kSalonId,
        name: 'Studio Lumière',
        coverImageUrl: 'https://media.test/cover.jpg',
      ),
    );
    await pump(tester);
    tester.view.devicePixelRatio = 2;
    await tester.pumpAndSettle();

    final Finder image = find.descendant(
      of: find.byKey(const Key('salon-cover-editor')),
      matching: find.byType(Image),
    );
    final ResizeImage provider =
        tester.widget<Image>(image).image as ResizeImage;
    final double cardWidth = tester
        .getSize(find.byKey(const Key('salon-cover-editor')))
        .width;
    expect(provider.width, (cardWidth * 2).round());
    expect(provider.height, isNull);
  });

  testWidgets('logo pick → the LOGO slot of this salon', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('salon-logo-editor')));
    await chooseGallery(tester);
    await _pumpUntil(tester, () => uploads.salonImages.isNotEmpty);

    expect(uploads.salonImages, <(String, SalonImageSlot)>[
      (_kSalonId, SalonImageSlot.logo),
    ]);
    await pumpVelvetSnackIn(tester);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('cover pick → the COVER slot of this salon', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('salon-cover-edit')));
    await chooseGallery(tester);
    await _pumpUntil(tester, () => uploads.salonImages.isNotEmpty);

    expect(uploads.salonImages, <(String, SalonImageSlot)>[
      (_kSalonId, SalonImageSlot.cover),
    ]);
    await pumpVelvetSnackIn(tester);
    await pumpPastVelvetSnack(tester);
  });

  testWidgets('salon gallery add → the SALON portfolio owner', (tester) async {
    await pump(tester);

    await tester.tap(_addIn(const Key('photos-salon-gallery')));
    await chooseGallery(tester);
    await _pumpUntil(tester, () => uploads.portfolio.isNotEmpty);

    expect(uploads.portfolio, <PortfolioOwner>[_salonOwner]);
  });

  testWidgets('works add → the owner\'s own MASTER portfolio, never the '
      'salon\'s', (tester) async {
    await pump(tester);

    await tester.tap(_addIn(const Key('photos-works')));
    await chooseGallery(tester);
    await _pumpUntil(tester, () => uploads.portfolio.isNotEmpty);

    expect(uploads.portfolio, <PortfolioOwner>[_worksOwner]);
  });

  testWidgets(
    'avatar pick → POST /media/avatar (no portfolio, no salon slot)',
    (tester) async {
      await pump(tester);

      await tester.tap(find.byKey(const Key('avatar-edit-badge')));
      await chooseGallery(tester);
      await _pumpUntil(tester, () => uploads.avatarUploads > 0);

      expect(uploads.avatarUploads, 1);
      expect(uploads.portfolio, isEmpty);
      expect(uploads.salonImages, isEmpty);
      await pumpVelvetSnackIn(tester);
      await pumpPastVelvetSnack(tester);
    },
  );

  testWidgets('«Зберегти» pops true', (tester) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('salon-photos-done')));
    await tester.pumpAndSettle();

    expect(popResult, isTrue);
    expect(find.byType(SalonPhotosTaskScreen), findsNothing);
  });

  testWidgets('the top-bar back pops true too (uploads commit on pick)', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.byKey(const Key('btn-back-salon-photos-task')));
    await tester.pumpAndSettle();

    expect(popResult, isTrue);
  });

  testWidgets('system back pops true', (tester) async {
    await pump(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(popResult, isTrue);
    expect(find.byType(SalonPhotosTaskScreen), findsNothing);
  });

  // SAL-D10 / MED-39: both strips keep the add tile at the 30 cap; the tap
  // answers with the limit error and opens no sheet, picker or upload.
  for (final (String, Key, PortfolioOwner) strip
      in <(String, Key, PortfolioOwner)>[
        ('salon gallery', const Key('photos-salon-gallery'), _salonOwner),
        ('own works', const Key('photos-works'), _worksOwner),
      ]) {
    testWidgets('${strip.$1} at 30: the add tile stays, a tap shows the limit '
        'error and opens no picker / upload', (tester) async {
      _stored[strip.$3] = <PortfolioPhoto>[
        for (int i = 0; i < kPortfolioMaxPhotos; i++) _photo('c', i),
      ];
      await pump(tester);

      expect(_addIn(strip.$2), findsOneWidget);
      await tester.tap(_addIn(strip.$2));
      await tester.pump();
      await pumpVelvetSnackIn(tester);

      expect(find.byKey(const Key('image-source-gallery')), findsNothing);
      expect(uploads.portfolio, isEmpty);
      expectVelvetSnack(
        _l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });
  }
}
