// Phase 405 (9.10) — the salon portfolio EDITOR on «Про салон»
// (salon_management_profile_screen.dart).
//
//   • D3 gating: owner of THIS salon → editable; owner while `mySalonsProvider`
//     is still settling → read-only; salon admin → editable; logo / cover stay
//     owner-only (regression).
//   • D8: the remove badge is on EVERY salon photo, for owner and admin alike
//     (no uploader branching).
//   • D4 add: add tile → source sheet → upload to `PortfolioOwner.salon(id)`
//     → pending tile with progress → the photo lands first; server 409 →
//     limit warning snack.
//   • D5 delete: badge → «Видалити фото?» → optimistic hide → gone; dismiss →
//     nothing; failure → the photo comes back + error snack; D7 403 →
//     forbidden snack + the list is re-read.
//   • CONTROLLER LIFETIME (403 perf INFO): an in-flight upload survives frames
//     AND a switch to another tab and back — the screen keeps the
//     auto-dispose write controller alive; a `ref.read`-only wiring would
//     dispose it and cancel the upload.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/media_config.dart';
import 'package:beautica_mobile/core/media/beautica_image.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/media/upload/upload_task.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/core/widgets/upload_state_overlay.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/notifications/presentation/unread_notifications_notifier.dart';
import 'package:beautica_mobile/features/salon/application/my_salons_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_management_profile_notifier.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:beautica_mobile/features/salon/domain/salon_staff_member.dart';
import 'package:beautica_mobile/features/salon/presentation/salon_management_profile_screen.dart';
import 'package:beautica_mobile/shared/feedback/photo_upload_pill.dart';
import 'package:beautica_mobile/shared/feedback/velvet_snack.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_photo_viewer.dart';
import 'package:beautica_mobile/shared/widgets/portfolio_rail.dart';
import 'package:beautica_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../core/media/pick/scripted_pick_gateway.dart';
import '../../../helpers/fake_media_cache.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/pump_app.dart';
import '../../../helpers/rendered_image_url.dart';
import '../../../helpers/scratch_dir.dart';
import '../../../helpers/velvet_snack_matchers.dart';

/// UA copy resolved from the ARB (no Cyrillic literals in finders).
final AppLocalizations _l10n = lookupAppLocalizations(const Locale('uk'));

const String _kSalonId = 'salon-1';
const PortfolioOwner _owner = PortfolioOwner.salon(_kSalonId);

const Salon _salon = Salon(id: _kSalonId, name: 'Салон «Вельвет»');

const PortfolioPhoto _byOwner = PortfolioPhoto(
  id: 'by-owner',
  url: 'https://media.test/salons/1/a.jpg',
);
const PortfolioPhoto _byAdmin = PortfolioPhoto(
  id: 'by-admin',
  url: 'https://media.test/salons/1/b.jpg',
);
const PortfolioPhoto _fresh = PortfolioPhoto(
  id: 'fresh',
  url: 'https://media.test/salons/1/fresh.jpg',
);

UserRole _role = UserRole.salonOwner;

/// The salon a SALON_ADMIN session is bound to (S2: an admin of ANOTHER
/// salon must get no editor affordances here).
String _adminSalonId = _kSalonId;

User _user(UserRole role) => User(
  id: role == UserRole.salonOwner ? 'owner-1' : 'admin-1',
  email: 'x@beautica.ua',
  role: role,
  firstName: 'Оксана',
  lastName: 'Швець',
  salonId: role == UserRole.salonAdmin ? _adminSalonId : null,
);

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async =>
      AuthSession.authenticated(user: _user(_role), accessToken: 't');

  /// S2 — the session's bound salon changes mid-session (e.g. the admin was
  /// moved to another salon and the next `/users/me` read says so).
  void rebindAdminTo(String salonId) {
    _adminSalonId = salonId;
    state = AsyncData<AuthSession>(
      AuthSession.authenticated(user: _user(_role), accessToken: 't'),
    );
  }
}

class _Manage extends SalonManagementProfile {
  @override
  Future<SalonManagementProfileData> build(String salonId) async =>
      (_salon, const <SalonStaffMember>[]);
}

class _MySalons extends MySalons {
  @override
  Future<List<Salon>> build() async => const <Salon>[_salon];
}

class _MySalonsPending extends MySalons {
  @override
  Future<List<Salon>> build() => Completer<List<Salon>>().future;
}

/// The salon portfolio read: [photos], counting builds (a D7 re-read).
List<PortfolioPhoto> _stored = const <PortfolioPhoto>[_byOwner, _byAdmin];
int _portfolioBuilds = 0;

class _Portfolio extends PortfolioNotifier {
  @override
  Future<List<PortfolioPhoto>> build(PortfolioOwner owner) async {
    _portfolioBuilds++;
    return _stored;
  }
}

/// Scripted portfolio transport.
class _Uploads implements MediaUploadRepository {
  final List<PortfolioOwner> uploaded = <PortfolioOwner>[];
  final List<(PortfolioOwner, String)> deletes = <(PortfolioOwner, String)>[];
  Completer<PortfolioPhoto> result = Completer<PortfolioPhoto>();
  StreamController<double> progress = StreamController<double>.broadcast();
  int cancelCalls = 0;
  UploadFailure? deleteFailure;
  Completer<void>? holdDelete;

  @override
  UploadTask<PortfolioPhoto> uploadPortfolioPhoto(
    PortfolioOwner owner,
    File file,
  ) {
    uploaded.add(owner);
    final Completer<PortfolioPhoto> c = result = Completer<PortfolioPhoto>();
    progress = StreamController<double>.broadcast();
    return UploadTask<PortfolioPhoto>(
      progress: progress.stream,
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
    final Completer<void>? hold = holdDelete;
    if (hold != null) await hold.future;
    final UploadFailure? f = deleteFailure;
    if (f != null) throw f;
  }

  @override
  Future<List<PortfolioPhoto>> getMasterPortfolio(String masterId) =>
      throw UnimplementedError();

  @override
  UploadTask<String> uploadAvatar(File file) => throw UnimplementedError();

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

const Key _addTile = Key('portfolio-add-tile');
Key _deleteBadge(String id) => Key('portfolio-photo-delete-$id');
Key _photo(String id) => Key('portfolio-photo-$id');

/// Any pending-upload tile (or its discard badge) on the rail.
final Finder _anyPendingTile = find.byWidgetPredicate(
  (Widget w) => switch (w.key) {
    ValueKey<String>(:final String value) => value.startsWith(
      'portfolio-pending-',
    ),
    _ => false,
  },
);

/// Waits until every pending tile's local preview has finished decoding.
/// The decode is REAL file I/O racing the test: landing the upload unmounts
/// the tile and deletes the staged scratch file, and a decode still in flight
/// then fails with NO error listener left (`ImageCache` adds none), so Flutter
/// reports a `PathNotFoundException` into the test (CI-only flake, phase 407
/// D4). Polls the tile's OWN provider key until the load is no longer
/// pending in the cache.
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
    // Settled = no longer pending: decoded, or failed while the tile's
    // `Image` was still listening (its errorBuilder handled it — the
    // fixture's staged bytes are not a decodable image).
    await _pumpUntil(tester, () => !cache.statusForKey(key).pending);
  }
}

/// Phase 617 — waits for the top pill to show the gallery batch RESULT [text]
/// (the summary moved from a snack to the pill; the texts did not), checks its
/// variant and that NO batch snack was shown.
Future<void> _awaitPillResult(
  WidgetTester tester,
  String text,
  VelvetSnackVariant variant,
) async {
  await _pumpUntil(tester, () => find.text(text).evaluate().isNotEmpty);
  // fixed-wait-ok: the pill's dwell timer / fade-out must be played out (a Timer never fires under pumpAndSettle)
  await tester.pump(const Duration(milliseconds: 250)); // fade in
  expect(
    find.byType(VelvetSnack),
    findsNothing,
    reason: 'the pill, not a snack',
  );
  final PhotoUploadPill pill = tester.widget<PhotoUploadPill>(
    find.byType(PhotoUploadPill),
  );
  expect(pill.progress.result?.variant, variant);
}

/// Plays the pill's dwell (5 s covers the longest) and fade-out so no timer
/// outlives the test. Explicit `pump(Duration)` — `pumpAndSettle` never fires
/// a Timer.
Future<void> _drainPill(WidgetTester tester) async {
  await tester.pump(kPhotoUploadPillProblemDwell);
  // fixed-wait-ok: the pill's dwell timer / fade-out must be played out (a Timer never fires under pumpAndSettle)
  await tester.pump(const Duration(milliseconds: 300));
  // fixed-wait-ok: the pill's dwell timer / fade-out must be played out (a Timer never fires under pumpAndSettle)
  await tester.pump(const Duration(milliseconds: 300));
}

/// Delete badge of photo [id] → the confirm dialog's confirm button.
Future<void> _confirmDelete(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(_deleteBadge(id)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
  await tester.pumpAndSettle();
}

/// Add tile → the source sheet → dismissed via its modal barrier.
Future<void> _openAndCloseSourceSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(_addTile));
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
  await tester.tapAt(const Offset(8, 8)); // the modal barrier
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('image-source-gallery')), findsNothing);
}

/// Delete badge of photo [id] → the dialog → dismissed.
Future<void> _openAndDismissDeleteDialog(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(_deleteBadge(id)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('portfolio-delete-dismiss')));
  await tester.pumpAndSettle();
}

void main() {
  late Directory scratch;
  late Directory outside;
  late ScriptedPickGateway gw;
  late _Uploads uploads;

  setUp(() {
    _stored = const <PortfolioPhoto>[_byOwner, _byAdmin];
    _portfolioBuilds = 0;
    _adminSalonId = _kSalonId;
    scratch = Directory.systemTemp.createTempSync('salon_portfolio_scratch');
    outside = Directory.systemTemp.createTempSync('salon_portfolio_out');
    gw = ScriptedPickGateway(scratch: scratch, outside: outside)
      ..multiPickCount = 1;
    uploads = _Uploads();
    MediaConfig.debugAllowedHosts = <String>{'media.test'};
    debugMediaCacheManager = FakeMediaCacheManager(mediaLoadingForever);
  });
  tearDown(() {
    debugMediaCacheManager = null;
    MediaConfig.debugAllowedHosts = null;
    deleteScratchDir(scratch);
    deleteScratchDir(outside);
  });

  Future<void> pump(
    WidgetTester tester,
    UserRole role, {
    MySalons Function() mySalons = _MySalons.new,
  }) async {
    _role = role;
    await tester.pumpApp(
      // Phase 617: the gallery batch summary is the top pill's job; the app
      // mounts its host in `main.dart`'s builder, the test here.
      const Stack(
        fit: StackFit.expand,
        children: <Widget>[
          SalonManagementProfileScreen(salonId: _kSalonId),
          PhotoUploadPillHost(),
        ],
      ),
      width: 360,
      height: 1200,
      overrides: <Object>[
        authProvider.overrideWith(_Auth.new),
        salonManagementProfileProvider.overrideWith2((_) => _Manage()),
        mySalonsProvider.overrideWith(mySalons),
        hasUnreadNotificationsProvider.overrideWithValue(false),
        secureStorageProvider.overrideWithValue(FakeSecureStorage()),
        mediaPickServiceProvider.overrideWithValue(
          MediaPickService(gw, tempDir: () async => scratch),
        ),
        mediaUploadRepositoryProvider.overrideWithValue(uploads),
        portfolioProvider.overrideWith2((_) => _Portfolio()),
      ],
    );
    await tester.pumpAndSettle();
  }

  group('D3 gating', () {
    testWidgets('owner of THIS salon: add tile, a remove badge on EVERY '
        'photo, «Портфоліо · 2/30»; logo / cover editors present', (
      tester,
    ) async {
      await pump(tester, UserRole.salonOwner);
      expect(find.byKey(_addTile), findsOneWidget);
      expect(find.byKey(_deleteBadge(_byOwner.id)), findsOneWidget);
      expect(find.byKey(_deleteBadge(_byAdmin.id)), findsOneWidget);
      expect(
        find.text(_l10n.portfolioLabelWithCount(2, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
      expect(find.byKey(const Key('salon-logo-editor')), findsOneWidget);
      expect(find.byKey(const Key('salon-cover-edit')), findsOneWidget);
    });

    testWidgets('owner while mySalonsProvider is still settling: the 404 '
        'read-only rail — no add tile, no badges, plain label', (tester) async {
      _role = UserRole.salonOwner;
      await pump(tester, UserRole.salonOwner, mySalons: _MySalonsPending.new);
      expect(find.byType(PortfolioTile), findsNWidgets(2));
      expect(find.byKey(_addTile), findsNothing);
      expect(find.byKey(_deleteBadge(_byOwner.id)), findsNothing);
      expect(find.text(_l10n.masterPortfolioLabel), findsOneWidget);
    });

    testWidgets('salon admin: edits the portfolio (add tile + a badge on '
        'EVERY photo, incl. the owner\'s — D8) but logo / cover stay '
        'owner-only', (tester) async {
      await pump(tester, UserRole.salonAdmin);
      expect(find.byKey(_addTile), findsOneWidget);
      expect(find.byKey(_deleteBadge(_byOwner.id)), findsOneWidget);
      expect(find.byKey(_deleteBadge(_byAdmin.id)), findsOneWidget);
      expect(find.byKey(const Key('salon-logo-editor')), findsNothing);
      expect(find.byKey(const Key('salon-logo-edit-badge')), findsNothing);
      expect(find.byKey(const Key('salon-cover-edit')), findsNothing);
    });

    testWidgets('S2 — a salon admin bound to ANOTHER salon: the read-only '
        'rail — no add tile, no badges, plain label', (tester) async {
      _adminSalonId = 'salon-other';
      await pump(tester, UserRole.salonAdmin);
      expect(find.byType(PortfolioTile), findsNWidgets(2));
      expect(find.byKey(_addTile), findsNothing);
      expect(find.byKey(_deleteBadge(_byOwner.id)), findsNothing);
      expect(find.byKey(_deleteBadge(_byAdmin.id)), findsNothing);
      expect(find.text(_l10n.masterPortfolioLabel), findsOneWidget);
    });

    testWidgets('S2 — an admin re-bound to ANOTHER salon MID-SESSION loses '
        'the editor affordances at once (no re-navigation)', (tester) async {
      await pump(tester, UserRole.salonAdmin);
      expect(find.byKey(_addTile), findsOneWidget);
      expect(find.byKey(_deleteBadge(_byOwner.id)), findsOneWidget);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(SalonManagementProfileScreen)),
      );
      (container.read(authProvider.notifier) as _Auth).rebindAdminTo(
        'salon-other',
      );
      await tester.pumpAndSettle();

      expect(find.byType(PortfolioTile), findsNWidgets(2));
      expect(find.byKey(_addTile), findsNothing);
      expect(find.byKey(_deleteBadge(_byOwner.id)), findsNothing);
      expect(find.byKey(_deleteBadge(_byAdmin.id)), findsNothing);
      expect(find.text(_l10n.masterPortfolioLabel), findsOneWidget);
    });

    testWidgets('at the cap (30 stored) the add tile STAYS; a tap opens no '
        'sheet and no picker and shows the limit ERROR (MED-39)', (
      tester,
    ) async {
      _stored = <PortfolioPhoto>[
        for (int i = 0; i < kPortfolioMaxPhotos; i++)
          PortfolioPhoto(id: 'p$i', url: 'https://media.test/$i.jpg'),
      ];
      await pump(tester, UserRole.salonOwner);
      expect(find.byKey(_addTile), findsOneWidget);
      expect(
        find.text(_l10n.portfolioLabelWithCount(30, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
      await tester.tap(find.byKey(_addTile));
      await tester.pump();
      await pumpVelvetSnackIn(tester);
      expect(find.byKey(const Key('image-source-gallery')), findsNothing);
      expect(gw.lastMultiLimit, isNull);
      expect(gw.pickSources, isEmpty);
      expect(uploads.uploaded, isEmpty);
      expectVelvetSnack(
        _l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });
  });

  group('D5 delete', () {
    testWidgets('admin deletes the OWNER\'s photo: confirm → request for '
        'THIS salon → gone + «Фото видалено»', (tester) async {
      await pump(tester, UserRole.salonAdmin);
      await tester.tap(find.byKey(_deleteBadge(_byOwner.id)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('portfolio-delete-dialog')), findsOneWidget);
      expect(find.text(_l10n.portfolioDeleteDialogTitle), findsOneWidget);

      await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
      await tester.pumpAndSettle();
      expect(uploads.deletes, <(PortfolioOwner, String)>[
        (_owner, _byOwner.id),
      ]);
      expect(find.byKey(_photo(_byOwner.id)), findsNothing);
      expect(find.byKey(_photo(_byAdmin.id)), findsOneWidget);
      expectVelvetSnack(
        _l10n.portfolioPhotoDeleted,
        variant: VelvetSnackVariant.success,
      );
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('perf (cycle 2) — after a delete, pushing / popping a sheet '
        'and a dialog above the rail does NOT rebuild it (no route-status '
        'dependency registered by the result sink)', (tester) async {
      await pump(tester, UserRole.salonOwner);
      // The rail state builds a fresh PortfolioRail on every build: the SAME
      // instance before and after means the rail state never rebuilt.
      Widget rail() => tester.widget(find.byType(PortfolioRail));

      // A completed delete runs the result sink (snack + any re-read).
      await _confirmDelete(tester, _byAdmin.id);
      await pumpPastVelvetSnack(tester);

      final Widget before = rail();
      await _openAndCloseSourceSheet(tester);
      expect(rail(), same(before), reason: 'sheet push / pop rebuilt the rail');
      await _openAndDismissDeleteDialog(tester, _byOwner.id);
      expect(
        rail(),
        same(before),
        reason: 'dialog push / pop rebuilt the rail',
      );
    });

    testWidgets('owner deletes the ADMIN\'s photo (no uploader gating)', (
      tester,
    ) async {
      await pump(tester, UserRole.salonOwner);
      await tester.tap(find.byKey(_deleteBadge(_byAdmin.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
      await tester.pumpAndSettle();
      expect(uploads.deletes.single, (_owner, _byAdmin.id));
      expect(find.byKey(_photo(_byAdmin.id)), findsNothing);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('backing out of the dialog deletes nothing', (tester) async {
      await pump(tester, UserRole.salonOwner);
      await tester.tap(find.byKey(_deleteBadge(_byOwner.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-delete-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('portfolio-delete-dialog')), findsNothing);
      expect(uploads.deletes, isEmpty);
      expect(find.byKey(_photo(_byOwner.id)), findsOneWidget);
    });

    testWidgets('optimistic: the photo hides while the delete is in flight; '
        'a failure brings it back with «Не вдалося видалити фото»', (
      tester,
    ) async {
      final Completer<void> hold = Completer<void>();
      uploads
        ..holdDelete = hold
        ..deleteFailure = const UploadNetworkFailure();
      await pump(tester, UserRole.salonOwner);
      await tester.tap(find.byKey(_deleteBadge(_byOwner.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
      await tester.pumpAndSettle();
      expect(uploads.deletes, hasLength(1));
      expect(find.byKey(_photo(_byOwner.id)), findsNothing, reason: 'hidden');

      hold.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(_photo(_byOwner.id)), findsOneWidget);
      expectVelvetSnack(
        _l10n.portfolioDeleteFailed,
        variant: VelvetSnackVariant.error,
      );
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('Q1 (delete) — a delete that FAILS while the rail is '
        'unmounted (tab switch) still shows «Не вдалося видалити фото», and '
        'the photo is back on return', (tester) async {
      final Completer<void> hold = Completer<void>();
      uploads
        ..holdDelete = hold
        ..deleteFailure = const UploadNetworkFailure();
      await pump(tester, UserRole.salonOwner);
      await tester.tap(find.byKey(_deleteBadge(_byOwner.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
      await tester.pumpAndSettle();
      expect(uploads.deletes, hasLength(1));

      await tester.tap(find.byKey(const Key('salon-tab-1')));
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioRail), findsNothing);
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioRail), findsNothing, reason: 'still away');
      expectVelvetSnack(
        _l10n.portfolioDeleteFailed,
        variant: VelvetSnackVariant.error,
      );

      await tester.tap(find.byKey(const Key('salon-tab-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(_photo(_byOwner.id)), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });

    testWidgets('D7 — a 403 (role changed mid-session): forbidden snack and '
        'the portfolio is re-read from the server', (tester) async {
      uploads.deleteFailure = const UploadForbiddenFailure();
      await pump(tester, UserRole.salonAdmin);
      final int buildsBefore = _portfolioBuilds;
      await tester.tap(find.byKey(_deleteBadge(_byOwner.id)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('portfolio-delete-confirm')));
      await tester.pumpAndSettle();
      expectVelvetSnack(
        _l10n.uploadErrorForbidden,
        variant: VelvetSnackVariant.error,
      );
      expect(_portfolioBuilds, greaterThan(buildsBefore));
      expect(find.byKey(_photo(_byOwner.id)), findsOneWidget);
      await pumpPastVelvetSnack(tester);
    });
  });

  group('D4 add', () {
    Future<void> startUpload(WidgetTester tester) async {
      await tester.tap(find.byKey(_addTile));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('image-source-gallery')), findsOneWidget);
      expect(find.byKey(const Key('image-source-remove')), findsNothing);
      await tester.tap(find.byKey(const Key('image-source-gallery')));
      await _pumpUntil(tester, () => uploads.uploaded.isNotEmpty);
      await tester.pump();
      await _settlePendingPreviews(tester);
    }

    testWidgets('admin: add tile → sheet → upload to THIS salon → progress '
        'tile (add tile inert) → the photo lands FIRST + «Фото додано»', (
      tester,
    ) async {
      await pump(tester, UserRole.salonAdmin);
      await startUpload(tester);
      expect(uploads.uploaded.single, _owner);
      expect(find.byType(UploadProgressOverlay), findsOneWidget);
      expect(
        find.text(_l10n.portfolioLabelWithCount(3, kPortfolioMaxPhotos)),
        findsOneWidget,
      );

      uploads.result.complete(_fresh);
      await _awaitPillResult(
        tester,
        _l10n.portfolioPhotoAdded,
        VelvetSnackVariant.success,
      );
      expect(find.byType(UploadProgressOverlay), findsNothing);
      expect(find.byKey(_photo(_fresh.id)), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(_photo(_fresh.id))).dx,
        lessThan(tester.getTopLeft(find.byKey(_photo(_byOwner.id))).dx),
      );
      await _drainPill(tester);
    });

    testWidgets('server 409 limit → the limit ERROR on the pill (MED-39)', (
      tester,
    ) async {
      await pump(tester, UserRole.salonOwner);
      await startUpload(tester);
      uploads.result.completeError(const PortfolioLimitReachedFailure());
      await _awaitPillResult(
        tester,
        _l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
        VelvetSnackVariant.error,
      );
      await _drainPill(tester);
    });

    Future<void> landNext(
      WidgetTester tester,
      int index, {
      Object? error,
    }) async {
      await _pumpUntil(tester, () => uploads.uploaded.length > index);
      if (error != null) {
        uploads.result.completeError(error);
      } else {
        uploads.result.complete(
          PortfolioPhoto(
            id: 'new$index',
            url: 'https://media.test/new$index.jpg',
          ),
        );
      }
      await tester.pump();
    }

    testWidgets('gallery pick of 3: 3 pending tiles, then ONE «Додано фото: '
        '3» pill', (tester) async {
      gw.multiPickCount = 3;
      await pump(tester, UserRole.salonOwner);
      await startUpload(tester);
      expect(_anyPendingTile.evaluate(), hasLength(3));
      expect(gw.lastMultiLimit, kPortfolioMaxPhotos - 2);
      await landNext(tester, 0);
      await landNext(tester, 1);
      await landNext(tester, 2);
      await _awaitPillResult(
        tester,
        _l10n.portfolioPhotosAdded(3),
        VelvetSnackVariant.success,
      );
      expect(find.byType(PhotoUploadPill), findsOneWidget);
      await _drainPill(tester);
    });

    testWidgets('partial failure → ONE error snack «n з m»', (tester) async {
      gw.multiPickCount = 3;
      await pump(tester, UserRole.salonOwner);
      await startUpload(tester);
      await landNext(tester, 0);
      await landNext(tester, 1, error: const UploadNetworkFailure());
      await landNext(tester, 2);
      await _awaitPillResult(
        tester,
        _l10n.portfolioPhotosAddFailed(1, 3),
        VelvetSnackVariant.error,
      );
      await _drainPill(tester);
    });

    testWidgets('truncation (picked more than free slots) keeps the limit '
        'WARNING (MED-34)', (tester) async {
      _stored = <PortfolioPhoto>[
        for (int i = 0; i < kPortfolioMaxPhotos - 1; i++)
          PortfolioPhoto(id: 'p$i', url: 'https://media.test/$i.jpg'),
      ];
      gw.multiPickCount = 3;
      await pump(tester, UserRole.salonOwner);
      await startUpload(tester);
      expect(gw.lastMultiLimit, 1);
      await landNext(tester, 0);
      await _awaitPillResult(
        tester,
        _l10n.uploadErrorPortfolioLimit(kPortfolioMaxPhotos),
        VelvetSnackVariant.warning,
      );
      await _drainPill(tester);
    });

    testWidgets('CONTROLLER LIFETIME — an in-flight upload survives frames '
        'and a tab switch away and back; it is never cancelled and lands', (
      tester,
    ) async {
      await pump(tester, UserRole.salonOwner);
      await startUpload(tester);
      uploads.progress.add(0.5);
      for (int i = 0; i < 10; i++) {
        // fixed-wait-ok: frames DURING the upload are the point of the test.
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(uploads.cancelCalls, 0);

      // «Команда» unmounts the «Про салон» rail (the only rail watcher).
      await tester.tap(find.byKey(const Key('salon-tab-1')));
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioRail), findsNothing);
      for (int i = 0; i < 10; i++) {
        // fixed-wait-ok: frames while the rail is unmounted.
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(uploads.cancelCalls, 0, reason: 'the screen keeps it alive');

      await tester.tap(find.byKey(const Key('salon-tab-0')));
      await tester.pumpAndSettle();
      expect(find.byType(UploadProgressOverlay), findsOneWidget);
      uploads.result.complete(_fresh);
      await _pumpUntil(
        tester,
        () => find.byKey(_photo(_fresh.id)).evaluate().isNotEmpty,
      );
      expect(uploads.cancelCalls, 0);
      await _drainPill(tester);
    });

    testWidgets('Q1 — an upload that lands while the rail is UNMOUNTED (tab '
        'switch) still shows «Фото додано» on the pill', (tester) async {
      await pump(tester, UserRole.salonOwner);
      await startUpload(tester);
      await tester.tap(find.byKey(const Key('salon-tab-1')));
      await tester.pumpAndSettle();
      expect(find.byType(PortfolioRail), findsNothing);

      uploads.result.complete(_fresh);
      await _awaitPillResult(
        tester,
        _l10n.portfolioPhotoAdded,
        VelvetSnackVariant.success,
      );
      expect(find.byType(PortfolioRail), findsNothing, reason: 'still away');
      await _drainPill(tester);
    });

    testWidgets('Q4 / S3 — a 403 on add (role changed mid-session): the '
        'forbidden snack, the portfolio is re-read, and the failed tile is '
        'DISCARDED (its retry could only 403 again)', (tester) async {
      await pump(tester, UserRole.salonAdmin);
      final int buildsBefore = _portfolioBuilds;
      await startUpload(tester);
      expect(find.byType(UploadProgressOverlay), findsOneWidget);

      uploads.result.completeError(const UploadForbiddenFailure());
      await _awaitPillResult(
        tester,
        _l10n.uploadErrorForbidden,
        VelvetSnackVariant.error,
      );
      expect(_portfolioBuilds, greaterThan(buildsBefore));
      expect(find.byType(UploadProgressOverlay), findsNothing);
      expect(find.byType(UploadFailedOverlay), findsNothing);
      expect(
        _anyPendingTile,
        findsNothing,
        reason: 'the failed tile is discarded',
      );
      expect(
        find.text(_l10n.portfolioLabelWithCount(2, kPortfolioMaxPhotos)),
        findsOneWidget,
      );
      await _drainPill(tester);
    });
  });

  // Phase 407 (9.12) — the editor rail opens the full-screen viewer on a
  // photo BODY tap; the remove badge stays the only delete affordance.
  group('viewer (phase 407)', () {
    final Finder viewer = find.byType(PortfolioPhotoViewer);

    /// The «n / N» text INSIDE the viewer's indicator pill.
    Finder viewerCounter(int n, int total) => find.descendant(
      of: find.byKey(PortfolioPhotoViewer.indicatorKey),
      matching: find.text(_l10n.portfolioViewerCounter(n, total)),
    );

    Future<void> tapBody(WidgetTester tester, String id) async {
      await tester.ensureVisible(find.byKey(_photo(id)));
      await tester.pumpAndSettle();
      await tester.tapAt(
        tester.getBottomLeft(find.byKey(_photo(id))) + const Offset(12, -12),
      );
      await tester.pumpAndSettle();
    }

    for (final UserRole role in <UserRole>[
      UserRole.salonOwner,
      UserRole.salonAdmin,
    ]) {
      testWidgets('${role.name}: a photo body tap opens the viewer on it; '
          'the badge opens the delete dialog, never the viewer', (
        tester,
      ) async {
        await pump(tester, role);

        await tester.tap(find.byKey(_deleteBadge(_byAdmin.id)));
        await tester.pumpAndSettle();
        expect(viewer, findsNothing);
        expect(find.text(_l10n.portfolioDeleteDialogTitle), findsOneWidget);
        await tester.tap(find.byKey(const Key('portfolio-delete-dismiss')));
        await tester.pumpAndSettle();

        await tapBody(tester, _byAdmin.id);
        expect(viewer, findsOneWidget);
        // Q1 — the SHOWN page renders the tapped photo (not a field assert).
        final Finder page = find.byKey(
          PortfolioPhotoViewer.pageKey(_byAdmin.id),
        );
        expect(page.hitTestable(), findsOneWidget);
        expect(renderedImageUrls(tester, within: page), <String>[_byAdmin.url]);
        expect(viewerCounter(2, 2), findsOneWidget);
        await tester.tap(find.byKey(PortfolioPhotoViewer.closeKey));
        await tester.pumpAndSettle();
        expect(viewer, findsNothing);
        expect(uploads.deletes, isEmpty, reason: 'viewing never writes');
      });
    }

    testWidgets('read-only rail (owner while mySalons settles) opens the '
        'viewer too', (tester) async {
      await pump(tester, UserRole.salonOwner, mySalons: _MySalonsPending.new);
      expect(find.byKey(_addTile), findsNothing);
      await tapBody(tester, _byOwner.id);
      expect(viewer, findsOneWidget);
      final Finder page = find.byKey(PortfolioPhotoViewer.pageKey(_byOwner.id));
      expect(page.hitTestable(), findsOneWidget);
      expect(renderedImageUrls(tester, within: page), <String>[_byOwner.url]);
      expect(viewerCounter(1, 2), findsOneWidget);
    });

    testWidgets('a pending upload tile does not open the viewer (D4)', (
      tester,
    ) async {
      await pump(tester, UserRole.salonOwner);
      await tester.tap(find.byKey(_addTile));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('image-source-gallery')));
      await _pumpUntil(tester, () => _anyPendingTile.evaluate().isNotEmpty);
      await _settlePendingPreviews(tester);
      // Q3 — a real tap at the tile's centre (no `warnIfMissed: false`,
      // which would let a tap that missed the tile pass silently).
      final Finder pending = _anyPendingTile.first;
      expect(pending.hitTestable(), findsOneWidget);
      await tester.tapAt(tester.getCenter(pending));
      await tester.pump();
      expect(viewer, findsNothing);

      // Land the upload so no pill / controller work outlives the test.
      uploads.result.complete(_fresh);
      await _awaitPillResult(
        tester,
        _l10n.portfolioPhotoAdded,
        VelvetSnackVariant.success,
      );
      await _drainPill(tester);
    });
  });
}
