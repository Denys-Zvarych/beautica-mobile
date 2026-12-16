// Phase 403 (9.8, D7) — PortfolioEditController: add (pick → upload →
// the returned photo PREPENDED to the cached stored list), failure → retry /
// discard, one upload at a time, cancel on dispose, delete (→ id dropped from
// the cached list; a 404 also drops it, then re-syncs), 5 % progress step, cap pre-check (stored +
// pending), account-switch drain and the owner-scoped lost-pick recovery.
// Stored-list assertions are on CONTENTS, never on how many reads happened. Real MediaPickService over the scripted
// gateway; a scripted MediaUploadRepository.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/pick/media_kind.dart';
import 'package:beautica_mobile/core/media/pick/media_pick_service.dart';
import 'package:beautica_mobile/core/media/pick/pending_pick_store.dart';
import 'package:beautica_mobile/core/media/portfolio/photo_upload_progress.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_edit_controller.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_notifier.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/media_upload_repository.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/media/upload/upload_task.dart';
import 'package:beautica_mobile/core/storage/secure_storage_provider.dart';
import 'package:beautica_mobile/features/auth/data/auth_repository_provider.dart';
import 'package:beautica_mobile/features/auth/domain/auth_session.dart';
import 'package:beautica_mobile/features/auth/domain/user.dart';
import 'package:beautica_mobile/features/auth/domain/user_role.dart';
import 'package:beautica_mobile/features/auth/presentation/auth_notifier.dart';
import 'package:beautica_mobile/features/salon/application/salon_portfolio_notifier.dart';
import 'package:beautica_mobile/features/salon/data/salon_repository.dart';
import 'package:beautica_mobile/features/salon/domain/salon.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/fakes/fake_auth_repository.dart';
import '../../../helpers/fakes/fake_salon_repository.dart';
import '../../../helpers/fakes/fake_secure_storage.dart';
import '../../../helpers/scratch_dir.dart';
import '../../../helpers/until.dart';
import '../pick/scripted_pick_gateway.dart';

const PortfolioOwner _salonA = PortfolioOwner.salon('salon-a');
const PortfolioOwner _salonB = PortfolioOwner.salon('salon-b');
const PortfolioOwner _master = PortfolioOwner.masterSelf('master-1');

const PortfolioPhoto _stored = PortfolioPhoto(
  id: 'stored',
  url: 'https://m.test/stored.jpg',
);

const PortfolioPhoto _older = PortfolioPhoto(
  id: 'older',
  url: 'https://m.test/older.jpg',
);

/// What the server returns for a NEW upload — distinct from every stored row,
/// so a prepend is observable.
const PortfolioPhoto _fresh = PortfolioPhoto(
  id: 'fresh',
  url: 'https://m.test/fresh.jpg',
);

/// A gateway whose `compress` can be held open (phase 666): the native JPEG
/// re-encode is the multi-second gap between the pick and the first tile.
class _GatedGateway extends ScriptedPickGateway {
  _GatedGateway({required super.scratch, required super.outside});

  /// When set, every `compress` waits for it.
  Completer<void>? holdCompress;

  @override
  Future<String?> compress(
    String sourcePath,
    String targetPath, {
    required int maxWidth,
    required int maxHeight,
    required int quality,
    required bool keepExif,
  }) async {
    final Completer<void>? hold = holdCompress;
    final Future<String?> r = super.compress(
      sourcePath,
      targetPath,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      quality: quality,
      keepExif: keepExif,
    );
    if (hold != null) await hold.future;
    return r;
  }
}

/// Scripted portfolio transport. Each upload gets its own result completer
/// and progress controller.
class _Uploads implements MediaUploadRepository {
  final List<(PortfolioOwner, File)> uploaded = <(PortfolioOwner, File)>[];
  final List<Completer<PortfolioPhoto>> results = <Completer<PortfolioPhoto>>[];
  final List<StreamController<double>> progress = <StreamController<double>>[];
  final List<(PortfolioOwner, String)> deletes = <(PortfolioOwner, String)>[];
  int cancelCalls = 0;
  UploadFailure? deleteFailure;

  /// Phase 619: when set, every upload settles AT ONCE — with the returned
  /// failure, or (null) a new photo. Gets the file and the 0-based call index.
  UploadFailure? Function(File file, int call)? script;

  /// When set, the NEXT delete parks on it (taken once, then cleared).
  Completer<void>? holdDelete;
  List<PortfolioPhoto> masterPhotos = const <PortfolioPhoto>[_stored];

  @override
  UploadTask<PortfolioPhoto> uploadPortfolioPhoto(
    PortfolioOwner owner,
    File file,
  ) {
    uploaded.add((owner, file));
    final Completer<PortfolioPhoto> c = Completer<PortfolioPhoto>();
    final StreamController<double> p = StreamController<double>.broadcast();
    results.add(c);
    progress.add(p);
    final UploadFailure? Function(File, int)? scripted = script;
    if (scripted != null) {
      final UploadFailure? f = scripted(file, uploaded.length - 1);
      if (f != null) {
        c.completeError(f);
      } else {
        c.complete(
          PortfolioPhoto(
            id: 'n${uploaded.length}',
            url: 'https://m.test/n${uploaded.length}',
          ),
        );
      }
    }
    return UploadTask<PortfolioPhoto>(
      progress: p.stream,
      result: c.future.whenComplete(p.close),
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
    holdDelete = null;
    if (hold != null) await hold.future;
    final UploadFailure? f = deleteFailure;
    if (f != null) throw f;
  }

  @override
  Future<List<PortfolioPhoto>> getMasterPortfolio(String masterId) async =>
      masterPhotos;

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

class _Salons extends FakeSalonRepository {
  _Salons()
    : super(
        salon: const Salon(id: 'salon-a', name: 'Салон'),
      );

  List<PortfolioPhoto> photos = const <PortfolioPhoto>[_stored, _older];

  /// When set, the NEXT read parks on it (taken once, then cleared) — an
  /// in-flight read that a write can land behind.
  Completer<List<PortfolioPhoto>>? heldRead;

  @override
  Future<List<PortfolioPhoto>> getSalonPortfolio(String salonId) async {
    final Completer<List<PortfolioPhoto>>? held = heldRead;
    heldRead = null;
    if (held != null) return held.future;
    return photos;
  }
}

class _Auth extends AuthNotifier {
  @override
  Future<AuthSession> build() async => session('user-1');

  void switchTo(String id) => state = AsyncData<AuthSession>(session(id));

  void signOut() =>
      state = const AsyncData<AuthSession>(AuthSession.unauthenticated());

  static AuthSession session(String id) => AuthSession.authenticated(
    user: User(id: id, email: '$id@beautica.ua', role: UserRole.salonOwner),
    accessToken: 't',
  );
}

void main() {
  late Directory scratch;
  late Directory outside;
  late _GatedGateway gw;
  late _Uploads uploads;
  late _Salons salons;
  late FakeSecureStorage storage;
  late ProviderContainer container;
  late List<Duration> sleeps;
  Completer<void>? holdSleep;
  late List<Future<void>> cancelSignals;

  setUp(() async {
    sleeps = <Duration>[];
    cancelSignals = <Future<void>>[];
    holdSleep = null;
    scratch = Directory.systemTemp.createTempSync('portfolio_ctrl_scratch');
    outside = Directory.systemTemp.createTempSync('portfolio_ctrl_out');
    gw = _GatedGateway(scratch: scratch, outside: outside);
    uploads = _Uploads();
    salons = _Salons();
    storage = FakeSecureStorage();
    container = ProviderContainer(
      overrides: [
        mediaPickServiceProvider.overrideWithValue(
          MediaPickService(gw, tempDir: () async => scratch),
        ),
        mediaUploadRepositoryProvider.overrideWithValue(uploads),
        rateLimitSleepProvider.overrideWithValue((Duration d, Future<void> c) {
          sleeps.add(d);
          cancelSignals.add(c);
          return holdSleep?.future ?? Future<void>.value();
        }),
        salonRepositoryProvider.overrideWithValue(salons),
        secureStorageProvider.overrideWithValue(storage),
        authProvider.overrideWith(_Auth.new),
        authRepositoryProvider.overrideWith((_) => FakeAuthRepository()),
      ],
    );
    addTearDown(() {
      // Dispose fires un-awaited deletes of every kept pick inside
      // `scratch`; racing them with a plain recursive delete flakes on CI.
      container.dispose();
      deleteScratchDir(scratch);
      deleteScratchDir(outside);
    });
    await container.read(authProvider.future);
  });

  PortfolioEditController ctrl(PortfolioOwner o) {
    container.listen(portfolioEditControllerProvider(o), (_, _) {});
    return container.read(portfolioEditControllerProvider(o).notifier);
  }

  List<PendingPortfolioUpload> pending(PortfolioOwner o) =>
      container.read(portfolioEditControllerProvider(o));

  Future<void> loadStored(PortfolioOwner o) async {
    container.listen(portfolioProvider(o), (_, _) {});
    await container.read(portfolioProvider(o).future);
  }

  /// The stored list the app reads now, as ids.
  Future<List<String>> storedIds(PortfolioOwner o) async => <String>[
    for (final PortfolioPhoto p in await container.read(
      portfolioProvider(o).future,
    ))
      p.id,
  ];

  /// Makes [o]'s portfolio fail its first (pending) upload, leaving one
  /// failed entry behind.
  Future<void> leaveOneFailed(PortfolioOwner o) async {
    final Future<AvatarChangeResult> f = ctrl(o).add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.last.completeError(const UploadNetworkFailure());
    await f;
    expect(pending(o).single.isUploading, isFalse);
  }

  test('add: compresses (no crop) to 1600, uploads to THIS owner, shows '
      'progress; success drops the entry, deletes the file and puts the '
      'returned photo FIRST in the stored portfolio', () async {
    await loadStored(_salonA);
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);

    expect(
      gw.cropSpecs,
      isEmpty,
      reason: 'phase 613: portfolio is not cropped',
    );
    expect(gw.compressDims.single, (1600, 1600));
    expect(uploads.uploaded.single.$1, _salonA);
    final File file = uploads.uploaded.single.$2;
    expect(pending(_salonA).single.isUploading, isTrue);

    uploads.progress.single.add(0.5);
    await until(() => pending(_salonA).single.progress == 0.5);

    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
    expect(pending(_salonA), isEmpty);
    expect(file.existsSync(), isFalse, reason: 'scratch file released');
    expect(await storedIds(_salonA), <String>['fresh', 'stored', 'older']);
  });

  test('P1: the returned photo is prepended to the CACHED list — the server '
      'list is not re-read (it still lacks the new photo here)', () async {
    await loadStored(_salonA);
    final Future<AvatarChangeResult> f = ctrl(
      _salonA,
    ).add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
    expect(
      container.read(portfolioProvider(_salonA)).value,
      const <PortfolioPhoto>[_fresh, _stored, _older],
    );
    expect(await storedIds(_salonA), <String>['fresh', 'stored', 'older']);
  });

  // Not a fallback probe: with no provider alive there is nothing to patch
  // OR invalidate — the next read is simply the first one. The fallback
  // itself is pinned by the "still LOADING" test below.
  test('P1: with NOTHING cached, the next read after an upload is the '
      'server list', () async {
    final Future<AvatarChangeResult> f = ctrl(
      _salonA,
    ).add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    salons.photos = const <PortfolioPhoto>[_fresh, _stored];
    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
    expect(await storedIds(_salonA), <String>['fresh', 'stored']);
  });

  test('P1 fallback: an upload that lands while the stored read is still '
      'LOADING invalidates it — the stale in-flight read never wins', () async {
    final Completer<List<PortfolioPhoto>> stale =
        Completer<List<PortfolioPhoto>>();
    salons.heldRead = stale;
    container.listen(portfolioProvider(_salonA), (_, _) {});
    expect(container.read(portfolioProvider(_salonA)).isLoading, isTrue);

    final Future<AvatarChangeResult> f = ctrl(
      _salonA,
    ).add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    salons.photos = const <PortfolioPhoto>[_fresh, _stored, _older];
    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
    // The pre-upload read now resolves WITHOUT the new photo.
    stale.complete(const <PortfolioPhoto>[_stored, _older]);

    expect(await storedIds(_salonA), <String>['fresh', 'stored', 'older']);
  });

  test('P1: the salon delegate (salonPortfolioProvider) sees the same '
      'patched list after an upload and a delete', () async {
    container.listen(salonPortfolioProvider('salon-a'), (_, _) {});
    expect(
      await container.read(salonPortfolioProvider('salon-a').future),
      const <PortfolioPhoto>[_stored, _older],
    );
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
    expect(
      await container.read(salonPortfolioProvider('salon-a').future),
      const <PortfolioPhoto>[_fresh, _stored, _older],
    );

    expect(await c.delete('stored'), isA<AvatarChangeSucceeded>());
    expect(
      await container.read(salonPortfolioProvider('salon-a').future),
      const <PortfolioPhoto>[_fresh, _older],
    );
  });

  test('P4: the pending list moves in 5 % steps, and the final 100 % is '
      'always emitted', () async {
    final PortfolioEditController c = ctrl(_salonA);
    final List<double> seen = <double>[];
    container.listen<List<PendingPortfolioUpload>>(
      portfolioEditControllerProvider(_salonA),
      (_, List<PendingPortfolioUpload> next) {
        if (next.isNotEmpty) seen.add(next.single.progress);
      },
    );
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    final StreamController<double> p = uploads.progress.single;
    for (final double v in <double>[0.01, 0.02, 0.04, 0.05, 0.07, 0.09]) {
      p.add(v);
    }
    p.add(0.12);
    p.add(0.98);
    p.add(1.0);
    await until(() => seen.isNotEmpty && seen.last == 1.0);
    expect(seen, <double>[0.0, 0.05, 0.12, 0.98, 1.0]);
    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
  });

  test('P4: a final 100 % within 5 % of the last step is still '
      'emitted', () async {
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.progress.single.add(0.97);
    await until(() => pending(_salonA).single.progress == 0.97);
    uploads.progress.single.add(1.0);
    await until(() => pending(_salonA).single.progress == 1.0);
    uploads.results.single.complete(_fresh);
    await f;
  });

  test('failure keeps the entry + file; retry re-sends the SAME file and '
      'succeeds', () async {
    final PortfolioEditController c = ctrl(_master);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.camera);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.completeError(const UploadNetworkFailure());

    final AvatarChangeResult r = await f;
    expect(r, isA<AvatarChangeFailed>());
    expect((r as AvatarChangeFailed).failure, isA<UploadNetworkFailure>());
    final PendingPortfolioUpload failed = pending(_master).single;
    expect(failed.failure, isA<UploadNetworkFailure>());
    expect(failed.file.existsSync(), isTrue, reason: 'kept for retry');
    expect(c.canAdd, isTrue, reason: 'a failed entry is not in flight');

    final Future<AvatarChangeResult> again = c.retry(failed.id);
    await until(() => uploads.uploaded.length == 2);
    expect(uploads.uploaded[1].$2.path, failed.file.path);
    expect(gw.pickSources, hasLength(1), reason: 'no second picker');
    uploads.results[1].complete(_fresh);
    expect(await again, isA<AvatarChangeSucceeded>());
    expect(pending(_master), isEmpty);
    expect(failed.file.existsSync(), isFalse);
  });

  test('a server 409 limit (MED-E05) surfaces on the result and keeps NO '
      'failed tile: entry and file dropped, nothing to retry', () async {
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.completeError(const PortfolioLimitReachedFailure());
    final AvatarChangeResult r = await f;
    expect(
      (r as AvatarChangeFailed).failure,
      isA<PortfolioLimitReachedFailure>(),
    );
    expect(pending(_salonA), isEmpty);
    expect(uploads.uploaded, hasLength(1), reason: 'no retry request');
  });

  test(
    'S3 — a 403 on add keeps NO failed entry (its retry could only 403 '
    'again) and deletes the file; the result still carries the 403',
    () async {
      final PortfolioEditController c = ctrl(_salonA);
      final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
      await until(() => uploads.uploaded.isNotEmpty);
      final File sent = uploads.uploaded.single.$2;
      uploads.results.single.completeError(const UploadForbiddenFailure());
      final AvatarChangeResult r = await f;
      expect((r as AvatarChangeFailed).failure, isA<UploadForbiddenFailure>());
      expect(pending(_salonA), isEmpty);
      expect(sent.existsSync(), isFalse);
      expect(c.canAdd, isTrue);
    },
  );

  test('discard drops a failed entry and deletes its file', () async {
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.completeError(const UploadBusyFailure());
    await f;
    final PendingPortfolioUpload failed = pending(_salonA).single;

    await c.discard(failed.id);
    expect(pending(_salonA), isEmpty);
    expect(failed.file.existsSync(), isFalse);
    expect(uploads.uploaded, hasLength(1), reason: 'nothing re-sent');
  });

  test('ONE upload at a time: add / retry are refused while one is in '
      'flight', () async {
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> first = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    expect(c.canAdd, isFalse);

    expect(await c.add(MediaPickSource.gallery), isA<AvatarChangeCancelled>());
    expect(gw.pickSources, hasLength(1), reason: 'no second picker');
    expect(uploads.uploaded, hasLength(1));

    uploads.results.single.complete(_fresh);
    await first;
    expect(c.canAdd, isTrue);
  });

  test('add is also refused while a pick is still open', () async {
    final PortfolioEditController c = ctrl(_salonA);
    gw.holdPick = Completer<void>();
    final Future<AvatarChangeResult> first = c.add(MediaPickSource.gallery);
    await until(() => gw.pickedPath != null);
    expect(c.canAdd, isFalse);
    expect(await c.add(MediaPickSource.gallery), isA<AvatarChangeCancelled>());
    gw.holdPick!.complete();
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.complete(_fresh);
    await first;
    expect(uploads.uploaded, hasLength(1));
  });

  test('sign-out mid-upload cancels the task and deletes the file (phase 617: '
      'closing the screen listener no longer does)', () async {
    container.listen(portfolioEditControllerProvider(_salonA), (_, _) {});
    final Future<AvatarChangeResult> f = container
        .read(portfolioEditControllerProvider(_salonA).notifier)
        .add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    final File file = uploads.uploaded.single.$2;

    (container.read(authProvider.notifier) as _Auth).signOut();
    await until(() => uploads.cancelCalls == 1);
    expect(await f, isA<AvatarChangeCancelled>());
    expect(file.existsSync(), isFalse);
  });

  test('an account switch drops a kept failed file — never retried under '
      'another user', () async {
    final PortfolioEditController c = ctrl(_salonA);
    final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.completeError(const UploadNetworkFailure());
    await f;
    final PendingPortfolioUpload failed = pending(_salonA).single;

    (container.read(authProvider.notifier) as _Auth).switchTo('user-2');
    await until(() => pending(_salonA).isEmpty);
    // P3: the dispose-time delete is async (fire-and-forget), not sync I/O.
    await until(() => !failed.file.existsSync());
    expect(await c.retry(failed.id), isA<AvatarChangeCancelled>());
    expect(uploads.uploaded, hasLength(1));
  });

  test('at the 30-photo cap (cached), add fails fast with the limit '
      'failure — no picker, no request', () async {
    uploads.masterPhotos = List<PortfolioPhoto>.generate(
      kPortfolioMaxPhotos,
      (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
    );
    await loadStored(_master);
    final AvatarChangeResult r = await ctrl(
      _master,
    ).add(MediaPickSource.gallery);
    expect(
      (r as AvatarChangeFailed).failure,
      isA<PortfolioLimitReachedFailure>(),
    );
    expect(gw.pickSources, isEmpty);
    expect(uploads.uploaded, isEmpty);
  });

  test('below the cap (29), add proceeds', () async {
    uploads.masterPhotos = List<PortfolioPhoto>.generate(
      kPortfolioMaxPhotos - 1,
      (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
    );
    await loadStored(_master);
    final Future<AvatarChangeResult> f = ctrl(
      _master,
    ).add(MediaPickSource.gallery);
    await until(() => uploads.uploaded.isNotEmpty);
    uploads.results.single.complete(_fresh);
    expect(await f, isA<AvatarChangeSucceeded>());
  });

  group('P5: the cap counts pending entries too', () {
    test('29 stored + 1 failed upload kept → add refused, no picker', () async {
      uploads.masterPhotos = List<PortfolioPhoto>.generate(
        kPortfolioMaxPhotos - 1,
        (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
      );
      await loadStored(_master);
      await leaveOneFailed(_master);
      final int picks = gw.pickSources.length;

      final AvatarChangeResult r = await ctrl(
        _master,
      ).add(MediaPickSource.gallery);

      expect(
        (r as AvatarChangeFailed).failure,
        isA<PortfolioLimitReachedFailure>(),
      );
      expect(gw.pickSources, hasLength(picks), reason: 'no second picker');
      expect(uploads.uploaded, hasLength(1), reason: 'nothing new sent');
    });

    test('...and discarding that failed entry frees the slot', () async {
      uploads.masterPhotos = List<PortfolioPhoto>.generate(
        kPortfolioMaxPhotos - 1,
        (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
      );
      await loadStored(_master);
      await leaveOneFailed(_master);
      final PortfolioEditController c = ctrl(_master);
      await c.discard(pending(_master).single.id);

      final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
      await until(() => uploads.uploaded.length == 2);
      uploads.results.last.complete(_fresh);
      expect(await f, isA<AvatarChangeSucceeded>());
    });

    test('with nothing cached, 30 pending entries alone hit the cap', () async {
      final PortfolioEditController c = ctrl(_salonA);
      for (var i = 0; i < kPortfolioMaxPhotos; i++) {
        final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
        await until(() => uploads.uploaded.length == i + 1);
        uploads.results.last.completeError(const UploadNetworkFailure());
        await f;
      }
      expect(pending(_salonA), hasLength(kPortfolioMaxPhotos));
      final AvatarChangeResult r = await c.add(MediaPickSource.gallery);
      expect(
        (r as AvatarChangeFailed).failure,
        isA<PortfolioLimitReachedFailure>(),
      );
      expect(uploads.uploaded, hasLength(kPortfolioMaxPhotos));
    });
  });

  group('delete', () {
    test('success → DELETE for THIS owner, and the id is gone from the '
        'stored list', () async {
      await loadStored(_salonA);
      final AvatarChangeResult r = await ctrl(_salonA).delete('stored');
      expect(r, isA<AvatarChangeSucceeded>());
      expect(uploads.deletes.single, (_salonA, 'stored'));
      expect(await storedIds(_salonA), <String>['older']);
    });

    test('P2: success removes the id LOCALLY — the server list is not '
        're-read (it still has the row here)', () async {
      await loadStored(_salonA);
      expect(
        await ctrl(_salonA).delete('stored'),
        isA<AvatarChangeSucceeded>(),
      );
      expect(
        container.read(portfolioProvider(_salonA)).value,
        const <PortfolioPhoto>[_older],
      );
      // The sync read above also passes mid-refetch (stale-while-revalidate
      // keeps the patched value); the settled read is what pins "no refetch".
      expect(await storedIds(_salonA), <String>['older']);
    });

    test('404 → succeeds quietly, removes the id locally at once, THEN '
        're-syncs: the settled list is what the server returns', () async {
      await loadStored(_salonA);
      uploads.deleteFailure = const UploadNotFoundFailure();
      final AvatarChangeResult r = await ctrl(_salonA).delete('stored');
      expect(r, isA<AvatarChangeSucceeded>());
      // Immediate: the local removal is visible while the re-read runs.
      expect(
        container.read(portfolioProvider(_salonA)).value,
        const <PortfolioPhoto>[_older],
      );
      // Settled: the server still has the row (the 404 had another cause),
      // so the re-read brings it back — the list matches the server.
      expect(await storedIds(_salonA), <String>['stored', 'older']);
    });

    test('ONE delete at a time: a second delete while one is in flight is '
        'refused with no request; the guard is released after', () async {
      await loadStored(_salonA);
      final Completer<void> hold = Completer<void>();
      uploads.holdDelete = hold;
      final PortfolioEditController c = ctrl(_salonA);
      final Future<AvatarChangeResult> first = c.delete('stored');
      await until(() => uploads.deletes.isNotEmpty);

      expect(await c.delete('older'), isA<AvatarChangeCancelled>());
      expect(uploads.deletes, <(PortfolioOwner, String)>[(_salonA, 'stored')]);

      hold.complete();
      expect(await first, isA<AvatarChangeSucceeded>());
      expect(await c.delete('older'), isA<AvatarChangeSucceeded>());
      expect(await storedIds(_salonA), isEmpty);
    });

    test('403 → failed, stored list unchanged', () async {
      await loadStored(_salonA);
      uploads.deleteFailure = const UploadForbiddenFailure();
      final AvatarChangeResult r = await ctrl(_salonA).delete('stored');
      expect((r as AvatarChangeFailed).failure, isA<UploadForbiddenFailure>());
      expect(await storedIds(_salonA), <String>['stored', 'older']);
    });

    test('network failure → failed, stored list unchanged', () async {
      await loadStored(_salonA);
      uploads.deleteFailure = const UploadNetworkFailure();
      final AvatarChangeResult r = await ctrl(_salonA).delete('older');
      expect((r as AvatarChangeFailed).failure, isA<UploadNetworkFailure>());
      expect(await storedIds(_salonA), <String>['stored', 'older']);
    });

    test('an upload failure leaves the stored list unchanged', () async {
      await loadStored(_salonA);
      await leaveOneFailed(_salonA);
      expect(await storedIds(_salonA), <String>['stored', 'older']);
    });
  });

  group('lost-pick recovery (Android)', () {
    test(
      'the pending tag is kind=portfolio, scoped to THIS portfolio',
      () async {
        gw.holdPick = Completer<void>();
        final Future<AvatarChangeResult> f = ctrl(
          _salonA,
        ).add(MediaPickSource.gallery);
        await until(() => gw.pickedPath != null);
        final PendingPick? tag = await PendingPickStore(storage).read();
        expect(tag?.kind, MediaKind.portfolio);
        expect(tag?.scope, 'portfolio:salon:salon-a');
        gw.holdPick!.complete();
        await until(() => uploads.uploaded.isNotEmpty);
        uploads.results.single.complete(_fresh);
        await f;
        expect(await PendingPickStore(storage).read(), isNull);
      },
    );

    test(
      'a pick for salon A is resumed by salon A and uploaded there',
      () async {
        await PendingPickStore(storage).begin(
          'user-1',
          MediaKind.portfolio,
          scope: 'portfolio:salon:salon-a',
        );
        gw.lost = 'x';
        final Future<AvatarChangeResult> r = ctrl(_salonA).recoverLost();
        await until(() => uploads.uploaded.isNotEmpty);
        expect(uploads.uploaded.single.$1, _salonA);
        uploads.results.single.complete(_fresh);
        expect(await r, isA<AvatarChangeSucceeded>());
      },
    );

    test('a pick for salon A is drained — never resumed — by salon B or the '
        'master portfolio', () async {
      for (final PortfolioOwner other in <PortfolioOwner>[_salonB, _master]) {
        await PendingPickStore(storage).begin(
          'user-1',
          MediaKind.portfolio,
          scope: 'portfolio:salon:salon-a',
        );
        gw.lost = 'x';
        expect(await ctrl(other).recoverLost(), isA<AvatarChangeCancelled>());
        expect(uploads.uploaded, isEmpty, reason: '$other');
        expect(File(gw.pickedPath!).existsSync(), isFalse, reason: 'drained');
      }
    });

    test('another user\'s pick is drained', () async {
      await PendingPickStore(
        storage,
      ).begin('user-2', MediaKind.portfolio, scope: 'portfolio:salon:salon-a');
      gw.lost = 'x';
      expect(await ctrl(_salonA).recoverLost(), isA<AvatarChangeCancelled>());
      expect(uploads.uploaded, isEmpty);
    });
  });

  group('Phase 613 — isFull', () {
    List<PortfolioPhoto> stored(int n) => List<PortfolioPhoto>.generate(
      n,
      (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
    );

    test('true at 30 stored', () async {
      uploads.masterPhotos = stored(kPortfolioMaxPhotos);
      await loadStored(_master);
      expect(ctrl(_master).isFull, isTrue);
    });

    test('true at 29 stored + 1 failed pending', () async {
      uploads.masterPhotos = stored(kPortfolioMaxPhotos - 1);
      await loadStored(_master);
      await leaveOneFailed(_master);
      expect(ctrl(_master).isFull, isTrue);
    });

    test('false at 29', () async {
      uploads.masterPhotos = stored(kPortfolioMaxPhotos - 1);
      await loadStored(_master);
      expect(ctrl(_master).isFull, isFalse);
    });
  });

  group('Phase 613 — addFromGallery', () {
    Future<void> completeNext(int index, [PortfolioPhoto? photo]) async {
      await until(() => uploads.uploaded.length > index);
      uploads.results[index].complete(photo ?? _fresh);
    }

    test('all N pending tiles appear before the first upload completes; one '
        'upload in flight, in pick order', () async {
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);
      expect(pending(_salonA), hasLength(3));
      expect(pending(_salonA).every((p) => p.isUploading), isTrue);
      expect(uploads.uploaded, hasLength(1), reason: 'one at a time');
      expect(ctrl(_salonA).canAdd, isFalse);

      await completeNext(0);
      await until(() => uploads.uploaded.length == 2);
      expect(pending(_salonA), hasLength(2));
      await completeNext(1);
      await completeNext(2);
      final PortfolioBatchResult r = await f;

      expect(r.added, 3);
      expect(r.failed, 0);
      expect(r.total, 3);
      expect(r.truncated, isFalse);
      expect(r.stop, isNull);
      expect(pending(_salonA), isEmpty);
      expect(gw.cropSpecs, isEmpty);
      expect(
        <String>[
          for (final (PortfolioOwner, File) u in uploads.uploaded) u.$2.path,
        ],
        <String>[for (final CompressCall c in gw.compressCalls) c.target],
      );
    });

    test(
      'a failure keeps its failed tile and the next photo continues',
      () async {
        gw.multiPickCount = 3;
        final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
        await until(() => uploads.uploaded.isNotEmpty);
        uploads.results[0].completeError(const UploadNetworkFailure());
        await completeNext(1);
        await completeNext(2);
        final PortfolioBatchResult r = await f;
        expect(r.added, 2);
        expect(r.failed, 1);
        expect(r.total, 3);
        expect(pending(_salonA).single.isUploading, isFalse);
      },
    );

    test('409 stops the queue and drops the unsent tiles and files', () async {
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await completeNext(0);
      await until(() => uploads.uploaded.length == 2);
      final List<PendingPortfolioUpload> before = pending(_salonA);
      final File unsent = before.last.file;
      uploads.results[1].completeError(const PortfolioLimitReachedFailure());
      final PortfolioBatchResult r = await f;
      expect(r.stop, isA<PortfolioLimitReachedFailure>());
      expect(r.failed, 0, reason: 'a limit stop is not a failed photo');
      expect(r.added, 1);
      expect(uploads.uploaded, hasLength(2));
      expect(pending(_salonA), isEmpty, reason: 'the 409 tile is dropped too');
      expect(unsent.existsSync(), isFalse);
    });

    test('403 stops the queue and drops everything', () async {
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);
      final List<File> files = <File>[
        for (final PendingPortfolioUpload p in pending(_salonA)) p.file,
      ];
      uploads.results[0].completeError(const UploadForbiddenFailure());
      final PortfolioBatchResult r = await f;
      expect(r.stop, isA<UploadForbiddenFailure>());
      expect(pending(_salonA), isEmpty);
      for (final File file in files) {
        expect(file.existsSync(), isFalse);
      }
    });

    test(
      'limit == free slots (stored + pending counted); extras truncated',
      () async {
        uploads.masterPhotos = List<PortfolioPhoto>.generate(
          kPortfolioMaxPhotos - 3,
          (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
        );
        await loadStored(_master);
        await leaveOneFailed(_master);
        gw.multiPickCount = 5;
        final Future<PortfolioBatchResult> f = ctrl(_master).addFromGallery();
        await completeNext(1);
        await completeNext(2);
        final PortfolioBatchResult r = await f;
        expect(gw.lastMultiLimit, 2);
        expect(r.truncated, isTrue);
        expect(r.total, 2);
        expect(r.added, 2);
      },
    );

    test('at the cap no picker opens', () async {
      uploads.masterPhotos = List<PortfolioPhoto>.generate(
        kPortfolioMaxPhotos,
        (int i) => PortfolioPhoto(id: 'p$i', url: 'https://m.test/$i.jpg'),
      );
      await loadStored(_master);
      gw.multiPickCount = 2;
      final PortfolioBatchResult r = await ctrl(_master).addFromGallery();
      expect(r.stop, isA<PortfolioLimitReachedFailure>());
      expect(gw.lastMultiLimit, isNull);
      expect(uploads.uploaded, isEmpty);
    });

    test('no PendingPickStore.begin for the gallery batch', () async {
      gw.multiPickCount = 2;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);
      expect(await PendingPickStore(storage).read(), isNull);
      await completeNext(0);
      await completeNext(1);
      await f;
      expect(await PendingPickStore(storage).read(), isNull);
    });

    test('cancel (empty pick) is a quiet empty result', () async {
      gw.cancelPick = true;
      final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();
      expect(r.total, 0);
      expect(r.stop, isNull);
      expect(pending(_salonA), isEmpty);
    });

    test('a non-UploadFailure pick error becomes a stop result, no throw, '
        'and the controller can pick again', () async {
      gw.throwOnMulti = StateError('boom');
      final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();
      expect(r.stop, isA<UploadUnknownFailure>());
      expect(r.failed, 1);
      expect(r.total, 1);
      expect(pending(_salonA), isEmpty);
      expect(ctrl(_salonA).isPicking, isFalse);
      expect(ctrl(_salonA).canAdd, isTrue);
    });

    test('isPicking is true while the picker runs', () async {
      gw.holdPick = Completer<void>();
      gw.multiPickCount = 1;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await until(() => ctrl(_salonA).isPicking);
      gw.holdPick!.complete();
      await completeNext(0);
      await f;
      expect(ctrl(_salonA).isPicking, isFalse);
    });

    test('sign-out mid-queue deletes the queued files', () async {
      container.listen(portfolioEditControllerProvider(_salonA), (_, _) {});
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = container
          .read(portfolioEditControllerProvider(_salonA).notifier)
          .addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);
      final List<File> files = <File>[
        for (final PendingPortfolioUpload p in pending(_salonA)) p.file,
      ];
      (container.read(authProvider.notifier) as _Auth).signOut();
      await f;
      await until(() => files.every((File x) => !x.existsSync()));
    });

    test('camera add is unchanged: single pick, no multi picker', () async {
      final Future<AvatarChangeResult> f = ctrl(
        _salonA,
      ).add(MediaPickSource.camera);
      await completeNext(0);
      expect(await f, isA<AvatarChangeSucceeded>());
      expect(gw.pickSources, <MediaPickSource>[MediaPickSource.camera]);
      expect(gw.lastMultiLimit, isNull);
    });
  });
  // Phase 666 (D9, MED-35 / MED-49) — the pill is on the PICK frame, not after
  // the (seconds-long) compress pass. FALSIFIABLE: with `onPicked` unwired the
  // first test fails (total stays 0 while compression is held).
  group('Phase 666 — pill on the pick frame', () {
    PhotoUploadProgress progress() =>
        container.read(photoUploadProgressProvider);

    test('compression held open: the pill already shows total = n picked, '
        'no tile yet; after release total = what actually uploads', () async {
      gw
        ..multiPickCount = 3
        ..compressSizes =
            <int?>[1000, null, 1000] // the 2nd is skipped
        ..holdCompress = Completer<void>();
      final Future<PortfolioBatchResult> f = ctrl(_master).addFromGallery();
      await until(() => gw.compressCalls.isNotEmpty);

      expect(progress().isActive, isTrue);
      expect(progress().total, 3, reason: 'n picked, before any compress ends');
      expect(progress().done, 0);
      expect(pending(_master), isEmpty, reason: 'no tile before compress');
      expect(uploads.uploaded, isEmpty);

      gw.holdCompress!.complete();
      await until(() => uploads.uploaded.isNotEmpty);
      expect(pending(_master), hasLength(2));
      expect(progress().total, 2, reason: 'reset to the uploadable count');
      expect(progress().isActive, isTrue);

      uploads.results[0].complete(_fresh);
      await until(() => uploads.uploaded.length == 2);
      uploads.results[1].complete(_fresh);
      final PortfolioBatchResult r = await f;
      expect(r.added, 2);
      expect(r.failed, 1);
      expect(progress().isActive, isFalse);
      expect(progress().result, isNotNull, reason: 'MED-49 summary');
    });

    test('every photo skipped: the early pill is dropped (never left '
        'spinning) and the existing summary path runs', () async {
      gw
        ..multiPickCount = 3
        ..compressSizes = <int?>[null]
        ..holdCompress = Completer<void>();
      final Future<PortfolioBatchResult> f = ctrl(_master).addFromGallery();
      await until(() => gw.compressCalls.isNotEmpty);
      expect(progress().total, 3);

      gw.holdCompress!.complete();
      final PortfolioBatchResult r = await f;

      expect(r.added, 0);
      expect(r.failed, 3);
      expect(uploads.uploaded, isEmpty);
      expect(progress().isActive, isFalse, reason: 'no stuck spinner');
      expect(progress().result, isNotNull, reason: 'the summary still shows');
    });

    test('sign-out during compression: the early pill is cleared and nothing '
        'uploads after release', () async {
      gw
        ..multiPickCount = 2
        ..holdCompress = Completer<void>();
      final Future<PortfolioBatchResult> f = ctrl(_master).addFromGallery();
      await until(() => gw.compressCalls.isNotEmpty);
      expect(progress().total, 2);

      (container.read(authProvider.notifier) as _Auth).signOut();
      await Future<void>.delayed(Duration.zero);
      gw.holdCompress!.complete();
      await f;

      expect(progress().isActive, isFalse);
      expect(progress().total, 0);
      expect(uploads.uploaded, isEmpty);
    });

    test('a cancelled pick never shows a pill', () async {
      gw.cancelPick = true;
      await ctrl(_master).addFromGallery();
      expect(progress().isIdle, isTrue);
    });
  });

  group('Phase 617 — background queue (keep-alive + progress)', () {
    Future<void> completeNext(int index, [PortfolioPhoto? photo]) async {
      await until(() => uploads.uploaded.length > index);
      uploads.results[index].complete(
        photo ?? PortfolioPhoto(id: 'new$index', url: 'https://m.test/n$index'),
      );
    }

    PhotoUploadProgress progress() =>
        container.read(photoUploadProgressProvider);

    test('the only listener closed mid-queue: every upload still completes '
        'and the stored list holds N new photos; the controller then '
        'disposes with no entry left (MED-48)', () async {
      await loadStored(_salonA);
      final ProviderSubscription<List<PendingPortfolioUpload>> sub = container
          .listen(portfolioEditControllerProvider(_salonA), (_, _) {});
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = container
          .read(portfolioEditControllerProvider(_salonA).notifier)
          .addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);
      sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(uploads.cancelCalls, 0, reason: 'the screen left; queue stays');

      await completeNext(0);
      await completeNext(1);
      await completeNext(2);
      final PortfolioBatchResult r = await f;

      expect(r.added, 3);
      expect(uploads.uploaded, hasLength(3));
      expect(await storedIds(_salonA), <String>[
        'new2',
        'new1',
        'new0',
        'stored',
        'older',
      ]);
      await until(
        () => !container.exists(portfolioEditControllerProvider(_salonA)),
      );
    });

    test(
      'a failed entry keeps the controller alive until it is discarded',
      () async {
        final ProviderSubscription<List<PendingPortfolioUpload>> sub = container
            .listen(portfolioEditControllerProvider(_salonA), (_, _) {});
        final PortfolioEditController c = container.read(
          portfolioEditControllerProvider(_salonA).notifier,
        );
        final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
        await until(() => uploads.uploaded.isNotEmpty);
        uploads.results.single.completeError(const UploadNetworkFailure());
        await f;
        final String id = pending(_salonA).single.id;

        sub.close();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(
          container.exists(portfolioEditControllerProvider(_salonA)),
          isTrue,
          reason: 'a failed tile pins the controller',
        );

        await c.discard(id);
        await until(
          () => !container.exists(portfolioEditControllerProvider(_salonA)),
        );
      },
    );

    test(
      'progress mirrors the batch: 1 of 3 → 2 of 3 → result, one pill',
      () async {
        gw.multiPickCount = 3;
        final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
        await until(() => uploads.uploaded.isNotEmpty);
        expect(progress().total, 3);
        expect(progress().done, 0);
        expect(progress().current, 1);
        await completeNext(0);
        await until(() => progress().done == 1);
        expect(progress().current, 2);
        await completeNext(1);
        await completeNext(2);
        await f;
        expect(progress().result, isNotNull);
        expect(progress().isActive, isFalse);
        expect(progress().result!.added, 3);
      },
    );

    test('sign-out mid-queue: the in-flight request is cancelled, no further '
        'POST, files deleted, progress idle with NO result (MED-50)', () async {
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await completeNext(0);
      await until(() => uploads.uploaded.length == 2);
      final List<File> files = <File>[
        for (final PendingPortfolioUpload p in pending(_salonA)) p.file,
      ];

      (container.read(authProvider.notifier) as _Auth).signOut();
      await f;
      await until(() => files.every((File x) => !x.existsSync()));

      expect(uploads.cancelCalls, 1);
      expect(uploads.uploaded, hasLength(2), reason: 'no further POST');
      expect(progress().isIdle, isTrue);
      expect(progress().result, isNull);
    });

    test(
      'screen closed → batch finishes → the summary stays on the pill '
      'AFTER the controller is disposed, until its dismiss (MED-49)',
      () async {
        await loadStored(_salonA);
        final ProviderSubscription<List<PendingPortfolioUpload>> sub = container
            .listen(portfolioEditControllerProvider(_salonA), (_, _) {});
        gw.multiPickCount = 2;
        final Future<PortfolioBatchResult> f = container
            .read(portfolioEditControllerProvider(_salonA).notifier)
            .addFromGallery();
        await until(() => uploads.uploaded.isNotEmpty);
        sub.close();
        await completeNext(0);
        await completeNext(1);
        await f;
        await until(
          () => !container.exists(portfolioEditControllerProvider(_salonA)),
        );

        expect(
          progress().result,
          isNotNull,
          reason: 'controller gone, pill stays',
        );
        expect(progress().result!.added, 2);
        container.read(photoUploadProgressProvider.notifier).dismissResult();
        expect(progress().isIdle, isTrue);
      },
    );

    test('logout tapped mid-batch: the request in flight is cancelled AT the '
        'start of logout and no further upload POST starts (MED-50)', () async {
      gw.multiPickCount = 3;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await completeNext(0);
      await until(() => uploads.uploaded.length == 2);

      final Future<void> logout = container
          .read(authProvider.notifier)
          .logout();
      expect(uploads.cancelCalls, 1, reason: 'cancelled synchronously');
      expect(progress().isIdle, isTrue);
      await f;
      await logout;
      expect(uploads.uploaded, hasLength(2), reason: 'no further POST');
      expect(progress().result, isNull);
    });

    test('logout during a camera upload cancels the request in flight '
        '(MED-50)', () async {
      final Future<AvatarChangeResult> f = ctrl(
        _master,
      ).add(MediaPickSource.camera);
      await until(() => uploads.uploaded.isNotEmpty);
      final Future<void> logout = container
          .read(authProvider.notifier)
          .logout();
      expect(uploads.cancelCalls, 1, reason: 'cancelled synchronously');
      await f;
      await logout;
    });

    test(
      'logout during a retry cancels the request in flight (MED-50)',
      () async {
        await leaveOneFailed(_master);
        final PortfolioEditController c = ctrl(_master);
        final Future<AvatarChangeResult> again = c.retry(
          pending(_master).single.id,
        );
        await until(() => uploads.uploaded.length == 2);
        expect(uploads.cancelCalls, 0);
        final Future<void> logout = container
            .read(authProvider.notifier)
            .logout();
        expect(uploads.cancelCalls, 1, reason: 'cancelled synchronously');
        await again;
        await logout;
      },
    );

    test('an OLD batch\'s finally does not unregister a NEWER batch on the '
        'same owner: logout still cancels the new upload', () async {
      final ProviderSubscription<List<PendingPortfolioUpload>> sub = container
          .listen(portfolioEditControllerProvider(_salonA), (_, _) {});
      gw.multiPickCount = 2;
      final Future<PortfolioBatchResult> f1 = container
          .read(portfolioEditControllerProvider(_salonA).notifier)
          .addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);

      (container.read(authProvider.notifier) as _Auth).switchTo('user-2');
      await container.pump();
      final Future<PortfolioBatchResult> f2 = container
          .read(portfolioEditControllerProvider(_salonA).notifier)
          .addFromGallery();
      sub.close();
      await f1; // the old batch's finally runs now
      await until(() => uploads.uploaded.length == 2);
      final int cancelsBefore = uploads.cancelCalls;

      final Future<void> logout = container
          .read(authProvider.notifier)
          .logout();
      expect(uploads.cancelCalls, cancelsBefore + 1);
      await f2;
      await logout;
    });

    test('an OLD batch\'s finally (account switch) does not release a NEW '
        'batch\'s keep-alive', () async {
      final ProviderSubscription<List<PendingPortfolioUpload>> sub = container
          .listen(portfolioEditControllerProvider(_salonA), (_, _) {});
      gw.multiPickCount = 2;
      final Future<PortfolioBatchResult> f1 = container
          .read(portfolioEditControllerProvider(_salonA).notifier)
          .addFromGallery();
      await until(() => uploads.uploaded.isNotEmpty);

      (container.read(authProvider.notifier) as _Auth).switchTo('user-2');
      await container.pump();
      // The new batch parks in its pick (no tile, no task yet).
      gw.holdPick = Completer<void>();
      final Future<PortfolioBatchResult> f2 = container
          .read(portfolioEditControllerProvider(_salonA).notifier)
          .addFromGallery();
      sub.close();
      await f1; // the old batch's finally runs now
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.exists(portfolioEditControllerProvider(_salonA)),
        isTrue,
        reason: 'the new batch still holds the controller',
      );

      gw.holdPick!.complete();
      // Upload 0 was the old batch's (cancelled); the new batch sends 1, 2.
      await completeNext(1);
      await completeNext(2);
      final PortfolioBatchResult r2 = await f2;
      expect(r2.added, 2);
    });

    test(
      'dispose closes the keep-alive link (container teardown is clean)',
      () async {
        gw.multiPickCount = 2;
        final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
        await until(() => uploads.uploaded.isNotEmpty);
        container.dispose();
        await f;
      },
    );

    test('logout during a recoverLost upload cancels the request in flight '
        '(MED-50)', () async {
      await PendingPickStore(
        storage,
      ).begin('user-1', MediaKind.portfolio, scope: 'portfolio:salon:salon-a');
      gw.lost = 'x';
      final Future<AvatarChangeResult> f = ctrl(_salonA).recoverLost();
      await until(() => uploads.uploaded.isNotEmpty);
      final Future<void> logout = container
          .read(authProvider.notifier)
          .logout();
      expect(uploads.cancelCalls, 1, reason: 'cancelled synchronously');
      await f;
      await logout;
    });

    test('an abort with no auth flip (logout failed) leaves no phantom '
        'uploading tile: canAdd is true and the keep-alive is released '
        '(MED-50)', () async {
      final ProviderSubscription<List<PendingPortfolioUpload>> sub = container
          .listen(portfolioEditControllerProvider(_salonA), (_, _) {});
      final PortfolioEditController c = container.read(
        portfolioEditControllerProvider(_salonA).notifier,
      );
      final Future<AvatarChangeResult> f = c.add(MediaPickSource.gallery);
      await until(() => uploads.uploaded.isNotEmpty);
      expect(c.canAdd, isFalse);

      container.read(portfolioUploadAbortsProvider).abortAll();
      expect(uploads.cancelCalls, 1);
      expect(
        pending(_salonA).any((PendingPortfolioUpload p) => p.isUploading),
        isFalse,
      );
      expect(c.canAdd, isTrue);
      await f;

      sub.close();
      await until(
        () => !container.exists(portfolioEditControllerProvider(_salonA)),
      );
    });
  });

  group('Phase 619 — gallery batch rides out 429 (MED-54)', () {
    PhotoUploadProgress progress() =>
        container.read(photoUploadProgressProvider);

    /// Per-file send counter, so "429 once" is per photo, not per call.
    Map<String, int> sends() => <String, int>{};

    test('429 once on photos 11..30, then 200: 30 added, 0 failed, the pill '
        'steps 30 times, one wait per limited photo', () async {
      final Map<String, int> seen = sends();
      uploads.script = (File f, int _) {
        final int n = seen[f.path] = (seen[f.path] ?? 0) + 1;
        final int index = gw.compressCalls.indexWhere(
          (CompressCall c) => c.target == f.path,
        );
        return index >= 10 && n == 1
            ? const UploadRateLimitedFailure(retryAfterSeconds: 5)
            : null;
      };
      gw.multiPickCount = 30;
      final Set<int> steps = <int>{};
      container.listen(photoUploadProgressProvider, (_, PhotoUploadProgress n) {
        if (n.total > 0) steps.add(n.done);
      });

      final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();

      expect(r.added, 30);
      expect(r.failed, 0);
      expect(uploads.uploaded, hasLength(50));
      expect(sleeps, hasLength(20));
      expect(
        sleeps.every((Duration d) => d == const Duration(seconds: 5)),
        isTrue,
      );
      expect(steps, containsAll(<int>[for (var i = 0; i <= 29; i++) i]));
      expect(pending(_salonA), isEmpty);
    });

    test('Retry-After above 60 s waits 60 s; missing waits 20 s', () async {
      var n = 0;
      uploads.script = (File _, int call) {
        n++;
        return switch (call) {
          0 => const UploadRateLimitedFailure(retryAfterSeconds: 900),
          1 => const UploadRateLimitedFailure(),
          _ => null,
        };
      };
      gw.multiPickCount = 1;
      final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();
      expect(r.added, 1);
      expect(n, 3);
      expect(sleeps, <Duration>[
        const Duration(seconds: 60),
        const Duration(seconds: 20),
      ]);
    });

    test('the tile stays UPLOADING (not failed) while it waits', () async {
      uploads.script = (File _, int call) => call == 0
          ? const UploadRateLimitedFailure(retryAfterSeconds: 1)
          : null;
      holdSleep = Completer<void>();
      gw.multiPickCount = 1;
      final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
      await until(() => sleeps.isNotEmpty);
      expect(pending(_salonA).single.isUploading, isTrue);
      expect(progress().done, 0);
      holdSleep!.complete();
      expect((await f).added, 1);
    });

    test('three 429s on one photo: a failed tile, the queue goes on', () async {
      uploads.script = (File _, int call) => call < 3
          ? const UploadRateLimitedFailure(retryAfterSeconds: 1)
          : null;
      gw.multiPickCount = 2;
      final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();
      expect(r.added, 1);
      expect(r.failed, 1);
      expect(uploads.uploaded, hasLength(4));
      expect(sleeps, hasLength(2), reason: 'no wait after the last attempt');
      final PendingPortfolioUpload tile = pending(_salonA).single;
      expect(tile.failure, isA<UploadRateLimitedFailure>());
    });

    test(
      'logout during the wait: no failed tile, no resend, queue stopped',
      () async {
        uploads.script = (File _, int _) =>
            const UploadRateLimitedFailure(retryAfterSeconds: 30);
        holdSleep = Completer<void>(); // never completes: only logout ends it
        gw.multiPickCount = 3;
        final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
        await until(() => sleeps.isNotEmpty);

        container.read(portfolioUploadAbortsProvider).abortAll();
        final PortfolioBatchResult r = await f;

        expect(uploads.uploaded, hasLength(1), reason: 'no resend, no next');
        expect(pending(_salonA), isEmpty);
        expect(r.failed, 0);
        expect(progress().result, isNull);
      },
    );

    test(
      'MED-54 breaker: every send gets 429 — photo 1 is sent 3 times, '
      'photos 2..30 once each; the sleeper runs exactly twice, failed = 30',
      () async {
        uploads.script = (File _, int _) =>
            const UploadRateLimitedFailure(retryAfterSeconds: 60);
        gw.multiPickCount = 30;
        final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();
        expect(sleeps, hasLength(2));
        expect(uploads.uploaded, hasLength(3 + 29));
        expect(r.added, 0);
        expect(r.failed, 30);
        expect(pending(_salonA), hasLength(30));
      },
    );

    test('MED-54 breaker: a single 429 then success never trips it — '
        'added = 30', () async {
      var n = 0;
      uploads.script = (File _, int _) => n++ == 0
          ? const UploadRateLimitedFailure(retryAfterSeconds: 1)
          : null;
      gw.multiPickCount = 30;
      final PortfolioBatchResult r = await ctrl(_salonA).addFromGallery();
      expect(sleeps, hasLength(1));
      expect(r.added, 30);
      expect(r.failed, 0);
    });

    test(
      'logout during the wait completes the sleeper\'s cancel signal',
      () async {
        uploads.script = (File _, int _) =>
            const UploadRateLimitedFailure(retryAfterSeconds: 30);
        holdSleep = Completer<void>();
        gw.multiPickCount = 1;
        final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
        await until(() => sleeps.isNotEmpty);
        var cancelled = false;
        unawaited(cancelSignals.single.then((_) => cancelled = true));
        await Future<void>.delayed(Duration.zero);
        expect(cancelled, isFalse, reason: 'wait still running');

        container.read(portfolioUploadAbortsProvider).abortAll();
        await f;
        await until(() => cancelled);
      },
    );

    test(
      'dispose during the wait completes the sleeper\'s cancel signal',
      () async {
        uploads.script = (File _, int _) =>
            const UploadRateLimitedFailure(retryAfterSeconds: 30);
        holdSleep = Completer<void>();
        gw.multiPickCount = 1;
        final Future<PortfolioBatchResult> f = ctrl(_salonA).addFromGallery();
        await until(() => sleeps.isNotEmpty);
        var cancelled = false;
        unawaited(cancelSignals.single.then((_) => cancelled = true));

        container.dispose();
        await f;
        await until(() => cancelled);
      },
    );

    test('default sleeper: cancelling the wait cancels its Timer — no '
        'pending timer remains', () {
      fakeAsync((FakeAsync async) {
        final Completer<void> cancel = Completer<void>();
        var done = false;
        cancellableRateLimitSleep(
          const Duration(seconds: 60),
          cancel.future,
        ).then((_) => done = true);
        async.flushMicrotasks();
        expect(async.pendingTimers, hasLength(1));
        expect(done, isFalse);

        cancel.complete();
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('default sleeper: with no cancel it completes after the delay', () {
      fakeAsync((FakeAsync async) {
        var done = false;
        cancellableRateLimitSleep(
          const Duration(seconds: 5),
          Completer<void>().future,
        ).then((_) => done = true);
        // fixed-wait-ok: fake_async clock elapse, not a pump
        async.elapse(const Duration(seconds: 5));
        expect(done, isTrue);
        expect(async.pendingTimers, isEmpty);
      });
    });
  });
}
