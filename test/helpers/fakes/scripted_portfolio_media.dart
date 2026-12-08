// Phase 405 / 621 — scripted portfolio WRITES over the shared read fake
// ([FakeMediaUploadRepository]). Promoted out of master_profile_screen_test.dart
// so the owner's own-profile rail test drives the same upload / delete script.

import 'dart:async';
import 'dart:io';

import 'package:beautica_mobile/core/media/portfolio/portfolio_owner.dart';
import 'package:beautica_mobile/core/media/portfolio/portfolio_photo.dart';
import 'package:beautica_mobile/core/media/upload/upload_failure.dart';
import 'package:beautica_mobile/core/media/upload/upload_task.dart';

import 'fake_media_upload_repository.dart';

/// Scripted portfolio writes over the shared read fake.
class ScriptedPortfolioMedia extends FakeMediaUploadRepository {
  ScriptedPortfolioMedia(List<PortfolioPhoto> photos)
    : super(masterPortfolio: photos);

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
}
